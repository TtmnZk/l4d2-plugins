#if defined _voice_audio_included
 #endinput
#endif
#define _voice_audio_included

enum VoiceAudioFinishReason
{
	VoiceFinish_Completed = 0,
	VoiceFinish_Stopped = 1,
	VoiceFinish_HttpError = 2,
	VoiceFinish_DecodeError = 3,
	VoiceFinish_EncoderError = 4,
	VoiceFinish_TooLarge = 5
};

/**
 * Starts streaming and playing an online MP3/OGG audio URL through L4D2 voice chat.
 * Any currently playing audio will be cancelled automatically.
 *
 * @param url           HTTP/HTTPS audio URL.
 * @param volume        Output gain multiplier (recommended 0.1 - 2.0, default 0.7).
 * @param sampleRate    Legacy argument, playback uses the fixed 11025 Hz game voice clock.
 * @param maxSeconds    Maximum playback duration in seconds (default 300).
 * @return              True if background fetch task was queued, false if extension failed to start.
 */
native bool VoiceAudio_PlayURL(const char[] url, float volume = 0.7, int sampleRate = 11025, int maxSeconds = 300);

/**
 * Stops current audio playback and clears buffered frames.
 */
native void VoiceAudio_Stop();

/**
 * Returns whether voice audio is currently actively playing frames.
 */
native bool VoiceAudio_IsPlaying();

/**
 * Returns whether a URL is currently downloading/initializing.
 */
native bool VoiceAudio_IsLoading();

/**
 * Updates playback volume dynamically for newly encoded frames.
 */
native void VoiceAudio_SetVolume(float volume);

/**
 * Gets the current playback volume multiplier.
 */
native float VoiceAudio_GetVolume();

/**
 * Sets whether a specific client should be excluded from receiving voice audio packets.
 * Does not affect normal player-to-player microphone voice chat.
 */
native void VoiceAudio_SetClientMute(int client, bool mute);

/**
 * Gets whether a specific client has muted voice audio playback.
 */
native bool VoiceAudio_GetClientMute(int client);

/**
 * Sets the vaudio_speex encoder quality (1 - 5) for the next track.
 */
native void VoiceAudio_SetCodecQuality(int quality);

/**
 * Copies the last error message from the extension into the provided buffer.
 */
native void VoiceAudio_GetLastError(char[] buffer, int maxlen);

/**
 * Called on the game thread when audio begins outputting voice frames.
 *
 * @param url            URL or virtual URI that started playing.
 * @param resolvedTitle  Optional resolved track title (e.g. from Bilibili), or empty string.
 */
forward void VoiceAudio_OnPlaybackStarted(const char[] url, const char[] resolvedTitle);

/**
 * Called on the game thread when audio playback finishes, stops, or errors out.
 *
 * @param reason        Completion/failure reason code.
 * @param errorMsg      Human-readable error description (empty on normal completion).
 */
forward void VoiceAudio_OnPlaybackFinished(VoiceAudioFinishReason reason, const char[] errorMsg);

public Extension __ext_voice_audio =
{
	name = "L4D2 Voice Audio",
	file = "voice_audio.ext",
#if defined AUTOLOAD_EXTENSIONS
	autoload = 1,
#else
	autoload = 0,
#endif
#if defined REQUIRE_EXTENSIONS
	required = 1,
#else
	required = 0,
#endif
};

#if !defined REQUIRE_EXTENSIONS
public void __ext_voice_audio_SetNTVOptional()
{
	MarkNativeAsOptional("VoiceAudio_PlayURL");
	MarkNativeAsOptional("VoiceAudio_Stop");
	MarkNativeAsOptional("VoiceAudio_IsPlaying");
	MarkNativeAsOptional("VoiceAudio_IsLoading");
	MarkNativeAsOptional("VoiceAudio_SetVolume");
	MarkNativeAsOptional("VoiceAudio_GetVolume");
	MarkNativeAsOptional("VoiceAudio_SetClientMute");
	MarkNativeAsOptional("VoiceAudio_GetClientMute");
	MarkNativeAsOptional("VoiceAudio_SetCodecQuality");
	MarkNativeAsOptional("VoiceAudio_GetLastError");
}
#endif
