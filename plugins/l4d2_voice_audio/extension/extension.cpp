#include "extension.h"

#include <cstring>
#include <string>
#include <vector>

#include "eiface.h"
#include "inetchannel.h"

#include "audio_streamer.h"
#include "voice_netmsg.h"

VoiceAudioExtension g_VoiceAudioExt;
SMEXT_LINK(&g_VoiceAudioExt);

SH_DECL_HOOK1_void(IServerGameDLL, GameFrame, SH_NOATTRIB, 0, bool);

namespace
{
	AudioStreamer g_Streamer;
	bool g_ClientMuted[65];

	IForward *g_FwdPlaybackStarted = nullptr;
	IForward *g_FwdPlaybackFinished = nullptr;

	// Never interleave music with a human microphone. Prefer an in-game bot.
	int SelectSenderSlot()
	{
		int vacant = -1;
		for (int i = 1; i <= playerhelpers->GetMaxClients(); ++i)
		{
			auto *player = playerhelpers->GetGamePlayer(i);
			if (!player || !player->IsConnected()) vacant = i - 1;
			else if (player->IsFakeClient() && player->IsInGame()) return i - 1;
		}
		return vacant;
	}

	void BroadcastEncodedFrame(const std::vector<uint8_t> &frameBytes, int sender)
	{
		if (engine == nullptr || frameBytes.empty() || frameBytes.size() > 512)
		{
			return;
		}

		const int maxClients = playerhelpers->GetMaxClients();
		const int bitLen = static_cast<int>(frameBytes.size()) * 8;

		for (int i = 1; i <= maxClients; ++i)
		{
			if (i <= 64 && g_ClientMuted[i])
			{
				continue;
			}

			IGamePlayer *player = playerhelpers->GetGamePlayer(i);
			if (player == nullptr || !player->IsConnected() || !player->IsInGame() || player->IsFakeClient())
			{
				continue;
			}

			INetChannelInfo *netInfo = engine->GetPlayerNetInfo(i);
			if (netInfo == nullptr)
			{
				continue;
			}

			INetChannel *netChan = static_cast<INetChannel *>(netInfo);
			if (netChan->IsTimingOut())
			{
				continue;
			}

			CVoiceDataMessage msg;
			msg.m_nFromClient = sender;
			msg.m_bProximity = false;
			msg.m_nLengthBits = bitLen;
			msg.m_pData = frameBytes.data();

			netChan->SendNetMsg(*reinterpret_cast<INetMessage *>(&msg), false, true);
		}
	}
} // namespace

// ----------------------------------------------------------------------------
// SourcePawn Natives
// ----------------------------------------------------------------------------

static cell_t Native_PlayURL(IPluginContext *pContext, const cell_t *params)
{
	char *url = nullptr;
	pContext->LocalToString(params[1], &url);

	float volume = sp_ctof(params[2]);
	int sampleRate = params[3];
	int maxSeconds = params[4];

	return g_Streamer.Start(url ? url : "", volume, sampleRate, maxSeconds) ? 1 : 0;
}

static cell_t Native_Stop(IPluginContext *, const cell_t *)
{
	g_Streamer.Stop();
	return 0;
}

static cell_t Native_IsPlaying(IPluginContext *, const cell_t *)
{
	return g_Streamer.IsPlaying() ? 1 : 0;
}

static cell_t Native_IsLoading(IPluginContext *, const cell_t *)
{
	return g_Streamer.IsLoading() ? 1 : 0;
}

static cell_t Native_SetVolume(IPluginContext *, const cell_t *params)
{
	g_Streamer.SetVolume(sp_ctof(params[1]));
	return 0;
}

static cell_t Native_GetVolume(IPluginContext *, const cell_t *)
{
	return sp_ftoc(g_Streamer.GetVolume());
}

static cell_t Native_SetClientMute(IPluginContext *pContext, const cell_t *params)
{
	int client = params[1];
	bool mute = (params[2] != 0);

	if (client < 1 || client > 64)
	{
		return pContext->ThrowNativeError("Invalid client index %d", client);
	}

	g_ClientMuted[client] = mute;
	return 0;
}

static cell_t Native_GetClientMute(IPluginContext *pContext, const cell_t *params)
{
	int client = params[1];
	if (client < 1 || client > 64)
	{
		return pContext->ThrowNativeError("Invalid client index %d", client);
	}
	return g_ClientMuted[client] ? 1 : 0;
}

static cell_t Native_SetCodecQuality(IPluginContext *, const cell_t *params)
{
	g_Streamer.SetCodecQuality(params[1]);
	return 0;
}

