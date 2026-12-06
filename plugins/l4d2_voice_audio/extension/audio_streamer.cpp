#include "audio_streamer.h"

#include <algorithm>
#include <cstring>

#include "audio_decoder.h"
#include "bilibili_resolver.h"
#include "http_fetcher.h"
#include "roll_resolver.h"

namespace
{
	constexpr size_t kMaxDownloadBytes = 24 * 1024 * 1024; // 24 MB cap
	constexpr size_t kMaxBufferedFrames = 180;            // ~2.6s ahead buffer
}

AudioStreamer::AudioStreamer()
	: m_JobCounter(0)
	, m_CancelFlag(false)
	, m_Loading(false)
	, m_Playing(false)
	, m_WorkerDone(true)
	, m_Volume(0.7f)
	, m_Quality(5)
	, m_ActiveSampleRate(11025)
	, m_ClockActive(false)
	, m_FrameAccumulatorSec(0.0)
{
}

AudioStreamer::~AudioStreamer()
{
	Shutdown();
}

void AudioStreamer::JoinWorker()
{
	if (m_Worker.joinable())
	{
		m_Worker.join();
	}
}

void AudioStreamer::Shutdown()
{
	m_CancelFlag.store(true, std::memory_order_release);
	JoinWorker();

	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		m_FrameQueue.clear();
	}

	m_Loading.store(false, std::memory_order_release);
	m_Playing.store(false, std::memory_order_release);
	m_WorkerDone.store(true, std::memory_order_release);
	m_ClockActive = false;
	m_Encoder.Shutdown();
}

bool AudioStreamer::Start(const std::string &url, float volume, int sampleRate, int maxSeconds)
{
	std::string err;
	if (url.rfind("roll://", 0) == 0)
	{
		if (!ValidateRollUri(url, err))
		{
			std::lock_guard<std::mutex> lock(m_QueueMutex);
			m_LastError = err;
			return false;
		}
	}
	else if (url.rfind("bili://", 0) != 0 && !ValidateExternalHttpUrl(url, err))
	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		m_LastError = err;
		return false;
	}

	// Cancel and join any previous worker cleanly
	m_CancelFlag.store(true, std::memory_order_release);
	JoinWorker();

	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		m_FrameQueue.clear();
		m_LastError.clear();
	}

	{
		std::lock_guard<std::mutex> lock(m_EventMutex);
		m_PendingEvent = StreamEvent{};
	}

	if (volume < 0.05f) volume = 0.05f;
	if (volume > 2.0f) volume = 2.0f;
	if (sampleRate < 8000) sampleRate = 8000;
	if (sampleRate > 22050) sampleRate = 22050;
	if (maxSeconds < 10) maxSeconds = 10;
	if (maxSeconds > 1800) maxSeconds = 1800;

	m_Volume.store(volume, std::memory_order_release);
	m_ActiveSampleRate.store(sampleRate, std::memory_order_release);
	m_CancelFlag.store(false, std::memory_order_release);
	m_Loading.store(true, std::memory_order_release);
	m_Playing.store(false, std::memory_order_release);
	m_WorkerDone.store(false, std::memory_order_release);
	m_ClockActive = false;
	m_FrameAccumulatorSec = 0.0;

	uint64_t jobId = ++m_JobCounter;
	m_Worker = std::thread(&AudioStreamer::WorkerLoop, this, jobId, url, sampleRate, maxSeconds);
	return true;
}

void AudioStreamer::Stop()
{
	bool wasActive = m_Loading.load(std::memory_order_acquire) || m_Playing.load(std::memory_order_acquire);

	m_CancelFlag.store(true, std::memory_order_release);
	JoinWorker();

	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		m_FrameQueue.clear();
	}

	m_Loading.store(false, std::memory_order_release);
	m_Playing.store(false, std::memory_order_release);
	m_WorkerDone.store(true, std::memory_order_release);
	m_ClockActive = false;

	if (wasActive)
	{
		std::lock_guard<std::mutex> lock(m_EventMutex);
		m_PendingEvent.hasFinished = true;
		m_PendingEvent.finishReason = kFinishStopped;
		m_PendingEvent.finishError.clear();
	}
}

