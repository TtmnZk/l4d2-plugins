#include "audio_streamer.h"

#include <algorithm>
#include <cstring>

#include "audio_decoder.h"
#include "bilibili_resolver.h"
#include "http_fetcher.h"
#include "roll_resolver.h"

#include <cmath>
#include <stdexcept>

namespace
{
	constexpr int kRate = 11025;
	constexpr size_t kMaxDownloadBytes = 48 * 1024 * 1024;
	constexpr size_t kMaxBufferedFrames = 32; // 464 ms at 11025 Hz

	struct StreamFailure
	{
		FinishReason reason;
		std::string message;
	};
}

AudioStreamer::AudioStreamer() = default;

AudioStreamer::~AudioStreamer()
{
	Shutdown();
}

// All state changes and frame publication share one lock. Only the worker
// clears cancellation, once it has finished unwinding the previous job.
void AudioStreamer::ResetLocked()
{
	m_CancelFlag = true;
	m_Next = {};
	m_FrameQueue.clear();
	m_PendingEvent = {};
	m_Loading = false;
	m_Playing = false;
	m_WorkerDone = false;
	m_ClockActive = false;
	m_Wake.notify_one();
}

void AudioStreamer::Shutdown()
{
	{
		std::lock_guard<std::mutex> lock(m_Mutex);
		m_Shutdown = true;
		ResetLocked();
	}
	if (m_Worker.joinable()) m_Worker.join();
	m_Encoder.Shutdown();
}

bool AudioStreamer::Start(const std::string &url, float volume, int sampleRate, int maxSeconds)
{
	(void)sampleRate; // Legacy native parameter. The stock voice clock is fixed.
	std::lock_guard<std::mutex> lock(m_Mutex);
	m_LastError.clear();
	if (m_Shutdown) return false;
	if (url.rfind("roll://", 0) == 0)
	{
		if (!ValidateRollUri(url, m_LastError)) return false;
	}
	else if (url.rfind("bili://", 0) != 0 && !ValidateExternalHttpUrl(url, m_LastError))
		return false;

	try
	{
		if (!m_Worker.joinable()) m_Worker = std::thread(&AudioStreamer::WorkerLoop, this);
		ResetLocked();
		SetVolume(volume);
		m_Next = {url, std::clamp(maxSeconds, 10, 1800)};
		m_Loading = true;
		return true;
	}
	catch (const std::exception &ex)
	{
		m_LastError = ex.what();
		return false;
	}
}

void AudioStreamer::FinishLocked(FinishReason reason, const std::string &error)
{
	m_Loading = false;
	m_Playing = false;
	m_LastError = error;
	m_PendingEvent.hasFinished = true;
	m_PendingEvent.finishReason = reason;
	m_PendingEvent.finishError = error;
}

void AudioStreamer::Stop()
{
	std::lock_guard<std::mutex> lock(m_Mutex);
	if (!m_Loading && !m_Playing) return;
	ResetLocked();
	FinishLocked(kFinishStopped);
}

void AudioStreamer::SetVolume(float volume)
{
	m_Volume = std::isfinite(volume) ? std::clamp(volume, 0.05f, 2.0f) : 0.7f;
}

void AudioStreamer::SetCodecQuality(int quality)
{
	m_Quality = std::clamp(quality, 1, 5);
}

std::string AudioStreamer::GetLastError()
{
	std::lock_guard<std::mutex> lock(m_Mutex);
	return m_LastError;
}

void AudioStreamer::WorkerLoop()
{
	for (;;)
	{
		std::unique_lock<std::mutex> lock(m_Mutex);
		m_Wake.wait(lock, [this] { return m_Shutdown || !m_Next.url.empty(); });
		if (m_Shutdown) return;
		Job job = std::move(m_Next);
		m_Next = {};
		m_CancelFlag = false;
		lock.unlock();

		StreamFailure failure{kFinishCompleted, {}};
		try { Encode(job); }
		catch (const StreamFailure &ex) { failure = ex; }
		catch (const std::exception &ex) { failure = {kFinishDecodeError, ex.what()}; }
		catch (...) { failure = {kFinishDecodeError, "Audio worker failed"}; }

		lock.lock();
		if (m_CancelFlag) continue;
		if (failure.reason != kFinishCompleted)
		{
			m_FrameQueue.clear();
			m_PendingEvent = {};
			FinishLocked(failure.reason, failure.message);
		}
		else m_WorkerDone = true;
	}
}

