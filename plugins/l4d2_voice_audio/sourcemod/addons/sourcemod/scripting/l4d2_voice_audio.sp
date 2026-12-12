#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <voice_audio>

#undef REQUIRE_PLUGIN
#include <clientprefs>
#define REQUIRE_PLUGIN

#define PLUGIN_VERSION "1.4.0"

enum struct TrackInfo
{
	char url[512];
	char title[128];
	char requesterName[MAX_NAME_LENGTH];
	int requesterUserId;
}

ConVar g_cvEnable;
ConVar g_cvVolume;
ConVar g_cvSampleRate;
ConVar g_cvQuality;
ConVar g_cvMaxSeconds;
ConVar g_cvMaxQueue;
ConVar g_cvCooldown;
ConVar g_cvAllowDirect;
ConVar g_cvOsuUrl;
ConVar g_cvNeteaseUrl;
ConVar g_cvSkipRatio;
ConVar g_cvVoiceTip;

ArrayList g_Queue;
TrackInfo g_CurrentTrack;
bool g_bHasActiveTrack = false;
bool g_bExtensionReady = false;
bool g_bClientPrefsLoaded = false;
Handle g_hMuteCookie = null;

bool g_bClientMuted[MAXPLAYERS + 1];
bool g_bSkipVoted[MAXPLAYERS + 1];
int g_iLastRequestTime[MAXPLAYERS + 1];
bool g_bTipShown[MAXPLAYERS + 1];

public Plugin myinfo =
{
	name = "[L4D2] Voice Audio Streamer",
	author = "L4D2 VoiceAudio",
	description = "Stream NetEase Cloud Music, osu! previews, Bilibili audio, and MP3/OGG URLs through L4D2 voice chat",
	version = PLUGIN_VERSION,
	url = "https://github.com/TtmnZk/l4d2-voice-audio"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	MarkNativeAsOptional("RegClientCookie");
	MarkNativeAsOptional("GetClientCookie");
	MarkNativeAsOptional("SetClientCookie");
	MarkNativeAsOptional("AreClientCookiesCached");
	return APLRes_Success;
}

