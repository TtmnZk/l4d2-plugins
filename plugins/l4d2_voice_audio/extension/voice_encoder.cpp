#include "voice_encoder.h"

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#else
#include <dlfcn.h>
#endif

typedef void *(*CreateInterfaceFn)(const char *pName, int *pReturnCode);

VoiceEncoder::VoiceEncoder()
	: m_hModule(nullptr)
	, m_pCodec(nullptr)
	, m_Quality(5)
{
}

VoiceEncoder::~VoiceEncoder()
{
	Shutdown();
}

bool VoiceEncoder::Initialize(int quality, std::string &errOut)
{
	if (quality < 1) quality = 1;
	if (quality > 5) quality = 5;

	if (m_pCodec != nullptr)
	{
		return SetQuality(quality);
	}

	CreateInterfaceFn factory = nullptr;

#ifdef _WIN32
	const char *candidates[] = {
		"vaudio_speex.dll",
		"bin\\vaudio_speex.dll"
	};
	HMODULE mod = nullptr;
	for (const char *path : candidates)
	{
		mod = GetModuleHandleA(path);
		if (mod == nullptr)
		{
			mod = LoadLibraryA(path);
		}
		if (mod != nullptr)
		{
			break;
		}
	}
	if (mod == nullptr)
	{
		errOut = "Failed to load vaudio_speex.dll";
		return false;
	}
	m_hModule = reinterpret_cast<void *>(mod);
	factory = reinterpret_cast<CreateInterfaceFn>(GetProcAddress(mod, "CreateInterface"));
#else
	const char *candidates[] = {
		"vaudio_speex_srv.so",
		"bin/vaudio_speex_srv.so",
		"vaudio_speex.so",
		"bin/vaudio_speex.so"
	};
	void *mod = nullptr;
	for (const char *path : candidates)
	{
		mod = dlopen(path, RTLD_NOW | RTLD_NOLOAD);
		if (mod == nullptr)
		{
			mod = dlopen(path, RTLD_NOW);
		}
		if (mod != nullptr)
		{
			break;
		}
	}
	if (mod == nullptr)
	{
		const char *dlerr = dlerror();
		errOut = std::string("Failed to load vaudio_speex shared library: ") + (dlerr ? dlerr : "unknown");
		return false;
	}
	m_hModule = mod;
	factory = reinterpret_cast<CreateInterfaceFn>(dlsym(mod, "CreateInterface"));
#endif

	if (factory == nullptr)
	{
		errOut = "CreateInterface symbol not found in vaudio_speex";
		Shutdown();
		return false;
	}

	int status = 0;
	m_pCodec = reinterpret_cast<IVoiceCodec *>(factory("vaudio_speex", &status));
	if (m_pCodec == nullptr)
	{
		errOut = "CreateInterface(\"vaudio_speex\") returned null";
		Shutdown();
		return false;
	}

	if (!m_pCodec->Init(quality))
	{
		errOut = "IVoiceCodec::Init failed";
		Shutdown();
		return false;
	}

	m_Quality = quality;
	return true;
}

void VoiceEncoder::Shutdown()
{
	if (m_pCodec != nullptr)
	{
		m_pCodec->Release();
		m_pCodec = nullptr;
	}

	if (m_hModule != nullptr)
	{
#ifdef _WIN32
		FreeLibrary(reinterpret_cast<HMODULE>(m_hModule));
#else
		dlclose(m_hModule);
#endif
		m_hModule = nullptr;
	}
}

bool VoiceEncoder::SetQuality(int quality)
{
	if (quality < 1) quality = 1;
	if (quality > 5) quality = 5;

	if (m_pCodec == nullptr)
	{
		m_Quality = quality;
		return true;
	}

	if (quality == m_Quality)
	{
		return true;
	}

	if (m_pCodec->Init(quality))
	{
		m_Quality = quality;
		return true;
	}
	return false;
}

void VoiceEncoder::Reset()
{
	if (m_pCodec != nullptr)
	{
		m_pCodec->ResetState();
	}
}

int VoiceEncoder::CompressFrame(const int16_t *samples, uint8_t *outBuf, int maxOutBytes)
{
	if (m_pCodec == nullptr || samples == nullptr || outBuf == nullptr || maxOutBytes <= 0)
	{
		return -1;
	}

	return m_pCodec->Compress(
		reinterpret_cast<const char *>(samples),
		kSamplesPerFrame,
		reinterpret_cast<char *>(outBuf),
		maxOutBytes,
		false
	);
}
