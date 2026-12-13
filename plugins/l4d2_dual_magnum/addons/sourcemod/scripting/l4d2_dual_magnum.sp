#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <l4d_plugins_particles>

#define PLUGIN_VERSION "1.0.0"

#define WEAPON_ID_MAGNUM 32
#define SF_WEAPON_SPAWN_INFINITE 8
#define MAX_RIGHT_CLIP 8
#define MAX_PENETRATION_ENTS 16
#define MAX_SHOT_DISTANCE 3000.0
#define PICKUP_MAX_DISTANCE 115.0
#define PICKUP_MIN_DOT 0.88

#define FIRE_MODE_ALTERNATING 0
#define FIRE_MODE_SALVO       1
#define FIRE_MODE_MANUAL      2

#define MODEL_MAGNUM            "models/w_models/weapons/w_desert_eagle.mdl"
#define SPRITE_BEAM             "materials/sprites/laserbeam.vmt"

#define PARTICLE_MUZZLE         "weapon_muzzle_flash_pistol"
#define PARTICLE_BLOOD          "blood_impact_red_01"
#define PARTICLE_BLOOD_HEADSHOT "blood_impact_headshot_01"

#define SOUND_MAGNUM_FIRE       "weapons/magnum/gunfire/magnum_shoot.wav"
#define SOUND_EQUIP             "weapons/pistol/gunother/pistol_deploy_1.wav"
#define SOUND_CLIP_IN           "weapons/pistol/gunother/pistol_clip_in_1.wav"
#define SOUND_CLIP_OUT          "weapons/pistol/gunother/pistol_clip_out_1.wav"
#define SOUND_MODE_CLICK        "buttons/blip1.wav"
#define SOUND_IMPACT_FLESH      "physics/flesh/flesh_impact_bullet1.wav"
#define SOUND_IMPACT_CONCRETE   "physics/concrete/concrete_impact_bullet1.wav"

enum struct DualMagnumState
{
	bool hasDual;
	int weaponRef;
	int offhandClip;
	int fireMode;
	bool fireModeCustom;

	bool pendingShot;
	float pendingShotTime;
	float nextOffhandFireTime;

	bool wasWeaponReloading;
	int reloadStartClip;
	bool offhandReloading;
	float offhandReloadEndTime;

	int propRef;
	float lastOffhandFireTime;

	bool thirdPersonShoulder;
	float nextCamQueryTime;

	bool wasUseDown;
	bool wasReloadDown;
	bool wasZoomDown;

	float lastPickupTime;
	float lastCmdTime;
	float lastHudTime;
	bool hudVisible;

	bool suppressNextDropSpawn;
}

DualMagnumState g_Player[MAXPLAYERS + 1];

StringMap g_hTransitionDual = null;
StringMap g_hTransitionMode = null;

int g_iBeamSprite = -1;
int g_iPointHurtRef = INVALID_ENT_REFERENCE;
int g_iRoundGen = 0;
bool g_bLateLoad = false;
bool g_bMapActive = false;

// Synchronous trace filter state for off-hand shot penetration
int g_iTraceAttacker = 0;
int g_iTraceIgnoreEnts[MAX_PENETRATION_ENTS];
int g_iTraceIgnoreCount = 0;
bool g_bTraceAllowFF = false;

// ConVars
ConVar g_cvEnable;
ConVar g_cvAllowPickup;
ConVar g_cvAllowSameSpawn;
ConVar g_cvCmdEnable;
ConVar g_cvAdminOnly;
ConVar g_cvCooldown;

ConVar g_cvFireMode;
ConVar g_cvAltDelay;
ConVar g_cvOffhandCooldown;
ConVar g_cvOffhandClip;
ConVar g_cvReloadTime;

ConVar g_cvDamage;
ConVar g_cvPenetration;
ConVar g_cvPenetrationDecay;
ConVar g_cvSpread;
ConVar g_cvRecoil;
ConVar g_cvFriendlyFire;
ConVar g_cvIncap;

ConVar g_cvDropOnSwap;
ConVar g_cvDropOnDeath;
ConVar g_cvKeepTransition;

ConVar g_cvHud;
ConVar g_cvTracer;
ConVar g_cvWorldModel;
ConVar g_cvWorldModelSelf;
ConVar g_cvPropFwd;
ConVar g_cvPropSide;
ConVar g_cvPropZ;
ConVar g_cvPropYaw;
ConVar g_cvSaferoomSpawn;

public Plugin myinfo =
{
	name        = "[L4D2] Dual Magnum",
	author      = "TtmnZk & Antigravity",
	description = "Zero-download server-side Dual Desert Eagle (Magnum) with 16-round twin magazines, alternating/salvo/manual off-hand firing, and third-person dual model",
	version     = PLUGIN_VERSION,
	url         = "https://github.com/TtmnZk/l4d2-plugins"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	if (GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}

	g_bLateLoad = late;
	MarkNativeAsOptional("L4D_PrecacheParticle");
	return APLRes_Success;
}

