-- Golden pin (#547): medieval plan/bounds/reserve/inspect/inspect_graded output
-- on synthetic terrain must stay byte-identical while wall styles are added.
-- The digest was taken from the code before any style work. A deliberate change
-- to medieval wall output must re-pin it; nothing else should. Re-pinned for
-- the road-stub apron (#576): only the sloped-terrain cases changed.
local eq = ...
local walls = dofile("src/medieval_walls.lua")

local function serialize(v, out)
	local t = type(v)
	if t == "table" then
		local keys = {}
		for k in pairs(v) do
			if type(k) ~= "string" or k:sub(1, 1) ~= "_" then keys[#keys + 1] = k end
		end
		table.sort(keys, function(a, b)
			if type(a) == type(b) then return a < b end
			return type(a) < type(b)
		end)
		out[#out + 1] = "{"
		for _, k in ipairs(keys) do
			out[#out + 1] = tostring(k) .. "="
			serialize(v[k], out)
			out[#out + 1] = ","
		end
		out[#out + 1] = "}"
	else
		out[#out + 1] = t:sub(1, 1) .. tostring(v)
	end
	return out
end

local function digest(text)
	local a, b = 7, 11
	for i = 1, #text do
		local c = text:byte(i)
		a = (a * 31 + c) % 4294967291
		b = (b * 131 + c + i) % 4294967279
	end
	return ("%08x%08x:%d"):format(a, b, #text)
end

local GROUND = 10
local function node_info(name)
	if name == "air" then return {walkable = false} end
	if name == "test:water" then return {liquid = true, walkable = false} end
	if name == "test:tree" then return {walkable = true, tree = true} end
	if name == "test:bush" then return {vegetation = true, walkable = false} end
	return {walkable = true}
end

local function surface(kind, x, z)
	if kind == "slope" then return GROUND + math.floor(x / 3) - 2 end
	return GROUND
end
local terrains = {
	flat = function(x, y, z)
		if y <= GROUND then return "mcl_core:stone" end
		if y == GROUND + 1 and (x + z) % 7 == 0 then return "test:tree" end
		if y == GROUND + 1 and (x * z) % 5 == 0 then return "test:bush" end
		return "air"
	end,
	slope = function(x, y, z)
		if y <= surface("slope", x, z) then return "mcl_core:stone" end
		return "air"
	end,
	water = function(x, y, z)
		-- Shallow water on the west side, water too deep to bridge on the south.
		if z < 0 then return y <= GROUND - 45 and "mcl_core:stone" or y <= GROUND - 1 and "test:water" or "air" end
		if x < 0 then return y <= GROUND - 8 and "mcl_core:stone" or y <= GROUND - 1 and "test:water" or "air" end
		return y <= GROUND and "mcl_core:stone" or "air"
	end,
	protected = function(x, y, z)
		return y <= GROUND and "mcl_core:stone" or "air"
	end,
	floating = function(x, y, z)
		if z > 8 then return y <= GROUND - 40 and "mcl_core:stone" or "air" end
		return y <= GROUND and "mcl_core:stone" or "air"
	end,
}
local protections = {
	protected = function(pos)
		return (pos.x == -1 and pos.z == 3 and pos.y == GROUND + 1)
			or (pos.x == 4 and pos.z == -1 and pos.y == GROUND)
			or (pos.x == 15 and pos.z == 5 and pos.y == GROUND + 3)
			or (pos.x == 6 and pos.z == 14 and pos.y == GROUND + 2)
	end,
}
local never = function() return false end

local function make_plan(seed)
	local rects = {{x1 = 0, z1 = 0, x2 = 11, z2 = 9}}
	if seed % 2 == 0 then rects[2] = {x1 = 3, z1 = 10, x2 = 8, z2 = 13} end
	if seed % 3 == 0 then rects[#rects + 1] = {x1 = 12, z1 = 2, x2 = 14, z2 = 6} end
	local streets = {{id = 1, kind = "principal", rect = {x1 = 4, z1 = 0, x2 = 5, z2 = 9}}}
	if seed % 2 == 1 then
		streets[2] = {id = 2, kind = "secondary", rect = {x1 = 0, z1 = 3, x2 = 11, z2 = 4}}
	end
	return {town_type = "medieval", seed = seed, boundary = {rects = rects}, streets = streets}
end

local function run(seed, name)
	local out = {}
	local get = terrains[name]
	local region = {get = get}
	local protect = protections[name] or never
	local plan = make_plan(seed)
	local wall = walls.plan(plan, true)
	serialize(wall, out)
	walls.reserve(wall, GROUND, protect)
	serialize(wall, out)
	serialize(walls.bounds(wall, GROUND), out)
	local fresh = walls.plan(plan, true)
	local changes, omissions = walls.inspect(fresh, GROUND, region, node_info, protect)
	serialize({changes, omissions}, out)
	local graded = walls.plan(plan, true)
	serialize({walls.inspect_graded(graded, GROUND, region, node_info, protect)}, out)
	local reserved = walls.plan(plan, true)
	walls.reserve(reserved, GROUND, protect)
	serialize({walls.inspect(reserved, GROUND, region, node_info, protect)}, out)
	return table.concat(out)
end

local names = {"flat", "slope", "water", "protected", "floating"}
local total = {}
for _, seed in ipairs({1, 2, 3, 6}) do
	for _, name in ipairs(names) do total[#total + 1] = seed .. name .. run(seed, name) end
end
local text = table.concat(total, "\n")
eq(digest(text), "c24ab14139bacf1d:2104741", "medieval wall output matches the pre-style golden digest")