public void OnPluginStart()
{
	LoadTranslations("l4d2_voice_audio.phrases");

	CreateConVar("sm_voiceaudio_version", PLUGIN_VERSION, "L4D2 Voice Audio plugin version", FCVAR_NOTIFY | FCVAR_DONTRECORD);
	g_cvEnable = CreateConVar("sm_voiceaudio_enable", "1", "Enable/disable L4D2 Voice Audio plugin (0/1)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvVolume = CreateConVar("sm_voiceaudio_volume", "0.70", "Default playback volume multiplier (0.05 - 2.0)", FCVAR_NONE, true, 0.05, true, 2.0);
	g_cvSampleRate = CreateConVar("sm_voiceaudio_samplerate", "11025", "Stock voice clock (fixed 11025 Hz)", FCVAR_NONE, true, 11025.0, true, 11025.0);
	g_cvQuality = CreateConVar("sm_voiceaudio_quality", "5", "vaudio_speex compression quality (1 - 5)", FCVAR_NONE, true, 1.0, true, 5.0);
	g_cvMaxSeconds = CreateConVar("sm_voiceaudio_max_seconds", "300", "Maximum playback duration per track in seconds (10 - 1800)", FCVAR_NONE, true, 10.0, true, 1800.0);
	g_cvMaxQueue = CreateConVar("sm_voiceaudio_max_queue", "10", "Maximum number of queued tracks (1 - 50)", FCVAR_NONE, true, 1.0, true, 50.0);
	g_cvCooldown = CreateConVar("sm_voiceaudio_cooldown", "5", "Cooldown between requests per player in seconds (0 - 120)", FCVAR_NONE, true, 0.0, true, 120.0);
	g_cvAllowDirect = CreateConVar("sm_voiceaudio_allow_direct", "1", "Who can use !play <url>: 0=Disabled, 1=Admins only, 2=All players", FCVAR_NONE, true, 0.0, true, 2.0);
	g_cvOsuUrl = CreateConVar("sm_voiceaudio_osu_url", "https://b.ppy.sh/preview/%s.mp3", "osu! beatmapset preview URL template (%s = beatmapset_id)", FCVAR_NONE);
	g_cvNeteaseUrl = CreateConVar("sm_voiceaudio_netease_url", "https://music.163.com/song/media/outer/url?id=%s.mp3", "NetEase Cloud Music audio URL template (%s = song_id)", FCVAR_NONE);
	g_cvSkipRatio = CreateConVar("sm_voiceaudio_skip_ratio", "0.50", "Fraction of unmuted human players required to vote-skip (0.1 - 1.0)", FCVAR_NONE, true, 0.1, true, 1.0);
	g_cvVoiceTip = CreateConVar("sm_voiceaudio_voice_tip", "1", "Remind players on join about enabling in-game voice volume (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);

	g_cvEnable.AddChangeHook(OnConVarChanged);
	g_cvVolume.AddChangeHook(OnConVarChanged);
	g_cvQuality.AddChangeHook(OnConVarChanged);

	AutoExecConfig(true, "l4d2_voice_audio");

	g_Queue = new ArrayList(sizeof(TrackInfo));

	RegConsoleCmd("sm_osu", Cmd_PlayOsu, "Play an osu! beatmapset preview by ID or URL");
	RegConsoleCmd("sm_wy", Cmd_PlayNetease, "Play a NetEase Cloud Music track by ID or URL");
	RegConsoleCmd("sm_163", Cmd_PlayNetease, "Play a NetEase Cloud Music track by ID or URL");
	RegConsoleCmd("sm_netease", Cmd_PlayNetease, "Play a NetEase Cloud Music track by ID or URL");
	RegConsoleCmd("sm_bili", Cmd_PlayBili, "Play Bilibili audio by BV/av ID or URL");
	RegConsoleCmd("sm_bv", Cmd_PlayBili, "Play Bilibili audio by BV/av ID or URL");
	RegConsoleCmd("sm_bilibili", Cmd_PlayBili, "Play Bilibili audio by BV/av ID or URL");
	RegConsoleCmd("sm_roll", Cmd_Roll, "Play a random track from osu!, NetEase, or Bilibili");
	RegConsoleCmd("sm_play", Cmd_PlayDirect, "Play a direct HTTP/HTTPS MP3, OGG, or M4A URL");
	RegConsoleCmd("sm_skip", Cmd_Skip, "Skip or vote-skip the current track");
	RegConsoleCmd("sm_queue", Cmd_Queue, "Show current track and queue");
	RegConsoleCmd("sm_muteradio", Cmd_ToggleMute, "Mute or unmute voice audio playback for yourself");
	RegConsoleCmd("sm_nomusic", Cmd_ToggleMute, "Mute or unmute voice audio playback for yourself");
	RegConsoleCmd("sm_radiohelp", Cmd_Help, "Show Voice Audio commands");

	RegAdminCmd("sm_stop", Cmd_Stop, ADMFLAG_GENERIC, "Stop playback and clear the queue");
	RegAdminCmd("sm_vol", Cmd_Volume, ADMFLAG_GENERIC, "Adjust playback volume (0.05 - 2.0)");
}

public void OnAllPluginsLoaded()
{
	g_bExtensionReady = (GetFeatureStatus(FeatureType_Native, "VoiceAudio_PlayURL") == FeatureStatus_Available);
	if (!g_bExtensionReady)
	{
		LogError("[L4D2 Voice Audio] Required extension 'voice_audio.ext' is not loaded!");
	}

	g_bClientPrefsLoaded = LibraryExists("clientprefs");
	if (g_bClientPrefsLoaded && g_hMuteCookie == null)
	{
		g_hMuteCookie = RegClientCookie("l4d2_voice_audio_mute", "Mute state for L4D2 Voice Audio", CookieAccess_Protected);
	}
}

public void OnLibraryAdded(const char[] name)
{
	if (StrEqual(name, "clientprefs"))
	{
		g_bClientPrefsLoaded = true;
		if (g_hMuteCookie == null)
		{
			g_hMuteCookie = RegClientCookie("l4d2_voice_audio_mute", "Mute state for L4D2 Voice Audio", CookieAccess_Protected);
		}
	}
}

public void OnLibraryRemoved(const char[] name)
{
	if (StrEqual(name, "clientprefs"))
	{
		g_bClientPrefsLoaded = false;
	}
}

public void OnConfigsExecuted()
{
	if (g_bExtensionReady)
	{
		VoiceAudio_SetVolume(g_cvVolume.FloatValue);
		VoiceAudio_SetCodecQuality(g_cvQuality.IntValue);
	}
}

public void OnConVarChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!g_bExtensionReady)
	{
		return;
	}

	if (convar == g_cvEnable && !g_cvEnable.BoolValue)
	{
		StopAndClearQueue();
	}
	else if (convar == g_cvVolume)
	{
		VoiceAudio_SetVolume(g_cvVolume.FloatValue);
	}
	else if (convar == g_cvQuality)
	{
		VoiceAudio_SetCodecQuality(g_cvQuality.IntValue);
	}
}

public void OnClientPutInServer(int client)
{
	g_bClientMuted[client] = false;
	g_bSkipVoted[client] = false;
	g_iLastRequestTime[client] = 0;
	g_bTipShown[client] = false;

	if (IsValidHuman(client))
	{
		if (g_bClientPrefsLoaded && g_hMuteCookie != null && AreClientCookiesCached(client))
		{
			SyncMuteFromCookie(client);
		}
		else if (g_bExtensionReady)
		{
			VoiceAudio_SetClientMute(client, false);
		}

		if (g_cvVoiceTip.BoolValue)
		{
			CreateTimer(12.0, Timer_ShowVoiceTip, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
		}
	}
}

public void OnClientCookiesCached(int client)
{
	if (IsValidHuman(client) && g_hMuteCookie != null)
	{
		SyncMuteFromCookie(client);
	}
}

public void OnClientDisconnect(int client)
{
	g_bClientMuted[client] = false;
	g_bSkipVoted[client] = false;
	g_iLastRequestTime[client] = 0;
	g_bTipShown[client] = false;

	if (g_bExtensionReady)
	{
		VoiceAudio_SetClientMute(client, false);
	}
}

public void OnMapEnd()
{
	StopAndClearQueue();
}

public void OnPluginEnd()
{
	StopAndClearQueue();
}

public Action Timer_ShowVoiceTip(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!IsValidHuman(client) || g_bTipShown[client] || !g_cvEnable.BoolValue)
	{
		return Plugin_Stop;
	}

	g_bTipShown[client] = true;
	ReplyTranslated(client, "Join_Voice_Tip");
	return Plugin_Stop;
}

