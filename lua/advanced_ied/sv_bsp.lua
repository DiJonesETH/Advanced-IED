-- Чтение BSP текущей карты.
-- Трассировка по дисплейсменту (земля, холмы) возвращает "**displacement**" вместо имени текстуры,
-- поэтому имя и средний цвет берутся прямо из файла карты.
AdvIED.BSP = AdvIED.BSP or {}
local BSP = AdvIED.BSP

local LUMP_TEXDATA, LUMP_VERTS, LUMP_TEXINFO, LUMP_FACES = 2, 3, 6, 7
local LUMP_EDGES, LUMP_SURFEDGES, LUMP_DISPINFO, LUMP_DISPVERTS = 12, 13, 26, 33
local LUMP_STRDATA, LUMP_STRTABLE = 43, 44

local byte, sub, floor = string.byte, string.sub, math.floor

local function u16(s, o)
	local a, b = byte(s, o + 1, o + 2)
	return a + b * 256
end

local function u32(s, o)
	local a, b, c, d = byte(s, o + 1, o + 4)
	return a + b * 256 + c * 65536 + d * 16777216
end

local function i32(s, o)
	local v = u32(s, o)
	return v >= 2147483648 and v - 4294967296 or v
end

local function f32(s, o)
	local v = u32(s, o)
	if v == 0 or v == 2147483648 then return 0 end
	local sign = v >= 2147483648 and -1 or 1
	local exp = floor(v / 8388608) % 256
	local mant = v % 8388608
	if exp == 0 then return sign * mant * 2 ^ -149 end
	return sign * (1 + mant / 8388608) * 2 ^ (exp - 127)
end

local function vec(s, o)
	return Vector(f32(s, o), f32(s, o + 4), f32(s, o + 8))
end

local function readLump(f, header, id)
	local ofs, len = u32(header, 8 + id * 16), u32(header, 12 + id * 16)
	if len == 0 then return "" end
	f:Seek(ofs)
	local data = f:Read(len) or ""

	-- Карты, упакованные bspzip -repack: "LZMA", размер, сжатый размер, 5 байт свойств
	if sub(data, 1, 4) == "LZMA" then
		data = util.Decompress(sub(data, 13, 17) .. sub(data, 5, 8) .. "\0\0\0\0" .. sub(data, 18)) or ""
	end

	return data
end

local function cleanName(name)
	name = string.lower(string.gsub(name, "\\", "/"))
	-- "maps/карта/текстура_-12_34_56" -> "текстура" (патч кубмапы)
	return string.match(name, "^maps/[^/]+/(.+)_%-?%d+_%-?%d+_%-?%d+$") or name
end
BSP.CleanName = cleanName

