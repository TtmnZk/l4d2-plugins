#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

// Optional native from left4dhooks for authentic Special Infected stagger on ram
native void L4D_StaggerPlayer(int target, int source_ent, float vecSource[3]);

#define PLUGIN_VERSION "1.2.0"
#define MAX_WHEELCHAIRS 32

#define MODEL_WHEELCHAIR "models/props_unique/wheelchair01.mdl"
#define SPRITE_GLOW      "materials/sprites/glow01.vmt"
#define SPRITE_BEAM      "materials/sprites/laserbeam.vmt"
#define PARTICLE_BLOOD   "blood_impact_red_01"

#define SOUND_MOTOR       "ambient/machines/forklift.wav"
#define SOUND_HORN_BELL   "buttons/bell1.wav"
#define SOUND_HORN_LOUD   "vehicles/humvee_horn.wav"
#define SOUND_LIGHT       "items/flashlight1.wav"
#define SOUND_MOUNT       "items/suitchargeok1.wav"
#define SOUND_DISMOUNT    "buttons/latchunlocked2.wav"
#define SOUND_JUMP        "ambient/machines/hydraulic_1.wav"
#define SOUND_LAND        "physics/metal/metal_box_impact_soft1.wav"
#define SOUND_BOOST       "ambient/energy/zap5.wav"
#define SOUND_SPARK       "ambient/energy/spark5.wav"
#define SOUND_METAL_HIT   "physics/metal/metal_box_impact_hard1.wav"
#define SOUND_EXPLODE     "weapons/hegrenade/explode3.wav"
#define SOUND_BREAK       "physics/metal/metal_box_break1.wav"

enum struct Wheelchair
{
	bool active;
	int entRef;
	int dummyRef;
	int lightRef;
	int spotRef;
	int flareLRef;
	int flareRRef;
	int driver;
	int ownerUserId;
	float yaw;
	float pitch;
	float roll;
	float moveScale;
	float nitro;
	float health;
	float maxHealth;
	bool headlightOn;
	bool motorSoundPlaying;
	bool nitroActive;
	float lastMotorUpdate;
	float lastSparkTime;
	float lastRamCheck;
	float nextSlopeCheck;
	float slope;
	float lastHudUpdate;
	float mountTime;
}

Wheelchair g_Wheelchairs[MAX_WHEELCHAIRS];

int g_iClientVeh[MAXPLAYERS + 1];
int g_iPose[MAXPLAYERS + 1];
RenderMode g_OriginalRender[MAXPLAYERS + 1];
float g_fOriginalScale[MAXPLAYERS + 1];
float g_fAppliedScale[MAXPLAYERS + 1];
int g_iCandidateTick = -1;
int g_iCandidateRefs[2049];
int g_iCandidateCount;
int g_iWitchStart;
float g_fLastSpawnTime[MAXPLAYERS + 1];
float g_fLastHornTime[MAXPLAYERS + 1];
bool g_bWasAirborne[MAXPLAYERS + 1];
bool g_bRiderHidden[MAXPLAYERS + 1];
bool g_bModifiedMoveScale[MAXPLAYERS + 1];
bool g_bClientThirdPersonShoulder[MAXPLAYERS + 1];
float g_fNextCamQueryTime[MAXPLAYERS + 1];

// Input edge tracking & visual lean across OnPlayerRunCmd -> OnPlayerRunCmdPost
float g_fInSteer[MAXPLAYERS + 1];
bool g_bPrevUse[MAXPLAYERS + 1];
bool g_bPrevZoom[MAXPLAYERS + 1];
bool g_bPrevSpeed[MAXPLAYERS + 1];
bool g_bPrevJump[MAXPLAYERS + 1];
float g_fLastRunCmdTime[MAXPLAYERS + 1];

float g_fEntityRamCooldown[2049];
int g_iRoundGen = 0;
int g_iBeamSprite = -1;

// ConVars
ConVar g_cvEnable;
ConVar g_cvAdminOnly;
ConVar g_cvMaxCount;
ConVar g_cvPlayerLimit;
ConVar g_cvCooldown;
ConVar g_cvAutoSpawn;
ConVar g_cvAutoSpawnCount;
ConVar g_cvAutoSpawnChance;

ConVar g_cvMaxSpeed;
ConVar g_cvBoostSpeed;
ConVar g_cvAccel;
ConVar g_cvBrake;

ConVar g_cvBoostDrain;
ConVar g_cvBoostRegen;
ConVar g_cvRamMinSpeed;
ConVar g_cvRamDmgCI;
ConVar g_cvRamDmgSI;

ConVar g_cvHealth;
ConVar g_cvRiderAbsorb;
ConVar g_cvFriendlyFire;
ConVar g_cvExplodeDamage;
ConVar g_cvHornType;
ConVar g_cvModelYawOffset;
ConVar g_cvZOffset;
ConVar g_cvFwdOffset;
ConVar g_cvSeatPose;
ConVar g_cvSeatZOffset;
ConVar g_cvSeatFwdOffset;
ConVar g_cvSeatYawOffset;
ConVar g_cvSeatSelfVisible;

public Plugin myinfo =
{
	name = "[L4D2] Electric Wheelchair",
	author = "L4D2 Plugins",
	description = "Drivable electric wheelchair vehicle using vanilla L4D2 assets with drift, boost, jump, headlights, horn, and ramming",
	version = PLUGIN_VERSION,
	url = "https://github.com/TtmnZk/l4d2-plugins"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	if (GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}

	MarkNativeAsOptional("L4D_StaggerPlayer");
	return APLRes_Success;
}

public void OnPluginStart()
{
	CreateConVar("l4d2_wheelchair_version", PLUGIN_VERSION, "L4D2 Electric Wheelchair version", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	g_cvEnable             = CreateConVar("l4d2_wheelchair_enable", "1", "Enable plugin (0=off, 1=on)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvAdminOnly          = CreateConVar("l4d2_wheelchair_adminonly", "0", "Spawn command permission (0=all survivors, 1=admins only)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvMaxCount           = CreateConVar("l4d2_wheelchair_max", "8", "Maximum active wheelchairs on map (1-32)", FCVAR_NONE, true, 1.0, true, float(MAX_WHEELCHAIRS));
	g_cvPlayerLimit        = CreateConVar("l4d2_wheelchair_player_limit", "1", "Max command-spawned wheelchairs per player (1-8)", FCVAR_NONE, true, 1.0, true, 8.0);
	g_cvCooldown           = CreateConVar("l4d2_wheelchair_cooldown", "15.0", "Cooldown between spawn commands in seconds", FCVAR_NONE, true, 0.0, true, 300.0);
	g_cvAutoSpawn          = CreateConVar("l4d2_wheelchair_autospawn", "1", "Auto-spawn wheelchairs near survivors in the safe room at round start (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvAutoSpawnCount     = CreateConVar("l4d2_wheelchair_autospawn_count", "2", "Max wheelchairs that can auto-spawn in the safe room per round (0-8)", FCVAR_NONE, true, 0.0, true, 8.0);
	g_cvAutoSpawnChance    = CreateConVar("l4d2_wheelchair_autospawn_chance", "10.0", "Per-survivor independent chance (0-100%) to spawn a wheelchair in the safe room each round", FCVAR_NONE, true, 0.0, true, 100.0);

	g_cvMaxSpeed           = CreateConVar("l4d2_wheelchair_max_speed", "338.0", "Normal top driving speed (units/sec)", FCVAR_NONE, true, 150.0, true, 770.0);
	g_cvBoostSpeed         = CreateConVar("l4d2_wheelchair_boost_speed", "468.0", "Nitro boost top driving speed (units/sec)", FCVAR_NONE, true, 220.0, true, 770.0);
	g_cvAccel              = CreateConVar("l4d2_wheelchair_accel", "720.0", "Speed ramp-up rate (units/sec^2)", FCVAR_NONE, true, 100.0, true, 2500.0);
	g_cvBrake              = CreateConVar("l4d2_wheelchair_brake", "960.0", "Speed ramp-down rate (units/sec^2)", FCVAR_NONE, true, 100.0, true, 3000.0);

	g_cvBoostDrain         = CreateConVar("l4d2_wheelchair_boost_drain", "32.0", "Nitro drain per second while boosting", FCVAR_NONE, true, 1.0, true, 100.0);
	g_cvBoostRegen         = CreateConVar("l4d2_wheelchair_boost_regen", "18.0", "Nitro regeneration per second when not boosting", FCVAR_NONE, true, 1.0, true, 100.0);
	g_cvRamMinSpeed        = CreateConVar("l4d2_wheelchair_ram_min_speed", "220.0", "Minimum speed required to ram infected", FCVAR_NONE, true, 80.0, true, 900.0);
	g_cvRamDmgCI           = CreateConVar("l4d2_wheelchair_ram_damage_ci", "120.0", "Base ram damage to common infected at max speed", FCVAR_NONE, true, 0.0, true, 1000.0);
	g_cvRamDmgSI           = CreateConVar("l4d2_wheelchair_ram_damage_si", "55.0", "Base ram damage to special infected at max speed", FCVAR_NONE, true, 0.0, true, 1000.0);

	g_cvHealth             = CreateConVar("l4d2_wheelchair_health", "300.0", "Wheelchair maximum durability HP", FCVAR_NONE, true, 50.0, true, 5000.0);
	g_cvRiderAbsorb        = CreateConVar("l4d2_wheelchair_rider_absorb", "0.35", "Fraction of infected melee damage absorbed by wheelchair (0.0-0.8)", FCVAR_NONE, true, 0.0, true, 0.8);
	g_cvFriendlyFire       = CreateConVar("l4d2_wheelchair_ff", "0", "Allow survivors to damage parked wheelchairs (0/1)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvExplodeDamage      = CreateConVar("l4d2_wheelchair_explode_damage", "120.0", "Explosion damage to nearby infected when destroyed", FCVAR_NONE, true, 0.0, true, 1000.0);
	g_cvHornType           = CreateConVar("l4d2_wheelchair_horn_type", "0", "Horn sound style (0=bicycle bell, 1=loud horn)", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvModelYawOffset     = CreateConVar("l4d2_wheelchair_model_yaw", "0.0", "Visual model yaw offset in degrees for alignment", FCVAR_NONE, true, -180.0, true, 180.0);
	g_cvZOffset            = CreateConVar("l4d2_wheelchair_z_offset", "0.0", "Visual model vertical Z offset", FCVAR_NONE, true, -32.0, true, 32.0);
	g_cvFwdOffset          = CreateConVar("l4d2_wheelchair_fwd_offset", "-4.0", "Visual model forward offset relative to rider", FCVAR_NONE, true, -32.0, true, 32.0);
	g_cvSeatPose           = CreateConVar("l4d2_wheelchair_seat_pose", "1", "Seated pose for teammates (0=off, 1=Idle_Incap_Pistol, 2=Idle_Incap, 3=Idle_Rescue_01c, 4=Idle_Crouching_Rifle)", FCVAR_NONE, true, 0.0, true, 4.0);
	g_cvSeatZOffset        = CreateConVar("l4d2_wheelchair_seat_z", "18.0", "Seated clone vertical Z offset to match wheelchair cushion", FCVAR_NONE, true, -32.0, true, 48.0);
	g_cvSeatFwdOffset      = CreateConVar("l4d2_wheelchair_seat_fwd", "2.0", "Seated clone forward offset relative to wheelchair", FCVAR_NONE, true, -32.0, true, 32.0);
	g_cvSeatYawOffset      = CreateConVar("l4d2_wheelchair_seat_yaw", "0.0", "Seated clone yaw offset in degrees", FCVAR_NONE, true, -180.0, true, 180.0);
	g_cvSeatSelfVisible    = CreateConVar("l4d2_wheelchair_seat_self_visible", "0", "Show seated clone to driver (0=auto-detect third-person, 1=always show)", FCVAR_NONE, true, 0.0, true, 1.0);

	AutoExecConfig(true, "l4d2_wheelchair");

	RegConsoleCmd("sm_wc", Cmd_SpawnWheelchair, "Spawn an electric wheelchair");
	RegConsoleCmd("sm_wheelchair", Cmd_SpawnWheelchair, "Spawn an electric wheelchair");
	RegConsoleCmd("sm_bike", Cmd_SpawnWheelchair, "Spawn an electric wheelchair");
	RegConsoleCmd("sm_car", Cmd_SpawnWheelchair, "Spawn an electric wheelchair");
	RegConsoleCmd("sm_rmwc", Cmd_RemoveWheelchair, "Remove aimed or owned electric wheelchair");
	RegConsoleCmd("sm_delwc", Cmd_RemoveWheelchair, "Remove aimed or owned electric wheelchair");
	RegConsoleCmd("sm_wchorn", Cmd_Horn, "Ring wheelchair bell/horn while driving");
	RegConsoleCmd("sm_horn", Cmd_Horn, "Ring wheelchair bell/horn while driving");
	RegConsoleCmd("sm_wclight", Cmd_ToggleLight, "Toggle wheelchair headlight while driving");
	RegConsoleCmd("sm_wcpose", Cmd_SeatPose, "Preview or switch wheelchair seated pose (0-4)");
	RegConsoleCmd("sm_wchelp", Cmd_Help, "Show electric wheelchair controls and commands");

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("map_transition", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("player_death", Event_PlayerForceDismount);
	HookEvent("player_incapacitated", Event_PlayerForceDismount);
	HookEvent("player_ledge_grab", Event_PlayerForceDismount);
	HookEvent("player_team", Event_PlayerForceDismount);
	HookEvent("charger_carry_start", Event_VictimForceDismount);
	HookEvent("charger_pummel_start", Event_VictimForceDismount);
	HookEvent("lunge_pounce", Event_VictimForceDismount);
	HookEvent("tongue_grab", Event_VictimForceDismount);
	HookEvent("jockey_ride", Event_VictimForceDismount);

	g_cvEnable.AddChangeHook(OnEnableChanged);
	g_cvSeatPose.AddChangeHook(OnSeatPoseChanged);

	InitAllState();
	CreateTimer(0.5, Timer_CollectInvalid, _, TIMER_REPEAT);

	// Support late plugin load
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i))
		{
			OnClientPutInServer(i);
		}
	}
}

public void OnMapStart()
{
	PrecacheModel(MODEL_WHEELCHAIR, true);
	PrecacheModel(SPRITE_GLOW, true);
	g_iBeamSprite = PrecacheModel(SPRITE_BEAM, true);
	PrecacheParticle(PARTICLE_BLOOD);

	PrecacheSound(SOUND_MOTOR, true);
	PrecacheSound(SOUND_HORN_BELL, true);
	PrecacheSound(SOUND_HORN_LOUD, true);
	PrecacheSound(SOUND_LIGHT, true);
	PrecacheSound(SOUND_MOUNT, true);
	PrecacheSound(SOUND_DISMOUNT, true);
	PrecacheSound(SOUND_JUMP, true);
	PrecacheSound(SOUND_LAND, true);
	PrecacheSound(SOUND_BOOST, true);
	PrecacheSound(SOUND_SPARK, true);
	PrecacheSound(SOUND_METAL_HIT, true);
	PrecacheSound(SOUND_EXPLODE, true);
	PrecacheSound(SOUND_BREAK, true);

	char fleshSound[64];
	for (int i = 1; i <= 4; i++)
	{
		Format(fleshSound, sizeof(fleshSound), "physics/flesh/flesh_squishy_impact_hard%d.wav", i);
		PrecacheSound(fleshSound, true);
	}

	ResetRamCooldowns();
}

public Action Timer_CollectInvalid(Handle timer)
{
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && EntRefToEntIndex(g_Wheelchairs[i].entRef) == INVALID_ENT_REFERENCE)
			DestroyWheelchair(i, false);
	}
	return Plugin_Continue;
}

public void OnMapEnd()
{
	DestroyAllWheelchairs();
}

public void OnPluginEnd()
{
	DestroyAllWheelchairs();
	for (int i = 1; i <= MaxClients; i++)
	{
		RestoreRiderVisibility(i);
		RestoreClientMoveScale(i);
	}
}

public void OnClientPutInServer(int client)
{
	ResetClientState(client);
	SDKHook(client, SDKHook_OnTakeDamage, OnClientTakeDamage);
}

public void OnClientDisconnect(int client)
{
	int slot = g_iClientVeh[client];
	if (slot >= 0)
	{
		DismountWheelchair(client, true, true);
	}
	RestoreRiderVisibility(client);
	RestoreClientMoveScale(client);
	ResetClientState(client);
}

public void OnEnableChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		DestroyAllWheelchairs();
	}
}

