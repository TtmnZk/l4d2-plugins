#ifndef _INCLUDE_VOICE_AUDIO_EXTENSION_H_
#define _INCLUDE_VOICE_AUDIO_EXTENSION_H_

#include "smsdk_ext.h"

class VoiceAudioExtension : public SDKExtension
{
public:
	bool SDK_OnLoad(char *error, size_t maxlen, bool late) override;
	void SDK_OnUnload() override;
	void SDK_OnAllLoaded() override;

#if defined SMEXT_CONF_METAMOD
	bool SDK_OnMetamodLoad(ISmmAPI *ismm, char *error, size_t maxlen, bool late) override;
	bool SDK_OnMetamodUnload(char *error, size_t maxlen) override;
#endif

	void Hook_GameFrame(bool simulating);
};

extern VoiceAudioExtension g_VoiceAudioExt;

#endif // _INCLUDE_VOICE_AUDIO_EXTENSION_H_
