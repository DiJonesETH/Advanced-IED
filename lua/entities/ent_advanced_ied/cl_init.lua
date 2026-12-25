include("shared.lua")

local cable = Material("cable/cable2")
local color_wire = Color(120, 115, 105)

function ENT:Initialize()
	-- Шнуры выходят далеко за границы модели
	local r = Vector(1, 1, 1) * AdvIED.METER * (math.max(AdvIED.WIRE_MAX, AdvIED.MANUAL_WIRE_MAX) + 2)
	self:SetRenderBounds(-r, r)
end

function ENT:DrawWires()
	local count = self:GetWireCount()
	if count <= 0 then return end

	local start, fired = self:WireStart(), self:GetWireTime()
	local frac = 1
	if fired > 0 then frac = math.Clamp((CurTime() - fired) / AdvIED.WIRE_FLY_TIME, 0, 1) end

	render.SetMaterial(cable)
	for i = 1, count do
		local finish = self["GetWire" .. i](self)
		if frac >= 1 then
			render.DrawBeam(start, finish, 0.15, 0, start:Distance(finish) / 16, color_wire)
		else
			-- Грузик летит по дуге, шнур провисает следом
			local prev = start
			for s = 1, 6 do
				local t = s / 6 * frac
				local point = LerpVector(t, start, finish)
				point.z = point.z + math.sin(t * math.pi) * 45 * (s / 6)
				render.DrawBeam(prev, point, 0.15, 0, 1, color_wire)
				prev = point
			end
		end
	end
end

function ENT:Draw()
	local name = self:GetSurfaceMaterial()

	if name ~= "" then
		local mat, flat = AdvIED.ModelMaterial(name, self:GetSurfaceSecondLayer())
		local tint = flat and self:GetSurfaceAverage() or self:GetSurfaceTint()
		render.MaterialOverride(mat)
		render.SetColorModulation(tint.x, tint.y, tint.z)
		self:DrawModel()
		render.SetColorModulation(1, 1, 1)
		render.MaterialOverride()
	else
		self:DrawModel()
	end

	self:DrawWires()
end