public void OnSeatPoseChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && g_Wheelchairs[i].driver > 0 && IsClientInGame(g_Wheelchairs[i].driver) && g_iPose[g_Wheelchairs[i].driver] < 0)
		{
			CreateRiderDummy(i, g_Wheelchairs[i].driver);
			SyncWheelchairVisual(i, g_Wheelchairs[i].driver, 0.0, 0.0);
		}
	}
}

void InitAllState()
{
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		ClearWheelchairSlot(i);
	}
	for (int c = 1; c <= MaxClients; c++)
	{
		ResetClientState(c);
	}
	ResetRamCooldowns();
}

void ResetClientState(int client)
{
	g_iClientVeh[client] = -1;
	g_iPose[client] = -1;
	g_fLastSpawnTime[client] = 0.0;
	g_fLastHornTime[client] = 0.0;
	g_bWasAirborne[client] = false;
	g_bRiderHidden[client] = false;
	g_bModifiedMoveScale[client] = false;
	g_bClientThirdPersonShoulder[client] = false;
	g_fNextCamQueryTime[client] = 0.0;
	g_fInSteer[client] = 0.0;
	g_bPrevUse[client] = false;
	g_bPrevZoom[client] = false;
	g_bPrevSpeed[client] = false;
	g_bPrevJump[client] = false;
	g_fLastRunCmdTime[client] = 0.0;
}

void ClearWheelchairSlot(int slot)
{
	g_Wheelchairs[slot].active = false;
	g_Wheelchairs[slot].entRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].dummyRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].lightRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].spotRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].flareLRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].flareRRef = INVALID_ENT_REFERENCE;
	g_Wheelchairs[slot].driver = 0;
	g_Wheelchairs[slot].ownerUserId = 0;
	g_Wheelchairs[slot].yaw = 0.0;
	g_Wheelchairs[slot].pitch = 0.0;
	g_Wheelchairs[slot].roll = 0.0;
	g_Wheelchairs[slot].moveScale = 1.0;
	g_Wheelchairs[slot].nitro = 100.0;
	g_Wheelchairs[slot].health = 300.0;
	g_Wheelchairs[slot].maxHealth = 300.0;
	g_Wheelchairs[slot].headlightOn = false;
	g_Wheelchairs[slot].motorSoundPlaying = false;
	g_Wheelchairs[slot].nitroActive = false;
	g_Wheelchairs[slot].lastMotorUpdate = 0.0;
	g_Wheelchairs[slot].lastSparkTime = 0.0;
	g_Wheelchairs[slot].lastRamCheck = 0.0;
	g_Wheelchairs[slot].nextSlopeCheck = 0.0;
	g_Wheelchairs[slot].slope = 0.0;
	g_Wheelchairs[slot].lastHudUpdate = 0.0;
	g_Wheelchairs[slot].mountTime = 0.0;
}

void ResetRamCooldowns()
{
	g_iCandidateTick = -1;
	for (int i = 0; i < sizeof(g_fEntityRamCooldown); i++)
	{
		g_fEntityRamCooldown[i] = 0.0;
	}
}

// -----------------------------------------------------------------------------
// Round & Player Safety Events
// -----------------------------------------------------------------------------

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_iRoundGen++;
	DestroyAllWheelchairs();
	ResetRamCooldowns();

	if (g_cvEnable.BoolValue && g_cvAutoSpawn.BoolValue && g_cvAutoSpawnCount.IntValue > 0 && g_cvAutoSpawnChance.FloatValue > 0.0)
	{
		CreateTimer(2.5, Timer_AutoSpawnSafeRoom, g_iRoundGen, TIMER_FLAG_NO_MAPCHANGE);
	}
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	g_iRoundGen++;
	DestroyAllWheelchairs();
}

public void Event_PlayerForceDismount(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0 && client <= MaxClients && g_iClientVeh[client] >= 0)
	{
		DismountWheelchair(client, true, false);
	}
}

public void Event_VictimForceDismount(Event event, const char[] name, bool dontBroadcast)
{
	int victim = GetClientOfUserId(event.GetInt("victim"));
	if (victim > 0 && victim <= MaxClients && g_iClientVeh[victim] >= 0)
	{
		// Preserve external view since L4D2 SI pins manage third-person camera
		DismountWheelchair(victim, true, false);
	}
}

public Action Timer_AutoSpawnSafeRoom(Handle timer, int gen)
{
	if (gen != g_iRoundGen || !g_cvEnable.BoolValue || !g_cvAutoSpawn.BoolValue)
		return Plugin_Stop;

	int maxCount = g_cvAutoSpawnCount.IntValue;
	float chance = g_cvAutoSpawnChance.FloatValue;
	if (maxCount <= 0 || chance <= 0.0)
		return Plugin_Stop;

	int spawned = 0;

	// Roll independently for each alive survivor inside the safe room, capped at maxCount
	for (int i = 1; i <= MaxClients && spawned < maxCount; i++)
	{
		if (!IsClientInGame(i) || GetClientTeam(i) != 2 || !IsPlayerAlive(i))
			continue;

		if (GetRandomFloat(0.0, 100.0) >= chance)
			continue;

		float survPos[3], survAng[3];
		GetClientAbsOrigin(i, survPos);
		GetClientEyeAngles(i, survAng);

		if (TrySpawnNearAnchor(survPos, survAng[1]))
		{
			spawned++;
		}
		else
		{
			float fallbackPos[3], fallbackYaw;
			if (FindSafeRoomAnchor(fallbackPos, fallbackYaw) && TrySpawnNearAnchor(fallbackPos, fallbackYaw))
			{
				spawned++;
			}
		}
	}

	if (spawned > 0)
	{
		PrintToChatAll("\x04[电动轮椅]\x01 本回合安全屋内刷出了 \x03%d\x01 辆电动轮椅！对准按 \x03E\x01 上车。", spawned);
	}

	return Plugin_Stop;
}

bool TrySpawnNearAnchor(const float anchorPos[3], float anchorYaw)
{
	if (CountActiveWheelchairs() >= g_cvMaxCount.IntValue)
		return false;

	static const float candidateAngles[8] = { 35.0, -35.0, 90.0, -90.0, 135.0, -135.0, 180.0, 0.0 };
	static const float candidateDists[3] = { 48.0, 72.0, 100.0 };

	float startEye[3];
	startEye[0] = anchorPos[0];
	startEye[1] = anchorPos[1];
	startEye[2] = anchorPos[2] + 36.0;

	for (int d = 0; d < sizeof(candidateDists); d++)
	{
		for (int a = 0; a < sizeof(candidateAngles); a++)
		{
			float tryYaw = NormalizeAngle(anchorYaw + candidateAngles[a]);
			float rad = DegToRad(tryYaw);
			float probe[3];
			probe[0] = anchorPos[0] + Cosine(rad) * candidateDists[d];
			probe[1] = anchorPos[1] + Sine(rad) * candidateDists[d];
			probe[2] = anchorPos[2] + 36.0;

			// Ensure horizontal LOS from anchor so wheelchairs stay inside the safe room
			Handle tr = TR_TraceRayFilterEx(startEye, probe, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, 0);
			bool blocked = TR_DidHit(tr);
			delete tr;
			if (blocked)
				continue;

			float groundPos[3];
			if (FindSafeGroundSpot(probe, groundPos, 0) && IsFarFromOtherWheelchairs(groundPos, 54.0))
			{
				if (SpawnWheelchair(groundPos, anchorYaw, 0) >= 0)
					return true;
			}
		}
	}

	return false;
}

