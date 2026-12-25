-- Определение материала и цвета поверхности под IED

-- Запасные текстуры, когда точное имя узнать нельзя (например, prop_static)
local byMatType = {
	[MAT_CONCRETE] = {"concrete/concretefloor001a", Vector(0.45, 0.44, 0.42)},
	[MAT_DIRT] = {"nature/dirtfloor006a", Vector(0.32, 0.25, 0.18)},
	[MAT_GRASS] = {"nature/grassfloor002a", Vector(0.25, 0.3, 0.15)},
	[MAT_SAND] = {"nature/sandfloor009a", Vector(0.6, 0.52, 0.38)},
	[MAT_SNOW] = {"nature/snowfloor001a", Vector(0.85, 0.87, 0.9)},
	[MAT_WOOD] = {"wood/woodfloor005a", Vector(0.38, 0.27, 0.17)},
	[MAT_METAL] = {"metal/metalwall001a", Vector(0.4, 0.4, 0.42)},
	[MAT_TILE] = {"tile/tilefloor013a", Vector(0.6, 0.6, 0.58)},
}

-- Отражающая способность хранится в линейном виде, движку нужен цвет в гамме
local function toGamma(v)
	return Vector(math.Clamp(v.x, 0, 1) ^ (1 / 2.2), math.Clamp(v.y, 0, 1) ^ (1 / 2.2), math.Clamp(v.z, 0, 1) ^ (1 / 2.2))
end

local white = Vector(1, 1, 1)

-- Возвращает: имя материала, использовать ли второй слой, оттенок, средний цвет текстуры
function AdvIED.SurfaceFromTrace(tr)
	local ent, tex = tr.Entity, tr.HitTexture or ""
	local fallback = byMatType[tr.MatType] or byMatType[MAT_CONCRETE]

	if IsValid(ent) and tex == "**studio**" then
		local col = ent:GetColor()
		local tint = Vector(col.r / 255, col.g / 255, col.b / 255)
		local mat = ent:GetMaterial()
		if not mat or mat == "" then mat = ent:GetSubMaterial(0) end
		if not mat or mat == "" then
			local mats = ent:GetMaterials() or {}
			mat = mats[1]
		end
		-- "!имя" существует только в Lua конкретного клиента
		if mat and mat ~= "" and string.sub(mat, 1, 1) ~= "!" and mat ~= "___error" then
			return mat, false, tint, toGamma(fallback[2])
		end
		return fallback[1], false, tint, toGamma(fallback[2])
	end

	if tex == "**displacement**" then
		local name, second = AdvIED.BSP.DisplacementAt(tr.HitPos)
		if name then
			return name, second, white, toGamma(AdvIED.BSP.Reflectivity(name) or fallback[2])
		end
	elseif tex ~= "" and string.sub(tex, 1, 2) ~= "**" then
		local name = AdvIED.BSP.CleanName(tex)
		local tint = white
		if IsValid(ent) then -- окрашенная браш-сущность
			local col = ent:GetColor()
			tint = Vector(col.r / 255, col.g / 255, col.b / 255)
		end
		return name, false, tint, toGamma(AdvIED.BSP.Reflectivity(name) or fallback[2])
	end

	return fallback[1], false, white, toGamma(fallback[2])
end