public void OnPluginStart()
{
	CreateConVar("l4d2_dmag_version", PLUGIN_VERSION, "L4D2 Dual Magnum version", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	g_cvEnable           = CreateConVar("l4d2_dmag_enable", "1", "Enable Dual Magnum plugin (0=off, 1=on)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvAllowPickup      = CreateConVar("l4d2_dmag_allow_pickup", "1", "Allow pressing E on a second Magnum while holding one to upgrade to Dual Magnum (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvAllowSameSpawn   = CreateConVar("l4d2_dmag_allow_same_spawn", "1", "Allow upgrading from multi-count or infinite Magnum spawn piles (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvCmdEnable        = CreateConVar("l4d2_dmag_cmd_enable", "1", "Enable !dmag / !dualmagnum command (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvAdminOnly        = CreateConVar("l4d2_dmag_adminonly", "0", "!dmag command permission (0=all survivors, 1=admins only)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvCooldown         = CreateConVar("l4d2_dmag_cooldown", "15.0", "Cooldown between !dmag commands in seconds", FCVAR_NONE, true, 0.0, true, 300.0);

	g_cvFireMode         = CreateConVar("l4d2_dmag_fire_mode", "0", "Default firing mode (0=alternating auto follow-up, 1=twin salvo, 2=manual middle-click off-hand)", FCVAR_NONE, true, 0.0, true, 2.0);
	g_cvAltDelay         = CreateConVar("l4d2_dmag_alt_delay", "0.13", "Off-hand follow-up delay in alternating mode (seconds)", FCVAR_NONE, true, 0.04, true, 0.28);
	g_cvOffhandCooldown  = CreateConVar("l4d2_dmag_offhand_cooldown", "0.26", "Cooldown for manual middle-click off-hand shots (seconds)", FCVAR_NONE, true, 0.10, true, 1.0);
	g_cvOffhandClip      = CreateConVar("l4d2_dmag_offhand_clip", "8", "Left-hand Magnum magazine capacity (1-16, combined with 8-round right gun)", FCVAR_NONE, true, 1.0, true, 16.0);
	g_cvReloadTime       = CreateConVar("l4d2_dmag_reload_time", "1.6", "Left-hand standalone tactical reload duration when right gun is full (seconds)", FCVAR_NONE, true, 0.5, true, 5.0);

	g_cvDamage           = CreateConVar("l4d2_dmag_damage", "80.0", "Left-hand Magnum base bullet damage", FCVAR_NONE, true, 1.0, true, 1000.0);
	g_cvPenetration      = CreateConVar("l4d2_dmag_penetration", "3", "Max targets penetrated by a single off-hand Magnum bullet (1-8)", FCVAR_NONE, true, 1.0, true, 8.0);
	g_cvPenetrationDecay = CreateConVar("l4d2_dmag_penetration_decay", "0.75", "Damage multiplier retained after each penetrated target (0.1-1.0)", FCVAR_NONE, true, 0.1, true, 1.0);
	g_cvSpread           = CreateConVar("l4d2_dmag_spread", "1.0", "Standing base spread angle in degrees for off-hand shots (0.0-8.0)", FCVAR_NONE, true, 0.0, true, 8.0);
	g_cvRecoil           = CreateConVar("l4d2_dmag_recoil", "1.0", "Visual punch angle kick on off-hand shots (0.0=off)", FCVAR_NONE, true, 0.0, true, 4.0);
	g_cvFriendlyFire     = CreateConVar("l4d2_dmag_ff", "0", "Allow off-hand Magnum shots to damage teammates (0=pass through teammates, 1=normal FF)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvIncap            = CreateConVar("l4d2_dmag_incap", "1", "Keep Dual Magnum active while incapacitated (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);

	g_cvDropOnSwap       = CreateConVar("l4d2_dmag_drop_on_swap", "1", "Drop the second Magnum on the ground when replacing secondary weapon (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvDropOnDeath      = CreateConVar("l4d2_dmag_drop_on_death", "1", "Drop the second Magnum on the ground when dying (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvKeepTransition   = CreateConVar("l4d2_dmag_keep_transition", "1", "Preserve Dual Magnum state across chapter transitions (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);

	g_cvHud              = CreateConVar("l4d2_dmag_hud", "1", "Show live twin-magazine HUD hint while holding Dual Magnum (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvTracer           = CreateConVar("l4d2_dmag_tracer", "1", "Draw off-hand Magnum bullet tracer beam (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvWorldModel       = CreateConVar("l4d2_dmag_world_model", "1", "Show third-person left-hand Desert Eagle model to teammates and third-person view (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvWorldModelSelf   = CreateConVar("l4d2_dmag_world_model_self", "0", "Show left-hand model to owner (0=auto-hide in first-person, 1=always visible)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvPropFwd          = CreateConVar("l4d2_dmag_prop_fwd", "17.0", "Third-person left-hand Desert Eagle forward offset", FCVAR_NONE, true, -32.0, true, 48.0);
	g_cvPropSide         = CreateConVar("l4d2_dmag_prop_side", "9.5", "Third-person left-hand Desert Eagle left-side offset", FCVAR_NONE, true, -32.0, true, 32.0);
	g_cvPropZ            = CreateConVar("l4d2_dmag_prop_z", "-8.5", "Third-person left-hand Desert Eagle vertical offset", FCVAR_NONE, true, -32.0, true, 32.0);
	g_cvPropYaw          = CreateConVar("l4d2_dmag_prop_yaw", "0.0", "Third-person left-hand Desert Eagle yaw offset in degrees", FCVAR_NONE, true, -180.0, true, 180.0);
	g_cvSaferoomSpawn    = CreateConVar("l4d2_dmag_saferoom_spawn", "0", "Extra Magnums spawned in starting safe room at round start (0-4)", FCVAR_NONE, true, 0.0, true, 4.0);

	AutoExecConfig(true, "l4d2_dual_magnum");

	RegConsoleCmd("sm_dmag", Cmd_GiveDualMagnum, "Equip or upgrade to Dual Magnum");
	RegConsoleCmd("sm_dualmag", Cmd_GiveDualMagnum, "Equip or upgrade to Dual Magnum");
	RegConsoleCmd("sm_dualmagnum", Cmd_GiveDualMagnum, "Equip or upgrade to Dual Magnum");
	RegConsoleCmd("sm_dmagmode", Cmd_SwitchMode, "Switch Dual Magnum fire mode (0=alternating, 1=salvo, 2=manual)");
	RegConsoleCmd("sm_dm", Cmd_SwitchMode, "Switch Dual Magnum fire mode (0=alternating, 1=salvo, 2=manual)");
	RegConsoleCmd("sm_dropmag", Cmd_DropSecondMagnum, "Split Dual Magnum and drop the second Magnum on the ground");
	RegConsoleCmd("sm_splitmag", Cmd_DropSecondMagnum, "Split Dual Magnum and drop the second Magnum on the ground");
	RegConsoleCmd("sm_dmaghelp", Cmd_Help, "Show Dual Magnum usage and controls");

	HookEvent("weapon_fire", Event_WeaponFire);
	HookEvent("weapon_reload", Event_WeaponReload);
	HookEvent("player_death", Event_PlayerDeath);
	HookEvent("player_team", Event_PlayerTeam);
	HookEvent("player_spawn", Event_PlayerSpawn);
	HookEvent("player_bot_replace", Event_PlayerBotReplace);
	HookEvent("bot_player_replace", Event_BotPlayerReplace);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("map_transition", Event_MapTransition, EventHookMode_PostNoCopy);
	HookEvent("mission_lost", Event_MissionLost, EventHookMode_PostNoCopy);
	HookEvent("finale_win", Event_FinaleWin, EventHookMode_PostNoCopy);

	g_cvEnable.AddChangeHook(OnEnableChanged);
	g_cvWorldModel.AddChangeHook(OnWorldModelChanged);
	g_cvFireMode.AddChangeHook(OnDefaultFireModeChanged);

	g_hTransitionDual = new StringMap();
	g_hTransitionMode = new StringMap();

	ResetAllPlayers(false);

	if (g_bLateLoad)
	{
		g_bMapActive = true;
		PrecachePluginAssets();
		for (int i = 1; i <= MaxClients; i++)
		{
			if (IsClientInGame(i))
			{
				HookClientEvents(i);
			}
		}
	}
}

public void OnPluginEnd()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		ClearDualState(i, false, true);
	}
	DestroyPointHurt();
	delete g_hTransitionDual;
	delete g_hTransitionMode;
}

public void OnMapStart()
{
	g_bMapActive = true;
	g_iPointHurtRef = INVALID_ENT_REFERENCE;
	PrecachePluginAssets();
}

public void OnMapEnd()
{
	g_bMapActive = false;
	g_iRoundGen++;
	g_iPointHurtRef = INVALID_ENT_REFERENCE;
	for (int i = 1; i <= MaxClients; i++)
	{
		DestroyOffhandProp(i);
		g_Player[i].pendingShot = false;
		g_Player[i].offhandReloading = false;
		g_Player[i].wasWeaponReloading = false;
		g_Player[i].weaponRef = INVALID_ENT_REFERENCE;
		g_Player[i].hudVisible = false;
	}
}

void PrecachePluginAssets()
{
	PrecacheModel(MODEL_MAGNUM, true);
	g_iBeamSprite = PrecacheModel(SPRITE_BEAM, true);

	PrecacheSound(SOUND_MAGNUM_FIRE, true);
	PrecacheSound(SOUND_EQUIP, true);
	PrecacheSound(SOUND_CLIP_IN, true);
	PrecacheSound(SOUND_CLIP_OUT, true);
	PrecacheSound(SOUND_MODE_CLICK, true);
	PrecacheSound(SOUND_IMPACT_FLESH, true);
	PrecacheSound(SOUND_IMPACT_CONCRETE, true);

	PrecacheParticle(PARTICLE_MUZZLE);
	PrecacheParticle(PARTICLE_BLOOD);
	PrecacheParticle(PARTICLE_BLOOD_HEADSHOT);
}

public void OnClientPutInServer(int client)
{
	ResetPlayerStruct(client);
	HookClientEvents(client);
}

public void OnClientDisconnect(int client)
{
	ClearDualState(client, false, false);
	ResetPlayerStruct(client);
}

void HookClientEvents(int client)
{
	SDKHook(client, SDKHook_WeaponDropPost, OnWeaponDropPost);
	SDKHook(client, SDKHook_WeaponSwitchPost, OnWeaponSwitchPost);
}

void ResetPlayerStruct(int client)
{
	g_Player[client].hasDual = false;
	g_Player[client].weaponRef = INVALID_ENT_REFERENCE;
	g_Player[client].offhandClip = 0;
	g_Player[client].fireMode = ClampInt(g_cvFireMode.IntValue, FIRE_MODE_ALTERNATING, FIRE_MODE_MANUAL);
	g_Player[client].fireModeCustom = false;

	g_Player[client].pendingShot = false;
	g_Player[client].pendingShotTime = 0.0;
	g_Player[client].nextOffhandFireTime = 0.0;

	g_Player[client].wasWeaponReloading = false;
	g_Player[client].reloadStartClip = 0;
	g_Player[client].offhandReloading = false;
	g_Player[client].offhandReloadEndTime = 0.0;

	g_Player[client].propRef = INVALID_ENT_REFERENCE;
	g_Player[client].lastOffhandFireTime = 0.0;

	g_Player[client].thirdPersonShoulder = false;
	g_Player[client].nextCamQueryTime = 0.0;

	g_Player[client].wasUseDown = false;
	g_Player[client].wasReloadDown = false;
	g_Player[client].wasZoomDown = false;

	g_Player[client].lastPickupTime = 0.0;
	g_Player[client].lastCmdTime = 0.0;
	g_Player[client].lastHudTime = 0.0;
	g_Player[client].hudVisible = false;

	g_Player[client].suppressNextDropSpawn = false;
}

void ResetAllPlayers(bool clearHud)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		DestroyOffhandProp(i);
		if (clearHud && g_Player[i].hudVisible && IsClientInGame(i) && !IsFakeClient(i))
		{
			PrintHintText(i, "");
		}
		ResetPlayerStruct(i);
	}
}

public void OnEnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			ClearDualState(i, false, true);
		}
	}
}

public void OnWorldModelChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			DestroyOffhandProp(i);
		}
	}
	else if (g_cvEnable.BoolValue)
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			if (IsValidSurvivor(i) && g_Player[i].hasDual)
			{
				EnsureOffhandProp(i);
			}
		}
	}
}

public void OnDefaultFireModeChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	int mode = ClampInt(convar.IntValue, FIRE_MODE_ALTERNATING, FIRE_MODE_MANUAL);
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!g_Player[i].fireModeCustom)
		{
			g_Player[i].fireMode = mode;
		}
	}
}

// =========================================================================
// Events & Lifecycle
// =========================================================================

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_iRoundGen++;
	g_iPointHurtRef = INVALID_ENT_REFERENCE;

	for (int i = 1; i <= MaxClients; i++)
	{
		DestroyOffhandProp(i);
		g_Player[i].pendingShot = false;
		g_Player[i].offhandReloading = false;
		g_Player[i].wasWeaponReloading = false;
		g_Player[i].hasDual = false;
		g_Player[i].weaponRef = INVALID_ENT_REFERENCE;
		g_Player[i].hudVisible = false;
	}

	if (!g_cvEnable.BoolValue)
	{
		return;
	}

	int gen = g_iRoundGen;
	if (g_cvKeepTransition.BoolValue && g_hTransitionDual != null && g_hTransitionDual.Size > 0)
	{
		CreateTimer(1.2, Timer_RestoreTransitionDuals, gen, TIMER_FLAG_NO_MAPCHANGE);
	}

	if (g_cvSaferoomSpawn.IntValue > 0)
	{
		CreateTimer(2.0, Timer_SpawnSaferoomMagnums, gen, TIMER_FLAG_NO_MAPCHANGE);
	}
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	g_iRoundGen++;
	for (int i = 1; i <= MaxClients; i++)
	{
		g_Player[i].pendingShot = false;
		g_Player[i].offhandReloading = false;
		DestroyOffhandProp(i);
	}
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
	if (g_hTransitionDual != null)
	{
		g_hTransitionDual.Clear();
	}
	if (g_hTransitionMode != null)
	{
		g_hTransitionMode.Clear();
	}

	if (!g_cvEnable.BoolValue || !g_cvKeepTransition.BoolValue)
	{
		return;
	}

	char auth[64];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsValidSurvivor(i) || IsFakeClient(i) || !g_Player[i].hasDual)
		{
			continue;
		}
		if (GetClientMagnumEntity(i) == -1)
		{
			continue;
		}
		if (GetClientAuthId(i, AuthId_Steam2, auth, sizeof(auth), false) && auth[0] != '\0')
		{
			g_hTransitionDual.SetValue(auth, 1, true);
			g_hTransitionMode.SetValue(auth, g_Player[i].fireMode, true);
		}
	}
}

public void Event_MissionLost(Event event, const char[] name, bool dontBroadcast)
{
	ClearTransitionMaps();
}

public void Event_FinaleWin(Event event, const char[] name, bool dontBroadcast)
{
	ClearTransitionMaps();
}

