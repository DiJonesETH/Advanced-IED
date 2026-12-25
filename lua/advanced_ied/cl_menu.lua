-- Меню настройки Advanced IED (клавиша R)
local bg, card = Color(20, 20, 26, 245), Color(38, 38, 48)
local hover, active = Color(52, 52, 64), Color(140, 20, 20)
local text, dim, warn = Color(235, 235, 235), Color(165, 165, 170), Color(255, 120, 90)

surface.CreateFont("AdvIED_Title", {font = "Bahnschrift", size = 26, weight = 700, extended = true})
surface.CreateFont("AdvIED_Head", {font = "Bahnschrift", size = 19, weight = 600, extended = true})
surface.CreateFont("AdvIED_Text", {font = "Bahnschrift", size = 15, weight = 400, extended = true})

local function header(parent, label)
	local pnl = parent:Add("DLabel")
	pnl:Dock(TOP)
	pnl:DockMargin(0, 6, 0, 4)
	pnl:SetFont("AdvIED_Head")
	pnl:SetTextColor(text)
	pnl:SetText(label)
	pnl:SizeToContentsY(4)
	return pnl
end

-- Карточка-переключатель с названием и пояснением
local function option(parent, name, desc, isOn, onClick, isDisabled)
	local btn = parent:Add("DButton")
	btn:Dock(TOP)
	btn:DockMargin(0, 0, 0, 5)
	btn:SetTall(50)
	btn:SetText("")
	btn.Paint = function(self, w, h)
		local off = isDisabled and isDisabled()
		local on = not off and isOn()
		draw.RoundedBox(4, 0, 0, w, h, on and active or (self:IsHovered() and not off) and hover or card)
		draw.SimpleText(name, "AdvIED_Head", 10, 6, off and dim or text)
		draw.SimpleText(desc, "AdvIED_Text", 10, 28, on and text or dim)
	end
	btn.DoClick = function()
		if isDisabled and isDisabled() then return end
		onClick()
		surface.PlaySound("buttons/lightswitch2.wav")
	end
	return btn
end

local function slider(parent, label, cfg, key, isActive)
	local lim = AdvIED.Limits[key]
	local pnl = parent:Add("DNumSlider")
	pnl:Dock(TOP)
	pnl:SetTall(34)
	pnl:SetText(label)
	pnl:SetMinMax(lim[1], lim[2])
	pnl:SetDecimals(0)
	pnl:SetValue(cfg[key])
	pnl.Label:SetFont("AdvIED_Text")
	pnl.Label:SetTextColor(text)
	pnl.TextArea:SetFont("AdvIED_Text")
	pnl.TextArea:SetTextColor(text)
	pnl.OnValueChanged = function(_, value)
		cfg[key] = math.Clamp(math.Round(tonumber(value) or lim[1]), lim[1], lim[2])
	end
	if isActive then
		pnl.Think = function(self) self:SetAlpha(isActive() and 255 or 70) end
	end
	return pnl
end

local frame

local function openMenu(wep, cfg)
	if IsValid(frame) then frame:Remove() end

	frame = vgui.Create("DFrame")
	frame:SetSize(math.min(900, ScrW() - 20), math.min(680, ScrH() - 20))
	frame:Center()
	frame:SetTitle("")
	frame:MakePopup()
	frame:DockPadding(16, 48, 16, 14)
	frame.Paint = function(_, w, h)
		draw.RoundedBox(6, 0, 0, w, h, bg)
		draw.SimpleText("Advanced IED", "AdvIED_Title", 16, 12, text)
	end
	frame.Think = function(self)
		local ply = LocalPlayer()
		if not ply:Alive() or not IsValid(wep) or ply:GetActiveWeapon() ~= wep then self:Remove() end
	end
	frame.OnKeyCodePressed = function(self, key)
		if input.LookupKeyBinding(key) == "+reload" then self:Remove() end
	end

	local bottom = frame:Add("DPanel")
	bottom:Dock(BOTTOM)
	bottom:DockMargin(0, 8, 0, 0)
	bottom:SetTall(40)
	bottom.Paint = function(_, _, h)
		if not AdvIED.HasTrigger(cfg) then
			draw.SimpleText("Выберите хотя бы один датчик, режим или таймер", "AdvIED_Head", 0, h / 2, warn, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end

	local apply = bottom:Add("DButton")
	apply:Dock(RIGHT)
	apply:SetWide(200)
	apply:SetText("")
	apply.Paint = function(self, w, h)
		local ok = AdvIED.HasTrigger(cfg)
		draw.RoundedBox(4, 0, 0, w, h, not ok and card or self:IsHovered() and Color(170, 30, 30) or active)
		draw.SimpleText("Применить", "AdvIED_Head", w / 2, h / 2, ok and text or dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	apply.DoClick = function()
		if not AdvIED.HasTrigger(cfg) or not IsValid(wep) then return end
		net.Start("AdvIED_SetConfig")
			net.WriteEntity(wep)
			AdvIED.WriteConfig(cfg)
		net.SendToServer()
		frame:Remove()
	end

	local left = frame:Add("DScrollPanel")
	left:Dock(LEFT)
	left:SetWide((frame:GetWide() - 48) / 2)
	local right = frame:Add("DScrollPanel")
	right:Dock(FILL)
	right:DockMargin(16, 0, 0, 0)

	header(left, "Боевая часть")
	for i, war in ipairs(AdvIED.Warheads) do
		option(left, war.name, war.desc, function() return cfg.warhead == i end, function()
			cfg.warhead = i
			cfg.forward = war.defaultForward or false
		end)
	end

	header(left, "Направление заряда")
	local function undirected() return not AdvIED.Warheads[cfg.warhead].dir end
	option(left, "От поверхности", "Вверх с земли, от стены со стены.", function() return not cfg.forward end, function() cfg.forward = false end, undirected)
	option(left, "Вперёд по взгляду", "Вдоль поверхности, куда смотрите при установке.", function() return cfg.forward end, function() cfg.forward = true end, undirected)

	header(right, "Датчики (можно несколько)")
	for _, sensor in ipairs(AdvIED.Sensors) do
		local key = sensor.key
		option(right, sensor.name, sensor.desc, function() return cfg[key] end, function() cfg[key] = not cfg[key] end)
	end

	header(right, "Режим")
	option(right, "Противопехотный", "После взведения отстрел 6 шнуров на 6-7 м вокруг.", function() return cfg.ap end, function() cfg.ap = not cfg.ap end)
	option(right, "Самоликвидация", "Подрыв, если никто не сработал за отведённое время.", function() return cfg.selfDestruct end, function() cfg.selfDestruct = not cfg.selfDestruct end)

	header(right, "Таймеры, секунды")
	slider(right, "Дальнее взведение", cfg, "armTime")
	slider(right, "Взрыв", cfg, "fuseTime", function() return cfg.timer end)
	slider(right, "Самоликвидация", cfg, "selfTime", function() return cfg.selfDestruct end)
end

net.Receive("AdvIED_OpenMenu", function()
	local wep = net.ReadEntity()
	local cfg = AdvIED.ReadConfig()
	if IsValid(wep) then openMenu(wep, cfg) end
end)