// ----------------------------------------------------------------------------
// Commands
// ----------------------------------------------------------------------------

public Action Cmd_PlayOsu(int client, int args)
{
	if (!CheckPreconditions(client))
	{
		return Plugin_Handled;
	}

	if (args < 1)
	{
		ReplyTranslated(client, "Usage_Osu");
		return Plugin_Handled;
	}

	char firstArg[64];
	GetCmdArg(1, firstArg, sizeof(firstArg));
	TrimQuotesAndWhitespace(firstArg);

	if (IsRollKeyword(firstArg))
	{
		char tag[96];
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 0, tag);
		return Plugin_Handled;
	}

	char rawArg[512];
	GetCmdArgString(rawArg, sizeof(rawArg));
	TrimQuotesAndWhitespace(rawArg);

	char beatmapsetId[32];
	if (!ExtractOsuBeatmapsetId(rawArg, beatmapsetId, sizeof(beatmapsetId)))
	{
		ReplyTranslated(client, "Invalid_Osu_Input");
		return Plugin_Handled;
	}

	char urlTemplate[256];
	g_cvOsuUrl.GetString(urlTemplate, sizeof(urlTemplate));

	TrackInfo track;
	Format(track.url, sizeof(track.url), urlTemplate, beatmapsetId);
	Format(track.title, sizeof(track.title), "osu! #%s", beatmapsetId);
	EnqueueTrack(client, track);
	return Plugin_Handled;
}

public Action Cmd_PlayNetease(int client, int args)
{
	if (!CheckPreconditions(client))
	{
		return Plugin_Handled;
	}

	if (args < 1)
	{
		ReplyTranslated(client, "Usage_Netease");
		return Plugin_Handled;
	}

	char firstArg[64];
	GetCmdArg(1, firstArg, sizeof(firstArg));
	TrimQuotesAndWhitespace(firstArg);

	if (IsRollKeyword(firstArg))
	{
		char tag[96];
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 1, tag);
		return Plugin_Handled;
	}

	char rawArg[512];
	GetCmdArgString(rawArg, sizeof(rawArg));
	TrimQuotesAndWhitespace(rawArg);

	char songId[32];
	if (!ExtractNeteaseSongId(rawArg, songId, sizeof(songId)))
	{
		ReplyTranslated(client, "Invalid_Netease_Input");
		return Plugin_Handled;
	}

	char urlTemplate[256];
	g_cvNeteaseUrl.GetString(urlTemplate, sizeof(urlTemplate));

	TrackInfo track;
	Format(track.url, sizeof(track.url), urlTemplate, songId);
	Format(track.title, sizeof(track.title), "网易云 #%s", songId);
	EnqueueTrack(client, track);
	return Plugin_Handled;
}

public Action Cmd_PlayBili(int client, int args)
{
	if (!CheckPreconditions(client))
	{
		return Plugin_Handled;
	}

	if (args < 1)
	{
		ReplyTranslated(client, "Usage_Bili");
		return Plugin_Handled;
	}

	char arg1[512];
	GetCmdArg(1, arg1, sizeof(arg1));
	TrimQuotesAndWhitespace(arg1);

	if (IsRollKeyword(arg1))
	{
		char tag[96];
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 2, tag);
		return Plugin_Handled;
	}

	int pageArg = 0;
	if (args >= 2)
	{
		char arg2[16];
		GetCmdArg(2, arg2, sizeof(arg2));
		pageArg = StringToInt(arg2);
	}

	TrackInfo track;
	if (!BuildBiliVirtualUri(arg1, pageArg, track.url, sizeof(track.url), track.title, sizeof(track.title)))
	{
		ReplyTranslated(client, "Invalid_Bili_Input");
		return Plugin_Handled;
	}

	EnqueueTrack(client, track);
	return Plugin_Handled;
}

public Action Cmd_Roll(int client, int args)
{
	if (!CheckPreconditions(client))
	{
		return Plugin_Handled;
	}

	if (args < 1)
	{
		EnqueueRollTrack(client, GetRandomInt(0, 2));
		return Plugin_Handled;
	}

	char site[64];
	GetCmdArg(1, site, sizeof(site));
	TrimQuotesAndWhitespace(site);

	if (StrEqual(site, "help", false) || StrEqual(site, "?", false))
	{
		ReplyTranslated(client, "Usage_Roll");
		return Plugin_Handled;
	}

	char tag[96];
	if (StrEqual(site, "osu", false))
	{
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 0, tag);
	}
	else if (StrEqual(site, "wy", false) || StrEqual(site, "163", false) || StrEqual(site, "netease", false))
	{
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 1, tag);
	}
	else if (StrEqual(site, "bili", false) || StrEqual(site, "bv", false) || StrEqual(site, "bilibili", false))
	{
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, 2, tag);
	}
	else if (StrEqual(site, "any", false) || StrEqual(site, "all", false) || StrEqual(site, "random", false))
	{
		GetRemainingCmdArgs(2, args, tag, sizeof(tag));
		EnqueueRollTrack(client, GetRandomInt(0, 2), tag);
	}
	else
	{
		GetRemainingCmdArgs(1, args, tag, sizeof(tag));
		EnqueueRollTrack(client, GetRandomInt(0, 2), tag);
	}
	return Plugin_Handled;
}

