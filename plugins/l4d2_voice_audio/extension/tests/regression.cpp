// Feed real encoded fixtures to the decoder. Stub networking so the timing
// and cancellation tests cannot depend on the public music services.
#include "audio_decoder.h"
#include "audio_streamer.h"
#include "bilibili_resolver.h"
#include "http_fetcher.h"
#include "roll_resolver.h"
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <stdexcept>
#ifdef _WIN32
#include <windows.h>
#endif

using namespace std::chrono_literals;
static std::atomic<bool> fetching{false};
static std::vector<uint8_t> sample;

static void Check(bool ok, const char *message)
{
	if (!ok) throw std::runtime_error(message);
}

bool ValidateRollUri(const std::string &, std::string &) { return false; }
bool ValidateExternalHttpUrl(const std::string &, std::string &) { return true; }
bool ResolveRollCandidates(const std::string &, const std::atomic<bool> &, std::vector<RollCandidate> &, std::string &) { return false; }
bool ResolveBilibiliAudio(const std::string &, const std::atomic<bool> &, BilibiliResolvedAudio &, std::string &) { return false; }

HttpFetchResult FetchUrlToMemory(const std::string &name, size_t, const std::atomic<bool> &cancel,
	const std::string &, const std::string &)
{
	HttpFetchResult result;
	if (name == "slow")
	{
		fetching = true;
		for (int i = 0; i < 1000 && !cancel; i++) std::this_thread::sleep_for(1ms);
		std::this_thread::sleep_for(250ms);
		result.error = "stale request";
	}
	else
	{
		result.success = true;
		result.body = sample;
	}
	return result;
}

static double Decode(const char *path)
{
	std::ifstream in(path, std::ios::binary);
	sample.assign(std::istreambuf_iterator<char>(in), {});
	AudioDecoder decoder;
	std::string error;
	if (!decoder.OpenMemory(std::vector<uint8_t>(sample), 11025, error))
		throw std::runtime_error(error);
	int16_t pcm[160];
	int total = 0;
	double power = 0;
	for (;;)
	{
		int got = decoder.ReadMonoResampled(pcm, 160, 0.7f);
		Check(got >= 0 && total < 30000, "decode failed");
		if (!got) break;
		for (int i = 0; i < got; i++, total++)
			if (total >= 5000 && total < 16025) power += double(pcm[i]) * pcm[i];
	}
	Check(std::abs(total - 22050) < 800, "duration mismatch");
	double rms = std::sqrt(power / 11025);
	std::printf("%s: %d samples, RMS %.3f\n", path, total, rms);
	return rms;
}

int main(int argc, char **argv)
try
{
	Check(argc >= 5, "Expected 2s 9k MP3, 1k OGG, 1k M4A, 1k MP3, optionally L4D2 bin");
	Check(Decode(argv[1]) < 20, "9 kHz alias");
	for (int i = 2; i <= 4; ++i) Check(Decode(argv[i]) > 1000, "1 kHz passband");

	AudioStreamer player;
	Check(player.Start("slow", .7f, 11025, 10), "start");
	for (int i = 0; i < 500 && !fetching; i++) std::this_thread::sleep_for(1ms);
	Check(fetching, "worker missing");
	auto start = std::chrono::steady_clock::now();
	player.Stop();
	for (int i = 0; i < 50; i++)
	{
		Check(player.Start("slow", .7f, 11025, 10), "restart");
		player.Stop();
	}
	Check(std::chrono::steady_clock::now() - start < 100ms, "blocking stop");
	std::vector<std::vector<uint8_t>> frames;
	StreamEvent event;
	player.Tick(frames, event, 4);
	Check(!event.hasStarted && event.hasFinished && event.finishReason == kFinishStopped, "wrong stop event");
#ifdef _WIN32
	if (argc > 5)
	{
		SetDllDirectoryA(argv[5]);
		HMODULE dll = LoadLibraryA("vaudio_speex.dll");
		Check(dll != nullptr, "game codec missing");
		Check(player.Start("next", .7f, 22050, 10), "start after cancel");
		for (int i = 0; i < 2000 && player.IsLoading(); ++i) std::this_thread::sleep_for(1ms);
		Check(player.IsPlaying(), "no playback");
		player.Tick(frames, event, 0);
		Check(frames.empty() && !event.hasStarted, "missing sender should pause");
		int packets = 0, starts = 0;
		auto first = std::chrono::steady_clock::now();
		do
		{
			player.Tick(frames, event, 4);
			if (event.hasStarted)
			{
				Check(event.startedUrl == "next", "stale start");
				++starts;
			}
			for (const auto &frame : frames) Check(frame.size() == 38, "frame size");
			packets += static_cast<int>(frames.size());
			Check(std::chrono::steady_clock::now() - first < 4s, "playback timeout");
			std::this_thread::sleep_for(33ms);
		} while (!event.hasFinished);
		Check(event.finishReason == kFinishCompleted && starts == 1 && packets >= 137 && packets <= 142, "frame count");
		Check(std::chrono::steady_clock::now() - first >= 1900ms, "voice clock too fast");
		player.Shutdown();
		Check(GetModuleHandleA("vaudio_speex.dll") == dll, "borrowed module was unloaded");
		FreeLibrary(dll);
		std::printf("%d frames, reference preserved\n", packets);
	}
#endif
	player.Shutdown();
	player.Tick(frames, event, 4);
	Check(!event.hasStarted && !event.hasFinished && frames.empty(), "stale worker event");
	std::puts("PASS");
	return 0;
}
catch (const std::exception &error)
{
	std::fprintf(stderr, "FAIL: %s\n", error.what());
	return 1;
}