void ClearTransitionMaps()
{
	if (g_hTransitionDual != null)
	{
		g_hTransitionDual.Clear();
	}
	if (g_hTransitionMode != null)
	{
		g_hTransitionMode.Clear();
	}
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0 || !IsClientInGame(client))
	{
		return;
	}

	if (GetClientTeam(client) != 2)
	{
		ClearDualState(client, false, true);
		return;
	}

	if (g_cvEnable.BoolValue && g_cvKeepTransition.BoolValue && !IsFakeClient(client) && g_hTransitionDual != null && g_hTransitionDual.Size > 0)
	{
		DataPack pack = new DataPack();
		pack.WriteCell(GetClientUserId(client));
		pack.WriteCell(g_iRoundGen);
		CreateTimer(1.0, Timer_RestoreSingleTransitionDual, pack, TIMER_FLAG_NO_MAPCHANGE);
	}
}

public Action Timer_RestoreTransitionDuals(Handle timer, any gen)
{
	if (gen != g_iRoundGen || !g_cvEnable.BoolValue || !g_cvKeepTransition.BoolValue)
	{
		return Plugin_Stop;
	}

	for (int i = 1; i <= MaxClients; i++)
	{
		TryRestoreTransitionForClient(i);
	}
	return Plugin_Stop;
}

public Action Timer_RestoreSingleTransitionDual(Handle timer, DataPack pack)
{
	pack.Reset();
	int userId = pack.ReadCell();
	int gen = pack.ReadCell();
	delete pack;

	if (gen != g_iRoundGen || !g_cvEnable.BoolValue || !g_cvKeepTransition.BoolValue)
	{
		return Plugin_Stop;
	}

	int client = GetClientOfUserId(userId);
	if (client > 0)
	{
		TryRestoreTransitionForClient(client);
	}
	return Plugin_Stop;
}

void TryRestoreTransitionForClient(int client)
{
	if (!IsValidSurvivor(client) || IsFakeClient(client) || g_Player[client].hasDual)
	{
		return;
	}
	if (g_hTransitionDual == null || g_hTransitionDual.Size == 0)
	{
		return;
	}

	char auth[64];
	if (!GetClientAuthId(client, AuthId_Steam2, auth, sizeof(auth), false) || auth[0] == '\0')
	{
		return;
	}

	int dummy;
	if (!g_hTransitionDual.GetValue(auth, dummy))
	{
		return;
	}

	int magnum = GetClientMagnumEntity(client);
	if (magnum == -1)
	{
		g_hTransitionDual.Remove(auth);
		g_hTransitionMode.Remove(auth);
		return;
	}

	int savedMode = ClampInt(g_cvFireMode.IntValue, FIRE_MODE_ALTERNATING, FIRE_MODE_MANUAL);
	if (g_hTransitionMode != null && g_hTransitionMode.GetValue(auth, savedMode))
	{
		g_Player[client].fireMode = ClampInt(savedMode, FIRE_MODE_ALTERNATING, FIRE_MODE_MANUAL);
		g_Player[client].fireModeCustom = true;
	}

	g_hTransitionDual.Remove(auth);
	g_hTransitionMode.Remove(auth);
	ActivateDualMagnum(client, magnum, g_cvOffhandClip.IntValue, true);
}

public Action Timer_SpawnSaferoomMagnums(Handle timer, any gen)
{
	if (gen != g_iRoundGen || !g_cvEnable.BoolValue)
	{
		return Plugin_Stop;
	}

	int count = g_cvSaferoomSpawn.IntValue;
	if (count <= 0)
	{
		return Plugin_Stop;
	}

	int anchor = 0;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsValidSurvivor(i))
		{
			anchor = i;
			if (!IsFakeClient(i))
			{
				break;
			}
		}
	}

	if (anchor == 0)
	{
		return Plugin_Stop;
	}

	float basePos[3], ang[3];
	GetClientAbsOrigin(anchor, basePos);
	GetClientAbsAngles(anchor, ang);

	for (int n = 0; n < count; n++)
	{
		float angleRad = float(n) * 1.5707963;
		float spawnPos[3];
		spawnPos[0] = basePos[0] + Cosine(angleRad) * 28.0;
		spawnPos[1] = basePos[1] + Sine(angleRad) * 28.0;
		spawnPos[2] = basePos[2] + 18.0;

		float spawnAng[3];
		spawnAng[0] = 0.0;
		spawnAng[1] = ang[1] + float(n) * 45.0;
		spawnAng[2] = 0.0;

		SpawnGroundMagnum(spawnPos, spawnAng, MAX_RIGHT_CLIP);
	}

	return Plugin_Stop;
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0 || !IsClientInGame(client))
	{
		return;
	}

	if (g_Player[client].hasDual)
	{
		bool shouldDrop = g_cvEnable.BoolValue && g_cvDropOnDeath.BoolValue && GetClientTeam(client) == 2;
		ClearDualState(client, shouldDrop, true);
	}
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	int newTeam = event.GetInt("team");
	if (client <= 0 || !IsClientInGame(client))
	{
		return;
	}

	if (newTeam != 2 && g_Player[client].hasDual)
	{
		ClearDualState(client, false, true);
	}
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
	int player = GetClientOfUserId(event.GetInt("player"));
	int bot = GetClientOfUserId(event.GetInt("bot"));
	TransferDualState(player, bot);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	int bot = GetClientOfUserId(event.GetInt("bot"));
	int player = GetClientOfUserId(event.GetInt("player"));
	TransferDualState(bot, player);
}

void TransferDualState(int fromClient, int toClient)
{
	if (fromClient <= 0 || toClient <= 0 || !IsClientInGame(fromClient) || !IsClientInGame(toClient))
	{
		return;
	}
	if (!g_Player[fromClient].hasDual)
	{
		return;
	}

	int clip = g_Player[fromClient].offhandClip;
	int mode = g_Player[fromClient].fireMode;
	bool customMode = g_Player[fromClient].fireModeCustom;

	ClearDualState(fromClient, false, true);

	if (!IsValidSurvivor(toClient))
	{
		return;
	}

	int magnum = GetClientMagnumEntity(toClient);
	if (magnum == -1)
	{
		return;
	}

	g_Player[toClient].fireMode = mode;
	g_Player[toClient].fireModeCustom = customMode;
	ActivateDualMagnum(toClient, magnum, clip, true);
}

public void OnWeaponDropPost(int client, int weapon)
{
	if (client <= 0 || client > MaxClients || !g_Player[client].hasDual)
	{
		return;
	}

	if (!IsValidEntity(weapon))
	{
		return;
	}

	char cls[64];
	GetEntityClassname(weapon, cls, sizeof(cls));
	if (!StrEqual(cls, "weapon_pistol_magnum"))
	{
		return;
	}

	RequestFrame(Frame_CheckDroppedMagnum, GetClientUserId(client));
}

public void Frame_CheckDroppedMagnum(any userId)
{
	int client = GetClientOfUserId(userId);
	if (client <= 0 || !IsClientInGame(client) || !g_Player[client].hasDual)
	{
		return;
	}

	int magnum = GetClientMagnumEntity(client);
	if (magnum != -1)
	{
		g_Player[client].weaponRef = EntIndexToEntRef(magnum);
		return;
	}

	bool shouldDrop = g_cvEnable.BoolValue && g_cvDropOnSwap.BoolValue && IsValidSurvivor(client) && !g_Player[client].suppressNextDropSpawn;
	ClearDualState(client, shouldDrop, true);
}

public void OnWeaponSwitchPost(int client, int weapon)
{
	if (client <= 0 || client > MaxClients || !g_Player[client].hasDual)
	{
		return;
	}

	if (!IsHoldingActiveMagnum(client))
	{
		g_Player[client].pendingShot = false;
		g_Player[client].offhandReloading = false;
		g_Player[client].wasWeaponReloading = false;
		ClearPlayerHud(client);
	}
	else
	{
		int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
		if (active > MaxClients && IsValidEntity(active))
		{
			g_Player[client].weaponRef = EntIndexToEntRef(active);
		}
		if (g_cvWorldModel.BoolValue)
		{
			EnsureOffhandProp(client);
		}
		UpdatePlayerHud(client, true);
	}
}

public void Event_WeaponReload(Event event, const char[] name, bool dontBroadcast)
{
	if (!g_cvEnable.BoolValue)
	{
		return;
	}

	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!IsValidSurvivor(client) || !g_Player[client].hasDual)
	{
		return;
	}

	if (!IsHoldingActiveMagnum(client))
	{
		return;
	}

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (active <= MaxClients || !IsValidEntity(active))
	{
		return;
	}

	g_Player[client].pendingShot = false;
	g_Player[client].offhandReloading = false;
	g_Player[client].wasWeaponReloading = true;
	g_Player[client].reloadStartClip = GetEntProp(active, Prop_Send, "m_iClip1");
	UpdatePlayerHud(client, true);
}

public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
	if (!g_cvEnable.BoolValue)
	{
		return;
	}

	char weaponName[64];
	event.GetString("weapon", weaponName, sizeof(weaponName));
	if (!StrEqual(weaponName, "pistol_magnum"))
	{
		return;
	}

	int client = GetClientOfUserId(event.GetInt("userid"));
	if (!IsValidSurvivor(client) || !g_Player[client].hasDual)
	{
		return;
	}

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (active <= MaxClients || !IsValidEntity(active))
	{
		return;
	}

	char cls[64];
	GetEntityClassname(active, cls, sizeof(cls));
	if (!StrEqual(cls, "weapon_pistol_magnum"))
	{
		return;
	}

	g_Player[client].weaponRef = EntIndexToEntRef(active);

	if (!CanUseOffhandNow(client, active))
	{
		return;
	}

	// Interrupt standalone off-hand reload if player starts firing right gun
	if (g_Player[client].offhandReloading)
	{
		g_Player[client].offhandReloading = false;
	}

	if (g_Player[client].offhandClip <= 0)
	{
		UpdatePlayerHud(client, true);
		return;
	}

	int mode = g_Player[client].fireMode;
	if (mode == FIRE_MODE_ALTERNATING)
	{
		float delay = ClampFloat(g_cvAltDelay.FloatValue, 0.04, 0.28);
		g_Player[client].pendingShot = true;
		g_Player[client].pendingShotTime = GetEngineTime() + delay;
	}
	else if (mode == FIRE_MODE_SALVO)
	{
		FireOffhandMagnum(client, active, true);
	}

	UpdatePlayerHud(client, true);
}

