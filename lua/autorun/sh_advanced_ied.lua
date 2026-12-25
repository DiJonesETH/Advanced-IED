-- Advanced IED для Z-City: общие настройки, проверка и передача конфигурации.
AdvIED = AdvIED or {}

AdvIED.METER = 1 / 0.01905 -- юнитов в метре, тот же масштаб, что и в Z-City
AdvIED.MODEL = "models/hunter/plates/plate05.mdl"

-- Баланс
AdvIED.MAGNET_RADIUS = 2 -- метры
AdvIED.WIRE_COUNT = 6
AdvIED.WIRE_MIN = 6 -- метры
AdvIED.WIRE_MAX = 7 -- метры
AdvIED.WIRE_FLY_TIME = 0.6 -- сколько секунд летят шнуры
AdvIED.MANUAL_WIRE_MIN = 0.7 -- метры
AdvIED.MANUAL_WIRE_MAX = 7 -- метры

-- Нумерация используется в сети
AdvIED.WAR_FRAG = 1
AdvIED.WAR_DIRFRAG = 2
AdvIED.WAR_HEAT = 3
AdvIED.WAR_EFP = 4
AdvIED.WAR_FIRE = 5

AdvIED.Warheads = {
	{name = "Осколочная", desc = "Осколки во все стороны, как у гранаты.", dir = false},
	{name = "Направленная осколочная", desc = "Сноп осколков в секторе 60°, как у клеймора.", dir = true, defaultForward = true},
	{name = "Кумулятивная", desc = "Струя с огромным пробитием, эффективна до 10 м.", dir = true},
	{name = "Ударное ядро", desc = "Один тяжёлый снаряд, летит до 100 м. Пробитие ниже, чем у струи.", dir = true},
	{name = "Зажигательная", desc = "Слабый взрыв и разлёт горящей смеси.", dir = false},
}

AdvIED.Sensors = {
	{key = "magnetic", name = "Магнитный", desc = "Движущийся металл, техника, люди с оружием или бронёй в радиусе 2 м."},
	{key = "tripwire", name = "Растяжка (на отрыв)", desc = "После установки укажите точку крепления шнура."},
	{key = "tilt", name = "Наклон / движение", desc = "Ртутный датчик: сработает, если IED сдвинуть или наклонить."},
	{key = "pressure", name = "Нажимная плита", desc = "Сработает, если на IED наступить или наехать."},
	{key = "timer", name = "Таймер взрыва", desc = "Взрыв через заданное время после взведения."},
}

AdvIED.Limits = {
	armTime = {3, 300},
	fuseTime = {1, 900},
	selfTime = {10, 3600},
}

function AdvIED.DefaultConfig()
	return {
		warhead = AdvIED.WAR_FRAG,
		forward = false, -- направленный заряд: true = по взгляду, false = от поверхности
		magnetic = false,
		tripwire = false,
		tilt = false,
		pressure = true,
		timer = false,
		ap = false, -- противопехотный режим с отстрелом шнуров
		selfDestruct = false,
		armTime = 10,
		fuseTime = 60,
		selfTime = 600,
	}
end

local bools = {"forward", "magnetic", "tripwire", "tilt", "pressure", "timer", "ap", "selfDestruct"}
local numbers = {"armTime", "fuseTime", "selfTime"}

function AdvIED.WriteConfig(cfg)
	net.WriteUInt(cfg.warhead, 3)
	for _, key in ipairs(bools) do net.WriteBool(cfg[key]) end
	for _, key in ipairs(numbers) do net.WriteUInt(cfg[key], 12) end
end

-- Значения приходят от клиента, поэтому всё ограничивается допустимыми пределами
function AdvIED.ReadConfig()
	local cfg = {}
	cfg.warhead = math.Clamp(net.ReadUInt(3), 1, #AdvIED.Warheads)
	for _, key in ipairs(bools) do cfg[key] = net.ReadBool() end
	for _, key in ipairs(numbers) do
		local lim = AdvIED.Limits[key]
		cfg[key] = math.Clamp(net.ReadUInt(12), lim[1], lim[2])
	end
	return cfg
end

function AdvIED.HasTrigger(cfg)
	return cfg.magnetic or cfg.tripwire or cfg.tilt or cfg.pressure or cfg.timer or cfg.ap or cfg.selfDestruct
end

-- Ручная растяжка нужна, только если шнуры не отстреливаются автоматически
function AdvIED.NeedsManualWire(cfg)
	return cfg.tripwire and not cfg.ap
end

-- Поза IED на поверхности: up = нормаль, forward = направление взгляда в плоскости
function AdvIED.PlaceAngles(normal, aim)
	local flat = aim - normal * aim:Dot(normal)
	if flat:LengthSqr() < 0.001 then flat = normal:Angle():Up() end
	flat:Normalize()
	return flat:AngleEx(normal)
end

function AdvIED.CanPlaceOn(tr)
	if not tr or not tr.Hit or tr.HitSky then return false end
	local ent = tr.Entity
	if IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll() or ent:IsWeapon() or ent:GetClass() == "ent_advanced_ied") then
		return false
	end
	return true
end

-- В инвентаре Z-City предмет ищут так же долго, как и обычный IED
hook.Add("InitPostEntity", "AdvIED_TraitorLoot", function()
	if hg and hg.TraitorLoot then
		hg.TraitorLoot["weapon_advanced_ied"] = hg.TraitorLoot["weapon_traitor_ied"] or 8
	end
end)

if SERVER then
	AddCSLuaFile()
	AddCSLuaFile("advanced_ied/cl_menu.lua")
	AddCSLuaFile("advanced_ied/cl_surface.lua")

	util.AddNetworkString("AdvIED_OpenMenu")
	util.AddNetworkString("AdvIED_SetConfig")

	include("advanced_ied/sv_bsp.lua")
	include("advanced_ied/sv_surface.lua")
	include("advanced_ied/sv_warheads.lua")

	net.Receive("AdvIED_SetConfig", function(_, ply)
		local wep = net.ReadEntity()
		local cfg = AdvIED.ReadConfig()

		if not IsValid(wep) or wep:GetClass() ~= "weapon_advanced_ied" then return end
		if not ply:Alive() or ply:GetActiveWeapon() ~= wep or wep:GetPlanted() then return end

		wep.Config = cfg
		wep:SetForwardAim(AdvIED.Warheads[cfg.warhead].dir and cfg.forward)
		wep:SetShowDirection(AdvIED.Warheads[cfg.warhead].dir)
		ply:EmitSound("buttons/lightswitch2.wav", 45, 120)
	end)
else
	include("advanced_ied/cl_menu.lua")
	include("advanced_ied/cl_surface.lua")
end
