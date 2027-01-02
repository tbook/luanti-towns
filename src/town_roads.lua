-- Outside-road helpers shared by Roman and medieval towns (#357): road openings
-- in a town boundary, and the cobblestone ramps that grade them down to natural
-- terrain. Pure Lua: no Minetest globals at load; the world is reached only
-- through the region, node_info and protected arguments passed by callers.
local M = {}

-- Search for support up to 32 nodes below the town surface. Beyond that,
-- an unobstructed wall column hangs from its normal level top for this same
-- maximum depth instead of disappearing entirely.
M.DEPTH = 32

-- Outside gate/postern roads: cobblestone ramp pieces. A ramp is at most
-- RAMP_MAX columns long and at least RAMP_MIN columns long.
M.RAMP_FULL = "mcl_core:cobble"
M.RAMP_SLAB = "mcl_stairs:slab_cobble"
M.RAMP_STAIR = "mcl_stairs:stair_cobble"
M.RAMP_MAX = 16
M.RAMP_MIN = 4

-- Apron (#576): natural ground eased past the ramp so a Country Roads road can
-- start from the stub. Rows past the ramp end may differ from the ramp's last
-- node by at most floor(row / APRON_RISE_ROWS) nodes, up or down, so the
-- seam and the landing rows are flush with the ramp end: a short flat landing, then 1 in APRON_RISE_ROWS. It runs
-- to APRON_LENGTH rows or the reserved approach length, whichever is shorter,
-- and APRON_SIDE nodes beyond the road on each side, where the bank steps by
-- at most one node per column. No column of the road's width may need more
-- than APRON_EARTH_MAX nodes of cut or fill, else the exit is not published.
-- Sizes are starting points to tune after playtest.
M.APRON_LENGTH = 12
M.APRON_SIDE = 2
M.APRON_RISE_ROWS = 4
M.APRON_EARTH_MAX = 4
-- Rows past the ramp where Roads needs the ground eased (its seam row and the
-- 3x3 landing cap); only a problem there withdraws the exit.
M.APRON_LANDING_ROWS = 4
-- A ramp that would end on a lip keeps going while the next row is up to this
-- much higher, or this much lower, than its last node.
M.LIP_REACH = 2
M.LIP_ROWS = 3
-- Mangrove roots in the apron (Roads #247).
M.ROOTS = "mcl_mangrove:mangrove_roots"
M.MUD_ROOTS = "mcl_mangrove:mangrove_mud_roots"

-- Gate piers (#511): where the approach fails because of water, a level
-- deck at gate height runs out over open water on posts, with a ladder down
-- to a small landing just above the water and one boat beside it. Sizes are
-- starting points to tune after playtest.
M.PIER_DECK = "mcl_core:wood"
M.PIER_POST = "mcl_fences:fence"
M.PIER_LADDER = "mcl_core:ladder"
M.PIER_LANDING = "mcl_core:wood"
M.PIER_LIGHT = "mcl_torches:torch"
M.PIER_BOAT = "mcl_boats:boat"
M.PIER_WATER = "mcl_core:water_source"
M.PIER_WIDTH = 3          -- deck width, centred on the street
M.PIER_MAX_LENGTH = 16    -- deck nodes from the gate outward
M.PIER_MIN_LENGTH = 4     -- the tip must be at least this far out
M.PIER_SIDE = 3           -- open water is checked this far either side of the centreline
M.PIER_BEYOND = 2         -- and this far past the tip
M.PIER_POST_SPACING = 3   -- posts on the outer deck columns every this many nodes
M.PIER_POST_DEPTH = 24    -- posts reach at most this far below the deck
M.PIER_MAX_DROP = 20      -- water surface at most this far below the deck (ladder length)

-- Stone piers (#595): a main exit facing wide water gets a broad stone pier
-- with full-width cobblestone steps down to it, instead of a wooden dock.
-- The steps (and any shore) take at most STONE_PIER_APPROACH_MAX rows; the
-- level part after them is STONE_PIER_LENGTH long, or STONE_PIER_LONGER more
-- than the steps if that is longer, and shortens in STONE_PIER_SHORTEN
-- stages, never below STONE_PIER_MIN_LENGTH or STONE_PIER_LONGER_MIN more
-- than the steps. The water margin is measured from the head. Sizes are
-- starting points to tune after playtest.
M.STONE_PIER_DECK = "mcl_core:stonebrick"
M.STONE_PIER_EDGE = "mcl_core:stone_smooth"
M.STONE_PIER_LANTERN = "mcl_lanterns:lantern_floor"
M.STONE_PIER_LANTERN_PARAM2 = 1   -- wallmounted: standing on the floor
M.STONE_PIER_APPROACH_MAX = 20    -- steps and shore rows before the level part
M.STONE_PIER_LENGTH = 24
M.STONE_PIER_LONGER = 8
M.STONE_PIER_SHORTEN = 4
M.STONE_PIER_MIN_LENGTH = 16
M.STONE_PIER_LONGER_MIN = 4
M.STONE_PIER_EDGE_COLUMNS = 1     -- edge columns each side of the road columns
M.STONE_PIER_HEAD_ROWS = 5        -- the last rows are wider
M.STONE_PIER_HEAD_EXTRA = 2       -- head columns each side beyond the deck
M.STONE_PIER_SIDE = 4             -- open water beside the head
M.STONE_PIER_BEYOND = 6           -- and past the end
M.STONE_PIER_FILL_DEPTH = 24      -- fill reaches at most this far below the deck
M.STONE_PIER_BOLLARD_FIRST = 4    -- first edge bollard pair, rows past the steps
M.STONE_PIER_BOLLARD_SPACING = 8
-- Reach of a stone pier's reserved area: the longest approach, the longest
-- level part and the water past it; and beside the road columns.
M.STONE_PIER_REACH = M.STONE_PIER_APPROACH_MAX
	+ math.max(M.STONE_PIER_LENGTH, M.STONE_PIER_APPROACH_MAX + M.STONE_PIER_LONGER) + M.STONE_PIER_BEYOND
M.STONE_PIER_SPREAD = M.STONE_PIER_EDGE_COLUMNS + M.STONE_PIER_HEAD_EXTRA + M.STONE_PIER_SIDE

-- Keep the natural-material helper for callers that need to distinguish
-- terrain from authored blocks. Wall support itself uses any solid node.
local NATURAL = {
	["mcl_core:stone"] = true, ["mcl_core:granite"] = true,
	["mcl_core:andesite"] = true, ["mcl_core:diorite"] = true,
	["mcl_core:dirt"] = true,
	["mcl_core:dirt_with_grass"] = true, ["mcl_core:dirt_with_snow"] = true,
	["mcl_core:dirt_with_grass_snow"] = true,
	["mcl_core:coarse_dirt"] = true, ["mcl_core:podzol"] = true,
	["mcl_core:sandstone"] = true, ["mcl_core:redsandstone"] = true,
	["mcl_core:gravel"] = true, ["mcl_core:sand"] = true,
	["mcl_core:redsand"] = true, ["mcl_core:clay"] = true,
	["mcl_deepslate:deepslate"] = true,
}

-- The Seasons mod (optional) swaps grass blocks for seasonal copies that keep
-- the base node's groups and walkability. Each copy is natural where the block
-- it replaces is. Seasonal leaves and tall grass or dormant flowers need no
-- entry: they are classified as vegetation by their copied groups.
local SEASONAL_BASE = {
	["seasons:dirt_with_grass_spring"] = "mcl_core:dirt_with_grass",
	["seasons:dirt_with_grass_winter"] = "mcl_core:dirt_with_grass",
}

local function natural(name)
	name = SEASONAL_BASE[name] or name
	-- Badlands terrain uses the hardened_clay family as natural substrate.
	-- Its uncolored and colored nodes share this prefix in VoxeLibre.
	return NATURAL[name] or name:match("^mcl_colorblocks:hardened_clay_[a-z_]+$") ~= nil
		or name == "mcl_colorblocks:hardened_clay"
end
M.natural = natural

-- Footprint of the first `length` ramp columns.
function M.approach_rect(columns, length)
	local r
	for _, c in ipairs(columns) do
		for _, n in ipairs({0, length - 1}) do
			local x, z = c.x + c.direction.x * n, c.z + c.direction.z * n
			if not r then r = {x1 = x, x2 = x, z1 = z, z2 = z}
			else
				r.x1, r.x2 = math.min(r.x1, x), math.max(r.x2, x)
				r.z1, r.z2 = math.min(r.z1, z), math.max(r.z2, z)
			end
		end
	end
	return r
end

-- Length of the reserved approach: the longest ramp, or a gate pier's reach
-- past its tip (#511), whichever is greater.
M.APPROACH_LENGTH = math.max(M.RAMP_MAX, M.PIER_MAX_LENGTH + M.PIER_BEYOND + 1)

-- Whether a wall feature (a gate or postern candidate) is a main exit: its
-- street is a principal one and it is not a postern. Openings carry their
-- kind themselves.
function M.is_main_exit(feature)
	return feature.kind == "principal" and not feature.postern
end

-- Region needed to read and write a ramp or gate pier of the maximum length,
-- with the pier's open-water margin on both sides. A main exit (by default
-- an opening of a principal street) reserves a stone pier's larger region.
function M.approach_bounds(columns, ground, main)
	if main == nil then main = columns[1].kind == "principal" end
	local length, s, below = M.APPROACH_LENGTH, M.PIER_SIDE, M.DEPTH
	if main then
		length, s = math.max(length, M.STONE_PIER_REACH), math.max(s, M.STONE_PIER_SPREAD)
		below = math.max(below, M.STONE_PIER_APPROACH_MAX + M.STONE_PIER_FILL_DEPTH + 2)
	end
	local r = M.approach_rect(columns, length)
	return {min = {x = r.x1 - s, y = ground - below, z = r.z1 - s},
		max = {x = r.x2 + s, y = ground + M.RAMP_MAX + 4, z = r.z2 + s}}
end

-- Widest outside road (the gate and postern stub width). A street wider than
-- this is narrowed to it, or to one less when its width is odd, so the road
-- stays centred on the street: 6 gives 4, 5 gives 3, and 4, 2 and 3 are kept.
M.MAX_OUTSIDE_WIDTH = 4

-- Outside road width for a street `n` columns wide inside the town.
function M.outside_width(n)
	if n <= M.MAX_OUTSIDE_WIDTH then return n end
	return M.MAX_OUTSIDE_WIDTH - (n - M.MAX_OUTSIDE_WIDTH) % 2
end

-- Whether a narrower stub replaces a wide one that could not be built or
-- published (#494, #580). Narrow is used when the wide one could not be built,
-- or when the narrow one both builds and publishes; otherwise the wide one
-- stays. Arguments: the wide omission count, the narrow omission count, and
-- whether the narrow stub is unpublished.
function M.prefer_narrow(wide_omissions, narrow_omissions, narrow_unpublished)
	return wide_omissions > 0 or (narrow_omissions == 0 and not narrow_unpublished)
end

-- Group openings into contiguous crossings (same street, direction and wall
-- line) and return each crossing's columns, narrowed to the outside road
-- width (see outside_width) and centred on the street's centreline, which is
-- graded as a ramp.
function M.crossings(openings)
	local groups, order = {}, {}
	for _, o in ipairs(openings) do
		local d = o.direction
		local transverse = d.x ~= 0 and o.z or o.x
		local k = tostring(o.street) .. ":" .. d.x .. ":" .. d.z .. ":" .. (d.x ~= 0 and o.x or o.z)
		if not groups[k] then groups[k] = {}; order[#order + 1] = k end
		groups[k][#groups[k] + 1] = {t = transverse, o = o}
	end
	table.sort(order)
	local out = {}
	for _, k in ipairs(order) do
		local list = groups[k]
		table.sort(list, function(a, b) return a.t < b.t end)
		local columns
		for i, item in ipairs(list) do
			if columns and item.t == list[i - 1].t + 1 then columns[#columns + 1] = item.o
			else columns = {item.o}; out[#out + 1] = columns end
		end
	end
	for i, run in ipairs(out) do
		local width = M.outside_width(#run)
		if #run > width then
			local skip, narrowed = math.floor((#run - width) / 2), {}
			for j = 1, width do narrowed[j] = run[skip + j] end
			out[i] = narrowed
		end
	end
	return out
end

-- Grade each crossing with the outside-road ramp. Returns the ramp changes
-- and a list of failed omissions (each also carries the crossing's direction); graded columns are flagged. A failed
-- crossing is left as it is (the street just ends at the boundary). The third
-- result lists the footprint of each graded ramp. The fourth lists the graded
-- ramps as {columns = {{x, z}...}, direction, length, profile, unpublished?} (see approach);
-- a failed crossing is absent. The fifth lists the gate piers built instead of
-- a ramp ({boat, columns}); they are not road exits. The sixth lists the flank
-- openings of a 4-wide side street that fell back to its two centre columns
-- (#580), which a walled town closes with wall. These are plans, not proof
-- that the writes landed.
function M.grade(openings, ground, region, node_info, protected, no_pier)
	local changes, failures, footprints, graded, piers, flanks = {}, {}, {}, {}, {}, {}
	for _, columns in ipairs(M.crossings(openings)) do
		local ramp, omissions, length, profile, unpublished = M.approach(columns, ground, region, node_info, protected)
		-- A 4-wide side street falls back to its two centre columns when the
		-- wide road cannot be built or published, as a 2-wide one always was.
		-- Nothing narrower is both centred and accepted by Roads for other widths.
		if #columns == 4 and columns[1].kind == "secondary" and (#omissions > 0 or unpublished) then
			local centre = {columns[2], columns[3]}
			local n_ramp, n_omissions, n_length, n_profile, n_unpublished = M.approach(centre, ground, region, node_info, protected)
			if #n_omissions == 0 and M.prefer_narrow(#omissions, 0, n_unpublished) then
				ramp, omissions, length, profile, unpublished = n_ramp, n_omissions, n_length, n_profile, n_unpublished
				flanks[#flanks + 1] = columns[1]; flanks[#flanks + 1] = columns[4]
				columns = centre
			end
		end
		if #omissions > 0 then
			local pier = not no_pier and omissions[1].reason == "approach: water in approach"
				and ((columns[1].kind == "principal" and M.stone_pier(columns, ground, region, node_info, protected))
					or M.pier(columns, ground, region, node_info, protected))
			if pier then
				for _, c in ipairs(pier.changes) do changes[#changes + 1] = c end
				footprints[#footprints + 1] = M.approach_rect(pier.columns, pier.footprint_length)
				local d = columns[1].direction
				piers[#piers + 1] = {boat = pier.boat, columns = pier.columns, direction = {x = d.x, z = d.z}}
			else
				local d = columns[1].direction
				omissions[1].direction = {x = d.x, z = d.z}
				if no_pier then omissions[1].columns = columns end
				failures[#failures + 1] = omissions[1]
			end
		else
			for _, c in ipairs(ramp) do changes[#changes + 1] = c end
			for _, c in ipairs(columns) do c.graded = true end
			footprints[#footprints + 1] = M.approach_rect(columns, length)
			local cols = {}
			for i, c in ipairs(columns) do cols[i] = {x = c.x, z = c.z} end
			graded[#graded + 1] = {columns = cols, direction = {x = columns[1].direction.x, z = columns[1].direction.z},
				length = length, profile = profile, unpublished = unpublished}
		end
	end
	return changes, failures, footprints, graded, piers, flanks
end


local FACEDIR = {["0:1"] = 0, ["1:0"] = 1, ["0:-1"] = 2, ["-1:0"] = 3}

-- Param2 of a stair that rises in direction `dir`, or (descending) one that
-- falls in it, rising back toward where the road came from.
local function stair_param2(dir, descending)
	if descending then return FACEDIR[(0 - dir.x) .. ":" .. (0 - dir.z)] end
	return FACEDIR[dir.x .. ":" .. dir.z]
end

-- Classify a node for road and pier layout: "air" (free, or vegetation and
-- non-solid items that may be cleared), "liquid", "terrain" (natural solid
-- ground), or "other" (any other solid or unknown node, never replaced).
local function classify(node_info, name)
	if name == "air" then return "air" end
	local info = node_info(name)
	if not info then return "other" end
	if info.liquid then return "liquid" end
	if info.vegetation or info.tree then return "air" end
	if M.natural(name) then return "terrain" end
	if not info.walkable then return "air" end
	return "other"
end

-- Natural ground height of a column: the first terrain node found going down
-- from above the highest ramp, through air and vegetation. Returns nil, y,
-- name, reason when something else (water, a building) or nothing is found.
local function surface_finder(ground, region, node_info, kinds)
	return function(x, z)
		for y = ground + M.RAMP_MAX + 1, ground - M.DEPTH, -1 do
			local name = region.get(x, y, z)
			local k = kinds and kinds[name] or classify(node_info, name)
			if k == "terrain" then return y end
			if k ~= "air" then return nil, y, name, k == "liquid" and "water in approach" or "water or obstruction" end
		end
		local y = ground - M.DEPTH
		return nil, y, region.get(x, y, z), "unsupported drop"
	end
end

-- Ease the natural ground past a ramp's last row (#576). `e` is the y of the ramp's last full block;
-- `first` is the number of ramp rows. Returns changes (empty when the ground is
-- already fine) or nil, reason when the road's own width cannot be eased.
-- Columns beside the road that cannot be changed are left as they are.
function M.apron(columns, first, e, ground, region, node_info, protected)
	-- Roads accepts mud and muddy mangrove roots as natural ground and clears
	-- plain roots, so the apron does too (the ramp does not). Waterlogged roots
	-- stay an obstacle.
	local kinds = {["mcl_mud:mud"] = "terrain", [M.MUD_ROOTS] = "terrain", [M.ROOTS] = "air"}
	local surface = surface_finder(ground, region, node_info, kinds)
	local dir = columns[1].direction
	local function kind(name) return kinds[name] or classify(node_info, name) end
	local along = dir.x ~= 0
	local lo, hi
	for _, c in ipairs(columns) do
		local t = along and c.z or c.x
		lo, hi = math.min(lo or t, t), math.max(hi or t, t)
	end
	local rows = math.min(M.APRON_LENGTH, M.APPROACH_LENGTH - first)
	local changes = {}
	local function dirt_like(name) return name:match("^mcl_core:dirt_with_") ~= nil or name:match("^seasons:dirt_with_") ~= nil end
	-- Plan one column to ground height `t`; returns nil, why when it cannot be
	-- done. Nothing is recorded for a column that fails.
	local function plan(x, z, s, t)
		if s == t then return {} end
		local top = region.get(x, s, z)
		local out = {}
		-- Everything stays inside approach_bounds.
		local ymax = ground + M.RAMP_MAX + 4
		if t > ymax then return nil, "ground too high" end
		local function trunk(y)
			-- Clear the rest of a trunk that stood on the changed column.
			while y <= ymax do
				local name = region.get(x, y, z)
				local info = node_info(name)
				if not (name == M.ROOTS or info and info.tree) or protected({x = x, y = y, z = z}) then return end
				out[#out + 1] = {x = x, y = y, z = z, name = "air", param2 = 0, clear_metadata = true}
				y = y + 1
			end
		end
		local function put(y, name)
			if protected({x = x, y = y, z = z}) then return false end
			out[#out + 1] = {x = x, y = y, z = z, name = name, param2 = 0,
				clear_metadata = region.get(x, y, z) ~= "air" or nil}
			return true
		end
		if t < s then
			for y = t + 1, math.min(math.max(s, t + 3), ymax) do
				local have = region.get(x, y, z)
				local k = kind(have)
				if k == "liquid" or k == "other" then return nil, "obstruction" end
				if have ~= "air" and not put(y, "air") then return nil, "protected" end
			end
			if dirt_like(top) and not put(t, top) then return nil, "protected" end
			trunk(math.min(math.max(s, t + 3), ymax) + 1)
		else
			local filler = dirt_like(top) and "mcl_core:dirt" or top
			for y = s + 1, t do
				local have = region.get(x, y, z)
				local k = kind(have)
				if k ~= "air" then return nil, "obstruction" end
				if not put(y, y == t and top or filler) then return nil, "protected" end
			end
			for y = t + 1, math.min(t + 3, ymax) do
				local have = region.get(x, y, z)
				if kind(have) == "other" or kind(have) == "liquid" then return nil, "obstruction" end
				if have ~= "air" and not put(y, "air") then return nil, "protected" end
			end
			trunk(math.min(t + 3, ymax) + 1)
		end
		return out
	end
	-- Rows 0 .. LANDING_ROWS - 1 (the seam row and the landing cap Roads needs)
	-- must be eased, or the exit is not published. A problem in a later row just
	-- ends the apron there.
	if rows < M.APRON_LANDING_ROWS then return nil, "no room past the ramp to ease a landing" end
	local kept, stopped = {}, nil
	local prev = {}
	for t = lo, hi do prev[t] = e end
	for k = 0, rows - 1 do
		local n = first + k
		local rise = math.floor(k / M.APRON_RISE_ROWS)
		local row, target, natural, hard, why = {}, {}, {}, k < M.APRON_LANDING_ROWS, nil
		-- Landing rows are flush with the ramp end. After them the natural ground
		-- is left alone while it is within the 1 in 4 band; otherwise the apron
		-- moves toward it by at most a node per row, so it rejoins the ground
		-- without a wall.
		local function column(t, ref, limit, from)
			local x = along and columns[1].x + dir.x * n or t
			local z = along and t or columns[1].z + dir.z * n
			local s, y, name, reason = surface(x, z)
			if not s then return nil, (reason or "unsupported drop") .. " (" .. tostring(name) .. ")" end
			natural[t] = s
			local want
			if from then
				if math.abs(s - e) <= rise then want = s
				else want = from + math.max(-1, math.min(1, s - from)) end
			else
				want = math.max(ref - limit, math.min(ref + limit, s))
			end
			if math.abs(s - want) > M.APRON_EARTH_MAX then return nil, "ground differs too much" end
			local out, bad = plan(x, z, s, want)
			if not out then return nil, bad end
			for _, c in ipairs(out) do row[#row + 1] = c end
			return want
		end
		for t = lo, hi do
			local want, reason
			if hard then want, reason = column(t, e, 0)
			else want, reason = column(t, e, 0, prev[t]) end
			if not want then why = reason; break end
			target[t] = want
		end
		if why then
			if hard then return nil, ("%s %d rows past the ramp"):format(why, k + 1) end
			stopped = {natural = natural, k = k}
			break
		end
		for t = lo, hi do prev[t] = target[t] end
		for _, side in ipairs({-1, 1}) do
			local ref = target[side < 0 and lo or hi]
			for d = 1, M.APRON_SIDE do
				local want = column((side < 0 and lo or hi) + side * d, ref, 1)
				if not want then break end
				ref = want
			end
		end
		kept[#kept + 1] = {changes = row, target = target, natural = natural}
	end
	-- Stopping early must not leave a step: while the last eased row differs from
	-- the natural ground just past it by more than a node, drop that row too.
	if stopped then
		local nat = stopped.natural
		while #kept > M.APRON_LANDING_ROWS do
			local last, step = kept[#kept], false
			for t, y in pairs(last.target) do
				if nat[t] and math.abs(nat[t] - y) > 1 then step = true end
			end
			if not step then break end
			-- The dropped row's own natural heights now face the previous row.
			nat = {}
			for t in pairs(last.target) do nat[t] = last.natural and last.natural[t] end
			kept[#kept] = nil
		end
	end
	for _, row in ipairs(kept) do
		for _, c in ipairs(row.changes) do changes[#changes + 1] = c end
	end
	return changes
end

-- Plan an outside road (all `columns` share one direction) that leaves town
-- ground level and slopes until it meets natural terrain. Heights are tracked
-- in half nodes: level 2y is a full block at node y, level 2y-1 a bottom slab
-- at node y. Each column outward moves one level (slab/full alternating), or
-- two levels (a stair) when the gap is at least two nodes and the road is on a
-- full block. Higher terrain is trenched to road width; lower terrain gets a
-- cobblestone causeway. Buildings, fluids and protected nodes are never
-- replaced: the first such hit omits the whole approach.
-- Returns changes, omissions, length, profile. profile[n + 1] = {y, name, param2}
-- is the road node written at step n (0 .. length - 1) in every column.
function M.approach(columns, ground, region, node_info, protected)
	local changes, omissions = {}, {}
	local dir = columns[1].direction
	local function kind(name) return classify(node_info, name) end
	local function fail(x, y, z, why, name)
		omissions[1] = {x = x, z = z, reason = "approach: " .. why, blocker = {x = x, y = y, z = z, node = name}}
		return {}, omissions
	end
	local surface = surface_finder(ground, region, node_info)
	local function put(x, y, z, name, param2)
		local have = region.get(x, y, z)
		if protected({x = x, y = y, z = z}) then return false, "protected", have end
		changes[#changes + 1] = {x = x, y = y, z = z, name = name, param2 = param2 or 0,
			clear_metadata = have ~= "air" and have ~= "ignore" or nil}
		return true
	end
	local level, last_step = 2 * ground, 0
	local profile, fallback = {}, nil
	-- Cut the plan back to `length` rows, then ease the ground beyond. The fifth
	-- result is why the finished road cannot be given a start for Country Roads
	-- (the stub is still built), or nil.
	local function finish(length, count, e)
		for i = #changes, count + 1, -1 do changes[i] = nil end
		for i = #profile, length + 1, -1 do profile[i] = nil end
		local extra, why = M.apron(columns, length, e, ground, region, node_info, protected)
		if not extra then return changes, omissions, length, profile, why end
		for _, c in ipairs(extra) do changes[#changes + 1] = c end
		return changes, omissions, length, profile
	end
	local function run()
	for n = 0, M.RAMP_MAX - 1 do
		-- A lip is only worth a few more rows; a steady slope never ends cleanly.
		if fallback and n >= fallback.length + M.LIP_ROWS then
			return finish(fallback.length, fallback.count, fallback.top)
		end
		local surf, top = {}, nil
		for i, c in ipairs(columns) do
			local x, z = c.x + dir.x * n, c.z + dir.z * n
			local s, y, name, why = surface(x, z)
			if not s then return fail(x, y, z, why, name) end
			surf[i] = s
			top = math.max(top or s, s)
		end
		local diff = 2 * top - level
		-- A descending stair leaves its outer half a half node below the road
		-- above it, so it may only be followed by another stair or a flat/rising
		-- piece, never a slab one full node lower.
		local stair = math.abs(diff) >= 4 and level % 2 == 0 or (diff == -2 and last_step == -2)
		local step = diff == 0 and 0 or stair and 2 or 1
		if diff < 0 then step = -step end
		-- A postern's stub starts on a flat block (#585): a rising first row would
		-- lift the head into the door's lintel, so the steps begin from row 1.
		if n == 0 and columns[1].level_start and step > 0 then step = 0 end
		level, last_step = level + step, step
		local y, name, p2 = nil, M.RAMP_FULL, 0
		if step == 2 then y, name, p2 = level / 2, M.RAMP_STAIR, stair_param2(dir)
		elseif step == -2 then y, name, p2 = level / 2 + 1, M.RAMP_STAIR, stair_param2(dir, true)
		elseif level % 2 == 0 then y = level / 2
		else y, name = (level + 1) / 2, M.RAMP_SLAB end
		profile[n + 1] = {y = y, name = name, param2 = p2}
		for i, c in ipairs(columns) do
			local x, z = c.x + dir.x * n, c.z + dir.z * n
			local function check(yy)
				local have = region.get(x, yy, z)
				local k = kind(have)
				if k == "liquid" then return fail(x, yy, z, "water in approach", have) end
				if k == "other" then return fail(x, yy, z, "water or obstruction", have) end
				return nil, have, k
			end
			local function write(yy, node, param2)
				local ok, why, have = put(x, yy, z, node, param2)
				if not ok then return fail(x, yy, z, why, have) end
			end
			-- Headroom and trench above the road surface.
			for yy = math.max(surf[i], y + 3), y + 1, -1 do
				local bad, have = check(yy)
				if bad then return bad, omissions end
				if have ~= "air" then
					local f = write(yy, "air")
					if f then return f, omissions end
				end
			end
			local bad = check(y)
			if bad then return bad, omissions end
			local f = write(y, name, p2)
			if f then return f, omissions end
			-- Causeway fill down to the first solid support.
			local yy = y - 1
			while true do
				if yy < ground - M.DEPTH then
					return fail(x, yy, z, "unsupported drop", region.get(x, yy, z))
				end
				local have = region.get(x, yy, z)
				local k = kind(have)
				if k == "liquid" then return fail(x, yy, z, "water in approach", have) end
				if k ~= "air" then break end
				f = write(yy, M.RAMP_FULL)
				if f then return f, omissions end
				yy = yy - 1
			end
		end
		if n >= M.RAMP_MIN - 1 and level == 2 * top then
			-- The ground may rise (a lip) or drop sharply just past this row: keep
			-- grading while that is modest, remembering this row as the fallback.
			local ahead
			if n < M.RAMP_MAX - 1 then
				ahead = -math.huge
				for _, c in ipairs(columns) do
					local s = surface(c.x + dir.x * (n + 1), c.z + dir.z * (n + 1))
					if not s then ahead = nil; break end
					ahead = math.max(ahead, s)
				end
			end
			local rise = ahead and ahead - top
			local lip = rise and (rise > 0 and rise <= M.LIP_REACH or rise == -M.LIP_REACH)
			if not lip then return finish(n + 1, #changes, top) end
			fallback = fallback or {length = n + 1, count = #changes, top = top}
		end
	end
	if fallback then return finish(fallback.length, fallback.count, fallback.top) end
	local c = columns[1]
	return fail(c.x + dir.x * (M.RAMP_MAX - 1), ground, c.z + dir.z * (M.RAMP_MAX - 1),
		"terrain not met within " .. M.RAMP_MAX .. " blocks", "unknown")
	end
	local result = {run()}
	-- A continuation over a lip that then fails (water, an obstruction, a
	-- protected node) falls back to the row that ended the ramp cleanly.
	if fallback and #omissions > 0 then
		omissions[1] = nil
		return finish(fallback.length, fallback.count, fallback.top)
	end
	return unpack(result)
end

-- Wallmounted param2 for a ladder whose wall lies in direction (wx, wz).
local function wallmounted(wx, wz)
	if wx > 0 then return 2 elseif wx < 0 then return 3 elseif wz > 0 then return 4 end
	return 5
end

-- Plan a gate pier (#511) for a crossing whose approach met water. The deck
-- sits at road height and runs straight out, centred on the street, to a tip
-- with open source water around it: PIER_SIDE either side at the water surface
-- and PIER_BEYOND past the tip. Posts go down from the outer deck columns
-- every PIER_POST_SPACING nodes, and from the tip's centre column (which
-- carries the ladder), through air and water until solid ground or
-- PIER_POST_DEPTH. A ladder hangs past the tip to a 2x2 landing just above the
-- water; a torch stands on the tip corner, and the boat's water cell is beside
-- the landing. If the water is at deck height minus one there is no ladder and
-- the tip is the landing.
-- With `span`, the deck is exactly as wide as `columns` (a wall gate's dock,
-- lined up with its passages) instead of PIER_WIDTH; the water margin is
-- measured from the deck's edges either way.
-- Returns {changes, boat, columns, footprint_length} or nil, reason. Unknown
-- nodes and protected nodes fail the whole pier; nothing is planned partially.
function M.pier(columns, ground, region, node_info, protected, span)
	local base, dir = columns[1], columns[1].direction
	local along = dir.x ~= 0
	local function at(n, t)
		if along then return base.x + dir.x * n, t end
		return t, base.z + dir.z * n
	end
	local lo, hi = math.huge, -math.huge
	for _, c in ipairs(columns) do
		local t = along and c.z or c.x
		lo, hi = math.min(lo, t), math.max(hi, t)
	end
	local mid = math.floor((lo + hi) / 2)
	local half = math.floor(M.PIER_WIDTH / 2)
	local dlo, dhi = mid - half, mid + half
	if span then dlo, dhi = lo, hi end
	-- Node name and class, or nil when the node is unknown (not loaded).
	local function look(x, y, z)
		local name = region.get(x, y, z)
		if name == nil or name == "ignore" then return nil end
		return name, classify(node_info, name)
	end
	local changes = {}
	local function put(x, y, z, name, param2)
		if protected({x = x, y = y, z = z}) then return false end
		local have = region.get(x, y, z)
		changes[#changes + 1] = {x = x, y = y, z = z, name = name, param2 = param2 or 0,
			clear_metadata = have ~= "air" and have ~= "ignore" or nil}
		return true
	end
	-- Surface y of the water column at deck step n, or nil when the first
	-- non-air node is not source water.
	local function water_surface(n)
		local cx, cz = at(n, mid)
		for y = ground - 1, ground - 1 - M.PIER_MAX_DROP, -1 do
			local name, k = look(cx, y, cz)
			if not name then return nil end
			if name == M.PIER_WATER then return y end
			if k ~= "air" then return nil end
		end
		return nil
	end
	local function open_water(n, y)
		for m = 0, M.PIER_BEYOND do
			for t = dlo - (M.PIER_SIDE - half), dhi + (M.PIER_SIDE - half) do
				local x, z = at(n + m, t)
				if look(x, y, z) ~= M.PIER_WATER then return false end
			end
		end
		return true
	end

	-- Find the tip: the first step with open water around it. Every deck and
	-- headroom node on the way must be free air (vegetation is cleared).
	local tip, water_y
	for n = 0, M.PIER_MAX_LENGTH - 1 do
		for t = dlo, dhi do
			local x, z = at(n, t)
			for y = ground, ground + 2 do
				local name, k = look(x, y, z)
				if not name or k ~= "air" then return nil, "pier blocked" end
			end
		end
		if n + 1 >= M.PIER_MIN_LENGTH then
			local y = water_surface(n)
			if y and open_water(n, y) then tip, water_y = n, y; break end
		end
	end
	if not tip then return nil, "no open water within " .. M.PIER_MAX_LENGTH .. " blocks" end

	-- The landing sits just above the water; a ladder runs down to it from
	-- deck height, beside the tip post.
	local landing_y = water_y + 1
	local ladder = landing_y < ground
	if ladder then
		local lx, lz = at(tip + 1, mid)
		for y = landing_y + 1, ground do
			local name, k = look(lx, y, lz)
			if not name or k ~= "air" then return nil, "ladder blocked" end
		end
		for m = 1, 2 do
			for t = mid, mid + 1 do
				local x, z = at(tip + m, t)
				local name, k = look(x, landing_y, z)
				if not name or k ~= "air" then return nil, "landing blocked" end
			end
		end
	end

	-- Deck and headroom.
	for n = 0, tip do
		for t = dlo, dhi do
			local x, z = at(n, t)
			if not put(x, ground, z, M.PIER_DECK) then return nil, "protected" end
			for y = ground + 1, ground + 2 do
				if look(x, y, z) ~= "air" then
					if not put(x, y, z, "air") then return nil, "protected" end
				end
			end
		end
	end

	-- Posts go down from deck height to solid support (or the depth cap).
	local function post(x, z)
		for y = ground - 1, ground - M.PIER_POST_DEPTH, -1 do
			local name, k = look(x, y, z)
			if not name then return nil, "unknown" end
			if k == "terrain" or k == "other" then return true end
			if not put(x, y, z, M.PIER_POST) then return nil, "protected" end
		end
		return true
	end
	for n = 0, tip do
		if n % M.PIER_POST_SPACING == 0 or n == tip then
			for _, t in ipairs({dlo, dhi}) do
				local x, z = at(n, t)
				local ok, why = post(x, z)
				if not ok then return nil, why end
			end
		end
	end
	local wall = {x = -dir.x, z = -dir.z}
	if ladder then
		local tx, tz = at(tip, mid)
		local ok, why = post(tx, tz)
		if not ok then return nil, why end
		local lx, lz = at(tip + 1, mid)
		for y = landing_y + 1, ground do
			if not put(lx, y, lz, M.PIER_LADDER, wallmounted(wall.x, wall.z)) then return nil, "protected" end
		end
		for m = 1, 2 do
			for t = mid, mid + 1 do
				local x, z = at(tip + m, t)
				if not put(x, landing_y, z, M.PIER_LANDING) then return nil, "protected" end
			end
		end
	end

	-- Light on the outer tip corner, standing on the deck.
	local lx, lz = at(tip, dhi)
	if not put(lx, ground + 1, lz, M.PIER_LIGHT, 1) then return nil, "protected" end

	local bx, bz = at(tip + 1, mid - half)
	local cols = {}
	for t = dlo, dhi do
		local x, z = at(0, t)
		cols[#cols + 1] = {x = x, z = z, direction = {x = dir.x, z = dir.z}}
	end
	return {changes = changes, boat = {x = bx, y = water_y, z = bz}, columns = cols,
		footprint_length = tip + 3}
end

-- Plan a stone pier (#595) for a main exit whose approach met water. Full-width
-- cobblestone steps lead straight down from the gate, one block per row but
-- never below the natural ground, to a deck one block above the water; the
-- level deck runs on from there, centred on the road columns plus one edge
-- column each side, with a wider head at its end. It is solid masonry down to
-- the bed (at most STONE_PIER_FILL_DEPTH below the deck). Polished stone
-- marks every deck cell with a neighbour (side or corner) outside the deck,
-- and the full blocks beside the steps; bollards with lanterns stand on the
-- head's outer corners and in pairs along the edges.
-- The steps and any shore before the deck take at most STONE_PIER_APPROACH_MAX
-- rows, and the level part is always longer than them (see the constants).
-- The level part needs source water at the surface under all of it, beside
-- the head and past the end. Nothing is planned partially: a protected,
-- unknown or obstructing node fails the whole pier.
-- Returns {changes, columns, footprint_length, ...} like M.pier (no boat;
-- `columns` are as wide as the head, for the footprint) or nil, reason.
function M.stone_pier(columns, ground, region, node_info, protected)
	local base, dir = columns[1], columns[1].direction
	local along = dir.x ~= 0
	local function at(n, t)
		if along then return base.x + dir.x * n, t end
		return t, base.z + dir.z * n
	end
	local lo, hi = math.huge, -math.huge
	for _, c in ipairs(columns) do
		local t = along and c.z or c.x
		lo, hi = math.min(lo, t), math.max(hi, t)
	end
	local mid = math.floor((lo + hi) / 2)
	local deck_lo, deck_hi = lo - M.STONE_PIER_EDGE_COLUMNS, hi + M.STONE_PIER_EDGE_COLUMNS
	local head_lo, head_hi = deck_lo - M.STONE_PIER_HEAD_EXTRA, deck_hi + M.STONE_PIER_HEAD_EXTRA
	local side_lo, side_hi = head_lo - M.STONE_PIER_SIDE, head_hi + M.STONE_PIER_SIDE
	local max_rows = M.STONE_PIER_APPROACH_MAX
	local function look(x, y, z)
		local name = region.get(x, y, z)
		if name == nil or name == "ignore" then return nil end
		return name, classify(node_info, name)
	end
	-- What the column holds below the gate: "terrain" or "water" (source) at
	-- the y of its first non-air node, "none" over a chasm, or "other".
	local function scan(x, z)
		for y = ground + 3, ground - max_rows - 1, -1 do
			local name, k = look(x, y, z)
			if not name then return nil, "unknown" end
			if k == "terrain" then return "terrain", y end
			if k == "liquid" then return name == M.PIER_WATER and "water" or "other", y end
			if k ~= "air" then return "other", y end
		end
		return "none"
	end

	-- The first row whose centre is water gives the water level.
	local water_row, water_y
	for n = 0, max_rows do
		local x, z = at(n, mid)
		local kind, y = scan(x, z)
		if not kind then return nil, y end
		if kind == "other" then return nil, "pier blocked" end
		if kind == "water" then water_row, water_y = n, y; break end
	end
	if not water_row then return nil, "no water within " .. max_rows .. " rows" end
	local deck_y = water_y + 1
	if deck_y > ground or ground - deck_y > max_rows then return nil, "steps too long" end

	-- Height of the steps' row n: one lower than the row before, but never
	-- below the natural ground or the deck. Rising ground fails the pier.
	local heights, failed = {}, nil
	local function row_y(n)
		if heights[n] then return heights[n] end
		local ground_top = -math.huge
		for t = deck_lo, deck_hi do
			local x, z = at(n, t)
			local kind, y = scan(x, z)
			if not kind then failed = y; return nil end
			if kind == "other" then failed = "pier blocked"; return nil end
			if kind == "terrain" then ground_top = math.max(ground_top, y) end
		end
		-- The first row is at gate height; the gate's road is the row before.
		local before = n == 0 and ground or row_y(n - 1)
		if not before then return nil end
		if ground_top > before then failed = "ground rises"; return nil end
		heights[n] = n == 0 and ground or math.max(before - 1, ground_top, deck_y)
		return heights[n]
	end
	local steps_end
	for n = 0, max_rows do
		local y = row_y(n)
		if not y then return nil, failed end
		if y == deck_y then steps_end = n; break end
	end
	if not steps_end then return nil, "steps too long" end

	-- The level part starts after the steps and the shore; its water must be
	-- open under it, beside its head and past its end.
	local row_water = {}
	local function water_row_ok(n)
		if row_water[n] == nil then
			row_water[n] = true
			for t = side_lo, side_hi do
				local x, z = at(n, t)
				if look(x, water_y, z) ~= M.PIER_WATER then row_water[n] = false; break end
			end
		end
		return row_water[n]
	end
	local approach, length
	for start = math.max(steps_end, water_row), max_rows do
		local longest = math.max(M.STONE_PIER_LENGTH, start + M.STONE_PIER_LONGER)
		local shortest = math.max(M.STONE_PIER_MIN_LENGTH, start + M.STONE_PIER_LONGER_MIN)
		for len = longest, shortest, -M.STONE_PIER_SHORTEN do
			local open = true
			for n = start, start + len - 1 + M.STONE_PIER_BEYOND do
				if not water_row_ok(n) then open = false; break end
			end
			if open then approach, length = start, len; break end
		end
		if approach then break end
	end
	if not approach then return nil, "no open water for a stone pier" end

	local changes, index = {}, {}
	local function put(x, y, z, name, param2)
		if protected({x = x, y = y, z = z}) then return false end
		local key = x .. ":" .. y .. ":" .. z
		local have = region.get(x, y, z)
		local change = {x = x, y = y, z = z, name = name, param2 = param2 or 0,
			clear_metadata = have ~= "air" and have ~= "ignore" or nil}
		if index[key] then changes[index[key]] = change
		else changes[#changes + 1] = change; index[key] = #changes end
		return true
	end
	-- Every row before the level part must have a valid height before anything
	-- is planned (shore rows past the steps are first read here).
	for n = 0, approach - 1 do
		if not row_y(n) then return nil, failed end
	end
	local last = approach + length - 1
	local head_first = last - M.STONE_PIER_HEAD_ROWS + 1
	local function span(n)
		if n >= head_first then return head_lo, head_hi end
		return deck_lo, deck_hi
	end
	-- Inside the deck: the gate's row counts as inside so the road meets the
	-- deck without a polished seam.
	local function inside(n, t)
		if n == -1 then return t >= deck_lo and t <= deck_hi end
		if n < 0 or n > last then return false end
		local a, b = span(n)
		return t >= a and t <= b
	end
	local function polished(n, t)
		for dn = -1, 1 do
			for dt = -1, 1 do
				if not inside(n + dn, t + dt) then return true end
			end
		end
		return false
	end

	for n = 0, last do
		local a, b = span(n)
		local y = n < approach and row_y(n) or deck_y  -- row_y is known valid here
		local stepped = y > deck_y
		for t = a, b do
			local x, z = at(n, t)
			local name, param2, fill = M.STONE_PIER_DECK, 0, M.STONE_PIER_DECK
			local edge = t == deck_lo or t == deck_hi
			if stepped then
				fill = M.RAMP_FULL
				if edge then name = M.STONE_PIER_EDGE
				elseif n > 0 and y == row_y(n - 1) then name = M.RAMP_SLAB
				else name, param2 = M.RAMP_STAIR, stair_param2(dir, true) end
			elseif polished(n, t) then name = M.STONE_PIER_EDGE end
			-- The cell itself may be terrain (cut) but not anything else.
			local have, k = look(x, y, z)
			if not have then return nil, "unknown" end
			if k ~= "air" and k ~= "terrain" then return nil, "pier blocked" end
			if not put(x, y, z, name, param2) then return nil, "protected" end
			for yy = y + 1, y + 3 do
				local over, kind = look(x, yy, z)
				if not over then return nil, "unknown" end
				if kind == "liquid" or kind == "other" then return nil, "pier blocked" end
				if over ~= "air" and not put(x, yy, z, "air") then return nil, "protected" end
			end
			for yy = y - 1, deck_y - M.STONE_PIER_FILL_DEPTH, -1 do
				local under, kind = look(x, yy, z)
				if not under then return nil, "unknown" end
				if kind == "terrain" or kind == "other" then break end
				if not put(x, yy, z, fill) then return nil, "protected" end
			end
		end
	end

	-- Bollards: a polished block with a lantern on it, standing on the deck.
	local function bollard(n, t)
		local x, z = at(n, t)
		if not put(x, deck_y + 1, z, M.STONE_PIER_EDGE) then return nil, "protected" end
		if not put(x, deck_y + 2, z, M.STONE_PIER_LANTERN, M.STONE_PIER_LANTERN_PARAM2) then return nil, "protected" end
		return true
	end
	local posts = {}
	for _, n in ipairs({head_first, last}) do
		posts[#posts + 1] = {n, head_lo}; posts[#posts + 1] = {n, head_hi}
	end
	local n = approach + M.STONE_PIER_BOLLARD_FIRST
	while n < head_first - 1 do
		posts[#posts + 1] = {n, deck_lo}; posts[#posts + 1] = {n, deck_hi}
		n = n + M.STONE_PIER_BOLLARD_SPACING
	end
	for _, p in ipairs(posts) do
		local ok, why = bollard(p[1], p[2])
		if not ok then return nil, why end
	end

	local cols = {}
	for t = head_lo, head_hi do
		local x, z = at(0, t)
		cols[#cols + 1] = {x = x, z = z, direction = {x = dir.x, z = dir.z}}
	end
	return {changes = changes, columns = cols, footprint_length = last + 1, stone = true,
		deck_y = deck_y, approach_rows = approach, length = length}
end

local directions = {{x = 1, z = 0}, {x = -1, z = 0}, {x = 0, z = 1}, {x = 0, z = -1}}
local function key(x, z) return x .. ":" .. z end
local function inside(rects, x, z)
	for _, r in ipairs(rects) do
		if x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 then return true end
	end
	return false
end

-- The street that a boundary edge at (x,z) facing d opens onto, or nil. A
-- crossing follows the road's long axis, not its side, except for a Roman exit
-- street, which can be a single node long (#558) and runs along its arm.
function M.street_at(plan, x, z, d)
	for _, s in ipairs(plan.streets) do
		local r = s.rect
		if x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 then
			if s.exit and s.arm then
				if (s.arm == "east" or s.arm == "west") == (d.x ~= 0) then return s end
			elseif d.x ~= 0 and r.x2 - r.x1 >= r.z2 - r.z1
					or d.z ~= 0 and r.z2 - r.z1 >= r.x2 - r.x1 then return s end
		end
	end
end

-- Road exits of a town boundary: each exposed edge with a street along its
-- long axis gives an opening on the first column outside the town. Returns the
-- openings sorted by position; empty when the plan has no boundary or streets.
function M.exits(plan)
	if not plan.boundary or not plan.streets then return {} end
	local rects, openings = plan.boundary.rects, {}
	for _, r in ipairs(rects) do
		for x = r.x1, r.x2 do
			for z = r.z1, r.z2 do
				for _, d in ipairs(directions) do
					local ox, oz = x + d.x, z + d.z
					local s = not inside(rects, ox, oz) and M.street_at(plan, x, z, d)
					if s then
						openings[key(ox, oz)] = {x = ox, z = oz, direction = d, street = s.id, kind = s.kind,
							material = s.material,
							street_rect = {x1 = s.rect.x1, z1 = s.rect.z1,
								x2 = s.rect.x2, z2 = s.rect.z2}}
					end
				end
			end
		end
	end
	local list = {}
	for _, o in pairs(openings) do list[#list + 1] = o end
	table.sort(list, function(a, b) return a.x == b.x and a.z < b.z or a.x < b.x end)
	return list
end

return M
