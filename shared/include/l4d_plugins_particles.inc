native void L4D_PrecacheParticle(const char[] effectName);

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
	if (GetFeatureStatus(FeatureType_Native, "L4D_PrecacheParticle") == FeatureStatus_Available)
	{
		L4D_PrecacheParticle(particlename);
		return;
	}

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