// =========================================================================
// Console / Chat Commands
// =========================================================================

public Action Cmd_GiveDualMagnum(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[双持马格南] 该指令仅限游戏内玩家使用。");
		return Plugin_Handled;
	}

	if (!g_cvEnable.BoolValue)
	{
		PrintToChat(client, "\x04[双持马格南]\x01 插件当前已关闭。");
		return Plugin_Handled;
	}

	if (!g_cvCmdEnable.BoolValue)
	{
		PrintToChat(client, "\x04[双持马格南]\x01 指令领取已关闭，请在地图中手持马格南并按 E 拾取第二把马格南升级。");
		return Plugin_Handled;
	}

	if (g_cvAdminOnly.BoolValue && !IsClientAdmin(client))
	{
		PrintToChat(client, "\x04[双持马格南]\x01 当前仅限管理员使用领取指令。");
		return Plugin_Handled;
	}

	if (!IsValidSurvivor(client))
	{
		PrintToChat(client, "\x04[双持马格南]\x01 仅限存活生还者使用。");
		return Plugin_Handled;
	}

	if (g_Player[client].hasDual)
	{
		int magnum = GetClientMagnumEntity(client);
		if (magnum != -1)
		{
			g_Player[client].offhandClip = g_cvOffhandClip.IntValue;
			PrintToChat(client, "\x04[双持马格南]\x01 你已处于双持状态（左手弹匣已补满）。使用 \x05!dmagmode\x01 切换开火模式，\x05!dropmag\x01 拆分丢出第二把。");
			UpdatePlayerHud(client, true);
			return Plugin_Handled;
		}
		g_Player[client].hasDual = false;
	}

	float now = GetEngineTime();
	float cd = g_cvCooldown.FloatValue;
	if (!IsClientAdmin(client) && cd > 0.0 && (now - g_Player[client].lastCmdTime) < cd)
	{
		float remain = cd - (now - g_Player[client].lastCmdTime);
		PrintToChat(client, "\x04[双持马格南]\x01 领取指令冷却中，还需 \x03%.1f\x01 秒。", remain);
		return Plugin_Handled;
	}

	int magnum = GetClientMagnumEntity(client);
	if (magnum == -1)
	{
		int existingSlot1 = GetPlayerWeaponSlot(client, 1);
		if (existingSlot1 != -1 && IsValidEntity(existingSlot1))
		{
			SDKHooks_DropWeapon(client, existingSlot1, NULL_VECTOR, NULL_VECTOR);
		}
		magnum = GivePlayerItem(client, "weapon_pistol_magnum");
		if (magnum == -1 || !IsValidEntity(magnum))
		{
			PrintToChat(client, "\x04[双持马格南]\x01 无法给予马格南手枪，请稍后再试。");
			return Plugin_Handled;
		}
		EquipPlayerWeapon(client, magnum);
	}

	g_Player[client].lastCmdTime = now;
	ActivateDualMagnum(client, magnum, g_cvOffhandClip.IntValue, false);
	return Plugin_Handled;
}

public Action Cmd_SwitchMode(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		return Plugin_Handled;
	}

	if (!g_cvEnable.BoolValue)
	{
		PrintToChat(client, "\x04[双持马格南]\x01 插件当前已关闭。");
		return Plugin_Handled;
	}

	int newMode;
	if (args >= 1)
	{
		char arg[16];
		GetCmdArg(1, arg, sizeof(arg));
		newMode = StringToInt(arg);
		if (newMode < FIRE_MODE_ALTERNATING || newMode > FIRE_MODE_MANUAL)
		{
			PrintToChat(client, "\x04[双持马格南]\x01 用法：\x05!dmagmode <0|1|2>\x01（0=交替连发，1=双发齐射，2=手动中键副手）");
			return Plugin_Handled;
		}
	}
	else
	{
		newMode = (g_Player[client].fireMode + 1) % 3;
	}

	g_Player[client].fireMode = newMode;
	g_Player[client].fireModeCustom = true;
	g_Player[client].pendingShot = false;

	EmitSoundToClient(client, SOUND_MODE_CLICK, SOUND_FROM_PLAYER, SNDCHAN_AUTO, SNDLEVEL_NONE, SND_NOFLAGS, 0.7);

	char modeLabel[32];
	GetFireModeName(newMode, modeLabel, sizeof(modeLabel));
	PrintToChat(client, "\x04[双持马格南]\x01 开火模式已切换为：\x05%s\x01。", modeLabel);

	if (g_Player[client].hasDual && IsHoldingActiveMagnum(client))
	{
		UpdatePlayerHud(client, true);
	}
	return Plugin_Handled;
}

public Action Cmd_DropSecondMagnum(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		return Plugin_Handled;
	}

	if (!IsValidSurvivor(client) || !g_Player[client].hasDual)
	{
		PrintToChat(client, "\x04[双持马格南]\x01 你当前没有装备双持马格南。");
		return Plugin_Handled;
	}

	int clip = ClampInt(g_Player[client].offhandClip, 0, MAX_RIGHT_CLIP);
	g_Player[client].suppressNextDropSpawn = true;
	ClearDualState(client, false, true);
	g_Player[client].suppressNextDropSpawn = false;

	DropMagnumInFront(client, clip);
	EmitSoundToAll(SOUND_EQUIP, client, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.85, 95);
	PrintToChat(client, "\x04[双持马格南]\x01 已拆分并丢出第二把马格南，当前恢复单持状态。");
	return Plugin_Handled;
}

public Action Cmd_Help(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		return Plugin_Handled;
	}

	char modeLabel[32];
	GetFireModeName(g_Player[client].fireMode, modeLabel, sizeof(modeLabel));

	PrintToChat(client, "\x04========== [双持马格南 v%s 使用说明] ==========", PLUGIN_VERSION);
	PrintToChat(client, "\x05获取方式\x01：手持马格南时对准地上第二把马格南按 \x03E\x01 升级；或输入 \x05!dmag\x01 领取");
	PrintToChat(client, "\x05开火模式\x01（当前：\x03%s\x01）：输入 \x05!dmagmode <0|1|2>\x01 或 \x05!dm\x01 切换", modeLabel);
	PrintToChat(client, "  \x030\x01=交替连发（默认，右枪后自动错峰补左枪）  \x031\x01=双发齐射  \x032\x01=手动中键副手");
	PrintToChat(client, "\x05按键操作\x01：\x03鼠标中键\x01 随时单独发射左枪 | \x03R\x01 双枪同步换弹（右枪满弹时可单独换左枪） | \x05!dropmag\x01 拆枪分给队友");
	return Plugin_Handled;
}

// =========================================================================
// Player Input & Frame Loop
// =========================================================================

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	if (!g_cvEnable.BoolValue || client <= 0 || client > MaxClients || !IsClientInGame(client))
	{
		return Plugin_Continue;
	}

	bool useDown = (buttons & IN_USE) != 0;
	bool reloadDown = (buttons & IN_RELOAD) != 0;
	bool zoomDown = (buttons & IN_ZOOM) != 0;

	bool usePressed = useDown && !g_Player[client].wasUseDown;
	bool reloadPressed = reloadDown && !g_Player[client].wasReloadDown;
	bool zoomPressed = zoomDown && !g_Player[client].wasZoomDown;

	g_Player[client].wasUseDown = useDown;
	g_Player[client].wasReloadDown = reloadDown;
	g_Player[client].wasZoomDown = zoomDown;

	if (!IsValidSurvivor(client) || IsFakeClient(client))
	{
		return Plugin_Continue;
	}

	float now = GetEngineTime();

	// 1. Natural pickup upgrade on pressing E while already holding a single Magnum
	if (usePressed && !g_Player[client].hasDual && g_cvAllowPickup.BoolValue)
	{
		if ((now - g_Player[client].lastPickupTime) >= 0.35 && !IsClientIncapacitated(client) && !IsClientPinned(client))
		{
			int slotMagnum = GetClientMagnumEntity(client);
			if (slotMagnum != -1)
			{
				TryPickupSecondMagnum(client, slotMagnum, now);
			}
		}
	}

	if (!g_Player[client].hasDual)
	{
		return Plugin_Continue;
	}

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (active <= MaxClients || !IsValidEntity(active) || !IsMagnumEntity(active))
	{
		return Plugin_Continue;
	}

	// 2. Manual middle-click (IN_ZOOM) off-hand shot (available in all modes)
	if (zoomPressed && CanUseOffhandNow(client, active))
	{
		if (g_Player[client].offhandClip > 0 && now >= g_Player[client].nextOffhandFireTime)
		{
			g_Player[client].offhandReloading = false;
			g_Player[client].pendingShot = false;
			FireOffhandMagnum(client, active, false);
			g_Player[client].nextOffhandFireTime = now + ClampFloat(g_cvOffhandCooldown.FloatValue, 0.10, 1.0);
			UpdatePlayerHud(client, true);
		}
		else if (g_Player[client].offhandClip <= 0 && !g_Player[client].offhandReloading)
		{
			// Start off-hand tactical reload if right gun is full and player taps middle-click on empty left mag
			int rightClip = GetEntProp(active, Prop_Send, "m_iClip1");
			if (rightClip >= MAX_RIGHT_CLIP)
			{
				StartOffhandReload(client, now);
			}
		}
	}

	// 3. Standalone left-hand tactical reload when right gun is full (8/8) and player presses R
	if (reloadPressed && !g_Player[client].offhandReloading)
	{
		int rightClip = GetEntProp(active, Prop_Send, "m_iClip1");
		int maxOffhand = g_cvOffhandClip.IntValue;
		bool inReload = HasEntProp(active, Prop_Send, "m_bInReload") && GetEntProp(active, Prop_Send, "m_bInReload") != 0;

		if (!inReload && rightClip >= MAX_RIGHT_CLIP && g_Player[client].offhandClip < maxOffhand && CanUseOffhandNow(client, active))
		{
			StartOffhandReload(client, now);
		}
	}

	return Plugin_Continue;
}