public Action Cmd_PlayDirect(int client, int args)
{
	if (!CheckPreconditions(client))
	{
		return Plugin_Handled;
	}

	int mode = g_cvAllowDirect.IntValue;
	if (mode == 0 || (mode == 1 && !IsClientAdmin(client)))
	{
		ReplyTranslated(client, "No_Permission_Direct");
		return Plugin_Handled;
	}

	if (args < 1)
	{
		ReplyTranslated(client, "Usage_Play");
		return Plugin_Handled;
	}

	char rawUrl[512];
	GetCmdArgString(rawUrl, sizeof(rawUrl));
	TrimQuotesAndWhitespace(rawUrl);

	if (!IsHttpUrl(rawUrl))
	{
		ReplyTranslated(client, "Invalid_Url");
		return Plugin_Handled;
	}

	TrackInfo track;
	strcopy(track.url, sizeof(track.url), rawUrl);
	ExtractShortDisplayTitle(rawUrl, track.title, sizeof(track.title));
	EnqueueTrack(client, track);
	return Plugin_Handled;
}

public Action Cmd_Skip(int client, int args)
{
	if (!g_bExtensionReady)
	{
		ReplyTranslated(client, "Extension_Not_Loaded");
		return Plugin_Handled;
	}

	if (!g_bHasActiveTrack && !VoiceAudio_IsPlaying() && !VoiceAudio_IsLoading())
	{
		ReplyTranslated(client, "Nothing_Playing");
		return Plugin_Handled;
	}

	bool bIsOwner = (client > 0 && GetClientUserId(client) == g_CurrentTrack.requesterUserId);
	if (IsClientAdmin(client) || bIsOwner)
	{
		char name[MAX_NAME_LENGTH];
		GetClientDisplayName(client, name, sizeof(name));
		BroadcastTranslated("Track_Skipped_By", name, g_CurrentTrack.title);
		VoiceAudio_Stop();
		return Plugin_Handled;
	}

	if (client <= 0)
	{
		return Plugin_Handled;
	}

	if (g_bSkipVoted[client])
	{
		ReplyTranslated(client, "Already_Voted_Skip");
		return Plugin_Handled;
	}

	g_bSkipVoted[client] = true;

	int totalListeners = 0;
	int votes = 0;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsValidHuman(i) && !g_bClientMuted[i])
		{
			totalListeners++;
			if (g_bSkipVoted[i])
			{
				votes++;
			}
		}
	}

	if (totalListeners < 1)
	{
		totalListeners = 1;
	}

	int needed = RoundToCeil(float(totalListeners) * g_cvSkipRatio.FloatValue);
	if (needed < 1)
	{
		needed = 1;
	}

	char voterName[MAX_NAME_LENGTH];
	GetClientDisplayName(client, voterName, sizeof(voterName));
	BroadcastTranslated("Vote_Skip_Progress", voterName, votes, needed);

	if (votes >= needed)
	{
		BroadcastTranslated("Vote_Skip_Passed", g_CurrentTrack.title);
		VoiceAudio_Stop();
	}

	return Plugin_Handled;
}

public Action Cmd_Stop(int client, int args)
{
	if (!g_bExtensionReady)
	{
		ReplyTranslated(client, "Extension_Not_Loaded");
		return Plugin_Handled;
	}

	StopAndClearQueue();
	char name[MAX_NAME_LENGTH];
	GetClientDisplayName(client, name, sizeof(name));
	BroadcastTranslated("Playback_Stopped_By", name);
	return Plugin_Handled;
}

public Action Cmd_Queue(int client, int args)
{
	if (!g_bHasActiveTrack && g_Queue.Length == 0)
	{
		ReplyTranslated(client, "Queue_Empty");
		return Plugin_Handled;
	}

	if (g_bHasActiveTrack)
	{
		ReplyTranslated(client, "Now_Playing_Line", g_CurrentTrack.title, g_CurrentTrack.requesterName);
	}

	int count = g_Queue.Length;
	if (count == 0)
	{
		ReplyTranslated(client, "Queue_No_Upcoming");
		return Plugin_Handled;
	}

	int showCount = (count > 5) ? 5 : count;
	TrackInfo item;
	for (int i = 0; i < showCount; i++)
	{
		g_Queue.GetArray(i, item, sizeof(item));
		ReplyTranslated(client, "Queue_Item_Line", i + 1, item.title, item.requesterName);
	}

	if (count > showCount)
	{
		ReplyTranslated(client, "Queue_More_Items", count - showCount);
	}

	return Plugin_Handled;
}

