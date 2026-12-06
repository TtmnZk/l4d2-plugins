#ifndef _INCLUDE_VOICE_ENCODER_H_
#define _INCLUDE_VOICE_ENCODER_H_

#include <cstdint>
#include <string>

// Minimal Valve IVoiceCodec interface matching vaudio_speex (CreateInterface("vaudio_speex"))
class IVoiceCodec
{
protected:
	virtual ~IVoiceCodec() {}

public:
	virtual bool Init(int quality) = 0;
	virtual void Release() = 0;
	virtual int Compress(const char *pUncompressedBytes, int nSamples, char *pCompressed, int maxCompressedBytes, bool bFinal) = 0;
	virtual int Decompress(const char *pCompressed, int compressedBytes, char *pUncompressed, int maxUncompressedBytes) = 0;
	virtual bool ResetState() = 0;
};

/**
 * Loads L4D2's bundled vaudio_speex module and encodes 16-bit mono PCM into
 * engine-native Speex voice packets.
 */
class VoiceEncoder
{
public:
	static constexpr int kSamplesPerFrame = 160;

	VoiceEncoder();
	~VoiceEncoder();

	bool Initialize(int quality, std::string &errOut);
	void Shutdown();
	bool SetQuality(int quality);
	void Reset();

	bool IsInitialized() const { return m_pCodec != nullptr; }
	int GetQuality() const { return m_Quality; }

	/**
	 * Compresses exactly kSamplesPerFrame (160) signed 16-bit mono samples.
	 * Returns encoded byte count, or -1 on failure.
	 */
	int CompressFrame(const int16_t *samples, uint8_t *outBuf, int maxOutBytes);

private:
	void *m_hModule;
	IVoiceCodec *m_pCodec;
	int m_Quality;
};

#endif // _INCLUDE_VOICE_ENCODER_H_
