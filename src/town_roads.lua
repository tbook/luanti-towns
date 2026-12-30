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

-- Region needed to read and write a ramp or gate pier of the maximum length,
-- with the pier's open-water margin on both sides.
function M.approach_bounds(columns, ground)
	local r = M.approach_rect(columns, M.APPROACH_LENGTH)
	local s = M.PIER_SIDE
	return {min = {x = r.x1 - s, y = ground - M.DEPTH, z = r.z1 - s},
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
				and M.pier(columns, ground, region, node_info, protected)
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
		if step == 2 then y, name, p2 = level / 2, M.RAMP_STAIR, FACEDIR[dir.x .. ":" .. dir.z]
		elseif step == -2 then y, name, p2 = level / 2 + 1, M.RAMP_STAIR, FACEDIR[(0 - dir.x) .. ":" .. (0 - dir.z)]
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