public Action Cmd_Volume(int client, int args)
{
	if (!g_bExtensionReady)
	{
		ReplyTranslated(client, "Extension_Not_Loaded");
		return Plugin_Handled;
	}

	if (args < 1)
	{
		ReplyTranslated(client, "Current_Volume", g_cvVolume.FloatValue);
		return Plugin_Handled;
	}

	char arg[32];
	GetCmdArg(1, arg, sizeof(arg));
	float vol = StringToFloat(arg);
	if (vol < 0.05) vol = 0.05;
	if (vol > 2.0) vol = 2.0;

	g_cvVolume.FloatValue = vol;
	VoiceAudio_SetVolume(vol);

	char name[MAX_NAME_LENGTH];
	GetClientDisplayName(client, name, sizeof(name));
	BroadcastTranslated("Volume_Changed", name, vol);
	return Plugin_Handled;
}

public Action Cmd_ToggleMute(int client, int args)
{
	if (client <= 0 || !IsValidHuman(client))
	{
		return Plugin_Handled;
	}

	if (!g_bExtensionReady)
	{
		ReplyTranslated(client, "Extension_Not_Loaded");
		return Plugin_Handled;
	}

	g_bClientMuted[client] = !g_bClientMuted[client];
	VoiceAudio_SetClientMute(client, g_bClientMuted[client]);

	if (g_bClientPrefsLoaded && g_hMuteCookie != null && AreClientCookiesCached(client))
	{
		SetClientCookie(client, g_hMuteCookie, g_bClientMuted[client] ? "1" : "0");
	}

	ReplyTranslated(client, g_bClientMuted[client] ? "Mute_Enabled" : "Mute_Disabled");
	return Plugin_Handled;
}

public Action Cmd_Help(int client, int args)
{
	ReplyTranslated(client, "Help_Line_1");
	ReplyTranslated(client, "Help_Line_2");
	return Plugin_Handled;
}

// ----------------------------------------------------------------------------
// Extension Forwards
// ----------------------------------------------------------------------------

public void VoiceAudio_OnPlaybackStarted(const char[] url, const char[] resolvedTitle)
{
	if (!g_bHasActiveTrack)
	{
		return;
	}

	if (resolvedTitle[0] != '\0')
	{
		TruncateUtf8(resolvedTitle, g_CurrentTrack.title, sizeof(g_CurrentTrack.title), 90);
	}
	BroadcastTranslated("Now_Playing_Line", g_CurrentTrack.title, g_CurrentTrack.requesterName);
}

public void VoiceAudio_OnPlaybackFinished(VoiceAudioFinishReason reason, const char[] errorMsg)
{
	if (!g_bHasActiveTrack) return;
	if (reason != VoiceFinish_Completed && reason != VoiceFinish_Stopped)
	{
		BroadcastTranslated("Playback_Error", g_CurrentTrack.title, errorMsg[0] ? errorMsg : "Unknown error");
		LogMessage("[VoiceAudio] Playback failed for %s (reason=%d): %s", g_CurrentTrack.url, view_as<int>(reason), errorMsg);
	}

	g_bHasActiveTrack = false;
	ResetSkipVotes();
	PlayNextInQueue();
}

// ----------------------------------------------------------------------------
// Queue & Playback Helpers
// ----------------------------------------------------------------------------

void EnqueueTrack(int client, TrackInfo track)
{
	if (client > 0 && !IsClientAdmin(client))
	{
		int cooldown = g_cvCooldown.IntValue;
		int now = GetTime();
		int elapsed = now - g_iLastRequestTime[client];
		if (cooldown > 0 && g_iLastRequestTime[client] > 0 && elapsed < cooldown)
		{
			ReplyTranslated(client, "Cooldown_Wait", cooldown - elapsed);
			return;
		}
		g_iLastRequestTime[client] = now;
	}

	GetClientDisplayName(client, track.requesterName, sizeof(track.requesterName));
	track.requesterUserId = (client > 0) ? GetClientUserId(client) : 0;

	if (!g_bHasActiveTrack && !VoiceAudio_IsPlaying() && !VoiceAudio_IsLoading() && g_Queue.Length == 0)
	{
		StartTrack(track, client);
		return;
	}

	if (g_Queue.Length >= g_cvMaxQueue.IntValue)
	{
		ReplyTranslated(client, "Queue_Full", g_cvMaxQueue.IntValue);
		return;
	}

	g_Queue.PushArray(track, sizeof(track));
	BroadcastTranslated("Track_Queued", track.requesterName, track.title, g_Queue.Length);
}

void PlayNextInQueue()
{
	while (g_Queue != null && g_Queue.Length && g_cvEnable.BoolValue && !g_bHasActiveTrack)
	{
		TrackInfo next;
		g_Queue.GetArray(0, next, sizeof(next));
		g_Queue.Erase(0);
		int requester = next.requesterUserId > 0 ? GetClientOfUserId(next.requesterUserId) : 0;
		StartTrack(next, requester);
	}
}

