-- Roman wall features (#549): the listed placements of gates, posterns, corner
-- towers and inline towers around a walled Roman plan, on flat ground. Sizes,
-- passages and insets come from the catalog, so these checks derive what they
-- need from the entries and survive a re-export of an asset.
local eq = ...
local catalog = dofile("src/catalog.lua")
local planner = dofile("src/roman_planner.lua")
local walls = dofile("src/medieval_walls.lua")
local features = dofile("src/medieval_wall_features.lua")
local roman = dofile("src/roman_wall_features.lua")
local profile = dofile("src/roman_wall_profile.lua")

local G = 10
local BASE = walls.STYLES.roman.inner_offset -- distance of the inner wall row (3)
local SEED = 5
local function vk(x, y, z) return x .. ":" .. y .. ":" .. z end
local function node_info(name)
	if name == "air" then return {walkable = false} end
	return {walkable = true}
end
local function flat(_, y) return y <= G and "mcl_core:stone" or "air" end
local function never() return false end
local function overlap(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end
local function rect_of(c) return {x1 = c.min.x, z1 = c.min.z, x2 = c.max.x, z2 = c.max.z} end

local plan = assert(planner.plan({x = 0, z = 0}, SEED, nil, 9, true))
local R = plan.boundary.rects[1]
local wall = walls.plan(plan)
local function candidates(p, w, entries)
	return roman.candidates(p or plan, w or wall, G, entries or catalog.entries, walls)
end
local list = candidates()

-- What is placed, by kind.
local by_asset, towers = {}, {}
for _, c in ipairs(list) do
	by_asset[c.asset] = (by_asset[c.asset] or 0) + 1
	if c.asset == "roman_wall_tower" then towers[#towers + 1] = c end
end
eq(by_asset.roman_wall_gatehouse_double, 2, "double gatehouses on both cardo ends")
eq(by_asset.roman_wall_gatehouse, 2, "single gatehouses on both decumanus ends")
eq(by_asset.roman_wall_postern, 9, "posterns at the nine ring-street exits")
eq(by_asset.roman_wall_corner, 4, "four corner towers")
eq(#towers >= 4 and #towers <= 12, true, "inline towers every 30 to 40 blocks (" .. #towers .. ")")
eq(#list, 2 + 2 + 9 + 4 + #towers, "nothing else is listed")
-- #580: wider side-street roads change no gate or postern, including the posterns
-- on the 5-wide ring streets.
do
	local pinned = {}
	for _, c in ipairs(list) do
		if c.asset:find("gatehouse", 1, true) or c.asset == "roman_wall_postern" then
			pinned[#pinned + 1] = c.asset .. "@" .. c.min.x .. "," .. c.min.z
		end
	end
	table.sort(pinned)
	eq(table.concat(pinned, " "), "roman_wall_gatehouse@-97,-8 roman_wall_gatehouse@82,-8 roman_wall_gatehouse_double@-10,-95 roman_wall_gatehouse_double@-10,80 roman_wall_postern@-44,82 roman_wall_postern@-94,-81 roman_wall_postern@-94,33 roman_wall_postern@-94,65 roman_wall_postern@34,-92 roman_wall_postern@84,-51 roman_wall_postern@84,-82 roman_wall_postern@84,30 roman_wall_postern@84,62", "gates and posterns of the walled plan are pinned")
end

-- The same candidates for a translated plan (the layout is data around the centre).
do
	local moved = assert(planner.plan({x = 1000, z = -500}, SEED, nil, 9, true))
	local mw = walls.plan(moved)
	local ml = candidates(moved, mw)
	eq(#ml, #list, "a translated plan lists the same features")
	for i, c in ipairs(list) do
		eq(ml[i].min.x - 1000, c.min.x, "translated feature " .. i .. " x")
		eq(ml[i].min.z + 500, c.min.z, "translated feature " .. i .. " z")
		eq(ml[i].rotation, c.rotation, "translated feature " .. i .. " rotation")
	end
end

-- Unwalled plans and missing assets list nothing / leave features out.
do
	local open = assert(planner.plan({x = 0, z = 0}, SEED, nil, 9, false))
	eq(#roman.candidates(open, wall, G, catalog.entries, walls), 0, "an unwalled plan lists no features")
	local entries = {}
	for k, v in pairs(catalog.entries) do entries[k] = v end
	entries.roman_wall_tower = nil
	local notes = {}
	local fewer = roman.candidates(plan, wall, G, entries, walls, function(m) notes[#notes + 1] = m end)
	eq(#fewer, #list - #towers, "a missing tower asset leaves out the inline towers only")
	local unavailable = 0
	for _, m in ipairs(notes) do if m:find("no inline towers", 1, true) then unavailable = unavailable + 1 end end
	eq(unavailable, 1, "the missing tower asset is reported once")
end

-- Orientation, read from the catalog: the passage and the wall rows of every
-- gate and postern land on the exit and on distances 3..5 of the boundary.
local function exit_columns(street_id, d)
	local lo, hi
	for _, o in ipairs(wall.openings) do
		if o.street == street_id then
			local s = d.x ~= 0 and o.z or o.x
			lo, hi = math.min(lo or s, s), math.max(hi or s, s)
		end
	end
	return lo, hi
end
local function edge_distance(c, x, z)
	local d = c.direction
	local e = d.x > 0 and R.x2 or d.x < 0 and -R.x1 or d.z > 0 and R.z2 or -R.z1
	return (x * d.x + z * d.z) - e
end
for _, c in ipairs(list) do
	local entry = catalog.entries[c.asset]
	local w = entry.wall
	local size = entry.size
	local rotated_x = (c.rotation == 90 or c.rotation == 270) and size.z or size.x
	local rotated_z = (c.rotation == 90 or c.rotation == 270) and size.x or size.z
	eq(c.max.x - c.min.x + 1, rotated_x, c.asset .. " footprint width follows the catalog size")
	eq(c.max.z - c.min.z + 1, rotated_z, c.asset .. " footprint depth follows the catalog size")
	eq(c.max.y - c.min.y + 1, size.y, c.asset .. " footprint height follows the catalog size")
	eq(c.min.y, G - (entry.ground_offset or 0), c.asset .. " ground is the finished ground level")
	if w.axis then
		-- File-local (run, across) of a cell, rotated into the world.
		local function world(run, across)
			local lx, lz = across, run
			if w.axis == "z" then lx, lz = run, across end
			local x, z = lx, lz
			if c.rotation == 90 then x, z = lz, size.x - 1 - lx
			elseif c.rotation == 180 then x, z = size.x - 1 - lx, size.z - 1 - lz
			elseif c.rotation == 270 then x, z = size.z - 1 - lz, lx end
			return c.min.x + x, c.min.z + z
		end
		for _, row in ipairs({{w.inner, BASE}, {w.middle, BASE + 1}, {w.outer, BASE + 2}}) do
			local x, z = world(0, row[1])
			eq(edge_distance(c, x, z), row[2], c.asset .. " wall row " .. row[1] .. " sits at distance " .. row[2])
		end
		if c.street then
			local lo, hi = exit_columns(c.street, c.direction)
			local pmin, pmax
			for _, p in ipairs(w.passages) do
				pmin, pmax = math.min(pmin or p.min, p.min), math.max(pmax or p.max, p.max)
			end
			local ax, az = world(pmin, w.middle)
			local bx, bz = world(pmax, w.middle)
			local a, b = c.direction.x ~= 0 and az or ax, c.direction.x ~= 0 and bz or bx
			local plo, phi = math.min(a, b), math.max(a, b)
			eq(plo >= lo and phi <= hi, true, c.asset .. " passages stay inside the street exit")
			-- Centred as well as the parity allows.
			eq(math.abs((plo + phi) - (lo + hi)) <= 1, true, c.asset .. " passages are centred on the street")
			eq(c.min[c.direction.x ~= 0 and "z" or "x"] <= lo and c.max[c.direction.x ~= 0 and "z" or "x"] >= hi,
				true, c.asset .. " footprint spans the whole exit")
		end
		eq(c.inset.cw, w.inset.cw, c.asset .. " passes the clockwise inset through")
		eq(c.inset.ccw, w.inset.ccw, c.asset .. " passes the counter-clockwise inset through")
	end
end

-- Every exit is covered by one gate or postern, so the wall inspector leaves
-- none to grade (checked after selection, once masks_of exists).
-- Placement flags the wall inspector reads.
for _, c in ipairs(list) do
	local postern = c.asset == "roman_wall_postern"
	eq(c.postern == true, postern, c.asset .. " postern flag")
	eq(c.tower == true, not postern, c.asset .. " tower flag")
	eq((c.corner ~= nil), c.asset == "roman_wall_corner", c.asset .. " corner attachment")
	eq((c.direction ~= nil), c.asset ~= "roman_wall_corner", c.asset .. " side normal")
end

-- Selection on flat ground: nothing overlaps, every feature is accepted and
-- every inspection (foundation, obstruction) passes.
-- Landmarks and the forum stand in for the buildings of a real town.
local structures = {}
for name, site in pairs(plan.sites) do structures[#structures + 1] = {name = name, rect = site.rect} end
-- The wall inspector sees the footprints, plus the exits a postern covers.
local footprints = {}
local function masks_of(list_)
	local out = {}
	for _, c in ipairs(list_) do
		out[#out + 1] = features.footprint(c)
		for _, r in ipairs(c.mask_rects or {}) do out[#out + 1] = r end
	end
	return out
end
local selected, _, rejected = features.select(list, structures, plan.streets, never)
eq(#rejected, 0, "no listed feature is rejected on open ground")
eq(#selected, #list, "every listed feature is selected")
footprints = masks_of(selected)
do
	local remaining = features.remaining_wall(wall, footprints)
	eq(#remaining.openings, 0, "every exit is covered by a placed gate or postern")
	eq(#wall.openings, 60, "the walled plan has thirteen exits (60 columns)")
end
local region = {get = flat}
for _, c in ipairs(selected) do
	local ok, detail = features.inspect(c, region, node_info, never, walls.natural)
	eq(ok, true, ("%s at (%d,%d) inspects on flat ground: %s"):format(c.asset, c.min.x, c.min.z, tostring(detail)))
end

-- With the wall rows at distances 3..5 no footprint reaches the town's edge
-- rows (a corner tower starts at distance 2, #561), so nothing overlaps a
-- block, a site or (apart from its own exit street) a street.
for _, c in ipairs(list) do
	for _, b in ipairs(plan.blocks) do
		eq(overlap(rect_of(c), b.rect), false, c.asset .. " at (" .. c.min.x .. "," .. c.min.z .. ") clear of block " .. b.name)
	end
	for _, st in ipairs(plan.streets) do
		if st.id ~= c.street then
			eq(overlap(rect_of(c), st.rect), false, c.asset .. " at (" .. c.min.x .. "," .. c.min.z .. ") clear of street " .. st.name)
		end
	end
	eq(overlap(rect_of(c), R), false, c.asset .. " at (" .. c.min.x .. "," .. c.min.z .. ") stays outside the town")
end

-- The strip before a postern door is paved across the passage.
for _, c in ipairs(list) do
	if c.postern then
		eq(#c.strip, 2 * (BASE - 1), "postern strip: passage width times strip depth")
		for _, p in ipairs(c.strip) do
			local d = edge_distance(c, p.x, p.z)
			eq(d >= 1 and d <= BASE - 1, true, "strip cell lies between the street end and the postern")
			eq(p.material, "mcl_core:gravel", "strip uses the street material")
		end
		local changes = roman.strip_changes(c, G, {get = flat}, node_info, never)
		local paved = 0
		for _, ch in ipairs(changes) do if ch.y == G and ch.name == "mcl_core:gravel" then paved = paved + 1 end end
		eq(paved, #c.strip, "every strip cell is paved at ground level")
	elseif c.tower then
		eq(c.strip == nil or #c.strip == 0, true, "gates and towers need no strip")
	end
end

-- Stairwells: k = 1 .. 9 beyond the body wall, across the three wall rows,
-- on the clockwise side. Nothing else may stand in one.
local function cw_run(c)
	if c.corner then
		local d = c.corner.direction
		return d.x == d.z and {x = d.x, z = 0} or {x = 0, z = d.z}
	end
	return c.direction
end
local function stairwell(c)
	local m = cw_run(c)
	local t = {x = m.z, z = -m.x}
	local e = math.max(c.min.x * t.x + c.min.z * t.z, c.max.x * t.x + c.min.z * t.z,
		c.min.x * t.x + c.max.z * t.z, c.max.x * t.x + c.max.z * t.z)
	local b = e - c.inset.cw
	local edge = m.x > 0 and R.x2 or m.x < 0 and -R.x1 or m.z > 0 and R.z2 or -R.z1
	local cells = {}
	for k = 1, profile.STAIRWELL_LENGTH do
		for dist = BASE, BASE + 2 do
			local s = b + k
			local x = m.x * (edge + dist) + t.x * s
			local z = m.z * (edge + dist) + t.z * s
			cells[#cells + 1] = {x = x, z = z}
		end
	end
	return cells, m
end
local wall_cell = {}
for _, cell in ipairs(wall.cells) do wall_cell[cell.x .. ":" .. cell.z] = cell end
-- Does a feature's stairwell run into another feature (or the column a gate
-- or postern reserves beside itself)?
local function stairwell_clashes(c, list_)
	for _, p in ipairs((stairwell(c))) do
		local cell = {x1 = p.x, z1 = p.z, x2 = p.x, z2 = p.z}
		for _, other in ipairs(list_) do
			if other ~= c and (overlap(cell, rect_of(other))
					or (other.reserve_rect ~= nil and overlap(cell, other.reserve_rect))) then
				return true
			end
		end
	end
	return false
end
local tower_count, stairless = 0, {}
for i, c in ipairs(list) do
	if c.tower and c.stairless then
		-- #558: a stairwell with no room is left out, and only then.
		stairless[#stairless + 1] = c
		eq(stairwell_clashes(c, list), true, ("%s at (%d,%d) is stairless only because its stairwell would clash"):format(
			c.asset, c.min.x, c.min.z))
	elseif c.tower then
		tower_count = tower_count + 1
		eq(stairwell_clashes(c, list), false, ("%s at (%d,%d) keeps a stairwell clear of every feature"):format(
			c.asset, c.min.x, c.min.z))
		local cells, m = stairwell(c)
		for _, p in ipairs(cells) do
			for j, other in ipairs(list) do
				local cell = {x1 = p.x, z1 = p.z, x2 = p.x, z2 = p.z}
				local inside = overlap(cell, rect_of(other))
					or (other.reserve_rect ~= nil and overlap(cell, other.reserve_rect))
				-- Its own footprint holds the first stations (the inset rows).
				if j ~= i then
					eq(inside, false, ("%s at (%d,%d): stairwell cell (%d,%d) is clear of %s at (%d,%d)"):format(
						c.asset, c.min.x, c.min.z, p.x, p.z, other.asset, other.min.x, other.min.z))
				end
			end
			-- Beyond the footprint the stairwell runs along planned straight wall.
			if not overlap({x1 = p.x, z1 = p.z, x2 = p.x, z2 = p.z}, rect_of(c)) then
				local cell = wall_cell[p.x .. ":" .. p.z]
				eq(cell ~= nil and not cell.corner and cell.direction.x == m.x and cell.direction.z == m.z, true,
					("%s at (%d,%d): stairwell cell (%d,%d) is straight wall"):format(c.asset, c.min.x, c.min.z, p.x, p.z))
			end
		end
	end
end
eq(tower_count, #list - by_asset.roman_wall_postern - #stairless, "every other tower, gate and corner has a stairwell to check")
-- Only corner towers lose their stairwell, and the wall walk stays reachable:
-- the next tower along the wall has its own, and a gallery runs between.
eq(#stairless > 0, true, "the new postern positions leave some corner stairwell out")
for _, c in ipairs(stairless) do
	eq(c.corner ~= nil, true, "only a corner tower is left stairless")
end

-- Full pass through the wall inspector: every stairwell is actually built
-- (the stairs at the last station on the middle row), every gate and postern keeps its
-- passage, and nothing is omitted on flat ground.
do
	local remaining = features.remaining_wall(wall, footprints)
	remaining.placed_features = selected
	local changes, omissions = walls.inspect(remaining, G, region, node_info, never)
	eq(#omissions, 0, "flat ground builds the whole Roman wall around the features")
	local grid = {}
	for _, ch in ipairs(changes) do grid[vk(ch.x, ch.y, ch.z)] = ch end
	for _, c in ipairs(selected) do
		if c.tower and c.stairless then
			-- No stairs anywhere in the skipped stairwell, and the gallery its
			-- doorway opens onto (k = 1, middle row) is open, not solid wall.
			local cells = stairwell(c)
			for _, p in ipairs(cells) do
				for y = G + 1, G + 9 do
					local node = grid[vk(p.x, y, p.z)]
					eq(node == nil or node.name ~= profile.STAIR, true,
						("%s at (%d,%d): no stair at (%d,%d,%d) in a skipped stairwell"):format(c.asset, c.min.x, c.min.z, p.x, y, p.z))
				end
			end
			eq(grid[vk(cells[2].x, G + 5, cells[2].z)], nil, "a stairless corner's gallery stays open")
		elseif c.tower then
			local cells, m = stairwell(c)
			local last = cells[#cells - 1] -- last station, middle row
			local node = grid[vk(last.x, G + 4, last.z)]
			eq(node and node.name, profile.STAIR, ("%s at (%d,%d): the stairwell is built"):format(c.asset, c.min.x, c.min.z))
		end
	end
	-- Gallery over a postern is rewritten, not left to the template.
	for _, c in ipairs(selected) do
		if c.postern then
			local mx = c.direction.x ~= 0 and (c.direction.x > 0 and R.x2 + BASE + 1 or R.x1 - BASE - 1) or nil
			local mz = c.direction.z ~= 0 and (c.direction.z > 0 and R.z2 + BASE + 1 or R.z1 - BASE - 1) or nil
			local x = mx or math.floor((c.min.x + c.max.x) / 2)
			local z = mz or math.floor((c.min.z + c.max.z) / 2)
			eq(grid[vk(x, G + 7, z)] ~= nil, true, "the cap runs over the postern")
		end
	end
end

-- Corner towers (#561): the footprint follows the asset's `wall.middle`, so the
-- wall's middle row (the corridor) meets the authored openings on both sides of
-- all four corners. Walk the built nodes: the template is placed first and the
-- wall's changes (doorways included) are applied over it.
do
	local read_mts = dofile("tests/mts_reader.lua")
	local entry = catalog.entries.roman_wall_corner
	local template = read_mts("schematics/templates/" .. entry.path:match("[^/]+$"))
	local mid = BASE + 1
	local size = entry.size.x
	local remaining = features.remaining_wall(wall, footprints)
	remaining.placed_features = selected
	local changes = walls.inspect(remaining, G, region, node_info, never)
	local grid = {}
	for _, ch in ipairs(changes) do grid[vk(ch.x, ch.y, ch.z)] = ch.name end
	local function rotate_local(x, z, rotation)
		if rotation == 0 then return x, z end
		if rotation == 90 then return z, size - 1 - x end
		if rotation == 180 then return size - 1 - x, size - 1 - z end
		return size - 1 - z, x
	end
	-- Node at a world position: the wall's change, else the template in the
	-- tower's footprint, else the flat ground.
	local function node_at(c, x, y, z)
		local over = grid[vk(x, y, z)]
		if over then return over end
		if x >= c.min.x and x <= c.max.x and z >= c.min.z and z <= c.max.z then
			for fx = 0, size - 1 do
				for fz = 0, size - 1 do
					local rx, rz = rotate_local(fx, fz, c.rotation)
					if c.min.x + rx == x and c.min.z + rz == z then return (template.at(fx, y - c.min.y, fz)) end
				end
			end
		end
		return flat(nil, y)
	end
	local function free(c, x, y, z)
		local name = node_at(c, x, y, z)
		return name == "air" or name == profile.TORCH
	end
	-- Feet level reached stepping onto (x, z) from feet level y: level, one
	-- down, or one up (a jump); a floor under it and two free nodes.
	local function step(c, y, x, z)
		for _, ny in ipairs({y, y - 1, y + 1}) do
			if free(c, x, ny, z) and free(c, x, ny + 1, z) and not free(c, x, ny - 1, z) then return ny end
		end
	end
	local seen = {}
	for _, c in ipairs(selected) do
		if c.corner then
			local d = c.corner.direction
			local label = ("corner (%d,%d)"):format(d.x, d.z)
			seen[#seen + 1] = label
			-- The footprint stands wholly outside the town, at distances
			-- mid - middle .. mid - middle + size - 1 (either end) on both axes.
			local w = entry.wall
			for _, axis in ipairs({"x", "z"}) do
				local lo = d[axis] > 0 and c.min[axis] - R[axis .. "2"] or R[axis .. "1"] - c.max[axis]
				local hi = d[axis] > 0 and c.max[axis] - R[axis .. "2"] or R[axis .. "1"] - c.min[axis]
				eq(hi - lo + 1, size, label .. " footprint is the template's size on " .. axis)
				-- Which template axis is this world axis: the rotation tells.
				local tx = (rotate_local(1, 0, c.rotation) ~= rotate_local(0, 0, c.rotation)) and "x" or "z"
				local ta = axis == "x" and tx or (tx == "x" and "z" or "x")
				local sign = w.diagonal[ta]
				eq(math.min(mid + sign * (0 - w.middle[ta]), mid + sign * (size - 1 - w.middle[ta])), lo,
					label .. " nearest distance on " .. axis)
				eq(lo > 0, true, label .. " stands outside the town on " .. axis)
				eq(hi >= BASE + 2, true, label .. " covers the outer wall row on " .. axis)
			end
			-- Both walls: along the run the wall's middle row ends at the
			-- footprint, and the tower's face there is the authored opening.
			local cw = d.x == d.z and {x = d.x, z = 0} or {x = 0, z = d.z}
			for _, m in ipairs({{x = d.x, z = 0}, {x = 0, z = d.z}}) do
				-- The run approaches the tower along the other axis, toward d.
				local a = m.x ~= 0 and {x = 0, z = d.z} or {x = d.x, z = 0}
				local function cell(i, r)
					local x = m.x ~= 0 and (d.x > 0 and R.x2 + mid or R.x1 - mid) + r * m.x
						or (a.x > 0 and c.min.x - 1 or c.max.x + 1) + i * a.x
					local z = m.z ~= 0 and (d.z > 0 and R.z2 + mid or R.z1 - mid) + r * m.z
						or (a.z > 0 and c.min.z - 1 or c.max.z + 1) + i * a.z
					return x, z
				end
				local rlabel = label .. (m.x ~= 0 and " x wall" or " z wall")
				-- No gap in the wall beside the corridor: inner and outer rows
				-- are solid up to the cap right to the tower.
				for _, r in ipairs({-1, 1}) do
					for i = 0, 1 do
						local x, z = cell(i, r)
						for y = G + 1, G + 7 do
							eq(free(c, x, y, z), false, ("%s row %d is solid at i=%d g+%d"):format(rlabel, r, i, y - G))
						end
					end
				end
				-- The wall walk enters through the authored opening.
				local x0, z0 = cell(0, 0)
				eq(free(c, x0, G + 8, z0) and free(c, x0, G + 9, z0), true, rlabel .. " walk is open at the tower")
				local y = G + 8
				for i = 1, 3 do
					local x, z = cell(i, 0)
					y = step(c, y, x, z)
					eq(y, G + 8, ("%s walk reaches node %d into the tower"):format(rlabel, i))
					if not y then break end
				end
				-- The gallery ends in the doorway on the tower's face.
				local fx, fz = cell(1, 0)
				eq(free(c, fx, G + 5, fz) and free(c, fx, G + 6, fz), true, rlabel .. " gallery doorway is open")
				local gx, gz = cell(0, 0)
				eq(free(c, gx, G + 5, gz) and free(c, gx, G + 6, gz), true, rlabel .. " gallery is open up to the tower")
				-- The tower's middle floor is level with the gallery.
				local gy = G + 5
				for i = 0, 2 do
					local x, z = cell(i, 0)
					gy = step(c, gy, x, z)
					eq(gy, G + 5, ("%s gallery reaches node %d into the tower"):format(rlabel, i))
					if not gy then break end
				end
				-- Ground tunnel: only on the clockwise run of a corner with a stairwell.
				local tunnel = m.x == cw.x and m.z == cw.z and not c.stairless
				if m.x == cw.x and m.z == cw.z then
					eq(free(c, fx, G + 1, fz), tunnel, rlabel .. " ground doorway only with a stairwell")
				else
					-- The authored ground opening backs onto solid wall.
					eq(free(c, gx, G + 1, gz), false, rlabel .. " has solid wall behind the authored ground opening")
				end
				if tunnel then
					local ty = G + 1
					for i = 0, 3 do
						local x, z = cell(i, 0)
						ty = step(c, ty, x, z)
						eq(ty, G + 1, ("%s tunnel reaches node %d into the tower"):format(rlabel, i))
						if not ty then break end
					end
				end
			end
		end
	end
	eq(#seen, 4, "all four corner towers are walked")
end

-- Fallbacks. A gate that cannot be placed leaves its exit to the graded
-- opening; a tower that cannot be placed leaves plain wall and gallery.
do
	local gate
	local function free_of(list_, drop)
		local out = {}
		for _, c in ipairs(list_) do if c ~= drop then out[#out + 1] = c end end
		return out
	end
	for _, c in ipairs(selected) do
		if c.asset == "roman_wall_gatehouse" and c.direction.x == 1 then gate = c end
	end
	local without = free_of(selected, gate)
	local remaining = features.remaining_wall(wall, masks_of(without))
	remaining.placed_features = without
	remaining.road_openings = wall.openings
	local count = 0
	for _, o in ipairs(remaining.openings) do
		if o.x >= gate.min.x and o.x <= gate.max.x and o.z >= gate.min.z and o.z <= gate.max.z then count = count + 1 end
	end
	eq(count > 0, true, "an unplaced gate leaves its exit open")
	local changes, _, failures = walls.inspect_graded(remaining, G, region, node_info, never)
	eq(#failures, 0, "the exit is graded on flat ground")
	local ramp = 0
	for _, ch in ipairs(changes) do
		if ch.x > R.x2 and ch.z >= -2 and ch.z <= 1 and ch.name:find("cobble", 1, true) then ramp = ramp + 1 end
	end
	eq(ramp > 0, true, "an unplaced gate is replaced by a graded opening")

	-- #580: a bare 5-wide street opening gets a centred 3-wide road, and wall
	-- stands on its two flank columns.
	do
		local post
		for _, c in ipairs(selected) do
			local st
			for _, s_ in ipairs(plan.streets) do if s_.id == c.street then st = s_ end end
			local w5 = st and math.min(st.rect.x2 - st.rect.x1, st.rect.z2 - st.rect.z1) == 4
			if c.asset == "roman_wall_postern" and w5 and c.direction.x == 1 and not post then post = c end
		end
		eq(post ~= nil, true, "a postern leaves a 5-wide street")
		local without5 = free_of(selected, post)
		local rem = features.remaining_wall(wall, masks_of(without5))
		rem.placed_features = without5
		rem.road_openings = wall.openings
		eq(#rem.openings, 5, "the unplaced postern leaves its five opening columns")
		local lo, hi, ox = math.huge, -math.huge, rem.openings[1].x
		for _, o in ipairs(rem.openings) do lo, hi = math.min(lo, o.z), math.max(hi, o.z) end
		local changes5, _, failures5, _, graded5 = walls.inspect_graded(rem, G, region, node_info, never, true)
		eq(#failures5, 0, "the bare 5-wide opening is graded")
		eq(#graded5, 1, "one road leaves the bare opening")
		local gz = {}
		for _, c in ipairs(graded5[1].columns) do gz[#gz + 1] = c.z end
		table.sort(gz)
		eq(table.concat(gz, ","), (lo + 1) .. "," .. (lo + 2) .. "," .. (lo + 3), "the road is the 3 centre columns")
		local wall_rows = {}
		for _, ch in ipairs(changes5) do
			if ch.x > ox and ch.x <= ox + 6 and ch.y > G + 1 and ch.name ~= "air" then wall_rows[ch.z] = true end
		end
		eq(wall_rows[lo] and wall_rows[hi], true, "wall stands on both flank columns")
		eq(wall_rows[lo + 1] or wall_rows[lo + 2] or wall_rows[lo + 3], nil, "no wall across the road")
	end

	-- A tower left out: plain curtain and a continuous gallery through its site.
	local tower = towers[1]
	local rest = free_of(selected, tower)
	local rw = features.remaining_wall(wall, masks_of(rest))
	rw.placed_features = rest
	local ch2, om2 = walls.inspect(rw, G, region, node_info, never)
	eq(#om2, 0, "a missing tower leaves no omissions")
	local grid = {}
	for _, ch in ipairs(ch2) do grid[vk(ch.x, ch.y, ch.z)] = ch end
	local d = tower.direction
	local edge = d.x > 0 and R.x2 or d.x < 0 and -R.x1 or d.z > 0 and R.z2 or -R.z1
	for s = tower.min[d.x ~= 0 and "z" or "x"], tower.max[d.x ~= 0 and "z" or "x"] do
		local mx = d.x ~= 0 and d.x * (edge + BASE + 1) or s
		local mz = d.x ~= 0 and s or d.z * (edge + BASE + 1)
		local sx, sz = d.x ~= 0 and d.x * (edge + BASE + 2) or s, d.x ~= 0 and s or d.z * (edge + BASE + 2)
		eq(grid[vk(mx, G + 5, mz)], nil, "gallery stays open where the tower would stand")
		eq(grid[vk(sx, G + 7, sz)] ~= nil, true, "plain curtain stands where the tower would")
	end
end

-- Style rules the wiring depends on.
eq(walls.outer_reach("medieval"), 6, "medieval wall reach is the placement margin")
eq(walls.outer_reach("roman"), 10, "Roman wall reach is the outer row plus the apron")
eq(walls.selected(plan), true, "a walled Roman plan selects walls")
eq(walls.selected(plan, false), false, "walls=off removes them")

-- The double gatehouse with a two-node pier (20 long, passages 7..8 and 11..12)
-- fills the six-node cardo exactly, and nothing else needs to change.
do
	local entries = {}
	for k, v in pairs(catalog.entries) do entries[k] = v end
	local wide = {}
	for k, v in pairs(catalog.entries.roman_wall_gatehouse_double) do wide[k] = v end
	wide.size = {x = 20, y = wide.size.y, z = wide.size.z}
	wide.wall = {}
	for k, v in pairs(catalog.entries.roman_wall_gatehouse_double.wall) do wide.wall[k] = v end
	wide.wall.passages = {{min = 7, max = 8}, {min = 11, max = 12}}
	entries.roman_wall_gatehouse_double = wide
	local wl = roman.candidates(plan, wall, G, entries, walls)
	eq(#wl >= #list - 2, true, "the wider gate keeps the other features")
	for _, c in ipairs(wl) do
		if c.asset == "roman_wall_gatehouse_double" then
			eq(c.max.x - c.min.x + 1, 20, "the wide gate is 20 long")
			-- Passages 7..8 and 11..12 span 6 nodes: on the north gate (clockwise
			-- toward +x) index 7 is at x = min.x + 7 and index 12 at min.x + 12.
			if c.side == "north" then
				eq(c.min.x + 7, -3, "the wide gate's first passage starts at the cardo's west edge")
				eq(c.min.x + 12, 2, "and its last passage ends at the cardo's east edge")
				local covered = {}
				for _, a in ipairs(c.outside_approach) do covered[a.x] = true end
				for _, idx in ipairs({7, 8, 11, 12}) do
					eq(covered[c.min.x + idx], true, "the approach covers passage column " .. idx)
				end
			end
		end
	end
end

-- Every gate's and postern's approach covers its whole passage span.
for _, c in ipairs(list) do
	local w = catalog.entries[c.asset].wall
	if c.street and w.passages then
		local lo, hi
		for _, a in ipairs(c.outside_approach) do
			local s = c.direction.x ~= 0 and a.z or a.x
			lo, hi = math.min(lo or s, s), math.max(hi or s, s)
		end
		local f_lo = c.direction.x ~= 0 and c.min.z or c.min.x
		-- Run index to world is monotonic along the footprint; check both ends of the span.
		local first, last = w.passages[1].min, w.passages[#w.passages].max
		local ends = {first, last}
		for _, idx in ipairs(ends) do
			local pos_low, pos_high = f_lo + idx, (c.direction.x ~= 0 and c.max.z or c.max.x) - idx
			eq((pos_low >= lo and pos_low <= hi) or (pos_high >= lo and pos_high <= hi), true,
				c.asset .. " approach covers a passage end")
		end
	end
end

-- #494: every postern's stub is four wide and centred on its two door columns,
-- on all four sides, whichever column the street crossing sits on; the door's
-- own columns are kept as the fallback. Gates keep their widths.
do
	local sides = {}
	for _, seed in ipairs({3, 5, 8, 13}) do
		local p = assert(planner.plan({x = 0, z = 0}, seed, nil, 9, true))
		local w = walls.plan(p)
		for _, c in ipairs(roman.candidates(p, w, G, catalog.entries, walls)) do
			local d = c.outside_approach and c.outside_approach[1] and c.outside_approach[1].direction
			local function across(list)
				local out = {}
				for _, a in ipairs(list) do out[#out + 1] = d.x ~= 0 and a.z or a.x end
				table.sort(out)
				return out
			end
			if c.postern then
				sides[d.x .. ":" .. d.z] = true
				local wide, narrow = across(c.outside_approach), across(c.narrow_approach)
				eq(#wide, 4, "postern stub is four wide")
				eq(#narrow, 2, "postern fallback is the door's two columns")
				eq(wide[2], narrow[1], "the stub is centred on the door: first door column")
				eq(wide[3], narrow[2], "the stub is centred on the door: second door column")
				eq(wide[4] - wide[1], 3, "postern stub columns are contiguous")
			elseif c.asset == "roman_wall_gatehouse" then
				eq(#across(c.outside_approach), 4, "a single gatehouse keeps its four-wide road")
			elseif c.asset == "roman_wall_gatehouse_double" then
				eq(#across(c.outside_approach), 6, "a double gatehouse keeps its six-wide road")
			end
			if c.asset ~= "roman_wall_postern" then eq(c.narrow_approach, nil, "only posterns carry a fallback stub") end
			-- #585: a postern's stub, wide or narrow, starts level; gates do not.
			for _, list in ipairs({c.outside_approach, c.narrow_approach or {}}) do
				for _, a in ipairs(list) do
					eq(a.level_start, c.postern and true or nil, c.asset .. " stub level_start flag (#585)")
				end
			end
		end
	end
	local n = 0
	for _ in pairs(sides) do n = n + 1 end
	eq(n, 4, "posterns face all four sides")
end

-- #558: a gate or postern at every crossing of the walled plan, one per exit
-- of a street that leaves on two sides, and (over a range of seeds) no feature,
-- stairwell, building or site overlapping another.
do
	local roads = dofile("src/town_roads.lua")
	local full = dofile("src/planner.lua")
	local per_street = {}
	for _, c in ipairs(list) do
		if c.street then
			local key = c.street .. ":" .. c.direction.x .. "," .. c.direction.z
			eq(per_street[key], nil, "one gate or postern per street exit " .. key)
			per_street[key] = c
		end
	end
	local crossings = roads.crossings(roads.exits(plan))
	eq(#crossings, 13, "the walled plan has thirteen crossings")
	for _, columns in ipairs(crossings) do
		local e = columns[1]
		local street = roads.street_at(plan, e.x - e.direction.x, e.z - e.direction.z, e.direction)
		local c = street and per_street[street.id .. ":" .. e.direction.x .. "," .. e.direction.z]
		eq(c ~= nil, true, ("a gate or postern closes the crossing at (%d,%d)"):format(e.x, e.z))
	end
	local north_exits = 0
	for key in pairs(per_street) do
		local id = tonumber(key:match("^(%d+):"))
		for _, st in ipairs(plan.streets) do
			if st.id == id and (st.name == "ring_north" or st.name == "ring_north_outer") then north_exits = north_exits + 1 end
		end
	end
	eq(north_exits, 4, "ring_north and ring_north_outer each have a postern on both sides")

	for seed = 1, 12 do
		local p = assert(full.plan({x = 0, z = 0}, seed * 7919, {town_type = "roman", force_walls = true}))
		local w = walls.plan(p)
		local l = roman.candidates(p, w, G, catalog.entries, walls)
		local label = "seed " .. seed .. ": "
		local rects = {}
		for i, c in ipairs(l) do rects[i] = rect_of(c) end
		local function against(r, name)
			for i, c in ipairs(l) do
				eq(overlap(rects[i], r), false, label .. c.asset .. " at (" .. c.min.x .. "," .. c.min.z .. ") clear of " .. name)
			end
		end
		for i = 1, #l do
			for j = i + 1, #l do
				eq(overlap(rects[i], rects[j]), false, label .. "features " .. i .. " and " .. j .. " do not overlap")
			end
			if l[i].tower and not l[i].stairless then
				eq(stairwell_clashes(l[i], l), false, label .. "stairwell of feature " .. i .. " is clear")
			elseif l[i].stairless then
				eq(l[i].corner ~= nil and stairwell_clashes(l[i], l), true, label .. "only a clashing corner is stairless")
			end
		end
		against(p.boundary.rects[1], "the town rectangle")
		for _, b in ipairs(p.content.buildings) do against(b.rect, b.building_id) end
		for name, site in pairs(p.sites) do against(site.rect, name) end
		local rest = features.remaining_wall(w, masks_of(l))
		eq(#rest.openings, 0, label .. "every exit of the wall is covered")
	end
end

-- Every gate and postern of a walled Roman plan is published as an exit (#568):
-- after the centring in record_exit, each normalizes, and both double
-- gatehouses are among them, over several seeds.
do
	local exits = dofile("src/town_exits.lua")
	local generic = dofile("src/planner.lua")
	local cobble = "mcl_core:cobble"
	for _, seed in ipairs({3, 5, 8, 13}) do
		local p = assert(generic.plan({x = 0, z = 0}, seed, {town_type = "roman", force_walls = true}))
		local w = walls.plan(p)
		local label = "seed " .. seed .. ": "
		local doubles, total = 0, 0
		for _, c in ipairs(roman.candidates(p, w, G, catalog.entries, walls)) do
			if c.outside_approach and c.outside_approach[1] then
				total = total + 1
				local cols = exits.centred_columns(c.outside_approach, c.outside_approach[1].direction)
				local profile = {}
				for n = 1, 4 do profile[n] = {y = G + 1, name = cobble, param2 = 0} end
				local e, why = exits.normalize({source = "wall_gatehouse",
					direction = c.outside_approach[1].direction, columns = cols, length = 4, profile = profile})
				eq(e ~= nil, true, label .. c.asset .. " exit is accepted: " .. tostring(why))
				if c.asset == "roman_wall_gatehouse_double" then
					doubles = doubles + 1
					eq(e and #e.columns, 4, label .. "double gatehouse publishes four columns")
				end
			end
		end
		eq(doubles, 2, label .. "both double gatehouses are exits")
		eq(total > 0, true, label .. "the plan has gate and postern exits")
	end
end

-- #587: a real Roman postern candidate, cleared the way generate_command does
-- it: the whole wall first, then the placed feature. A trunk and leaves above
-- the roof, and on the wall columns either side of the postern, are cut up to
-- ground + 32 and no higher. The street-side strip and the road stub are only
-- reported.
do
	local function tree_info(name)
		if name == "mcl_core:tree" or name == "mcl_core:leaves" then return {walkable = true, tree = true} end
		if name == "air" then return {walkable = false} end
		return {walkable = true}
	end
	local function never() return false end
	local postern
	for _, c in ipairs(list) do
		if c.asset == "roman_wall_postern" and not postern then postern = c end
	end
	assert(postern, "the plan has a Roman postern")
	local top = postern.max.y
	-- Every footprint column, and the wall columns either side of it along the wall.
	local function columns(c)
		local roof, seams = {}, {}
		for x = c.min.x, c.max.x do for z = c.min.z, c.max.z do roof[#roof + 1] = {x, z} end end
		if c.direction.x ~= 0 then
			for x = c.min.x, c.max.x do seams[#seams + 1] = {x, c.min.z - 1}; seams[#seams + 1] = {x, c.max.z + 1} end
		else
			for z = c.min.z, c.max.z do seams[#seams + 1] = {c.min.x - 1, z}; seams[#seams + 1] = {c.max.x + 1, z} end
		end
		return roof, seams
	end
	-- Runs the clearing for `c` over trees placed by `place`; returns the survivors.
	local function clear(c, place)
		local nodes = {}
		place(nodes)
		local function get(x, y, z)
			local n = nodes[vk(x, y, z)]
			if n then return n end
			return y <= G and "mcl_core:stone" or "air"
		end
		local region = {get = get}
		local function apply(changes)
			for _, ch in ipairs(changes) do
				if ch.clearance then nodes[vk(ch.x, ch.y, ch.z)] = "air" end
			end
		end
		apply((walls.inspect(wall, G, region, tree_info, never)))
		local rem = features.remaining_wall(wall, {features.footprint(c)})
		rem.placed_features, rem.road_openings = {c}, wall.openings
		apply((walls.inspect(rem, G, region, tree_info, never)))
		return nodes
	end
	local function tree_column(nodes, x, z, from, to)
		for y = from, to do nodes[vk(x, y, z)] = "mcl_core:tree" end
	end
	local roof, seams = columns(postern)
	local cx, cz = roof[1][1], roof[1][2]
	local function place_roof(nodes)
		for _, r in ipairs(roof) do tree_column(nodes, r[1], r[2], top + 1, G + 33) end
		nodes[vk(postern.max.x, top + 2, postern.max.z)] = "mcl_core:leaves"
		for _, s in ipairs(seams) do tree_column(nodes, s[1], s[2], top + 1, G + 33) end
	end
	local after = clear(postern, place_roof)
	local roof_gap, seam_gap = 0, 0
	for y = top + 1, G + 32 do
		for _, r in ipairs(roof) do
			if after[vk(r[1], y, r[2])] == "mcl_core:tree" then roof_gap = roof_gap + 1 end
		end
		for _, s in ipairs(seams) do
			if after[vk(s[1], y, s[2])] == "mcl_core:tree" then seam_gap = seam_gap + 1 end
		end
	end
	eq(roof_gap, 0, "Roman postern: trunk above the roof is cleared to ground + 32")
	eq(seam_gap, 0, "Roman postern: trees on the wall columns beside it are cleared to ground + 32")
	eq(after[vk(cx, G + 33, cz)], "mcl_core:tree", "Roman postern: a tree above ground + 32 is kept")
	eq(after[vk(postern.max.x, top + 2, postern.max.z)], "air", "Roman postern: leaves above the roof are cleared")
	-- The street strip and the road stub: no canopy left in the clearance band or
	-- on the strip, the road slab stays, and a tree just past the band is kept.
	local function canopy_left(nodes, x, z)
		local left = 0
		for y = G + 1, G + 32 do if nodes[vk(x, y, z)] == "mcl_core:tree" then left = left + 1 end end
		return left
	end
	local band = walls.feature_clearance_positions(postern)
	local stub = postern.outside_approach[1]
	local slab = "mcl_stairs:slab_stonebrick"
	local d = postern.direction
	local past = {x = d.x > 0 and postern.max.x + walls.CLEARANCE + 1 or d.x < 0 and postern.min.x - walls.CLEARANCE - 1 or stub.x,
		z = d.z > 0 and postern.max.z + walls.CLEARANCE + 1 or d.z < 0 and postern.min.z - walls.CLEARANCE - 1 or stub.z}
	local canopy = clear(postern, function(nodes)
		for _, b in ipairs(band) do tree_column(nodes, b.x, b.z, G + 1, G + 33) end
		for _, sc in ipairs(postern.strip) do tree_column(nodes, sc.x, sc.z, G + 1, G + 33) end
		tree_column(nodes, past.x, past.z, G + 1, G + 33)
		nodes[vk(stub.x, G + 1, stub.z)] = slab
	end)
	local band_left = 0
	for _, b in ipairs(band) do band_left = band_left + canopy_left(canopy, b.x, b.z) end
	eq(band_left, 0, "Roman postern: no canopy is left in the clearance band, road stub included")
	local strip_left = 0
	for _, sc in ipairs(postern.strip) do strip_left = strip_left + canopy_left(canopy, sc.x, sc.z) end
	eq(strip_left, 0, "Roman postern: no canopy is left above the street strip")
	eq(canopy[vk(stub.x, G + 1, stub.z)], slab, "Roman postern: the road slab on the stub is unchanged")
	eq(canopy_left(canopy, past.x, past.z), 32, "Roman postern: a tree just past the band is kept")
end
