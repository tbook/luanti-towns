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

-- Unwalled-style medieval towns: seven road crossings, two principal and five
-- secondary (graded 4 and 2 wide; the fifth is the cathedral side's, #539),
-- for 32 exit columns in all.
for _, seed in ipairs({1, 101}) do
	local plan = assert(planner.plan({x = 0, z = 0}, seed, {landmarks = profile}))
	eq(plan.town_type, "medieval", "seed " .. seed .. " is a medieval plan")
	local exits = roads.exits(plan)
	eq(#exits, 32, "seed " .. seed .. " exit columns")
	local crossings = roads.crossings(exits)
	eq(#crossings, 7, "seed " .. seed .. " exits form seven crossings")
	local w = widths(exits)
	eq(table.concat(w, ","), "2,2,2,2,2,4,4", "seed " .. seed .. " outside crossing widths")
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
	eq(table.concat(widths(exits), ","), "2,2,2,2,2,2,2,2,2,4,4", "Roman crossing widths")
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
