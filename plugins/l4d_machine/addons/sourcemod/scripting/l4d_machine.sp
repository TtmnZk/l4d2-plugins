#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#define State_None 0
#define State_Scan 1
#define State_Sleep 2
#define State_Carry 3

#define MAX_MACHINES 64
#define ENEMY_ARRAY_SIZE 300

#define PARTICLE_MUZZLE_FLASH    "weapon_muzzle_flash_autoshotgun"
#define PARTICLE_WEAPON_TRACER   "weapon_tracers"
#define PARTICLE_WEAPON_TRACER2  "weapon_tracers_50cal"
#define PARTICLE_BLOOD           "blood_impact_red_01"
#define PARTICLE_BLOOD2          "blood_impact_headshot_01"

#define SOUND_IMPACT1            "physics/flesh/flesh_impact_bullet1.wav"
#define SOUND_IMPACT2            "physics/concrete/concrete_impact_bullet1.wav"
#define SOUND_FIRE               "weapons/50cal/50cal_shoot.wav"
#define MODEL_GUN                "models/w_models/weapons/w_minigun.mdl"
#define MODEL_GUN2               "models/w_models/weapons/50cal.mdl"
#define SPRITE_CORE              "materials/sprites/glow01.vmt"

int g_iMachineCount = 0;
int g_iGameMode = 0;
bool g_bL4D2 = false;

int g_iInfectedRef[ENEMY_ARRAY_SIZE];
int g_iInfectedCount = 0;

int g_iUseCount[MAXPLAYERS + 1];
int g_iShowMsg[MAXPLAYERS + 1];

float g_fScanTime = 0.0;
int g_iGunType[MAX_MACHINES];
int g_iGunState[MAX_MACHINES];
int g_iGunRef[MAX_MACHINES];
int g_iGunOwner[MAX_MACHINES];
int g_iGunUser[MAX_MACHINES];
int g_iGunEnemyRef[MAX_MACHINES];
int g_iGunTeam[MAX_MACHINES];
int g_iGunAmmo[MAX_MACHINES];
int g_iAmmoIndicator[MAX_MACHINES];
int g_iGunSpriteRef[MAX_MACHINES];

int g_iGunCarrier[MAX_MACHINES];
float g_fGunCarrierOrigin[MAX_MACHINES][3];
float g_fGunCarrierAngle[MAX_MACHINES][3];
float g_fGunAimAngle[MAX_MACHINES][3];

float g_fGunFireStopTime[MAX_MACHINES];
float g_fGunLastCarryTime[MAX_MACHINES];
float g_fGunFireTime[MAX_MACHINES];
float g_fGunFireTotalTime[MAX_MACHINES];
int g_iGunScanIndex[MAX_MACHINES];
float g_fGunHealth[MAX_MACHINES];
float g_fGunDamageRemainder[MAX_MACHINES];
float g_fGunLastLaserTime[MAX_MACHINES];

float g_fPressTime[MAX_MACHINES];
float g_fLastTime[MAX_MACHINES];
bool g_bWaitUseRelease[MAX_MACHINES];

int g_iPrevButtons[MAXPLAYERS + 1];
float g_fLastCarryDropTime[MAXPLAYERS + 1];
float g_fLastSISpawnRollTime[MAXPLAYERS + 1];

ArrayList g_hVanillaGuns = null;
int g_iLaserModel = -1;

int g_iPointHurtRef = INVALID_ENT_REFERENCE;
int g_iTraceIgnoreGun = -1;
int g_iTraceIgnoreCarrier = -1;
int g_iTraceGunTeam = 0;
int g_iLastLosBlockEnt = -1;
bool g_bDebugMode = false;
float g_fLastDebugPrint = 0.0;

ConVar g_cvEnable;
ConVar g_cvDmgInfected;
ConVar g_cvDmgSurvivor;
ConVar g_cvMaxCount;
ConVar g_cvRange;
ConVar g_cvOverheat;
ConVar g_cvAdminOnly;
ConVar g_cvMsg;
ConVar g_cvAmmoCount;
ConVar g_cvAmmoType;
ConVar g_cvAmmoRefill;
ConVar g_cvAllowCarry;
ConVar g_cvInfectedCarry;
ConVar g_cvInfectedAmmoType;
ConVar g_cvSISpawnChance;
ConVar g_cvTankSpawnChance;
ConVar g_cvSleepTime;
ConVar g_cvFireRate;
ConVar g_cvHealth;
ConVar g_cvBetrayChance;
ConVar g_cvAutoDamageScale;
ConVar g_cvDamageMode;

float g_fFireInterval = 0.1;
float g_fFireOverHeatTime = 10.0;
float g_fFireRange = 1000.0;
float g_fSleepTime = 300.0;
int g_iGunAmmoCount = 2000;

public Plugin myinfo =
{
	name = "Machine",
	author = "Pan Xiaohai (SM 1.12+ adapted)",
	description = "Intelligent Machine Gun for L4D & L4D2",
	version = "1.21",
	url = "https://forums.alliedmods.net/showthread.php?p=1531345"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	EngineVersion engine = GetEngineVersion();
	if (engine == Engine_Left4Dead2)
	{
		g_bL4D2 = true;
		return APLRes_Success;
	}
	if (engine == Engine_Left4Dead)
	{
		g_bL4D2 = false;
		return APLRes_Success;
	}

	strcopy(error, err_max, "Plugin only supports Left 4 Dead and Left 4 Dead 2.");
	return APLRes_SilentFailure;
}

public void OnPluginStart()
{
	GameCheck();

	g_cvEnable       = CreateConVar("l4d_machine_enable", "2", "0:disable, 1:enable in coop mode, 2: enable in all mode");
	g_cvDmgInfected  = CreateConVar("l4d_machine_damage_to_infected", "15.0", "bullet damage");
	g_cvDmgSurvivor  = CreateConVar("l4d_machine_damage_to_survivor", "2.0", "bullet damage");
	g_cvMaxCount     = CreateConVar("l4d_machine_maxuser", "3", "maximum of machine gun");
	g_cvRange        = CreateConVar("l4d_machine_range", "1000.0", "maximum scan range of machine gun");
	g_cvOverheat     = CreateConVar("l4d_machine_overheat", "10.0", "seconds");
	g_cvAdminOnly    = CreateConVar("l4d_machine_adminonly", "0", "1:admin use only");
	g_cvMsg          = CreateConVar("l4d_machine_msg", "1", "how many times to display usage information, 0 disable");
	g_cvAmmoCount    = CreateConVar("l4d_machine_ammo_count", "2000", "ammo count");
	g_cvAmmoType     = CreateConVar("l4d_machine_ammo_type", "0", "0: normal, 1:incendiary, 2:explosive");
	g_cvAmmoRefill   = CreateConVar("l4d_machine_ammo_refill", "1", "0:disable, 1:enable");
	g_hVanillaGuns = new ArrayList();

	g_cvAllowCarry       = CreateConVar("l4d_machine_allow_carry", "1", "0:disable carry, 1:every one, 2:only creator");
	g_cvInfectedCarry    = CreateConVar("l4d_machine_infected_carry", "1", "0:disable infected carry, 1:infected can carry any gun, 2:infected can only carry betrayed gun");
	g_cvInfectedAmmoType = CreateConVar("l4d_machine_infected_ammo_type", "1", "ammo type when carried by infected (0:normal, 1:incendiary, 2:explosive)");
	g_cvSISpawnChance    = CreateConVar("l4d_machine_si_spawn_chance", "5.0", "chance (0-100) for a spawned special infected (non-Tank) to carry an auto-targeting machine gun");
	g_cvTankSpawnChance  = CreateConVar("l4d_machine_tank_spawn_chance", "20.0", "chance (0-100) for a spawned Tank to carry an auto-targeting machine gun");
	g_cvSleepTime        = CreateConVar("l4d_machine_sleep_time", "300.0", "how many seconds does a gun go to sleep while no enemy, must > 0");
	g_cvFireRate     = CreateConVar("l4d_machine_fire_rate", "10", "rate of fire, how many shots per second [5, 30]");
	g_cvHealth       = CreateConVar("l4d_machine_health", "500.0", "gun's health");
	g_cvBetrayChance    = CreateConVar("l4d_machine_betray_chance", "2.0", "betray chance");
	CreateConVar("l4d_machine_limit", "1", "legacy cvar (vanilla !machine/!mg has no spawn limit)");
	g_cvAutoDamageScale = CreateConVar("l4d_machine_auto_damage_scale", "0.3333", "auto-targeting damage multiplier relative to player-controlled damage (default 1/3)");
	g_cvDamageMode      = CreateConVar("l4d_machine_damage_mode", "0", "0: scale native player-controlled gun DPS by auto_damage_scale, 1: use l4d_machine_damage_to_infected * auto_damage_scale");

	AutoExecConfig(true, "l4d_machine");

	g_cvRange.AddChangeHook(OnConVarChanged);
	g_cvOverheat.AddChangeHook(OnConVarChanged);
	g_cvSleepTime.AddChangeHook(OnConVarChanged);
	g_cvFireRate.AddChangeHook(OnConVarChanged);
	g_cvAmmoCount.AddChangeHook(OnConVarChanged);

	ConVar cvGameMode = FindConVar("mp_gamemode");
	if (cvGameMode != null)
	{
		cvGameMode.AddChangeHook(OnGameModeChanged);
	}

	HookEvent("player_spawn", Event_PlayerSpawn);
	HookEvent("player_bot_replace", Event_PlayerBotReplace);
	HookEvent("witch_harasser_set", Event_WitchHarasserSet);
	HookEvent("player_death", Event_PlayerDeath);
	HookEvent("entity_shoved", Event_EntityShoved);
	HookEvent("player_use", Event_PlayerUse);

	HookEvent("round_start", Event_RoundEnd);
	HookEvent("round_end", Event_RoundEnd);
	HookEvent("finale_win", Event_RoundEnd);
	HookEvent("mission_lost", Event_RoundEnd);
	HookEvent("map_transition", Event_RoundEnd);

	RegConsoleCmd("sm_machine", Cmd_Machine);
	RegConsoleCmd("sm_mg", Cmd_Machine);
	RegConsoleCmd("sm_removemachine", Cmd_RemoveMachine);
	RegConsoleCmd("sm_rmg", Cmd_RemoveMachine);
	RegAdminCmd("sm_smartmg", Cmd_SmartMachine, ADMFLAG_GENERIC);
	RegAdminCmd("sm_mgdebug", Cmd_DebugMode, ADMFLAG_GENERIC);

	ResetAllState(false);
	UpdateCachedConVars();
}

public void OnPluginEnd()
{
	ResetAllState(true);
}

public void OnMapStart()
{
	GameCheck();

	PrecacheModel(MODEL_GUN, true);
	PrecacheModel(MODEL_GUN2, true);
	PrecacheModel(SPRITE_CORE, true);
	g_iLaserModel = PrecacheModel(g_bL4D2 ? "materials/sprites/laserbeam.vmt" : "materials/sprites/laser.vmt", true);

	PrecacheSound(SOUND_FIRE, true);
	PrecacheSound(SOUND_IMPACT1, true);
	PrecacheSound(SOUND_IMPACT2, true);

	PrecacheParticle(PARTICLE_MUZZLE_FLASH);
	PrecacheParticle(PARTICLE_BLOOD);

	if (g_bL4D2)
	{
		PrecacheParticle(PARTICLE_WEAPON_TRACER2);
		PrecacheParticle(PARTICLE_BLOOD2);
	}
	else
	{
		PrecacheParticle(PARTICLE_WEAPON_TRACER);
	}
}

public void OnMapEnd()
{
	ResetAllState(false);
}

public void OnClientDisconnect(int client)
{
	if (client <= 0 || client > MaxClients)
		return;

	StopClientCarry(client, true);
	g_iUseCount[client] = 0;
	g_iShowMsg[client] = 0;
	g_iPrevButtons[client] = 0;
	g_fLastCarryDropTime[client] = 0.0;
	g_fLastSISpawnRollTime[client] = 0.0;

	for (int i = 0; i < g_iMachineCount; i++)
	{
		if (g_iGunOwner[i] == client)
			g_iGunOwner[i] = 0;
		if (g_iGunUser[i] == client)
			g_iGunUser[i] = 0;
	}
}