void AudioStreamer::SetVolume(float volume)
{
	if (volume < 0.05f) volume = 0.05f;
	if (volume > 2.0f) volume = 2.0f;
	m_Volume.store(volume, std::memory_order_release);
}

void AudioStreamer::SetCodecQuality(int quality)
{
	if (quality < 1) quality = 1;
	if (quality > 5) quality = 5;
	m_Quality.store(quality, std::memory_order_release);
}

std::string AudioStreamer::GetLastError()
{
	std::lock_guard<std::mutex> lock(m_QueueMutex);
	return m_LastError;
}

void AudioStreamer::WorkerLoop(uint64_t jobId, std::string url, int sampleRate, int maxSeconds)
{
	auto emitFinish = [this, jobId](FinishReason reason, const std::string &err) {
		if (m_CancelFlag.load(std::memory_order_acquire) || m_JobCounter.load(std::memory_order_acquire) != jobId)
		{
			return;
		}
		if (!err.empty())
		{
			std::lock_guard<std::mutex> lock(m_QueueMutex);
			m_LastError = err;
		}
		std::lock_guard<std::mutex> elock(m_EventMutex);
		m_PendingEvent.hasFinished = true;
		m_PendingEvent.finishReason = reason;
		m_PendingEvent.finishError = err;
	};

	try
	{
	HttpFetchResult httpRes;
	std::string resolvedTitle;
	AudioDecoder decoder;
	bool decoderOpened = false;

	if (url.rfind("roll://", 0) == 0)
	{
		std::vector<RollCandidate> candidates;
		std::string rollErr;
		if (!ResolveRollCandidates(url, m_CancelFlag, candidates, rollErr))
		{
			if (m_CancelFlag.load(std::memory_order_acquire))
			{
				m_Loading.store(false, std::memory_order_release);
				m_WorkerDone.store(true, std::memory_order_release);
				return;
			}
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			emitFinish(kFinishHttpError, rollErr.empty() ? "Roll resolution failed" : rollErr);
			return;
		}

		std::string lastErr;
		for (const auto &cand : candidates)
		{
			if (m_CancelFlag.load(std::memory_order_acquire))
			{
				break;
			}

			httpRes = HttpFetchResult{};
			std::string candTitle = cand.title;

			if (cand.urls.size() == 1 && cand.urls[0].rfind("bili://", 0) == 0)
			{
				BilibiliResolvedAudio biliOut;
				std::string biliErr;
				if (!ResolveBilibiliAudio(cand.urls[0], m_CancelFlag, biliOut, biliErr))
				{
					lastErr = biliErr;
					continue;
				}
				if (candTitle.empty() && !biliOut.title.empty())
				{
					candTitle = "[Roll B站] " + biliOut.title;
				}
				for (const auto &u : biliOut.candidateUrls)
				{
					if (m_CancelFlag.load(std::memory_order_acquire))
					{
						break;
					}
					httpRes = FetchUrlToMemory(u, kMaxDownloadBytes, m_CancelFlag, "https://www.bilibili.com/");
					if (httpRes.success || httpRes.tooLarge)
					{
						break;
					}
				}
			}
			else
			{
				for (const auto &u : cand.urls)
				{
					if (m_CancelFlag.load(std::memory_order_acquire))
					{
						break;
					}
					httpRes = FetchUrlToMemory(u, kMaxDownloadBytes, m_CancelFlag, cand.referer);
					if (httpRes.success || httpRes.tooLarge)
					{
						break;
					}
				}
			}

			if (m_CancelFlag.load(std::memory_order_acquire))
			{
				break;
			}

			if (!httpRes.success)
			{
				lastErr = httpRes.error;
				continue;
			}
			if (httpRes.body.size() < 1024)
			{
				lastErr = "Empty audio response";
				continue;
			}

			decoder.Close();
			std::string decErr;
			if (decoder.OpenMemory(std::move(httpRes.body), sampleRate, decErr))
			{
				decoderOpened = true;
				resolvedTitle = candTitle;
				break;
			}
			lastErr = decErr;
		}

		if (m_CancelFlag.load(std::memory_order_acquire))
		{
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			return;
		}
		if (!decoderOpened)
		{
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			emitFinish(kFinishHttpError, !lastErr.empty() ? lastErr : "All roll candidates failed");
			return;
		}
	}
	else if (url.rfind("bili://", 0) == 0)
	{
		BilibiliResolvedAudio biliOut;
		std::string biliErr;
		if (!ResolveBilibiliAudio(url, m_CancelFlag, biliOut, biliErr))
		{
			if (m_CancelFlag.load(std::memory_order_acquire))
			{
				m_Loading.store(false, std::memory_order_release);
				m_WorkerDone.store(true, std::memory_order_release);
				return;
			}
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			emitFinish(kFinishHttpError, biliErr);
			return;
		}
		resolvedTitle = biliOut.title;

		for (const auto &candUrl : biliOut.candidateUrls)
		{
			if (m_CancelFlag.load(std::memory_order_acquire))
			{
				break;
			}
			httpRes = FetchUrlToMemory(candUrl, kMaxDownloadBytes, m_CancelFlag, "https://www.bilibili.com/");
			if (httpRes.success || httpRes.tooLarge)
			{
				break;
			}
		}
	}
	else
	{
		httpRes = FetchUrlToMemory(url, kMaxDownloadBytes, m_CancelFlag);
	}
	if (m_CancelFlag.load(std::memory_order_acquire))
	{
		m_Loading.store(false, std::memory_order_release);
		m_WorkerDone.store(true, std::memory_order_release);
		return;
	}

	if (!decoderOpened)
	{
		if (!httpRes.success)
		{
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			emitFinish(httpRes.tooLarge ? kFinishTooLarge : kFinishHttpError, httpRes.error);
			return;
		}

		std::string decErr;
		if (!decoder.OpenMemory(std::move(httpRes.body), sampleRate, decErr))
		{
			m_Loading.store(false, std::memory_order_release);
			m_WorkerDone.store(true, std::memory_order_release);
			emitFinish(kFinishDecodeError, decErr);
			return;
		}
	}

	std::string encErr;
	int targetQuality = m_Quality.load(std::memory_order_acquire);
	if (!m_Encoder.Initialize(targetQuality, encErr))
	{
		m_Loading.store(false, std::memory_order_release);
		m_WorkerDone.store(true, std::memory_order_release);
		emitFinish(kFinishEncoderError, encErr);
		return;
	}
	m_Encoder.Reset();

	m_Loading.store(false, std::memory_order_release);
	m_Playing.store(true, std::memory_order_release);

	{
		std::lock_guard<std::mutex> elock(m_EventMutex);
		m_PendingEvent.hasStarted = true;
		m_PendingEvent.startedUrl = url;
		m_PendingEvent.startedTitle = resolvedTitle;
	}

	int16_t pcmFrame[VoiceEncoder::kSamplesPerFrame];
	uint8_t speexFrame[512];

	const int64_t maxTotalSamples = static_cast<int64_t>(maxSeconds) * static_cast<int64_t>(sampleRate);
	int64_t totalSamplesEncoded = 0;

	while (!m_CancelFlag.load(std::memory_order_acquire))
	{
		if (totalSamplesEncoded >= maxTotalSamples)
		{
			break;
		}

		// Backpressure so memory stays bounded
		{
			std::lock_guard<std::mutex> lock(m_QueueMutex);
			if (m_FrameQueue.size() >= kMaxBufferedFrames)
			{
				goto sleep_wait;
			}
		}

		{
			int desiredQ = m_Quality.load(std::memory_order_acquire);
			if (desiredQ != m_Encoder.GetQuality())
			{
				m_Encoder.SetQuality(desiredQ);
			}

			float vol = m_Volume.load(std::memory_order_acquire);
			int got = decoder.ReadMonoResampled(pcmFrame, VoiceEncoder::kSamplesPerFrame, vol);
			if (got <= 0)
			{
				break;
			}
			if (got < VoiceEncoder::kSamplesPerFrame)
			{
				std::memset(pcmFrame + got, 0, (VoiceEncoder::kSamplesPerFrame - got) * sizeof(int16_t));
			}

			int encodedBytes = m_Encoder.CompressFrame(pcmFrame, speexFrame, sizeof(speexFrame));
			if (encodedBytes > 0)
			{
				std::vector<uint8_t> pkt(speexFrame, speexFrame + encodedBytes);
				std::lock_guard<std::mutex> lock(m_QueueMutex);
				m_FrameQueue.push_back(std::move(pkt));
			}

			totalSamplesEncoded += VoiceEncoder::kSamplesPerFrame;
			continue;
		}

	sleep_wait:
		std::this_thread::sleep_for(std::chrono::milliseconds(15));
	}
	}
	catch (const std::exception &e)
	{
		m_Loading.store(false, std::memory_order_release);
		m_Playing.store(false, std::memory_order_release);
		m_WorkerDone.store(true, std::memory_order_release);
		emitFinish(kFinishDecodeError, std::string("Worker exception: ") + e.what());
		return;
	}
	catch (...)
	{
		m_Loading.store(false, std::memory_order_release);
		m_Playing.store(false, std::memory_order_release);
		m_WorkerDone.store(true, std::memory_order_release);
		emitFinish(kFinishDecodeError, "Unknown worker thread exception");
		return;
	}

	m_WorkerDone.store(true, std::memory_order_release);
}