local function load(f)
	local header = f:Read(1036)
	if not header or #header < 1036 or sub(header, 1, 4) ~= "VBSP" then return end

	local strData, strTable = readLump(f, header, LUMP_STRDATA), readLump(f, header, LUMP_STRTABLE)
	local texData = readLump(f, header, LUMP_TEXDATA)
	local textures, reflectivity = {}, {}

	for i = 0, floor(#texData / 32) - 1 do
		local ofs = u32(strTable, u32(texData, i * 32 + 12) * 4)
		local stop = string.find(strData, "\0", ofs + 1, true) or (#strData + 1)
		local name = cleanName(sub(strData, ofs + 1, stop - 1))
		textures[i] = name
		reflectivity[name] = vec(texData, i * 32)
	end

	local dispInfo = readLump(f, header, LUMP_DISPINFO)
	local disps, dispVerts = {}, ""

	if #dispInfo >= 176 then
		local faces, texInfo = readLump(f, header, LUMP_FACES), readLump(f, header, LUMP_TEXINFO)
		local surfEdges, edges = readLump(f, header, LUMP_SURFEDGES), readLump(f, header, LUMP_EDGES)
		local verts = readLump(f, header, LUMP_VERTS)
		dispVerts = readLump(f, header, LUMP_DISPVERTS)

		for i = 0, floor(#dispInfo / 176) - 1 do
			local o = i * 176
			local start, face = vec(dispInfo, o), u16(dispInfo, o + 36) * 56
			local first = i32(faces, face + 4)

			local corners, nearest, nearestDist = {}, 1, math.huge
			for c = 0, 3 do
				local e = i32(surfEdges, (first + c) * 4)
				local v = e >= 0 and u16(edges, e * 4) or u16(edges, -e * 4 + 2)
				corners[c + 1] = vec(verts, v * 12)
				local dist = corners[c + 1]:DistToSqr(start)
				if dist < nearestDist then nearest, nearestDist = c + 1, dist end
			end

			-- Сетка вершин начинается с угла startPosition
			local p = {}
			for c = 0, 3 do p[c + 1] = corners[(nearest - 1 + c) % 4 + 1] end

			local normal = (p[3] - p[1]):Cross(p[2] - p[4])
			normal:Normalize()

			local center = (p[1] + p[2] + p[3] + p[4]) * 0.25
			local radius = 0
			for c = 1, 4 do radius = math.max(radius, p[c]:Distance(center)) end

			disps[#disps + 1] = {
				p = p, normal = normal, center = center, radius = radius,
				first = u32(dispInfo, o + 12),
				n = 2 ^ u32(dispInfo, o + 20) + 1,
				texture = textures[u32(texInfo, u16(faces, face + 10) * 72 + 68)],
			}
		end
	end

	return {reflectivity = reflectivity, disps = disps, dispVerts = dispVerts}
end

-- Возвращает данные карты; файл читается один раз при первом обращении
function BSP.Get()
	if BSP.Data == nil then
		BSP.Data = false
		local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
		if f then
			local ok, res = pcall(load, f)
			f:Close()
			if ok and res then
				BSP.Data = res
			else
				ErrorNoHalt("[Advanced IED] Не удалось разобрать карту: " .. tostring(res) .. "\n")
			end
		end
	end
	return BSP.Data or nil
end

function BSP.Reflectivity(name)
	local data = BSP.Get()
	return data and data.reflectivity[cleanName(name)]
end

local function insideQuad(d, pos)
	local side
	for c = 1, 4 do
		local a, b = d.p[c], d.p[c % 4 + 1]
		local dir = b - a
		dir:Normalize()
		local dist = d.normal:Dot(dir:Cross(pos - a))
		if math.abs(dist) > 1 then
			if side ~= nil and side ~= (dist > 0) then return false end
			side = dist > 0
		end
	end
	return true
end

local function nearestVert(data, d, pos)
	local n, p = d.n, d.p
	local best, bestAlpha = math.huge, 0
	for i = 0, n - 1 do
		local fi = i / (n - 1)
		local a = p[1] + (p[2] - p[1]) * fi
		local b = p[4] + (p[3] - p[4]) * fi
		for j = 0, n - 1 do
			local o = (d.first + i * n + j) * 20
			local v = a + (b - a) * (j / (n - 1)) + vec(data.dispVerts, o) * f32(data.dispVerts, o + 12)
			local dist = v:DistToSqr(pos)
			if dist < best then best, bestAlpha = dist, f32(data.dispVerts, o + 16) end
		end
	end
	return best, bestAlpha
end

-- Имя текстуры дисплейсмента в точке и признак второго слоя (смешивание трава/земля)
function BSP.DisplacementAt(pos)
	local data = BSP.Get()
	if not data then return end

	local best, bestDisp, bestAlpha = math.huge
	for pass = 1, 2 do
		for _, d in ipairs(data.disps) do
			local fits
			if pass == 1 then
				fits = insideQuad(d, pos)
			else -- вершины сильно сдвинуты вбок относительно исходной грани
				fits = d.center:DistToSqr(pos) < (d.radius * 1.5) ^ 2
			end
			if fits then
				local dist, alpha = nearestVert(data, d, pos)
				if dist < best then best, bestDisp, bestAlpha = dist, d, alpha end
			end
		end
		if bestDisp and best < bestDisp.radius ^ 2 then break end
	end

	if bestDisp then return bestDisp.texture, bestAlpha > 127 end
end