bool FindSafeRoomAnchor(float outPos[3], float &outYaw)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && GetClientTeam(i) == 2 && IsPlayerAlive(i))
		{
			GetClientAbsOrigin(i, outPos);
			float eyeAng[3];
			GetClientEyeAngles(i, eyeAng);
			outYaw = eyeAng[1];
			return true;
		}
	}

	int spawnEnt = FindEntityByClassname(-1, "info_survivor_position");
	if (spawnEnt != -1)
	{
		GetEntPropVector(spawnEnt, Prop_Send, "m_vecOrigin", outPos);
		float ang[3];
		GetEntPropVector(spawnEnt, Prop_Send, "m_angRotation", ang);
		outYaw = ang[1];
		return true;
	}

	return false;
}

// -----------------------------------------------------------------------------
// Commands
// -----------------------------------------------------------------------------

public Action Cmd_SpawnWheelchair(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	if (!g_cvEnable.BoolValue)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 插件当前已禁用。");
		return Plugin_Handled;
	}

	if (g_cvAdminOnly.BoolValue && !CheckCommandAccess(client, "sm_wc_admin", ADMFLAG_GENERIC))
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 当前仅管理员可使用此指令。");
		return Plugin_Handled;
	}

	if (GetClientTeam(client) != 2 || !IsPlayerAlive(client) || IsPlayerIncapacitated(client))
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 只有存活且未倒地的生还者可以召唤电动轮椅。");
		return Plugin_Handled;
	}

	if (g_iClientVeh[client] >= 0)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 你已经在驾驶轮椅中了，按 \x03E\x01 可下车。");
		return Plugin_Handled;
	}

	float now = GetGameTime();
	bool isAdmin = CheckCommandAccess(client, "sm_wc_admin", ADMFLAG_GENERIC);
	if (!isAdmin && g_fLastSpawnTime[client] > 0.0)
	{
		float remain = g_cvCooldown.FloatValue - (now - g_fLastSpawnTime[client]);
		if (remain > 0.0)
		{
			PrintToChat(client, "\x04[电动轮椅]\x01 召唤冷却中，还需 \x03%.1f\x01 秒。", remain);
			return Plugin_Handled;
		}
	}

	if (CountActiveWheelchairs() >= g_cvMaxCount.IntValue)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 场上电动轮椅数量已达上限 (\x03%d\x01)。", g_cvMaxCount.IntValue);
		return Plugin_Handled;
	}

	int userId = GetClientUserId(client);
	if (!isAdmin && CountPlayerWheelchairs(userId) >= g_cvPlayerLimit.IntValue)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 你召唤的轮椅已达个人上限 (\x03%d\x01)，输入 \x03!rmwc\x01 可移除。", g_cvPlayerLimit.IntValue);
		return Plugin_Handled;
	}

	float eyePos[3], eyeAng[3], fwd[3], probe[3], spawnPos[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);
	float flatAng[3];
	flatAng[0] = 0.0;
	flatAng[1] = eyeAng[1];
	flatAng[2] = 0.0;
	GetAngleVectors(flatAng, fwd, NULL_VECTOR, NULL_VECTOR);

	// Trace horizontally first so we don't spawn behind a thin wall
	float endEye[3];
	endEye[0] = eyePos[0] + fwd[0] * 72.0;
	endEye[1] = eyePos[1] + fwd[1] * 72.0;
	endEye[2] = eyePos[2];

	Handle tr = TR_TraceRayFilterEx(eyePos, endEye, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, client);
	float frac = TR_GetFraction(tr);
	delete tr;

	float dist = (frac < 1.0) ? (72.0 * frac - 24.0) : 64.0;
	if (dist < 36.0)
	{
		PrintToChat(client, "前方空间不足，请换个位置召唤。");
		return Plugin_Handled;
	}

	float clientOrigin[3];
	GetClientAbsOrigin(client, clientOrigin);
	probe[0] = clientOrigin[0] + fwd[0] * dist;
	probe[1] = clientOrigin[1] + fwd[1] * dist;
	probe[2] = clientOrigin[2] + 36.0;

	if (!FindSafeGroundSpot(probe, spawnPos, client) || !IsFarFromOtherWheelchairs(spawnPos, 48.0))
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 前方空间不足或有障碍物，请换个开阔位置召唤。");
		return Plugin_Handled;
	}

	int slot = SpawnWheelchair(spawnPos, eyeAng[1], userId);
	if (slot < 0)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 创建轮椅失败，已无可用槽位。");
		return Plugin_Handled;
	}

	g_fLastSpawnTime[client] = now;
	PrintToChat(client, "\x04[电动轮椅]\x01 已在前方生成电动轮椅！对准按 \x03E\x01 上车，输入 \x03!wchelp\x01 查看全部按键。");
	return Plugin_Handled;
}

public Action Cmd_RemoveWheelchair(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	bool isAdmin = CheckCommandAccess(client, "sm_wc_admin", ADMFLAG_GENERIC);
	int userId = GetClientUserId(client);

	int targetSlot = FindAimedWheelchair(client, 180.0);
	if (targetSlot >= 0)
	{
		if (isAdmin || g_Wheelchairs[targetSlot].ownerUserId == userId)
		{
			DestroyWheelchair(targetSlot, false);
			PrintToChat(client, "\x04[电动轮椅]\x01 已移除准星指向的电动轮椅。");
			return Plugin_Handled;
		}
		PrintToChat(client, "\x04[电动轮椅]\x01 这辆轮椅不是你召唤的，无法移除。");
		return Plugin_Handled;
	}

	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && g_Wheelchairs[i].ownerUserId == userId)
		{
			DestroyWheelchair(i, false);
			PrintToChat(client, "\x04[电动轮椅]\x01 已移除你召唤的电动轮椅。");
			return Plugin_Handled;
		}
	}

	PrintToChat(client, "\x04[电动轮椅]\x01 未找到可移除的电动轮椅。");
	return Plugin_Handled;
}

public Action Cmd_Horn(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	int slot = g_iClientVeh[client];
	if (slot < 0)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 请先坐上轮椅再按车铃。");
		return Plugin_Handled;
	}

	TriggerHorn(client, slot);
	return Plugin_Handled;
}

public Action Cmd_ToggleLight(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	int slot = g_iClientVeh[client];
	if (slot < 0)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 请先坐上轮椅再开关车灯。");
		return Plugin_Handled;
	}

	ToggleHeadlight(slot);
	return Plugin_Handled;
}

int RiderPose(int client)
{
	return g_iPose[client] < 0 ? g_cvSeatPose.IntValue : g_iPose[client];
}

public Action Cmd_SeatPose(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	if (g_cvAdminOnly.BoolValue && !CheckCommandAccess(client, "sm_wc_admin", ADMFLAG_GENERIC))
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 当前仅管理员可切换坐姿。");
		return Plugin_Handled;
	}

	if (args < 1)
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 当前坐姿: \x03%d\x01 | 用法: \x03!wcpose <0~4>\x01 (0=关闭 1=靠坐举枪 2=靠坐休闲 3=小黑屋蜷坐 4=半蹲持枪)", RiderPose(client));
		return Plugin_Handled;
	}

	char arg[16];
	GetCmdArg(1, arg, sizeof(arg));
	int mode = StringToInt(arg);
	if (strlen(arg) != 1 || arg[0] < '0' || arg[0] > '4')
	{
		PrintToChat(client, "\x04[电动轮椅]\x01 请输入 0~4 之间的数字。");
		return Plugin_Handled;
	}

	if (g_iPose[client] == mode) return Plugin_Handled;
	g_iPose[client] = mode;
	int slot = g_iClientVeh[client];
	if (slot >= 0)
	{
		CreateRiderDummy(slot, client);
		SyncWheelchairVisual(slot, client, 0.0, 0.0);
	}
	char poseLabel[48];
	switch (mode)
	{
		case 0: strcopy(poseLabel, sizeof(poseLabel), "关闭(原生站姿)");
		case 1: strcopy(poseLabel, sizeof(poseLabel), "靠坐举枪 (Idle_Incap_Pistol)");
		case 2: strcopy(poseLabel, sizeof(poseLabel), "靠坐休闲 (Idle_Incap)");
		case 3: strcopy(poseLabel, sizeof(poseLabel), "小黑屋蜷坐 (Idle_Rescue_01c)");
		case 4: strcopy(poseLabel, sizeof(poseLabel), "半蹲持枪 (Idle_Crouching_Rifle)");
	}
	PrintToChat(client, "\x04[电动轮椅]\x01 已切换你的轮椅坐姿为 \x03%d\x01: %s", mode, poseLabel);
	return Plugin_Handled;
}

public Action Cmd_Help(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
		return Plugin_Handled;

	PrintToChat(client, "\x04[电动轮椅 操作说明]\x01 \x03E\x01: 上下车 | \x03鼠标\x01: 车头转向 | \x03WASD\x01: 丝滑行驶 | \x03轻按Shift\x01: 开关氮气冲刺");
	PrintToChat(client, "\x04[电动轮椅 按键功能]\x01 \x03Space\x01: 跳跃(移动/冲刺可用) | \x03F\x01: 车灯 | \x03中键\x01: 鸣笛");
	PrintToChat(client, "\x04[电动轮椅 聊天指令]\x01 \x03!wc\x01 召唤 | \x03!rmwc\x01 移除 | \x03!wclight\x01 车灯 | \x03!horn\x01 鸣笛 | \x03!wcpose <0~4>\x01 换坐姿");
	return Plugin_Handled;
}

// -----------------------------------------------------------------------------
// Wheelchair Entity Lifecycle
// -----------------------------------------------------------------------------

int SpawnWheelchair(const float pos[3], float yaw, int ownerUserId)
{
	if (GetEntityCount() >= 1900) return -1;
	int slot = -1;
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (!g_Wheelchairs[i].active)
		{
			slot = i;
			break;
		}
	}
	if (slot < 0)
		return -1;

	int ent = CreateEntityByName("prop_dynamic_override");
	if (ent == -1)
		return -1;

	float ang[3];
	ang[0] = 0.0;
	ang[1] = NormalizeAngle(yaw + g_cvModelYawOffset.FloatValue);
	ang[2] = 0.0;

	DispatchKeyValue(ent, "model", MODEL_WHEELCHAIR);
	DispatchKeyValue(ent, "solid", "2");
	DispatchKeyValueVector(ent, "origin", pos);
	DispatchKeyValueVector(ent, "angles", ang);
	DispatchSpawn(ent);
	ActivateEntity(ent);

	SetEntProp(ent, Prop_Send, "m_nSolidType", 2);
	float mins[3] = { -16.0, -16.0, 0.0 };
	float maxs[3] = { 16.0, 16.0, 36.0 };
	SetEntPropVector(ent, Prop_Send, "m_vecMins", mins);
	SetEntPropVector(ent, Prop_Send, "m_vecMaxs", maxs);

	SDKHook(ent, SDKHook_OnTakeDamage, OnWheelchairTakeDamage);

	ClearWheelchairSlot(slot);
	g_Wheelchairs[slot].active = true;
	g_Wheelchairs[slot].entRef = EntIndexToEntRef(ent);
	g_Wheelchairs[slot].ownerUserId = ownerUserId;
	g_Wheelchairs[slot].yaw = NormalizeAngle(yaw);
	g_Wheelchairs[slot].nitro = 100.0;
	g_Wheelchairs[slot].maxHealth = g_cvHealth.FloatValue;
	g_Wheelchairs[slot].health = g_Wheelchairs[slot].maxHealth;

	UpdateWheelchairGlow(slot, true);
	return slot;
}

