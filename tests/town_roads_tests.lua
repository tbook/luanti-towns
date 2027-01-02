-- Outside-road exits (issue #357, ticket T1): src/town_roads.lua. Loaded by
-- tests/run.lua with the shared check helpers, the planner and the catalog:
--   loadfile("tests/town_roads_tests.lua")(eq, planner, catalog)
local eq, planner, catalog = ...
local roads = dofile("src/town_roads.lua")
local profile = assert(planner.landmark_profile(catalog.snapshot()))

-- Each exit is the first column outside the boundary, with the boundary
-- directly on its inner side.
local function inside(rects, x, z)
	for _, r in ipairs(rects) do
		if x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 then return true end
	end
	return false
end

local function widths(exits)
	local out = {}
	for _, columns in ipairs(roads.crossings(exits)) do out[#out + 1] = #columns end
	table.sort(out)
	return out
end

-- Outside road width (#580): up to 4 keeps the street's width, wider streets
-- lose the same number of columns on each side, so 6 gives 4 and 5 gives 3.
-- Whatever the kind, the road is centred.
for n, want in pairs({[1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 3, [6] = 4, [7] = 3, [8] = 4}) do
	eq(roads.outside_width(n), want, "outside width of a " .. n .. "-wide street")
	for _, kind in ipairs({"principal", "secondary"}) do
		local openings = {}
		for t = 0, n - 1 do
			openings[#openings + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = kind}
		end
		local run = roads.crossings(openings)[1]
		eq(#run, want, kind .. " crossing of a " .. n .. "-wide street")
		eq(run[1].z - 20, n - 1 - (run[#run].z - 20), kind .. " crossing of a " .. n .. "-wide street is centred")
	end
end

-- Unwalled-style medieval towns: seven road crossings, two principal and five
-- secondary (graded 4 wide, like the 4-wide streets they continue; the fifth
-- is the cathedral side's, #539), for 32 exit columns in all.
for _, seed in ipairs({1, 101}) do
	local plan = assert(planner.plan({x = 0, z = 0}, seed, {landmarks = profile}))
	eq(plan.town_type, "medieval", "seed " .. seed .. " is a medieval plan")
	local exits = roads.exits(plan)
	eq(#exits, 32, "seed " .. seed .. " exit columns")
	local crossings = roads.crossings(exits)
	eq(#crossings, 7, "seed " .. seed .. " exits form seven crossings")
	local w = widths(exits)
	eq(table.concat(w, ","), "4,4,4,4,4,4,4", "seed " .. seed .. " outside crossing widths")
	local rects = plan.boundary.rects
	for _, e in ipairs(exits) do
		local label = "seed " .. seed .. " exit " .. e.x .. "," .. e.z
		eq(inside(rects, e.x, e.z), false, label .. " lies outside the town")
		eq(inside(rects, e.x - e.direction.x, e.z - e.direction.z), true,
			label .. " is on the first column outside the town")
	end
end

-- Roman plans (issue #385): each arch's street continues out as a four-wide
-- exit strip. Secondary streets bypass Jupiter and the palace to reach
-- the north and south boundaries (#464).
do
	local plan = assert(planner.plan({x = 0, z = 0}, 1, {town_type = "roman"}))
	eq(plan.town_type, "roman", "Roman plan type")
	local exits = roads.exits(plan)
	-- #558: every street that reaches the boundary leaves it (ring_north and
	-- ring_north_outer on both sides): 11 crossings and 48 columns.
	eq(#exits, 48, "Roman exit columns")
	eq(#roads.crossings(exits), 11, "Roman exits form eleven crossings")
	eq(table.concat(widths(exits), ","), "2,3,3,3,3,3,3,4,4,4,4", "Roman crossing widths")
	local dirs = {}
	for _, e in ipairs(exits) do
		dirs[e.direction.x .. "," .. e.direction.z] = true
		eq(inside(plan.boundary.rects, e.x, e.z), false, "Roman exit " .. e.x .. "," .. e.z .. " lies outside the town")
		eq(roads.street_at(plan, e.x - e.direction.x, e.z - e.direction.z, e.direction) ~= nil, true,
			"Roman exit " .. e.x .. "," .. e.z .. " opens onto an exit street")
	end
	eq(dirs["1,0"] and dirs["-1,0"], true, "Roman exits face east and west")
	eq(dirs["0,1"], true, "north exit bypasses Jupiter")
	eq(dirs["0,-1"], true, "south exit bypasses palace")
	-- The east exit street is one node long and four wide (#558): an exit street
	-- takes its axis from its arm, not from its longer side.
	local east = roads.street_at(plan, 81, plan.center.z - 1, {x = 1, z = 0})
	eq(east and east.name, "decumanus_east_exit", "one-node east exit street_at")
	eq(east.rect.x2 - east.rect.x1, 0, "the east exit street is one node long")
	eq(roads.street_at(plan, 81, plan.center.z - 1, {x = 0, z = 1}), nil, "a one-node exit street has no north-south axis")
	-- A street with exits on both sides publishes both: ring_north and
	-- ring_north_outer leave the east and the west edge.
	local sides = {}
	for _, e in ipairs(exits) do
		local s = roads.street_at(plan, e.x - e.direction.x, e.z - e.direction.z, e.direction)
		if s and (s.name == "ring_north" or s.name == "ring_north_outer") then
			sides[s.name .. e.direction.x] = true
		end
	end
	eq(sides.ring_north1 and sides["ring_north-1"] and sides.ring_north_outer1 and sides["ring_north_outer-1"], true,
		"ring_north and ring_north_outer each exit on both sides")
end

-- Missing boundary or streets yields an empty list rather than an error.
eq(#roads.exits({streets = {}}), 0, "exits without a boundary is empty")
eq(#roads.exits({boundary = {rects = {}}}), 0, "exits without streets is empty")

-- Graded ramps report the node profile actually planned (Roads integration):
-- profile[n + 1] = {y, name, param2} for step n, identical in every column.
do
	local function info(name) return {walkable = name ~= "air"} end
	local function openings(width)
		local out = {}
		for t = 0, width - 1 do
			out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = "secondary"}
		end
		return out
	end
	local function run(width, height)
		local region = {get = function(x, y, z)
			return y <= height(x - 10) and "mcl_core:stone" or "air"
		end}
		return roads.grade(openings(width), 0, region, info, function() return false end)
	end
	-- Flat terrain: a four step cobble profile at ground level.
	local changes, failures, _, graded = run(2, function() return 0 end)
	eq(#failures, 0, "flat grade has no failures")
	eq(#graded, 1, "flat grade reports one ramp")
	local g = graded[1]
	eq(g.length, 4, "flat ramp length")
	eq(#g.profile, 4, "flat profile has one entry per step")
	for n, step in ipairs(g.profile) do
		eq(step.y, 0, "flat step " .. n .. " y")
		eq(step.name, roads.RAMP_FULL, "flat step " .. n .. " is cobble")
		eq(step.param2, 0, "flat step " .. n .. " param2")
	end
	eq(#g.columns, 2, "flat ramp columns")
	eq(g.columns[1].x .. ":" .. g.columns[1].z, "10:20", "first column")
	eq(g.direction.x, 1, "direction x")
	-- Every profile node appears in the changes.
	local at = {}
	for _, c in ipairs(changes) do at[c.x .. ":" .. c.y .. ":" .. c.z] = c end
	for _, col in ipairs(g.columns) do
		for n, step in ipairs(g.profile) do
			local c = at[(col.x + n - 1) .. ":" .. step.y .. ":" .. col.z]
			eq(c and c.name, step.name, "profile node is a planned change")
			eq(c and c.param2, step.param2, "profile param2 is a planned change")
		end
	end
	-- Ascending: stairs first, ending on a full block at terrain level.
	_, _, _, graded = run(2, function(d) return d >= 1 and 4 or 0 end)
	g = graded[1]
	eq(g.profile[2].name, roads.RAMP_STAIR, "ascending first step is a stair")
	eq(g.profile[2].param2, 1, "ascending stair faces outward")
	eq(g.profile[2].y, 1, "ascending first step y")
	eq(g.profile[#g.profile].name, roads.RAMP_FULL, "ascending ramp ends in a full block")
	eq(g.profile[#g.profile].y, 4, "ascending ramp ends at terrain level")
	-- Descending: the stair rises toward town.
	_, _, _, graded = run(2, function(d) return d >= 1 and -2 or 0 end)
	g = graded[1]
	eq(g.profile[2].name, roads.RAMP_STAIR, "descending first step is a stair")
	eq(g.profile[2].param2, 3, "descending stair faces town")
	-- A failed crossing is absent from the graded list.
	local blocked = {get = function(x, y)
		if x == 12 and y == 0 then return "test:planks" end
		return y <= 0 and "mcl_core:stone" or "air"
	end}
	_, failures, _, graded = roads.grade(openings(2), 0, blocked, info, function() return false end)
	eq(#failures, 1, "blocked crossing fails")
	eq(#graded, 0, "failed crossing is not reported as graded")
end

-- Seasons grass (issue #483): winter and spring grass blocks are natural
-- terrain like the grass block they replace, so a ramp grades onto them.
do
	eq(roads.natural("seasons:dirt_with_grass_winter"), true, "winter grass is natural")
	eq(roads.natural("seasons:dirt_with_grass_spring"), true, "spring grass is natural")
	eq(roads.natural("mcl_core:dirt_with_grass"), true, "plain grass is still natural")
	eq(roads.natural("seasons:oak_leaves_winter"), false, "seasonal leaves are not terrain")
	local function info(name) return {walkable = name ~= "air"} end
	local out = {}
	for t = 0, 1 do
		out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = "secondary"}
	end
	local winter = {get = function(_, y)
		return y <= 0 and "seasons:dirt_with_grass_winter" or "air"
	end}
	local _, failures, _, graded = roads.grade(out, 0, winter, info, function() return false end)
	eq(#failures, 0, "winter ground grades without failures")
	eq(#graded, 1, "winter ground reports one ramp")
end

-- Hills of andesite and diorite (VoxeLibre blobs in hills) are natural terrain,
-- so an approach through them is graded; authored stonebrick is an obstruction.
do
	eq(roads.natural("mcl_core:andesite"), true, "andesite is natural")
	eq(roads.natural("mcl_core:diorite"), true, "diorite is natural")
	eq(roads.natural("mcl_core:stonebrick"), false, "stonebrick is not natural")
	eq(roads.natural("mcl_core:cobble"), false, "cobble is not natural")
	local function info(name) return {walkable = name ~= "air"} end
	local out = {}
	for t = 0, 1 do
		out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = "secondary"}
	end
	-- Flat stone at town level, rising to a hill of the given block beyond x = 11.
	local function hill(block)
		return {get = function(x, y)
			if x >= 11 and y <= 3 then return block end
			return y <= 0 and "mcl_core:stone" or "air"
		end}
	end
	for _, block in ipairs({"mcl_core:andesite", "mcl_core:diorite"}) do
		local _, failures, _, graded = roads.grade(out, 0, hill(block), info, function() return false end)
		eq(#failures, 0, block .. " hill grades without failures")
		eq(#graded, 1, block .. " hill reports one graded ramp")
	end
	local _, failures, _, graded = roads.grade(out, 0, hill("mcl_core:stonebrick"), info, function() return false end)
	eq(#failures, 1, "stonebrick hill fails the approach")
	eq(#graded, 0, "stonebrick hill is not graded")
	eq(failures[1].reason, "approach: water or obstruction", "stonebrick is an obstruction")
	eq(failures[1].blocker.node, "mcl_core:stonebrick", "stonebrick is the reported blocker")
end

-- Gate piers (#511): an approach that meets water is replaced by a pier when
-- the water is open. Worlds are functions of (x, y, z) returning node names.
do
	local function info(name)
		if name == "mcl_core:water_source" then return {liquid = true} end
		if name == "air" then return {walkable = false} end
		return {walkable = true}
	end
	local none = function() return false end
	local function world(fn)
		return {get = function(x, y, z) return fn(x, y, z) or "air" end}
	end
	local function counts(changes)
		local by = {}
		for _, c in ipairs(changes) do by[c.name] = (by[c.name] or 0) + 1 end
		return by
	end
	local function named(changes, name)
		local out = {}
		for _, c in ipairs(changes) do if c.name == name then out[#out + 1] = c end end
		return out
	end
	local function cols(width, x, dir)
		local out = {}
		for t = 0, width - 1 do
			out[#out + 1] = {x = x or 10, z = 20 + t, direction = dir or {x = 1, z = 0}, street = 1, kind = "secondary"}
		end
		return out
	end
	-- Land (stone) at town level up to the shore edge at x = 11; from x = 12
	-- the water surface is at water_y (a lake, or a cliff's drop to water).
	local function shore(water_y, bed_y)
		return world(function(x, y, z)
			if y <= bed_y then return "mcl_core:stone" end
			if x < 12 then return y <= -1 and "mcl_core:stone" or nil end
			if y == water_y then return "mcl_core:water_source" end
			return nil
		end)
	end
	local function pond()
		return world(function(x, y, z)
			if y <= -3 then return "mcl_core:stone" end
			if x < 12 then return y <= -1 and "mcl_core:stone" or nil end
			if x <= 13 and y == -1 then return "mcl_core:water_source" end
			return nil
		end)
	end

	-- Shallow lake: the surface sits one node below the deck, so no ladder.
	local lake = shore(-1, -3)
	local c = cols(2)
	local _, approach_om = roads.approach(c, 0, lake, info, none)
	eq(approach_om[1] and approach_om[1].reason, "approach: water in approach", "lake fails the approach")
	local plan, reason = roads.pier(c, 0, lake, info, none)
	eq(reason, nil, "shallow lake gets a pier")
	local by = counts(plan.changes)
	eq(by[roads.PIER_DECK], 12, "deck is 3 wide over steps 0..3")
	eq(by[roads.PIER_LADDER], nil, "no ladder when the deck is at water level")
	eq(by[roads.PIER_POST], 4, "outer posts at the tip, through two water nodes")
	eq(by[roads.PIER_LIGHT], 1, "one light on the tip")
	for _, p in ipairs(named(plan.changes, roads.PIER_POST)) do
		eq(p.x, 13, "shallow post sits at the tip column")
		eq(p.y >= -2 and p.y <= -1, true, "shallow post runs through the water")
	end
	local light = named(plan.changes, roads.PIER_LIGHT)[1]
	eq(light.x .. ":" .. light.y .. ":" .. light.z, "13:1:21", "light stands on the outer tip corner")
	eq(light.param2, 1, "floor torch is written upright")
	eq(plan.boat.x .. ":" .. plan.boat.y .. ":" .. plan.boat.z, "14:-1:19", "boat beside the tip in the water")
	eq(plan.footprint_length, 6, "footprint runs past the tip")

	-- Cliff: the surface is 12 nodes below the deck, so a ladder hangs from
	-- deck height to a landing just above the water.
	local cliff = shore(-12, -13)
	plan, reason = roads.pier(c, 0, cliff, info, none)
	eq(reason, nil, "cliff gets a pier")
	by = counts(plan.changes)
	eq(by[roads.PIER_LADDER], 11, "ladder runs from deck height down to the landing")
	local landing = {}
	for _, l in ipairs(named(plan.changes, roads.PIER_LANDING)) do
		if l.y == -11 then landing[#landing + 1] = l end
	end
	eq(#landing, 4, "2x2 landing just above the water")
	local ladder = named(plan.changes, roads.PIER_LADDER)
	local top, bottom = ladder[1], ladder[1]
	for _, l in ipairs(ladder) do
		if l.y > top.y then top = l end
		if l.y < bottom.y then bottom = l end
		eq(l.x, 14, "ladder sits beyond the tip")
		eq(l.param2, 3, "ladder wall lies at -x (the tip post)")
	end
	eq(top.y .. ":" .. bottom.y, "0:-10", "ladder spans deck height to just above the landing")
	local centre = 0
	for _, p in ipairs(named(plan.changes, roads.PIER_POST)) do
		if p.x == 13 and p.z == 20 then centre = centre + 1 end
	end
	eq(centre, 12, "centre tip post is the ladder wall from deck to water bed")
	eq(plan.boat.y, -12, "boat floats on the cliff-foot water surface")

	-- Westward street: the ladder's wall lies at +x.
	local west = world(function(x, y, z)
		if y <= -13 then return "mcl_core:stone" end
		if x > -12 then return y <= -1 and "mcl_core:stone" or nil end
		if y == -12 then return "mcl_core:water_source" end
		return nil
	end)
	plan, reason = roads.pier(cols(2, -10, {x = -1, z = 0}), 0, west, info, none)
	eq(reason, nil, "westward pier is planned")
	eq(named(plan.changes, roads.PIER_LADDER)[1].param2, 2, "westward ladder wall lies at +x")

	-- Fail closed: a protected post, unknown nodes, or a pond with no open water.
	plan, reason = roads.pier(c, 0, lake, info, function(pos) return pos.x == 13 and pos.z == 21 and pos.y == -1 end)
	eq(plan, nil, "protected post fails the pier")
	eq(reason, "protected", "protected reason")
	local unknown = world(function(x, y, z)
		if x == 11 and y == 0 and z == 21 then return "ignore" end
		return lake.get(x, y, z)
	end)
	plan, reason = roads.pier(c, 0, unknown, info, none)
	eq(plan, nil, "unknown deck node fails the pier")
	eq(reason, "pier blocked", "unknown deck node reason")
	plan, reason = roads.pier(c, 0, pond(), info, none)
	eq(plan, nil, "a puddle is not open water")
	eq(reason, "no open water within " .. roads.PIER_MAX_LENGTH .. " blocks", "puddle reason")

	-- grade: the pier replaces the failed approach and is reported as a pier;
	-- when no pier fits, the approach omission stands as before.
	local _, failures, footprints, graded, piers = roads.grade(cols(2), 0, lake, info, none)
	eq(#failures, 0, "pier grade has no failures")
	eq(#graded, 0, "pier is not a graded ramp or exit")
	eq(#footprints, 1, "pier footprint reserved")
	eq(#piers, 1, "one pier reported")
	eq(piers[1].boat.x, 14, "pier boat reported for spawning")
	local _, failures2, _, graded2, piers2 = roads.grade(cols(2), 0, pond(), info, none)
	eq(#failures2, 1, "failed pier keeps the approach omission")
	eq(failures2[1].reason, "approach: water in approach", "failed pier reports the water")
	eq(#graded2 + #piers2, 0, "failed pier builds nothing")

	-- A gate's dock (#572) is as wide as its passage columns and starts at the
	-- first column, so it lines up with the passage and meets its floor.
	for _, width in ipairs({2, 4}) do
		local plan = roads.pier(cols(width), 0, lake, info, none, true)
		eq(plan ~= nil, true, "span pier fits a " .. width .. "-wide gate")
		local deck_z, deck_x = {}, {}
		for _, d in ipairs(named(plan.changes, roads.PIER_DECK)) do
			if d.y == 0 then deck_z[d.z] = true; deck_x[d.x] = true end
		end
		for z = 20, 20 + width - 1 do eq(deck_z[z], true, "deck covers passage column " .. z) end
		eq(deck_z[19] == nil and deck_z[20 + width] == nil, true, "deck is exactly the passage width")
		eq(deck_x[10], true, "deck starts at the first outside column")
		eq(#plan.columns, width, "dock columns are the passage columns")
	end
	-- Water must be open beside the wider deck too: a 4-wide gate at a narrow cove fails.
	local cove = world(function(x, y, z)
		if y <= -3 then return "mcl_core:stone" end
		if x < 12 then return y <= -1 and "mcl_core:stone" or nil end
		if y == -1 and z >= 19 and z <= 24 then return "mcl_core:water_source" end
		if y == -1 then return "mcl_core:stone" end
		return nil
	end)
	eq(roads.pier(cols(4), 0, cove, info, none, true), nil, "span pier needs open water beside its deck")
	-- no_pier: a failed approach is reported with its columns for the wall closer.
	local _, nf, _, _, np = roads.grade(cols(2), 0, lake, info, none, true)
	eq(#nf == 1 and #np == 0, true, "no_pier leaves the failure instead of building a pier")
	eq(#nf[1].columns, 2, "failure carries the crossing's columns")

	-- The pier region covers the pier, its open-water margin and the post depth.
	local b = roads.approach_bounds(cols(2), 0)
	eq(b.max.x >= 10 + roads.PIER_MAX_LENGTH + roads.PIER_BEYOND, true, "pier bounds reach past the tip")
	eq(b.min.z <= 20 - roads.PIER_SIDE, true, "pier bounds reach the open-water margin")
	eq(b.min.y <= -roads.PIER_POST_DEPTH, true, "pier bounds reach the post depth")
end

-- Stone piers (#595): a main exit facing wide water gets a stone pier with
-- cobblestone steps; smaller exits and failed piers keep the wooden dock.
-- Worlds are in local coordinates (row n outward from the gate, t across) and
-- mapped to the four directions around the point (100, 100).
do
	local function info(name)
		if name == "mcl_core:water_source" then return {liquid = true} end
		if name == "air" then return {walkable = false} end
		return {walkable = true}
	end
	local none = function() return false end
	local WATER, STONE = "mcl_core:water_source", "mcl_core:stone"
	local DIRS = {{x = 1, z = 0}, {x = -1, z = 0}, {x = 0, z = 1}, {x = 0, z = -1}}
	local function cols(width, dir, kind)
		local out = {}
		for t = 0, width - 1 do
			local x, z = 100, 100
			if dir.x ~= 0 then z = z + t else x = x + t end
			out[#out + 1] = {x = x, z = z, direction = dir, street = 1, kind = kind or "principal"}
		end
		return out
	end
	local function to_local(dir, x, z)
		if dir.x ~= 0 then return (x - 100) * dir.x, z - 100 end
		return (z - 100) * dir.z, x - 100
	end
	local function to_world(dir, n, t)
		if dir.x ~= 0 then return 100 + n * dir.x, 100 + t end
		return 100 + t, 100 + n * dir.z
	end
	-- opts: land = function(n) -> top y of the bank at row n, or nil for water;
	-- water_y; bed; last = last water row; t_lo, t_hi = water's transverse range;
	-- unknown = function(n, t, y) -> true to read as unknown.
	local function world(dir, o)
		return {get = function(x, y, z)
			local n, t = to_local(dir, x, z)
			if o.unknown and o.unknown(n, t, y) then return nil end
			if n < 0 then return y <= -1 and STONE or "air" end
			local top = o.land(n)
			if top then return y <= top and STONE or "air" end
			if y <= o.bed then return STONE end
			local wet = y <= o.water_y and t >= (o.t_lo or -1000) and t <= (o.t_hi or 1000) and n <= (o.last or 1000)
			if wet then return WATER end
			if y <= o.water_y then return STONE end
			return "air"
		end}
	end
	-- Steps needing `s` rows from a gate at y = 0, over a bank two rows deep.
	local function lake(dir, s, extra)
		local o = {land = function(n) return n < 2 and -1 or nil end, water_y = -s - 1, bed = -80}
		for k, v in pairs(extra or {}) do o[k] = v end
		return world(dir, o), o
	end
	local function local_cells(dir, changes)
		local out = {}
		for _, c in ipairs(changes) do
			local n, t = to_local(dir, c.x, c.z)
			out[#out + 1] = {n = n, t = t, y = c.y, name = c.name, param2 = c.param2}
		end
		return out
	end
	local function count(cells, name)
		local k = 0
		for _, c in ipairs(cells) do if c.name == name then k = k + 1 end end
		return k
	end

	-- Steps at the gate heights needing 0, 5, 12 and 20 rows; 21 falls back.
	for _, s in ipairs({0, 5, 12, 20}) do
		local dir = DIRS[1]
		local w = lake(dir, s)
		local plan, reason = roads.stone_pier(cols(4, dir), 0, w, info, none)
		eq(reason, nil, "stone pier at " .. s .. " steps is planned")
		eq(plan ~= nil and plan.boat == nil, true, "a stone pier spawns no boat (" .. s .. ")")
		if plan then
			local cells = local_cells(dir, plan.changes)
			eq(count(cells, "mcl_stairs:stair_cobble"), 4 * s, s .. " rows of 4 road-column stairs")
			eq(plan.length > plan.approach_rows, true, "level part is longer than the steps (" .. s .. ")")
			eq(plan.approach_rows >= s, true, "approach covers the steps (" .. s .. ")")
			eq(plan.deck_y, -s, "deck sits one above the water (" .. s .. ")")
			local lowest_deck = math.huge
			for _, c in ipairs(cells) do
				if c.name == "mcl_core:stonebrick" and c.n >= plan.approach_rows and c.y == plan.deck_y then lowest_deck = 0 end
			end
			eq(lowest_deck, 0, "deck rows are stone brick (" .. s .. ")")
			-- Everything is written inside the reserved region.
			local b = roads.approach_bounds(cols(4, dir), 0, true)
			local inside_box = true
			for _, c in ipairs(plan.changes) do
				if c.x < b.min.x or c.x > b.max.x or c.y < b.min.y or c.y > b.max.y
					or c.z < b.min.z or c.z > b.max.z then inside_box = false end
			end
			eq(inside_box, true, "stone pier writes stay inside approach_bounds (" .. s .. ")")
			eq(plan.footprint_length <= roads.STONE_PIER_REACH, true, "footprint within the reserved reach (" .. s .. ")")
		end
	end
	do
		local dir = DIRS[1]
		local plan, reason = roads.stone_pier(cols(4, dir), 0, (lake(dir, 21)), info, none)
		eq(plan, nil, "21 step rows fall back")
		eq(reason ~= nil, true, "21 step rows give a reason")
		-- The fallback is the wooden dock when it fits.
		local _, failures, _, _, piers = roads.grade(cols(4, dir), 0, (lake(dir, 21)), info, none)
		eq(#failures + #piers, 1, "the fallback leaves a dock or the failure")
	end

	-- Widths and directions: 4 and 6 road columns give 6 and 8, heads 4 wider.
	for _, width in ipairs({4, 6}) do
		for di, dir in ipairs(DIRS) do
			local label = width .. " columns, direction " .. di
			local w = lake(dir, 5)
			local c = cols(width, dir)
			local plan, reason = roads.stone_pier(c, 0, w, info, none)
			eq(reason, nil, label .. " plans")
			if plan then
				local cells = local_cells(dir, plan.changes)
				local by_row = {}
				local last = plan.footprint_length - 1
				for _, cell in ipairs(cells) do
					if cell.y == plan.deck_y and (cell.name == "mcl_core:stonebrick" or cell.name == "mcl_core:stone_smooth") then
						by_row[cell.n] = by_row[cell.n] or {}
						by_row[cell.n][cell.t] = true
					end
				end
				local function n_cols(row) local k = 0; for _ in pairs(by_row[row] or {}) do k = k + 1 end; return k end
				eq(n_cols(plan.approach_rows + 1), width + 2, label .. ": deck is the road columns plus an edge each side")
				eq(n_cols(last), width + 6, label .. ": the head is two wider each side")
				eq(n_cols(last - roads.STONE_PIER_HEAD_ROWS + 1), width + 6, label .. ": the head is five rows")
				eq(n_cols(last - roads.STONE_PIER_HEAD_ROWS), width + 2, label .. ": the row before the head is narrow")
				eq(by_row[last][-1] and by_row[last][width] and true, true, label .. ": centred on the gate")
				eq(#plan.columns, width + 6, label .. ": footprint columns are as wide as the head")
			end
		end
	end

	-- Polished stone on every deck edge and corner, stone brick elsewhere.
	do
		local dir = DIRS[3]
		local plan = assert(roads.stone_pier(cols(4, dir), 0, (lake(dir, 5)), info, none))
		local cells = local_cells(dir, plan.changes)
		local top = {}
		for _, c in ipairs(cells) do
			local key = c.n .. ":" .. c.t
			local level = c.n >= plan.approach_rows
			if c.name ~= "air" and (not level or c.y == plan.deck_y) then
				if not top[key] or c.y > top[key].y then top[key] = c end
			end
		end
		local function has(n, t) return top[n .. ":" .. t] ~= nil or (n == -1 and t >= -1 and t <= 4) end
		local bad = 0
		for _, c in pairs(top) do
			if c.n >= plan.approach_rows then
				local outside = false
				for dn = -1, 1 do for dt = -1, 1 do
					if not has(c.n + dn, c.t + dt) then outside = true end
				end end
				if outside ~= (c.name == "mcl_core:stone_smooth") then bad = bad + 1 end
			end
		end
		eq(bad, 0, "deck cells are polished exactly where a side or corner neighbour is outside")
		-- Beside the steps the edges are full polished blocks that step down.
		local edge_y = {}
		for _, c in pairs(top) do
			if c.n < plan.approach_rows and (c.t == -1 or c.t == 4) then
				eq(c.name, "mcl_core:stone_smooth", "edge beside the steps is polished stone")
				edge_y[c.n] = c.y
			end
		end
		eq(edge_y[0], 0, "edge block at gate height beside the first step")
		eq(edge_y[plan.approach_rows - 1], plan.deck_y + 1, "edge block steps down with the stairs")
		-- Bollards: a lantern block on each outer corner of the head, and pairs along the edges.
		local lanterns = {}
		for _, c in ipairs(cells) do
			if c.name == "mcl_lanterns:lantern_floor" then lanterns[#lanterns + 1] = c end
		end
		eq(#lanterns >= 6, true, "head corners and edge pairs carry lanterns")
		eq(lanterns[1].param2, 1, "floor lanterns stand on the floor")
		local last = plan.footprint_length - 1
		local corners = 0
		for _, l in ipairs(lanterns) do
			if l.n == last and (l.t == -3 or l.t == 6) then corners = corners + 1 end
		end
		eq(corners, 2, "lanterns on the outer tip corners")
	end

	-- Shore rows (past the steps, before the level part) are checked too.
	do
		local dir = DIRS[1]
		local function shore_world(edit)
			local base = world(dir, {land = function(n) return n < 8 and -1 or nil end, water_y = -1, bed = -80})
			return {get = function(x, y, z)
				local n, t = to_local(dir, x, z)
				if n == 5 and t == 1 then
					local v, have = edit(y)
					if v ~= false then return v end
				end
				return base.get(x, y, z)
			end}
		end
		local plan = roads.stone_pier(cols(4, dir), 0, shore_world(function() return false end), info, none)
		eq(plan ~= nil, true, "a level bank before the water plans")
		local p, why = roads.stone_pier(cols(4, dir), 0, shore_world(function(y) if y <= 2 then return STONE end return false end), info, none)
		eq(p, nil, "rising ground on a shore row fails the pier")
		eq(why, "ground rises", "rising shore ground gives its reason")
		eq(roads.stone_pier(cols(4, dir), 0, shore_world(function(y) if y == 0 then return "mcl_core:brick_block" end return false end), info, none),
			nil, "a building node on a shore row fails the pier")
		eq(roads.stone_pier(cols(4, dir), 0, shore_world(function(y) if y == -1 then return nil end return false end), info, none),
			nil, "an unknown node on a shore row fails the pier")
	end

	-- Stairs rise back toward the gate in every direction.
	do
		local rises = {[0] = {x = 0, z = 1}, [1] = {x = 1, z = 0}, [2] = {x = 0, z = -1}, [3] = {x = -1, z = 0}}
		for di, dir in ipairs(DIRS) do
			local plan = assert(roads.stone_pier(cols(4, dir), 0, (lake(dir, 5)), info, none))
			local stairs = 0
			for _, c in ipairs(plan.changes) do
				if c.name == "mcl_stairs:stair_cobble" then
					stairs = stairs + 1
					local high = rises[c.param2]
					eq(high ~= nil and high.x == -dir.x and high.z == -dir.z, true, "stair high side faces the gate, direction " .. di)
				end
			end
			eq(stairs, 20, "direction " .. di .. " has its stairs")
		end
	end

	-- A sloping bank: the steps never dip below the natural ground.
	do
		local dir = DIRS[2]
		local w = world(dir, {land = function(n) return n < 4 and -1 or nil end, water_y = -9, bed = -80})
		local plan, reason = roads.stone_pier(cols(4, dir), 0, w, info, none)
		eq(reason, nil, "a flat bank before steeper water plans")
		local cells = local_cells(dir, plan.changes)
		local min_step, slabs = math.huge, count(cells, "mcl_stairs:slab_cobble")
		for _, c in ipairs(cells) do
			if c.n < 4 and (c.name == "mcl_stairs:stair_cobble" or c.name == "mcl_stairs:slab_cobble") then
				min_step = math.min(min_step, c.y)
			end
		end
		eq(min_step >= -1, true, "steps on the bank stay at or above the natural ground")
		eq(slabs > 0, true, "a flat stretch of bank is a run of slabs")
		eq(plan.deck_y, -8, "the steps still end one above the water")
		-- Ground that rises in the way fails the pier.
		local rising = world(dir, {land = function(n) return n == 0 and -1 or n == 1 and 3 or nil end, water_y = -9, bed = -80})
		eq(roads.stone_pier(cols(4, dir), 0, rising, info, none), nil, "rising ground fails the pier")
	end

	-- Shortening to 20 and 16, then falling back.
	do
		local dir = DIRS[1]
		local approach = 5
		local function with_end(last)
			local w = lake(dir, 5, {last = last})
			return roads.stone_pier(cols(4, dir), 0, w, info, none)
		end
		local full = approach + 24 - 1 + roads.STONE_PIER_BEYOND
		eq(with_end(full).length, 24, "long water gives the full 24")
		eq(with_end(full - 1).length, 20, "slightly shorter water gives 20")
		eq(with_end(full - 5).length, 16, "shorter water gives 16")
		eq(with_end(full - 9), nil, "water too short for 16 falls back")
		local small = lake(dir, 5, {last = 12, t_lo = -7, t_hi = 10})
		eq(roads.stone_pier(cols(4, dir), 0, small, info, none), nil, "a small lake falls back")
		-- A high gate lengthens the level part: steps plus 8.
		local high = assert(roads.stone_pier(cols(4, dir), 0, (lake(dir, 20)), info, none))
		eq(high.length, 28, "20 step rows give a level part of 28")
	end

	-- A side gate still gets a wooden dock with its boat; a main one a pier.
	do
		local dir = DIRS[1]
		local w = lake(dir, 0)
		local _, failures, footprints, graded, piers = roads.grade(cols(4, dir, "secondary"), 0, w, info, none)
		eq(#failures, 0, "side gate grades")
		eq(#piers == 1 and piers[1].boat ~= nil, true, "side gate gets a dock with its boat")
		local changes
		changes, failures, footprints, graded, piers = roads.grade(cols(4, dir), 0, w, info, none)
		eq(#piers == 1 and piers[1].boat == nil, true, "main exit gets a pier with no boat")
		eq(#footprints, 1, "pier footprint reserved")
		eq(#graded, 0, "a pier is not a graded exit")
		local saw_stone = false
		for _, c in ipairs(changes) do if c.name == "mcl_core:stonebrick" then saw_stone = true end end
		eq(saw_stone, true, "main exit changes are stone")
		-- The footprint covers the wide head.
		local f = footprints[1]
		eq(f.z1 <= 100 - 3 and f.z2 >= 100 + 6, true, "footprint includes the wider head")
		-- Too little water beside the head: the wooden dock with its boat.
		local narrow = lake(dir, 0, {t_lo = -4, t_hi = 7})
		local _, fail2, _, _, piers2 = roads.grade(cols(4, dir), 0, narrow, info, none)
		eq(#fail2 == 0 and #piers2 == 1 and piers2[1].boat ~= nil, true, "narrow water keeps the wooden dock")
		-- Ordinary roads are unchanged by the kind.
		local land = {get = function(x, y, z) return y <= -1 and STONE or "air" end}
		local a = {roads.grade(cols(4, dir), 0, land, info, none)}
		local b = {roads.grade(cols(4, dir, "secondary"), 0, land, info, none)}
		eq(#a[1] > 0 and #a[1] == #b[1], true, "ordinary road output does not depend on the exit kind")
		local same = true
		for i, c in ipairs(a[1]) do
			local d = b[1][i]
			if c.x ~= d.x or c.y ~= d.y or c.z ~= d.z or c.name ~= d.name or c.param2 ~= d.param2 then same = false end
		end
		eq(same, true, "ordinary road nodes are identical")
	end

	-- Nothing is planned partially: protected and unknown nodes fail the pier.
	do
		local dir = DIRS[1]
		local w = lake(dir, 5)
		local cell_y = function(n, t, y) return function(pos) local pn, pt = to_local(dir, pos.x, pos.z); return pn == n and pt == t and pos.y == y end end
		eq(roads.stone_pier(cols(4, dir), 0, w, info, cell_y(8, 1, -7)), nil, "a protected fill node fails the pier")
		eq(roads.stone_pier(cols(4, dir), 0, w, info, cell_y(9, 0, -5)), nil, "a protected deck node fails the pier")
		eq(roads.stone_pier(cols(4, dir), 0, w, info, cell_y(0, 1, 0)), nil, "a protected step fails the pier")
		local unknown, ou = lake(dir, 5, {unknown = function(n, t, y) return n == 12 and t == 1 and y == -5 end})
		eq(roads.stone_pier(cols(4, dir), 0, unknown, info, none), nil, "an unknown deck node fails the pier")
		local building = lake(dir, 5, {unknown = nil})
		local blocked = {get = function(x, y, z)
			local n, t = to_local(dir, x, z)
			if n == 10 and t == 1 and y == -4 then return "mcl_core:brick_block" end
			return building.get(x, y, z)
		end}
		eq(roads.stone_pier(cols(4, dir), 0, blocked, info, none), nil, "a building node fails the pier")
	end

	-- Reserved area: main exits reserve the larger region; others are unchanged.
	do
		local dir = DIRS[1]
		local ordinary = roads.approach_bounds(cols(4, dir, "secondary"), 0)
		eq(ordinary.max.x, 100 + roads.APPROACH_LENGTH - 1 + roads.PIER_SIDE, "ordinary reserved reach is unchanged")
		eq(ordinary.min.y, -roads.DEPTH, "ordinary reserved depth is unchanged")
		local main = roads.approach_bounds(cols(4, dir), 0)
		eq(main.max.x, 100 + roads.STONE_PIER_REACH - 1 + roads.STONE_PIER_SPREAD, "main exits reserve the stone pier reach")
		eq(roads.approach_bounds(cols(4, dir), 0, false).max.x, ordinary.max.x, "an explicit false reserves the ordinary region")
		eq(roads.is_main_exit({kind = "principal"}), true, "a principal gate is a main exit")
		eq(roads.is_main_exit({kind = "principal", postern = true}), false, "a postern is never a main exit")
		eq(roads.is_main_exit({kind = "secondary"}), false, "a side gate is not a main exit")
	end
end

-- A postern's stub starts level (#585): the first row stays flat at ground
-- level, and the steps begin from row 1. Lower and level ground are unchanged.
do
	local function info(name) return {walkable = name ~= "air", liquid = name:match("water") ~= nil} end
	local none = function() return false end
	local function cols(flag)
		local out = {}
		for t = 0, 1 do out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, level_start = flag} end
		return out
	end
	-- Ground at and beyond x = 10 is at height h; the stub leaves x = 10 in +x.
	local function world(h)
		return {get = function(x, y, z)
			local top = x >= 10 and h or 0
			if y > top then return "air" end
			return y == top and "mcl_core:dirt_with_grass" or "mcl_core:dirt"
		end}
	end
	local function run(h, flag)
		local region = world(h)
		local changes, omissions, length, profile = roads.approach(cols(flag), 0, region, info, none)
		return {changes = changes, omissions = omissions, length = length, profile = profile}
	end
	local function dump(r)
		local out = {"len " .. r.length, "om " .. #r.omissions}
		for _, p in ipairs(r.profile) do out[#out + 1] = p.y .. "/" .. p.name .. "/" .. p.param2 end
		for _, c in ipairs(r.changes) do
			out[#out + 1] = c.x .. "," .. c.y .. "," .. c.z .. "," .. c.name .. "," .. c.param2
		end
		return table.concat(out, ";")
	end
	-- Node at (x, y, z) after the changes, or the world's own node.
	local function node(r, h, x, y, z)
		for _, c in ipairs(r.changes) do
			if c.x == x and c.y == y and c.z == z then return c.name end
		end
		return world(h).get(x, y, z)
	end
	for _, h in ipairs({1, 2, 5}) do
		local r = run(h, true)
		eq(#r.omissions, 0, "raised " .. h .. ": a flagged stub is graded")
		eq(r.profile[1].y, 0, "raised " .. h .. ": the first row is level with the ground")
		eq(r.profile[1].name, roads.RAMP_FULL, "raised " .. h .. ": the first row is a full block")
		eq(r.profile[2].y > 0, true, "raised " .. h .. ": the steps rise from row 1")
		for z = 20, 21 do
			for y = 1, 3 do
				eq(node(r, h, 10, y, z), "air", "raised " .. h .. ": headroom above the first row at y " .. y)
			end
		end
	end
	-- The step from row 1 is a slab for one node up, a stair for two or more.
	eq(run(1, true).profile[2].name, roads.RAMP_SLAB, "one node up: a slab from row 1")
	eq(run(2, true).profile[2].name, roads.RAMP_STAIR, "two nodes up: a stair from row 1")
	-- Without the flag the stub rises at once, as before.
	eq(run(1, nil).profile[1].name, roads.RAMP_SLAB, "unflagged: a slab at the first row")
	eq(run(2, nil).profile[1].name, roads.RAMP_STAIR, "unflagged: a stair at the first row")
	-- Lower and level ground give exactly the same result with the flag.
	for _, h in ipairs({0, -1, -2}) do
		eq(dump(run(h, true)), dump(run(h, nil)), "flag leaves ground at " .. h .. " unchanged")
	end
end

-- Apron past the ramp (#576): a road stub ends on ground a Country Roads road
-- can start from. Terrain is a height function of (x, z); the stub leaves x = 10
-- in +x, two columns wide at z = 20, 21.
do
	local function info(name) return {walkable = name ~= "air", liquid = name:match("water") ~= nil} end
	local function cols()
		local out = {}
		for t = 0, 1 do out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}} end
		return out
	end
	local none = function() return false end
	-- height(x, z) -> top terrain y; overrides(x, y, z) -> node name or nil.
	local function world(height, overrides)
		return {get = function(x, y, z)
			local o = overrides and overrides(x, y, z)
			if o then return o end
			local h = height(x, z)
			if y > h then return "air" end
			return y == h and "mcl_core:dirt_with_grass" or "mcl_core:dirt"
		end}
	end
	-- Heights after applying changes: topmost solid node of a column.
	local function after(region, changes)
		local set = {}
		for _, c in ipairs(changes) do set[c.x .. ":" .. c.y .. ":" .. c.z] = c.name end
		return function(x, z)
			for y = 40, -40, -1 do
				local name = set[x .. ":" .. y .. ":" .. z] or region.get(x, y, z)
				if name ~= "air" then return y end
			end
		end, set
	end
	local function plan(height, overrides, protected)
		local region = world(height, overrides)
		local changes, omissions, length, profile, unpublished = roads.approach(cols(), 0, region, info, protected or none)
		return {region = region, changes = changes, omissions = omissions, length = length,
			profile = profile, unpublished = unpublished}
	end
	-- The ground past the last ramp row never jumps up at the join, never rises
	-- more than the apron allows, and a column's neighbour differs by at most 1
	-- for the whole apron.
	local function check_walkable(r, label)
		eq(#r.omissions, 0, label .. " is graded")
		eq(r.unpublished, nil, label .. " is published")
		local ground = after(r.region, r.changes)
		local e = r.profile[r.length].y
		for z = 20, 21 do
			local join = ground(10 + r.length, z)
			eq(join <= e and join >= e - 1, true, label .. " has no jump at the join (z " .. z .. ")")
			for k = 0, roads.APRON_LENGTH - 1 do
				local x = 10 + r.length + k
				if x - 10 < roads.APPROACH_LENGTH then
					local y = ground(x, z)
					-- Flush for the landing rows, then the apron may move a node a row.
					local dev = math.max(math.floor(k / roads.APRON_RISE_ROWS), k - roads.APRON_LANDING_ROWS + 1)
					if k < roads.APRON_LANDING_ROWS then dev = 0 end
					eq(math.abs(y - e) <= dev, true, label .. " apron row " .. k .. " is in its band")
				end
			end
		end
	end

	-- Flat ground does not change: only the four ramp rows are written.
	local r = plan(function() return 0 end)
	check_walkable(r, "flat")
	eq(#r.changes, 8, "flat ground gets the ramp and no apron")

	-- A lip: the first row past the minimum ramp is one node higher. The ramp
	-- carries on to it instead of ending a block below.
	r = plan(function(x) return x >= 14 and 1 or 0 end)
	check_walkable(r, "lip")
	eq(r.length > 4, true, "the ramp is extended over the lip")
	eq(r.profile[r.length].y, 1, "the extended ramp ends at the higher ground")
	-- A one-node drop just past the ramp (the usual real lip): the seam and the
	-- landing rows are filled flush with the last ramp node, whether the drop
	-- lasts or recovers.
	local function flush(r, label)
		check_walkable(r, label)
		local ground = after(r.region, r.changes)
		local e = r.profile[r.length].y
		for k = 0, roads.APRON_LANDING_ROWS - 1 do
			for z = 20, 21 do
				eq(ground(10 + r.length + k, z), e, label .. " row " .. k .. " is flush with the ramp end")
			end
		end
	end
	flush(plan(function(x) return x >= 14 and -1 or 0 end), "lasting drop")
	flush(plan(function(x) return (x >= 14 and x <= 16) and -1 or 0 end), "recovering drop")
	flush(plan(function(x) return x >= 14 and 5 or 4 end), "drop on high ground")
	-- Mud past the stub is natural ground to the apron (Roads accepts it).
	r = plan(function(x) return x >= 14 and -1 or 0 end, function(x, y, z)
		if x >= 14 and y == -1 then return "mcl_mud:mud" end
	end)
	flush(r, "mud drop")
	-- Problems beyond the landing rows only end the apron; the exit stays published.
	r = plan(function(x) return x >= 14 and -1 or 0 end, function(x, y, z)
		if x >= 20 and y <= 0 then return "mcl_core:water_source" end
	end)
	eq(#r.omissions, 0, "late water keeps the stub")
	eq(r.unpublished, nil, "water past the landing rows does not unpublish")
	flush(r, "late water")
	for _, c in ipairs(r.changes) do eq(c.x < 20, true, "apron stops before the water") end
	-- No step is left where the apron stops: the natural ground there is 3 lower.
	r = plan(function(x) return x >= 18 and -3 or 0 end, function(x, y, z)
		if x >= 18 and y == -3 then return "mcl_core:water_source" end
	end)
	eq(r.unpublished, nil, "a drop to water past the landing rows keeps the exit")

	-- Steady slopes of 1 in 4 up and down, and a steeper 1 in 2 that the apron
	-- has to cut or fill back to the band.
	check_walkable(plan(function(x) return math.floor((x - 10) / 4) end), "1 in 4 up")
	check_walkable(plan(function(x) return -math.floor((x - 10) / 4) end), "1 in 4 down")
	r = plan(function(x) return math.floor((x - 10) / 2) end)
	check_walkable(r, "1 in 2 up")
	r = plan(function(x) return -math.floor((x - 10) / 2) end)
	check_walkable(r, "1 in 2 down")
	-- The eased bank is natural material, not cobble.
	local extra = 0
	for _, c in ipairs(r.changes) do
		if c.x >= 10 + r.length and c.name ~= "air" then
			extra = extra + 1
			eq(c.name == "mcl_core:dirt_with_grass" or c.name == "mcl_core:dirt", true, "apron fill is natural")
		end
	end
	eq(extra > 0, true, "a steep slope gets an apron")

	-- A cliff cannot be eased: the stub is kept, the exit is not published and
	-- nothing past the ramp is written.
	r = plan(function(x) return x >= 14 and 12 or 0 end)
	eq(#r.omissions, 0, "cliff keeps its stub")
	eq(type(r.unpublished), "string", "cliff exit is not published")
	for _, c in ipairs(r.changes) do eq(c.x < 14, true, "cliff apron writes nothing past the ramp") end
	-- Neither is a drop-off.
	r = plan(function(x) return x >= 14 and -8 or 0 end)
	eq(type(r.unpublished), "string", "drop-off exit is not published")
	-- The unpublished reason reaches grade's graded list.
	local openings = {}
	for t = 0, 1 do openings[#openings + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = "secondary"} end
	local _, failures, _, graded = roads.grade(openings, 0, world(function(x) return x >= 14 and 12 or 0 end), info, none)
	eq(#failures == 0 and #graded == 1, true, "unpublished cliff exit is still graded")
	eq(type(graded[1].unpublished), "string", "grade carries the unpublished reason")
	_, failures, _, graded = roads.grade(openings, 0, world(function() return 0 end), info, none)
	eq(graded[1].unpublished, nil, "a flat exit stays publishable")

	-- A 4-wide side street falls back to its two centre columns (#580) when a
	-- flank column cannot be built or published; nothing else falls back.
	local function street(width, kind)
		local out = {}
		for t = 0, width - 1 do
			out[#out + 1] = {x = 10, z = 20 + t, direction = {x = 1, z = 0}, street = 1, kind = kind}
		end
		return out
	end
	local flat = function() return 0 end
	local function obstruct(z) return function(x, y, zz) if x == 11 and y == 1 and zz == z then return "test:building" end end end
	local function zs(list) local out = {} for _, c in ipairs(list) do out[#out + 1] = c.z end return table.concat(out, ",") end
	local o4 = street(4, "secondary")
	local _, fails, _, gr, _, flanks = roads.grade(o4, 0, world(flat, obstruct(20)), info, none)
	eq(#fails, 0, "a flank obstruction does not lose the side street's road")
	eq(#gr, 1, "a flank obstruction still grades one road")
	eq(zs(gr[1].columns), "21,22", "the fallback road is the two centre columns")
	eq(zs(flanks), "20,23", "the flank openings are reported for closing")
	eq(o4[2].graded and o4[3].graded and not o4[1].graded and not o4[4].graded, true, "only the centre openings are flagged")
	_, fails, _, gr, _, flanks = roads.grade(street(4, "secondary"), 0, world(flat, obstruct(21)), info, none)
	eq(#fails, 1, "a centre obstruction still fails")
	eq(#flanks, 0, "a failed crossing has no flanks to close")
	_, fails, _, gr = roads.grade(street(4, "secondary"), 0, world(flat, obstruct(21)), info, none, true)
	eq(#fails[1].columns, 4, "the failure carries the full crossing")
	-- A flank landing that cannot be eased unpublishes the wide road only.
	local cliff = function(x, z) return x >= 14 and z == 20 and 12 or 0 end
	_, fails, _, gr, _, flanks = roads.grade(street(4, "secondary"), 0, world(cliff), info, none)
	eq(#fails, 0, "a flank cliff does not fail")
	eq(zs(gr[1].columns), "21,22", "a flank cliff falls back to the centre columns")
	eq(gr[1].unpublished, nil, "the fallback road is published")
	eq(#flanks, 2, "a flank cliff reports its flanks")
	-- A cliff across the centre leaves the wide road, unpublished as before.
	_, fails, _, gr, _, flanks = roads.grade(street(4, "secondary"), 0, world(function(x) return x >= 14 and 12 or 0 end), info, none)
	eq(#gr == 1 and #gr[1].columns == 4 and type(gr[1].unpublished) == "string", true, "a full cliff keeps the wide, unpublished road")
	eq(#flanks, 0, "a full cliff has no flanks")
	-- Principal and 5-wide crossings have no fallback.
	_, fails, _, gr = roads.grade(street(6, "principal"), 0, world(flat, obstruct(21)), info, none)
	eq(#fails, 1, "a principal flank obstruction fails as before")
	local cliff21 = function(x, z) return x >= 14 and z == 21 and 12 or 0 end
	_, fails, _, gr = roads.grade(street(6, "principal"), 0, world(cliff21), info, none)
	eq(#gr == 1 and #gr[1].columns == 4 and type(gr[1].unpublished) == "string", true, "a principal flank cliff keeps its wide road")
	_, fails, _, gr = roads.grade(street(5, "secondary"), 0, world(flat, obstruct(21)), info, none)
	eq(#fails, 1, "a 5-wide street has no fallback")

	-- Cross slope: ground tilting across the road, and the bank beside it steps
	-- at most one node per column.
	r = plan(function(x, z) return math.floor((z - 20) / 2) + math.floor((x - 10) / 4) end)
	check_walkable(r, "cross slope")
	do
		local ground = after(r.region, r.changes)
		for x = 10 + r.length, 10 + r.length + 6 do
			for z = 18, 22 do
				eq(math.abs(ground(x, z + 1) - ground(x, z)) <= 2, true, "cross slope bank is gentle at " .. x .. "," .. z)
			end
		end
	end

	-- Water beside the apron is left alone; water in the road's way unpublishes.
	local slope = function(x) return math.floor((x - 10) / 2) end
	r = plan(slope, function(x, y, z) if z == 22 and x >= 14 and y <= 12 then return "mcl_core:water_source" end end)
	eq(#r.omissions, 0, "sloping ground beside water is still planned")
	eq(r.unpublished, nil, "water beside the apron does not unpublish the exit")
	for _, c in ipairs(r.changes) do eq(c.z ~= 22 and c.z ~= 23 or c.x < 14, true, "water column is never written") end
	r = plan(slope, function(x, y, z) if z == 21 and x >= 16 and y <= 12 then return "mcl_core:water_source" end end)
	eq(type(r.unpublished), "string", "water in the road's own width unpublishes the exit")
	-- Buildings and protected nodes are never replaced.
	r = plan(slope, function(x, y, z) if z == 22 and x >= 14 and y <= 12 then return "mcl_core:stonebrick" end end)
	for _, c in ipairs(r.changes) do eq(c.z ~= 22 and c.z ~= 23 or c.x < 14, true, "building column is never written") end
	r = plan(slope, nil, function(p) return p.z == 22 and p.x >= 14 end)
	for _, c in ipairs(r.changes) do eq(c.z ~= 22 or c.x < 14, true, "protected column is never written") end
	local ends = 10 + r.length
	r = plan(slope, nil, function(p) return p.z == 20 and p.x >= ends end)
	eq(type(r.unpublished), "string", "protected node in the road's width unpublishes the exit")

	-- Every write stays inside approach_bounds, whatever the terrain.
	local bounds = roads.approach_bounds(cols(), 0)
	local state = 12345
	local function rnd(n) state = (state * 1103515245 + 12345) % 2147483648; return state % n end
	local checked = 0
	for trial = 1, 150 do
		local a, b, c = rnd(7) - 3, rnd(7) - 3, rnd(5)
		local height = function(x, z) return math.floor((x - 10) * a / 3) + math.floor((z - 20) * b / 3) + ((x * 7 + z * 3 + trial) % (c + 1)) end
		local ok, res = pcall(plan, height)
		eq(ok, true, "random terrain " .. trial .. " plans")
		if ok then
			for _, ch in ipairs(res.changes) do
				checked = checked + 1
				if ch.x < bounds.min.x or ch.x > bounds.max.x or ch.y < bounds.min.y or ch.y > bounds.max.y
						or ch.z < bounds.min.z or ch.z > bounds.max.z then
					eq(ch.x .. "," .. ch.y .. "," .. ch.z, "inside", "write inside approach bounds (trial " .. trial .. ")")
				end
			end
		end
	end
	eq(checked > 0, true, "random terrain wrote something")

	-- #576 review. A lip continuation that then meets water falls back to the
	-- row that ended the ramp cleanly instead of losing the road.
	r = plan(function(x) return x >= 14 and 2 or 0 end, function(x, y)
		if x >= 16 and y <= 2 then return "mcl_core:water_source" end
	end)
	eq(#r.omissions, 0, "a lip followed by water keeps the short road")
	eq(r.length, 4, "the road falls back to the clean ending")
	for _, c in ipairs(r.changes) do
		if c.name:match("cobble") then eq(c.x < 14, true, "fallback drops the continued rows") end
	end

	-- A ramp of the full 16 rows has no room for the landing rows in the
	-- reserved approach: it is built but not published.
	r = plan(function(x) return x >= 11 and 14 or 0 end)
	eq(r.length, roads.RAMP_MAX, "steep terrain gives a 16 row ramp")
	eq(#r.omissions, 0, "the long ramp is still built")
	eq(type(r.unpublished), "string", "a ramp with no room for landing rows is not published")

	-- Where the apron ends it meets the natural ground without a new wall: the
	-- step to the row beyond is no more than the ground's own one node per row.
	local function end_step(height, overrides, label)
		local rr = plan(height, overrides)
		eq(#rr.omissions, 0, label .. " is graded")
		local ground = after(rr.region, rr.changes)
		local last = 0
		for _, c in ipairs(rr.changes) do
			if c.x >= 10 + rr.length and c.z == 20 and c.name ~= "cobble" then last = math.max(last, c.x) end
		end
		eq(last > 0, true, label .. " has an apron")
		for x = 10 + rr.length, last + 1 do
			eq(math.abs(ground(x + 1, 20) - ground(x, 20)) <= 1, true, label .. " has no wall at " .. x)
		end
	end
	end_step(function(x) return -math.floor((x - 10) / 2) end, nil, "1 in 2 down")
	end_step(function(x) return math.floor((x - 10) / 2) end, nil, "1 in 2 up")
	-- Early stop: the ground drops away at x = 22, past what the apron may fill.
	end_step(function(x) return x >= 22 and -9 or -math.floor((x - 10) / 2) end, nil, "early stop")

	-- Early stop: a drop of 6 at x = 22 is past what the apron may fill, so the
	-- apron ends before it. Trimming keeps the last eased row from standing taller
	-- above the far side than the natural ground did.
	do
		local height = function(x) return math.floor(-(x - 10) * 2 / 3) + (x >= 22 and -6 or 0) end
		local rr = plan(function(x) return height(x) end)
		eq(#rr.omissions == 0 and rr.unpublished == nil, true, "early stop keeps the exit")
		local ground = after(rr.region, rr.changes)
		local worst, natural = 0, 0
		for x = 10 + rr.length, 29 do
			worst = math.max(worst, math.abs(ground(x + 1, 20) - ground(x, 20)))
			natural = math.max(natural, math.abs(height(x + 1) - height(x)))
		end
		eq(worst <= natural, true, "the apron adds no step beyond the natural ground's own (" .. worst .. " vs " .. natural .. ")")
	end

	-- Trunks standing on a changed apron column are cleared whole.
	do
		local function tinfo(name)
			if name:match("trunk") then return {walkable = true, tree = true} end
			return info(name)
		end
		local region = world(function(x) return math.floor((x - 10) / 2) end, function(x, y, z)
			if x == 20 and z == 20 and y >= 6 and y <= 10 then return "mcl_trees:trunk" end
		end)
		local changes = roads.approach(cols(), 0, region, tinfo, none)
		local cleared = {}
		for _, c in ipairs(changes) do if c.x == 20 and c.z == 20 and c.name == "air" then cleared[c.y] = true end end
		local touched = false
		for _, c in ipairs(changes) do if c.x == 20 and c.z == 20 then touched = true end end
		if touched then for y = 6, 10 do eq(cleared[y], true, "trunk node " .. y .. " is cleared with its column") end end
		eq(touched, true, "the trunk column is changed by the test terrain")
	end

	-- Mangrove roots in the apron (#584, Roads #247). The ground drops by 3 past
	-- the ramp, so the landing rows are filled. Plain roots standing on it are
	-- cleared like trunks (with whatever stands above them), muddy roots are
	-- natural ground like mud, waterlogged roots are an obstacle.
	do
		local ROOTS, MUD, LOGGED = "mcl_mangrove:mangrove_roots", "mcl_mangrove:mangrove_mud_roots", "mcl_mangrove:water_logged_roots"
		local function rinfo(name)
			if name:match("trunk") then return {walkable = true, tree = true} end
			return info(name)
		end
		local function drop(overrides)
			local region = world(function(x) return x >= 14 and -3 or 0 end, overrides)
			local changes, omissions, length, profile, unpublished = roads.approach(cols(), 0, region, rinfo, none)
			return {region = region, changes = changes, omissions = omissions, length = length,
				profile = profile, unpublished = unpublished}
		end
		local rr = drop(function(x, y, z)
			if x >= 14 and x <= 17 and y == -2 then return ROOTS end
			if x == 15 and z == 20 and y >= -1 and y <= 7 then return y >= 5 and y <= 6 and ROOTS or "mcl_trees:trunk" end
		end)
		eq(rr.unpublished, nil, "plain roots in the landing rows do not unpublish the exit")
		eq(#rr.omissions, 0, "plain roots in the landing rows keep the stub")
		local ground = after(rr.region, rr.changes)
		local e = rr.profile[rr.length].y
		for k = 0, roads.APRON_LANDING_ROWS - 1 do
			eq(ground(10 + rr.length + k, 20), e, "rows over plain roots are flush (row " .. k .. ")")
		end
		-- Nothing of the column is left hanging above the filled ground.
		local set = {}
		for _, c in ipairs(rr.changes) do set[c.x .. ":" .. c.y .. ":" .. c.z] = c.name end
		for y = e + 1, 9 do
			local name = set["15:" .. y .. ":20"] or rr.region.get(15, y, 20)
			eq(name, "air", "no trunk or root left hanging at y " .. y)
		end

		-- Muddy roots are ground: filled over, never an obstruction.
		rr = drop(function(x, y) if x >= 14 and y == -3 then return MUD end end)
		eq(rr.unpublished, nil, "muddy roots are natural ground in the apron")
		ground = after(rr.region, rr.changes)
		for k = 0, roads.APRON_LANDING_ROWS - 1 do
			eq(ground(10 + rr.length + k, 20), rr.profile[rr.length].y, "rows over muddy roots are flush (row " .. k .. ")")
		end

		-- Waterlogged roots are never cleared or built over.
		rr = drop(function(x, y, z) if x == 15 and z == 20 and y == -2 then return LOGGED end end)
		eq(type(rr.unpublished), "string", "waterlogged roots in the landing rows unpublish the exit")
		-- The ramp itself still treats every kind of roots as an obstruction.
		for _, name in ipairs({ROOTS, MUD, LOGGED}) do
			local ramp = plan(function() return 0 end, function(x, y, z)
				if x == 12 and z == 20 and y == 1 then return name end
			end)
			eq(#ramp.omissions, 1, name .. " in the ramp's way is still an obstruction")
		end
	end

	-- Every published exit has the seam and landing rows flush with the ramp end.
	for trial = 1, 150 do
		local a, b, c = rnd(7) - 3, rnd(7) - 3, rnd(5)
		local height = function(x, z) return math.floor((x - 10) * a / 3) + math.floor((z - 20) * b / 3) + ((x * 7 + z * 3 + trial) % (c + 1)) end
		local rr = plan(height)
		if #rr.omissions == 0 and not rr.unpublished then
			local ground = after(rr.region, rr.changes)
			local last = rr.profile[rr.length]
			-- A descending stair (facing the town) sits one node above the ground it meets.
			local e = last.y - (last.name == roads.RAMP_STAIR and last.param2 == 3 and 1 or 0)
			for k = 0, roads.APRON_LANDING_ROWS - 1 do
				for z = 20, 21 do
					eq(ground(10 + rr.length + k, z), e, "random exit " .. trial .. " landing row " .. k .. " flush")
				end
			end
		end
	end
end