public void OnGameFrame()
{
	if (!g_cvEnable.BoolValue || !g_bMapActive)
	{
		return;
	}

	float now = GetEngineTime();

	for (int i = 1; i <= MaxClients; i++)
	{
		if (!g_Player[i].hasDual)
		{
			continue;
		}

		if (!IsClientInGame(i) || !IsPlayerAlive(i) || GetClientTeam(i) != 2)
		{
			ClearDualState(i, false, true);
			continue;
		}

		int magnum = GetClientMagnumEntity(i);
		if (magnum == -1)
		{
			bool shouldDrop = g_cvDropOnSwap.BoolValue && !g_Player[i].suppressNextDropSpawn;
			ClearDualState(i, shouldDrop, true);
			continue;
		}
		g_Player[i].weaponRef = EntIndexToEntRef(magnum);

		int active = GetEntPropEnt(i, Prop_Send, "m_hActiveWeapon");
		bool holdingMagnum = (active == magnum);

		// Cancel off-hand actions if switched away
		if (!holdingMagnum)
		{
			g_Player[i].pendingShot = false;
			g_Player[i].offhandReloading = false;
			g_Player[i].wasWeaponReloading = false;
			if (g_Player[i].hudVisible)
			{
				ClearPlayerHud(i);
			}
			continue;
		}

		// Check native right-hand reload state transitions
		bool inReload = HasEntProp(magnum, Prop_Send, "m_bInReload") && GetEntProp(magnum, Prop_Send, "m_bInReload") != 0;
		if (inReload)
		{
			g_Player[i].pendingShot = false;
			g_Player[i].offhandReloading = false;
			if (!g_Player[i].wasWeaponReloading)
			{
				g_Player[i].wasWeaponReloading = true;
				g_Player[i].reloadStartClip = GetEntProp(magnum, Prop_Send, "m_iClip1");
			}
		}
		else if (g_Player[i].wasWeaponReloading)
		{
			g_Player[i].wasWeaponReloading = false;
			int curClip = GetEntProp(magnum, Prop_Send, "m_iClip1");
			if (curClip > g_Player[i].reloadStartClip || curClip >= MAX_RIGHT_CLIP)
			{
				int maxOffhand = g_cvOffhandClip.IntValue;
				if (g_Player[i].offhandClip < maxOffhand)
				{
					g_Player[i].offhandClip = maxOffhand;
					EmitSoundToClient(i, SOUND_CLIP_IN, SOUND_FROM_PLAYER, SNDCHAN_AUTO, SNDLEVEL_NONE, SND_NOFLAGS, 0.75, 108);
				}
				UpdatePlayerHud(i, true);
			}
		}

		// Handle standalone left-hand tactical reload completion
		if (g_Player[i].offhandReloading)
		{
			if (!CanUseOffhandNow(i, magnum))
			{
				g_Player[i].offhandReloading = false;
			}
			else if (now >= g_Player[i].offhandReloadEndTime)
			{
				g_Player[i].offhandReloading = false;
				g_Player[i].offhandClip = g_cvOffhandClip.IntValue;
				EmitSoundToAll(SOUND_CLIP_IN, i, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.85, 106);
				UpdatePlayerHud(i, true);
			}
		}

		// Execute scheduled alternating follow-up shot
		if (g_Player[i].pendingShot && now >= g_Player[i].pendingShotTime)
		{
			g_Player[i].pendingShot = false;
			if (!inReload && CanUseOffhandNow(i, magnum) && g_Player[i].offhandClip > 0)
			{
				FireOffhandMagnum(i, magnum, false);
				UpdatePlayerHud(i, true);
			}
		}

		// Query client third-person shoulder convar periodically for self visibility
		if (!IsFakeClient(i) && g_cvWorldModel.BoolValue && !g_cvWorldModelSelf.BoolValue && now >= g_Player[i].nextCamQueryTime)
		{
			g_Player[i].nextCamQueryTime = now + 0.5;
			QueryClientConVar(i, "c_thirdpersonshoulder", OnQueryThirdPersonShoulder);
		}

		// Update 3rd-person left-hand Desert Eagle visual prop
		if (g_cvWorldModel.BoolValue)
		{
			UpdateOffhandPropTransform(i, now);
		}

		// Periodic HUD refresh
		if (g_cvHud.BoolValue && !IsFakeClient(i) && (now - g_Player[i].lastHudTime) >= 0.25)
		{
			UpdatePlayerHud(i, false);
		}
	}
}

void StartOffhandReload(int client, float now)
{
	float dur = ClampFloat(g_cvReloadTime.FloatValue, 0.5, 5.0);
	g_Player[client].pendingShot = false;
	g_Player[client].offhandReloading = true;
	g_Player[client].offhandReloadEndTime = now + dur;
	EmitSoundToAll(SOUND_CLIP_OUT, client, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.85, 105);
	UpdatePlayerHud(client, true);
}

// =========================================================================
// Natural Pickup Detection
// =========================================================================

void TryPickupSecondMagnum(int client, int ownedMagnum, float now)
{
	float eyePos[3], eyeAng[3], eyeFwd[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, eyeFwd, NULL_VECTOR, NULL_VECTOR);

	int bestEnt = -1;
	int bestType = 0; // 1=loose weapon_pistol_magnum, 2=spawn pile
	float bestScore = -1.0;

	// Scan loose dropped weapon_pistol_magnum
	int ent = -1;
	while ((ent = FindEntityByClassname(ent, "weapon_pistol_magnum")) != -1)
	{
		if (ent == ownedMagnum || !IsValidEntity(ent))
		{
			continue;
		}
		if (HasEntProp(ent, Prop_Send, "m_hOwnerEntity") && GetEntPropEnt(ent, Prop_Send, "m_hOwnerEntity") != -1)
		{
			continue;
		}
		float score = ScorePickupCandidate(client, ent, eyePos, eyeFwd);
		if (score > bestScore)
		{
			bestScore = score;
			bestEnt = ent;
			bestType = 1;
		}
	}

	// Scan dedicated weapon_pistol_magnum_spawn and generic weapon_spawn (m_weaponID == 32)
	if (g_cvAllowSameSpawn.BoolValue)
	{
		ent = -1;
		while ((ent = FindEntityByClassname(ent, "weapon_pistol_magnum_spawn")) != -1)
		{
			if (!IsValidEntity(ent))
			{
				continue;
			}
			float score = ScorePickupCandidate(client, ent, eyePos, eyeFwd);
			if (score > bestScore)
			{
				bestScore = score;
				bestEnt = ent;
				bestType = 2;
			}
		}

		ent = -1;
		while ((ent = FindEntityByClassname(ent, "weapon_spawn")) != -1)
		{
			if (!IsValidEntity(ent))
			{
				continue;
			}
			if (!HasEntProp(ent, Prop_Send, "m_weaponID") || GetEntProp(ent, Prop_Send, "m_weaponID") != WEAPON_ID_MAGNUM)
			{
				continue;
			}
			float score = ScorePickupCandidate(client, ent, eyePos, eyeFwd);
			if (score > bestScore)
			{
				bestScore = score;
				bestEnt = ent;
				bestType = 2;
			}
		}
	}

	if (bestEnt == -1)
	{
		return;
	}

	g_Player[client].lastPickupTime = now;

	int maxOffhand = g_cvOffhandClip.IntValue;
	int startClip = maxOffhand;

	if (bestType == 1)
	{
		if (HasEntProp(bestEnt, Prop_Send, "m_iClip1"))
		{
			int groundClip = GetEntProp(bestEnt, Prop_Send, "m_iClip1");
			if (groundClip > 0 && groundClip <= maxOffhand)
			{
				startClip = groundClip;
			}
		}
		RemoveEntity(bestEnt);
	}
	else if (bestType == 2)
	{
		int flags = HasEntProp(bestEnt, Prop_Data, "m_spawnflags") ? GetEntProp(bestEnt, Prop_Data, "m_spawnflags") : 0;
		if ((flags & SF_WEAPON_SPAWN_INFINITE) == 0 && HasEntProp(bestEnt, Prop_Data, "m_itemCount"))
		{
			int itemCount = GetEntProp(bestEnt, Prop_Data, "m_itemCount");
			if (itemCount > 1)
			{
				SetEntProp(bestEnt, Prop_Data, "m_itemCount", itemCount - 1);
			}
			else if (itemCount == 1)
			{
				RemoveEntity(bestEnt);
			}
		}
	}

	ActivateDualMagnum(client, ownedMagnum, startClip, false);
}

float ScorePickupCandidate(int client, int ent, const float eyePos[3], const float eyeFwd[3])
{
	float entPos[3];
	GetEntPropVector(ent, Prop_Send, "m_vecOrigin", entPos);
	entPos[2] += 4.0;

	float toEnt[3];
	SubtractVectors(entPos, eyePos, toEnt);
	float dist = GetVectorLength(toEnt);
	if (dist > PICKUP_MAX_DISTANCE || dist < 1.0)
	{
		return -1.0;
	}

	ScaleVector(toEnt, 1.0 / dist);
	float dot = GetVectorDotProduct(eyeFwd, toEnt);
	if (dot < PICKUP_MIN_DOT)
	{
		return -1.0;
	}

	// Ensure no solid wall separates player from the ground Magnum
	Handle trace = TR_TraceRayFilterEx(eyePos, entPos, MASK_SOLID_BRUSHONLY, RayType_EndPoint, TraceFilter_WorldOnly, client);
	bool blocked = TR_DidHit(trace) && TR_GetFraction(trace) < 0.96;
	delete trace;

	if (blocked)
	{
		return -1.0;
	}

	// Prefer candidates closest to center crosshair, tie-break by distance
	return dot * 100.0 - dist * 0.1;
}

public bool TraceFilter_WorldOnly(int entity, int contentsMask, any data)
{
	return (entity == 0);
}

// =========================================================================
// Dual State Activation & Cleanup
// =========================================================================