void DestroyWheelchair(int slot, bool explode)
{
	if (slot < 0 || slot >= MAX_WHEELCHAIRS || !g_Wheelchairs[slot].active)
		return;

	int driver = g_Wheelchairs[slot].driver;
	if (driver > 0 && driver <= MaxClients && g_iClientVeh[driver] == slot)
		DetachRider(slot, driver);
	else
		KillRiderDummy(slot);

	int ent = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	float pos[3];
	bool hasPos = false;
	if (ent != INVALID_ENT_REFERENCE && IsValidEntity(ent))
	{
		GetEntPropVector(ent, Prop_Send, "m_vecOrigin", pos);
		hasPos = true;
		StopMotorSound(slot, ent, 0);
	}

	KillHeadlights(slot);
	ClearWheelchairSlot(slot);

	if (explode && hasPos)
	{
		TriggerExplosion(pos, driver);
	}

	if (ent != INVALID_ENT_REFERENCE && IsValidEntity(ent))
	{
		RemoveEntity(ent);
	}
}

void DestroyAllWheelchairs()
{
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active)
		{
			DestroyWheelchair(i, false);
		}
	}
}

void TriggerExplosion(const float pos[3], int attacker)
{
	float blastPos[3];
	blastPos[0] = pos[0];
	blastPos[1] = pos[1];
	blastPos[2] = pos[2] + 24.0;

	EmitAmbientSound(SOUND_EXPLODE, blastPos, SOUND_FROM_WORLD, SNDLEVEL_GUNFIRE);
	EmitAmbientSound(SOUND_BREAK, blastPos, SOUND_FROM_WORLD, SNDLEVEL_NORMAL);

	float sparkDir[3] = { 0.0, 0.0, 1.0 };
	TE_SetupSparks(blastPos, sparkDir, 60, 3);
	TE_SendToAll();

	if (g_iBeamSprite != -1)
	{
		int ringColor[4] = { 255, 165, 45, 220 };
		TE_SetupBeamRingPoint(blastPos, 20.0, 220.0, g_iBeamSprite, 0, 0, 10, 0.45, 12.0, 0.0, ringColor, 10, 0);
		TE_SendToAll();
	}

	float expDmg = g_cvExplodeDamage.FloatValue;
	if (expDmg <= 0.0)
		return;

	int dmgAttacker = (attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker)) ? attacker : 0;

	// Damage nearby Special Infected
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i) || GetClientTeam(i) != 3 || !IsPlayerAlive(i) || IsClientGhost(i))
			continue;

		float targetPos[3];
		GetClientAbsOrigin(i, targetPos);
		targetPos[2] += 32.0;
		float dist = GetVectorDistance(blastPos, targetPos);
		if (dist <= 200.0)
		{
			float scaled = expDmg * (1.0 - (dist / 240.0));
			SDKHooks_TakeDamage(i, 0, dmgAttacker, scaled, DMG_BLAST, -1, NULL_VECTOR, blastPos);
		}
	}

	// Damage nearby Common Infected & Witch
	DamageBlastClass("infected", blastPos, 200.0, expDmg, dmgAttacker);
	DamageBlastClass("witch", blastPos, 200.0, expDmg * 0.5, dmgAttacker);
}

void DamageBlastClass(const char[] classname, const float blastPos[3], float radius, float baseDmg, int attacker)
{
	int ent = -1;
	while ((ent = FindEntityByClassname(ent, classname)) != -1)
	{
		if (!IsValidEntity(ent) || GetEntProp(ent, Prop_Data, "m_iHealth") <= 0)
			continue;

		float pos[3];
		GetEntPropVector(ent, Prop_Send, "m_vecOrigin", pos);
		pos[2] += 28.0;
		float dist = GetVectorDistance(blastPos, pos);
		if (dist <= radius)
		{
			float scaled = baseDmg * (1.0 - (dist / (radius + 40.0)));
			SDKHooks_TakeDamage(ent, 0, attacker, scaled, DMG_BLAST, -1, NULL_VECTOR, blastPos);
		}
	}
}

void UpdateWheelchairGlow(int slot, bool enable)
{
	int ent = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent) || !HasEntProp(ent, Prop_Send, "m_iGlowType"))
		return;

	if (!enable)
	{
		SetEntProp(ent, Prop_Send, "m_iGlowType", 0);
		SetEntProp(ent, Prop_Send, "m_nGlowRange", 0);
		SetEntProp(ent, Prop_Send, "m_nGlowRangeMin", 0);
		SetEntProp(ent, Prop_Send, "m_glowColorOverride", 0);
		SetEntityRenderMode(ent, RENDER_NORMAL);
		SetEntityRenderColor(ent, 255, 255, 255, 255);
		return;
	}

	bool lowHp = (g_Wheelchairs[slot].health < g_Wheelchairs[slot].maxHealth * 0.35);
	SetEntProp(ent, Prop_Send, "m_iGlowType", 3);
	SetEntProp(ent, Prop_Send, "m_nGlowRange", 0);
	SetEntProp(ent, Prop_Send, "m_nGlowRangeMin", 1);
	if (lowHp)
	{
		// Orange warning glow when damaged
		SetEntProp(ent, Prop_Send, "m_glowColorOverride", 255 + (120 * 256) + (30 * 65536));
	}
	else
	{
		// Bright cyan glow when parked
		SetEntProp(ent, Prop_Send, "m_glowColorOverride", 40 + (225 * 256) + (255 * 65536));
	}
}

// -----------------------------------------------------------------------------
// Mount & Dismount
// -----------------------------------------------------------------------------

bool TryMountNearbyWheelchair(int client)
{
	if (!g_cvEnable.BoolValue || GetClientTeam(client) != 2 || !IsPlayerAlive(client))
		return false;

	if (IsPlayerIncapacitated(client) || IsPlayerPinned(client) || GetEntityMoveType(client) == MOVETYPE_LADDER)
		return false;

	int slot = FindAimedWheelchair(client, 95.0);
	if (slot < 0)
		return false;

	return MountWheelchair(client, slot);
}

bool MountWheelchair(int client, int slot)
{
	if (slot < 0 || slot >= MAX_WHEELCHAIRS || !g_Wheelchairs[slot].active)
		return false;

	if (g_Wheelchairs[slot].driver != 0 || g_iClientVeh[client] >= 0)
		return false;

	int ent = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent))
	{
		DestroyWheelchair(slot, false);
		return false;
	}

	float chairPos[3], eyeAng[3];
	GetEntPropVector(ent, Prop_Send, "m_vecOrigin", chairPos);
	GetClientEyeAngles(client, eyeAng);

	// Make sure chair sits cleanly above floor
	float destPos[3];
	destPos[0] = chairPos[0];
	destPos[1] = chairPos[1];
	destPos[2] = chairPos[2] + 4.0;

	// Validate standing room before changing the model or moving the rider.
	float mins[3], maxs[3];
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);
	Handle room = TR_TraceHullFilterEx(destPos, destPos, mins, maxs, MASK_PLAYERSOLID, TraceFilter_Mount, ent * (MAXPLAYERS + 1) + client);
	bool blocked = TR_DidHit(room);
	delete room;
	if (blocked) return false;

	g_Wheelchairs[slot].driver = client;
	g_Wheelchairs[slot].yaw = NormalizeAngle(eyeAng[1]);
	g_Wheelchairs[slot].moveScale = 1.0;
	g_Wheelchairs[slot].pitch = 0.0;
	g_Wheelchairs[slot].roll = 0.0;
	g_Wheelchairs[slot].nitroActive = false;
	g_Wheelchairs[slot].mountTime = GetGameTime();
	g_Wheelchairs[slot].lastHudUpdate = 0.0;
	g_Wheelchairs[slot].lastMotorUpdate = 0.0;
	g_Wheelchairs[slot].lastRamCheck = 0.0;
	g_Wheelchairs[slot].nextSlopeCheck = 0.0;
	g_Wheelchairs[slot].slope = 0.0;

	// Switch chair model to non-solid while ridden
	SetEntProp(ent, Prop_Send, "m_nSolidType", 0);
	SetEntProp(ent, Prop_Send, "m_CollisionGroup", 2);
	UpdateWheelchairGlow(slot, false);

	g_iClientVeh[client] = slot;
	g_bWasAirborne[client] = false;
	g_bPrevSpeed[client] = false;
	g_bPrevJump[client] = false;
	g_fLastRunCmdTime[client] = GetGameTime();

	float zeroVel[3] = { 0.0, 0.0, 0.0 };
	RestoreClientMoveScale(client);
	TeleportEntity(client, destPos, NULL_VECTOR, zeroVel);

	ForceFirstPersonView(client);
	if (!IsFakeClient(client))
	{
		g_fNextCamQueryTime[client] = GetGameTime() + 0.4;
		QueryClientConVar(client, "c_thirdpersonshoulder", OnQueryThirdPersonShoulder);
	}

	EmitSoundToAll(SOUND_MOUNT, ent, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.65);
	StartMotorSound(slot, ent);

	CreateRiderDummy(slot, client);
	SyncWheelchairVisual(slot, client, 0.0, 0.0);

	PrintToChat(client, "\x04[电动轮椅]\x01 已通电启动！\x03鼠标\x01 转向 | \x03WASD\x01 丝滑驾驶 | \x03轻按Shift\x01 开关氮气 | \x03Space\x01 跳跃 | \x03F\x01 车灯 | \x03中键\x01 鸣笛 | \x03E\x01 下车");
	return true;
}

void DetachRider(int slot, int client)
{
	g_iClientVeh[client] = -1;
	g_Wheelchairs[slot].driver = 0;
	g_Wheelchairs[slot].moveScale = 1.0;
	g_Wheelchairs[slot].nitroActive = false;
	StopMotorSound(slot, EntRefToEntIndex(g_Wheelchairs[slot].entRef), client);
	KillRiderDummy(slot);
	RestoreRiderVisibility(client);
	RestoreClientMoveScale(client);
}

public bool TraceFilter_Mount(int entity, int mask, any ignored)
{
	return entity != ignored / (MAXPLAYERS + 1) && entity != ignored % (MAXPLAYERS + 1);
}

public bool TraceFilter_Parking(int entity, int mask, any chair)
{
	return entity != chair;
}

bool FindParking(int client, int ent, float yaw, float dest[3])
{
	float origin[3], start[3], probe[3];
	GetClientAbsOrigin(client, origin);
	start = origin;
	start[2] += 24.0;
	float mins[3] = { -17.0, -17.0, 0.0 };
	float maxs[3] = { 17.0, 17.0, 38.0 };
	for (int i = 0; i < 8; i++)
	{
		float rad = DegToRad(yaw + 90.0 + i * 45.0);
		probe[0] = start[0] + Cosine(rad) * 60.0;
		probe[1] = start[1] + Sine(rad) * 60.0;
		probe[2] = start[2];
		Handle tr = TR_TraceRayFilterEx(start, probe, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, client);
		bool blocked = TR_DidHit(tr);
		delete tr;
		if (blocked || !DropPointToGround(probe, dest, client) || FloatAbs(dest[2] - origin[2]) > 24.0)
			continue;
		dest[2] += 1.0;
		tr = TR_TraceHullFilterEx(dest, dest, mins, maxs, MASK_PLAYERSOLID, TraceFilter_Parking, ent);
		blocked = TR_DidHit(tr);
		delete tr;
		if (!blocked) return true;
	}
	return false;
}

