-- Roman wall style (#547): ring depths, curtain profile, gallery, post passes,
-- stairwells and doorways, on synthetic walled plans (single rectangle).
local eq = ...
local walls = dofile("src/medieval_walls.lua")
local features = dofile("src/medieval_wall_features.lua")
local profile = dofile("src/roman_wall_profile.lua")

local G = 10
local R = {x1 = 1, z1 = 1, x2 = 20, z2 = 16}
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
	-- Three rows at distances 3, 4, 5 from the town, 300 cells in all.
	local per_depth = {}
	for _, c in ipairs(wall.cells) do
		local dx = c.x < R.x1 and R.x1 - c.x or c.x > R.x2 and c.x - R.x2 or 0
		local dz = c.z < R.z1 and R.z1 - c.z or c.z > R.z2 and c.z - R.z2 or 0
		eq(math.max(dx, dz), 3 + c.depth, "cell depth " .. c.depth .. " sits at distance " .. (3 + c.depth))
		per_depth[c.depth] = (per_depth[c.depth] or 0) + 1
	end
	eq(per_depth[0], 92, "inner row cell count")
	eq(per_depth[1], 100, "middle row cell count")
	eq(per_depth[2], 108, "outer row cell count")
	eq(#wall.cells, 300, "every row is a full ring")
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
			eq(name_at(grid, c.x, G + 5, c.z), "air", "gallery cell is open")
			local head = name_at(grid, c.x, G + 6, c.z)
			eq(head == "air" or head == profile.TORCH, true, "gallery headroom")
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
			eq(c.y, G + 6, "torch at g+6")
			local want = c.z == -3 and 5 or c.z == 20 and 4 or c.x == -3 and 3 or 2
			eq(c.param2, want, "torch is mounted on the outer wall")
			eq((c.x == -3 or c.x == 24) and c.z % 8 or c.x % 8, 0, "torch spacing")
		end
	end
	eq(torches > 8, true, "the gallery is lit")
end

-- Foundation follows the terrain down: stone brick below ground, smooth stone
-- plinth at g and g+1 only.
do
	local dip = function(x, y, z)
		local top = (x == 10 and z == -3) and G - 3 or G
		return y <= top and "mcl_core:stone" or "air"
	end
	local g2, changes2 = build(walls.plan(roman_plan()), dip)
	for y = G - 2, G - 1 do eq(name_at(g2, 10, y, -3), profile.STONE_BRICK, "stone brick below ground at " .. (y - G)) end
	for y = G, G + 1 do eq(name_at(g2, 10, y, -3), profile.FOUNDATION, "smooth stone plinth at " .. (y - G)) end
	eq(name_at(g2, 10, G + 2, -3) ~= profile.FOUNDATION, true, "masonry starts above the plinth")
	local smooth_below = false
	for _, c in ipairs(changes2) do
		if c.x == 10 and c.z == -3 and c.y < G and c.name == profile.FOUNDATION then smooth_below = true end
	end
	eq(smooth_below, false, "no smooth stone below ground")
end

-- The Roman feature foundation (fill under towers, gates and posterns) is stone
-- brick, the same node as medieval walls.
do
	eq(walls.STYLES.roman.foundation, profile.STONE_BRICK, "Roman feature foundation is stone brick")
	eq(walls.STYLES.roman.foundation, "mcl_core:stonebrick", "stone brick is the medieval brick node")
	local listed = false
	for _, n in ipairs(profile.NODES) do if n == profile.STONE_BRICK then listed = true end end
	eq(listed, true, "stone brick is a Roman wall node")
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

-- Clearance: the outer row keeps the apron, the inner row clears the two-node strip.
do
	local tall = function(x, y, z)
		if y <= G then return "mcl_core:stone" end
		if (x == 10 and (z == -1 or z == -9 or z == -6 or z == 3)) and y <= G + 12 then return "test:block" end
		return "air"
	end
	local g2 = build(walls.plan(roman_plan()), tall)
	eq(g2[vk(10, G + 3, -1)] ~= nil and g2[vk(10, G + 3, -1)].name == "air", true, "the strip beside the town is cleared")
	eq(g2[vk(10, G, -1)], nil, "the strip keeps its ground")
	eq(g2[vk(10, G + 5, -9)] ~= nil and g2[vk(10, G + 5, -9)].name == "air", true, "the outer apron reaches distance 10")
	eq(g2[vk(10, G + 4, -9)], nil, "apron keeps terrain under its slope cap")
	eq(g2[vk(10, G + 12, -10)], nil, "nothing beyond the apron")
	eq(g2[vk(10, G + 5, 3)], nil, "inside the town is untouched")
	local b = walls.bounds(walls.plan(roman_plan()), G)
	eq(b.min.z, -9, "bounds reach the apron")
	eq(b.min.x, -9, "corner apron reaches distance 10")
	eq(b.max.x, 30, "bounds on the far side")
	eq(b.max.z, 26, "bounds on the far side in z")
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
	walls.reserve(m, G, function(pos) return pos.x == 10 and pos.z == 0 and pos.y == G + 8 end)
	eq(cell_at(m, 10, 0).protected, nil, "the medieval envelope stays at g+5")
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
	eq(name_at(g2, 8, G + 5, -3) ~= "air", true, "gallery end is sealed at g+5")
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

-- Stairwells and doorways. The tower body wall is 1 thick; `inset` rows lie
-- beyond it along the wall at each end and are rewritten with the curtain.
local function tower_wall(placement, omit, footprint)
	local w = features.remaining_wall(walls.plan(roman_plan()), {footprint})
	w.placed_features = {placement}
	return w, build(w, flat, omit)
end
local function air_set(grid, x, z, from, to)
	for y = G + from, G + to do local n = name_at(grid, x, y, z); eq(n == profile.TORCH and "air" or n, "air", ("air at %d,%d,%d"):format(x, y - G, z)) end
end
local FP = {x1 = 8, x2 = 12, z1 = -6, z2 = -1}
local function south_tower(n)
	return {min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 10, z = -1},
		direction = {x = 0, z = -1}, tower = true, inset = {cw = n, ccw = n}}
end
for n = 0, 1 do
	-- Tower on the south wall; its clockwise run looks toward -x. The body
	-- wall row is x = 8 + n, station k=1 is x = 7 + n.
	local label = " (inset " .. n .. ")"
	local w, g2, _, om = tower_wall(south_tower(n), nil, FP)
	eq(#om, 0, "no omissions beside the tower" .. label)
	local function X(k) return 8 + n - k end
	local function at(k, h) return name_at(g2, X(k), G + h, -3) end
	local function stair(k, h)
		eq(at(k, h), profile.STAIR, ("stair at k=%d h=%d%s"):format(k, h, label))
		eq(g2[vk(X(k), G + h, -3)].param2, 3, "stairs face up the run (-x)")
	end
	-- Lower tunnel: flat k=1..5, then climbing to the gallery at k=9. Three
	-- free nodes above the column before the first step and above every step
	-- that has a higher one after it (#560); the last step meets the gallery.
	for k = 1, 5 do air_set(g2, X(k), -3, 1, 2) end
	stair(6, 1); stair(7, 2); stair(8, 3); stair(9, 4)
	air_set(g2, X(5), -3, 3, 3)
	air_set(g2, X(6), -3, 2, 4); air_set(g2, X(7), -3, 3, 5); air_set(g2, X(8), -3, 4, 6); air_set(g2, X(9), -3, 5, 6)
	-- Upper stair: gallery floor (k=1..3), then climbing over k=4..6 to the walk.
	for k = 1, 3 do air_set(g2, X(k), -3, 5, 6) end
	air_set(g2, X(3), -3, 7, 7)
	stair(4, 5); stair(5, 6); stair(6, 7)
	air_set(g2, X(4), -3, 6, 8); air_set(g2, X(5), -3, 7, 9); air_set(g2, X(6), -3, 8, 9)
	-- Cap opening over k=3..5 only; the walk stays solid at k=1..2 (room to
	-- walk round the opening) and beyond k=6.
	eq(at(1, 7) ~= "air" and at(2, 7) ~= "air", true, "the walk stays solid beside the tower" .. label)
	for k = 3, 5 do eq(at(k, 7), "air", "cap opened at k=" .. k) end
	for k = 7, 9 do eq(at(k, 7) ~= "air", true, "the walk continues past the stair at k=" .. k) end
	eq(SANDSTONE[at(5, 5)], true, "fill under the upper stair")
	eq(SANDSTONE[at(6, 5)] and SANDSTONE[at(6, 6)], true, "gallery filled under the stair top")
	-- Between the flights: what is not carved stays solid, so each flight keeps
	-- its own floor, support and ceiling.
	local lower_top = {2, 2, 2, 3, 3, 4, 5, 6, 6}
	local upper_bottom = {5, 5, 5, 5, 6, 7, 8, 9, 9}
	for k = 1, 6 do
		for h = lower_top[k] + 1, upper_bottom[k] - 1 do
			eq(at(k, h) ~= "air", true, ("solid between the flights at k=%d h=%d"):format(k, h))
		end
	end
	for k = 1, 9 do
		for _, z in ipairs({-2, -4}) do
			eq(name_at(g2, X(k), G + 2, z) ~= "air" and name_at(g2, X(k), G + 5, z) ~= "air", true,
				"walls stay closed beside the stairwell" .. label)
		end
	end
	eq(name_at(g2, X(10), G + 5, -3), "air", "the gallery continues past the stairwell")
	-- Doorways in the body wall row: L1 and L2 clockwise, L2 counter-clockwise.
	air_set(g2, 8 + n, -3, 1, 2); air_set(g2, 8 + n, -3, 5, 6); air_set(g2, 12 - n, -3, 5, 6)
	eq(g2[vk(12 - n, G + 1, -3)], nil, "no L1 doorway on the counter-clockwise side" .. label)
	-- Inset rows hold the curtain profile, with the gallery open through them.
	for i = 1, n do
		local xs = {8 + n - i, 12 - n + i}
		for _, x in ipairs(xs) do
			eq(name_at(g2, x, G + 4, -3), profile.BRICK, "inset row band" .. label)
			eq(name_at(g2, x, G + 7, -2), profile.PLAIN, "inset row cap" .. label)
			eq(name_at(g2, x, G + 7, -4), profile.PLAIN, "inset row cap, outer" .. label)
			eq(name_at(g2, x, G + 5, -3), "air", "inset row gallery" .. label)
			eq(name_at(g2, x, G + 6, -3), "air", "inset row gallery headroom" .. label)
			eq(g2[vk(x, G + 8, -2)] ~= nil and g2[vk(x, G + 8, -2)].name == "air", true,
				"inset rows are rewritten up to the walk" .. label)
		end
	end
	for x2 = 0, 7 do eq(name_at(g2, x2, G + 8, -3), "air", "nothing above the walk") end
	-- The ccw gallery is open from the far side up to its body wall row.
	air_set(g2, 13, -3, 5, 6)
end

-- Headroom (#560): walk the built nodes up both flights. A player steps up
-- half a node at a time with a box 1.8 tall that still overlaps the column
-- behind, so the column before the first step and every stair that has a
-- higher step after it need 3 free nodes above the surface; every other
-- position on the way needs the gallery's 2. Checked for the inline tower and
-- for the corner tower of every diagonal (#561): `pos(k, r)` is the x, z of
-- station k (1 at the tower's clockwise face) on wall row r (0 the middle, +1
-- the inner row toward the town).
do
	local function solid(grid, x, y, z)
		if y <= G then return true end
		local n = name_at(grid, x, y, z)
		return n ~= "air" and n ~= profile.TORCH
	end
	local function free(grid, x, y, z) return not solid(grid, x, y, z) end
	local function is_stair(grid, x, y, z) return name_at(grid, x, y, z) == profile.STAIR end
	-- Climb along the middle row from column k0 with feet node s0 on the floor
	-- until feet reach node goal on a floor. Returns {{k, base, need}}.
	local function climb(grid, pos, k0, s0, goal)
		local out, k, s, onstair = {}, k0, s0, false
		while true do
			local base = onstair and s + 1 or s
			local nx, nz = pos(k + 1, 0)
			local up_stair, next_s, next_on
			if is_stair(grid, nx, s + 1, nz) and onstair then
				up_stair, next_s, next_on = true, s + 1, true
			elseif not onstair and is_stair(grid, nx, s, nz) then
				up_stair, next_s, next_on = true, s, true
			elseif onstair and solid(grid, nx, s, nz) and not is_stair(grid, nx, s, nz) then
				next_s, next_on = s + 1, false
			elseif not onstair and solid(grid, nx, s - 1, nz) and not is_stair(grid, nx, s - 1, nz) then
				next_s, next_on = s, false
			else
				error(("no way on from column %d (feet node %d)"):format(k, s))
			end
			out[#out + 1] = {k = k, base = base, need = up_stair and 3 or 2}
			if not next_on and next_s == goal then break end
			k, s, onstair = k + 1, next_s, next_on
		end
		return out
	end
	local function headroom(g2, pos, label)
		-- Lower flight: ground tunnel to the gallery floor.
		local lower = climb(g2, pos, 1, G + 1, G + 5)
		local tall = {}
		for _, c in ipairs(lower) do
			local x, z = pos(c.k, 0)
			for y = c.base, c.base + c.need - 1 do
				eq(free(g2, x, y, z), true, ("lower flight: k=%d has air at feet+%d%s"):format(c.k, y - c.base, label))
			end
			if c.need == 3 then tall[#tall + 1] = c.k end
		end
		eq(table.concat(tall, ","), "5,6,7,8", "lower flight: 3 free nodes from the column before the first step" .. label)
		-- Upper flight: gallery floor to the wall walk.
		local upper = climb(g2, pos, 1, G + 5, G + 8)
		tall = {}
		for _, c in ipairs(upper) do
			local x, z = pos(c.k, 0)
			for y = c.base, c.base + c.need - 1 do
				eq(free(g2, x, y, z), true, ("upper flight: k=%d has air at feet+%d%s"):format(c.k, y - c.base, label))
			end
			if c.need == 3 then tall[#tall + 1] = c.k end
		end
		eq(table.concat(tall, ","), "3,4,5", "upper flight: 3 free nodes from the column before the first step" .. label)
		-- The walk: a standable route round the opening, and no other hole.
		local function standable(k, r)
			local x, z = pos(k, r)
			return solid(g2, x, G + 7, z) and not is_stair(g2, x, G + 7, z)
				and free(g2, x, G + 8, z) and free(g2, x, G + 9, z)
		end
		local holes = {}
		for k = 1, 9 do
			for r = -1, 1 do
				local x, z = pos(k, r)
				eq(solid(g2, x, G + 7, z) or (r == 0 and k >= 3 and k <= 6), true,
					("no hole in the walk at k=%d r=%d%s"):format(k, r, label))
			end
			if not standable(k, 0) then holes[#holes + 1] = k end
		end
		eq(table.concat(holes, ","), "3,4,5,6", "only the stair opening interrupts the middle of the walk" .. label)
		eq(standable(1, 0) and standable(2, 0), true, "the walk is whole beside the tower" .. label)
		local seen, queue = {["2:0"] = true}, {{2, 0}}
		local i = 1
		while queue[i] do
			local k, r = queue[i][1], queue[i][2]
			i = i + 1
			for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
				local nk, nr = k + d[1], r + d[2]
				if not seen[nk .. ":" .. nr] and nk >= 1 and nk <= 9 and nr >= -1 and nr <= 1 and standable(nk, nr) then
					seen[nk .. ":" .. nr] = true
					queue[#queue + 1] = {nk, nr}
				end
			end
		end
		eq(seen["7:0"], true, "a route round the opening reaches the walk beyond it" .. label)
		eq(seen["5:1"], true, "the inner row passes the opening" .. label)
	end
	for n = 0, 1 do
		local _, g2 = tower_wall(south_tower(n), nil, FP)
		headroom(g2, function(k, r) return 8 + n - k, -3 + r end, " (inset " .. n .. ")")
	end
	for _, d in ipairs({{x = 1, z = 1}, {x = 1, z = -1}, {x = -1, z = 1}, {x = -1, z = -1}}) do
		local xr = d.x > 0 and {R.x2 + 2, R.x2 + 7} or {R.x1 - 7, R.x1 - 2}
		local zr = d.z > 0 and {R.z2 + 2, R.z2 + 7} or {R.z1 - 7, R.z1 - 2}
		local tower = {min = {x = xr[1], y = G, z = zr[1]}, max = {x = xr[2], y = G + 10, z = zr[2]},
			corner = {direction = d}, tower = true, inset = {cw = 0, ccw = 0}}
		local _, g2 = tower_wall(tower, nil, {x1 = xr[1], x2 = xr[2], z1 = zr[1], z2 = zr[2]})
		-- Clockwise run: x normal for NE and SW, z normal otherwise.
		local m = d.x == d.z and {x = d.x, z = 0} or {x = 0, z = d.z}
		local t = {x = m.z, z = 0 - m.x}
		local middle = m.x ~= 0 and (m.x > 0 and R.x2 + 4 or R.x1 - 4) or (m.z > 0 and R.z2 + 4 or R.z1 - 4)
		local start = t.x ~= 0 and (t.x > 0 and tower.max.x + 1 or tower.min.x - 1)
			or (t.z > 0 and tower.max.z + 1 or tower.min.z - 1)
		local function pos(k, r)
			local along = start + (k - 1) * (t.x ~= 0 and t.x or t.z)
			if m.x ~= 0 then return middle - r * m.x, along end
			return along, middle - r * m.z
		end
		headroom(g2, pos, (" (corner %d,%d)"):format(d.x, d.z))
	end
end

-- Omission fallback: a missing column anywhere in the 24 keeps the gallery.
do
	local fp = FP
	local tower = south_tower(1)
	for _, spot in ipairs({{2, -4}, {7, -2}, {1, -3}}) do
		local _, g2, _, om = tower_wall(tower, function(pos)
			return pos.x == spot[1] and pos.z == spot[2] and pos.y == G + 3 end, fp)
		eq(#om, 1, "the column is omitted")
		for _, c in pairs(g2) do eq(c.name ~= profile.STAIR, true, "no stairs when a column is missing") end
		eq(g2[vk(9, G + 1, -3)], nil, "no L1 doorway without the stairwell")
		eq(name_at(g2, 4, G + 1, -3) ~= "air", true, "no tunnel is cut")
		eq(g2[vk(9, G + 5, -3)] ~= nil and g2[vk(9, G + 5, -3)].name == "air" or spot[1] == 7, true,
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
		corner = {direction = {x = -1, z = -1}}, tower = true, inset = {cw = 0, ccw = 0}}
	local w = features.remaining_wall(walls.plan(roman_plan()), {fp})
	w.placed_features = {tower}
	local g2 = build(w)
	local function at(k, h) return name_at(g2, -3, G + h, k - 1) end
	for k = 1, 5 do eq(at(k, 1), "air", "corner tunnel flat at k=" .. k) end
	eq(g2[vk(-3, G + 5, 3)].name, profile.STAIR, "corner stairs climb along the west wall")
	eq(g2[vk(-3, G + 5, 3)].param2, 0, "facing north")
	eq(name_at(g2, -3, G + 5, -1), "air", "corner doorway on the west side")
	eq(name_at(g2, -1, G + 5, -3), "air", "corner doorway on the south side")
end

-- Carve works on its own through the public API, and a protected stairwell
-- voxel skips the stairwell but not the doorway.
do
	local function prepare()
		local w = features.remaining_wall(walls.plan(roman_plan()), {FP})
		local _, changes = build(w)
		local written = {}
		for _, c in ipairs(changes) do
			if c.name ~= profile.TORCH then written[vk(c.x, c.y, c.z)] = c end
		end
		return w, written
	end
	local tower = south_tower(1)
	local w, written = prepare()
	local out = profile.carve(w, {tower}, G, written, never)
	eq(#out > 0, true, "carve returns its new changes")
	eq(written[vk(5, G + 5, -3)] and written[vk(5, G + 5, -3)].name, profile.STAIR, "carve places the upper stair")
	eq(written[vk(7, G + 1, -3)], nil, "and cuts the tunnel out of the wall")
	local door = false
	for _, c in ipairs(out) do
		if c.x == 9 and c.z == -3 and c.y == G + 5 and c.name == "air" then door = true end
	end
	eq(door, true, "carve returns the L2 doorway")
	w, written = prepare()
	out = profile.carve(w, {tower}, G, written, function(pos) return pos.x == 5 and pos.y == G + 5 and pos.z == -3 end)
	for _, c in pairs(written) do eq(c.name ~= profile.STAIR, true, "a protected stairwell voxel skips the stairwell") end
	eq(written[vk(7, G + 1, -3)] ~= nil, true, "the tunnel is not cut")
	eq(written[vk(5, G + 5, -3)], nil, "the gallery stays open")
	door = false
	for _, c in ipairs(out) do
		if c.x == 9 and c.z == -3 and c.y == G + 5 then door = true end
	end
	eq(door, true, "the doorway is still cut")
end

-- Corner towers: the clockwise run for every diagonal.
do
	local FACEDIR = {["0:1"] = 0, ["1:0"] = 1, ["0:-1"] = 2, ["-1:0"] = 3}
	for _, d in ipairs({{x = 1, z = 1}, {x = 1, z = -1}, {x = -1, z = 1}, {x = -1, z = -1}}) do
		local xr = d.x > 0 and {R.x2 + 2, R.x2 + 7} or {R.x1 - 7, R.x1 - 2}
		local zr = d.z > 0 and {R.z2 + 2, R.z2 + 7} or {R.z1 - 7, R.z1 - 2}
		local fp = {x1 = xr[1], x2 = xr[2], z1 = zr[1], z2 = zr[2]}
		local tower = {min = {x = xr[1], y = G, z = zr[1]}, max = {x = xr[2], y = G + 10, z = zr[2]},
			corner = {direction = d}, tower = true, inset = {cw = 0, ccw = 0}}
		local w = features.remaining_wall(walls.plan(roman_plan()), {fp})
		w.placed_features = {tower}
		local g2 = build(w)
		-- Clockwise run: x normal for NE and SW, z normal otherwise.
		local m = d.x == d.z and {x = d.x, z = 0} or {x = 0, z = d.z}
		local t = {x = m.z, z = 0 - m.x}
		local mx = m.x ~= 0 and (d.x > 0 and R.x2 + 4 or R.x1 - 4)
		local mz = m.z ~= 0 and (d.z > 0 and R.z2 + 4 or R.z1 - 4)
		local x0 = mx or (t.x > 0 and xr[2] + 1 or xr[1] - 1)
		local z0 = mz or (t.z > 0 and zr[2] + 1 or zr[1] - 1)
		local at = g2[vk(x0 + 3 * t.x, G + 5, z0 + 3 * t.z)]
		local label = ("corner %d,%d"):format(d.x, d.z)
		eq(at and at.name, profile.STAIR, label .. " stairs run along the clockwise wall")
		eq(at and at.param2, FACEDIR[t.x .. ":" .. t.z], label .. " stairs face up the run")
	end
end

-- The generator owns a postern above the brick band: the gallery runs over it.
do
	local w = features.remaining_wall(walls.plan(roman_plan()), {FP})
	w.placed_features = {{min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 6, z = -1},
		direction = {x = 0, z = -1}, postern = true}}
	local g2, changes = build(w)
	for x = 8, 12 do
		for _, z in ipairs({-2, -3, -4}) do
			for y = G + 1, G + 4 do eq(g2[vk(x, y, z)], nil, "the postern template keeps g+1..g+4") end
			eq(name_at(g2, x, G + 7, z), profile.PLAIN, "cap over the postern")
			eq(name_at(g2, x, G + 4, z), "air", "band is the template's")
		end
		for _, h in ipairs({5, 6}) do
			local n = name_at(g2, x, G + h, -3)
			eq(n == "air" or n == profile.TORCH, true, "gallery open over the postern")
			for _, z in ipairs({-2, -4}) do
				eq(SANDSTONE[name_at(g2, x, G + h, z)], true, "walls beside the gallery over the postern")
			end
		end
		local merlon = name_at(g2, x, G + 8, -4) ~= "air" and 1 or 0
		eq(merlon, profile.MERLON_PATTERN[x % 3 + 1], "merlon rhythm continues over the postern")
		eq(g2[vk(x, G + 8, -3)] ~= nil and g2[vk(x, G + 8, -3)].name or "air", "air", "no merlon on the middle row")
	end
	-- Continuous: every gallery voxel along the south wall is open.
	for x = -2, 21 do
		eq(name_at(g2, x, G + 5, -3), "air", "gallery continuous at x=" .. x)
	end
	for _, c in ipairs(changes) do eq(c.name ~= profile.STAIR, true, "a postern builds no stairwell") end
end

-- A postern with no built neighbour still gets its roof; the gallery is sealed
-- at the ends beside missing columns.
do
	local function postern_case(omitted)
		local w = features.remaining_wall(walls.plan(roman_plan()), {FP})
		w.placed_features = {{min = {x = 8, y = G, z = -6}, max = {x = 12, y = G + 6, z = -1},
			direction = {x = 0, z = -1}, postern = true}}
		local blocked = function(pos)
			return pos.y == G + 2 and pos.z == -3 and omitted[pos.x] == true
		end
		return build(w, flat, blocked)
	end
	local g2 = postern_case({[7] = true, [13] = true})
	for x = 8, 12 do
		for _, z in ipairs({-2, -3, -4}) do
			eq(name_at(g2, x, G + 7, z), profile.PLAIN, "roof over a postern with no neighbours")
		end
	end
	eq(SANDSTONE[name_at(g2, 8, G + 5, -3)] and SANDSTONE[name_at(g2, 8, G + 6, -3)], true, "gallery sealed at the first end")
	eq(SANDSTONE[name_at(g2, 12, G + 5, -3)] and SANDSTONE[name_at(g2, 12, G + 6, -3)], true, "gallery sealed at the last end")
	for x = 9, 11 do eq(name_at(g2, x, G + 5, -3), "air", "gallery open inside the postern") end
	local g3 = postern_case({[13] = true})
	eq(name_at(g3, 8, G + 5, -3), "air", "a built neighbour leaves its end open")
	eq(SANDSTONE[name_at(g3, 12, G + 5, -3)], true, "one omitted neighbour seals only its end")
	eq(SANDSTONE[name_at(g3, 12, G + 6, -3)], true, "and at headroom")
end

-- Neighbouring mottle draws are independent: the equality rate sits near the
-- independent expectation and every transition occurs, along each axis.
do
	local expected = 0.585 ^ 2 + 0.323 ^ 2 + 0.091 ^ 2
	for _, axis in ipairs({"x", "y", "z"}) do
		for _, seed in ipairs({5, 77}) do
			local same, n, seen = 0, 0, {}
			for a = 0, 1500 do
				for b = 0, 3 do
					local c1, c2 = {x = b, y = b, z = b}, {x = b, y = b, z = b}
					c1[axis], c2[axis] = a, a + 1
					local u = profile.mottle(seed, c1.x, c1.y, c1.z)
					local v = profile.mottle(seed, c2.x, c2.y, c2.z)
					n = n + 1
					if u == v then same = same + 1 end
					seen[u .. ">" .. v] = true
				end
			end
			eq(math.abs(same / n - expected) < 0.04, true, "neighbour equality along " .. axis .. " is " .. same / n)
			local transitions = 0
			for _ in pairs(seen) do transitions = transitions + 1 end
			eq(transitions, 9, "every transition occurs along " .. axis)
		end
	end
end

-- Strip fill over water (#567): the two nodes between the town and the wall are
-- raised to ground behind built wall columns, with dirt under a grass surface.
do
	local WATER = "mcl_core:water_source"
	local BED = G - 4
	local function wnode(name)
		if name == "air" then return {walkable = false} end
		if name == WATER then return {liquid = true, walkable = false} end
		return {walkable = true}
	end
	-- Water south (z <= 0) and west (x <= 0) of the town rectangle, bed at BED.
	local function wet(x, y, z)
		if (z <= 0 or x <= 0) and x >= -9 and z >= -9 then
			if y <= BED then return "mcl_core:stone" end
			return y <= G and WATER or "air"
		end
		return flat(x, y, z)
	end
	local function wbuild(w, get, protect)
		local changes = walls.inspect(w, G, {get = get}, wnode, protect or never)
		local grid = {}
		for _, c in ipairs(changes) do grid[vk(c.x, c.y, c.z)] = c end
		return grid, changes
	end
	local function column_filled(grid, x, z)
		for y = BED + 1, G do
			local want = y == G and "mcl_core:dirt_with_grass" or y >= G - 3 and "mcl_core:dirt" or "mcl_core:stone"
			if name_at(grid, x, y, z) ~= want then return false, y end
		end
		return name_at(grid, x, BED, z) == "air" and name_at(grid, x, G + 1, z) == "air"
	end
	local function column_untouched(grid, x, z)
		for y = G - 10, G do if grid[vk(x, y, z)] then return false end end
		return true
	end
	local w = walls.plan(roman_plan())
	local grid = wbuild(w, wet)
	for x = 3, 18 do
		for z = -1, 0 do eq(column_filled(grid, x, z), true, ("strip filled at %d,%d"):format(x, z)) end
	end
	for _, p in ipairs({{0, 0}, {-1, 0}, {0, -1}, {-1, -1}, {0, 5}, {-1, 5}}) do
		eq(column_filled(grid, p[1], p[2]), true, ("corner and west strip filled at %d,%d"):format(p[1], p[2]))
	end
	eq(column_untouched(grid, 10, 2), true, "town ground itself is not touched")
	-- Dry strip: no fill.
	local dry = wbuild(walls.plan(roman_plan()), flat)
	for x = 3, 18 do
		for z = -1, 0 do eq(column_untouched(dry, x, z), true, ("dry strip untouched at %d,%d"):format(x, z)) end
	end
	-- An omitted wall column leaves its strip behind it unfilled; neighbours fill.
	local blocked = function(pos) return pos.x == 10 and pos.z == -2 end
	local pgrid = wbuild(walls.plan(roman_plan()), wet, blocked)
	eq(column_untouched(pgrid, 10, -1) and column_untouched(pgrid, 10, 0), true, "no fill behind an omitted column")
	eq(column_filled(pgrid, 11, -1) and column_filled(pgrid, 9, 0), true, "neighbours of an omitted column still fill")
	-- Protected strip voxels are never written.
	local sprot = function(pos) return pos.x == 10 and pos.z == 0 and pos.y == G - 1 end
	local sgrid = wbuild(walls.plan(roman_plan()), wet, sprot)
	eq(column_untouched(sgrid, 10, 0), true, "a protected strip column is left alone")
	-- A tower footprint and its masked cells leave their strip columns alone.
	local tw = features.remaining_wall(walls.plan(roman_plan()), {FP})
	tw.placed_features = {south_tower(0)}
	local tgrid = wbuild(tw, wet)
	for x = 8, 12 do
		eq(column_untouched(tgrid, x, -1), true, "tower footprint column untouched at x=" .. x)
		eq(column_filled(tgrid, x, 0), true, "strip column outside the tower footprint fills at x=" .. x)
	end
	eq(column_filled(tgrid, 14, 0) and column_filled(tgrid, 6, -1), true, "strip beside the tower fills")
	-- Postern paving: a strip column listed by the feature is not refilled.
	local pf = south_tower(0)
	pf.strip = {{x = 14, z = 0, material = "x"}}
	local pw = walls.plan(roman_plan())
	pw.placed_features = {pf}
	local pg = wbuild(pw, wet)
	eq(column_untouched(pg, 14, 0), true, "postern paving column is left to the feature")
	-- Real order: a postern placed over water; the flanks of its footprint
	-- are narrower than the strip behind it, so they must still fill (the
	-- passage columns, paved by the feature, stay out).
	local post = {min = {x = 8, y = G, z = -4}, max = {x = 12, y = G + 10, z = -2},
		direction = {x = 0, z = -1}, postern = true,
		strip = {{x = 9, z = 0, material = "x"}, {x = 9, z = -1, material = "x"},
			{x = 10, z = 0, material = "x"}, {x = 10, z = -1, material = "x"},
			{x = 11, z = 0, material = "x"}, {x = 11, z = -1, material = "x"}}}
	local rw = features.remaining_wall(walls.plan(roman_plan()), {{x1 = 8, x2 = 12, z1 = -4, z2 = -2}})
	rw.placed_features = {post}
	local rgrid = wbuild(rw, wet)
	for z = -1, 0 do
		for _, x in ipairs({7, 8, 12, 13}) do
			eq(column_filled(rgrid, x, z), true, ("strip beside a postern fills at %d,%d"):format(x, z))
		end
		for x = 9, 11 do eq(column_untouched(rgrid, x, z), true, ("postern passage left alone at %d,%d"):format(x, z)) end
	end
	-- Ice over water counts as water, not as a bed.
	local function icy(x, y, z)
		local n = wet(x, y, z)
		if n == WATER and y == G and z == -1 and x == 14 then return "mcl_core:ice" end
		return n
	end
	local inode = function(name)
		if name == "mcl_core:ice" then return {walkable = true, ice = true} end
		return wnode(name)
	end
	local ichanges = walls.inspect(walls.plan(roman_plan()), G, {get = icy}, inode, never)
	local igrid = {}
	for _, c in ipairs(ichanges) do igrid[vk(c.x, c.y, c.z)] = c end
	eq(column_filled(igrid, 14, -1), true, "ice over water in the strip is filled over")
end