void ActivateDualMagnum(int client, int magnumEnt, int offhandClip, bool silent)
{
	g_Player[client].hasDual = true;
	g_Player[client].weaponRef = EntIndexToEntRef(magnumEnt);
	g_Player[client].offhandClip = ClampInt(offhandClip, 0, g_cvOffhandClip.IntValue);
	if (!g_Player[client].fireModeCustom)
	{
		g_Player[client].fireMode = ClampInt(g_cvFireMode.IntValue, FIRE_MODE_ALTERNATING, FIRE_MODE_MANUAL);
	}
	g_Player[client].pendingShot = false;
	g_Player[client].offhandReloading = false;
	g_Player[client].wasWeaponReloading = false;
	g_Player[client].nextOffhandFireTime = 0.0;
	g_Player[client].nextCamQueryTime = 0.0;

	if (g_cvWorldModel.BoolValue)
	{
		EnsureOffhandProp(client);
	}

	if (!silent)
	{
		EmitSoundToAll(SOUND_EQUIP, client, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.9, 105);
		if (!IsFakeClient(client))
		{
			char modeLabel[32];
			GetFireModeName(g_Player[client].fireMode, modeLabel, sizeof(modeLabel));
			PrintToChat(client, "\x04[双持马格南]\x01 已升级为\x05双持马格南\x01（双弹匣 %d+%d 发 | 模式：\x03%s\x01）！输入 \x05!dmagmode\x01 切模式，\x05!dmaghelp\x01 查看说明。",
				MAX_RIGHT_CLIP, g_cvOffhandClip.IntValue, modeLabel);
		}
	}

	if (IsHoldingActiveMagnum(client))
	{
		UpdatePlayerHud(client, true);
	}
}

void ClearDualState(int client, bool dropSecondOnGround, bool clearHud)
{
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	bool hadDual = g_Player[client].hasDual;
	int savedClip = ClampInt(g_Player[client].offhandClip, 0, MAX_RIGHT_CLIP);

	g_Player[client].hasDual = false;
	g_Player[client].weaponRef = INVALID_ENT_REFERENCE;
	g_Player[client].offhandClip = 0;
	g_Player[client].pendingShot = false;
	g_Player[client].offhandReloading = false;
	g_Player[client].wasWeaponReloading = false;

	DestroyOffhandProp(client);

	if (clearHud)
	{
		ClearPlayerHud(client);
	}

	if (hadDual && dropSecondOnGround && IsClientInGame(client))
	{
		DropMagnumAtClient(client, savedClip);
	}
}

void DropMagnumInFront(int client, int clip)
{
	float eyePos[3], eyeAng[3], fwd[3], spawnPos[3], spawnAng[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, fwd, NULL_VECTOR, NULL_VECTOR);

	spawnPos[0] = eyePos[0] + fwd[0] * 32.0;
	spawnPos[1] = eyePos[1] + fwd[1] * 32.0;
	spawnPos[2] = eyePos[2] - 10.0;

	spawnAng[0] = 0.0;
	spawnAng[1] = eyeAng[1];
	spawnAng[2] = 0.0;

	int gun = SpawnGroundMagnum(spawnPos, spawnAng, clip);
	if (gun != -1)
	{
		float vel[3];
		vel[0] = fwd[0] * 140.0;
		vel[1] = fwd[1] * 140.0;
		vel[2] = 60.0;
		TeleportEntity(gun, NULL_VECTOR, NULL_VECTOR, vel);
	}
}

void DropMagnumAtClient(int client, int clip)
{
	float origin[3], ang[3];
	GetClientAbsOrigin(client, origin);
	GetClientAbsAngles(client, ang);

	origin[2] += 24.0;
	ang[0] = 0.0;
	ang[2] = 0.0;

	int gun = SpawnGroundMagnum(origin, ang, clip);
	if (gun != -1)
	{
		float vel[3];
		vel[0] = GetRandomFloat(-65.0, 65.0);
		vel[1] = GetRandomFloat(-65.0, 65.0);
		vel[2] = 85.0;
		TeleportEntity(gun, NULL_VECTOR, NULL_VECTOR, vel);
	}
}

int SpawnGroundMagnum(const float pos[3], const float ang[3], int clip)
{
	int gun = CreateEntityByName("weapon_pistol_magnum");
	if (gun == -1)
	{
		return -1;
	}

	TeleportEntity(gun, pos, ang, NULL_VECTOR);
	DispatchSpawn(gun);
	ActivateEntity(gun);

	if (HasEntProp(gun, Prop_Send, "m_iClip1"))
	{
		SetEntProp(gun, Prop_Send, "m_iClip1", ClampInt(clip, 0, MAX_RIGHT_CLIP));
	}
	return gun;
}

// =========================================================================
// Off-Hand Magnum Ballistics, Penetration & Damage
// =========================================================================

void FireOffhandMagnum(int client, int weaponEnt, bool isSalvo)
{
	if (g_Player[client].offhandClip <= 0)
	{
		return;
	}

	g_Player[client].offhandClip--;
	g_Player[client].lastOffhandFireTime = GetEngineTime();

	float eyePos[3], eyeAng[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);

	float fwd[3], right[3], up[3];
	GetAngleVectors(eyeAng, fwd, right, up);

	// Compute realistic spread (reduced when crouching or equipped with laser sight)
	float spreadDeg = g_cvSpread.FloatValue;
	if (isSalvo)
	{
		spreadDeg += 0.45;
	}

	int flags = GetEntityFlags(client);
	if ((flags & FL_ONGROUND) == 0)
	{
		spreadDeg *= 2.0;
	}
	else if ((flags & FL_DUCKING) != 0)
	{
		spreadDeg *= 0.45;
	}
	else
	{
		float vel[3];
		GetEntPropVector(client, Prop_Data, "m_vecVelocity", vel);
		if (GetVectorLength(vel) > 120.0)
		{
			spreadDeg *= 1.35;
		}
	}

	if (HasEntProp(weaponEnt, Prop_Send, "m_upgradeBitVec") && (GetEntProp(weaponEnt, Prop_Send, "m_upgradeBitVec") & 4) != 0)
	{
		spreadDeg *= 0.5;
	}

	float shotAng[3];
	shotAng[0] = eyeAng[0] + GetRandomFloat(-spreadDeg, spreadDeg);
	shotAng[1] = eyeAng[1] + GetRandomFloat(-spreadDeg, spreadDeg);
	shotAng[2] = 0.0;

	float shotDir[3];
	GetAngleVectors(shotAng, shotDir, NULL_VECTOR, NULL_VECTOR);

	// Visual muzzle position slightly left of crosshair
	float muzzlePos[3];
	muzzlePos[0] = eyePos[0] + fwd[0] * 22.0 - right[0] * 8.0 - up[0] * 5.0;
	muzzlePos[1] = eyePos[1] + fwd[1] * 22.0 - right[1] * 8.0 - up[1] * 5.0;
	muzzlePos[2] = eyePos[2] + fwd[2] * 22.0 - right[2] * 8.0 - up[2] * 5.0;

	// Audio: use SNDCHAN_AUTO + slightly lower pitch for rich twin-Desert-Eagle feel
	EmitSoundToAll(SOUND_MAGNUM_FIRE, client, SNDCHAN_AUTO, SNDLEVEL_GUNFIRE, SND_NOFLAGS, 0.90, GetRandomInt(95, 98));

	// Muzzle flash particle at left muzzle
	ShowParticle(muzzlePos, shotAng, PARTICLE_MUZZLE, 0.08);

	// Visual recoil kick
	float recoil = g_cvRecoil.FloatValue;
	if (recoil > 0.0 && HasEntProp(client, Prop_Send, "m_vecPunchAngle"))
	{
		float punch[3];
		GetEntPropVector(client, Prop_Send, "m_vecPunchAngle", punch);
		punch[0] -= recoil * 1.15;
		punch[1] += GetRandomFloat(-0.35, 0.45) * recoil;
		SetEntPropVector(client, Prop_Send, "m_vecPunchAngle", punch);
	}

	// Penetration raycast loop
	int maxPen = ClampInt(g_cvPenetration.IntValue, 1, 8);
	float decay = ClampFloat(g_cvPenetrationDecay.FloatValue, 0.1, 1.0);
	float baseDmg = g_cvDamage.FloatValue;

	float curStart[3], finalEnd[3];
	curStart[0] = eyePos[0];
	curStart[1] = eyePos[1];
	curStart[2] = eyePos[2];

	finalEnd[0] = eyePos[0] + shotDir[0] * MAX_SHOT_DISTANCE;
	finalEnd[1] = eyePos[1] + shotDir[1] * MAX_SHOT_DISTANCE;
	finalEnd[2] = eyePos[2] + shotDir[2] * MAX_SHOT_DISTANCE;

	g_iTraceAttacker = client;
	g_iTraceIgnoreCount = 0;
	g_bTraceAllowFF = g_cvFriendlyFire.BoolValue;

	float remainingDist = MAX_SHOT_DISTANCE;
	float curDmg = baseDmg;

	for (int hitStep = 0; hitStep < maxPen && remainingDist > 4.0; hitStep++)
	{
		float segEnd[3];
		segEnd[0] = curStart[0] + shotDir[0] * remainingDist;
		segEnd[1] = curStart[1] + shotDir[1] * remainingDist;
		segEnd[2] = curStart[2] + shotDir[2] * remainingDist;

		Handle trace = TR_TraceRayFilterEx(curStart, segEnd, MASK_SHOT, RayType_EndPoint, TraceFilter_OffhandShot, client);
		if (!TR_DidHit(trace))
		{
			finalEnd[0] = segEnd[0];
			finalEnd[1] = segEnd[1];
			finalEnd[2] = segEnd[2];
			delete trace;
			break;
		}

		float hitPos[3], hitNormal[3];
		TR_GetEndPosition(hitPos, trace);
		TR_GetPlaneNormal(trace, hitNormal);
		int hitEnt = TR_GetEntityIndex(trace);
		int hitGroup = TR_GetHitGroup(trace);
		delete trace;

		finalEnd[0] = hitPos[0];
		finalEnd[1] = hitPos[1];
		finalEnd[2] = hitPos[2];

		// World geometry or non-entity solid stops bullet
		if (hitEnt <= 0 || !IsValidEntity(hitEnt))
		{
			SpawnWallImpactFX(hitPos, hitNormal);
			break;
		}

		bool isBioTarget = IsShootableLivingEntity(hitEnt);
		ApplyOffhandHitDamage(client, weaponEnt, hitEnt, hitGroup, curDmg, shotDir, hitPos, isBioTarget);

		if (isBioTarget)
		{
			if (hitGroup == 1)
			{
				ShowParticle(hitPos, shotAng, PARTICLE_BLOOD_HEADSHOT, 0.25);
			}
			else
			{
				ShowParticle(hitPos, shotAng, PARTICLE_BLOOD, 0.20);
			}
			EmitAmbientSound(SOUND_IMPACT_FLESH, hitPos, SOUND_FROM_WORLD, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.75);
		}
		else
		{
			SpawnWallImpactFX(hitPos, hitNormal);
			// Solid doors/props stop the bullet after receiving damage
			if (!IsPenetrableProp(hitEnt))
			{
				break;
			}
		}

		// Record hit entity so the next penetration pass skips it
		if (g_iTraceIgnoreCount < MAX_PENETRATION_ENTS)
		{
			g_iTraceIgnoreEnts[g_iTraceIgnoreCount++] = hitEnt;
		}

		float traveled = GetVectorDistance(curStart, hitPos);
		remainingDist -= (traveled + 3.0);
		curStart[0] = hitPos[0] + shotDir[0] * 3.0;
		curStart[1] = hitPos[1] + shotDir[1] * 3.0;
		curStart[2] = hitPos[2] + shotDir[2] * 3.0;
		curDmg *= decay;
	}

	// Draw crisp warm golden-white bullet tracer from left muzzle to final impact point
	if (g_cvTracer.BoolValue && g_iBeamSprite != -1)
	{
		int color[4] = { 255, 224, 150, 175 };
		TE_SetupBeamPoints(muzzlePos, finalEnd, g_iBeamSprite, 0, 0, 0, 0.06, 0.9, 0.25, 0, 0.0, color, 0);
		TE_SendToAll();
	}
}

