#ifndef _INCLUDE_AUDIO_DECODER_H_
#define _INCLUDE_AUDIO_DECODER_H_

#include <cstdint>
#include <string>
#include <vector>
#include "speex_resampler.h"

/**
 * Decodes in-memory MP3, OGG Vorbis, or MP4/M4S AAC audio into 16-bit mono PCM
 * chunks resampled to the target sample rate (e.g. 11025 Hz for L4D2 vaudio_speex).
 */
class AudioDecoder
{
public:
	struct AacSampleSlice
	{
		size_t offset;
		size_t size;
	};

	AudioDecoder();
	~AudioDecoder();

	bool OpenMemory(std::vector<uint8_t> &&encodedBytes, int targetSampleRate, std::string &errOut);
	void Close();

	/**
	 * Reads up to maxOutSamples of mono int16 PCM at targetSampleRate, applying volume.
	 * Returns number of samples produced (0 on EOF, -1 on error).
	 */
	int ReadMonoResampled(int16_t *outSamples, int maxOutSamples, float volume);

	bool IsOpen() const { return m_Type != Format_None; }

private:
	enum FormatType
	{
		Format_None = 0,
		Format_MP3,
		Format_OGG,
		Format_MP4_AAC
	};

	bool OpenMp4Aac(std::string &errOut);
	int ReadDecodedMonoChunk(int16_t *outMono, int maxFrames);

	FormatType m_Type;
	std::vector<uint8_t> m_Data;
	void *m_Mp3;
	void *m_Vorbis;
	void *m_Aac;

	std::vector<AacSampleSlice> m_AacSamples;
	size_t m_AacSampleIndex;
	std::vector<int16_t> m_AacCarry;
	size_t m_AacCarryPos;

	int m_SrcSampleRate;
	int m_SrcChannels;
	int m_TargetSampleRate;

	std::vector<int16_t> m_ScratchInterleaved;
	SpeexResamplerState *m_Resampler = nullptr;
	std::vector<float> m_Input;
	size_t m_InputPos = 0;
	int m_FilterRate = 0;
	bool m_Eof = false;
};

#endif // _INCLUDE_AUDIO_DECODER_H_