void StartTrack(TrackInfo track, int notifyClient)
{
	if (!g_bExtensionReady)
	{
		return;
	}

	g_CurrentTrack = track;
	g_bHasActiveTrack = true;
	ResetSkipVotes();

	VoiceAudio_SetCodecQuality(g_cvQuality.IntValue);
	bool ok = VoiceAudio_PlayURL(
		track.url,
		g_cvVolume.FloatValue,
		g_cvSampleRate.IntValue,
		g_cvMaxSeconds.IntValue
	);

	if (!ok)
	{
		char err[192];
		VoiceAudio_GetLastError(err, sizeof(err));
		BroadcastTranslated("Playback_Error", track.title, err[0] ? err : "Failed to start");
		g_bHasActiveTrack = false;
	}
	else if (notifyClient > 0 && IsValidHuman(notifyClient))
	{
		bool available = false;
		for (int i = 1; i <= MaxClients; i++)
		{
			if (!IsClientConnected(i) || (IsClientInGame(i) && IsFakeClient(i)))
			{
				available = true;
				break;
			}
		}
		if (!available) ReplyTranslated(notifyClient, "Wait_Sender");
		ReplyTranslated(notifyClient, "Track_Loading", track.title);
	}
}

void StopAndClearQueue()
{
	if (g_Queue != null)
	{
		g_Queue.Clear();
	}
	g_bHasActiveTrack = false;
	ResetSkipVotes();

	if (g_bExtensionReady)
	{
		VoiceAudio_Stop();
	}
}

void ResetSkipVotes()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		g_bSkipVoted[i] = false;
	}
}

bool CheckPreconditions(int client)
{
	if (!g_cvEnable.BoolValue)
	{
		ReplyTranslated(client, "Plugin_Disabled");
		return false;
	}

	if (!g_bExtensionReady)
	{
		ReplyTranslated(client, "Extension_Not_Loaded");
		return false;
	}

	return true;
}

void SyncMuteFromCookie(int client)
{
	char val[8];
	GetClientCookie(client, g_hMuteCookie, val, sizeof(val));
	g_bClientMuted[client] = (val[0] == '1');
	if (g_bExtensionReady)
	{
		VoiceAudio_SetClientMute(client, g_bClientMuted[client]);
	}
}

// ----------------------------------------------------------------------------
// Input Parsing & Utility Helpers
// ----------------------------------------------------------------------------

bool IsRollKeyword(const char[] str)
{
	return (StrEqual(str, "roll", false) || StrEqual(str, "random", false));
}

void GetRemainingCmdArgs(int startArg, int totalArgs, char[] outBuf, int maxlen)
{
	if (maxlen > 0)
	{
		outBuf[0] = '\0';
	}
	char part[128];
	for (int i = startArg; i <= totalArgs; i++)
	{
		GetCmdArg(i, part, sizeof(part));
		TrimQuotesAndWhitespace(part);
		if (part[0] == '\0')
		{
			continue;
		}
		if (outBuf[0] != '\0')
		{
			StrCat(outBuf, maxlen, " ");
		}
		StrCat(outBuf, maxlen, part);
	}
}

void ClampUtf8(const char[] src, char[] dst, int dstMax, int maxBytes)
{
	int limit = (maxBytes < dstMax - 1) ? maxBytes : (dstMax - 1);
	int len = strlen(src);
	if (len <= limit)
	{
		strcopy(dst, dstMax, src);
		return;
	}

	int cut = limit;
	while (cut > 0 && (view_as<int>(src[cut]) & 0xC0) == 0x80)
	{
		cut--;
	}
	for (int i = 0; i < cut; i++)
	{
		dst[i] = src[i];
	}
	dst[cut] = '\0';
}

void UrlEncodeString(const char[] src, char[] dst, int dstMax)
{
	char hex[] = "0123456789ABCDEF";
	int j = 0;
	for (int i = 0; src[i] != '\0'; i++)
	{
		int c = view_as<int>(src[i]) & 0xFF;
		bool unreserved = ((c >= 'A' && c <= 'Z') ||
			(c >= 'a' && c <= 'z') ||
			(c >= '0' && c <= '9') ||
			c == '.' || c == '_' || c == '~' || c == '-');
		if (unreserved)
		{
			if (j + 1 >= dstMax) break;
			dst[j++] = view_as<char>(c);
		}
		else
		{
			if (j + 3 >= dstMax) break;
			dst[j++] = '%';
			dst[j++] = hex[(c >> 4) & 0x0F];
			dst[j++] = hex[c & 0x0F];
		}
	}
	if (dstMax > 0)
	{
		dst[j] = '\0';
	}
}

