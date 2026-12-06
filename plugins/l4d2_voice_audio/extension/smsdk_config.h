#ifndef _INCLUDE_SOURCEMOD_EXTENSION_CONFIG_H_
#define _INCLUDE_SOURCEMOD_EXTENSION_CONFIG_H_

#define SMEXT_CONF_NAME         "L4D2 Voice Audio"
#define SMEXT_CONF_DESCRIPTION  "Streams online MP3/OGG audio through L4D2 voice chat"
#define SMEXT_CONF_VERSION      "1.0.0"
#define SMEXT_CONF_AUTHOR       "L4D2 VoiceAudio"
#define SMEXT_CONF_URL          "https://forums.alliedmods.net/"
#define SMEXT_CONF_LOGTAG       "VOICEAUDIO"
#define SMEXT_CONF_LICENSE      "GPLv3"
#define SMEXT_CONF_DATESTRING   __DATE__

#define SMEXT_LINK(name) SDKExtension *g_pExtensionIface = name;

#define SMEXT_CONF_METAMOD
#define SMEXT_ENABLE_FORWARDSYS
#define SMEXT_ENABLE_PLAYERHELPERS
#define SMEXT_ENABLE_GAMEHELPERS

#endif // _INCLUDE_SOURCEMOD_EXTENSION_CONFIG_H_