public bool TraceFilter_OffhandShot(int entity, int contentsMask, any data)
{
	if (entity == g_iTraceAttacker)
	{
		return false;
	}

	for (int i = 0; i < g_iTraceIgnoreCount; i++)
	{
		if (entity == g_iTraceIgnoreEnts[i])
		{
			return false;
		}
	}

	// Ignore any dual-magnum decorative world props
	if (entity > MaxClients && IsPluginOffhandProp(entity))
	{
		return false;
	}

	if (entity >= 1 && entity <= MaxClients)
	{
		if (!IsClientInGame(entity) || !IsPlayerAlive(entity))
		{
			return false;
		}
		int team = GetClientTeam(entity);
		if (team == 2)
		{
			return g_bTraceAllowFF;
		}
		if (team == 3)
		{
			if (HasEntProp(entity, Prop_Send, "m_isGhost") && GetEntProp(entity, Prop_Send, "m_isGhost") != 0)
			{
				return false;
			}
			return true;
		}
		return false;
	}

	if (entity > MaxClients && IsValidEntity(entity))
	{
		char cls[64];
		GetEntityClassname(entity, cls, sizeof(cls));
		if (StrEqual(cls, "infected") || StrEqual(cls, "witch"))
		{
			if (HasEntProp(entity, Prop_Data, "m_lifeState") && GetEntProp(entity, Prop_Data, "m_lifeState") != 0)
			{
				return false;
			}
			if (HasEntProp(entity, Prop_Data, "m_iHealth") && GetEntProp(entity, Prop_Data, "m_iHealth") <= 0)
			{
				return false;
			}
		}
	}

	return true;
}

void ApplyOffhandHitDamage(int attacker, int weaponEnt, int victim, int hitGroup, float baseDamage, const float shotDir[3], const float hitPos[3], bool isBioTarget)
{
	if (victim <= 0 || !IsValidEntity(victim))
	{
		return;
	}

	float dmg = baseDamage;

	if (victim >= 1 && victim <= MaxClients)
	{
		int team = GetClientTeam(victim);
		if (team == 3)
		{
			int zClass = HasEntProp(victim, Prop_Send, "m_zombieClass") ? GetEntProp(victim, Prop_Send, "m_zombieClass") : 0;
			if (zClass != 8) // Tank does not take headshot multiplier in L4D2
			{
				if (hitGroup == 1)
				{
					dmg *= 4.0;
				}
				else if (hitGroup == 3)
				{
					dmg *= 1.25;
				}
				else if (hitGroup >= 4 && hitGroup <= 7)
				{
					dmg *= 0.75;
				}
			}
		}
		// Team 2 (survivor FF when l4d2_dmag_ff == 1): let L4D2 engine apply difficulty FF scaling natively via bypassHooks=false
	}
	else if (isBioTarget)
	{
		char cls[64];
		GetEntityClassname(victim, cls, sizeof(cls));
		if (StrEqual(cls, "infected"))
		{
			if (hitGroup == 1)
			{
				dmg *= 4.0;
			}
		}
		// Witch takes 1.0x base Magnum damage without 4x headshot multiplier
	}

	if (dmg <= 0.0)
	{
		return;
	}

	float forceVec[3];
	forceVec[0] = shotDir[0] * 420.0;
	forceVec[1] = shotDir[1] * 420.0;
	forceVec[2] = shotDir[2] * 420.0 + 40.0;

	int hpBefore = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
	bool godMode = (victim >= 1 && victim <= MaxClients && (GetEntityFlags(victim) & FL_GODMODE) != 0);

	// Use bypassHooks=false and pass actual weapon_pistol_magnum entity for authentic killfeed, FF scaling, and plugin compatibility
	SDKHooks_TakeDamage(victim, attacker, attacker, dmg, DMG_BULLET, weaponEnt, forceVec, hitPos, false);

	// Fallback via point_hurt only if target is a normal non-armored infected whose HP did not budge
	if (isBioTarget && !godMode && hpBefore > 0 && IsValidEntity(victim))
	{
		bool isSurvivor = (victim >= 1 && victim <= MaxClients && GetClientTeam(victim) == 2);
		if (!isSurvivor && !IsRiotInfected(victim))
		{
			int hpAfter = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
			if (hpAfter >= hpBefore)
			{
				ApplyPointHurtFallback(victim, attacker, RoundToCeil(dmg));
			}
		}
	}
}

void ApplyPointHurtFallback(int victim, int attacker, int damage)
{
	if (damage <= 0 || !IsValidEntity(victim))
	{
		return;
	}

	int pointHurt = EntRefToEntIndex(g_iPointHurtRef);
	if (pointHurt == INVALID_ENT_REFERENCE || !IsValidEntity(pointHurt))
	{
		pointHurt = CreateEntityByName("point_hurt");
		if (pointHurt == -1)
		{
			return;
		}
		DispatchKeyValue(pointHurt, "Damage", "10");
		DispatchKeyValue(pointHurt, "DamageType", "2");
		DispatchSpawn(pointHurt);
		g_iPointHurtRef = EntIndexToEntRef(pointHurt);
	}

	if (HasEntProp(victim, Prop_Send, "m_vecOrigin"))
	{
		float pos[3];
		GetEntPropVector(victim, Prop_Send, "m_vecOrigin", pos);
		TeleportEntity(pointHurt, pos, NULL_VECTOR, NULL_VECTOR);
	}

	char oldName[64];
	oldName[0] = '\0';
	if (HasEntProp(victim, Prop_Data, "m_iName"))
	{
		GetEntPropString(victim, Prop_Data, "m_iName", oldName, sizeof(oldName));
	}

	char targetName[32], dmgStr[16];
	FormatEx(targetName, sizeof(targetName), "l4d2_dmag_t%d", victim);
	IntToString(damage, dmgStr, sizeof(dmgStr));

	DispatchKeyValue(victim, "targetname", targetName);
	DispatchKeyValue(pointHurt, "DamageTarget", targetName);
	DispatchKeyValue(pointHurt, "Damage", dmgStr);
	DispatchKeyValue(pointHurt, "DamageType", "2");

	AcceptEntityInput(pointHurt, "Hurt", attacker);

	if (IsValidEntity(victim))
	{
		DispatchKeyValue(victim, "targetname", oldName);
	}
}

void DestroyPointHurt()
{
	int pointHurt = EntRefToEntIndex(g_iPointHurtRef);
	if (pointHurt != INVALID_ENT_REFERENCE && IsValidEntity(pointHurt))
	{
		RemoveEntity(pointHurt);
	}
	g_iPointHurtRef = INVALID_ENT_REFERENCE;
}

void SpawnWallImpactFX(const float pos[3], const float normal[3])
{
	TE_SetupSparks(pos, normal, 1, 2);
	TE_SendToAll();
	EmitAmbientSound(SOUND_IMPACT_CONCRETE, pos, SOUND_FROM_WORLD, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.70);
}

// =========================================================================
// Third-Person & Teammate Left-Hand Desert Eagle Prop
// =========================================================================

void EnsureOffhandProp(int client)
{
	if (!g_cvWorldModel.BoolValue || !IsValidSurvivor(client))
	{
		return;
	}

	int existing = EntRefToEntIndex(g_Player[client].propRef);
	if (existing != INVALID_ENT_REFERENCE && IsValidEntity(existing))
	{
		return;
	}

	int prop = CreateEntityByName("prop_dynamic_override");
	if (prop == -1)
	{
		return;
	}

	DispatchKeyValue(prop, "model", MODEL_MAGNUM);
	DispatchKeyValue(prop, "solid", "0");
	DispatchKeyValue(prop, "disableshadows", "1");
	DispatchKeyValue(prop, "disablereceiveshadows", "1");
	DispatchSpawn(prop);
	ActivateEntity(prop);

	if (HasEntProp(prop, Prop_Send, "m_CollisionGroup"))
	{
		SetEntProp(prop, Prop_Send, "m_CollisionGroup", 2);
	}

	g_Player[client].propRef = EntIndexToEntRef(prop);
	SDKHook(prop, SDKHook_SetTransmit, OnOffhandPropTransmit);
	UpdateOffhandPropTransform(client, GetEngineTime());
}