void EnqueueRollTrack(int client, int site, const char[] rawTag = "")
{
	TrackInfo track;
	char urlTemplate[256];

	char tag[64];
	ClampUtf8(rawTag, tag, sizeof(tag), 48);
	TrimString(tag);

	char encodedTag[160];
	UrlEncodeString(tag, encodedTag, sizeof(encodedTag));

	if (site == 0)
	{
		g_cvOsuUrl.GetString(urlTemplate, sizeof(urlTemplate));
		if (encodedTag[0] != '\0')
		{
			Format(track.url, sizeof(track.url), "roll://osu?tag=%s&tpl=%s", encodedTag, urlTemplate);
			Format(track.title, sizeof(track.title), "随机 osu! [%s]", tag);
		}
		else
		{
			Format(track.url, sizeof(track.url), "roll://osu?tpl=%s", urlTemplate);
			strcopy(track.title, sizeof(track.title), "随机 osu!");
		}
	}
	else if (site == 1)
	{
		g_cvNeteaseUrl.GetString(urlTemplate, sizeof(urlTemplate));
		if (encodedTag[0] != '\0')
		{
			Format(track.url, sizeof(track.url), "roll://wy?tag=%s&tpl=%s", encodedTag, urlTemplate);
			Format(track.title, sizeof(track.title), "随机 网易云 [%s]", tag);
		}
		else
		{
			Format(track.url, sizeof(track.url), "roll://wy?tpl=%s", urlTemplate);
			strcopy(track.title, sizeof(track.title), "随机 网易云");
		}
	}
	else
	{
		if (encodedTag[0] != '\0')
		{
			Format(track.url, sizeof(track.url), "roll://bili?tag=%s", encodedTag);
			Format(track.title, sizeof(track.title), "随机 B站 [%s]", tag);
		}
		else
		{
			strcopy(track.url, sizeof(track.url), "roll://bili");
			strcopy(track.title, sizeof(track.title), "随机 B站");
		}
	}

	EnqueueTrack(client, track);
}

bool ExtractOsuBeatmapsetId(const char[] input, char[] outId, int maxlen)
{
	if (IsPureDigits(input))
	{
		strcopy(outId, maxlen, input);
		return true;
	}

	int pos = StrContains(input, "beatmapsets/", false);
	if (pos != -1)
	{
		return ExtractLeadingDigits(input[pos + 12], outId, maxlen);
	}

	pos = StrContains(input, "osu.ppy.sh/s/", false);
	if (pos != -1)
	{
		return ExtractLeadingDigits(input[pos + 13], outId, maxlen);
	}

	pos = StrContains(input, "preview/", false);
	if (pos != -1)
	{
		return ExtractLeadingDigits(input[pos + 8], outId, maxlen);
	}

	return false;
}

bool ExtractNeteaseSongId(const char[] input, char[] outId, int maxlen)
{
	if (IsPureDigits(input))
	{
		strcopy(outId, maxlen, input);
		return true;
	}

	int pos = StrContains(input, "id=", false);
	if (pos != -1)
	{
		return ExtractLeadingDigits(input[pos + 3], outId, maxlen);
	}

	pos = StrContains(input, "/song/", false);
	if (pos != -1)
	{
		return ExtractLeadingDigits(input[pos + 6], outId, maxlen);
	}

	return false;
}

bool BuildBiliVirtualUri(const char[] input, int pageArg, char[] outUri, int uriMax, char[] outTitle, int titleMax)
{
	if (input[0] == '\0')
	{
		return false;
	}

	// Short link: b23.tv/...
	if (StrContains(input, "b23.tv/", false) != -1)
	{
		char cleanUrl[480];
		if (IsHttpUrl(input))
		{
			strcopy(cleanUrl, sizeof(cleanUrl), input);
		}
		else
		{
			Format(cleanUrl, sizeof(cleanUrl), "https://%s", input);
		}
		Format(outUri, uriMax, "bili://b23/%s", cleanUrl);
		strcopy(outTitle, titleMax, "B站视频");
		return true;
	}

	int page = (pageArg > 0) ? pageArg : 1;
	if (pageArg <= 0)
	{
		int pPos = StrContains(input, "?p=", false);
		if (pPos == -1) pPos = StrContains(input, "&p=", false);
		if (pPos != -1)
		{
			int parsedP = StringToInt(input[pPos + 3]);
			if (parsedP > 0) page = parsedP;
		}
	}

	// Look for BV + 10 alnum (case-sensitive BV)
	int len = strlen(input);
	for (int i = 0; i <= len - 12; i++)
	{
		if (input[i] == 'B' && input[i + 1] == 'V')
		{
			bool ok = true;
			for (int k = 2; k < 12; k++)
			{
				if (!IsCharAlpha(input[i + k]) && !IsCharNumeric(input[i + k]))
				{
					ok = false;
					break;
				}
			}
			if (ok)
			{
				char bvid[16];
				strcopy(bvid, sizeof(bvid), input[i]);
				bvid[12] = '\0';
				if (page > 1)
				{
					Format(outUri, uriMax, "bili://%s?p=%d", bvid, page);
					Format(outTitle, titleMax, "%s P%d", bvid, page);
				}
				else
				{
					Format(outUri, uriMax, "bili://%s", bvid);
					strcopy(outTitle, titleMax, bvid);
				}
				return true;
			}
		}
	}

	// Look for av + digits
	int avPos = StrContains(input, "av", false);
	if (avPos != -1 && IsCharNumeric(input[avPos + 2]))
	{
		char aid[24];
		if (ExtractLeadingDigits(input[avPos + 2], aid, sizeof(aid)))
		{
			if (page > 1)
			{
				Format(outUri, uriMax, "bili://av%s?p=%d", aid, page);
				Format(outTitle, titleMax, "av%s P%d", aid, page);
			}
			else
			{
				Format(outUri, uriMax, "bili://av%s", aid);
				Format(outTitle, titleMax, "av%s", aid);
			}
			return true;
		}
	}

	return false;
}