public void OnConVarChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	UpdateCachedConVars();
}

public void OnGameModeChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	GameCheck();
}

void UpdateCachedConVars()
{
	g_fFireOverHeatTime = g_cvOverheat.FloatValue;
	g_fFireRange = g_cvRange.FloatValue;
	g_fSleepTime = g_cvSleepTime.FloatValue;
	float fireRate = g_cvFireRate.FloatValue;
	g_iGunAmmoCount = g_cvAmmoCount.IntValue;

	if (g_fFireOverHeatTime <= 0.0) g_fFireOverHeatTime = 10.0;
	if (g_fFireRange <= 0.0) g_fFireRange = 1.0;
	if (g_fSleepTime <= 0.0) g_fSleepTime = 300.0;
	if (fireRate < 5.0) fireRate = 5.0;
	if (fireRate > 30.0) fireRate = 30.0;
	g_fFireInterval = 1.0 / fireRate;
	if (g_iGunAmmoCount <= 0) g_iGunAmmoCount = 1;
}

bool CanUse()
{
	int mode = g_cvEnable.IntValue;
	if (mode == 0) return false;
	if (mode == 1 && g_iGameMode != 2) return true;
	if (mode == 2) return true;
	return false;
}

void GameCheck()
{
	ConVar cvGameMode = FindConVar("mp_gamemode");
	if (cvGameMode != null)
	{
		char gameMode[32];
		cvGameMode.GetString(gameMode, sizeof(gameMode));

		if (StrEqual(gameMode, "survival", false))
			g_iGameMode = 3;
		else if (StrEqual(gameMode, "versus", false) || StrEqual(gameMode, "teamversus", false)
			|| StrEqual(gameMode, "scavenge", false) || StrEqual(gameMode, "teamscavenge", false))
			g_iGameMode = 2;
		else if (StrEqual(gameMode, "coop", false) || StrEqual(gameMode, "realism", false))
			g_iGameMode = 1;
		else
			g_iGameMode = 0;
	}

	EngineVersion engine = GetEngineVersion();
	g_bL4D2 = (engine == Engine_Left4Dead2);
}

public void Event_EntityShoved(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;
	if (g_cvAllowCarry.IntValue == 0) return;

	int attacker = GetClientOfUserId(event.GetInt("attacker"));
	if (attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker) && GetClientTeam(attacker) == 2)
	{
		int buttons = GetClientButtons(attacker);
		if (buttons & IN_DUCK)
		{
			int gun = GetMinigun(attacker);
			if (gun > 0)
			{
				StartCarry(attacker, gun);
			}
		}
	}
}

public void Event_PlayerUse(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;
	if (g_cvAmmoRefill.IntValue == 0) return;

	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0 || client > MaxClients || !IsClientInGame(client))
		return;

	int ent = event.GetInt("targetid");
	if (ent <= 0 || !IsValidEntity(ent))
		return;

	char classname[64];
	GetEntityClassname(ent, classname, sizeof(classname));
	if (StrContains(classname, "ammo", false) >= 0)
	{
		int index = FindCarryIndex(client);
		if (index >= 0)
		{
			PrintHintText(client, "Machine gun's ammo have been refilled");
			g_iGunAmmo[index] = g_iGunAmmoCount;
		}
	}
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;

	int client = GetClientOfUserId(event.GetInt("player"));
	int bot = GetClientOfUserId(event.GetInt("bot"));
	StopClientCarry(client);
	StopClientCarry(bot);
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;

	int userid = event.GetInt("userid");
	int client = GetClientOfUserId(userid);
	if (client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == 3)
	{
		CreateTimer(0.25, Timer_CheckSISpawn, userid, TIMER_FLAG_NO_MAPCHANGE);
	}
}

public Action Timer_CheckSISpawn(Handle timer, any userid)
{
	if (!CanUse())
		return Plugin_Stop;

	int client = GetClientOfUserId(userid);
	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client))
		return Plugin_Stop;

	if (GetClientTeam(client) != 3 || IsClientGhost(client) || FindCarryIndex(client) >= 0)
		return Plugin_Stop;

	float now = GetEngineTime();
	if (now - g_fLastSISpawnRollTime[client] < 2.0)
		return Plugin_Stop;
	g_fLastSISpawnRollTime[client] = now;

	int maxCount = g_cvMaxCount.IntValue;
	if (maxCount > MAX_MACHINES)
		maxCount = MAX_MACHINES;
	if (g_iMachineCount >= maxCount)
		return Plugin_Stop;

	float chance = IsClientTank(client) ? g_cvTankSpawnChance.FloatValue : g_cvSISpawnChance.FloatValue;
	if (chance <= 0.0 || GetRandomFloat(0.0, 100.0) >= chance)
		return Plugin_Stop;

	CreateSmartMachineForInfected(client);
	return Plugin_Stop;
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;

	int victim = GetClientOfUserId(event.GetInt("userid"));
	StopClientCarry(victim, true);
}

public void Event_WitchHarasserSet(Event event, const char[] name, bool dontBroadcast)
{
	if (!CanUse()) return;

	int witch = event.GetInt("witchid");
	if (witch <= MaxClients || !IsValidEntity(witch))
		return;

	int witchRef = EntIndexToEntRef(witch);
	g_iInfectedRef[0] = witchRef;
	if (g_iInfectedCount < 1)
		g_iInfectedCount = 1;

	for (int i = 0; i < g_iMachineCount; i++)
	{
		if (g_iGunState[i] == State_Carry && g_iGunTeam[i] == 2)
		{
			g_iGunEnemyRef[i] = witchRef;
			g_iGunScanIndex[i] = 0;
		}
	}
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	ResetAllState(false);
}

public Action Cmd_Machine(int client, int args)
{
	if (!CanUse())
		return Plugin_Handled;

	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client) || GetClientTeam(client) != 2)
		return Plugin_Handled;

	if (g_cvAdminOnly.IntValue == 1 && GetUserFlagBits(client) == 0)
	{
		PrintToChat(client, "Only admin can spawn machine gun");
		return Plugin_Handled;
	}

	char arg[32];
	GetCmdArg(1, arg, sizeof(arg));
	int type;
	if (arg[0] == '\0')
	{
		type = GetRandomInt(0, 1);
	}
	else if (StrEqual(arg, "0"))
	{
		type = 0;
	}
	else
	{
		type = 1;
	}

	CreateVanillaMachine(client, type);
	return Plugin_Handled;
}

public Action Cmd_SmartMachine(int client, int args)
{
	if (!CanUse())
		return Plugin_Handled;

	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client) || GetClientTeam(client) != 2)
		return Plugin_Handled;

	CreateMachine(client, 0);
	return Plugin_Handled;
}

public Action Cmd_DebugMode(int client, int args)
{
	g_bDebugMode = !g_bDebugMode;
	g_fLastDebugPrint = 0.0;
	ReplyToCommand(client, "[l4d_machine v1.21] Debug: %s (guns=%d, enable=%d, mode=%d, scale=%.3f, dmgInf=%.1f, dmgSurv=%.1f)",
		g_bDebugMode ? "ON" : "OFF", g_iMachineCount, g_cvEnable.IntValue, g_cvDamageMode.IntValue,
		g_cvAutoDamageScale.FloatValue, g_cvDmgInfected.FloatValue, g_cvDmgSurvivor.FloatValue);

	if (g_bDebugMode)
	{
		for (int i = 0; i < g_iMachineCount; i++)
		{
			int gun = EntRefToEntIndex(g_iGunRef[i]);
			int overheated = (gun != INVALID_ENT_REFERENCE && IsValidEntity(gun) && HasEntProp(gun, Prop_Send, "m_overheated")) ? GetEntProp(gun, Prop_Send, "m_overheated") : -1;
			int enemy = EntRefToEntIndex(g_iGunEnemyRef[i]);
			ReplyToCommand(client, "[MG Debug] gun[%d] state=%d team=%d carrier=%d ammo=%d overheat=%d enemy=%d",
				i, g_iGunState[i], g_iGunTeam[i], g_iGunCarrier[i], g_iGunAmmo[i], overheated, enemy);
		}
	}
	return Plugin_Handled;
}

public Action Cmd_RemoveMachine(int client, int args)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client))
		return Plugin_Handled;

	int gun = GetMinigun(client);
	if (gun <= 0)
		return Plugin_Handled;

	int index = FindGunIndex(gun);
	if (index >= 0)
	{
		if (GetUserFlagBits(client) != 0)
		{
			RemoveMachine(index);
			return Plugin_Handled;
		}

		int owner = g_iGunOwner[index];
		if (owner == client || owner <= 0 || !IsClientInGame(owner) || !IsPlayerAlive(owner))
		{
			RemoveMachine(index);
		}
		else
		{
			PrintHintText(client, "You cannot remove %N's machine", owner);
		}
		return Plugin_Handled;
	}

	int vanillaIdx = FindVanillaGunIndex(gun);
	if (vanillaIdx >= 0)
	{
		RemoveEntity(gun);
		g_hVanillaGuns.Erase(vanillaIdx);
	}

	return Plugin_Handled;
}

int GetMinigun(int client)
{
	int ent = GetClientAimTarget(client, false);
	if (ent > MaxClients && IsValidEntity(ent))
	{
		char classname[64];
		GetEntityClassname(ent, classname, sizeof(classname));
		if (StrEqual(classname, "prop_minigun") || StrEqual(classname, "prop_minigun_l4d1"))
		{
			return ent;
		}
	}
	return 0;
}

public bool TraceRayFilterGun(int entity, int mask, any data)
{
	if (entity == g_iTraceIgnoreGun || entity == g_iTraceIgnoreCarrier)
		return false;
	if (g_iTraceGunTeam > 0 && entity > 0 && entity <= MaxClients && IsClientInGame(entity) && GetClientTeam(entity) == g_iTraceGunTeam)
		return false;
	return true;
}

int GetEffectiveAmmoType(int index)
{
	if (g_iGunState[index] == State_Carry && g_iGunTeam[index] == 3)
	{
		return g_cvInfectedAmmoType.IntValue;
	}
	return g_cvAmmoType.IntValue;
}

void CopyVector(const float source[3], float target[3])
{
	target[0] = source[0];
	target[1] = source[1];
	target[2] = source[2];
}

void SetVector(float target[3], float x, float y, float z)
{
	target[0] = x;
	target[1] = y;
	target[2] = z;
}

public Action Timer_ShowInfo(Handle timer, any userid)
{
	int client = GetClientOfUserId(userid);
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Stop;

	PrintToChat(client, "\x03Press \x04DUCK+SHOVE\x03 to carry \x04machine gun\x03");
	if (g_bL4D2)
	{
		DisplayInstructorHint(client, "DUCK+SHOVE to carry machine gun", "+attack2");
	}
	return Plugin_Stop;
}

