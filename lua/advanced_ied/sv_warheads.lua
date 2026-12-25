-- Боевые части. Параметры взяты с предметов Z-City: граната, клеймор, SLAM, РПГ, молотов.
local M = AdvIED.METER

local sounds = {"ied/ied_detonate_01.wav", "ied/ied_detonate_02.wav", "ied/ied_detonate_03.wav"}
local soundsFar = {"iedins/ied_detonate_dist_01.wav", "ied/ied_detonate_dist_02.wav", "ied/ied_detonate_dist_03.wav"}
local soundWater = "iedins/water/ied_water_detonate_01.wav"

local function attackerOf(ent)
	return IsValid(ent.owner) and ent.owner or ent
end

local function explosionSound(ent, pos)
	net.Start("projectileFarSound")
		net.WriteString(sounds[math.random(#sounds)])
		net.WriteString(soundsFar[math.random(#soundsFar)])
		net.WriteVector(pos)
		net.WriteEntity(ent)
		net.WriteBool(ent:WaterLevel() > 0)
		net.WriteString(soundWater)
	net.Broadcast()
end

local function explosionEffect(ent, pos, particle, waterScale)
	if ent:WaterLevel() == 0 then
		ParticleEffect(particle, pos, -vector_up:Angle())
	else
		local eff = EffectData()
		eff:SetOrigin(pos)
		eff:SetScale(waterScale)
		eff:SetNormal(vector_up)
		util.Effect("eff_jack_genericboom", eff)
	end
end

-- Ударная волна: урон, оглушение, отбрасывание, двери (по образцу оригинального IED)
local function blast(ent, pos, meters, damage)
	local radius = meters * M
	local stunRadius = radius * 1.5

	util.BlastDamage(ent, attackerOf(ent), pos, radius, damage)

	for _, target in ipairs(ents.FindInSphere(pos, stunRadius)) do
		if target ~= ent then
			local center = target:WorldSpaceCenter()
			local tr = hg.ExplosionTrace(pos, center, {ent})
			local visible = tr.Entity == target or not tr.Hit
			local dir = center - pos
			local len = dir:Length()
			dir:Normalize()

			local org = target.organism
			if org and IsValid(org.owner) and org.owner:IsPlayer() and (visible or tr.MatType == MAT_GLASS) then
				local frac = math.Clamp(1 - len / stunRadius, 0.1, 1)
				hg.ExplosionDisorientation(target, 5 * frac, 6 * frac)
				hg.RunZManipAnim(org.owner, "shieldexplosion")
			end

			if visible and len <= radius then
				local force = dir * math.Clamp(1 - len / radius, 0.5, 1) * 50000
				if target:IsPlayer() and target:Alive() then
					hg.AddForceRag(target, 0, force * 0.5, 0.5)
					hg.AddForceRag(target, 1, force * 0.5, 0.5)
					hg.LightStunPlayer(target)
				end
				local phys = target:GetPhysicsObject()
				if IsValid(phys) then phys:ApplyForceCenter(force) end
			end
		end
	end

	hgBlastDoors(ent, pos, damage / 100, meters / 6, false)
	hg.ExplosionEffect(pos, meters / 0.2, 80)
	hg.EmitAISound(pos, 512, 16, 1)
	util.ScreenShake(pos, 45, 225, 1.5, radius * 4)
	util.Decal("Scorch", pos, pos - ent.WarNormal * 30, ent)
end

-- Растягивает тяжёлую серию выстрелов на несколько тиков, затем удаляет IED.
-- Удаление с запасом: Z-City просчитывает пробитие в следующем кадре и обращается к IED.
local function runShots(ent, count, fire)
	local id, i = "AdvIED_Shots_" .. ent:EntIndex(), 0
	timer.Create(id, 0, 0, function()
		if not IsValid(ent) then timer.Remove(id) return end

		local started = SysTime()
		while i < count and SysTime() - started < 0.002 do
			i = i + 1
			fire(i)
		end

		if i >= count then
			timer.Remove(id)
			SafeRemoveEntityDelayed(ent, 1)
		end
	end)
end

local function shoot(ent, pos, dir, params)
	ent:FireLuaBullets({
		Src = pos,
		Dir = dir,
		Spread = vector_origin,
		Damage = params.damage,
		Force = params.force,
		Penetration = params.penetration,
		Diameter = params.diameter,
		Distance = params.distance,
		AmmoType = params.ammo,
		noricochet = params.noricochet,
		Attacker = attackerOf(ent),
		Inflictor = ent,
		IgnoreEntity = ent,
		DisableLagComp = true,
		Filter = {ent},
		Callback = hg.bulletHit,
	}, true)
end

local function shrapnelEffect(pos, scale)
	local eff = EffectData()
	eff:SetOrigin(pos)
	eff:SetScale(scale)
	util.Effect("eff_jack_hmcd_shrapnel", eff, true, true)
end

-- Отклонение на случайный угол в пределах заданных секторов (градусы)
local function deviate(ang, yaw, pitchDown, pitchUp)
	local dir = ang:Forward()
		+ ang:Right() * math.tan(math.rad(math.Rand(-yaw, yaw)))
		+ ang:Up() * math.tan(math.rad(math.Rand(-pitchDown, pitchUp)))
	dir:Normalize()
	return dir
end

local FRAGMENT = {damage = 40, force = 20, penetration = 8, diameter = 12, distance = 200 * M, ammo = "Metal Debris"}
local PELLET = {damage = 10, force = 2, diameter = 8, distance = 200 * M, ammo = "Metal Debris"}
local JET = {damage = 450, force = 100, penetration = 400, diameter = 14.5, distance = 10 * M, ammo = "14.5x114mm B32", noricochet = true}
local SLUG = {damage = 1200, force = 350, penetration = 180, diameter = 40, distance = 100 * M, ammo = "14.5x114mm B32", noricochet = true}
local SPLINTER = {damage = 90, force = 30, penetration = 20, diameter = 10, distance = 40 * M, ammo = "Metal Debris"}

local warheads = {}

warheads[AdvIED.WAR_FRAG] = function(ent, pos)
	explosionSound(ent, pos)
	explosionEffect(ent, pos, "pcf_jack_groundsplode_medium", 3)
	shrapnelEffect(pos, 1.2)
	blast(ent, pos, 7, 90)

	local normal = ent.WarNormal
	runShots(ent, 900, function(i)
		local dir = VectorRand()
		dir:Normalize()
		if dir:Dot(normal) < -0.05 then dir = dir - normal * 2 * dir:Dot(normal) end

		-- Полный расчёт пули нужен только для осколков, которые во что-то попали
		local tr = util.TraceLine({start = pos, endpos = pos + dir * FRAGMENT.distance, filter = ent, mask = MASK_SHOT})
		if tr.Hit and not tr.HitSky and not tr.HitWorld then
			shoot(ent, pos, dir, FRAGMENT)
		elseif tr.HitWorld and not tr.HitSky and i <= 60 then
			util.Decal("ExplosiveGunshot", tr.HitPos + tr.HitNormal, tr.HitPos - tr.HitNormal)
		end
	end)
end

warheads[AdvIED.WAR_DIRFRAG] = function(ent, pos, dir)
	explosionSound(ent, pos)
	explosionEffect(ent, pos, "pcf_jack_groundsplode_medium", 3)
	blast(ent, pos, 5, 50)

	local ang = dir:Angle()
	local down, up = 30, 30
	if ent.Config.forward then down, up = 2, 12 end -- стелющийся веер вместо конуса

	runShots(ent, 700, function(i)
		local shot = deviate(ang, 30, down, up)
		local tr = util.TraceLine({start = pos, endpos = pos + shot * PELLET.distance, filter = ent, mask = MASK_SHOT})
		if not tr.Hit or tr.HitSky then return end
		if tr.HitWorld and i > 100 then
			util.Decal("ExplosiveGunshot", tr.HitPos + tr.HitNormal, tr.HitPos - tr.HitNormal)
			return
		end
		PELLET.penetration = math.Clamp(700 / i, 5, 10) * 10
		shoot(ent, pos, shot, PELLET)
	end)
end

warheads[AdvIED.WAR_HEAT] = function(ent, pos, dir)
	explosionSound(ent, pos)
	explosionEffect(ent, pos, "pcf_jack_airsplode_small", 1.5)
	blast(ent, pos, 3, 70)

	local ang = dir:Angle()
	runShots(ent, 25, function()
		shoot(ent, pos, deviate(ang, 0.7, 0.7, 0.7), JET)
	end)
end

warheads[AdvIED.WAR_EFP] = function(ent, pos, dir)
	explosionSound(ent, pos)
	explosionEffect(ent, pos, "pcf_jack_airsplode_small", 1.5)
	blast(ent, pos, 3, 50)

	local ang = dir:Angle()
	runShots(ent, 13, function(i)
		if i == 1 then
			shoot(ent, pos, dir, SLUG)
		else
			shoot(ent, pos, deviate(ang, 4, 4, 4), SPLINTER)
		end
	end)
end

warheads[AdvIED.WAR_FIRE] = function(ent, pos)
	if ent:WaterLevel() > 0 then
		explosionSound(ent, pos)
		explosionEffect(ent, pos, "", 1.5)
		blast(ent, pos, 3, 30)
		SafeRemoveEntityDelayed(ent, 1)
		return
	end

	net.Start("hg_booom") -- звук и огненный эффект взрыва бочки
		net.WriteVector(pos)
		net.WriteString("Fire")
	net.Broadcast()
	sound.Play("snd_jack_firebomb.wav", pos, 80, 100)
	blast(ent, pos, 3, 30)

	local owner, normal = attackerOf(ent), ent.WarNormal

	local tr = util.TraceLine({start = pos, endpos = pos - normal * 100, filter = ent, mask = MASK_SOLID_BRUSHONLY})
	if tr.Hit then
		local fire = CreateVFire(game.GetWorld(), tr.HitPos, tr.HitNormal, 150, ent)
		if IsValid(fire) then fire:ChangeLife(120) end
	end

	for _, target in ipairs(ents.FindInSphere(pos, 2.5 * M)) do
		if target:IsPlayer() and target:Alive() and target:Visible(ent) then target:Ignite(5) end
	end

	runShots(ent, 24, function()
		CreateVFireBall(30, 14, pos + normal * 6, VectorRand() * 220 + normal * math.Rand(120, 380), owner)
	end)
end

function AdvIED.Explode(ent, dir)
	-- Чуть выше поверхности, чтобы осколки и трассировка не упёрлись в неё
	local pos = ent:WorldSpaceCenter() + ent.WarNormal * 6
	warheads[ent.Config.warhead](ent, pos, dir)
end
