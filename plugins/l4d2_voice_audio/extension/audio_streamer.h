#ifndef _INCLUDE_AUDIO_STREAMER_H_
#define _INCLUDE_AUDIO_STREAMER_H_

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "voice_encoder.h"

enum FinishReason
{
	kFinishCompleted = 0,
	kFinishStopped = 1,
	kFinishHttpError = 2,
	kFinishDecodeError = 3,
	kFinishEncoderError = 4,
	kFinishTooLarge = 5
};

struct StreamEvent
{
	bool hasStarted = false;
	std::string startedUrl;
	std::string startedTitle;

	bool hasFinished = false;
	FinishReason finishReason = kFinishCompleted;
	std::string finishError;
};

/**
 * Manages asynchronous HTTP download, PCM decoding, Speex encoding,
 * and frame-paced delivery to the main game thread.
 */
class AudioStreamer
{
public:
	AudioStreamer();
	~AudioStreamer();

	bool Start(const std::string &url, float volume, int sampleRate, int maxSeconds);
	void Stop();
	void Shutdown();

	bool IsPlaying() const { return m_Playing.load(std::memory_order_acquire); }
	bool IsLoading() const { return m_Loading.load(std::memory_order_acquire); }

	void SetVolume(float volume);
	float GetVolume() const { return m_Volume.load(std::memory_order_acquire); }

	void SetCodecQuality(int quality);
	std::string GetLastError();

	/**
	 * Called on the game thread each tick. Collects up to maxFrames due Speex
	 * frames based on elapsed wall-clock time and returns pending lifecycle events.
	 */
	void Tick(
		std::vector<std::vector<uint8_t>> &outFrames,
		StreamEvent &outEvent,
		int maxFramesPerTick = 4
	);

private:
	struct Job
	{
		std::string url;
		int maxSeconds;
	};
	void WorkerLoop();
	void Encode(const Job &job);
	void ResetLocked();
	void FinishLocked(FinishReason reason, const std::string &error = {});

	std::thread m_Worker;
	std::atomic<bool> m_CancelFlag{false};
	std::atomic<bool> m_Loading{false};
	std::atomic<bool> m_Playing{false};
	std::atomic<float> m_Volume{0.7f};
	std::atomic<int> m_Quality{5};

	std::mutex m_Mutex;
	std::condition_variable m_Wake;
	Job m_Next{};
	bool m_Shutdown = false;
	bool m_WorkerDone = false;
	std::deque<std::vector<uint8_t>> m_FrameQueue;
	std::string m_LastError;
	StreamEvent m_PendingEvent;
	std::chrono::steady_clock::time_point m_LastTickTime;
	bool m_ClockActive = false;
	double m_FrameAccumulatorSec = 0;
	VoiceEncoder m_Encoder;
};

#endif