void AudioStreamer::Encode(const Job &job)
{
	std::vector<RollCandidate> candidates;
	std::string error;
	if (job.url.rfind("roll://", 0) == 0)
	{
		if (!ResolveRollCandidates(job.url, m_CancelFlag, candidates, error))
			throw StreamFailure{kFinishHttpError, error};
	}
	else candidates.push_back({"", {job.url}, ""});

	AudioDecoder decoder;
	std::string title;
	StreamFailure failure{kFinishHttpError, "No playable audio"};
	for (auto &candidate : candidates)
	{
		if (m_CancelFlag) return;
		if (candidate.urls.size() == 1 && candidate.urls.front().rfind("bili://", 0) == 0)
		{
			BilibiliResolvedAudio resolved;
			if (!ResolveBilibiliAudio(candidate.urls.front(), m_CancelFlag, resolved, error))
			{
				failure = {kFinishHttpError, error};
				continue;
			}
			candidate.urls = std::move(resolved.candidateUrls);
			candidate.referer = "https://www.bilibili.com/";
			if (candidate.title.empty()) candidate.title = resolved.title;
		}

		for (const auto &url : candidate.urls)
		{
			if (m_CancelFlag) return;
			auto res = FetchUrlToMemory(url, kMaxDownloadBytes, m_CancelFlag, candidate.referer);
			if (!res.success)
			{
				failure = {res.tooLarge ? kFinishTooLarge : kFinishHttpError, res.error};
				continue;
			}
			if (m_CancelFlag) return;
			if (decoder.OpenMemory(std::move(res.body), kRate, error))
			{
				title = candidate.title;
				break;
			}
			failure = {kFinishDecodeError, error};
		}
		if (decoder.IsOpen()) break;
	}
	if (!decoder.IsOpen()) throw failure;
	if (!m_Encoder.Initialize(m_Quality.load(), error)) throw StreamFailure{kFinishEncoderError, error};
	m_Encoder.Reset();

	constexpr int frameSize = VoiceEncoder::kSamplesPerFrame;
	int16_t pcm[frameSize];
	uint8_t packet[512];
	int total = 0;
	while (!m_CancelFlag && total < job.maxSeconds * kRate)
	{
		int remaining = job.maxSeconds * kRate - total;
		int got = decoder.ReadMonoResampled(pcm, std::min(frameSize, remaining), m_Volume.load());
		if (got < 0 || (!got && !total)) throw StreamFailure{kFinishDecodeError, "No valid PCM samples"};
		if (!got) break;
		std::fill(pcm + got, pcm + frameSize, 0);
		int bytes = m_Encoder.CompressFrame(pcm, packet, sizeof(packet));
		if (bytes <= 0 || bytes > static_cast<int>(sizeof(packet)))
			throw StreamFailure{kFinishEncoderError, "Speex frame encoding failed"};

		std::unique_lock<std::mutex> lock(m_Mutex);
		m_Wake.wait(lock, [this] { return m_CancelFlag || m_FrameQueue.size() < kMaxBufferedFrames; });
		if (m_CancelFlag) return;
		m_FrameQueue.emplace_back(packet, packet + bytes);
		if (!total)
		{
			m_Loading = false;
			m_Playing = true;
			m_PendingEvent.hasStarted = true;
			m_PendingEvent.startedUrl = job.url;
			m_PendingEvent.startedTitle = title;
		}
		total += got;
	}
}

void AudioStreamer::Tick(std::vector<std::vector<uint8_t>> &frames, StreamEvent &event, int maxFrames)
{
	constexpr double duration = static_cast<double>(VoiceEncoder::kSamplesPerFrame) / kRate;
	frames.clear();
	std::lock_guard<std::mutex> lock(m_Mutex);
	if (m_Playing && maxFrames <= 0)
	{
		m_ClockActive = false;
		event = {};
		return;
	}
	if (m_Playing)
	{
		auto now = std::chrono::steady_clock::now();
		// Bound catch-up after a server stall instead of bursting stale packets.
		m_FrameAccumulatorSec = m_ClockActive
			? std::min(duration * maxFrames, m_FrameAccumulatorSec + std::chrono::duration<double>(now - m_LastTickTime).count())
			: duration;
		m_ClockActive = true;
		m_LastTickTime = now;
		while (m_FrameAccumulatorSec >= duration && !m_FrameQueue.empty())
		{
			m_FrameAccumulatorSec -= duration;
			frames.push_back(std::move(m_FrameQueue.front()));
			m_FrameQueue.pop_front();
		}
		if (!frames.empty()) m_Wake.notify_one();
		if (m_WorkerDone && m_FrameQueue.empty()) FinishLocked(kFinishCompleted);
	}
	event = std::move(m_PendingEvent);
	m_PendingEvent = {};
}