void DestroyOffhandProp(int client)
{
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	int prop = EntRefToEntIndex(g_Player[client].propRef);
	if (prop != INVALID_ENT_REFERENCE && IsValidEntity(prop))
	{
		RemoveEntity(prop);
	}
	g_Player[client].propRef = INVALID_ENT_REFERENCE;
}

void UpdateOffhandPropTransform(int client, float now)
{
	int prop = EntRefToEntIndex(g_Player[client].propRef);
	if (prop == INVALID_ENT_REFERENCE || !IsValidEntity(prop))
	{
		EnsureOffhandProp(client);
		prop = EntRefToEntIndex(g_Player[client].propRef);
		if (prop == INVALID_ENT_REFERENCE || !IsValidEntity(prop))
		{
			return;
		}
	}

	float eyePos[3], eyeAng[3], fwd[3], right[3], up[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, fwd, right, up);

	// Brief visual recoil kickback & muzzle rise for 0.15s after each off-hand shot
	float recoilT = 0.0;
	float dt = now - g_Player[client].lastOffhandFireTime;
	if (dt >= 0.0 && dt < 0.15)
	{
		recoilT = 1.0 - (dt / 0.15);
	}

	float fwdOff = g_cvPropFwd.FloatValue - recoilT * 3.5;
	float sideOff = g_cvPropSide.FloatValue;
	float zOff = g_cvPropZ.FloatValue + recoilT * 1.2;

	float pos[3];
	pos[0] = eyePos[0] + fwd[0] * fwdOff - right[0] * sideOff + up[0] * zOff;
	pos[1] = eyePos[1] + fwd[1] * fwdOff - right[1] * sideOff + up[1] * zOff;
	pos[2] = eyePos[2] + fwd[2] * fwdOff - right[2] * sideOff + up[2] * zOff;

	float ang[3];
	ang[0] = eyeAng[0] - recoilT * 18.0;
	ang[1] = NormalizeAngle(eyeAng[1] + g_cvPropYaw.FloatValue);
	ang[2] = 0.0;

	TeleportEntity(prop, pos, ang, NULL_VECTOR);
}

public Action OnOffhandPropTransmit(int entity, int viewer)
{
	if (!g_cvEnable.BoolValue || !g_cvWorldModel.BoolValue)
	{
		return Plugin_Handled;
	}

	int owner = FindOffhandPropOwner(entity);
	if (owner <= 0 || !IsValidSurvivor(owner) || !g_Player[owner].hasDual)
	{
		return Plugin_Handled;
	}

	if (!IsHoldingActiveMagnum(owner))
	{
		return Plugin_Handled;
	}

	// Hide from owner in first-person to avoid blocking screen; show in third-person or to teammates
	if (viewer == owner)
	{
		if (g_cvWorldModelSelf.BoolValue || IsClientInThirdPerson(owner))
		{
			return Plugin_Continue;
		}
		return Plugin_Handled;
	}

	return Plugin_Continue;
}

public void OnQueryThirdPersonShoulder(QueryCookie cookie, int client, ConVarQueryResult result, const char[] cvarName, const char[] cvarValue)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client))
	{
		return;
	}
	if (result == ConVarQuery_Okay)
	{
		g_Player[client].thirdPersonShoulder = (StringToInt(cvarValue) != 0);
	}
}

bool IsClientInThirdPerson(int client)
{
	if (g_Player[client].thirdPersonShoulder)
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_TimeForceExternalView"))
	{
		if (GetEntPropFloat(client, Prop_Send, "m_TimeForceExternalView") > GetGameTime())
		{
			return true;
		}
	}
	return false;
}

int FindOffhandPropOwner(int entity)
{
	int ref = EntIndexToEntRef(entity);
	for (int i = 1; i <= MaxClients; i++)
	{
		if (g_Player[i].propRef == ref)
		{
			return i;
		}
	}
	return 0;
}

bool IsPluginOffhandProp(int entity)
{
	return FindOffhandPropOwner(entity) > 0;
}

// =========================================================================
// HUD
// =========================================================================

void UpdatePlayerHud(int client, bool force)
{
	if (!g_cvHud.BoolValue || client <= 0 || !IsClientInGame(client) || IsFakeClient(client))
	{
		return;
	}

	float now = GetEngineTime();
	if (!force && (now - g_Player[client].lastHudTime) < 0.25)
	{
		return;
	}

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (active <= MaxClients || !IsValidEntity(active) || !IsMagnumEntity(active))
	{
		return;
	}

	g_Player[client].lastHudTime = now;
	g_Player[client].hudVisible = true;

	char modeLabel[32];
	GetFireModeName(g_Player[client].fireMode, modeLabel, sizeof(modeLabel));

	int rightClip = GetEntProp(active, Prop_Send, "m_iClip1");
	int leftClip = g_Player[client].offhandClip;
	int maxOffhand = g_cvOffhandClip.IntValue;

	if (g_Player[client].offhandReloading)
	{
		float remain = g_Player[client].offhandReloadEndTime - now;
		if (remain < 0.0)
		{
			remain = 0.0;
		}
		PrintHintText(client, "[双持马格南] 右: %d/%d | 左手换弹中 (%.1fs) | 模式: %s",
			rightClip, MAX_RIGHT_CLIP, remain, modeLabel);
	}
	else
	{
		PrintHintText(client, "[双持马格南] 右: %d/%d | 左: %d/%d (总 %d/%d) | 模式: %s",
			rightClip, MAX_RIGHT_CLIP, leftClip, maxOffhand,
			rightClip + leftClip, MAX_RIGHT_CLIP + maxOffhand, modeLabel);
	}
}

void ClearPlayerHud(int client)
{
	if (client > 0 && client <= MaxClients && g_Player[client].hudVisible)
	{
		g_Player[client].hudVisible = false;
		if (IsClientInGame(client) && !IsFakeClient(client))
		{
			PrintHintText(client, "");
		}
	}
}

// =========================================================================
// Helper Functions
// =========================================================================

void GetFireModeName(int mode, char[] buffer, int maxlen)
{
	if (mode == FIRE_MODE_SALVO)
	{
		strcopy(buffer, maxlen, "双发齐射");
	}
	else if (mode == FIRE_MODE_MANUAL)
	{
		strcopy(buffer, maxlen, "手动中键副手");
	}
	else
	{
		strcopy(buffer, maxlen, "交替连发");
	}
}

bool IsValidSurvivor(int client)
{
	return (client > 0 && client <= MaxClients && IsClientInGame(client) && IsPlayerAlive(client) && GetClientTeam(client) == 2);
}

bool IsClientAdmin(int client)
{
	return CheckCommandAccess(client, "sm_dmag_admin", ADMFLAG_GENERIC, true);
}

bool IsMagnumEntity(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
	{
		return false;
	}
	char cls[64];
	GetEntityClassname(entity, cls, sizeof(cls));
	return StrEqual(cls, "weapon_pistol_magnum");
}

int GetClientMagnumEntity(int client)
{
	int slot1 = GetPlayerWeaponSlot(client, 1);
	if (slot1 != -1 && IsMagnumEntity(slot1))
	{
		return slot1;
	}
	return -1;
}

bool IsHoldingActiveMagnum(int client)
{
	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	return IsMagnumEntity(active);
}

bool IsClientIncapacitated(int client)
{
	return (HasEntProp(client, Prop_Send, "m_isIncapacitated") && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0);
}

bool IsClientLedgeHanging(int client)
{
	return (HasEntProp(client, Prop_Send, "m_isHangingFromLedge") && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0);
}

bool IsClientPinned(int client)
{
	if (IsClientLedgeHanging(client))
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_pounceAttacker") && GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0)
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_tongueOwner") && GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0)
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_jockeyAttacker") && GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0)
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_pummelAttacker") && GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0)
	{
		return true;
	}
	if (HasEntProp(client, Prop_Send, "m_carryAttacker") && GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0)
	{
		return true;
	}
	return false;
}

bool CanUseOffhandNow(int client, int weaponEnt)
{
	if (!IsValidSurvivor(client) || !IsMagnumEntity(weaponEnt))
	{
		return false;
	}
	if (GetEntityMoveType(client) == MOVETYPE_LADDER)
	{
		return false;
	}
	if (IsClientPinned(client))
	{
		return false;
	}
	if (IsClientIncapacitated(client) && !g_cvIncap.BoolValue)
	{
		return false;
	}
	if (HasEntProp(weaponEnt, Prop_Send, "m_bInReload") && GetEntProp(weaponEnt, Prop_Send, "m_bInReload") != 0)
	{
		return false;
	}
	return true;
}

bool IsShootableLivingEntity(int entity)
{
	if (entity >= 1 && entity <= MaxClients)
	{
		return (IsClientInGame(entity) && IsPlayerAlive(entity));
	}
	if (entity > MaxClients && IsValidEntity(entity))
	{
		char cls[64];
		GetEntityClassname(entity, cls, sizeof(cls));
		return (StrEqual(cls, "infected") || StrEqual(cls, "witch"));
	}
	return false;
}

bool IsRiotInfected(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
	{
		return false;
	}
	char model[128];
	GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
	return (StrContains(model, "riot", false) != -1);
}

bool IsPenetrableProp(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
	{
		return false;
	}
	char cls[64];
	GetEntityClassname(entity, cls, sizeof(cls));
	return (StrEqual(cls, "func_breakable") || StrEqual(cls, "func_breakable_surf"));
}

int ClampInt(int value, int minVal, int maxVal)
{
	if (value < minVal)
	{
		return minVal;
	}
	if (value > maxVal)
	{
		return maxVal;
	}
	return value;
}

float ClampFloat(float value, float minVal, float maxVal)
{
	if (value < minVal)
	{
		return minVal;
	}
	if (value > maxVal)
	{
		return maxVal;
	}
	return value;
}

float NormalizeAngle(float ang)
{
	while (ang > 180.0)
	{
		ang -= 360.0;
	}
	while (ang < -180.0)
	{
		ang += 360.0;
	}
	return ang;
}
