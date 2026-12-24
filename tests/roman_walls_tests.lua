-- Roman wall style (#547): ring depths, curtain profile, gallery, post passes,
-- stairwells and doorways, on synthetic walled plans (single rectangle).
local eq = ...
local walls = dofile("src/medieval_walls.lua")
local features = dofile("src/medieval_wall_features.lua")
local profile = dofile("src/roman_wall_profile.lua")

local G = 10
local R = {x1 = 0, z1 = 0, x2 = 19, z2 = 15}
local function vk(x, y, z) return x .. ":" .. y .. ":" .. z end
local function node_info(name)
	if name == "air" then return {walkable = false} end
	return {walkable = true}
end
local function flat(x, y, z) return y <= G and "mcl_core:stone" or "air" end
local function never() return false end

local function roman_plan(streets)
	return {town_type = "roman", seed = 5, walled = true, boundary = {rects = {R}}, streets = streets or {}}
end
local function build(wall, get, protect)
	local changes, omissions = walls.inspect(wall, G, {get = get or flat}, node_info, protect or never)
	local grid = {}
	for _, c in ipairs(changes) do grid[vk(c.x, c.y, c.z)] = c end
	return grid, changes, omissions
end
local function name_at(grid, x, y, z)
	local c = grid[vk(x, y, z)]
	return c and c.name or "air"
end
local function cell_at(wall, x, z)
	for _, c in ipairs(wall.cells) do if c.x == x and c.z == z then return c end end
end
local SANDSTONE = {[profile.PLAIN] = true, [profile.SMOOTH] = true, [profile.SMOOTH2] = true}

-- Selection and plan shape.
do
	local plan = roman_plan()
	eq(walls.plan({town_type = "roman", seed = 5, boundary = plan.boundary, streets = {}}, true), nil,
		"an unwalled Roman plan gets no wall")
	eq(walls.plan(plan, false), nil, "a walled Roman plan can be forced off")
	local wall = walls.plan(plan)
	eq(wall.style, "roman", "Roman plans carry the style")
	eq(wall.seed, 5, "Roman plans carry the seed")
	local medieval = walls.plan({town_type = "medieval", seed = 5, boundary = plan.boundary, streets = {}}, true)
	eq(medieval.style, nil, "medieval walls carry no style")
	eq(medieval.cells[1].depth, nil, "medieval cells carry no depth")
	-- Three rows at distances 2, 3, 4 from the town, 276 cells in all.
	local per_depth = {}
	for _, c in ipairs(wall.cells) do
		local dx = c.x < R.x1 and R.x1 - c.x or c.x > R.x2 and c.x - R.x2 or 0
		local dz = c.z < R.z1 and R.z1 - c.z or c.z > R.z2 and c.z - R.z2 or 0
		eq(math.max(dx, dz), 2 + c.depth, "cell depth " .. c.depth .. " sits at distance " .. (2 + c.depth))
		per_depth[c.depth] = (per_depth[c.depth] or 0) + 1
	end
	eq(per_depth[0], 84, "inner row cell count")
	eq(per_depth[1], 92, "middle row cell count")
	eq(per_depth[2], 100, "outer row cell count")
	eq(#wall.cells, 276, "every row is a full ring")
end

-- Curtain profile on flat ground.
local wall = walls.plan(roman_plan())
local grid, changes, omissions = build(wall)
do
	eq(#omissions, 0, "flat terrain builds the whole Roman wall")
	local x = 10
	for _, row in ipairs({{-2, 0}, {-3, 1}, {-4, 2}}) do
		local z, depth = row[1], row[2]
		eq(name_at(grid, x, G + 1, z), profile.FOUNDATION, "plinth at g+1, depth " .. depth)
		eq(name_at(grid, x, G + 4, z), profile.BRICK, "brick band at g+4, depth " .. depth)
		eq(name_at(grid, x, G + 7, z), profile.PLAIN, "sandstone cap at g+7, depth " .. depth)
		for _, h in ipairs({2, 3}) do
			eq(SANDSTONE[name_at(grid, x, G + h, z)], true, "mottled sandstone at g+" .. h)
		end
		if depth == 1 then
			for _, h in ipairs({5, 6}) do eq(name_at(grid, x, G + h, z), "air", "gallery at g+" .. h) end
		else
			for _, h in ipairs({5, 6}) do
				eq(SANDSTONE[name_at(grid, x, G + h, z)], true, "mottled sandstone at g+" .. h .. " depth " .. depth)
			end
		end
		eq(name_at(grid, x, G + 9, z), "air", "nothing above the merlons")
	end
	eq(name_at(grid, x, G, -3), "air", "ground is left alone")
	-- Merlons: outer row only, 2 on 1 off along the wall.
	local pattern = {}
	for x2 = 0, 17 do
		pattern[#pattern + 1] = name_at(grid, x2, G + 8, -4) ~= "air" and 1 or 0
		eq(name_at(grid, x2, G + 8, -3), "air", "no merlon on the middle row")
		eq(name_at(grid, x2, G + 8, -2), "air", "no inner parapet")
	end
	for i, v in ipairs(pattern) do
		eq(v, profile.MERLON_PATTERN[(i - 1) % 3 + 1], "merlon rhythm at x=" .. (i - 1))
	end
	eq(name_at(grid, 10, G + 8, -4) == profile.PLAIN or name_at(grid, 11, G + 8, -4) == profile.PLAIN, true,
		"merlons are sandstone")
	-- Corners: continuous masonry, merlon on the outer corner square.
	eq(name_at(grid, -4, G + 7, -4), profile.PLAIN, "outer corner cap")
	eq(name_at(grid, -4, G + 8, -4), profile.PLAIN, "outer corner merlon")
	eq(name_at(grid, -3, G + 4, -3), profile.BRICK, "corner brick band")
	-- Gallery: the middle ring is one connected tunnel, corners included.
	local mid, start = {}, nil
	local count = 0
	for _, c in ipairs(wall.cells) do
		if c.depth == 1 then
			mid[c.x .. ":" .. c.z] = true
			count = count + 1
			start = start or c
			eq(name_at(grid, c.x, G + 5, c.z) ~= "air" and name_at(grid, c.x, G + 5, c.z) ~= profile.TORCH, false,
				"gallery cell is open")
			eq(name_at(grid, c.x, G + 6, c.z), "air", "gallery headroom")
			eq(name_at(grid, c.x, G + 4, c.z), profile.BRICK, "gallery floor")
		end
	end
	local seen, queue, reached = {}, {start}, 0
	seen[start.x .. ":" .. start.z] = true
	while #queue > 0 do
		local c = table.remove(queue)
		reached = reached + 1
		for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
			local k = (c.x + d[1]) .. ":" .. (c.z + d[2])
			if mid[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = {x = c.x + d[1], z = c.z + d[2]} end
		end
	end
	eq(reached, count, "the gallery runs unbroken around the whole ring")
	-- Torches stand on the gallery floor every eight nodes of straight wall.
	local torches = 0
	for _, c in ipairs(changes) do
		if c.name == profile.TORCH then
			torches = torches + 1
			eq(c.y, G + 5, "torch on the gallery floor")
			eq(c.param2, 1, "torch stands on the floor")
			eq((c.x == -3 or c.x == 22) and c.z % 8 or c.x % 8, 0, "torch spacing")
		end
	end
	eq(torches > 8, true, "the gallery is lit")
end

-- Foundation follows the terrain down.
do
	local dip = function(x, y, z)
		local top = (x == 10 and z == -3) and G - 3 or G
		return y <= top and "mcl_core:stone" or "air"
	end
	local g2 = build(walls.plan(roman_plan()), dip)
	for y = G - 2, G + 1 do eq(name_at(g2, 10, y, -3), profile.FOUNDATION, "smooth stone foundation at " .. (y - G)) end
	eq(name_at(g2, 10, G + 2, -3) ~= profile.FOUNDATION, true, "masonry starts above the plinth")
end

-- Mottling is deterministic, seeded and about the sample's mix.
do
	local counts = {[profile.SMOOTH2] = 0, [profile.SMOOTH] = 0, [profile.PLAIN] = 0}
	local differs, runs = false, 0
	local previous
	for x = 0, 59 do
		for y = 0, 9 do
			for z = 0, 9 do
				local n = profile.mottle(77, x, y, z)
				eq(n, profile.mottle(77, x, y, z), "mottle is deterministic")
				counts[n] = counts[n] + 1
				if n ~= profile.mottle(78, x, y, z) then differs = true end
				if n == previous then runs = runs + 1 end
				previous = n
			end
		end
	end
	eq(differs, true, "another seed mottles differently")
	local total = 6000
	local function near(n, expected, label)
		eq(math.abs(counts[n] / total - expected) < 0.03, true, label .. " share " .. counts[n] / total)
	end
	near(profile.SMOOTH2, 0.585, "smooth2")
	near(profile.SMOOTH, 0.323, "smooth")
	near(profile.PLAIN, 0.091, "plain")
	eq(runs < total * 0.5, true, "neighbouring nodes are not locked together")
	eq(profile.mottle(1, -5, -7, -9) ~= nil, true, "negative coordinates are fine")
end

-- Clearance: the outer row keeps the apron, the inner row clears one node.
do
	local tall = function(x, y, z)
		if y <= G then return "mcl_core:stone" end
		if (x == 10 and (z == -1 or z == -9 or z == -6 or z == 3)) and y <= G + 12 then return "test:block" end
		return "air"
	end
	local g2 = build(walls.plan(roman_plan()), tall)
	eq(g2[vk(10, G + 3, -1)] ~= nil and g2[vk(10, G + 3, -1)].name == "air", true, "the strip beside the town is cleared")
	eq(g2[vk(10, G, -1)], nil, "the strip keeps its ground")
	eq(g2[vk(10, G + 5, -9)] ~= nil and g2[vk(10, G + 5, -9)].name == "air", true, "the outer apron reaches distance 9")
	eq(g2[vk(10, G + 4, -9)], nil, "apron keeps terrain under its slope cap")
	eq(g2[vk(10, G + 12, -10)], nil, "nothing beyond the apron")
	eq(g2[vk(10, G + 5, 3)], nil, "inside the town is untouched")
	local b = walls.bounds(walls.plan(roman_plan()), G)
	eq(b.min.z, -9, "bounds reach the apron")
	eq(b.min.x, -9, "corner apron reaches distance 9")
	eq(b.max.x, 28, "bounds on the far side")
	eq(b.max.z, 24, "bounds on the far side in z")
end

-- The envelope covers the whole Roman wall.
do
	local w = walls.plan(roman_plan())
	local high = function(pos) return pos.x == 10 and pos.z == -3 and pos.y == G + 8 end
	walls.reserve(w, G, high)
	eq(cell_at(w, 10, -3).protected ~= nil, true, "a protected node at g+8 reserves the Roman cell")
	local _, _, om = build(w, flat, high)
	eq(om[1] and om[1].reason, "protected", "and omits it")
	local m = walls.plan({town_type = "medieval", seed = 5, boundary = {rects = {R}}, streets = {}}, true)
	walls.reserve(m, G, function(pos) return pos.x == 10 and pos.z == -1 and pos.y == G + 8 end)
	eq(cell_at(m, 10, -1).protected, nil, "the medieval envelope stays at g+5")
end

-- remaining_wall keeps the style and seed.
do
	local rest = features.remaining_wall(walls.plan(roman_plan()), {})
	eq(rest.style, "roman", "remaining wall keeps the style")
	eq(rest.seed, 5, "remaining wall keeps the seed")
end

-- Openings clear the full thickness; gallery ends beside them are sealed.
do
	local streets = {{id = 1, kind = "principal", rect = {x1 = 9, z1 = 0, x2 = 10, z2 = 15}}}
	local w = walls.plan(roman_plan(streets))
	for _, z in ipairs({-2, -3, -4}) do
		eq(cell_at(w, 9, z), nil, "road crossing clears row at z=" .. z)
		eq(cell_at(w, 10, z), nil, "road crossing clears row at z=" .. z)
	end
	eq(cell_at(w, 8, -3) ~= nil, true, "wall resumes beside the crossing")
	local g2 = build(w)
	eq(name_at(g2, 8, G + 5, -3) ~= "air" and name_at(g2, 8, G + 5, -3) ~= profile.TORCH, true, "gallery end is sealed at g+5")
	eq(SANDSTONE[name_at(g2, 8, G + 6, -3)], true, "gallery end is sealed at g+6")
	eq(SANDSTONE[name_at(g2, 11, G + 6, -3)], true, "the far end is sealed too")
	eq(name_at(g2, 7, G + 6, -3), "air", "the gallery stays open up to the seal")
end

-- A column omitted by the terrain fills its middle neighbour (partial station)
-- and ends the gallery beside it.
do
	local w = walls.plan(roman_plan())
	local blocked = function(pos) return pos.x == 5 and pos.z == -4 and pos.y == G + 2 end
	local g2, _, om = build(w, flat, blocked)
	eq(#om, 1, "one column is omitted")
	eq(SANDSTONE[name_at(g2, 5, G + 5, -3)], true, "middle cell beside a missing outer column is filled")
	eq(SANDSTONE[name_at(g2, 5, G + 6, -3)], true, "partial station fill reaches g+6")
	eq(name_at(g2, 4, G + 5, -3), "air", "the gallery stays open up to the filled cell")
	eq(name_at(g2, 6, G + 5, -3), "air", "and on the other side of it")
end

-- A feature footprint ends the gallery without a seal; posterns get no carving.
do
	local w = features.remaining_wall(walls.plan(roman_plan()), {{x1 = 8, x2 = 12, z1 = -6, z2 = -1}})
	w.placed_features = {{min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 10, z = -1}, direction = {x = 0, z = -1}}}
	local g2 = build(w)
	eq(name_at(g2, 7, G + 5, -3), "air", "the gallery meets a feature unsealed")
	eq(name_at(g2, 7, G + 1, -3) ~= "air", true, "a postern gets no stairwell")
	for _, c in pairs(g2) do eq(c.name ~= profile.STAIR, true, "no stairs without a tower") end
end

-- Stairwells and doorways.
local function tower_wall(placement, omit, footprint)
	local w = features.remaining_wall(walls.plan(roman_plan()), {footprint})
	w.placed_features = {placement}
	return w, build(w, flat, omit)
end
local function air_set(grid, x, z, from, to)
	for y = G + from, G + to do eq(name_at(grid, x, y, z), "air", ("air at %d,%d,%d"):format(x, y - G, z)) end
end
do
	-- Tower on the south wall; its clockwise face looks toward -x (k=1 at x=7).
	local fp = {x1 = 8, x2 = 12, z1 = -6, z2 = -1}
	local tower = {min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 10, z = -1},
		direction = {x = 0, z = -1}, tower = true}
	local w, g2, _, om = tower_wall(tower, nil, fp)
	eq(#om, 0, "no omissions beside the tower")
	local function at(k, h) return name_at(g2, 8 - k, G + h, -3) end
	local function stair(k, h) eq(at(k, h), profile.STAIR, ("stair at k=%d h=%d"):format(k, h))
		eq(g2[vk(8 - k, G + h, -3)].param2, 3, "stairs face up the run (-x)") end
	-- Lower tunnel: flat k=1..4, then climbing to the gallery at k=8.
	for k = 1, 4 do air_set(g2, 8 - k, -3, 1, 2) end
	stair(5, 1); stair(6, 2); stair(7, 3); stair(8, 4)
	air_set(g2, 3, -3, 2, 3); air_set(g2, 2, -3, 3, 4); air_set(g2, 1, -3, 4, 5); air_set(g2, 0, -3, 5, 6)
	-- Upper stair: gallery floor, then climbing over k=3..5 to the walk.
	air_set(g2, 7, -3, 5, 6); air_set(g2, 6, -3, 5, 6)
	stair(3, 5); stair(4, 6); stair(5, 7)
	air_set(g2, 5, -3, 6, 7); air_set(g2, 4, -3, 7, 8); air_set(g2, 3, -3, 8, 9)
	-- Cap opening over k=3..4 only; the walk stays solid at k=1..2 and beyond k=5.
	eq(at(1, 7) ~= "air" and at(2, 7) ~= "air", true, "the walk stays solid beside the tower")
	eq(at(3, 7), "air", "cap opened at k=3"); eq(at(4, 7), "air", "cap opened at k=4")
	eq(at(6, 7) ~= "air" and at(7, 7) ~= "air" and at(8, 7) ~= "air", true, "the walk continues past the stair")
	-- Fill under the upper stair, and solid separation between the two paths.
	eq(SANDSTONE[at(4, 5)], true, "fill under the upper stair"); eq(SANDSTONE[at(5, 5)] and SANDSTONE[at(5, 6)], true,
		"gallery filled under the stair top")
	local lower_top = {2, 2, 2, 2, 3}
	local upper_bottom = {5, 5, 6, 7, 8}
	for k = 1, 5 do
		local solid = 0
		for h = lower_top[k] + 1, upper_bottom[k] - 1 do
			if at(k, h) ~= "air" then solid = solid + 1 end
		end
		eq(solid >= 2 and solid == upper_bottom[k] - lower_top[k] - 1, true, "solid separation at k=" .. k)
	end
	-- Rows beside the stairwell stay closed and its end meets the open gallery.
	for k = 1, 8 do
		for _, z in ipairs({-2, -4}) do
			eq(name_at(g2, 8 - k, G + 2, z) ~= "air" and name_at(g2, 8 - k, G + 5, z) ~= "air", true,
				"walls stay closed beside the stairwell")
		end
	end
	eq(name_at(g2, -1, G + 5, -3), "air", "the gallery continues past the stairwell")
	-- Doorways: L1 and L2 on the clockwise side, L2 on the other side.
	air_set(g2, 8, -3, 1, 2); air_set(g2, 8, -3, 5, 6); air_set(g2, 12, -3, 5, 6)
	eq(name_at(g2, 12, G + 1, -3), "air", "no L1 doorway on the counter-clockwise side")
	eq(g2[vk(12, G + 1, -3)], nil, "and nothing is written there")
	for x2 = 0, 7 do eq(name_at(g2, x2, G + 8, -3), "air", "nothing above the walk") end
end

-- A deeper tower wall gets a deeper doorway.
do
	local fp = {x1 = 8, x2 = 12, z1 = -6, z2 = -1}
	local tower = {min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 10, z = -1},
		direction = {x = 0, z = -1}, tower = true, inset = 2}
	local _, g2 = tower_wall(tower, nil, fp)
	air_set(g2, 8, -3, 5, 6); air_set(g2, 9, -3, 5, 6); air_set(g2, 11, -3, 5, 6); air_set(g2, 12, -3, 5, 6)
end

-- Omission fallback: a missing column anywhere in the 24 keeps the gallery.
do
	local fp = {x1 = 8, x2 = 12, z1 = -6, z2 = -1}
	local tower = {min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 10, z = -1},
		direction = {x = 0, z = -1}, tower = true}
	for _, spot in ipairs({{2, -4}, {7, -2}, {0, -3}}) do
		local _, g2, _, om = tower_wall(tower, function(pos)
			return pos.x == spot[1] and pos.z == spot[2] and pos.y == G + 3 end, fp)
		eq(#om, 1, "the column is omitted")
		for _, c in pairs(g2) do eq(c.name ~= profile.STAIR, true, "no stairs when a column is missing") end
		eq(name_at(g2, 8, G + 1, -3), "air", "no L1 doorway without the stairwell")
		eq(g2[vk(8, G + 1, -3)], nil, "and no change at all there")
		eq(name_at(g2, 3, G + 1, -3) ~= "air", true, "no tunnel is cut")
		eq(g2[vk(8, G + 5, -3)] ~= nil and g2[vk(8, G + 5, -3)].name == "air" or spot[1] == 7, true,
			"the L2 doorway stays where the gallery is open")
	end
	-- A stairwell that would run into a postern footprint is skipped.
	local w = features.remaining_wall(walls.plan(roman_plan()), {fp, {x1 = 3, x2 = 4, z1 = -6, z2 = -1}})
	w.placed_features = {tower}
	local g2 = build(w)
	for _, c in pairs(g2) do eq(c.name ~= profile.STAIR, true, "no stairs through a feature footprint") end
	-- ... and so is one that would meet an opening.
	local streets = {{id = 1, kind = "principal", rect = {x1 = 2, z1 = 0, x2 = 3, z2 = 15}}}
	local w2 = features.remaining_wall(walls.plan(roman_plan(streets)), {fp})
	w2.placed_features = {tower}
	local g3 = build(w2)
	for _, c in pairs(g3) do eq(c.name ~= profile.STAIR, true, "no stairs through a road opening") end
end

-- A corner tower: clockwise side is the west wall going north from the SW corner.
do
	local fp = {x1 = -6, x2 = -1, z1 = -6, z2 = -1}
	local tower = {min = {x = -6, y = G, z = -6}, max = {x = -1, y = G + 10, z = -1},
		corner = {direction = {x = -1, z = -1}}, tower = true}
	local w = features.remaining_wall(walls.plan(roman_plan()), {fp})
	w.placed_features = {tower}
	local g2 = build(w)
	local function at(k, h) return name_at(g2, -3, G + h, k - 1) end
	for k = 1, 4 do eq(at(k, 1), "air", "corner tunnel flat at k=" .. k) end
	eq(g2[vk(-3, G + 5, 2)].name, profile.STAIR, "corner stairs climb along the west wall")
	eq(g2[vk(-3, G + 5, 2)].param2, 0, "facing north")
	eq(name_at(g2, -3, G + 5, -1), "air", "corner doorway on the west side")
	eq(name_at(g2, -1, G + 5, -3), "air", "corner doorway on the south side")
end

-- Carve works on its own through the public API.
do
	local w = walls.plan(roman_plan())
	local written = {}
	local g2, changes = build(w)
	for _, c in ipairs(changes) do written[vk(c.x, c.y, c.z)] = c end
	local out = profile.carve(w, {{min = {x = 8, z = -6}, max = {x = 12, z = -1}, direction = {x = 0, z = -1}, tower = true}},
		G, written, never)
	eq(type(out), "table", "carve returns its new changes")
end