void DismountWheelchair(int client, bool preserveExternalView, bool silent)
{
	if (client <= 0 || client > MaxClients) return;
	int slot = g_iClientVeh[client];
	if (slot < 0 || slot >= MAX_WHEELCHAIRS) return;
	int ent = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	DetachRider(slot, client);
	if (IsClientInGame(client) && !silent && !preserveExternalView) PrintHintText(client, "");

	float pos[3], ang[3];
	if (ent == INVALID_ENT_REFERENCE || !IsClientInGame(client)
		|| !FindParking(client, ent, g_Wheelchairs[slot].yaw, pos))
	{
		DestroyWheelchair(slot, false);
		return;
	}
	ang[1] = NormalizeAngle(g_Wheelchairs[slot].yaw + g_cvModelYawOffset.FloatValue);
	TeleportEntity(ent, pos, ang, NULL_VECTOR);
	SetEntProp(ent, Prop_Send, "m_nSolidType", 2);
	SetEntProp(ent, Prop_Send, "m_CollisionGroup", 0);
	float mins[3] = { -16.0, -16.0, 0.0 };
	float maxs[3] = { 16.0, 16.0, 36.0 };
	SetEntPropVector(ent, Prop_Send, "m_vecMins", mins);
	SetEntPropVector(ent, Prop_Send, "m_vecMaxs", maxs);
	KillHeadlights(slot);
	g_Wheelchairs[slot].headlightOn = false;
	UpdateWheelchairGlow(slot, true);
	if (!silent) EmitSoundToAll(SOUND_DISMOUNT, ent, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.6);
}

// -----------------------------------------------------------------------------
// Input & Native-Predicted Smooth Movement Loop
// -----------------------------------------------------------------------------

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
		return Plugin_Continue;

	bool useDown = (buttons & IN_USE) != 0;
	bool usePressed = (useDown && !g_bPrevUse[client]);
	g_bPrevUse[client] = useDown;

	bool zoomDown = (buttons & IN_ZOOM) != 0;
	bool zoomPressed = (zoomDown && !g_bPrevZoom[client]);
	g_bPrevZoom[client] = zoomDown;

	bool speedDown = (buttons & IN_SPEED) != 0;
	bool speedPressed = (speedDown && !g_bPrevSpeed[client]);
	g_bPrevSpeed[client] = speedDown;

	bool jumpDown = (buttons & IN_JUMP) != 0;
	bool jumpPressed = (jumpDown && !g_bPrevJump[client]);
	g_bPrevJump[client] = jumpDown;

	int slot = g_iClientVeh[client];
	if (slot < 0)
	{
		if (usePressed)
		{
			TryMountNearbyWheelchair(client);
		}
		return Plugin_Continue;
	}

	// Safety check: dismount on invalid state
	if (!g_Wheelchairs[slot].active || !IsPlayerAlive(client) || GetClientTeam(client) != 2
		|| IsPlayerIncapacitated(client) || IsPlayerPinned(client) || GetEntityMoveType(client) == MOVETYPE_LADDER)
	{
		DismountWheelchair(client, true, false);
		return Plugin_Continue;
	}

	int vehEnt = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (vehEnt == INVALID_ENT_REFERENCE || !IsValidEntity(vehEnt))
	{
		DismountWheelchair(client, false, true);
		return Plugin_Continue;
	}

	float now = GetGameTime();
	if (usePressed && (now - g_Wheelchairs[slot].mountTime) > 0.40)
	{
		DismountWheelchair(client, false, false);
		return Plugin_Continue;
	}

	if (zoomPressed)
	{
		TriggerHorn(client, slot);
	}

	bool changed = false;
	if (impulse == 100)
	{
		ToggleHeadlight(slot);
		impulse = 0;
		changed = true;
	}

	// Tap Shift to toggle nitro boost (prevents client slow-walk prediction stutter)
	if (speedPressed)
	{
		if (g_Wheelchairs[slot].nitroActive)
		{
			g_Wheelchairs[slot].nitroActive = false;
		}
		else if (g_Wheelchairs[slot].nitro >= 10.0)
		{
			g_Wheelchairs[slot].nitroActive = true;
			EmitSoundToAll(SOUND_BOOST, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.45);
		}
	}

	// Play jump hydraulic sound on native takeoff
	if (jumpPressed && (GetEntityFlags(client) & FL_ONGROUND) != 0)
	{
		EmitSoundToAll(SOUND_JUMP, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.5);
	}

	// Strip only zoom & walk-slowdown; keep WASD, Jump, Attack, Reload untouched for 100% smooth prediction
	if (buttons & (IN_ZOOM | IN_SPEED))
	{
		buttons &= ~(IN_ZOOM | IN_SPEED);
		changed = true;
	}

	// Bind wheelchair forward heading directly to rider's mouse crosshair
	g_Wheelchairs[slot].yaw = NormalizeAngle(angles[1]);

	float steer = 0.0;
	if (buttons & IN_MOVELEFT)  steer += 1.0;
	if (buttons & IN_MOVERIGHT) steer -= 1.0;
	g_fInSteer[client] = steer;

	return changed ? Plugin_Changed : Plugin_Continue;
}

public void OnPlayerRunCmdPost(int client, int buttons, int impulse, const float vel[3], const float angles[3], int weapon, int subtype, int cmdnum, int tickcount, int seed, const int mouse[2])
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
		return;

	int slot = g_iClientVeh[client];
	if (slot < 0 || !g_Wheelchairs[slot].active)
		return;

	int vehEnt = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (vehEnt == INVALID_ENT_REFERENCE || !IsValidEntity(vehEnt))
	{
		DismountWheelchair(client, false, true);
		return;
	}

	float now = GetGameTime();
	float dt = now - g_fLastRunCmdTime[client];
	if (dt <= 0.0 || dt > 0.1)
	{
		dt = 0.015;
	}
	g_fLastRunCmdTime[client] = now;

	bool onGround = (GetEntityFlags(client) & FL_ONGROUND) != 0;
	if (onGround && g_bWasAirborne[client])
	{
		EmitSoundToAll(SOUND_LAND, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.45);
	}
	g_bWasAirborne[client] = !onGround;

	float actualVel[3];
	GetEntPropVector(client, Prop_Data, "m_vecVelocity", actualVel);
	float actualSpeed = SquareRoot(actualVel[0] * actualVel[0] + actualVel[1] * actualVel[1]);

	// Nitro drain & recharge
	if (g_Wheelchairs[slot].nitroActive)
	{
		if (actualSpeed > 80.0)
		{
			g_Wheelchairs[slot].nitro -= g_cvBoostDrain.FloatValue * dt;
			if (g_Wheelchairs[slot].nitro <= 0.0)
			{
				g_Wheelchairs[slot].nitro = 0.0;
				g_Wheelchairs[slot].nitroActive = false;
			}
		}
	}
	else
	{
		g_Wheelchairs[slot].nitro += g_cvBoostRegen.FloatValue * dt;
		if (g_Wheelchairs[slot].nitro > 100.0)
			g_Wheelchairs[slot].nitro = 100.0;
	}

	bool boosting = g_Wheelchairs[slot].nitroActive;

	// Smoothly ramp native m_flLaggedMovementValue on ground; restore 1.0 in air for clean gravity
	if (onGround)
	{
		bool moving = (actualSpeed > 35.0) || ((buttons & (IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT)) != 0);
		float topSpeed = boosting ? g_cvBoostSpeed.FloatValue : g_cvMaxSpeed.FloatValue;
		float targetScale = moving ? ClampFloat(topSpeed / 220.0, 1.0, 3.5) : 1.0;

		float curScale = g_Wheelchairs[slot].moveScale;
		if (curScale < targetScale)
		{
			float rampUp = (g_cvAccel.FloatValue / 220.0) * (boosting ? 1.5 : 1.0);
			curScale += rampUp * dt;
			if (curScale > targetScale) curScale = targetScale;
		}
		else if (curScale > targetScale)
		{
			float rampDown = g_cvBrake.FloatValue / 220.0;
			curScale -= rampDown * dt;
			if (curScale < targetScale) curScale = targetScale;
		}
		g_Wheelchairs[slot].moveScale = curScale;
		SetClientMoveScale(client, curScale);
	}
	else
	{
		SetClientMoveScale(client, 1.0);
	}

	// Compute lateral velocity for subtle visual lean
	float rad = DegToRad(g_Wheelchairs[slot].yaw);
	float rightX = Sine(rad);
	float rightY = -Cosine(rad);
	float vLat = actualVel[0] * rightX + actualVel[1] * rightY;

	SyncWheelchairVisual(slot, client, g_fInSteer[client], vLat);

	if (g_Wheelchairs[slot].headlightOn)
	{
		UpdateHeadlights(slot);
	}

	if (now - g_Wheelchairs[slot].lastMotorUpdate >= 0.15)
	{
		g_Wheelchairs[slot].lastMotorUpdate = now;
		UpdateMotorSound(slot, vehEnt, actualSpeed, boosting);
	}

	if (actualSpeed >= g_cvRamMinSpeed.FloatValue && now - g_Wheelchairs[slot].lastRamCheck >= 0.08)
	{
		g_Wheelchairs[slot].lastRamCheck = now;
		CheckRamming(slot, client, vehEnt, actualVel, actualSpeed);
	}

	// Damage sparks when wheelchair HP < 50%
	if (g_Wheelchairs[slot].health < g_Wheelchairs[slot].maxHealth * 0.50)
	{
		float interval = (g_Wheelchairs[slot].health < g_Wheelchairs[slot].maxHealth * 0.25) ? 0.55 : 1.4;
		if (now - g_Wheelchairs[slot].lastSparkTime >= interval)
		{
			g_Wheelchairs[slot].lastSparkTime = now;
			EmitWheelchairSpark(client, vehEnt);
		}
	}

	if (now - g_Wheelchairs[slot].lastHudUpdate >= 0.15)
	{
		g_Wheelchairs[slot].lastHudUpdate = now;
		ShowWheelchairHud(client, slot, actualSpeed, boosting);
	}

	if (now >= g_fNextCamQueryTime[client])
	{
		g_fNextCamQueryTime[client] = now + 0.4;
		QueryClientConVar(client, "c_thirdpersonshoulder", OnQueryThirdPersonShoulder);
	}
}

void SyncWheelchairVisual(int slot, int client, float steerDir, float vLat)
{
	int ent = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent))
		return;

	float pos[3];
	GetClientAbsOrigin(client, pos);

	float rad = DegToRad(g_Wheelchairs[slot].yaw);
	float fwdX = Cosine(rad);
	float fwdY = Sine(rad);

	float visPos[3];
	visPos[0] = pos[0] + fwdX * g_cvFwdOffset.FloatValue;
	visPos[1] = pos[1] + fwdY * g_cvFwdOffset.FloatValue;
	visPos[2] = pos[2] + g_cvZOffset.FloatValue;

	// Sample ground slope slightly ahead/behind to pitch on ramps
	float now = GetGameTime();
	if (!(GetEntityFlags(client) & FL_ONGROUND)) g_Wheelchairs[slot].slope = 0.0;
	else if (now >= g_Wheelchairs[slot].nextSlopeCheck)
	{
		g_Wheelchairs[slot].nextSlopeCheck = now + 0.08;
		g_Wheelchairs[slot].slope = 0.0;
		float frontZ = SampleGroundHeight(pos[0] + fwdX * 16.0, pos[1] + fwdY * 16.0, pos[2] + 20.0, client);
		float backZ = SampleGroundHeight(pos[0] - fwdX * 16.0, pos[1] - fwdY * 16.0, pos[2] + 20.0, client);
		if (FloatAbs(frontZ - backZ) < 28.0)
		{
			g_Wheelchairs[slot].slope = RadToDeg(ArcTangent2(backZ - frontZ, 32.0));
		}
	}
	float targetRoll = ClampFloat((-steerDir * 5.0) + (vLat * 0.03), -12.0, 12.0);

	g_Wheelchairs[slot].pitch = g_Wheelchairs[slot].pitch * 0.7 + g_Wheelchairs[slot].slope * 0.3;
	g_Wheelchairs[slot].roll = g_Wheelchairs[slot].roll * 0.75 + targetRoll * 0.25;

	float visAng[3];
	visAng[0] = g_Wheelchairs[slot].pitch;
	visAng[1] = NormalizeAngle(g_Wheelchairs[slot].yaw + g_cvModelYawOffset.FloatValue);
	visAng[2] = g_Wheelchairs[slot].roll;

	TeleportEntity(ent, visPos, visAng, NULL_VECTOR);

	int dummy = EntRefToEntIndex(g_Wheelchairs[slot].dummyRef);
	if (dummy != INVALID_ENT_REFERENCE && IsValidEntity(dummy))
	{
		float dummyPos[3];
		dummyPos[0] = pos[0] + fwdX * g_cvSeatFwdOffset.FloatValue;
		dummyPos[1] = pos[1] + fwdY * g_cvSeatFwdOffset.FloatValue;
		dummyPos[2] = pos[2] + g_cvSeatZOffset.FloatValue;

		float dummyAng[3];
		dummyAng[0] = g_Wheelchairs[slot].pitch;
		dummyAng[1] = NormalizeAngle(g_Wheelchairs[slot].yaw + g_cvSeatYawOffset.FloatValue);
		dummyAng[2] = g_Wheelchairs[slot].roll;

		TeleportEntity(dummy, dummyPos, dummyAng, NULL_VECTOR);
	}
	else if (g_bRiderHidden[client])
	{
		RestoreRiderVisibility(client);
	}
}

