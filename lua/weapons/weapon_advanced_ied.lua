if SERVER then AddCSLuaFile() end
SWEP.Base = "weapon_base"
SWEP.PrintName = "Advanced IED"
SWEP.Instructions = "Самодельное взрывное устройство с настраиваемыми датчиками и боевой частью.\nR: настройка. ЛКМ: установить и включить. E по установленному IED до взведения: забрать."
SWEP.Category = "Weapons - Explosive"
SWEP.Spawnable = true
SWEP.AdminOnly = false
SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = "none"
SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"
SWEP.HoldType = "slam"

if CLIENT then
	SWEP.WepSelectIcon = Material("vgui/wep_jack_hmcd_ied")
	SWEP.IconOverride = "vgui/wep_jack_hmcd_ied"
	SWEP.BounceWeaponIcon = false
end

SWEP.Weight = 0
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = false
SWEP.DrawAmmo = false
SWEP.DrawCrosshair = false
SWEP.Slot = 4
SWEP.SlotPos = 1
SWEP.WorkWithFake = true
SWEP.ViewModel = ""
SWEP.WorldModel = "models/hunter/plates/plate05.mdl"
SWEP.ModelScale = 0.6
SWEP.offsetVec = Vector(4, -2, 0)
SWEP.offsetAng = Angle(0, 0, 90)

local PLACE_DISTANCE = 90

function SWEP:SetupDataTables()
	self:NetworkVar("Bool", 0, "Planted") -- IED стоит, осталось натянуть шнур
	self:NetworkVar("Bool", 1, "ForwardAim")
	self:NetworkVar("Bool", 2, "ShowDirection")
	self:NetworkVar("Entity", 0, "IED")
end

function SWEP:Initialize()
	self:SetWeaponHoldType(self.HoldType)
	self:SetHoldType(self.HoldType)
	if SERVER then self.Config = self.Config or AdvIED.DefaultConfig() end
end

function SWEP:PlaceTrace()
	return hg.eyeTrace(self:GetOwner(), PLACE_DISTANCE)
end

if SERVER then
	function SWEP:CanUse()
		local owner = self:GetOwner()
		return IsValid(owner) and owner:Alive() and not hg.GetCurrentCharacter(owner):IsRagdoll()
	end

	function SWEP:Say(text)
		self:GetOwner():PrintMessage(HUD_PRINTCENTER, text)
	end

	-- Возврат установленного IED в руки
	function SWEP:TakeBack(cfg)
		self.Config = cfg
		self:SetPlanted(false)
		self:SetIED(NULL)
		self:SetForwardAim(cfg.forward)
		self:SetShowDirection(AdvIED.Warheads[cfg.warhead].dir)
	end

	function SWEP:Finish()
		local owner, ied = self:GetOwner(), self:GetIED()
		ied:StartArming()
		self:Say("IED включён. Взведение через " .. ied.Config.armTime .. " с")
		owner:SelectWeapon("weapon_hands_sh")
		self:Remove()
	end

	function SWEP:Place()
		if not AdvIED.HasTrigger(self.Config) then
			self:Say("Не выбран ни один датчик (R: настройка)")
			return
		end

		local owner, tr = self:GetOwner(), self:PlaceTrace()
		if not AdvIED.CanPlaceOn(tr) then return end

		local cfg = table.Copy(self.Config)
		cfg.forward = cfg.forward and AdvIED.Warheads[cfg.warhead].dir

		local ied = ents.Create("ent_advanced_ied")
		if not IsValid(ied) then return end
		ied.Config = cfg
		ied.owner = owner
		ied:SetPos(tr.HitPos)
		ied:SetAngles(AdvIED.PlaceAngles(tr.HitNormal, owner:GetAimVector()))
		ied:Spawn()
		ied:SetPos(tr.HitPos + tr.HitNormal * (0.1 - ied:OBBMins().z))
		ied:Attach(tr)

		owner:EmitSound("snd_jack_hmcd_bombrig.wav", 60, 100, 1, CHAN_AUTO)
		self:SetIED(ied)

		if AdvIED.NeedsManualWire(cfg) then
			self:SetPlanted(true)
		else
			self:Finish()
		end
	end

	function SWEP:PlaceWire()
		local ied, tr = self:GetIED(), self:PlaceTrace()
		if not IsValid(ied) then self:Remove() return end

		local err = ied:CanWireTo(tr)
		if err then self:Say(err) return end

		ied:AddWire(tr)
		self:GetOwner():EmitSound("weapons/m67/handling/m67_pinpull.wav", 55, 90)
		self:Finish()
	end

	function SWEP:Think()
		-- IED взорвался или пропал, пока натягивали шнур
		if self:GetPlanted() and not IsValid(self:GetIED()) then self:Remove() end
	end
end

function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire(CurTime() + 0.5)
	if CLIENT or not self:CanUse() then return end
	if self:GetPlanted() then self:PlaceWire() else self:Place() end
