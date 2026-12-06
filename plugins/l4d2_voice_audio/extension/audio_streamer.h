#ifndef _INCLUDE_AUDIO_STREAMER_H_
#define _INCLUDE_AUDIO_STREAMER_H_

#include <atomic>
#include <chrono>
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
	void WorkerLoop(uint64_t jobId, std::string url, int sampleRate, int maxSeconds);
	void JoinWorker();

	std::thread m_Worker;
	std::atomic<uint64_t> m_JobCounter;
	std::atomic<bool> m_CancelFlag;
	std::atomic<bool> m_Loading;
	std::atomic<bool> m_Playing;
	std::atomic<bool> m_WorkerDone;

	std::atomic<float> m_Volume;
	std::atomic<int> m_Quality;
	std::atomic<int> m_ActiveSampleRate;

	std::mutex m_QueueMutex;
	std::deque<std::vector<uint8_t>> m_FrameQueue;
	std::string m_LastError;

	std::mutex m_EventMutex;
	StreamEvent m_PendingEvent;

	bool m_ClockActive;
	std::chrono::steady_clock::time_point m_LastTickTime;
	double m_FrameAccumulatorSec;

	VoiceEncoder m_Encoder;
};

#endif // _INCLUDE_AUDIO_STREAMER_H_