static cell_t Native_GetLastError(IPluginContext *pContext, const cell_t *params)
{
	std::string err = g_Streamer.GetLastError();
	pContext->StringToLocal(params[1], static_cast<size_t>(params[2]), err.c_str());
	return 0;
}

const sp_nativeinfo_t g_VoiceAudioNatives[] = {
	{ "VoiceAudio_PlayURL",         Native_PlayURL },
	{ "VoiceAudio_Stop",            Native_Stop },
	{ "VoiceAudio_IsPlaying",       Native_IsPlaying },
	{ "VoiceAudio_IsLoading",       Native_IsLoading },
	{ "VoiceAudio_SetVolume",       Native_SetVolume },
	{ "VoiceAudio_GetVolume",       Native_GetVolume },
	{ "VoiceAudio_SetClientMute",   Native_SetClientMute },
	{ "VoiceAudio_GetClientMute",   Native_GetClientMute },
	{ "VoiceAudio_SetCodecQuality", Native_SetCodecQuality },
	{ "VoiceAudio_GetLastError",    Native_GetLastError },
	{ nullptr, nullptr }
};

// ----------------------------------------------------------------------------
// Extension Lifecycle
// ----------------------------------------------------------------------------

bool VoiceAudioExtension::SDK_OnLoad(char *error, size_t maxlen, bool late)
{
	(void)error;
	(void)maxlen;
	(void)late;

	std::memset(g_ClientMuted, 0, sizeof(g_ClientMuted));

	sharesys->AddNatives(myself, g_VoiceAudioNatives);
	sharesys->RegisterLibrary(myself, "voice_audio");

	g_FwdPlaybackStarted = forwards->CreateForward(
		"VoiceAudio_OnPlaybackStarted",
		ET_Ignore,
		2,
		nullptr,
		Param_String,
		Param_String
	);
	g_FwdPlaybackFinished = forwards->CreateForward(
		"VoiceAudio_OnPlaybackFinished",
		ET_Ignore,
		2,
		nullptr,
		Param_Cell,
		Param_String
	);

	return true;
}

void VoiceAudioExtension::SDK_OnAllLoaded()
{
}

void VoiceAudioExtension::SDK_OnUnload()
{
	g_Streamer.Shutdown();

	if (g_FwdPlaybackStarted != nullptr)
	{
		forwards->ReleaseForward(g_FwdPlaybackStarted);
		g_FwdPlaybackStarted = nullptr;
	}
	if (g_FwdPlaybackFinished != nullptr)
	{
		forwards->ReleaseForward(g_FwdPlaybackFinished);
		g_FwdPlaybackFinished = nullptr;
	}
}

bool VoiceAudioExtension::SDK_OnMetamodLoad(ISmmAPI *ismm, char *error, size_t maxlen, bool late)
{
	(void)late;

	GET_V_IFACE_CURRENT(GetEngineFactory, engine, IVEngineServer, INTERFACEVERSION_VENGINESERVER);
	GET_V_IFACE_ANY(GetServerFactory, gamedll, IServerGameDLL, INTERFACEVERSION_SERVERGAMEDLL);

	SH_ADD_HOOK(IServerGameDLL, GameFrame, gamedll, SH_MEMBER(this, &VoiceAudioExtension::Hook_GameFrame), true);
	return true;
}

bool VoiceAudioExtension::SDK_OnMetamodUnload(char *error, size_t maxlen)
{
	(void)error;
	(void)maxlen;

	SH_REMOVE_HOOK(IServerGameDLL, GameFrame, gamedll, SH_MEMBER(this, &VoiceAudioExtension::Hook_GameFrame), true);
	return true;
}

void VoiceAudioExtension::Hook_GameFrame(bool simulating)
{
	(void)simulating;

	std::vector<std::vector<uint8_t>> frames;
	StreamEvent ev;
	const int sender = g_Streamer.IsPlaying() ? SelectSenderSlot() : -1;
	g_Streamer.Tick(frames, ev, sender < 0 ? 0 : 4);

	if (ev.hasStarted && g_FwdPlaybackStarted != nullptr)
	{
		g_FwdPlaybackStarted->PushString(ev.startedUrl.c_str());
		g_FwdPlaybackStarted->PushString(ev.startedTitle.c_str());
		g_FwdPlaybackStarted->Execute(nullptr);
	}

	for (const auto &pkt : frames)
	{
		BroadcastEncodedFrame(pkt, sender);
	}

	if (ev.hasFinished && g_FwdPlaybackFinished != nullptr)
	{
		g_FwdPlaybackFinished->PushCell(static_cast<cell_t>(ev.finishReason));
		g_FwdPlaybackFinished->PushString(ev.finishError.c_str());
		g_FwdPlaybackFinished->Execute(nullptr);
	}
}