void GetSeatSequenceName(int poseMode, char[] buffer, int maxlen)
{
	switch (poseMode)
	{
		case 1: strcopy(buffer, maxlen, "Idle_Incap_Pistol");
		case 2: strcopy(buffer, maxlen, "Idle_Incap");
		case 3: strcopy(buffer, maxlen, "Idle_Rescue_01c");
		case 4: strcopy(buffer, maxlen, "Idle_Crouching_Rifle");
		default: buffer[0] = '\0';
	}
}

void CreateRiderDummy(int slot, int client)
{
	KillRiderDummy(slot);

	if (client <= 0 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client))
	{
		RestoreRiderVisibility(client);
		return;
	}

	int poseMode = RiderPose(client);
	if (poseMode <= 0)
	{
		RestoreRiderVisibility(client);
		return;
	}

	char seqName[64];
	GetSeatSequenceName(poseMode, seqName, sizeof(seqName));
	if (seqName[0] == '\0')
	{
		RestoreRiderVisibility(client);
		return;
	}

	char model[PLATFORM_MAX_PATH];
	GetClientModel(client, model, sizeof(model));
	if (model[0] == '\0')
	{
		RestoreRiderVisibility(client);
		return;
	}

	int dummy = CreateEntityByName("prop_dynamic_override");
	if (dummy == -1)
	{
		RestoreRiderVisibility(client);
		return;
	}

	float pos[3];
	GetClientAbsOrigin(client, pos);
	float rad = DegToRad(g_Wheelchairs[slot].yaw);
	float fwdX = Cosine(rad);
	float fwdY = Sine(rad);

	float dummyPos[3];
	dummyPos[0] = pos[0] + fwdX * g_cvSeatFwdOffset.FloatValue;
	dummyPos[1] = pos[1] + fwdY * g_cvSeatFwdOffset.FloatValue;
	dummyPos[2] = pos[2] + g_cvSeatZOffset.FloatValue;

	float dummyAng[3];
	dummyAng[0] = 0.0;
	dummyAng[1] = NormalizeAngle(g_Wheelchairs[slot].yaw + g_cvSeatYawOffset.FloatValue);
	dummyAng[2] = 0.0;

	DispatchKeyValue(dummy, "model", model);
	DispatchKeyValue(dummy, "solid", "0");
	DispatchKeyValue(dummy, "DefaultAnim", seqName);
	DispatchKeyValue(dummy, "StartDisabled", "0");
	DispatchKeyValue(dummy, "HoldAnimation", "0");
	DispatchKeyValue(dummy, "RandomAnimation", "0");
	DispatchKeyValueVector(dummy, "origin", dummyPos);
	DispatchKeyValueVector(dummy, "angles", dummyAng);
	DispatchSpawn(dummy);
	ActivateEntity(dummy);

	if (!IsValidEntity(dummy) || (HasEntProp(dummy, Prop_Send, "m_nModelIndex") && GetEntProp(dummy, Prop_Send, "m_nModelIndex") <= 0))
	{
		if (IsValidEntity(dummy))
		{
			RemoveEntity(dummy);
		}
		RestoreRiderVisibility(client);
		return;
	}

	SetEntityRenderMode(dummy, RENDER_NORMAL);
	SetEntityRenderColor(dummy, 255, 255, 255, 255);
	if (HasEntProp(dummy, Prop_Send, "m_fEffects"))
	{
		int effects = GetEntProp(dummy, Prop_Send, "m_fEffects");
		if (effects & 0x020)
		{
			SetEntProp(dummy, Prop_Send, "m_fEffects", effects & ~0x020);
		}
	}

	SetEntProp(dummy, Prop_Send, "m_nSolidType", 0);
	SetEntProp(dummy, Prop_Send, "m_CollisionGroup", 2);

	AcceptEntityInput(dummy, "Enable");
	SetVariantString(seqName);
	AcceptEntityInput(dummy, "SetAnimation");
	SetVariantString(seqName);
	AcceptEntityInput(dummy, "SetDefaultAnimation");

	SDKHook(dummy, SDKHook_SetTransmit, OnRiderDummyTransmit);
	g_Wheelchairs[slot].dummyRef = EntIndexToEntRef(dummy);

	// Hide rider world model from teammates while keeping first-person viewmodel/weapon visible
	if (!g_bRiderHidden[client]) g_OriginalRender[client] = GetEntityRenderMode(client);
	SetEntityRenderMode(client, RENDER_NONE);
	g_bRiderHidden[client] = true;
}

void KillRiderDummy(int slot)
{
	if (slot < 0 || slot >= MAX_WHEELCHAIRS)
		return;

	int dummy = EntRefToEntIndex(g_Wheelchairs[slot].dummyRef);
	if (dummy != INVALID_ENT_REFERENCE && IsValidEntity(dummy))
	{
		RemoveEntity(dummy);
	}
	g_Wheelchairs[slot].dummyRef = INVALID_ENT_REFERENCE;
}

void RestoreRiderVisibility(int client)
{
	if (client <= 0 || client > MaxClients || !g_bRiderHidden[client])
		return;

	if (IsClientInGame(client))
	{
		if (GetEntityRenderMode(client) == RENDER_NONE)
			SetEntityRenderMode(client, g_OriginalRender[client]);
	}
	g_bRiderHidden[client] = false;
}

public void OnQueryThirdPersonShoulder(QueryCookie cookie, int client, ConVarQueryResult result, const char[] cvarName, const char[] cvarValue)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client))
		return;

	if (result == ConVarQuery_Okay)
	{
		g_bClientThirdPersonShoulder[client] = (StringToInt(cvarValue) != 0);
	}
}

bool IsClientInThirdPerson(int client)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client))
		return false;

	if (g_bClientThirdPersonShoulder[client])
		return true;

	if (HasEntProp(client, Prop_Send, "m_TimeForceExternalView") && GetEntPropFloat(client, Prop_Send, "m_TimeForceExternalView") > GetGameTime())
		return true;

	return false;
}

public Action OnRiderDummyTransmit(int entity, int client)
{
	int ref = EntIndexToEntRef(entity);
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && g_Wheelchairs[i].dummyRef == ref)
		{
			int driver = g_Wheelchairs[i].driver;
			if (client == driver)
			{
				if (g_cvSeatSelfVisible.BoolValue || IsClientInThirdPerson(driver))
					return Plugin_Continue;
				return Plugin_Handled;
			}

			if (client > 0 && client <= MaxClients && IsClientInGame(client) && !IsPlayerAlive(client))
			{
				if (HasEntProp(client, Prop_Send, "m_iObserverMode") && GetEntProp(client, Prop_Send, "m_iObserverMode") == 4)
				{
					if (HasEntProp(client, Prop_Send, "m_hObserverTarget") && GetEntPropEnt(client, Prop_Send, "m_hObserverTarget") == driver)
						return Plugin_Handled;
				}
			}

			return Plugin_Continue;
		}
	}
	return Plugin_Continue;
}

// -----------------------------------------------------------------------------
// Camera, Horn, Headlights, Motor Sound, HUD
// -----------------------------------------------------------------------------

void ForceFirstPersonView(int client)
{
	if (!HasEntProp(client, Prop_Send, "m_TimeForceExternalView"))
		return;

	if (GetEntPropFloat(client, Prop_Send, "m_TimeForceExternalView") > 0.0)
	{
		SetEntPropFloat(client, Prop_Send, "m_TimeForceExternalView", 0.0);
	}
}

void SetClientMoveScale(int client, float scale)
{
	if (client <= 0 || client > MaxClients || !IsClientInGame(client))
		return;

	if (HasEntProp(client, Prop_Send, "m_flLaggedMovementValue"))
	{
		float current = GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue");
		if (!g_bModifiedMoveScale[client] || FloatAbs(current - g_fAppliedScale[client]) > 0.0001)
			g_fOriginalScale[client] = current;
		g_fAppliedScale[client] = ClampFloat(scale, 0.5, 3.5);
		SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fAppliedScale[client]);
		g_bModifiedMoveScale[client] = true;
	}
}

