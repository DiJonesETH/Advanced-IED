-- Материалы карты сделаны под браши и на моделях рисуются неверно,
-- поэтому из их базовой текстуры собирается отдельный материал для модели.
local cache = {}

local function isModelShader(mat)
	local shader = string.lower(mat:GetShader() or "")
	return string.find(shader, "^vertexlitgeneric") or string.find(shader, "^unlitgeneric")
end

-- Возвращает материал и true, если вместо текстуры использована однотонная заливка
function AdvIED.ModelMaterial(name, secondLayer)
	local key = name .. (secondLayer and "|2" or "")
	local hit = cache[key]
	if hit then return hit[1], hit[2] end

	local src = Material(name)
	local mat, flat

	if src and not src:IsError() then
		if isModelShader(src) and not secondLayer then
			mat = src
		else
			local tex = secondLayer and src:GetTexture("$basetexture2") or src:GetTexture("$basetexture")
			if tex and not tex:IsError() then
				mat = CreateMaterial("advied_" .. util.CRC(key), "VertexLitGeneric", {
					["$basetexture"] = tex:GetName(),
					["$model"] = "1",
				})
			end
		end
	end

	if not mat then
		mat, flat = Material("models/debug/debugwhite"), true
	end

	cache[key] = {mat, flat}
	return mat, flat
end