end

-- Отказ от шнура, если есть другие датчики
function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire(CurTime() + 0.5)
	if CLIENT or not self:GetPlanted() or not self:CanUse() then return end

	local ied = self:GetIED()
	if not IsValid(ied) then return end

	local cfg = table.Copy(ied.Config)
	cfg.tripwire = false
	if not AdvIED.HasTrigger(cfg) then
		self:Say("Других датчиков нет, шнур обязателен")
		return
	end
	ied.Config = cfg
	self:Finish()
end

function SWEP:Reload()
	if CLIENT or self:GetPlanted() then return end
	local owner = self:GetOwner()
	-- Reload вызывается каждый тик, пока клавиша зажата
	if not IsValid(owner) or not owner:KeyPressed(IN_RELOAD) then return end
	if (self.NextMenu or 0) > CurTime() then return end
	self.NextMenu = CurTime() + 0.3

	net.Start("AdvIED_OpenMenu")
		net.WriteEntity(self)
		AdvIED.WriteConfig(self.Config)
	net.Send(owner)
end

if CLIENT then
	function SWEP:DrawWorldModel()
		if not IsValid(self:GetOwner()) then self:DrawWorldModel2() end
	end

	function SWEP:DrawWorldModel2()
		if self:GetPlanted() then return end
		if not IsValid(self.model) then
			self.model = ClientsideModel(self.WorldModel)
			if not IsValid(self.model) then return end
			self.model:SetNoDraw(true)
		end

		local model, owner = self.model, self:GetOwner()
		model:SetModelScale(self.ModelScale)

		if IsValid(owner) then
			local char = hg.GetCurrentCharacter(owner)
			local bone = char:LookupBone("ValveBiped.Bip01_R_Hand")
			local matrix = bone and char:GetBoneMatrix(bone)
			if not matrix then return end
			local pos, ang = LocalToWorld(self.offsetVec, self.offsetAng, matrix:GetTranslation(), matrix:GetAngles())
			model:SetPos(pos)
			model:SetAngles(ang)
		else
			model:SetPos(self:GetPos())
			model:SetAngles(self:GetAngles())
		end

		model:SetupBones()
		model:DrawModel()
	end

	function SWEP:OnRemove()
		if IsValid(self.model) then self.model:Remove() end
		if IsValid(self.ghost) then self.ghost:Remove() end
	end

	local color_ok, color_bad = Color(120, 255, 120), Color(255, 90, 90)
	local laser = Material("cable/redlaser")

	local function hint(text, y, color)
		draw.SimpleTextOutlined(text, "HomigradFontMedium", ScrW() / 2, y, color or color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, color_black)
	end

	function SWEP:DrawHUD()
		local owner = self:GetOwner()
		if GetViewEntity() ~= LocalPlayer() or owner:InVehicle() then return end

		local tr = self:PlaceTrace()
		if not tr then return end
		local ok = AdvIED.CanPlaceOn(tr)
		local y = ScrH() * 0.8

		if self:GetPlanted() then
			local ied = self:GetIED()
			if IsValid(ied) and ok then
				local start, finish = ied:WireStart(), tr.HitPos + tr.HitNormal * 1.5
				local len = start:Distance(finish) / AdvIED.METER
				local fits = len >= AdvIED.MANUAL_WIRE_MIN and len <= AdvIED.MANUAL_WIRE_MAX
				cam.Start3D()
					render.SetMaterial(laser)
					render.DrawBeam(start, finish, 0.6, 0, 1, fits and color_ok or color_bad)
				cam.End3D()
				hint(string.format("Шнур: %.1f / %d м", len, AdvIED.MANUAL_WIRE_MAX), y - 30, fits and color_ok or color_bad)
			end
			hint("ЛКМ: закрепить шнур     ПКМ: включить без шнура", y)
			return
		end

		hint("ЛКМ: установить     R: настройка", y)
		if not ok then return end

		if not IsValid(self.ghost) then
			self.ghost = ClientsideModel(self.WorldModel)
			if not IsValid(self.ghost) then return end
			self.ghost:SetNoDraw(true)
			self.ghost:SetMaterial("models/wireframe")
		end

		local ang = AdvIED.PlaceAngles(tr.HitNormal, owner:GetAimVector())
		local pos = tr.HitPos - tr.HitNormal * self.ghost:OBBMins().z
		cam.Start3D()
			self.ghost:SetPos(pos)
			self.ghost:SetAngles(ang)
			self.ghost:SetupBones()
			self.ghost:DrawModel()
			if self:GetShowDirection() then -- куда полетит направленный заряд
				local dir = self:GetForwardAim() and ang:Forward() or tr.HitNormal
				render.SetMaterial(laser)
				render.DrawBeam(pos, pos + dir * 40, 1, 0, 1, color_white)
			end
		cam.End3D()
	end
end