void RestoreClientMoveScale(int client)
{
	if (client <= 0 || client > MaxClients || !g_bModifiedMoveScale[client])
		return;

	if (IsClientInGame(client) && HasEntProp(client, Prop_Send, "m_flLaggedMovementValue"))
	{
		if (FloatAbs(GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue") - g_fAppliedScale[client]) <= 0.0001)
			SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fOriginalScale[client]);
	}
	g_bModifiedMoveScale[client] = false;
}

void TriggerHorn(int client, int slot)
{
	float now = GetGameTime();
	if (now - g_fLastHornTime[client] < 0.75)
		return;
	g_fLastHornTime[client] = now;

	int vehEnt = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	int soundEnt = (vehEnt != INVALID_ENT_REFERENCE && IsValidEntity(vehEnt)) ? vehEnt : client;

	if (g_cvHornType.IntValue == 1)
	{
		EmitSoundToAll(SOUND_HORN_LOUD, soundEnt, SNDCHAN_AUTO, SNDLEVEL_GUNFIRE, SND_NOFLAGS, 0.75);
	}
	else
	{
		EmitSoundToAll(SOUND_HORN_BELL, soundEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.85, 115);
	}
}

void ToggleHeadlight(int slot)
{
	g_Wheelchairs[slot].headlightOn = !g_Wheelchairs[slot].headlightOn;
	int vehEnt = EntRefToEntIndex(g_Wheelchairs[slot].entRef);
	if (vehEnt != INVALID_ENT_REFERENCE && IsValidEntity(vehEnt))
	{
		EmitSoundToAll(SOUND_LIGHT, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.65);
	}

	if (g_Wheelchairs[slot].headlightOn)
	{
		CreateHeadlights(slot);
		UpdateHeadlights(slot);
	}
	else
	{
		KillHeadlights(slot);
	}
}

void CreateHeadlights(int slot)
{
	KillHeadlights(slot);

	int light = CreateEntityByName("light_dynamic");
	if (light != -1)
	{
		DispatchKeyValue(light, "_light", "255 245 215 255");
		DispatchKeyValue(light, "brightness", "3");
		DispatchKeyValueFloat(light, "distance", 460.0);
		DispatchKeyValueFloat(light, "spotlight_radius", 160.0);
		DispatchKeyValue(light, "_inner_cone", "28");
		DispatchKeyValue(light, "_cone", "58");
		DispatchSpawn(light);
		AcceptEntityInput(light, "TurnOn");
		g_Wheelchairs[slot].lightRef = EntIndexToEntRef(light);
	}

	int spot = CreateEntityByName("point_spotlight");
	if (spot != -1)
	{
		DispatchKeyValue(spot, "rendercolor", "255 245 215");
		DispatchKeyValue(spot, "spotlightlength", "340");
		DispatchKeyValue(spot, "spotlightwidth", "38");
		DispatchKeyValue(spot, "spawnflags", "3");
		DispatchSpawn(spot);
		AcceptEntityInput(spot, "LightOn");
		g_Wheelchairs[slot].spotRef = EntIndexToEntRef(spot);
	}

	g_Wheelchairs[slot].flareLRef = CreateHeadlightSprite();
	g_Wheelchairs[slot].flareRRef = CreateHeadlightSprite();
}

int CreateHeadlightSprite()
{
	int sprite = CreateEntityByName("env_sprite");
	if (sprite == -1)
		return INVALID_ENT_REFERENCE;

	DispatchKeyValue(sprite, "model", SPRITE_GLOW);
	DispatchKeyValue(sprite, "rendercolor", "255 245 200");
	DispatchKeyValue(sprite, "renderamt", "200");
	DispatchKeyValue(sprite, "rendermode", "9");
	DispatchKeyValue(sprite, "scale", "0.22");
	DispatchSpawn(sprite);
	return EntIndexToEntRef(sprite);
}

void UpdateHeadlights(int slot)
{
	int driver = g_Wheelchairs[slot].driver;
	if (driver <= 0 || driver > MaxClients || !IsClientInGame(driver))
		return;

	float pos[3];
	GetClientAbsOrigin(driver, pos);

	float rad = DegToRad(g_Wheelchairs[slot].yaw);
	float fwdX = Cosine(rad);
	float fwdY = Sine(rad);
	float rightX = fwdY;
	float rightY = -fwdX;

	float frontPos[3];
	frontPos[0] = pos[0] + fwdX * 20.0;
	frontPos[1] = pos[1] + fwdY * 20.0;
	frontPos[2] = pos[2] + 24.0;

	float ang[3];
	ang[0] = 8.0;
	ang[1] = g_Wheelchairs[slot].yaw;
	ang[2] = 0.0;

	int light = EntRefToEntIndex(g_Wheelchairs[slot].lightRef);
	if (light != INVALID_ENT_REFERENCE && IsValidEntity(light))
	{
		TeleportEntity(light, frontPos, ang, NULL_VECTOR);
	}

	int spot = EntRefToEntIndex(g_Wheelchairs[slot].spotRef);
	if (spot != INVALID_ENT_REFERENCE && IsValidEntity(spot))
	{
		TeleportEntity(spot, frontPos, ang, NULL_VECTOR);
	}

	float flarePos[3];
	flarePos[2] = pos[2] + 22.0;

	int flareL = EntRefToEntIndex(g_Wheelchairs[slot].flareLRef);
	if (flareL != INVALID_ENT_REFERENCE && IsValidEntity(flareL))
	{
		flarePos[0] = pos[0] + fwdX * 18.0 - rightX * 8.0;
		flarePos[1] = pos[1] + fwdY * 18.0 - rightY * 8.0;
		TeleportEntity(flareL, flarePos, NULL_VECTOR, NULL_VECTOR);
	}

	int flareR = EntRefToEntIndex(g_Wheelchairs[slot].flareRRef);
	if (flareR != INVALID_ENT_REFERENCE && IsValidEntity(flareR))
	{
		flarePos[0] = pos[0] + fwdX * 18.0 + rightX * 8.0;
		flarePos[1] = pos[1] + fwdY * 18.0 + rightY * 8.0;
		TeleportEntity(flareR, flarePos, NULL_VECTOR, NULL_VECTOR);
	}
}

void KillHeadlights(int slot)
{
	int light = EntRefToEntIndex(g_Wheelchairs[slot].lightRef);
	if (light != INVALID_ENT_REFERENCE && IsValidEntity(light))
	{
		AcceptEntityInput(light, "TurnOff");
		RemoveEntity(light);
	}
	g_Wheelchairs[slot].lightRef = INVALID_ENT_REFERENCE;

	// Always turn off point_spotlight before removing so spotlight_end never leaks
	int spot = EntRefToEntIndex(g_Wheelchairs[slot].spotRef);
	if (spot != INVALID_ENT_REFERENCE && IsValidEntity(spot))
	{
		AcceptEntityInput(spot, "LightOff");
		RemoveEntity(spot);
	}
	g_Wheelchairs[slot].spotRef = INVALID_ENT_REFERENCE;

	int flareL = EntRefToEntIndex(g_Wheelchairs[slot].flareLRef);
	if (flareL != INVALID_ENT_REFERENCE && IsValidEntity(flareL))
	{
		RemoveEntity(flareL);
	}
	g_Wheelchairs[slot].flareLRef = INVALID_ENT_REFERENCE;

	int flareR = EntRefToEntIndex(g_Wheelchairs[slot].flareRRef);
	if (flareR != INVALID_ENT_REFERENCE && IsValidEntity(flareR))
	{
		RemoveEntity(flareR);
	}
	g_Wheelchairs[slot].flareRRef = INVALID_ENT_REFERENCE;
}

void StartMotorSound(int slot, int ent)
{
	if (ent <= 0 || !IsValidEntity(ent))
		return;

	EmitSoundToAll(SOUND_MOTOR, ent, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.16, 78);
	g_Wheelchairs[slot].motorSoundPlaying = true;
}

void UpdateMotorSound(int slot, int ent, float speed, bool boosting)
{
	if (!g_Wheelchairs[slot].motorSoundPlaying || ent <= 0 || !IsValidEntity(ent))
		return;

	float ratio = ClampFloat(speed / g_cvBoostSpeed.FloatValue, 0.0, 1.0);
	float vol = 0.14 + ratio * 0.28 + (boosting ? 0.06 : 0.0);
	int pitch = RoundToNearest(76.0 + ratio * 68.0 + (boosting ? 14.0 : 0.0));
	if (pitch > 165) pitch = 165;

	EmitSoundToAll(SOUND_MOTOR, ent, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_CHANGEVOL | SND_CHANGEPITCH, vol, pitch);
}

void StopMotorSound(int slot, int ent, int client)
{
	if (ent != INVALID_ENT_REFERENCE && ent > 0 && IsValidEntity(ent))
	{
		StopSound(ent, SNDCHAN_AUTO, SOUND_MOTOR);
	}
	if (client > 0 && client <= MaxClients && IsClientInGame(client))
	{
		StopSound(client, SNDCHAN_AUTO, SOUND_MOTOR);
	}
	g_Wheelchairs[slot].motorSoundPlaying = false;
}

void EmitWheelchairSpark(int client, int vehEnt)
{
	float pos[3];
	GetClientAbsOrigin(client, pos);
	pos[2] += 18.0;

	float dir[3] = { 0.0, 0.0, 1.0 };
	TE_SetupSparks(pos, dir, 12, 1);
	TE_SendToAll();
	EmitSoundToAll(SOUND_SPARK, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.35);
}

void ShowWheelchairHud(int client, int slot, float speed, bool boosting)
{
	int kmh = RoundToNearest(speed * 0.11);
	int nitroPct = RoundToNearest(g_Wheelchairs[slot].nitro);
	int hpPct = RoundToNearest((g_Wheelchairs[slot].health / g_Wheelchairs[slot].maxHealth) * 100.0);
	if (hpPct < 0) hpPct = 0;

	char nitroBar[16];
	int filled = nitroPct / 20;
	for (int i = 0; i < 5; i++)
	{
		nitroBar[i] = (i < filled) ? '#' : '-';
	}
	nitroBar[5] = '\0';

	PrintHintText(client, "[电动轮椅] 速度:%d km/h%s | 氮气:[%s] %d%% | 耐久:%d%% | 车灯:%s",
		kmh,
		boosting ? " [冲刺]" : "",
		nitroBar,
		nitroPct,
		hpPct,
		g_Wheelchairs[slot].headlightOn ? "开" : "关");
}

// -----------------------------------------------------------------------------
// Ramming & Durability / Damage Hooks
// -----------------------------------------------------------------------------

void CacheRamCandidates()
{
	int tick = GetGameTickCount();
	if (tick == g_iCandidateTick) return;
	g_iCandidateTick = tick;
	g_iCandidateCount = 0;
	int ent = -1;
	while ((ent = FindEntityByClassname(ent, "infected")) != -1 && g_iCandidateCount < sizeof(g_iCandidateRefs))
		g_iCandidateRefs[g_iCandidateCount++] = EntIndexToEntRef(ent);
	g_iWitchStart = g_iCandidateCount;
	ent = -1;
	while ((ent = FindEntityByClassname(ent, "witch")) != -1 && g_iCandidateCount < sizeof(g_iCandidateRefs))
		g_iCandidateRefs[g_iCandidateCount++] = EntIndexToEntRef(ent);
}

void CheckRamming(int slot, int client, int vehEnt, const float vel[3], float speed)
{
	float now = GetGameTime();
	float driverOrigin[3];
	GetClientAbsOrigin(client, driverOrigin);

	float invSpeed = 1.0 / speed;
	float dirX = vel[0] * invSpeed;
	float dirY = vel[1] * invSpeed;

	float bumperPos[3];
	bumperPos[0] = driverOrigin[0] + dirX * 28.0;
	bumperPos[1] = driverOrigin[1] + dirY * 28.0;
	bumperPos[2] = driverOrigin[2] + 24.0;

	float speedRatio = ClampFloat(speed / g_cvMaxSpeed.FloatValue, 0.4, 1.6);

	// 1. Special Infected clients
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i) || GetClientTeam(i) != 3 || !IsPlayerAlive(i) || IsClientGhost(i))
			continue;

		if (now < g_fEntityRamCooldown[i])
			continue;

		float targetPos[3];
		GetClientAbsOrigin(i, targetPos);
		targetPos[2] += 28.0;

		if (GetVectorDistance(bumperPos, targetPos) <= 52.0)
		{
			g_fEntityRamCooldown[i] = now + 0.45;
			bool isTank = IsClientTank(i);
			float dmg = g_cvRamDmgSI.FloatValue * speedRatio * (isTank ? 0.45 : 1.0);

			float pushVel[3];
			pushVel[0] = dirX * (isTank ? 240.0 : 440.0);
			pushVel[1] = dirY * (isTank ? 240.0 : 440.0);
			pushVel[2] = isTank ? 120.0 : 230.0;

			if (dmg > 0.0)
			{
				SDKHooks_TakeDamage(i, vehEnt, client, dmg, DMG_CLUB | DMG_VEHICLE, -1, pushVel, targetPos);
			}

			TeleportEntity(i, NULL_VECTOR, NULL_VECTOR, pushVel);
			if (!isTank && GetFeatureStatus(FeatureType_Native, "L4D_StaggerPlayer") == FeatureStatus_Available)
			{
				L4D_StaggerPlayer(i, client, driverOrigin);
			}

			EmitRamImpact(targetPos, vehEnt);
			DamageWheelchairInternal(slot, isTank ? 18.0 : 8.0, false);

			// Realistic impact slowdown on heavy targets
			g_Wheelchairs[slot].moveScale *= (isTank ? 0.65 : 0.85);
			if (g_Wheelchairs[slot].moveScale < 1.0)
				g_Wheelchairs[slot].moveScale = 1.0;
		}
	}

	// 2. Common Infected & Witches
	CacheRamCandidates();
	RamNonClientClass(slot, client, vehEnt, bumperPos, dirX, dirY, speedRatio, false, now);
	RamNonClientClass(slot, client, vehEnt, bumperPos, dirX, dirY, speedRatio, true, now);
}