void DisplayInstructorHint(int client, const char[] message, const char[] bind)
{
	int ent = CreateEntityByName("env_instructor_hint");
	if (ent == -1)
		return;

	char msg[256];
	strcopy(msg, sizeof(msg), message);
	ReplaceString(msg, sizeof(msg), "\n", " ");

	DispatchKeyValue(ent, "hint_target", "");
	DispatchKeyValue(ent, "hint_static", "1");
	DispatchKeyValue(ent, "hint_timeout", "5");
	DispatchKeyValue(ent, "hint_range", "0");
	DispatchKeyValue(ent, "hint_color", "255 255 255");
	DispatchKeyValue(ent, "hint_icon_onscreen", "use_binding");
	DispatchKeyValue(ent, "hint_caption", msg);
	DispatchKeyValue(ent, "hint_binding", bind);
	DispatchSpawn(ent);
	AcceptEntityInput(ent, "ShowHint", client);

	CreateTimer(5.1, Timer_DeleteEntity, EntIndexToEntRef(ent), TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_DeleteEntity(Handle timer, any entRef)
{
	int ent = EntRefToEntIndex(entRef);
	if (ent != INVALID_ENT_REFERENCE && IsValidEntity(ent))
	{
		RemoveEntity(ent);
	}
	return Plugin_Stop;
}

public Action Timer_DeleteParticle(Handle timer, any entRef)
{
	int ent = EntRefToEntIndex(entRef);
	if (ent != INVALID_ENT_REFERENCE && IsValidEntity(ent))
	{
		AcceptEntityInput(ent, "Stop");
		RemoveEntity(ent);
	}
	return Plugin_Stop;
}

void PrecacheParticle(const char[] particlename)
{
	int particle = CreateEntityByName("info_particle_system");
	if (particle != -1)
	{
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		AcceptEntityInput(particle, "Start");
		CreateTimer(0.1, Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
	}
}

void ShowParticle(const float pos[3], const float ang[3], const char[] particlename, float time)
{
	int particle = CreateEntityByName("info_particle_system");
	if (particle != -1)
	{
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		TeleportEntity(particle, pos, ang, NULL_VECTOR);
		AcceptEntityInput(particle, "Start");
		CreateTimer(time, Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
	}
}

void ShowMuzzleFlash(const float pos[3], const float angle[3])
{
	int particle = CreateEntityByName("info_particle_system");
	if (particle != -1)
	{
		DispatchKeyValue(particle, "effect_name", PARTICLE_MUZZLE_FLASH);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		TeleportEntity(particle, pos, angle, NULL_VECTOR);
		AcceptEntityInput(particle, "Start");
		CreateTimer(0.06, Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
	}
}

void ShowTrack(const float pos[3], const float endpos[3])
{
	int target = CreateEntityByName(g_bL4D2 ? "info_particle_target" : "info_target");
	if (target == -1)
		return;

	char targetName[32];
	FormatEx(targetName, sizeof(targetName), "cptarget%d", target);
	DispatchKeyValue(target, "targetname", targetName);
	DispatchSpawn(target);
	ActivateEntity(target);
	TeleportEntity(target, endpos, NULL_VECTOR, NULL_VECTOR);

	int particle = CreateEntityByName("info_particle_system");
	if (particle == -1)
	{
		RemoveEntity(target);
		return;
	}

	DispatchKeyValue(particle, "effect_name", g_bL4D2 ? PARTICLE_WEAPON_TRACER2 : PARTICLE_WEAPON_TRACER);
	DispatchKeyValue(particle, "cpoint1", targetName);
	DispatchSpawn(particle);
	ActivateEntity(particle);
	TeleportEntity(particle, pos, NULL_VECTOR, NULL_VECTOR);
	AcceptEntityInput(particle, "Start");

	CreateTimer(0.06, Timer_DeleteEntity, EntIndexToEntRef(target), TIMER_FLAG_NO_MAPCHANGE);
	CreateTimer(0.06, Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
}

float GetSafePositiveFloatConVar(ConVar cv, float fallback)
{
	float val = cv.FloatValue;
	if (val > 0.0)
		return val;

	char str[32];
	cv.GetString(str, sizeof(str));
	TrimString(str);
	if (str[0] == '0' || str[0] == '.')
		return 0.0;

	// Corrupted/non-numeric value (e.g. ")" from split cfg comment) -> auto-heal to fallback
	cv.SetFloat(fallback);
	return fallback;
}

float GetAutoFireDamage(int index, int team)
{
	float scale = GetSafePositiveFloatConVar(g_cvAutoDamageScale, 0.3333);
	if (scale <= 0.0)
		return 0.0;

	if (team == 2)
	{
		if (g_cvDamageMode.IntValue == 1)
		{
			return GetSafePositiveFloatConVar(g_cvDmgInfected, 15.0) * scale;
		}

		float playerDps;
		if (g_iGunType[index] == 0)
		{
			ConVar cvMinigunRate = FindConVar("z_minigun_damage_rate");
			float damageRate = (cvMinigunRate != null) ? cvMinigunRate.FloatValue : 48000.0;
			if (damageRate <= 0.0) damageRate = 48000.0;
			playerDps = damageRate / 60.0;
		}
		else
		{
			ConVar cvZHealth = FindConVar("z_health");
			float zHealth = (cvZHealth != null) ? cvZHealth.FloatValue : 50.0;
			if (zHealth <= 0.0) zHealth = 50.0;
			playerDps = zHealth * 8.0; // L4D2 .50 cal fires at 480 RPM (8 shots/sec)
		}

		return playerDps * g_fFireInterval * scale;
	}

	return GetSafePositiveFloatConVar(g_cvDmgSurvivor, 2.0) * scale;
}

void ApplyPointHurtFallback(int victim, int hurtAttacker, int applyDamage, int ammoType)
{
	int pointHurt = EntRefToEntIndex(g_iPointHurtRef);
	if (pointHurt == INVALID_ENT_REFERENCE || !IsValidEntity(pointHurt))
	{
		pointHurt = CreateEntityByName("point_hurt");
		if (pointHurt == -1)
			return;
		DispatchKeyValue(pointHurt, "Damage", "10");
		DispatchKeyValue(pointHurt, "DamageType", "2");
		DispatchSpawn(pointHurt);
		g_iPointHurtRef = EntIndexToEntRef(pointHurt);
	}

	if (HasEntProp(victim, Prop_Send, "m_vecOrigin"))
	{
		float victimPos[3];
		GetEntPropVector(victim, Prop_Send, "m_vecOrigin", victimPos);
		TeleportEntity(pointHurt, victimPos, NULL_VECTOR, NULL_VECTOR);
	}

	char oldName[64];
	oldName[0] = '\0';
	if (HasEntProp(victim, Prop_Data, "m_iName"))
	{
		GetEntPropString(victim, Prop_Data, "m_iName", oldName, sizeof(oldName));
	}

	char targetName[32];
	FormatEx(targetName, sizeof(targetName), "l4d_mg_t%d", victim);
	DispatchKeyValue(victim, "targetname", targetName);
	DispatchKeyValue(pointHurt, "DamageTarget", targetName);

	char dmgStr[16];
	IntToString(applyDamage, dmgStr, sizeof(dmgStr));
	DispatchKeyValue(pointHurt, "Damage", dmgStr);

	if (ammoType == 1)
		DispatchKeyValue(pointHurt, "DamageType", "8");
	else if (ammoType == 2)
		DispatchKeyValue(pointHurt, "DamageType", "64");
	else
		DispatchKeyValue(pointHurt, "DamageType", "2");

	AcceptEntityInput(pointHurt, "Hurt", (hurtAttacker > 0) ? hurtAttacker : -1);

	if (IsValidEntity(victim))
	{
		DispatchKeyValue(victim, "targetname", oldName);
	}
}

void ApplyAutoFireDamage(int index, int victim, int attacker, int team)
{
	if (victim <= 0 || !IsValidEntity(victim))
		return;

	float fireDamage = GetAutoFireDamage(index, team);
	if (fireDamage <= 0.0)
	{
		if (g_bDebugMode)
		{
			float now = GetEngineTime();
			if (now - g_fLastDebugPrint >= 0.5)
			{
				g_fLastDebugPrint = now;
				PrintToChatAll("[MG Debug] SKIP team=%d fireDmg=%.2f total=0.00 min=0.0", team, fireDamage);
			}
		}
		return;
	}

	float totalDamage = fireDamage + g_fGunDamageRemainder[index];
	float minHitDamage = (team == 2) ? 4.0 : 1.0;
	if (totalDamage < minHitDamage)
	{
		g_fGunDamageRemainder[index] = totalDamage;
		if (g_bDebugMode)
		{
			float now = GetEngineTime();
			if (now - g_fLastDebugPrint >= 0.5)
			{
				g_fLastDebugPrint = now;
				PrintToChatAll("[MG Debug] SKIP team=%d fireDmg=%.2f total=%.2f min=%.1f", team, fireDamage, totalDamage, minHitDamage);
			}
		}
		return;
	}

	int applyDamage = RoundToFloor(totalDamage);
	g_fGunDamageRemainder[index] = totalDamage - float(applyDamage);
	if (applyDamage <= 0)
		return;

	int hurtAttacker = 0;
	if (attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker))
	{
		if ((team == 2 && GetClientTeam(attacker) == 2) || (team == 3 && GetClientTeam(attacker) == 3))
		{
			hurtAttacker = attacker;
		}
	}

	int inflictor = (hurtAttacker > 0) ? hurtAttacker : 0;

	int type = GetEffectiveAmmoType(index);
	int dmgType = DMG_BULLET;
	if (type == 1)
	{
		dmgType = DMG_BULLET | DMG_BURN;
	}
	else if (type == 2)
	{
		dmgType = DMG_BULLET | DMG_BLAST;
	}

	int hpBefore = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
	float bufBefore = (victim <= MaxClients && HasEntProp(victim, Prop_Send, "m_healthBuffer")) ? GetEntPropFloat(victim, Prop_Send, "m_healthBuffer") : 0.0;

	SDKHooks_TakeDamage(victim, inflictor, hurtAttacker, float(applyDamage), dmgType, -1, NULL_VECTOR, NULL_VECTOR, true);
	int method = 1;

	int hpAfter = hpBefore;
	float bufAfter = bufBefore;
	bool godMode = (victim <= MaxClients && (GetEntityFlags(victim) & FL_GODMODE) != 0);
	if (!godMode && hpBefore > 0 && IsValidEntity(victim))
	{
		hpAfter = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
		bufAfter = (victim <= MaxClients && HasEntProp(victim, Prop_Send, "m_healthBuffer")) ? GetEntPropFloat(victim, Prop_Send, "m_healthBuffer") : 0.0;
		if (hpAfter >= hpBefore && bufAfter >= bufBefore - 0.1)
		{
			ApplyPointHurtFallback(victim, hurtAttacker, applyDamage, type);
			if (IsValidEntity(victim))
			{
				hpAfter = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
				bufAfter = (victim <= MaxClients && HasEntProp(victim, Prop_Send, "m_healthBuffer")) ? GetEntPropFloat(victim, Prop_Send, "m_healthBuffer") : 0.0;
				if (hpAfter < hpBefore || bufAfter < bufBefore - 0.1)
				{
					method = 2;
				}
				else
				{
					SDKHooks_TakeDamage(victim, 0, 0, float(applyDamage), DMG_GENERIC, -1, NULL_VECTOR, NULL_VECTOR, false);
					if (IsValidEntity(victim))
					{
						hpAfter = HasEntProp(victim, Prop_Data, "m_iHealth") ? GetEntProp(victim, Prop_Data, "m_iHealth") : -1;
						bufAfter = (victim <= MaxClients && HasEntProp(victim, Prop_Send, "m_healthBuffer")) ? GetEntPropFloat(victim, Prop_Send, "m_healthBuffer") : 0.0;
						method = (hpAfter < hpBefore || bufAfter < bufBefore - 0.1) ? 3 : 0;
					}
				}
			}
		}
	}

	if (g_bDebugMode)
	{
		float now = GetEngineTime();
		if (now - g_fLastDebugPrint >= 0.5)
		{
			g_fLastDebugPrint = now;
			PrintToChatAll("[MG Debug] HIT team=%d mode=%d scale=%.3f victim=%d atk=%d dmg=%d hp:%d->%d m=%d",
				team, g_cvDamageMode.IntValue, g_cvAutoDamageScale.FloatValue, victim, hurtAttacker, applyDamage, hpBefore, hpAfter, method);
		}
	}
}

void ResetAllState(bool removeEntities)
{
	if (removeEntities)
	{
		int pointHurt = EntRefToEntIndex(g_iPointHurtRef);
		if (pointHurt != INVALID_ENT_REFERENCE && IsValidEntity(pointHurt))
		{
			RemoveEntity(pointHurt);
		}
	}
	g_iPointHurtRef = INVALID_ENT_REFERENCE;
	if (g_hVanillaGuns != null)
	{
		if (removeEntities)
		{
			for (int i = g_hVanillaGuns.Length - 1; i >= 0; i--)
			{
				int vgun = EntRefToEntIndex(g_hVanillaGuns.Get(i));
				if (vgun != INVALID_ENT_REFERENCE && IsValidEntity(vgun))
				{
					RemoveEntity(vgun);
				}
			}
		}
		g_hVanillaGuns.Clear();
	}

	for (int i = 0; i < MAX_MACHINES; i++)
	{
		if (removeEntities && i < g_iMachineCount)
		{
			int sprite = EntRefToEntIndex(g_iGunSpriteRef[i]);
			if (sprite != INVALID_ENT_REFERENCE && IsValidEntity(sprite))
			{
				RemoveEntity(sprite);
			}

			int gun = EntRefToEntIndex(g_iGunRef[i]);
			if (gun != INVALID_ENT_REFERENCE && IsValidEntity(gun))
			{
				SDKUnhook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
				RemoveEntity(gun);
			}
		}

		g_iGunState[i] = State_None;
		g_iGunRef[i] = INVALID_ENT_REFERENCE;
		g_iGunOwner[i] = 0;
		g_iGunUser[i] = 0;
		g_iGunCarrier[i] = 0;
		g_iGunEnemyRef[i] = INVALID_ENT_REFERENCE;
		g_iGunSpriteRef[i] = INVALID_ENT_REFERENCE;
		g_iGunTeam[i] = 2;
		g_iGunType[i] = 0;
		g_iGunAmmo[i] = 0;
		g_iAmmoIndicator[i] = 0;
		g_iGunScanIndex[i] = 0;
		g_fGunHealth[i] = 0.0;
		g_fGunFireTime[i] = 0.0;
		g_fGunFireStopTime[i] = 0.0;
		g_fGunFireTotalTime[i] = 0.0;
		g_fGunLastCarryTime[i] = 0.0;
		g_fGunLastLaserTime[i] = 0.0;
		g_fPressTime[i] = 0.0;
		g_fLastTime[i] = 0.0;
		g_bWaitUseRelease[i] = false;
		g_fGunDamageRemainder[i] = 0.0;
		SetVector(g_fGunAimAngle[i], 0.0, 0.0, 0.0);
	}

	for (int i = 1; i <= MaxClients; i++)
	{
		g_iShowMsg[i] = 0;
		g_iUseCount[i] = 0;
		g_iPrevButtons[i] = 0;
		g_fLastCarryDropTime[i] = 0.0;
		g_fLastSISpawnRollTime[i] = 0.0;
	}

	g_iMachineCount = 0;
	g_fScanTime = 0.0;
	ClearEnemies();
	UpdateCachedConVars();
}

void ScanEnemies()
{
	int firstWitch = EntRefToEntIndex(g_iInfectedRef[0]);
	if (IsWitch(firstWitch))
	{
		g_iInfectedCount = 1;
	}
	else
	{
		g_iInfectedCount = 0;
		g_iInfectedRef[0] = INVALID_ENT_REFERENCE;
	}

	for (int i = 1; i <= MaxClients && g_iInfectedCount < ENEMY_ARRAY_SIZE; i++)
	{
		if (IsClientInGame(i) && IsPlayerAlive(i))
		{
			g_iInfectedRef[g_iInfectedCount++] = EntIndexToEntRef(i);
		}
	}

	int ent = -1;
	while ((ent = FindEntityByClassname(ent, "infected")) != -1 && g_iInfectedCount < ENEMY_ARRAY_SIZE)
	{
		g_iInfectedRef[g_iInfectedCount++] = EntIndexToEntRef(ent);
	}
}

void ClearEnemies()
{
	g_iInfectedCount = 0;
	for (int i = 0; i < ENEMY_ARRAY_SIZE; i++)
	{
		g_iInfectedRef[i] = INVALID_ENT_REFERENCE;
	}
}

bool IsWitch(int witch)
{
	if (witch > MaxClients && IsValidEntity(witch))
	{
		char classname[32];
		GetEntityClassname(witch, classname, sizeof(classname));
		return StrEqual(classname, "witch");
	}
	return false;
}

void CreateVanillaMachine(int client, int type = 0)
{
	if (GetEntityCount() >= 1900)
	{
		PrintToChat(client, "Too many entities on map, cannot spawn more machine guns");
		return;
	}

	if (!IsClientInGame(client) || !IsPlayerAlive(client))
		return;

	if (!(GetEntityFlags(client) & FL_ONGROUND))
		return;

	int gun = SpawnGunEntity(client, type, false);
	if (gun <= 0 || !IsValidEntity(gun))
		return;

	g_hVanillaGuns.Push(EntIndexToEntRef(gun));
}

void CreateMachine(int client, int type = 0)
{
	int maxCount = g_cvMaxCount.IntValue;
	if (maxCount > MAX_MACHINES)
		maxCount = MAX_MACHINES;

	if (g_iMachineCount >= maxCount)
	{
		PrintToChat(client, "There are too many machine");
		return;
	}

	if (!IsClientInGame(client) || !IsPlayerAlive(client))
		return;

	if (!(GetEntityFlags(client) & FL_ONGROUND))
		return;

	int index = g_iMachineCount;
	int gun = SpawnGunEntity(client, type, true, index);
	if (gun <= 0 || !IsValidEntity(gun))
		return;

	g_iGunRef[index] = EntIndexToEntRef(gun);
	g_iGunState[index] = State_Scan;
	g_fLastTime[index] = GetEngineTime();
	g_iGunScanIndex[index] = 0;
	g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
	g_iGunSpriteRef[index] = INVALID_ENT_REFERENCE;
	g_fGunFireTime[index] = 0.0;
	g_fGunFireStopTime[index] = 0.0;
	g_fGunFireTotalTime[index] = 0.0;
	g_fGunLastLaserTime[index] = 0.0;
	g_iGunOwner[index] = client;
	g_iGunUser[index] = client;
	g_iGunCarrier[index] = 0;
	g_iGunTeam[index] = 2;
	g_iAmmoIndicator[index] = 0;
	g_fGunLastCarryTime[index] = GetEngineTime();
	g_iGunAmmo[index] = g_iGunAmmoCount;
	g_fGunHealth[index] = g_cvHealth.FloatValue;
	g_fPressTime[index] = 0.0;
	g_bWaitUseRelease[index] = false;
	g_fGunDamageRemainder[index] = 0.0;
	SetVector(g_fGunAimAngle[index], 0.0, 0.0, 0.0);

	ApplySmartGunVisuals(index, gun, 2);
	SDKHook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);

	g_iUseCount[client]++;
	g_iMachineCount++;

	if (g_iShowMsg[client] < g_cvMsg.IntValue)
	{
		g_iShowMsg[client]++;
		CreateTimer(1.0, Timer_ShowInfo, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
	}
}

void CreateSmartMachineForInfected(int client)
{
	int maxCount = g_cvMaxCount.IntValue;
	if (maxCount > MAX_MACHINES)
		maxCount = MAX_MACHINES;

	if (g_iMachineCount >= maxCount || GetEntityCount() >= 1900)
		return;

	int index = g_iMachineCount;
	int type = 0;
	int gun = SpawnGunEntity(client, type, true, index);
	if (gun <= 0 || !IsValidEntity(gun))
		return;

	g_iGunRef[index] = EntIndexToEntRef(gun);
	g_iGunState[index] = State_Scan;
	g_fLastTime[index] = GetEngineTime();
	g_iGunScanIndex[index] = 0;
	g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
	g_iGunSpriteRef[index] = INVALID_ENT_REFERENCE;
	g_fGunFireTime[index] = 0.0;
	g_fGunFireStopTime[index] = 0.0;
	g_fGunFireTotalTime[index] = 0.0;
	g_fGunLastLaserTime[index] = 0.0;
	g_iGunOwner[index] = 0;
	g_iGunUser[index] = client;
	g_iGunCarrier[index] = 0;
	g_iGunTeam[index] = 3;
	g_iAmmoIndicator[index] = 0;
	g_fGunLastCarryTime[index] = GetEngineTime();
	g_iGunAmmo[index] = g_iGunAmmoCount;
	g_fGunHealth[index] = g_cvHealth.FloatValue;
	g_fPressTime[index] = 0.0;
	g_bWaitUseRelease[index] = false;
	g_fGunDamageRemainder[index] = 0.0;
	SetVector(g_fGunAimAngle[index], 0.0, 0.0, 0.0);

	SDKHook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
	g_iMachineCount++;

	StartCarry(client, gun);
}

void RemoveMachine(int index)
{
	if (index < 0 || index >= g_iMachineCount)
		return;

	int sprite = EntRefToEntIndex(g_iGunSpriteRef[index]);
	if (sprite != INVALID_ENT_REFERENCE && IsValidEntity(sprite))
	{
		RemoveEntity(sprite);
	}
	g_iGunSpriteRef[index] = INVALID_ENT_REFERENCE;

	int gun = EntRefToEntIndex(g_iGunRef[index]);
	if (gun != INVALID_ENT_REFERENCE && IsValidEntity(gun))
	{
		SDKUnhook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
		RemoveEntity(gun);
	}

	int last = g_iMachineCount - 1;
	if (index < last)
	{
		g_iGunRef[index] = g_iGunRef[last];
		g_iGunState[index] = g_iGunState[last];
		g_fLastTime[index] = g_fLastTime[last];
		g_iGunScanIndex[index] = g_iGunScanIndex[last];
		g_iGunEnemyRef[index] = g_iGunEnemyRef[last];
		g_iGunSpriteRef[index] = g_iGunSpriteRef[last];
		g_fGunFireTime[index] = g_fGunFireTime[last];
		g_fGunFireStopTime[index] = g_fGunFireStopTime[last];
		g_fGunFireTotalTime[index] = g_fGunFireTotalTime[last];
		g_fGunLastLaserTime[index] = g_fGunLastLaserTime[last];
		g_iGunOwner[index] = g_iGunOwner[last];
		g_iGunUser[index] = g_iGunUser[last];
		g_iGunCarrier[index] = g_iGunCarrier[last];
		CopyVector(g_fGunCarrierOrigin[last], g_fGunCarrierOrigin[index]);
		CopyVector(g_fGunCarrierAngle[last], g_fGunCarrierAngle[index]);
		g_fGunLastCarryTime[index] = g_fGunLastCarryTime[last];
		g_iGunAmmo[index] = g_iGunAmmo[last];
		g_iAmmoIndicator[index] = g_iAmmoIndicator[last];
		g_fGunHealth[index] = g_fGunHealth[last];
		g_iGunTeam[index] = g_iGunTeam[last];
		g_iGunType[index] = g_iGunType[last];
		g_fPressTime[index] = g_fPressTime[last];
		g_bWaitUseRelease[index] = g_bWaitUseRelease[last];
		g_fGunDamageRemainder[index] = g_fGunDamageRemainder[last];
		CopyVector(g_fGunAimAngle[last], g_fGunAimAngle[index]);
	}

	g_iGunState[last] = State_None;
	g_iGunRef[last] = INVALID_ENT_REFERENCE;
	g_iGunOwner[last] = 0;
	g_iGunUser[last] = 0;
	g_iGunCarrier[last] = 0;
	g_iGunEnemyRef[last] = INVALID_ENT_REFERENCE;
	g_iGunSpriteRef[last] = INVALID_ENT_REFERENCE;
	g_fGunLastLaserTime[last] = 0.0;
	g_bWaitUseRelease[last] = false;
	g_fGunDamageRemainder[last] = 0.0;

	g_iMachineCount--;
	if (g_iMachineCount < 0)
		g_iMachineCount = 0;
}

void SetGunGroundTransform(int gun, const float origin[3], const float angles[3])
{
	float cleanAng[3];
	cleanAng[0] = 0.0;
	cleanAng[1] = NormalizeAngle(angles[1]);
	cleanAng[2] = 0.0;

	TeleportEntity(gun, origin, cleanAng, NULL_VECTOR);
	if (HasEntProp(gun, Prop_Send, "m_initialAngles"))
	{
		SetEntPropVector(gun, Prop_Send, "m_initialAngles", cleanAng);
	}
	if (HasEntProp(gun, Prop_Data, "m_initialAngles"))
	{
		SetEntPropVector(gun, Prop_Data, "m_initialAngles", cleanAng);
	}
}

int SpawnGunEntity(int client, int type, bool smart, int index = -1)
{
	int gun = -1;
	int gunType = 0;

	if (g_bL4D2)
	{
		if (type == 0)
		{
			gun = CreateEntityByName("prop_minigun_l4d1");
			if (gun != -1)
			{
				SetEntityModel(gun, MODEL_GUN);
				gunType = 0;
			}
		}
		else
		{
			gun = CreateEntityByName("prop_minigun");
			if (gun != -1)
			{
				SetEntityModel(gun, MODEL_GUN2);
				gunType = 1;
			}
		}
	}
	else
	{
		gun = CreateEntityByName("prop_minigun");
		if (gun != -1)
		{
			SetEntityModel(gun, MODEL_GUN);
			gunType = 0;
		}
	}

	if (gun == -1)
		return -1;

	float vecOrigin[3], vecAngles[3], vecDirection[3];
	GetClientAbsOrigin(client, vecOrigin);
	GetClientEyeAngles(client, vecAngles);
	vecAngles[0] = 0.0;
	vecAngles[1] = NormalizeAngle(vecAngles[1]);
	vecAngles[2] = 0.0;
	GetAngleVectors(vecAngles, vecDirection, NULL_VECTOR, NULL_VECTOR);
	vecOrigin[0] += vecDirection[0] * 45.0;
	vecOrigin[1] += vecDirection[1] * 45.0;

	DispatchKeyValue(gun, "MaxYaw", "90.0");
	DispatchKeyValue(gun, "MaxPitch", "40.0");
	DispatchKeyValue(gun, "MinPitch", "-30.0");
	DispatchKeyValue(gun, "solid", "6");
	DispatchKeyValueVector(gun, "origin", vecOrigin);
	DispatchKeyValueVector(gun, "angles", vecAngles);
	TeleportEntity(gun, vecOrigin, vecAngles, NULL_VECTOR);
	DispatchSpawn(gun);
	ActivateEntity(gun);
	SetGunGroundTransform(gun, vecOrigin, vecAngles);

	if (smart && index >= 0)
	{
		g_iGunType[index] = gunType;
		if (HasEntProp(gun, Prop_Send, "m_iTeamNum"))
			SetEntProp(gun, Prop_Send, "m_iTeamNum", 2);
	}

	return gun;
}

void ApplySmartGunVisuals(int index, int gun, int team)
{
	if (gun <= MaxClients || !IsValidEntity(gun))
		return;

	SetEntityRenderMode(gun, RENDER_TRANSCOLOR);
	if (team == 3)
	{
		SetEntityRenderColor(gun, 255, 65, 45, 255);
	}
	else
	{
		SetEntityRenderColor(gun, 60, 225, 255, 255);
	}

	if (g_bL4D2 && HasEntProp(gun, Prop_Send, "m_iGlowType"))
	{
		if (g_iGunState[index] == State_Carry)
		{
			SetEntProp(gun, Prop_Send, "m_iGlowType", 0);
			SetEntProp(gun, Prop_Send, "m_nGlowRange", 0);
			SetEntProp(gun, Prop_Send, "m_nGlowRangeMin", 0);
			SetEntProp(gun, Prop_Send, "m_glowColorOverride", 0);
		}
		else
		{
			SetEntProp(gun, Prop_Send, "m_iGlowType", 3);
			SetEntProp(gun, Prop_Send, "m_nGlowRange", 0);
			SetEntProp(gun, Prop_Send, "m_nGlowRangeMin", 1);

			int red, green, blue;
			if (team == 3)
			{
				red = 255;
				green = 50;
				blue = 20;
			}
			else
			{
				red = 40;
				green = 220;
				blue = 255;
			}
			SetEntProp(gun, Prop_Send, "m_glowColorOverride", red + (green * 256) + (blue * 65536));
		}
	}

	AttachGunCoreSprite(index, gun, team);
}

void AttachGunCoreSprite(int index, int gun, int team)
{
	int sprite = EntRefToEntIndex(g_iGunSpriteRef[index]);
	if (sprite == INVALID_ENT_REFERENCE || !IsValidEntity(sprite))
	{
		sprite = CreateEntityByName("env_sprite");
		if (sprite == -1)
			return;

		DispatchKeyValue(sprite, "model", SPRITE_CORE);
		DispatchKeyValue(sprite, "scale", "0.35");
		DispatchKeyValue(sprite, "rendermode", "9");
		DispatchKeyValue(sprite, "renderamt", "220");
		DispatchKeyValue(sprite, "rendercolor", (team == 3) ? "255 60 30" : "50 230 255");
		DispatchSpawn(sprite);

		SetVariantString("!activator");
		AcceptEntityInput(sprite, "SetParent", gun, sprite, 0);

		float localOffset[3] = {0.0, 0.0, 42.0};
		TeleportEntity(sprite, localOffset, NULL_VECTOR, NULL_VECTOR);
		AcceptEntityInput(sprite, "ShowSprite");

		g_iGunSpriteRef[index] = EntIndexToEntRef(sprite);
	}
	else
	{
		DispatchKeyValue(sprite, "rendercolor", (team == 3) ? "255 60 30" : "50 230 255");
	}
}

void DrawInfraredLaser(int index, const float startPos[3], const float endPos[3], float time)
{
	if (g_iLaserModel <= 0 || time - g_fGunLastLaserTime[index] < 0.05)
		return;

	g_fGunLastLaserTime[index] = time;
	int color[4] = {255, 15, 15, 75};
	TE_SetupBeamPoints(startPos, endPos, g_iLaserModel, 0, 0, 0, 0.10, 0.35, 0.35, 0, 0.0, color, 0);
	TE_SendToAll();
}

void DropMiniGunToGround(int gun, const float origin[3], const float angles[3])
{
	float dropOrigin[3], startPos[3], downAng[3];
	CopyVector(origin, dropOrigin);
	CopyVector(origin, startPos);
	startPos[2] += 24.0;
	downAng[0] = 90.0;
	downAng[1] = 0.0;
	downAng[2] = 0.0;

	g_iTraceIgnoreGun = gun;
	g_iTraceIgnoreCarrier = 0;
	g_iTraceGunTeam = 0;
	Handle trace = TR_TraceRayFilterEx(startPos, downAng, MASK_SOLID_BRUSHONLY, RayType_Infinite, TraceRayFilterGun);
	if (TR_DidHit(trace))
	{
		float hitPos[3];
		TR_GetEndPosition(hitPos, trace);
		if (GetVectorDistance(startPos, hitPos) <= 256.0)
		{
			CopyVector(hitPos, dropOrigin);
		}
	}
	delete trace;

	SetGunGroundTransform(gun, dropOrigin, angles);
}

int FindVanillaGunIndex(int gun)
{
	if (g_hVanillaGuns == null || gun <= MaxClients)
		return -1;

	for (int i = g_hVanillaGuns.Length - 1; i >= 0; i--)
	{
		int ent = EntRefToEntIndex(g_hVanillaGuns.Get(i));
		if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent))
		{
			g_hVanillaGuns.Erase(i);
			continue;
		}
		if (ent == gun)
		{
			return i;
		}
	}
	return -1;
}

void PutMiniGun(int gun, const float origin[3], const float angles[3])
{
	float vecOrigin[3], vecAngles[3], vecDirection[3];
	CopyVector(origin, vecOrigin);
	vecAngles[0] = 0.0;
	vecAngles[1] = NormalizeAngle(angles[1]);
	vecAngles[2] = 0.0;

	GetAngleVectors(vecAngles, vecDirection, NULL_VECTOR, NULL_VECTOR);
	vecOrigin[0] += vecDirection[0] * 45.0;
	vecOrigin[1] += vecDirection[1] * 45.0;
	SetGunGroundTransform(gun, vecOrigin, vecAngles);
}

int FindGunIndex(int gun)
{
	if (gun <= MaxClients)
		return -1;

	for (int i = 0; i < g_iMachineCount; i++)
	{
		if (EntRefToEntIndex(g_iGunRef[i]) == gun)
		{
			return i;
		}
	}
	return -1;
}

int FindCarryIndex(int client)
{
	if (client <= 0)
		return -1;

	for (int i = 0; i < g_iMachineCount; i++)
	{
		if (g_iGunCarrier[i] == client)
		{
			return i;
		}
	}
	return -1;
}

bool IsClientGhost(int client)
{
	return (HasEntProp(client, Prop_Send, "m_isGhost") && GetEntProp(client, Prop_Send, "m_isGhost") != 0);
}

bool IsClientTank(int client)
{
	if (!HasEntProp(client, Prop_Send, "m_zombieClass"))
		return false;

	int zClass = GetEntProp(client, Prop_Send, "m_zombieClass");
	return g_bL4D2 ? (zClass == 8) : (zClass == 5);
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	if (client <= 0 || client > MaxClients)
		return Plugin_Continue;

	int prevButtons = g_iPrevButtons[client];
	g_iPrevButtons[client] = buttons;

	if (g_iMachineCount <= 0 || !CanUse() || g_cvAllowCarry.IntValue == 0 || g_cvInfectedCarry.IntValue == 0)
		return Plugin_Continue;

	if (!IsClientInGame(client) || !IsPlayerAlive(client) || IsFakeClient(client))
		return Plugin_Continue;

	if (GetClientTeam(client) != 3 || IsClientGhost(client))
		return Plugin_Continue;

	if ((buttons & IN_DUCK) && (buttons & IN_USE) && !(prevButtons & IN_USE))
	{
		if (FindCarryIndex(client) >= 0)
			return Plugin_Continue;

		if (GetEngineTime() - g_fLastCarryDropTime[client] <= 0.8)
			return Plugin_Continue;

		int gun = GetMinigun(client);
		if (gun <= 0)
			return Plugin_Continue;

		float eyePos[3], gunPos[3];
		GetClientEyePosition(client, eyePos);
		GetEntPropVector(gun, Prop_Send, "m_vecOrigin", gunPos);
		if (GetVectorDistance(eyePos, gunPos) > 140.0)
			return Plugin_Continue;

		int index = FindGunIndex(gun);
		if (index >= 0)
		{
			if (g_cvInfectedCarry.IntValue == 2 && g_iGunTeam[index] != 3)
				return Plugin_Continue;

			StartCarry(client, gun);
		}
	}

	return Plugin_Continue;
}

void StartCarry(int client, int gun)
{
	if (FindCarryIndex(client) >= 0)
		return;

	int index = FindGunIndex(gun);
	if (index < 0 || g_iGunCarrier[index] > 0)
		return;

	if (IsGunManuallyUsed(gun))
		return;

	int clientTeam = GetClientTeam(client);
	if (clientTeam != 2 && clientTeam != 3)
		return;

	if (clientTeam == 2 && g_cvAllowCarry.IntValue == 2)
	{
		int owner = g_iGunOwner[index];
		if (owner > 0 && IsClientInGame(owner) && IsPlayerAlive(owner))
		{
			if (owner != client)
			{
				PrintHintText(client, "You cannot pick up %N's machine", owner);
				return;
			}
		}
		else
		{
			g_iGunOwner[index] = client;
		}
	}
	else if (clientTeam == 3)
	{
		if (g_cvInfectedCarry.IntValue == 0 || IsClientGhost(client))
			return;
		if (g_cvInfectedCarry.IntValue == 2 && g_iGunTeam[index] != 3)
			return;
	}

	g_iGunCarrier[index] = client;
	if (HasEntProp(gun, Prop_Send, "m_CollisionGroup"))
		SetEntProp(gun, Prop_Send, "m_CollisionGroup", 2);
	if (HasEntProp(gun, Prop_Send, "m_firing"))
		SetEntProp(gun, Prop_Send, "m_firing", 0);

	if (clientTeam == 2)
	{
		float ang[3], pos[3];
		SetVector(ang, 0.0, 0.0, 90.0);
		SetVector(pos, -5.0, 20.0, 0.0);
		AttachEnt(client, gun, "medkit", pos, ang);
	}
	else
	{
		AttachEntToInfected(client, gun);
	}

	g_fPressTime[index] = 0.0;
	g_bWaitUseRelease[index] = ((GetClientButtons(client) & IN_USE) != 0);
	g_iGunState[index] = State_Carry;
	g_iGunUser[index] = client;
	g_fGunLastCarryTime[index] = GetEngineTime();
	g_fGunHealth[index] = g_cvHealth.FloatValue;
	g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
	g_iGunScanIndex[index] = 0;
	g_fGunFireTotalTime[index] = 0.0;
	g_fGunFireStopTime[index] = 0.0;
	g_fGunDamageRemainder[index] = 0.0;
	GetClientEyeAngles(client, g_fGunAimAngle[index]);
	g_fGunAimAngle[index][0] = NormalizeAngle(g_fGunAimAngle[index][0]);
	if (g_fGunAimAngle[index][0] > 80.0) g_fGunAimAngle[index][0] = 80.0;
	else if (g_fGunAimAngle[index][0] < -80.0) g_fGunAimAngle[index][0] = -80.0;
	g_fGunAimAngle[index][1] = NormalizeAngle(g_fGunAimAngle[index][1]);
	g_fGunAimAngle[index][2] = 0.0;

	SDKUnhook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);

	g_iGunTeam[index] = clientTeam;
	ApplySmartGunVisuals(index, gun, clientTeam);

	ScanEnemies();
	g_fScanTime = GetEngineTime();

	if (!IsFakeClient(client))
	{
		if (g_iGunAmmo[index] > 0)
		{
			if (clientTeam == 3 && GetEffectiveAmmoType(index) == 1)
			{
				PrintHintText(client, "Machine gun's ammo: %d (Incendiary)", g_iGunAmmo[index]);
			}
			else
			{
				PrintHintText(client, "Machine gun's ammo: %d", g_iGunAmmo[index]);
			}
		}
		else
		{
			PrintHintText(client, "Your machine is out of ammo, please refill");
		}
	}
}

void StopClientCarry(int client, bool droppedByDeath = false)
{
	if (client <= 0)
		return;

	int index = FindCarryIndex(client);
	if (index >= 0)
	{
		StopCarry(index, droppedByDeath);
	}
}

void StopCarry(int index, bool droppedByDeath = false)
{
	if (index < 0 || index >= g_iMachineCount || g_iGunCarrier[index] <= 0)
		return;

	int prevCarrier = g_iGunCarrier[index];
	int keepTeam = droppedByDeath ? 2 : ((g_iGunTeam[index] == 3) ? 3 : 2);
	int gun = EntRefToEntIndex(g_iGunRef[index]);
	g_iGunCarrier[index] = 0;
	g_bWaitUseRelease[index] = false;

	if (prevCarrier > 0 && prevCarrier <= MaxClients)
	{
		g_fLastCarryDropTime[prevCarrier] = GetEngineTime();
	}

	if (gun == INVALID_ENT_REFERENCE || !IsValidEntity(gun))
	{
		RemoveMachine(index);
		return;
	}

	AcceptEntityInput(gun, "ClearParent");
	if (droppedByDeath)
	{
		DropMiniGunToGround(gun, g_fGunCarrierOrigin[index], g_fGunCarrierAngle[index]);
	}
	else
	{
		PutMiniGun(gun, g_fGunCarrierOrigin[index], g_fGunCarrierAngle[index]);
	}
	if (HasEntProp(gun, Prop_Send, "m_CollisionGroup"))
		SetEntProp(gun, Prop_Send, "m_CollisionGroup", 0);

	g_fGunLastCarryTime[index] = GetEngineTime();
	g_iGunState[index] = State_Scan;
	g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
	g_iGunScanIndex[index] = 0;
	g_fGunFireTotalTime[index] = 0.0;
	g_fGunFireStopTime[index] = 0.0;
	g_fGunDamageRemainder[index] = 0.0;
	g_iGunTeam[index] = keepTeam;

	if (HasEntProp(gun, Prop_Send, "m_firing") && GetEntProp(gun, Prop_Send, "m_firing") != 0)
		SetEntProp(gun, Prop_Send, "m_firing", 0);

	SDKUnhook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
	SDKHook(gun, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
	ApplySmartGunVisuals(index, gun, keepTeam);
}

void Carrying(int index, float interval)
{
	int client = g_iGunCarrier[index];
	GetClientAbsOrigin(client, g_fGunCarrierOrigin[index]);
	GetClientEyeAngles(client, g_fGunCarrierAngle[index]);

	if (IsFakeClient(client))
		return;

	int buttons = GetClientButtons(client);
	if (g_bWaitUseRelease[index])
	{
		if (!(buttons & IN_USE))
		{
			g_bWaitUseRelease[index] = false;
		}
		g_fPressTime[index] = 0.0;
		return;
	}

	if (buttons & IN_USE)
	{
		g_fPressTime[index] += interval;
		if (g_fPressTime[index] > 0.5)
		{
			if (GetEntityFlags(client) & FL_ONGROUND)
			{
				StopCarry(index, false);
			}
		}
	}
	else
	{
		g_fPressTime[index] = 0.0;
	}
}

void AttachEnt(int owner, int ent, const char[] position = "medkit", const float pos[3] = NULL_VECTOR, const float ang[3] = NULL_VECTOR)
{
	SetVariantString("!activator");
	AcceptEntityInput(ent, "SetParent", owner, ent, 0);
	if (position[0] != '\0')
	{
		SetVariantString(position);
		AcceptEntityInput(ent, "SetParentAttachment", ent, ent, 0);
	}
	TeleportEntity(ent, pos, ang, NULL_VECTOR);
}

void AttachEntToInfected(int owner, int ent)
{
	float zOffset = 44.0;
	float backOffset = -14.0;

	if (g_bL4D2 && HasEntProp(owner, Prop_Send, "m_zombieClass"))
	{
		int zClass = GetEntProp(owner, Prop_Send, "m_zombieClass");
		if (zClass == 5) // Jockey
		{
			zOffset = 26.0;
			backOffset = -12.0;
		}
		else if (zClass == 8) // Tank
		{
			zOffset = 60.0;
			backOffset = -22.0;
		}
		else if (zClass == 2 || zClass == 6) // Boomer / Charger
		{
			zOffset = 44.0;
			backOffset = -18.0;
		}
	}

	float origin[3], angles[3], forwardVec[3], worldPos[3];
	GetClientAbsOrigin(owner, origin);
	GetClientAbsAngles(owner, angles);
	angles[0] = 0.0;
	angles[2] = 0.0;
	GetAngleVectors(angles, forwardVec, NULL_VECTOR, NULL_VECTOR);

	worldPos[0] = origin[0] + forwardVec[0] * backOffset;
	worldPos[1] = origin[1] + forwardVec[1] * backOffset;
	worldPos[2] = origin[2] + zOffset;

	TeleportEntity(ent, worldPos, angles, NULL_VECTOR);
	SetVariantString("!activator");
	AcceptEntityInput(ent, "SetParent", owner, ent, 0);
}

bool IsGunManuallyUsed(int gun)
{
	return (HasEntProp(gun, Prop_Send, "m_owner") && GetEntPropEnt(gun, Prop_Send, "m_owner") > 0);
}

public void OnGameFrame()
{
	if (g_iMachineCount <= 0)
		return;

	float time = GetEngineTime();
	if (time - g_fScanTime >= 0.3)
	{
		g_fScanTime = time;
		ScanEnemies();
	}

	for (int i = g_iMachineCount - 1; i >= 0; i--)
	{
		float interval = time - g_fLastTime[i];
		if (interval < 0.0)
			interval = 0.0;
		else if (interval > 0.2)
			interval = 0.2;
		g_fLastTime[i] = time;

		if (g_iGunState[i] == State_Scan || g_iGunState[i] == State_Sleep)
		{
			ScanAndShotEnemy(i, time, interval);
		}
		else if (g_iGunState[i] == State_Carry)
		{
			int carrier = g_iGunCarrier[i];
			if (carrier > 0 && carrier <= MaxClients && IsClientInGame(carrier) && IsPlayerAlive(carrier) && !(GetClientTeam(carrier) == 3 && IsClientGhost(carrier)))
			{
				Carrying(i, interval);
				if (i < g_iMachineCount && g_iGunState[i] == State_Carry)
				{
					ScanAndShotCarried(i, carrier, time, interval);
				}
			}
			else
			{
				StopCarry(i, true);
			}
		}
	}
}

public void OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype)
{
	int index = FindGunIndex(victim);
	if (index < 0)
		return;

	if (g_iGunState[index] == State_Carry || damage <= 0.0)
		return;

	int gun = EntRefToEntIndex(g_iGunRef[index]);
	if (gun == INVALID_ENT_REFERENCE || !IsValidEntity(gun))
		return;

	bool betrayToInfected = false;
	bool betrayToSurvivor = false;
	bool printToAttacker = false;
	bool wakeup = false;
	bool attackerIsPlayer = false;

	if (attacker > 0 && attacker <= MaxClients)
	{
		if (IsClientInGame(attacker))
		{
			int attackerTeam = GetClientTeam(attacker);
			if (attackerTeam == 2 && (damagetype & DMG_CLUB))
			{
				if (g_iGunTeam[index] == 3)
				{
					betrayToSurvivor = true;
				}
			}
			else if (g_iGunTeam[index] == 2)
			{
				betrayToInfected = true;
			}

			if (damagetype & DMG_CLUB)
				wakeup = true;
			if (attackerTeam == 3)
				wakeup = true;

			attackerIsPlayer = true;
			printToAttacker = true;
		}
	}
	else
	{
		if (g_iGunTeam[index] == 2)
		{
			betrayToInfected = true;
		}
		wakeup = true;
	}

	if (betrayToInfected && GetRandomFloat(0.0, 100.0) < g_cvBetrayChance.FloatValue)
	{
		PrintHintTextToAll("A machine gun betray to infected team");
		g_fGunLastCarryTime[index] = GetEngineTime();
		g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
		g_iGunScanIndex[index] = 0;
		g_fGunFireTotalTime[index] = 0.0;
		g_fGunDamageRemainder[index] = 0.0;
		g_iGunTeam[index] = 3;
		g_fGunHealth[index] = g_cvHealth.FloatValue;
		if (attackerIsPlayer)
			g_iGunUser[index] = attacker;
		printToAttacker = false;
		ApplySmartGunVisuals(index, gun, g_iGunTeam[index]);
		ScanEnemies();
		g_fScanTime = GetEngineTime();
	}

	if (betrayToSurvivor)
	{
		PrintHintTextToAll("A machine gun betray to survivor team");
		g_fGunLastCarryTime[index] = GetEngineTime();
		g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
		g_iGunScanIndex[index] = 0;
		g_fGunFireTotalTime[index] = 0.0;
		g_fGunFireStopTime[index] = 0.0;
		g_fGunDamageRemainder[index] = 0.0;
		g_iGunTeam[index] = 2;
		g_fGunHealth[index] = g_cvHealth.FloatValue;
		if (HasEntProp(gun, Prop_Send, "m_firing") && GetEntProp(gun, Prop_Send, "m_firing") != 0)
			SetEntProp(gun, Prop_Send, "m_firing", 0);
		if (attackerIsPlayer)
			g_iGunUser[index] = attacker;
		printToAttacker = false;
		ApplySmartGunVisuals(index, gun, g_iGunTeam[index]);
	}

	if (wakeup && g_iGunState[index] == State_Sleep)
	{
		PrintHintTextToAll("A machine gun waked up");
		g_fGunLastCarryTime[index] = GetEngineTime();
		g_iGunState[index] = State_Scan;
		g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
		g_iGunScanIndex[index] = 0;
		g_fGunFireTotalTime[index] = 0.0;
		g_fGunHealth[index] = g_cvHealth.FloatValue;
		if (attackerIsPlayer)
			g_iGunUser[index] = attacker;
		printToAttacker = false;
		ApplySmartGunVisuals(index, gun, g_iGunTeam[index]);
	}
	else
	{
		wakeup = false;
	}

	float oldHealth = g_fGunHealth[index];
	if (!betrayToInfected && !betrayToSurvivor && !wakeup)
	{
		g_fGunHealth[index] -= damage;
	}

	if (g_fGunHealth[index] <= 0.0)
	{
		g_fGunHealth[index] = 0.0;
		g_iGunState[index] = State_Sleep;

		float gunAngle[3];
		GetEntPropVector(gun, Prop_Send, "m_angRotation", gunAngle);
		gunAngle[0] = -45.0;
		DispatchKeyValueVector(gun, "Angles", gunAngle);
		if (HasEntProp(gun, Prop_Send, "m_firing"))
			SetEntProp(gun, Prop_Send, "m_firing", 0);

		int user = g_iGunUser[index];
		if (user > 0 && user <= MaxClients && IsClientInGame(user) && oldHealth > 0.0)
		{
			PrintHintText(user, "Your machine gun has been damaged");
		}
		ApplySmartGunVisuals(index, gun, g_iGunTeam[index]);
	}

	if (printToAttacker && attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker))
	{
		PrintHintText(attacker, "Gun's health %d", RoundFloat(g_fGunHealth[index]));
	}
}

void ScanAndShotEnemy(int index, float time, float interval)
{
	int gun = EntRefToEntIndex(g_iGunRef[index]);
	int user = g_iGunUser[index];
	if (user <= 0 || user > MaxClients || !IsClientInGame(user))
		user = 0;

	if (gun == INVALID_ENT_REFERENCE || !IsValidEntity(gun))
	{
		if (user > 0)
			PrintHintText(user, "Your machine was broke");
		RemoveMachine(index);
		return;
	}

	if (IsGunManuallyUsed(gun))
	{
		g_fGunLastCarryTime[index] = time;
		return;
	}

	// Normal survivor ground guns do not auto-target; only betrayed (team 3) ground guns do.
	if (g_iGunTeam[index] != 3)
	{
		g_fGunFireStopTime[index] = 0.0;
		UpdateGunFiringAndHeat(index, gun, time, interval);
		return;
	}

	if (g_iGunState[index] == State_Sleep)
	{
		if (HasEntProp(gun, Prop_Send, "m_firing") && GetEntProp(gun, Prop_Send, "m_firing") != 0)
			SetEntProp(gun, Prop_Send, "m_firing", 0);
		return;
	}

	float gunPos[3], gunAngle[3], hitPos[3], temp[3], shotAngle[3], gunDir[3];
	GetEntPropVector(gun, Prop_Send, "m_vecOrigin", gunPos);
	GetEntPropVector(gun, Prop_Send, "m_angRotation", gunAngle);

	if (g_fGunLastCarryTime[index] + g_fSleepTime < time)
	{
		g_iGunState[index] = State_Sleep;
		gunAngle[0] = -45.0;
		DispatchKeyValueVector(gun, "Angles", gunAngle);
		if (HasEntProp(gun, Prop_Send, "m_firing"))
			SetEntProp(gun, Prop_Send, "m_firing", 0);
		PrintToChatAll("A machine gun go to sleep");
		return;
	}

	GetAngleVectors(gunAngle, gunDir, NULL_VECTOR, NULL_VECTOR);
	NormalizeVector(gunDir, gunDir);
	CopyVector(gunDir, temp);
	ScaleVector(temp, (g_iGunType[index] == 0) ? 20.0 : 50.0);
	AddVectors(gunPos, temp, gunPos);

	GetAngleVectors(gunAngle, NULL_VECTOR, NULL_VECTOR, temp);
	NormalizeVector(temp, temp);
	ScaleVector(temp, 43.0);
	AddVectors(gunPos, temp, gunPos);

	int currentEnemy = EntRefToEntIndex(g_iGunEnemyRef[index]);
	int newEnemy = 0;
	if (IsValidEnemy(currentEnemy, g_iGunTeam[index]))
	{
		newEnemy = IsEnemyVisible(gun, currentEnemy, gunPos, hitPos, shotAngle, g_iGunTeam[index]);
	}

	if (newEnemy == 0)
	{
		g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
		newEnemy = FindVisibleEnemy(index, gun, gunPos, hitPos, shotAngle);
	}

	if (newEnemy == 0)
	{
		if (g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
		{
			g_fLastDebugPrint = time;
			PrintToChatAll("[MG Debug] NO_TARGET idx=%d state=%d team=%d scanned=%d blockEnt=%d", index, g_iGunState[index], g_iGunTeam[index], g_iInfectedCount, g_iLastLosBlockEnt);
		}
		UpdateGunFiringAndHeat(index, gun, time, interval);
		return;
	}

	float enemyDir[3], newGunAngle[3], targetAngle[3];
	SubtractVectors(hitPos, gunPos, enemyDir);
	NormalizeVector(enemyDir, enemyDir);
	GetVectorAngles(enemyDir, targetAngle);

	float diff0 = AngleDiff(targetAngle[0], gunAngle[0]);
	float diff1 = AngleDiff(targetAngle[1], gunAngle[1]);

	float turn0 = 360.0 * Sign(diff0) * interval;
	float turn1 = 720.0 * Sign(diff1) * interval;
	if (FloatAbs(turn0) >= FloatAbs(diff0)) turn0 = diff0;
	if (FloatAbs(turn1) >= FloatAbs(diff1)) turn1 = diff1;

	newGunAngle[0] = gunAngle[0] + turn0;
	if (newGunAngle[0] > 60.0) newGunAngle[0] = 60.0;
	else if (newGunAngle[0] < -60.0) newGunAngle[0] = -60.0;
	newGunAngle[1] = NormalizeAngle(gunAngle[1] + turn1);
	newGunAngle[2] = 0.0;

	DispatchKeyValueVector(gun, "Angles", newGunAngle);

	float remDiff0 = AngleDiff(targetAngle[0], newGunAngle[0]);
	float remDiff1 = AngleDiff(targetAngle[1], newGunAngle[1]);

	if (time < g_fGunFireStopTime[index])
	{
		DrawInfraredLaser(index, gunPos, hitPos, time);
	}

	int overheated = HasEntProp(gun, Prop_Send, "m_overheated") ? GetEntProp(gun, Prop_Send, "m_overheated") : 0;
	if (overheated == 0 && FloatAbs(remDiff0) < 10.0 && FloatAbs(remDiff1) < 10.0)
	{
		if (time >= g_fGunFireTime[index] && g_iGunAmmo[index] > 0)
		{
			g_fGunFireTime[index] = time + g_fFireInterval;
			Shot(user, index, g_iGunTeam[index], gunPos, newGunAngle, newEnemy, hitPos);
			g_iGunAmmo[index]--;
			g_iAmmoIndicator[index]++;

			if (float(g_iAmmoIndicator[index]) >= float(g_iGunAmmoCount) / 20.0)
			{
				g_iAmmoIndicator[index] = 0;
				if (user > 0)
				{
					PrintCenterText(user, "Machine gun's ammo: %d ( %d %%)", g_iGunAmmo[index], RoundFloat(float(g_iGunAmmo[index]) * 100.0 / float(g_iGunAmmoCount)));
				}
			}

			if (g_iGunAmmo[index] == 0 && user > 0)
			{
				PrintHintText(user, "Your machine is out of ammo, please refill");
			}

			g_fGunFireStopTime[index] = time + g_fFireInterval + 0.15;
			g_fGunLastCarryTime[index] = time;
		}
		else if (g_iGunAmmo[index] <= 0 && g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
		{
			g_fLastDebugPrint = time;
			PrintToChatAll("[MG Debug] WAIT idx=%d team=%d enemy=%d overheat=%d ammo=%d rem=(%.1f,%.1f)", index, g_iGunTeam[index], newEnemy, overheated, g_iGunAmmo[index], remDiff0, remDiff1);
		}
	}
	else if (g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
	{
		g_fLastDebugPrint = time;
		PrintToChatAll("[MG Debug] WAIT idx=%d team=%d enemy=%d overheat=%d ammo=%d rem=(%.1f,%.1f)", index, g_iGunTeam[index], newEnemy, overheated, g_iGunAmmo[index], remDiff0, remDiff1);
	}

	UpdateGunFiringAndHeat(index, gun, time, interval);
}

void ScanAndShotCarried(int index, int carrier, float time, float interval)
{
	int gun = EntRefToEntIndex(g_iGunRef[index]);
	if (gun == INVALID_ENT_REFERENCE || !IsValidEntity(gun))
	{
		PrintHintText(carrier, "Your machine was broke");
		RemoveMachine(index);
		return;
	}

	float gunPos[3];
	GetClientEyePosition(carrier, gunPos);
	gunPos[2] += 6.0;

	float hitPos[3], shotAngle[3];
	int currentEnemy = EntRefToEntIndex(g_iGunEnemyRef[index]);
	int newEnemy = 0;
	if (IsValidEnemy(currentEnemy, g_iGunTeam[index]))
	{
		newEnemy = IsEnemyVisible(gun, currentEnemy, gunPos, hitPos, shotAngle, g_iGunTeam[index], carrier);
	}

	if (newEnemy == 0)
	{
		g_iGunEnemyRef[index] = INVALID_ENT_REFERENCE;
		newEnemy = FindVisibleEnemy(index, gun, gunPos, hitPos, shotAngle, carrier);
	}

	if (newEnemy == 0)
	{
		if (g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
		{
			g_fLastDebugPrint = time;
			PrintToChatAll("[MG Debug] NO_TARGET idx=%d state=%d team=%d scanned=%d blockEnt=%d", index, g_iGunState[index], g_iGunTeam[index], g_iInfectedCount, g_iLastLosBlockEnt);
		}
		UpdateGunFiringAndHeat(index, gun, time, interval);
		return;
	}

	float enemyDir[3], targetAngle[3];
	SubtractVectors(hitPos, gunPos, enemyDir);
	NormalizeVector(enemyDir, enemyDir);
	GetVectorAngles(enemyDir, targetAngle);

	float targetPitch = NormalizeAngle(targetAngle[0]);
	if (targetPitch > 85.0) targetPitch = 85.0;
	else if (targetPitch < -85.0) targetPitch = -85.0;
	g_fGunAimAngle[index][0] = targetPitch;
	g_fGunAimAngle[index][1] = NormalizeAngle(targetAngle[1]);
	g_fGunAimAngle[index][2] = 0.0;

	float remDiff0 = AngleDiff(targetAngle[0], g_fGunAimAngle[index][0]);
	float remDiff1 = AngleDiff(targetAngle[1], g_fGunAimAngle[index][1]);

	float forwardVec[3], rightVec[3], muzzlePos[3];
	GetAngleVectors(g_fGunAimAngle[index], forwardVec, rightVec, NULL_VECTOR);
	CopyVector(gunPos, muzzlePos);
	muzzlePos[0] += rightVec[0] * 10.0 + forwardVec[0] * 14.0;
	muzzlePos[1] += rightVec[1] * 10.0 + forwardVec[1] * 14.0;
	muzzlePos[2] += rightVec[2] * 10.0 + forwardVec[2] * 14.0;

	if (time < g_fGunFireStopTime[index])
	{
		DrawInfraredLaser(index, muzzlePos, hitPos, time);
	}

	int overheated = HasEntProp(gun, Prop_Send, "m_overheated") ? GetEntProp(gun, Prop_Send, "m_overheated") : 0;
	if (overheated == 0 && FloatAbs(remDiff0) < 10.0 && FloatAbs(remDiff1) < 10.0)
	{
		if (time >= g_fGunFireTime[index] && g_iGunAmmo[index] > 0)
		{
			g_fGunFireTime[index] = time + g_fFireInterval;

			Shot(carrier, index, g_iGunTeam[index], muzzlePos, g_fGunAimAngle[index], newEnemy, hitPos);
			g_iGunAmmo[index]--;
			g_iAmmoIndicator[index]++;

			if (!IsFakeClient(carrier))
			{
				if (float(g_iAmmoIndicator[index]) >= float(g_iGunAmmoCount) / 20.0)
				{
					g_iAmmoIndicator[index] = 0;
					PrintCenterText(carrier, "Machine gun's ammo: %d ( %d %%)", g_iGunAmmo[index], RoundFloat(float(g_iGunAmmo[index]) * 100.0 / float(g_iGunAmmoCount)));
				}

				if (g_iGunAmmo[index] == 0)
				{
					PrintHintText(carrier, "Your machine is out of ammo, please refill");
				}
			}

			g_fGunFireStopTime[index] = time + g_fFireInterval + 0.15;
			g_fGunLastCarryTime[index] = time;
		}
		else if (g_iGunAmmo[index] <= 0 && g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
		{
			g_fLastDebugPrint = time;
			PrintToChatAll("[MG Debug] WAIT idx=%d team=%d enemy=%d overheat=%d ammo=%d rem=(%.1f,%.1f)", index, g_iGunTeam[index], newEnemy, overheated, g_iGunAmmo[index], remDiff0, remDiff1);
		}
	}
	else if (g_bDebugMode && time - g_fLastDebugPrint >= 0.5)
	{
		g_fLastDebugPrint = time;
		PrintToChatAll("[MG Debug] WAIT idx=%d team=%d enemy=%d overheat=%d ammo=%d rem=(%.1f,%.1f)", index, g_iGunTeam[index], newEnemy, overheated, g_iGunAmmo[index], remDiff0, remDiff1);
	}

	UpdateGunFiringAndHeat(index, gun, time, interval);
}

int FindVisibleEnemy(int index, int gun, const float gunPos[3], float hitPos[3], float shotAngle[3], int ignoreClient = 0)
{
	if (g_iInfectedCount <= 0)
		return 0;

	float rangeSq = g_fFireRange * g_fFireRange;
	int startIdx = g_iGunScanIndex[index];
	if (startIdx < 0 || startIdx >= g_iInfectedCount)
		startIdx = 0;

	int bestEnemy = 0;
	float bestDistSq = rangeSq + 1.0;
	float bestHitPos[3], bestShotAngle[3];
	int visibleFound = 0;
	int tracesUsed = 0;
	int idx = startIdx;

	for (int checked = 0; checked < g_iInfectedCount && tracesUsed < 16; checked++)
	{
		idx = (startIdx + checked) % g_iInfectedCount;
		int cand = EntRefToEntIndex(g_iInfectedRef[idx]);
		if (!IsValidEnemy(cand, g_iGunTeam[index]))
			continue;

		float candPos[3];
		GetEntPropVector(cand, Prop_Send, "m_vecOrigin", candPos);
		float distSq = GetVectorDistance(gunPos, candPos, true);
		if (distSq > rangeSq)
			continue;

		float candHitPos[3], candShotAngle[3];
		int visible = IsEnemyVisible(gun, cand, gunPos, candHitPos, candShotAngle, g_iGunTeam[index], ignoreClient);
		tracesUsed++;

		if (visible > 0)
		{
			float hitDistSq = GetVectorDistance(gunPos, candHitPos, true);
			if (bestEnemy == 0 || hitDistSq < bestDistSq)
			{
				bestEnemy = visible;
				bestDistSq = hitDistSq;
				CopyVector(candHitPos, bestHitPos);
				CopyVector(candShotAngle, bestShotAngle);
			}

			visibleFound++;
			if (hitDistSq <= 90000.0 || visibleFound >= 4)
			{
				idx = (idx + 1) % g_iInfectedCount;
				break;
			}
		}
	}

	g_iGunScanIndex[index] = (idx + 1) % g_iInfectedCount;

	if (bestEnemy > 0)
	{
		g_iGunEnemyRef[index] = EntIndexToEntRef(bestEnemy);
		CopyVector(bestHitPos, hitPos);
		CopyVector(bestShotAngle, shotAngle);
	}
	return bestEnemy;
}

void UpdateGunFiringAndHeat(int index, int gun, float time, float interval)
{
	bool wantFiring = (time < g_fGunFireStopTime[index]);
	if (HasEntProp(gun, Prop_Send, "m_firing"))
	{
		int curFiring = GetEntProp(gun, Prop_Send, "m_firing");
		int targetFiring = wantFiring ? 1 : 0;
		if (curFiring != targetFiring)
		{
			SetEntProp(gun, Prop_Send, "m_firing", targetFiring);
		}
	}

	if (!HasEntProp(gun, Prop_Send, "m_heat"))
		return;

	float heat = GetEntPropFloat(gun, Prop_Send, "m_heat");
	if (wantFiring)
	{
		g_fGunFireTotalTime[index] += interval;
		heat = g_fGunFireTotalTime[index] / g_fFireOverHeatTime;
		if (heat >= 1.0)
			heat = 1.0;
		SetEntPropFloat(gun, Prop_Send, "m_heat", heat);
	}
	else if (heat > 0.0 || g_fGunFireTotalTime[index] > 0.0)
	{
		heat -= interval / 4.0;
		if (heat <= 0.0)
		{
			heat = 0.0;
			if (HasEntProp(gun, Prop_Send, "m_overheated"))
				SetEntProp(gun, Prop_Send, "m_overheated", 0);
			SetEntPropFloat(gun, Prop_Send, "m_heat", 0.0);
		}
		else
		{
			SetEntPropFloat(gun, Prop_Send, "m_heat", heat);
		}
		g_fGunFireTotalTime[index] = g_fFireOverHeatTime * heat;
	}
}

int IsEnemyVisible(int gun, int ent, const float gunPos[3], float hitPos[3], float angle[3], int team, int ignoreClient = 0)
{
	if (!IsValidEnemy(ent, team))
		return 0;

	float origin[3];
	GetEntPropVector(ent, Prop_Send, "m_vecOrigin", origin);

	float heights[2];
	if (ent <= MaxClients)
	{
		bool lowProfile = ((GetEntityFlags(ent) & FL_DUCKING) != 0)
			|| (HasEntProp(ent, Prop_Send, "m_isIncapacitated") && GetEntProp(ent, Prop_Send, "m_isIncapacitated") != 0)
			|| (g_bL4D2 && HasEntProp(ent, Prop_Send, "m_zombieClass") && GetEntProp(ent, Prop_Send, "m_zombieClass") == 5);
		heights[0] = lowProfile ? 20.0 : 38.0;
		heights[1] = lowProfile ? 32.0 : 58.0;
	}
	else
	{
		heights[0] = 35.0;
		heights[1] = 54.0;
	}

	g_iTraceIgnoreGun = gun;
	g_iTraceIgnoreCarrier = ignoreClient;
	g_iTraceGunTeam = team;

	for (int h = 0; h < 2; h++)
	{
		float targetPos[3];
		CopyVector(origin, targetPos);
		targetPos[2] += heights[h];

		if (GetVectorDistance(gunPos, targetPos) > g_fFireRange)
			continue;

		Handle trace = TR_TraceRayFilterEx(gunPos, targetPos, MASK_SHOT, RayType_EndPoint, TraceRayFilterGun);
		if (TR_DidHit(trace))
		{
			int hitEnt = TR_GetEntityIndex(trace);
			if (hitEnt > 0 && IsValidEnemy(hitEnt, team))
			{
				TR_GetEndPosition(hitPos, trace);
				delete trace;
				if (GetVectorDistance(gunPos, hitPos) <= g_fFireRange)
				{
					SubtractVectors(hitPos, gunPos, angle);
					GetVectorAngles(angle, angle);
					g_iTraceGunTeam = 0;
					return hitEnt;
				}
			}
			else
			{
				g_iLastLosBlockEnt = hitEnt;
				delete trace;
			}
		}
		else
		{
			delete trace;
			CopyVector(targetPos, hitPos);
			SubtractVectors(hitPos, gunPos, angle);
			GetVectorAngles(angle, angle);
			g_iTraceGunTeam = 0;
			return ent;
		}
	}

	g_iTraceGunTeam = 0;
	return 0;
}

void Shot(int client, int index, int team, const float muzzlePos[3], const float shotAngle[3], int enemy, const float hitPos[3])
{
	if (enemy <= 0 || !IsValidEnemy(enemy, team))
		return;

	DrawInfraredLaser(index, muzzlePos, hitPos, GetEngineTime());

	int attacker = (client > 0 && client <= MaxClients && IsClientInGame(client) && IsPlayerAlive(client)) ? client : 0;
	ApplyAutoFireDamage(index, enemy, attacker, team);

	float direction[3];
	GetAngleVectors(shotAngle, direction, NULL_VECTOR, NULL_VECTOR);
	ScaleVector(direction, -1.0);
	GetVectorAngles(direction, direction);

	bool blood = (enemy <= MaxClients);
	if (!g_bL4D2 || blood)
	{
		ShowParticle(hitPos, direction, PARTICLE_BLOOD, 0.1);
	}
	if (GetEffectiveAmmoType(index) == 1)
	{
		ShowParticle(hitPos, direction, PARTICLE_MUZZLE_FLASH, 0.06);
	}
	EmitSoundToAll(SOUND_IMPACT1, SOUND_FROM_WORLD, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 1.0, SNDPITCH_NORMAL, -1, hitPos);

	ShowMuzzleFlash(muzzlePos, shotAngle);
	if (g_bL4D2)
	{
		ShowTrack(muzzlePos, hitPos);
	}
	if (g_iGunType[index] == 1)
	{
		EmitSoundToAll(SOUND_FIRE, SOUND_FROM_WORLD, SNDCHAN_WEAPON, SNDLEVEL_NORMAL, SND_NOFLAGS, 1.0, SNDPITCH_NORMAL, -1, muzzlePos);
	}
}

float NormalizeAngle(float angle)
{
	while (angle > 180.0) angle -= 360.0;
	while (angle < -180.0) angle += 360.0;
	return angle;
}

float AngleDiff(float a, float b)
{
	return NormalizeAngle(a - b);
}

float Sign(float v)
{
	if (v == 0.0) return 0.0;
	return (v > 0.0) ? 1.0 : -1.0;
}

bool IsValidEnemy(int enemy, int team)
{
	if (enemy <= 0 || !IsValidEntity(enemy))
		return false;

	int enemyTeam = (team == 2) ? 3 : 2;
	if (enemy <= MaxClients)
	{
		if (!IsClientInGame(enemy) || !IsPlayerAlive(enemy) || GetClientTeam(enemy) != enemyTeam)
			return false;
		if (enemyTeam == 3 && IsClientGhost(enemy))
			return false;
		return true;
	}

	if (enemyTeam == 3)
	{
		char classname[32];
		GetEntityClassname(enemy, classname, sizeof(classname));
		if (StrEqual(classname, "infected", true))
		{
			if (HasEntProp(enemy, Prop_Data, "m_iHealth") && GetEntProp(enemy, Prop_Data, "m_iHealth") <= 0)
				return false;
			if (HasEntProp(enemy, Prop_Data, "m_lifeState") && GetEntProp(enemy, Prop_Data, "m_lifeState") != 0)
				return false;

			if (g_bL4D2 && HasEntProp(enemy, Prop_Send, "m_bIsBurning") && GetEntProp(enemy, Prop_Send, "m_bIsBurning") == 1)
				return false;

			return true;
		}
		if (StrEqual(classname, "witch", true))
		{
			if (HasEntProp(enemy, Prop_Data, "m_iHealth") && GetEntProp(enemy, Prop_Data, "m_iHealth") <= 0)
				return false;
			if (HasEntProp(enemy, Prop_Data, "m_lifeState") && GetEntProp(enemy, Prop_Data, "m_lifeState") != 0)
				return false;

			return true;
		}
	}

	return false;
}
