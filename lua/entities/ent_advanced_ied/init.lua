AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("projectileFarSound")

local M = AdvIED.METER

local STATE_IDLE, STATE_ARMING, STATE_TENSION, STATE_ARMED = 0, 1, 2, 3

local WIRE_SLACK = 6 -- на сколько юнитов может измениться длина шнура до срабатывания
local TILT_ANGLE = math.cos(math.rad(8))
local TILT_MOVE = 3
local PRESSURE_MASS = 20

function ENT:Initialize()
	self:SetModel(AdvIED.MODEL)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
	self:SetUseType(SIMPLE_USE)
	self:DrawShadow(false)

	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:SetMass(20) end

	self.State = STATE_IDLE
	self.Wires = {}
	self.WarNormal = vector_up
	self.Config = self.Config or AdvIED.DefaultConfig()
end

-- Поверхность, на которой лежит IED, и её сторона (IED мог перевернуться)
function ENT:SurfaceTrace()
	local pos, up = self:WorldSpaceCenter(), self:GetUp()
	for _, dir in ipairs({up, -up, vector_up}) do
		local tr = util.TraceLine({start = pos, endpos = pos - dir * 12, filter = self, mask = MASK_SOLID})
		if tr.Hit and not tr.HitSky then return tr, dir end
	end
	return nil, vector_up
end

function ENT:UpdateSurface()
	self.SurfacePos = self:GetPos()
	local tr = self:SurfaceTrace()
	if not tr then return end

	local name, second, tint, average = AdvIED.SurfaceFromTrace(tr)
	self:SetSurfaceMaterial(name)
	self:SetSurfaceSecondLayer(second or false)
	self:SetSurfaceTint(tint)
	self:SetSurfaceAverage(average)
end

-- Вызывается оружием сразу после установки
function ENT:Attach(tr)
	self:UpdateSurface()
	-- На ровной земле IED просто лежит, на стенах и предметах крепится
	if IsValid(tr.Entity) or tr.HitNormal.z < 0.85 then
		self.SurfaceEnt = tr.Entity
		constraint.Weld(self, tr.Entity, 0, tr.PhysicsBone or 0, 9999, true, false)
	end
end

function ENT:StartArming()
	if self.State ~= STATE_IDLE then return end
	self.State = STATE_ARMING
	self.ArmAt = CurTime() + self.Config.armTime
	self:EmitSound("buttons/button24.wav", 50, 110)
end

-- Растяжка -------------------------------------------------------------------

-- Для проверки прямой видимости шнура живые цели не считаются препятствием
local function solidOnly(self)
	return function(ent)
		return ent ~= self and not (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll() or ent:IsWeapon())
	end
end