void RamNonClientClass(int slot, int client, int vehEnt, const float bumperPos[3], float dirX, float dirY, float speedRatio, bool isWitch, float now)
{
	int end = isWitch ? g_iCandidateCount : g_iWitchStart;
	for (int i = isWitch ? g_iWitchStart : 0; i < end; i++)
	{
		int ent = EntRefToEntIndex(g_iCandidateRefs[i]);
		if (ent <= MaxClients || ent >= sizeof(g_fEntityRamCooldown) || !IsValidEntity(ent))
			continue;

		if (now < g_fEntityRamCooldown[ent] || GetEntProp(ent, Prop_Data, "m_iHealth") <= 0)
			continue;

		float targetPos[3];
		GetEntPropVector(ent, Prop_Send, "m_vecOrigin", targetPos);
		targetPos[2] += 28.0;

		if (GetVectorDistance(bumperPos, targetPos) <= 48.0)
		{
			g_fEntityRamCooldown[ent] = now + 0.45;
			float baseDmg = isWitch ? (g_cvRamDmgSI.FloatValue * 0.7) : g_cvRamDmgCI.FloatValue;
			float dmg = baseDmg * speedRatio;

			float launch[3];
			launch[0] = dirX * 620.0;
			launch[1] = dirY * 620.0;
			launch[2] = 280.0;

			if (dmg > 0.0)
			{
				SDKHooks_TakeDamage(ent, vehEnt, client, dmg, DMG_CLUB | DMG_VEHICLE, -1, launch, targetPos);
			}
			EmitRamImpact(targetPos, vehEnt);

			if (isWitch)
			{
				DamageWheelchairInternal(slot, 12.0, false);
				g_Wheelchairs[slot].moveScale *= 0.75;
				if (g_Wheelchairs[slot].moveScale < 1.0)
					g_Wheelchairs[slot].moveScale = 1.0;
			}
		}
	}
}

void EmitRamImpact(const float pos[3], int vehEnt)
{
	char snd[64];
	Format(snd, sizeof(snd), "physics/flesh/flesh_squishy_impact_hard%d.wav", GetRandomInt(1, 4));
	EmitSoundToAll(snd, vehEnt, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.75);

	float ang[3] = { 0.0, 0.0, 0.0 };
	ShowParticle(pos, ang, PARTICLE_BLOOD, 0.6);
}

public Action OnWheelchairTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3])
{
	int slot = FindSlotByEnt(victim);
	if (slot < 0)
		return Plugin_Continue;

	// Ignore damage if already ridden (handled via OnClientTakeDamage)
	if (g_Wheelchairs[slot].driver != 0)
		return Plugin_Handled;

	if (!g_cvFriendlyFire.BoolValue && attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker) && GetClientTeam(attacker) == 2)
		return Plugin_Handled;

	EmitSoundToAll(SOUND_METAL_HIT, victim, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.55);
	DamageWheelchairInternal(slot, damage, true);
	return Plugin_Handled;
}

public Action OnClientTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3])
{
	if (victim <= 0 || victim > MaxClients)
		return Plugin_Continue;

	int slot = g_iClientVeh[victim];
	if (slot < 0 || !g_Wheelchairs[slot].active)
		return Plugin_Continue;

	if (damage <= 0.0 || (damagetype & DMG_FALL) != 0)
		return Plugin_Continue;

	// Only absorb infected / common / world melee hits; ignore survivor FF
	if (attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker) && GetClientTeam(attacker) == 2)
		return Plugin_Continue;

	float absorbRatio = g_cvRiderAbsorb.FloatValue;
	if (absorbRatio <= 0.0)
		return Plugin_Continue;

	float absorbed = damage * absorbRatio;
	damage -= absorbed;
	DamageWheelchairInternal(slot, absorbed, true);
	return Plugin_Changed;
}

void DamageWheelchairInternal(int slot, float dmg, bool allowExplode)
{
	if (slot < 0 || slot >= MAX_WHEELCHAIRS || !g_Wheelchairs[slot].active || dmg <= 0.0)
		return;

	g_Wheelchairs[slot].health -= dmg;
	if (g_Wheelchairs[slot].health <= 0.0)
	{
		g_Wheelchairs[slot].health = 0.0;
		if (allowExplode)
		{
			int driver = g_Wheelchairs[slot].driver;
			if (driver > 0 && driver <= MaxClients && IsClientInGame(driver))
			{
				PrintToChat(driver, "\x04[电动轮椅]\x01 \x02轮椅电池过载报废！\x01");
			}
			DestroyWheelchair(slot, true);
		}
		else
		{
			g_Wheelchairs[slot].health = 1.0;
		}
		return;
	}

	if (g_Wheelchairs[slot].driver == 0)
	{
		UpdateWheelchairGlow(slot, true);
	}
}

// -----------------------------------------------------------------------------
// Trace, Particle & Math Helpers
// -----------------------------------------------------------------------------

int FindSlotByEnt(int ent)
{
	if (ent <= MaxClients)
		return -1;

	int ref = EntIndexToEntRef(ent);
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && g_Wheelchairs[i].entRef == ref)
			return i;
	}
	return -1;
}

int FindAimedWheelchair(int client, float maxDist)
{
	float eyePos[3], eyeAng[3], eyeDir[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, eyeDir, NULL_VECTOR, NULL_VECTOR);

	int bestSlot = -1;
	float bestScore = 0.0;

	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (!g_Wheelchairs[i].active || g_Wheelchairs[i].driver != 0)
			continue;

		int ent = EntRefToEntIndex(g_Wheelchairs[i].entRef);
		if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent))
			continue;

		float pos[3];
		GetEntPropVector(ent, Prop_Send, "m_vecOrigin", pos);
		pos[2] += 18.0;

		float dist = GetVectorDistance(eyePos, pos);
		if (dist > maxDist)
			continue;

		float toChair[3];
		SubtractVectors(pos, eyePos, toChair);
		NormalizeVector(toChair, toChair);
		float dot = GetVectorDotProduct(eyeDir, toChair);
		if (dot < 0.80)
			continue;

		// Prefer closer & better-aligned wheelchair
		float score = dot * 100.0 - dist * 0.25;
		if (bestSlot < 0 || score > bestScore)
		{
			Handle tr = TR_TraceRayFilterEx(eyePos, pos, MASK_SOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, client);
			bool clear = !TR_DidHit(tr) || TR_GetEntityIndex(tr) == ent;
			delete tr;
			if (clear)
			{
				bestSlot = i;
				bestScore = score;
			}
		}
	}

	return bestSlot;
}

int CountActiveWheelchairs()
{
	int count = 0;
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active)
			count++;
	}
	return count;
}

int CountPlayerWheelchairs(int userId)
{
	int count = 0;
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (g_Wheelchairs[i].active && g_Wheelchairs[i].ownerUserId == userId)
			count++;
	}
	return count;
}

bool FindSafeGroundSpot(const float probe[3], float outPos[3], int ignoreClient)
{
	if (!DropPointToGround(probe, outPos, ignoreClient))
		return false;

	return !IsHullBlocked(outPos);
}

bool DropPointToGround(const float probe[3], float outPos[3], int ignoreClient)
{
	float endPos[3];
	endPos[0] = probe[0];
	endPos[1] = probe[1];
	endPos[2] = probe[2] - 256.0;

	Handle tr = TR_TraceRayFilterEx(probe, endPos, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, ignoreClient);
	bool hit = TR_DidHit(tr);
	if (hit)
	{
		TR_GetEndPosition(outPos, tr);
	}
	delete tr;
	return hit;
}

float SampleGroundHeight(float x, float y, float startZ, int ignoreClient)
{
	float start[3], end[3], out[3];
	start[0] = x;
	start[1] = y;
	start[2] = startZ;
	end[0] = x;
	end[1] = y;
	end[2] = startZ - 64.0;

	Handle tr = TR_TraceRayFilterEx(start, end, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_IgnorePlayerAndChairs, ignoreClient);
	if (TR_DidHit(tr))
	{
		TR_GetEndPosition(out, tr);
		delete tr;
		return out[2];
	}
	delete tr;
	return startZ - 20.0;
}

bool IsHullBlocked(const float groundPos[3])
{
	float start[3];
	start[0] = groundPos[0];
	start[1] = groundPos[1];
	start[2] = groundPos[2] + 4.0;

	float mins[3] = { -16.0, -16.0, 0.0 };
	float maxs[3] = { 16.0, 16.0, 42.0 };

	Handle tr = TR_TraceHullEx(start, start, mins, maxs, MASK_PLAYERSOLID);
	bool blocked = TR_DidHit(tr);
	delete tr;
	return blocked;
}

bool IsFarFromOtherWheelchairs(const float pos[3], float minDist)
{
	for (int i = 0; i < MAX_WHEELCHAIRS; i++)
	{
		if (!g_Wheelchairs[i].active)
			continue;

		int ent = EntRefToEntIndex(g_Wheelchairs[i].entRef);
		if (ent == INVALID_ENT_REFERENCE || !IsValidEntity(ent))
			continue;

		float other[3];
		GetEntPropVector(ent, Prop_Send, "m_vecOrigin", other);
		if (GetVectorDistance(pos, other) < minDist)
			return false;
	}
	return true;
}

public bool TraceFilter_IgnorePlayerAndChairs(int entity, int contentsMask, any ignoreClient)
{
	if (entity == ignoreClient)
		return false;

	if (entity > 0 && entity <= MaxClients)
		return false;

	if (FindSlotByEnt(entity) >= 0)
		return false;

	return true;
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

void ShowParticle(const float pos[3], const float ang[3], const char[] particlename, float duration)
{
	int particle = CreateEntityByName("info_particle_system");
	if (particle != -1)
	{
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		TeleportEntity(particle, pos, ang, NULL_VECTOR);
		AcceptEntityInput(particle, "Start");
		CreateTimer(duration, Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
	}
}

public Action Timer_DeleteParticle(Handle timer, int ref)
{
	int ent = EntRefToEntIndex(ref);
	if (ent != INVALID_ENT_REFERENCE && IsValidEntity(ent))
	{
		RemoveEntity(ent);
	}
	return Plugin_Stop;
}

bool IsPlayerIncapacitated(int client)
{
	if (HasEntProp(client, Prop_Send, "m_isIncapacitated") && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
		return true;
	if (HasEntProp(client, Prop_Send, "m_isHangingFromLedge") && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0)
		return true;
	return false;
}

bool IsPlayerPinned(int client)
{
	if (HasEntProp(client, Prop_Send, "m_pounceAttacker") && GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0)
		return true;
	if (HasEntProp(client, Prop_Send, "m_tongueOwner") && GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0)
		return true;
	if (HasEntProp(client, Prop_Send, "m_jockeyAttacker") && GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0)
		return true;
	if (HasEntProp(client, Prop_Send, "m_carryAttacker") && GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0)
		return true;
	if (HasEntProp(client, Prop_Send, "m_pummelAttacker") && GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0)
		return true;
	return false;
}

bool IsClientGhost(int client)
{
	return (HasEntProp(client, Prop_Send, "m_isGhost") && GetEntProp(client, Prop_Send, "m_isGhost") != 0);
}

bool IsClientTank(int client)
{
	return (HasEntProp(client, Prop_Send, "m_zombieClass") && GetEntProp(client, Prop_Send, "m_zombieClass") == 8);
}

float NormalizeAngle(float ang)
{
	while (ang > 180.0) ang -= 360.0;
	while (ang < -180.0) ang += 360.0;
	return ang;
}

float ClampFloat(float val, float minVal, float maxVal)
{
	if (val < minVal) return minVal;
	if (val > maxVal) return maxVal;
	return val;
}
