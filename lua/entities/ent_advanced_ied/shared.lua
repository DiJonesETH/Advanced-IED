ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Advanced IED"
ENT.Category = "ZCity Other"
ENT.Spawnable = false

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "SurfaceMaterial")
	self:NetworkVar("Bool", 0, "SurfaceSecondLayer")
	self:NetworkVar("Vector", 0, "SurfaceTint")
	self:NetworkVar("Vector", 1, "SurfaceAverage") -- средний цвет, если текстура недоступна

	self:NetworkVar("Int", 0, "WireCount")
	self:NetworkVar("Float", 0, "WireTime") -- момент выстрела шнуров, 0 = без анимации
	for i = 1, AdvIED.WIRE_COUNT do
		self:NetworkVar("Vector", i + 1, "Wire" .. i)
	end
end

function ENT:WireStart()
	return self:WorldSpaceCenter()
end