function ENT:AddWire(tr, pos)
	local ent = tr.Entity
	local wire = {pos = pos or tr.HitPos + tr.HitNormal * 1.5}
	if IsValid(ent) then
		wire.ent = ent
		wire.lpos = ent:WorldToLocal(wire.pos)
	end
	self.Wires[#self.Wires + 1] = wire
	self["SetWire" .. #self.Wires](self, wire.pos)
	self:SetWireCount(#self.Wires)
end

-- Ручная растяжка: возвращает текст ошибки либо nil
function ENT:CanWireTo(tr)
	if not AdvIED.CanPlaceOn(tr) then return "Здесь шнур не закрепить" end
	local start, finish = self:WireStart(), tr.HitPos + tr.HitNormal * 1.5
	local len = start:Distance(finish)
	if len < AdvIED.MANUAL_WIRE_MIN * M then return "Слишком близко к IED" end
	if len > AdvIED.MANUAL_WIRE_MAX * M then return "Шнур не дотягивается (до " .. AdvIED.MANUAL_WIRE_MAX .. " м)" end
	if util.TraceLine({start = start, endpos = finish, filter = solidOnly(self), mask = MASK_SOLID}).Hit then
		return "Между IED и точкой крепления препятствие"
	end
end

-- Полёт грузика со шнуром: дуга до первого препятствия
local function throwLine(start, dir, up, length, filter)
	local pos, vel = start, dir * length * 1.7 + up * length * 0.35 + vector_up * length * 0.5
	local gravity = Vector(0, 0, -length * 2.4)
	for _ = 1, 40 do
		vel = vel + gravity * 0.05
		local nextPos = pos + vel * 0.05
		local tr = util.TraceLine({start = pos, endpos = nextPos, filter = filter, mask = MASK_SOLID})
		if tr.Hit then return tr end
		-- Шнур кончился: дальше грузик падает вертикально
		if nextPos:Distance(start) >= length * 0.98 then
			return util.TraceLine({start = nextPos, endpos = nextPos - vector_up * length, filter = filter, mask = MASK_SOLID})
		end
		pos = nextPos
	end
end

-- Натянутый шнур прямой, поэтому на неровной земле колышек поднимается над кочками.
-- Если путь закрыт в любом случае, шнур цепляется за препятствие.
local function tautLine(start, tr, filter)
	local best, bestPos, bestLen = nil, nil, 0
	for _, lift in ipairs({1.5, 5, 10}) do
		local finish = tr.HitPos + tr.HitNormal * lift
		local block = util.TraceLine({start = start, endpos = finish, filter = filter, mask = MASK_SOLID})
		if not block.Hit then return tr, finish end
		local len = block.HitPos:Distance(start)
		if len > bestLen then best, bestPos, bestLen = block, block.HitPos + block.HitNormal * 1.5, len end
	end
	if bestLen > 12 then return best, bestPos end
end

function ENT:FireWires()
	local _, up = self:SurfaceTrace()
	local start, filter = self:WireStart(), solidOnly(self)
	local base = AdvIED.PlaceAngles(up, self:GetForward())
	local spin = math.Rand(0, 60)

	for i = 1, AdvIED.WIRE_COUNT do
		local ang = Angle(base.p, base.y, base.r)
		ang:RotateAroundAxis(up, spin + (i - 1) * 360 / AdvIED.WIRE_COUNT + math.Rand(-10, 10))

		local length = math.Rand(AdvIED.WIRE_MIN, AdvIED.WIRE_MAX) * M
		local tr = throwLine(start, ang:Forward(), up, length, filter)

		if tr and tr.Hit and not tr.HitSky and not tr.StartSolid then
			local anchor, pos = tautLine(start, tr, filter)
			if anchor then self:AddWire(anchor, pos) end
		end
	end

	self:SetWireTime(CurTime())
	self:EmitSound("weapons/flaregun/fire.wav", 75, 140)
	hg.EmitAISound(self:GetPos(), 256, 2, 8)

	local eff = EffectData()
	eff:SetOrigin(start)
	eff:SetNormal(up)
	util.Effect("ManhackSparks", eff, true, true)
end

local wireHull = Vector(0.5, 0.5, 0.5)

local function livePlayer(ent)
	return ent:IsPlayer() and ent:Alive() and ent:GetMoveType() ~= MOVETYPE_NOCLIP
end

local function isBody(ent)
	return ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll()
end

local function movesFaster(ent, speed)
	-- У идущих NPC обычная скорость бывает нулевой
	local vel = ent:IsNPC() and ent:GetMoveVelocity():LengthSqr() or 0
	return math.max(vel, ent:GetVelocity():LengthSqr()) > speed * speed
end

function ENT:CheckWires()
	local start = self:WireStart()

	for _, wire in ipairs(self.Wires) do
		local finish = wire.pos
		if wire.ent then
			if not IsValid(wire.ent) then return true end -- точка крепления уничтожена
			finish = wire.ent:LocalToWorld(wire.lpos)
		end

		if math.abs(finish:Distance(start) - wire.length) > WIRE_SLACK then return true end
		if finish:Distance(wire.pos) > WIRE_SLACK then return true end

		local tr = util.TraceHull({
			start = start, endpos = finish, mins = -wireHull, maxs = wireHull,
			mask = MASK_SHOT_HULL, ignoreworld = true,
			filter = function(ent)
				if ent == self or ent == wire.ent or ent == self.SurfaceEnt then return false end
				if ent:IsPlayer() and not livePlayer(ent) then return false end
				if hgIsDoor(ent) then return true end -- дверь распахнулась на шнур
				return movesFaster(ent, 5)
			end,
		})
		if tr.Hit and IsValid(tr.Entity) then return true end
	end

	return false
end

-- Остальные датчики ------------------------------------------------------------

local function carriesMetal(ply)
	if next(ply:GetNetVar("Armor", {}) or {}) then return true end
	for _, wep in ipairs(ply:GetWeapons()) do
		if ishgweapon(wep) then return true end
	end
	return false
end

function ENT:CheckMagnetic()
	for _, ent in ipairs(ents.FindInSphere(self:WorldSpaceCenter(), AdvIED.MAGNET_RADIUS * M)) do
		if ent ~= self and ent ~= self.SurfaceEnt and ent:GetClass() ~= self:GetClass()
			and movesFaster(ent, 10) then

			if ent:IsPlayer() then
				if livePlayer(ent) and carriesMetal(ent) then return true end
			elseif ent:IsRagdoll() then
				local ply = hg.RagdollOwner(ent)
				if IsValid(ply) and ply:Alive() and carriesMetal(ply) then return true end
			elseif ent:IsVehicle() or ent.IsGlideVehicle then
				return true
			elseif ent:IsNPC() then
				if IsValid(ent:GetActiveWeapon()) or ent:GetMaterialType() == MAT_METAL then return true end
			elseif not IsValid(ent:GetOwner()) and ent:GetMaterialType() == MAT_METAL then
				local phys = ent:GetPhysicsObject()
				if IsValid(phys) and phys:GetMass() >= 10 then return true end
			end
		end
	end
	return false
end

function ENT:Pressing()
	local mins, maxs = self:WorldSpaceAABB()
	local list = {}
	for _, ent in ipairs(ents.FindInBox(mins - Vector(2, 2, 2), maxs + Vector(2, 2, 3))) do
		if ent ~= self and ent ~= self.SurfaceEnt and not ent:IsWeapon() then
			local heavy
			if ent:IsPlayer() then
				heavy = livePlayer(ent) and ent:OnGround()
			elseif isBody(ent) or ent:IsVehicle() then
				heavy = true
			elseif ent:GetMoveType() == MOVETYPE_VPHYSICS then
				local phys = ent:GetPhysicsObject()
				heavy = IsValid(phys) and phys:GetMass() >= PRESSURE_MASS
			end
			if heavy then list[ent] = true end
		end
	end
	return list
end

-- То, что стояло на плите в момент взведения, не считается, пока не сойдёт
function ENT:CheckPressure()
	local now = self:Pressing()
	for ent in pairs(self.PressBase) do
		if not now[ent] then self.PressBase[ent] = nil end
	end
	for ent in pairs(now) do
		if not self.PressBase[ent] then return true end
	end
	return false
end

function ENT:CheckTilt()
	return self:GetPos():Distance(self.TiltPos) > TILT_MOVE or self:GetUp():Dot(self.TiltUp) < TILT_ANGLE
		or self:GetForward():Dot(self.TiltForward) < TILT_ANGLE
end

-- Взведение ----------------------------------------------------------------------

function ENT:IsResting()
	return not self:IsPlayerHolding() and self:GetVelocity():LengthSqr() < 9
end

-- Датчики запоминают текущее положение как исходное
function ENT:Arm()
	self.State = STATE_ARMED

	local start = self:WireStart()
	for i, wire in ipairs(self.Wires) do
		if wire.ent and IsValid(wire.ent) then
			wire.pos = wire.ent:LocalToWorld(wire.lpos)
			self["SetWire" .. i](self, wire.pos)
		end
		wire.length = wire.pos:Distance(start)
	end

	self.TiltPos, self.TiltUp, self.TiltForward = self:GetPos(), self:GetUp(), self:GetForward()
	self.PressBase = self:Pressing()
	if self.Config.timer then self.FuseAt = CurTime() + self.Config.fuseTime end
	if self.Config.selfDestruct then self.SelfAt = CurTime() + self.Config.selfTime end

	self:EmitSound("buttons/lightswitch2.wav", 50, 140)
end

function ENT:Think()
	local time = CurTime()
	self:NextThink(time + 0.03)
	if self.Exploded then return true end

	if (self.NextSurface or 0) < time then
		self.NextSurface = time + 0.5
		if self.SurfacePos and self:GetPos():Distance(self.SurfacePos) > 4 and self:IsResting() then self:UpdateSurface() end
	end

	if self.State == STATE_ARMING then
		if time >= self.ArmAt and self:IsResting() then
			if self.Config.ap then
				self:FireWires()
				self.State = STATE_TENSION
				self.TensionAt = time + AdvIED.WIRE_FLY_TIME + 0.4
			else
				self:Arm()
			end
		end
	elseif self.State == STATE_TENSION then
		if time >= self.TensionAt then self:Arm() end
	elseif self.State == STATE_ARMED then
		local cfg = self.Config
		local fired = self.FuseAt and time >= self.FuseAt
			or self.SelfAt and time >= self.SelfAt
			or #self.Wires > 0 and self:CheckWires()
			or cfg.tilt and self:CheckTilt()
			or cfg.pressure and self:CheckPressure()
			or cfg.magnetic and self:CheckMagnetic()

		if fired then self:Detonate() end
	end

	return true
end

function ENT:Detonate()
	if self.Exploded then return end
	self.Exploded = true

	local _, normal = self:SurfaceTrace()
	self.WarNormal = normal

	local dir = normal
	if self.Config.forward then
		dir = self:GetForward() + normal * 0.08
		dir:Normalize()
	end

	-- IED живёт ещё около секунды как источник урона, поэтому прячется
	self:SetWireCount(0)
	constraint.RemoveAll(self)
	self:SetNoDraw(true)
	self:SetNotSolid(true)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	if IsValid(self.owner) then self:SetOwner(self.owner) end

	AdvIED.Explode(self, dir)
	SafeRemoveEntityDelayed(self, 10) -- на случай ошибки в боевой части
end

local detonators = bit.bor(DMG_BLAST, DMG_BULLET, DMG_BUCKSHOT, DMG_BURN)

function ENT:OnTakeDamage(dmginfo)
	if self.Exploded or self.PendingBoom then return end
	self:TakePhysicsDamage(dmginfo)
	if bit.band(dmginfo:GetDamageType(), detonators) == 0 then return end

	-- Задержка разрывает рекурсию при цепном подрыве
	self.PendingBoom = true
	timer.Simple(0.05, function()
		if IsValid(self) then self:Detonate() end
	end)
end

-- До взведения IED можно забрать вместе с настройками, после него только поднять
function ENT:Use(ply)
	if not IsValid(ply) or not ply:IsPlayer() or self.Exploded then return end

	if self.State == STATE_IDLE or (self.State == STATE_ARMING and ply == self.owner) then
		local wep = ply:GetWeapon("weapon_advanced_ied")
		if not IsValid(wep) then
			wep = ply:Give("weapon_advanced_ied")
			if not IsValid(wep) then return end
		elseif wep:GetIED() ~= self then
			ply:ChatPrint("У вас уже есть Advanced IED")
			return
		end
		wep:TakeBack(self.Config)
		ply:EmitSound("snd_jack_hmcd_bombrig.wav", 50, 110)
		self:Remove()
	elseif not self:IsPlayerHolding() and not constraint.HasConstraints(self) then
		ply:PickupObject(self)
	end
end
