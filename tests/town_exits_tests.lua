-- Verified road exits (#458): src/town_exits.lua. Loaded by tests/run.lua:
--   loadfile("tests/town_exits_tests.lua")(eq)
local eq = ...
local exits = dofile("src/town_exits.lua")

local COBBLE, STAIR = "mcl_core:cobble", "mcl_stairs:stair_cobble"

local function flat(source, x, z, dir, width)
	local columns = {}
	for t = 0, width - 1 do
		columns[#columns + 1] = dir.x ~= 0 and {x = x, z = z + t} or {x = x + t, z = z}
	end
	local profile = {}
	for n = 1, 4 do profile[n] = {y = 5, name = COBBLE, param2 = 0} end
	return {source = source, direction = dir, columns = columns, length = 4, profile = profile}
end

-- A fake world holding exactly what a candidate describes.
local function world_for(list)
	local nodes = {}
	for _, c in ipairs(list) do
		for _, col in ipairs(c.columns) do
			for n = 0, c.length - 1 do
				local s = c.profile[n + 1]
				nodes[(col.x + c.direction.x * n) .. ":" .. s.y .. ":" .. (col.z + c.direction.z * n)] = s
			end
		end
	end
	return nodes, function(x, y, z)
		local s = nodes[x .. ":" .. y .. ":" .. z]
		if not s then return "air", 0 end
		return s.name, s.param2
	end
end

local function ids(list)
	local out = {}
	for _, e in ipairs(list) do out[#out + 1] = e.id end
	return table.concat(out, ",")
end

-- Stable ids, independent of input and column order.
do
	local a = flat("street", 10, 20, {x = 1, z = 0}, 4)
	local b = flat("wall_postern", -10, 7, {x = -1, z = 0}, 2)
	local c = flat("wall_opening", 3, -9, {x = 0, z = 1}, 2)
	local d = flat("wall_gatehouse", 8, 30, {x = 0, z = -1}, 4)
	local _, get = world_for({a, b, c, d})
	local e1 = exits.verify({a, b, c, d}, get)
	local flipped = {}
	for _, cand in ipairs({d, c, b, a}) do
		local copy = {source = cand.source, direction = cand.direction, length = cand.length,
			profile = cand.profile, columns = {}}
		for i = #cand.columns, 1, -1 do copy.columns[#copy.columns + 1] = cand.columns[i] end
		flipped[#flipped + 1] = copy
	end
	local e2 = exits.verify(flipped, get)
	eq(ids(e1), ids(e2), "ids independent of input and column order")
	eq(ids(e1), "+x:10:20,+z:3:-9,-x:-10:7,-z:8:30", "exit ids use direction and first column")
	eq(e1[1].columns[1].z, 20, "columns sorted by transverse position")
	eq(e1[1].columns[4].z, 23, "last column")
	eq(e1[1].source, "street", "source preserved")
end

-- Flat and sloped profiles verify; results are fresh copies.
do
	local f = flat("street", 0, 0, {x = 1, z = 0}, 2)
	local sloped = {source = "wall_opening", direction = {x = 0, z = 1}, length = 5,
		columns = {{x = 40, z = 0}, {x = 41, z = 0}},
		profile = {{y = 5, name = COBBLE, param2 = 0}, {y = 6, name = STAIR, param2 = 0},
			{y = 7, name = STAIR, param2 = 0}, {y = 8, name = "mcl_stairs:slab_cobble", param2 = 0},
			{y = 8, name = COBBLE, param2 = 0}}}
	local _, get = world_for({f, sloped})
	local out, omitted = exits.verify({f, sloped}, get)
	eq(#out, 2, "flat and sloped exits verify")
	eq(#omitted, 0, "nothing omitted")
	eq(out[1].id, "+x:0:0", "sorted by id")
	eq(out[2].profile[2].name, STAIR, "sloped profile kept")
	out[2].profile[2].name = "changed"
	eq(sloped.profile[2].name, STAIR, "output does not alias input")
end

-- Mismatches drop the exit with a reason; the rest survive.
do
	local good = flat("street", 0, 0, {x = 1, z = 0}, 2)
	local bad_name = flat("street", 0, 10, {x = 1, z = 0}, 2)
	local bad_p2 = flat("street", 0, 20, {x = 1, z = 0}, 2)
	local missing = flat("street", 0, 30, {x = 1, z = 0}, 2)
	local nodes, get = world_for({good, bad_name, bad_p2, missing})
	nodes["2:5:11"] = {name = "mcl_core:stone", param2 = 0}
	nodes["3:5:20"] = {name = COBBLE, param2 = 1}
	nodes["1:5:30"] = nil
	local out, omitted = exits.verify({good, bad_name, bad_p2, missing}, get)
	eq(ids(out), "+x:0:0", "only the matching exit is kept")
	eq(#omitted, 3, "three omitted")
	for _, o in ipairs(omitted) do eq(type(o.reason), "string", "omission has a reason") end
	eq(omitted[1].id, "+x:0:10", "omitted sorted by id")
	-- "ignore" (not loaded) drops the exit.
	local out2, omitted2 = exits.verify({good}, function() return "ignore", 0 end)
	eq(#out2, 0, "unloaded nodes drop the exit")
	eq(omitted2[1].reason:find("not loaded", 1, true) ~= nil, true, "unloaded reason")
	-- A throwing reader propagates.
	eq(pcall(exits.verify, {good}, function() error("boom") end), false, "reader errors propagate")
end

-- Malformed candidates and duplicates.
do
	local good = flat("street", 0, 0, {x = 1, z = 0}, 2)
	local dup = flat("wall_opening", 0, 0, {x = 1, z = 0}, 2)
	local short = flat("street", 0, 50, {x = 1, z = 0}, 2)
	short.profile[4] = nil
	local wide = flat("street", 0, 60, {x = 1, z = 0}, 2)
	wide.columns = {{x = 0, z = 60}, {x = 0, z = 61}, {x = 0, z = 62}, {x = 0, z = 63}, {x = 0, z = 64}}
	local badsource = flat("street", 0, 70, {x = 1, z = 0}, 2)
	badsource.source = "magic"
	local _, get = world_for({good, dup})
	local out, omitted = exits.verify({good, dup, short, wide, badsource, "junk"}, get)
	eq(#out, 1, "only one valid exit")
	eq(#omitted, 5, "malformed and duplicate candidates omitted")
end

-- Caps: at most 32 exits and 32 omissions.
do
	local list = {}
	for i = 1, 40 do list[i] = flat("street", i * 10, 0, {x = 1, z = 0}, 2) end
	local _, get = world_for(list)
	local out, omitted = exits.verify(list, get)
	eq(#out, exits.MAX_EXITS, "exits capped")
	eq(#omitted, 8, "overflow reported")
	eq(out[1].id, "+x:100:0", "lexicographically lowest ids retained")
	local junk = {}
	for i = 1, 50 do junk[i] = {} end
	local _, om = exits.verify(junk, get)
	eq(#om, exits.MAX_OMITTED, "omissions capped")
end

local function text(r) return r.x1 .. "," .. r.z1 .. "," .. r.x2 .. "," .. r.z2 end

-- Core and structures.
do
	local core = exits.core_rect({x1 = 0, z1 = 0, x2 = 10, z2 = 12})
	eq(core.x1 .. "," .. core.z1 .. "," .. core.x2 .. "," .. core.z2, "-1,-1,11,13", "core widened by the wall line")
	local rects = exits.structure_rects({
		{min = {x = 30, y = 0, z = 30}, max = {x = 33, y = 5, z = 33}},
		{x1 = 20, z1 = 20, x2 = 22, z2 = 22},
		{x1 = 20, z1 = 20, x2 = 22, z2 = 22},
		{x1 = 0, z1 = 0, x2 = 5, z2 = 5},
		{x1 = "a"},
	}, {core})
	eq(#rects, 2, "duplicates, inner and malformed rects dropped")
	eq(rects[1].x1, 20, "sorted")
	local many = {}
	for i = 1, 200 do many[i] = {x1 = 100 + i * 5, z1 = 0, x2 = 102 + i * 5, z2 = 3} end
	local merged = exits.structure_rects(many, {core})
	eq(#merged, 1, "oversized list collapses to its union")
	eq(merged[1].x1, 105, "union x1")
	eq(merged[1].x2, 1102, "union x2")
end

-- A non-rectangular outline: an L whose bounding box has an empty corner.
do
	local args = {bounds = {x1 = 0, z1 = 0, x2 = 100, z2 = 100},
		boundary = {{x1 = 0, z1 = 0, x2 = 100, z2 = 30}, {x1 = 0, z1 = 31, x2 = 30, z2 = 100}},
		candidates = {}, boxes = {
			{x1 = 5, z1 = 5, x2 = 9, z2 = 9},       -- a building inside the town
			{x1 = 29, z1 = 60, x2 = 35, z2 = 66},   -- a tower poking out of the recessed side
			{x1 = 70, z1 = 70, x2 = 80, z2 = 80},   -- outskirts in the empty corner of the bounds
		}}
	local p = exits.build(args, function() return "air", 0 end)
	eq(text(p.core), "-1,-1,101,101", "core is still the widened bounds")
	eq(#p.outline, 2, "one outline rect per boundary rect")
	eq(text(p.outline[1]), "-2,-2,102,32", "outline takes in the wall and parapet")
	eq(text(p.outline[2]), "-2,29,32,102", "second outline rect")
	eq(#p.structures, 2, "only rects inside the outline are dropped")
	eq(text(p.structures[1]), "29,60,35,66", "protruding wall feature kept")
	eq(text(p.structures[2]), "70,70,80,80", "outskirts inside the bounds but outside the outline kept")
	eq(exits.valid_published(p), true, "record with an outline is valid")
	local c = exits.copy_published(p)
	eq(text(c.outline[2]), "-2,29,32,102", "outline copied")
	c.outline[1].x1 = 50
	eq(p.outline[1].x1, -2, "outline copy is deep")
	local without = exits.without_exits(args, "verification failed")
	eq(#without.outline, 2, "record without exits keeps the outline")
	eq(#without.structures, 2, "and the same structures")

	-- Records saved before outlines existed stay valid and gain none.
	p.outline = nil
	eq(exits.valid_published(p), true, "record without an outline is valid")
	eq(exits.copy_published(p).outline, nil, "copy adds no outline")
	for _, bad in ipairs({"x", {}, {{x1 = 0}}}) do
		p.outline = bad
		eq(exits.valid_published(p), false, "malformed outline rejected")
	end
end

-- build + validation + copy.
do
	local f = flat("street", 0, 0, {x = 1, z = 0}, 2)
	local _, get = world_for({f})
	local p = exits.build({bounds = {x1 = -20, z1 = -20, x2 = -5, z2 = -5}, candidates = {f},
		boxes = {{x1 = 50, z1 = 50, x2 = 60, z2 = 60}}}, get)
	eq(exits.valid_published(p), true, "built record is valid")
	local c = exits.copy_published(p)
	c.exits[1].columns[1].x = 99
	eq(p.exits[1].columns[1].x, 0, "copy is deep")
	eq(exits.valid_published(c), false, "an exit whose id differs from its columns is invalid")
	local none = exits.without_exits({bounds = {x1 = 0, z1 = 0, x2 = 1, z2 = 1}}, "verification failed")
	eq(exits.valid_published(none), true, "record without exits is valid")
	eq(#none.exits, 0, "no exits")
	eq(none.omitted[1].reason, "verification failed", "reason kept")
	for _, broken in ipairs({"x", {}, {format = 2}, {format = 1, core = {}},
		{format = 1, core = {x1 = 0, z1 = 0, x2 = 1, z2 = 1}, structures = {{}}, exits = {}, omitted = {}},
		{format = 1, core = {x1 = 0, z1 = 0, x2 = 1, z2 = 1}, structures = {}, exits = {{id = "x"}}, omitted = {}},
		{format = 1, core = {x1 = 0, z1 = 0, x2 = 1, z2 = 1}, structures = {}, exits = {}, omitted = {{}}}}) do
		eq(exits.valid_published(broken), false, "malformed published rejected")
	end
end

-- Profile boxes (#487): the area publication loads covers every profile node.
-- The load-then-publish behaviour is tested in outskirts_integration_tests.lua.
do
	local f = flat("street", 10, 20, {x = 1, z = 0}, 2)
	local box = exits.profile_box(f)
	eq(box.min.x .. "," .. box.min.y .. "," .. box.min.z, "10,5,20", "profile box minimum")
	eq(box.max.x .. "," .. box.max.y .. "," .. box.max.z, "13,5,21", "profile box maximum")
	eq(exits.profile_box({source = "street", direction = {x = 2, z = 0}, columns = {{x = 0, z = 0}},
		length = 1, profile = {{y = 5, name = COBBLE, param2 = 0}}}), nil, "malformed candidate has no box")
end

-- Access corridors (#481): one rect per candidate beyond its far end.
do
	local D, M = exits.CORRIDOR_DEPTH, exits.CORRIDOR_SIDE_MARGIN
	local function rect_text(r) return r.x1 .. "," .. r.z1 .. "," .. r.x2 .. "," .. r.z2 end
	local function cand(dir, columns, length)
		return {source = "street", direction = dir, columns = columns, length = length,
			profile = {}}
	end
	-- Two columns 1 apart across the exit; length 4 puts the first corridor step at 4.
	local px = cand({x = 1, z = 0}, {{x = 10, z = 0}, {x = 10, z = 1}}, 4)
	local nx = cand({x = -1, z = 0}, {{x = -10, z = 0}, {x = -10, z = 1}}, 4)
	local pz = cand({x = 0, z = 1}, {{x = 0, z = 10}, {x = 1, z = 10}}, 3)
	local nz = cand({x = 0, z = -1}, {{x = 0, z = -10}}, 3)
	local rects = exits.corridor_rects({px, nx, pz, nz})
	eq(D, 12, "corridor depth")
	eq(M, 4, "corridor side margin")
	eq(#rects, 4, "one corridor per candidate")
	eq(rect_text(rects[1]), (10 + 4) .. ",-" .. M .. "," .. (10 + 4 + D - 1) .. "," .. (1 + M),
		"+x corridor starts past the far end and spans the columns plus margin")
	eq(rect_text(rects[2]), (-10 - 4 - D + 1) .. ",-" .. M .. "," .. (-10 - 4) .. "," .. (1 + M),
		"-x corridor mirrors +x")
	eq(rect_text(rects[3]), (0 - M) .. "," .. (10 + 3) .. "," .. (1 + M) .. "," .. (10 + 3 + D - 1),
		"+z corridor")
	eq(rect_text(rects[4]), (0 - M) .. "," .. (-10 - 3 - D + 1) .. "," .. (0 + M) .. "," .. (-10 - 3),
		"-z corridor with one column")
	-- Each rect is a fresh rect with x1 <= x2 and z1 <= z2.
	eq(rects[1].x1 <= rects[1].x2 and rects[1].z1 <= rects[1].z2, true, "corridor rect is ordered")
	-- Malformed candidates are skipped without raising an error.
	local bad = {
		nil, "street", {},
		{direction = {x = 2, z = 0}, columns = {{x = 0, z = 0}}, length = 4},
		{direction = {x = 1, z = 1}, columns = {{x = 0, z = 0}}, length = 4},
		{direction = {x = 1, z = 0}, columns = nil, length = 4},
		{direction = {x = 1, z = 0}, columns = {}, length = 4},
		{direction = {x = 1, z = 0}, columns = {{x = 0.5, z = 0}}, length = 4},
		{direction = {x = 1, z = 0}, columns = {"x"}, length = 4},
		{direction = {x = 1, z = 0}, columns = {{x = 0, z = 0}}, length = 0},
		{direction = {x = 1, z = 0}, columns = {{x = 0, z = 0}}, length = 17},
		{direction = {x = 1, z = 0}, columns = {{x = 0, z = 0}}, length = "4"},
	}
	local kept = exits.corridor_rects(bad)
	eq(#kept, 0, "malformed candidates produce no corridors")
	local mixed = exits.corridor_rects({bad[4], px, bad[9]})
	eq(#mixed, 1, "malformed candidates skipped beside a valid one")
	eq(rect_text(mixed[1]), rect_text(rects[1]), "valid candidate kept beside malformed ones")
	eq(#exits.corridor_rects(nil), 0, "nil candidate list gives no corridors")
end

-- Outskirts plots may not overlap a corridor (#481).
do
	local outskirts = dofile("src/outskirts.lua")
	local cand = {direction = {x = 1, z = 0}, columns = {{x = 10, z = 0}, {x = 10, z = 1}}, length = 4}
	local protected = {x0 = -100, z0 = -100, x1 = -90, z1 = -90, margin = 0,
		features = exits.corridor_rects({cand})}
	local inside = {x1 = 20, z1 = 2, x2 = 22, z2 = 4}
	local fits, reason = outskirts.fits(inside, {}, protected)
	eq(fits, false, "plot inside an access corridor is rejected")
	eq(reason, "plot_protected", "corridor collision reports protected plot")
	local beside = {x1 = 20, z1 = 6, x2 = 22, z2 = 8}
	eq(outskirts.fits(beside, {}, protected), true, "plot beyond the side margin is kept")
	local before = {x1 = 12, z1 = 0, x2 = 13, z2 = 1}
	eq(outskirts.fits(before, {}, protected), true, "plot on the exit's own run is not in the corridor")
	local beyond = {x1 = 30, z1 = 0, x2 = 32, z2 = 1}
	eq(outskirts.fits(beyond, {}, protected), true, "plot beyond the corridor depth is kept")
end

-- Gate piers (#511) are recorded as omitted exits with reason "dock" after the
-- verified candidates; the omission list stays within MAX_OMITTED.
do
	local args = {bounds = {x1 = 0, z1 = 0, x2 = 10, z2 = 10},
		boundary = {{x1 = 0, z1 = 0, x2 = 4, z2 = 4}}, candidates = {}, boxes = {},
		extra_omitted = {{reason = "dock"}, {reason = "dock"}}}
	local published = exits.build(args, function() return "air", 0 end)
	eq(#published.exits, 0, "piers publish no exits")
	eq(#published.omitted, 2, "each pier is an omitted exit")
	eq(published.omitted[1].reason, "dock", "pier omission reason")
	eq(exits.valid_published(published), true, "record with dock omissions is valid")
end

-- Recorded columns are narrowed to the centred MAX_COLUMNS (#568); a double
-- gatehouse is six wide and is published as its middle four.
do
	local function col_text(cols)
		local t = {}
		for i, c in ipairs(cols) do t[i] = c.x .. "," .. c.z end
		return table.concat(t, " ")
	end
	local function line(n, t, across) -- columns at transverse t = 0 .. n-1 (+ offset)
		local out = {}
		for i = 0, n - 1 do
			out[#out + 1] = across == "z" and {x = 10, z = t + i} or {x = t + i, z = 10}
		end
		return out
	end
	local plus_x, plus_z = {x = 1, z = 0}, {x = 0, z = 1}
	-- Six wide, across z: middle four are t = 1..4.
	eq(col_text(exits.centred_columns(line(6, 0, "z"), plus_x)), "10,1 10,2 10,3 10,4",
		"six columns across z keep the middle four")
	-- Six wide, across x (z-axis road): middle four are x = 1..4.
	eq(col_text(exits.centred_columns(line(6, 0, "x"), plus_z)), "1,10 2,10 3,10 4,10",
		"six columns across x keep the middle four")
	-- Input order does not matter: the centre is taken across the road.
	local shuffled = {{x = 10, z = 3}, {x = 10, z = 0}, {x = 10, z = 5}, {x = 10, z = 2},
		{x = 10, z = 1}, {x = 10, z = 4}}
	eq(col_text(exits.centred_columns(shuffled, plus_x)), "10,1 10,2 10,3 10,4",
		"unsorted six columns are centred and sorted")
	-- Five wide: the odd excess drops the low side first (as town_roads.crossings).
	eq(col_text(exits.centred_columns(line(5, 0, "z"), plus_x)), "10,0 10,1 10,2 10,3",
		"five columns keep the first four across z")
	-- Four or fewer come back unchanged, in input order.
	eq(col_text(exits.centred_columns(line(4, 0, "z"), plus_x)), "10,0 10,1 10,2 10,3",
		"four columns are unchanged")
	local two = {{x = 7, z = 9}, {x = 7, z = 8}}
	eq(col_text(exits.centred_columns(two, plus_x)), "7,9 7,8", "two columns keep input order")
	-- Fresh tables: the caller's columns are not aliased.
	local out = exits.centred_columns(two, plus_x)
	out[1].x = 99
	eq(two[1].x, 7, "centred columns are fresh tables")
	-- A narrowed set normalizes as an exit.
	local narrowed = exits.centred_columns(line(6, 0, "z"), plus_x)
	local e = exits.normalize({source = "wall_gatehouse", direction = plus_x, columns = narrowed,
		length = 4, profile = flat("wall_gatehouse", 10, 0, plus_x, 4).profile})
	eq(e ~= nil, true, "a narrowed six-wide approach normalizes")
end