void AudioStreamer::Tick(
	std::vector<std::vector<uint8_t>> &outFrames,
	StreamEvent &outEvent,
	int maxFramesPerTick)
{
	outFrames.clear();
	{
		std::lock_guard<std::mutex> elock(m_EventMutex);
		outEvent = m_PendingEvent;
		m_PendingEvent = StreamEvent{};
	}

	if (!m_Playing.load(std::memory_order_acquire))
	{
		m_ClockActive = false;
		return;
	}

	auto now = std::chrono::steady_clock::now();
	if (!m_ClockActive)
	{
		m_ClockActive = true;
		m_LastTickTime = now;
		m_FrameAccumulatorSec = 0.0;
	}
	else
	{
		double dt = std::chrono::duration<double>(now - m_LastTickTime).count();
		m_LastTickTime = now;
		// Clamp huge spikes (e.g., map load stall)
		if (dt > 0.25) dt = 0.25;
		m_FrameAccumulatorSec += dt;
	}

	const int sr = std::max(8000, m_ActiveSampleRate.load(std::memory_order_acquire));
	const double frameDurationSec = static_cast<double>(VoiceEncoder::kSamplesPerFrame) / static_cast<double>(sr);

	int dueFrames = 0;
	while (m_FrameAccumulatorSec >= frameDurationSec && dueFrames < maxFramesPerTick)
	{
		m_FrameAccumulatorSec -= frameDurationSec;
		++dueFrames;
	}

	bool queueEmptyAfter = false;
	if (dueFrames > 0)
	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		for (int i = 0; i < dueFrames && !m_FrameQueue.empty(); ++i)
		{
			outFrames.push_back(std::move(m_FrameQueue.front()));
			m_FrameQueue.pop_front();
		}
		queueEmptyAfter = m_FrameQueue.empty();
	}
	else
	{
		std::lock_guard<std::mutex> lock(m_QueueMutex);
		queueEmptyAfter = m_FrameQueue.empty();
	}

	if (queueEmptyAfter && m_WorkerDone.load(std::memory_order_acquire))
	{
		m_Playing.store(false, std::memory_order_release);
		m_ClockActive = false;
		if (!outEvent.hasFinished && !m_CancelFlag.load(std::memory_order_acquire))
		{
			outEvent.hasFinished = true;
			outEvent.finishReason = kFinishCompleted;
			outEvent.finishError.clear();
		}
	}
}