bool IsPureDigits(const char[] str)
{
	if (str[0] == '\0')
	{
		return false;
	}
	for (int i = 0; str[i] != '\0'; i++)
	{
		if (!IsCharNumeric(str[i]))
		{
			return false;
		}
	}
	return strlen(str) <= 20;
}

bool ExtractLeadingDigits(const char[] str, char[] outId, int maxlen)
{
	int count = 0;
	while (str[count] != '\0' && IsCharNumeric(str[count]) && count < maxlen - 1 && count < 20)
	{
		outId[count] = str[count];
		count++;
	}
	outId[count] = '\0';
	return count > 0;
}

bool IsHttpUrl(const char[] url)
{
	return (StrContains(url, "http://", false) == 0 || StrContains(url, "https://", false) == 0);
}

void ExtractShortDisplayTitle(const char[] url, char[] title, int maxlen)
{
	int lastSlash = -1;
	for (int i = 0; url[i] != '\0'; i++)
	{
		if (url[i] == '/')
		{
			lastSlash = i;
		}
	}

	if (lastSlash != -1 && url[lastSlash + 1] != '\0')
	{
		strcopy(title, maxlen, url[lastSlash + 1]);
		int q = FindCharInString(title, '?');
		if (q > 0)
		{
			title[q] = '\0';
		}
	}
	else
	{
		strcopy(title, maxlen, url);
	}
}

void TruncateUtf8(const char[] src, char[] dst, int dstMax, int maxBytes)
{
	int limit = (maxBytes < dstMax - 1) ? maxBytes : (dstMax - 1);
	int len = strlen(src);
	if (len <= limit)
	{
		strcopy(dst, dstMax, src);
		return;
	}

	int cut = (limit > 3) ? (limit - 3) : limit;
	// Back up if cutting inside a UTF-8 continuation byte (10xxxxxx)
	while (cut > 0 && (view_as<int>(src[cut]) & 0xC0) == 0x80)
	{
		cut--;
	}
	for (int i = 0; i < cut; i++)
	{
		dst[i] = src[i];
	}
	dst[cut] = '\0';
	StrCat(dst, dstMax, "...");
}

void TrimQuotesAndWhitespace(char[] str)
{
	TrimString(str);
	StripQuotes(str);
	TrimString(str);
}

bool IsValidHuman(int client)
{
	return (client > 0 && client <= MaxClients && IsClientConnected(client) && IsClientInGame(client) && !IsFakeClient(client));
}

bool IsClientAdmin(int client)
{
	if (client <= 0)
	{
		return true;
	}
	return CheckCommandAccess(client, "sm_voiceaudio_admin", ADMFLAG_GENERIC, true);
}

void GetClientDisplayName(int client, char[] name, int maxlen)
{
	if (client <= 0)
	{
		strcopy(name, maxlen, "Console");
	}
	else
	{
		GetClientName(client, name, maxlen);
	}
}

void ApplyChatColors(char[] text, int maxlen)
{
	ReplaceString(text, maxlen, "{D}", "\x01");
	ReplaceString(text, maxlen, "{L}", "\x03");
	ReplaceString(text, maxlen, "{G}", "\x04");
	ReplaceString(text, maxlen, "{O}", "\x05");
}

void StripChatColorTags(char[] text, int maxlen)
{
	ReplaceString(text, maxlen, "{D}", "");
	ReplaceString(text, maxlen, "{L}", "");
	ReplaceString(text, maxlen, "{G}", "");
	ReplaceString(text, maxlen, "{O}", "");
}

void ReplyTranslated(int client, const char[] phrase, any ...)
{
	if (phrase[0] == '\0')
	{
		return;
	}

	char buffer[256];
	if (client > 0)
	{
		SetGlobalTransTarget(client);
		VFormat(buffer, sizeof(buffer), "%t", 2);
		ApplyChatColors(buffer, sizeof(buffer));
		PrintToChat(client, "%s", buffer);
	}
	else
	{
		SetGlobalTransTarget(LANG_SERVER);
		VFormat(buffer, sizeof(buffer), "%t", 2);
		StripChatColorTags(buffer, sizeof(buffer));
		PrintToServer("%s", buffer);
	}
}

void BroadcastTranslated(const char[] phrase, any ...)
{
	if (phrase[0] == '\0')
	{
		return;
	}

	char buffer[256];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsValidHuman(i))
		{
			SetGlobalTransTarget(i);
			VFormat(buffer, sizeof(buffer), "%t", 1);
			ApplyChatColors(buffer, sizeof(buffer));
			PrintToChat(i, "%s", buffer);
		}
	}

	SetGlobalTransTarget(LANG_SERVER);
	VFormat(buffer, sizeof(buffer), "%t", 1);
	StripChatColorTags(buffer, sizeof(buffer));
	PrintToServer("%s", buffer);
}
