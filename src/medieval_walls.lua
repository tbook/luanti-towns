-- Pure geometry for the first phase of medieval walls. Coordinates are world
-- coordinates; the plan is independent of the town layout's random stream.
local M = {}
-- Same sibling loader as src/medieval_planner.lua.
local function sibling(name)
	local c = rawget(_G, "core")
	if c and c.get_modpath and c.get_current_modname then
		return dofile(c.get_modpath(c.get_current_modname()) .. "/src/" .. name)
	end
	local source = debug.getinfo(1, "S").source:sub(2)
	local root = source:match("^(.*)/src/medieval_walls.lua$") or "."
	return dofile(root .. "/src/" .. name)
end
-- Outside-road and ramp helpers moved to town_roads.lua (#357); the old names
-- stay here as aliases so existing callers are unchanged.
local roads = sibling("town_roads.lua")
-- Roman-only wall geometry (#547); pure functions over plain tables.
local roman = sibling("roman_wall_profile.lua")
-- Town ground fill and default surface, reused for the Roman strip (#567).
local TL = sibling("town_layout.lua")
M.DEPTH = roads.DEPTH
M.RAMP_FULL, M.RAMP_SLAB, M.RAMP_STAIR = roads.RAMP_FULL, roads.RAMP_SLAB, roads.RAMP_STAIR
M.RAMP_MAX, M.RAMP_MIN = roads.RAMP_MAX, roads.RAMP_MIN
M.natural = roads.natural
M.approach = roads.approach
M.approach_rect = roads.approach_rect
M.approach_bounds = roads.approach_bounds
M.bare_crossings = roads.crossings
M.grade_openings = roads.grade
M.pier = roads.pier
M.stone_pier = roads.stone_pier
M.is_main_exit = roads.is_main_exit

function M.clear_metadata(core, changes)
	local cleaned = {}
	for _, change in ipairs(changes) do
		if change.clearance or change.clear_metadata then
			local k = change.x .. ":" .. change.y .. ":" .. change.z
			if not cleaned[k] then
				cleaned[k] = true
				local pos = {x = change.x, y = change.y, z = change.z}
				if type(core.get_meta) == "function" then
					local meta = core.get_meta(pos)
					if meta and type(meta.from_table) == "function" then meta:from_table({}) end
				end
				if type(core.get_node_timer) == "function" then
					local timer = core.get_node_timer(pos)
					if timer and type(timer.stop) == "function" then timer:stop() end
				end
			end
		end
	end
end
local directions = {{x = 1, z = 0}, {x = -1, z = 0}, {x = 0, z = 1}, {x = 0, z = -1}}
local function key(x, z) return x .. ":" .. z end
-- Each position carries k, its distance from the wall face: the straight-run
-- index, or the Chebyshev ring for a corner square.
local function clearance_positions(c)
	local out, extent = {}, M.CLEARANCE
	-- Roman rows (#547): only the outer row keeps the apron; the inner row
	-- clears the one-node strip between it and the town; the middle row is
	-- just itself.
	if c.depth == 0 then
		local out = {{x = c.x, z = c.z, k = 0}}
		-- The strip between the town and the wall: inner_offset - 1 nodes.
		for i = 1, M.STYLES.roman.inner_offset - 1 do
			out[#out + 1] = {x = c.x - c.direction.x * i, z = c.z - c.direction.z * i, k = i}
		end
		return out
	elseif c.depth == 1 then
		return {{x = c.x, z = c.z, k = 0}}
	end
	if c.corner then
		for x = 0, extent do for z = 0, extent do out[#out + 1] = {
			x = c.x + (c.direction.x < 0 and -x or x),
			z = c.z + (c.direction.z < 0 and -z or z), k = math.max(x, z)} end end
	else
		for distance = 0, extent do out[#out + 1] = {
			x = c.x + c.direction.x * distance, z = c.z + c.direction.z * distance, k = distance} end
	end
	return out
end
-- Highest surface y a clearance column at distance k may keep (1:1 slope).
local function clearance_cap(ground, k)
	return ground + (k - 1) * M.CLEARANCE_RISE
end
local function inside(rects, x, z)
	for _, r in ipairs(rects) do
		if x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 then return true end
	end
	return false
end

-- Chebyshev dilation of a rectangle list by n nodes.
local function grow(rects, n)
	local out = {}
	for i, r in ipairs(rects) do out[i] = {x1 = r.x1 - n, z1 = r.z1 - n, x2 = r.x2 + n, z2 = r.z2 + n} end
	return out
end

-- Add the wall cells around `rects` to `cells`: each exposed unit edge
-- contributes its adjacent exterior node. A cell carries `depth` (the wall row,
-- 0 innermost) when the caller passes one.
local function ring(rects, cells, road, depth)
	for _, r in ipairs(rects) do
		for x = r.x1, r.x2 do
			for z = r.z1, r.z2 do
				for _, d in ipairs(directions) do
					local ox, oz = x + d.x, z + d.z
					if not inside(rects, ox, oz) and not road[key(ox, oz) .. ":" .. d.x .. ":" .. d.z] then
						local k = key(ox, oz)
						cells[k] = cells[k] or {x = ox, z = oz, direction = d, depth = depth}
					end
				end
				-- Convex vertices need the diagonal cell to join the two
				-- exterior edge lines into a continuous corner.
				for _, dx in ipairs({-1, 1}) do
					for _, dz in ipairs({-1, 1}) do
						if not inside(rects, x + dx, z) and not inside(rects, x, z + dz)
								and not inside(rects, x + dx, z + dz) then
							local k = key(x + dx, z + dz)
							cells[k] = cells[k] or {x = x + dx, z = z + dz,
								direction = {x = dx, z = dz}, corner = true, depth = depth}
						end
					end
				end
			end
		end
	end
end

function M.selected(plan, force)
	-- A Roman town is walled only when its layout says so (plan.walled, #546).
	if plan.town_type == "roman" then return plan.walled == true and force ~= false end
	if plan.town_type ~= "medieval" then return false end
	if force ~= nil then return force end
	-- A separate multiplicative hash leaves the planner's random stream intact.
	return ((plan.seed + 1073741824) * 48271 % 2147483647) % 5 ~= 0
end

-- Each exposed unit edge contributes its adjacent exterior node. Only roads
-- that actually touch an exposed edge become openings; internal endpoints do
-- not project through cathedral or castle compounds.
function M.plan(plan, force)
	if not M.selected(plan, force) then return nil end
	local rects, cells = plan.boundary.rects, {}
	local style_name = plan.town_type == "roman" and "roman" or "medieval"
	local style = M.STYLES[style_name]
	local openings = roads.exits(plan)
	-- Wall is left out only where the outside road runs (the narrowed crossing
	-- columns); the outer columns of a wider street opening keep their wall.
	-- Gatehouse and postern footprints still mask those cells when placed.
	local road = {}
	for _, columns in ipairs(roads.crossings(openings)) do
		for _, o in ipairs(columns) do road[key(o.x, o.z) .. ":" .. o.direction.x .. ":" .. o.direction.z] = true end
	end
	if style_name == "roman" then
		-- One ring per wall row, each on the boundary grown so the rows sit at
		-- distances inner_offset .. inner_offset + thickness - 1 from the town.
		for depth = 0, style.thickness - 1 do
			ring(grow(rects, style.inner_offset - 1 + depth), cells, road, depth)
		end
	else
		ring(rects, cells, road)
	end
	for _, columns in ipairs(roads.crossings(openings)) do
		for _, gap in ipairs(columns) do
			-- Wall rows lie 1 .. inner_offset + thickness - 1 nodes from the exit.
			for distance = 0, math.max(3, style.inner_offset + style.thickness - 2) do
				cells[key(gap.x + gap.direction.x * distance, gap.z + gap.direction.z * distance)] = nil
			end
		end
	end
	local list, gaps = {}, openings
	for _, v in pairs(cells) do list[#list + 1] = v end
	local function order(a, b) return a.x == b.x and a.z < b.z or a.x < b.x end
	table.sort(list, order)
	local corners, groups = {}, {}
	for _, c in ipairs(list) do
		if c.corner then corners[#corners + 1] = c
		else
			local d = c.direction
			local fixed = d.x ~= 0 and c.x or c.z
			local k = d.x .. ":" .. d.z .. ":" .. fixed
			groups[k] = groups[k] or {direction = d, fixed = fixed, values = {}}
			groups[k].values[#groups[k].values + 1] = d.x ~= 0 and c.z or c.x
		end
	end
	local runs = {}
	for _, group in pairs(groups) do
		table.sort(group.values)
		local run
		for _, value in ipairs(group.values) do
			if not run or value ~= run.last + 1 then
				run = {direction = group.direction, fixed = group.fixed, first = value, last = value}
				runs[#runs + 1] = run
			else run.last = value end
		end
	end
	table.sort(runs, function(a, b)
		local ka = a.direction.x .. ":" .. a.direction.z .. ":" .. a.fixed .. ":" .. a.first
		local kb = b.direction.x .. ":" .. b.direction.z .. ":" .. b.fixed .. ":" .. b.first
		return ka < kb
	end)
	-- The seed lets feature candidates make their own deterministic choices.
	return {cells = list, runs = runs, corners = corners, openings = gaps, seed = plan.seed,
		style = style_name == "roman" and "roman" or nil}
end

-- Return world placement candidates for the authored primary-road gatehouse.
-- `wall.openings` is the road-crossing plan: each entry is one column across
-- the six-node road where the wall would otherwise stand. The template's
-- four-node passage is centered on those six columns. Placement is only a
-- candidate here; the generation writer must validate protection, terrain,
-- overlap and foundation safety before reserving/masking anything.
--
-- Candidate bounds cover the complete schematic volume, including its
-- captured foundation and air cells, because place_schematic writes both.
function M.gatehouse_candidates(wall, ground, entry)
	assert(type(wall) == "table" and type(wall.openings) == "table", "wall openings are required")
	assert(type(entry) == "table" and type(entry.size) == "table", "gatehouse catalog entry is required")
	local groups = {}
	for _, opening in ipairs(wall.openings) do
		if opening.kind == "principal" and opening.street ~= nil then
			local d = opening.direction
			local normal = d.x .. ":" .. d.z
			local fixed = d.x ~= 0 and opening.x or opening.z
			local key = tostring(opening.street) .. ":" .. normal .. ":" .. fixed
			local group = groups[key]
			if not group then
				group = {street = opening.street, direction = {x = d.x, z = d.z}, fixed = fixed,
					kind = opening.kind, material = opening.material, columns = {}}
				groups[key] = group
			end
			group.columns[#group.columns + 1] = opening
		end
	end
	local candidates = {}
	-- Each entry maps canonical +Z (the gatehouse's outward face) to the
	-- indicated world normal, with the associated canonical +X tangent.
	local orientation = {
		["0:1"] = {rotation = 0, nx = 0, nz = 1, tx = 1, tz = 0},
		["1:0"] = {rotation = 90, nx = 1, nz = 0, tx = 0, tz = -1},
		["0:-1"] = {rotation = 180, nx = 0, nz = -1, tx = -1, tz = 0},
		["-1:0"] = {rotation = 270, nx = -1, nz = 0, tx = 0, tz = 1},
	}
	local function sort_openings(a, b)
		local ta = a.direction.x ~= 0 and a.z or a.x
		local tb = b.direction.x ~= 0 and b.z or b.x
		return ta < tb
	end
	local function add_candidate(group, o, openings, low, high)
		local first = openings[1]
		local plane_x, plane_z = first.x, first.z
		-- Passage local x=6..9 has center 7.5. Center it in the
		-- six-node road (cell-center 2.5) in world coordinates. Compute
		-- pos as the rotated footprint's minimum corner, matching
		-- core.place_schematic and geometry.place conventions.
		local center = (low + high) / 2
		local local_x, local_z
		if o.rotation == 0 then local_x, local_z = 7.5, 3
		elseif o.rotation == 90 then local_x, local_z = 3, entry.size.x - 1 - 7.5
		elseif o.rotation == 180 then local_x, local_z = entry.size.x - 1 - 7.5, entry.size.z - 1 - 3
		else local_x, local_z = entry.size.z - 1 - 3, 7.5 end
		local target_x = o.tx ~= 0 and center or plane_x
		local target_z = o.tz ~= 0 and center or plane_z
		if o.nx ~= 0 then target_x = plane_x end
		if o.nz ~= 0 then target_z = plane_z end
		local origin = {x = target_x - local_x, y = ground, z = target_z - local_z}
		local sx, sz = entry.size.x, entry.size.z
		if o.rotation == 90 or o.rotation == 270 then sx, sz = sz, sx end
		candidates[#candidates + 1] = {
			asset = entry.id or "wall_gatehouse",
			rotation = o.rotation,
			pos = origin,
			direction = {x = o.nx, z = o.nz},
			street = group.street,
			kind = group.kind,
			material = group.material,
			openings = openings,
			passage = {first = 6, last = 9, width = 4},
			road_width_inside = 6,
			road_width_gate = 4,
			road_width_outside = 4,
			wall_plane = {x = plane_x, z = plane_z},
			bounds = {min = {x = origin.x, y = ground, z = origin.z},
				max = {x = origin.x + sx - 1, y = ground + entry.size.y - 1,
					z = origin.z + sz - 1}},
			street_rect = first.street_rect,
		}
		local candidate = candidates[#candidates]
		candidate.outside_approach = {}
		-- The authored capture ends five nodes beyond the wall. Continue its
		-- central four road columns for another four nodes beyond that face.
		for i = 2, 5 do
			local gap = openings[i]
			candidate.outside_approach[#candidate.outside_approach + 1] = {
				x = gap.x + 6 * o.nx, z = gap.z + 6 * o.nz,
				direction = {x = o.nx, z = o.nz}, material = group.material,
				pave_surface = true,
			}
		end
	end
	for _, group in pairs(groups) do
		local o = orientation[group.direction.x .. ":" .. group.direction.z]
		if o then
			table.sort(group.columns, sort_openings)
			local unique, positions = {}, {}
			for _, c in ipairs(group.columns) do
				local transverse = o.tx ~= 0 and c.x or c.z
				if not unique[transverse] then
					unique[transverse] = c
					positions[#positions + 1] = transverse
				end
			end
			table.sort(positions)
			-- Split a street's edge crossings into contiguous runs before
			-- matching the authored six-node gate width. A disjoint crossing
			-- on the same street and wall plane must not swallow the first.
			local run = {}
			local previous
			local function finish_run()
				if #run == 6 then
					local openings = {}
					for _, transverse in ipairs(run) do openings[#openings + 1] = unique[transverse] end
					add_candidate(group, o, openings, run[1], run[#run])
				end
				run = {}
			end
			for _, transverse in ipairs(positions) do
				if previous and transverse ~= previous + 1 then finish_run() end
				run[#run + 1] = transverse
				previous = transverse
			end
			finish_run()
		end
	end
	table.sort(candidates, function(a, b)
		if a.street ~= b.street then return a.street < b.street end
		if a.wall_plane.x ~= b.wall_plane.x then return a.wall_plane.x < b.wall_plane.x end
		return a.wall_plane.z < b.wall_plane.z
	end)
	return candidates
end

-- Return authored posterns for complete four-node secondary-road crossings.
-- The postern is 3 nodes deep and 10 wide; its double door at local
-- (x=1,z=6..7) is centered on the inner two columns of the road. The long
-- capture dimension runs along the wall, replacing the wall around that door.
-- The stairless variant (#479) is 2 nodes deep: the same template without the
-- inner stair column, so its wall plane and door sit at local x=0 and the
-- outer face stays one node beyond the wall.
function M.postern_candidates(wall, ground, entry)
	assert(type(wall) == "table" and type(wall.openings) == "table", "wall openings are required")
	assert(type(entry) == "table" and type(entry.size) == "table", "postern catalog entry is required")
	assert((entry.size.x == 3 or entry.size.x == 2) and entry.size.z == 10,
		"postern attachment contract requires a 3 by 10 or 2 by 10 template")
	local door_x = entry.size.x - 2
	local groups = {}
	for _, opening in ipairs(wall.openings) do
		if opening.kind == "secondary" and opening.street ~= nil then
			local d = opening.direction
			local fixed = d.x ~= 0 and opening.x or opening.z
			local key = table.concat({opening.street, d.x, d.z, fixed}, ":")
			local group = groups[key]
			if not group then
				group = {street = opening.street, direction = {x = d.x, z = d.z}, fixed = fixed,
					kind = opening.kind, material = opening.material, street_rect = opening.street_rect, columns = {}}
				groups[key] = group
			end
			group.columns[#group.columns + 1] = opening
		end
	end
	local rotations = {
		["1:0"] = 0, ["-1:0"] = 180,
		["0:1"] = 270, ["0:-1"] = 90,
	}
	local function rotate(x, z, rotation)
		if rotation == 0 then return x, z end
		if rotation == 90 then return z, entry.size.x - 1 - x end
		if rotation == 180 then return entry.size.x - 1 - x, entry.size.z - 1 - z end
		return entry.size.z - 1 - z, x
	end
	local candidates = {}
	for _, group in pairs(groups) do
		local d = group.direction
		local rotation = rotations[d.x .. ":" .. d.z]
		local unique, values = {}, {}
		for _, opening in ipairs(group.columns) do
			local transverse = d.x ~= 0 and opening.z or opening.x
			if not unique[transverse] then unique[transverse] = opening; values[#values + 1] = transverse end
		end
		table.sort(values)
		local run = {}
		local previous
		local function finish_run()
			if #run ~= 4 then run = {}; return end
			local door_a_x, door_a_z = rotate(door_x, 6, rotation)
			local door_b_x, door_b_z = rotate(door_x, 7, rotation)
			local normal_axis = d.x ~= 0 and "x" or "z"
			local tangent_axis = d.x ~= 0 and "z" or "x"
			local normal_a = normal_axis == "x" and door_a_x or door_a_z
			local normal_b = normal_axis == "x" and door_b_x or door_b_z
			local tangent_a = tangent_axis == "x" and door_a_x or door_a_z
			local tangent_b = tangent_axis == "x" and door_b_x or door_b_z
			assert(normal_a == normal_b, "postern door pair must share a wall plane")
			local door_low = math.min(tangent_a, tangent_b)
			local first = run[1]
			local target_low = first + 1
			local tangent_origin = target_low - door_low
			local plane = group.fixed
			local normal_origin = plane - normal_a
			local pos = normal_axis == "x" and {x = normal_origin, y = ground - (entry.ground_offset or 0), z = tangent_origin}
				or {x = tangent_origin, y = ground - (entry.ground_offset or 0), z = normal_origin}
			local sx, sz = entry.size.x, entry.size.z
			if rotation == 90 or rotation == 270 then sx, sz = sz, sx end
			local candidate = {
				asset = entry.id or "wall_postern", rotation = rotation, pos = pos,
				min = pos, max = {x = pos.x + sx - 1,
					y = pos.y + entry.size.y - 1, z = pos.z + sz - 1},
				direction = d, street = group.street, kind = group.kind, material = group.material,
				street_rect = group.street_rect, wall_plane = d.x ~= 0 and {x = plane} or {z = plane},
				openings = {unique[run[1]], unique[run[2]], unique[run[3]], unique[run[4]]},
				passage = {first = 1, last = 2, width = 2},
				road_width_inside = 4, road_width_gate = 2, road_width_outside = 4,
				ground_offset = entry.ground_offset or 0,
			}
			candidate.bounds = {min = candidate.min, max = candidate.max}
			candidate.door_cells = {}
			for _, local_door in ipairs({{door_x, 6}, {door_x, 7}}) do
				local rx, rz = rotate(local_door[1], local_door[2], rotation)
				candidate.door_cells[#candidate.door_cells + 1] = {x = pos.x + rx, z = pos.z + rz}
			end
			-- The asset extends one node past the wall plane on each side. The
			-- stub outside starts two nodes beyond the door: four columns wide,
			-- centred on the door pair (#494). `narrow_approach` is the door's own
			-- two columns, the fallback when four do not fit.
			candidate.outside_approach, candidate.narrow_approach = {}, {}
			local function add(list, x, z)
				list[#list + 1] = {x = x + d.x * 2, z = z + d.z * 2,
					direction = d, material = group.material, pave_surface = true}
			end
			for _, door in ipairs(candidate.door_cells) do add(candidate.narrow_approach, door.x, door.z) end
			local a, b = candidate.door_cells[1], candidate.door_cells[2]
			local sx, sz = b.x - a.x, b.z - a.z
			if sx < 0 or sz < 0 then a, b, sx, sz = b, a, -sx, -sz end
			add(candidate.outside_approach, a.x - sx, a.z - sz)
			add(candidate.outside_approach, a.x, a.z)
			add(candidate.outside_approach, b.x, b.z)
			add(candidate.outside_approach, b.x + sx, b.z + sz)
			candidates[#candidates + 1] = candidate
		end
		for _, transverse in ipairs(values) do
			if previous and transverse ~= previous + 1 then finish_run() end
			run[#run + 1] = transverse
			previous = transverse
		end
		finish_run()
	end
	table.sort(candidates, function(a, b)
		if a.street ~= b.street then return a.street < b.street end
		if a.wall_plane.x ~= b.wall_plane.x then return (a.wall_plane.x or -math.huge) < (b.wall_plane.x or -math.huge) end
		return (a.wall_plane.z or -math.huge) < (b.wall_plane.z or -math.huge)
	end)
	return candidates
end

-- The wall has masonry through ground+4 and an optional parapet at +5.
-- The exterior cut spans five nodes out. At distance k it keeps terrain up to
-- ground + (k-1) * CLEARANCE_RISE, so the surface slopes 1:1 up from the foot.
M.CLEARANCE = 5
M.CLEARANCE_RISE = 1
-- Clearing reaches this high above ground. It matches M.DEPTH so the read box
-- stays about 64 nodes tall; terrain above ground+32 is not cut.
M.CLEARANCE_TOP = 32
-- Protection and omission consider only the wall envelope, from the foundation
-- up to ground+5 (masonry, parapet and stair). Higher clearance voxels are left
-- alone one by one, as the exterior strip does, and never omit the wall.
M.ENVELOPE_TOP = 5
M.BRICK = "mcl_core:stonebrick"
M.STAIR = "mcl_stairs:stair_stonebrick"

-- Wall styles (#547). `wall.style` names one; a wall without it is medieval.
-- inner_offset: distance of the innermost row from the town rectangle;
-- thickness: rows; envelope_top: highest node the wall writes, above ground;
-- nodes: every node name the style writes; foundation: the fill below ground.
M.STYLES = {
	medieval = {inner_offset = 1, thickness = 1, envelope_top = M.ENVELOPE_TOP,
		nodes = {M.BRICK, M.STAIR}, foundation = M.BRICK},
	roman = {inner_offset = 3, thickness = 3, envelope_top = roman.ENVELOPE_TOP,
		nodes = roman.NODES, foundation = roman.STONE_BRICK},
}
local function envelope_top(wall) return M.STYLES[wall.style or "medieval"].envelope_top end

-- The farthest node beyond the town rectangle that a wall of this style
-- writes: its outer row plus the five-node apron (6 medieval, 10 Roman).
function M.outer_reach(style_name)
	local style = M.STYLES[style_name or "medieval"]
	return style.inner_offset + style.thickness - 1 + M.CLEARANCE
end

-- Chebyshev distance from (x,z) to the footprint rectangle r (0 inside it).
local function rect_distance(r, x, z)
 local dx = x < r.min.x and r.min.x - x or x > r.max.x and x - r.max.x or 0
 local dz = z < r.min.z and r.min.z - z or z > r.max.z and z - r.max.z or 0
 return math.max(dx, dz)
end

-- Reserve protected wall and clearance voxels before town structures are
-- written, then recheck protection during final inspection.
-- Exterior apron follows the outside faces of each authored feature.
-- Each position carries k, its Chebyshev distance from the feature footprint.
function M.feature_clearance_positions(feature)
 local d = feature.direction or (feature.corner and feature.corner.direction)
  or (feature.run and feature.run.direction)
 if not d then return {} end
 local r, out = feature, {}
 local x1, x2, z1, z2 = r.min.x, r.max.x, r.min.z, r.max.z
 if d.x > 0 then x1, x2 = r.max.x + 1, r.max.x + M.CLEARANCE
 elseif d.x < 0 then x1, x2 = r.min.x - M.CLEARANCE, r.min.x - 1 end
 if d.z > 0 then z1, z2 = r.max.z + 1, r.max.z + M.CLEARANCE
 elseif d.z < 0 then z1, z2 = r.min.z - M.CLEARANCE, r.min.z - 1 end
 -- Corner aprons include both faces as well as the outer quadrant.
 if d.x ~= 0 and d.z ~= 0 then
  x1 = d.x > 0 and r.min.x or r.min.x - M.CLEARANCE
  x2 = d.x > 0 and r.max.x + M.CLEARANCE or r.max.x
  z1 = d.z > 0 and r.min.z or r.min.z - M.CLEARANCE
  z2 = d.z > 0 and r.max.z + M.CLEARANCE or r.max.z
 end
 for x = x1, x2 do for z = z1, z2 do
  if x < r.min.x or x > r.max.x or z < r.min.z or z > r.max.z then
   out[#out + 1] = {x=x,z=z,k=rect_distance(r,x,z)}
  end
 end end
 return out
end

function M.reserve_feature_clearance(feature, ground, protected)
 feature.clearance_protected = {}
 for _, p in ipairs(M.feature_clearance_positions(feature)) do
  for y = ground + 1, ground + M.CLEARANCE_TOP do
   if protected({x=p.x,y=y,z=p.z}) then
    feature.clearance_protected[p.x .. ":" .. y .. ":" .. p.z] = true
   end
  end
 end
 -- Footprint columns above the feature's own box, and the strip (#587).
 local bounds = M.feature_footprint_clearance_bounds(feature, ground)
 local cols = {}
 if bounds then
  for x = bounds.min.x, bounds.max.x do for z = bounds.min.z, bounds.max.z do
   cols[#cols + 1] = {x = x, z = z, from = bounds.min.y}
  end end
 end
 for _, p in ipairs(feature.strip or {}) do cols[#cols + 1] = {x = p.x, z = p.z, from = ground + 1} end
 for _, c in ipairs(cols) do
  for y = c.from, ground + M.CLEARANCE_TOP do
   if protected({x=c.x,y=y,z=c.z}) then
    feature.clearance_protected[c.x .. ":" .. y .. ":" .. c.z] = true
   end
  end
 end
end

function M.feature_clearance_bounds(feature, ground)
 local b
 for _, p in ipairs(M.feature_clearance_positions(feature)) do
  if not b then b={min={x=p.x,y=ground+1,z=p.z},max={x=p.x,y=ground+M.CLEARANCE_TOP,z=p.z}}
  else b.min.x=math.min(b.min.x,p.x); b.min.z=math.min(b.min.z,p.z)
   b.max.x=math.max(b.max.x,p.x); b.max.z=math.max(b.max.z,p.z) end
 end
 return b
end

-- The strip between a street and a postern door, from above ground (#587).
function M.feature_strip_clearance_bounds(feature, ground)
 local b
 for _, p in ipairs(feature.strip or {}) do
  if not b then b={min={x=p.x,y=ground+1,z=p.z},max={x=p.x,y=ground+M.CLEARANCE_TOP,z=p.z}}
  else b.min.x=math.min(b.min.x,p.x); b.min.z=math.min(b.min.z,p.z)
   b.max.x=math.max(b.max.x,p.x); b.max.z=math.max(b.max.z,p.z) end
 end
 return b
end

-- Footprint columns are cleared only above the feature's own box, which its
-- inspection already clears up to max.y; never below ground + 1 (#587).
-- Returns nil when there is nothing above the box to clear.
function M.feature_footprint_clearance_bounds(feature, ground)
 if not (feature.min and feature.max and feature.max.y) then return nil end
 local bottom, top = math.max(ground + 1, feature.max.y + 1), ground + M.CLEARANCE_TOP
 if bottom > top then return nil end
 return {min={x=feature.min.x,y=bottom,z=feature.min.z},max={x=feature.max.x,y=top,z=feature.max.z}}
end

function M.reserve(wall, ground, protected)
	assert(type(protected) == "function", "protection API unavailable")
	local top = envelope_top(wall)
	for _, c in ipairs(wall.cells) do
		-- Preserve the existing conservative reservation for the core and all
		-- possible foundation writes.
		if not c.protected then
			for y = ground - M.DEPTH, ground + top do
				if protected({x = c.x, y = y, z = c.z}) then
					c.protected = {x = c.x, y = y, z = c.z}
					break
				end
			end
		end
		c.clearance_protected = c.clearance_protected or {}
		for _, p in ipairs(clearance_positions(c)) do
			if p.x ~= c.x or p.z ~= c.z then
				for y = ground + 1, ground + M.CLEARANCE_TOP do
					if protected({x = p.x, y = y, z = p.z}) then
						c.clearance_protected[p.x .. ":" .. y .. ":" .. p.z] = {x = p.x, y = y, z = p.z}
					end
				end
			end
		end
	end
	for _, c in ipairs(wall.openings) do
		for distance = 0, 3 do
			local x, z = c.x + c.direction.x * distance, c.z + c.direction.z * distance
			for y = ground - M.DEPTH, ground + top do
				if protected({x = x, y = y, z = z}) then
					if c.protected ~= true then
						c.protected = c.protected or {}
						c.protected[distance] = {x = x, y = y, z = z}
					end
					break
				end
			end
		end
	end
end

function M.bounds(wall, ground)
	local b
	local function include(c, positions)
		for _, p in ipairs(positions) do
			if not b then b = {min = {x = p.x, y = ground - M.DEPTH, z = p.z},
				max = {x = p.x, y = ground + M.CLEARANCE_TOP, z = p.z}}
			else
				b.min.x, b.min.z = math.min(b.min.x, p.x), math.min(b.min.z, p.z)
				b.max.x, b.max.z = math.max(b.max.x, p.x), math.max(b.max.z, p.z)
			end
		end
	end
	for _, c in ipairs(wall.cells) do
		include(c, clearance_positions(c))
	end
	for _, c in ipairs(wall.openings) do
		local positions = {}
		for distance = 0, 3 do positions[#positions + 1] = {x = c.x + c.direction.x * distance,
			z = c.z + c.direction.z * distance} end
		-- Approaches are part of the actual wall write envelope.
		for _, p in ipairs(positions) do
			if not b then b = {min = {x = p.x, y = ground - M.DEPTH, z = p.z},
				max = {x = p.x, y = ground + 2, z = p.z}}
			else
				b.min.x, b.min.z = math.min(b.min.x, p.x), math.min(b.min.z, p.z)
				b.max.x, b.max.z = math.max(b.max.x, p.x), math.max(b.max.z, p.z)
				b.max.y = math.max(b.max.y, ground + 2)
			end
		end
	end
	-- Road openings remain open and are not part of the clearance volume.
	return b
end

-- Inspect after smoothing. Build the clearance overlay first, then place only
-- supported wall columns and their optional overhangs.
function M.inspect(wall, ground, region, node_info, protected)
	local top = envelope_top(wall)
	local is_roman = wall.style == "roman"
	local changes, omissions, emitted_clear = {}, {}, {}
	local occupied, feature_cells, road_cells, cleared = {}, {}, {}, {}
	for _, c in ipairs(wall.cells) do occupied[key(c.x, c.z)] = true end
	for _, c in ipairs(wall.openings) do
		for distance = 0, 3 do
			local x, z = c.x + c.direction.x * distance, c.z + c.direction.z * distance
			occupied[key(x, z)], road_cells[key(x, z)] = true, true
		end
	end
	for _, c in ipairs(wall.road_openings or {}) do
		for distance = 0, 3 do road_cells[key(c.x + c.direction.x * distance, c.z + c.direction.z * distance)] = true end
	end
	for _, feature in ipairs(wall.placed_features or {}) do
		for _, c in ipairs(feature.outside_approach or {}) do
			for distance = 0, (feature.approach_length or 4) - 1 do road_cells[key(c.x + c.direction.x * distance, c.z + c.direction.z * distance)] = true end
		end
	end
	for _, rect in ipairs(wall.feature_footprints or {}) do
		for x = rect.x1, rect.x2 do
			for z = rect.z1, rect.z2 do
				occupied[key(x, z)], feature_cells[key(x, z)] = true, true
			end
		end
	end
	local function voxel_key(x, y, z) return x .. ":" .. y .. ":" .. z end
	-- Protected wall-core columns must also shield their full vertical column
	-- from a neighboring cell's overlapping apron.
	local protected_core, wall_core = {}, {}
	for _, c in ipairs(wall.cells) do
		wall_core[key(c.x, c.z)] = true
		local is_protected = c.protected ~= nil and c.protected ~= false
		local protected_pos
		if not is_protected then
			for y = ground - M.DEPTH, ground + top do
				local pos = {x = c.x, y = y, z = c.z}
				if protected(pos) then is_protected, protected_pos = true, pos; break end
			end
		end
		c._inspect_protected, c._inspect_protected_pos = is_protected, protected_pos
		if is_protected then protected_core[key(c.x, c.z)] = true end
	end
	local core_clear_by_cell = {}
	for _, c in ipairs(wall.cells) do
		local to_clear = {}
		if not c._inspect_protected then
			for y = ground - M.DEPTH, ground + M.CLEARANCE_TOP do
				local have = region.get(c.x, y, c.z)
				local info = node_info(have)
				if have ~= "air" and have ~= "ignore" and not (info and info.liquid)
					and (not info or not info.walkable or info.vegetation or y > ground)
					and (y <= ground + top or not protected({x = c.x, y = y, z = c.z})) then
					to_clear[#to_clear + 1] = {x = c.x, y = y, z = c.z}
					cleared[voxel_key(c.x, y, c.z)] = true
				end
			end
		end
		core_clear_by_cell[c] = to_clear
	end
	local function get(x, y, z)
		if cleared[voxel_key(x, y, z)] then return "air" end
		return region.get(x, y, z)
	end
	local function clear(name)
		return name == "air"
	end
	local function water(name)
		local info = node_info(name)
		return info ~= nil and info.liquid and name:find("water", 1, true) ~= nil
	end
	local function replaceable(name)
		local info = node_info(name)
		return clear(name) or water(name) or (info ~= nil and not info.walkable and not info.liquid)
	end
	local function vegetation(name)
		if name == "air" then return false end
		local info = node_info(name)
		return info ~= nil and info.vegetation and not info.liquid and not info.ice
	end
	local function supported(x, y, z)
		-- A falling surface is stable only when its contiguous falling stack
		-- rests on a non-falling solid within the inspected envelope.
		for below = y, ground - M.DEPTH, -1 do
			local name = get(x, below, z)
			local info = node_info(name)
			if not info or not info.walkable or info.liquid or info.vegetation
					or (info.tree and below > ground) then
				return false, {x = x, y = below, z = z, node = name}
			end
			if not info.falling then return true end
		end
		local name = get(x, ground - M.DEPTH, z)
		return false, {x = x, y = ground - M.DEPTH, z = z, node = name}
	end
	local function omission(x, z, reason, blocker)
		local item = {x = x, z = z, reason = reason}
		if blocker then item.blocker = blocker end
		omissions[#omissions + 1] = item
	end
	local function reserved(c, field, distance)
		local value = c[field]
		if type(value) == "table" and value.x then return value end -- older stored reservation shape
		if type(value) == "table" then return value[distance] end
		if value == true then return {unknown = true} end
	end
	local function reserved_any(c, field)
		local value = c[field]
		if type(value) == "table" and value.x then return value end
		if type(value) == "table" then
			for distance = 0, 3 do
				if value[distance] then return value[distance] end
			end
		elseif value == true then
			return {unknown = true}
		end
	end
	-- Roman strip fill (#567): the strip between town and wall is raised to
	-- ground over water, only behind a wall column that is actually built, so
	-- the fill is never exposed to open water in front of it. Gate and postern
	-- footprints, road openings and postern paving are left alone.
	-- Only live roads and the placed features' own rectangles are skipped: the
	-- single-cell masks of openings under a postern (feature_cells) and their
	-- road columns are not roads any more, so the strip beside the passage is
	-- filled.
	local strip_skip, strip_done, live_road = {}, {}, {}
	for _, c in ipairs(wall.openings) do
		for distance = 0, 3 do
			live_road[key(c.x + c.direction.x * distance, c.z + c.direction.z * distance)] = true
		end
	end
	for _, feature in ipairs(wall.placed_features or {}) do
		for _, p in ipairs(feature.strip or {}) do strip_skip[key(p.x, p.z)] = true end
		if feature.min and feature.max then
			for x = feature.min.x, feature.max.x do
				for z = feature.min.z, feature.max.z do strip_skip[key(x, z)] = true end
			end
		end
		for _, c in ipairs(feature.outside_approach or {}) do
			for distance = 0, (feature.approach_length or 4) - 1 do
				live_road[key(c.x + c.direction.x * distance, c.z + c.direction.z * distance)] = true
			end
		end
	end
	local function fill_column(p)
		local k = key(p.x, p.z)
		if strip_done[k] or wall_core[k] or live_road[k] or strip_skip[k] then return end
		strip_done[k] = true
		-- Walk down from ground to the bed; only water, ice, air and
		-- non-solid nodes may be replaced.
		local bed, wet, ok = nil, false, true
		for y = ground, ground - M.DEPTH, -1 do
			local name = region.get(p.x, y, p.z)
			local info = node_info(name)
			if name == "ignore" or protected({x = p.x, y = y, z = p.z})
					or (info and info.liquid and not water(name)) then ok = false; break end
			if water(name) or (info and info.ice) then wet = true
			elseif info and info.walkable and not info.liquid then bed = y; break end
		end
		if ok and wet and bed then
			for y = bed + 1, ground do
				local name = y == ground and TL.DEFAULT_SURFACE
					or y > ground - 1 - TL.FILL_DIRT_DEPTH and TL.FILL_DIRT or TL.FILL_DEEP
				changes[#changes + 1] = {x = p.x, y = y, z = p.z, name = name, param2 = 0}
			end
		end
	end
	local function strip_fill(c)
		for _, p in ipairs(clearance_positions(c)) do
			if p.k >= 1 then fill_column(p) end
		end
	end
	for _, c in ipairs(wall.cells) do
		local staged_clear = {}
		for _, p in ipairs(clearance_positions(c)) do
			local k = key(p.x, p.z)
			if not wall_core[k]
					and not road_cells[k] and not feature_cells[k] then
				for y = ground + 1, ground + M.CLEARANCE_TOP do
					local vk = voxel_key(p.x,y,p.z)
					local have = region.get(p.x,y,p.z)
					local info = node_info(have)
					local reservations = c.clearance_protected
					local reserved_cell = type(reservations) == "table" and reservations[vk]
					-- Above the cap everything goes; below it only trees and vegetation are
					-- removed so no stumps stand in the cut.
					local cut = y > clearance_cap(ground, p.k) or (info and (info.tree or info.vegetation))
					if cut and have ~= "air" and have ~= "ignore" and not (info and info.liquid)
							and not reserved_cell and not protected({x=p.x,y=y,z=p.z}) then
						staged_clear[#staged_clear + 1] = {x=p.x,y=y,z=p.z}
						cleared[vk] = true
					end
				end
			end
		end
		local protected_pos = reserved(c, "protected", 0) or c._inspect_protected_pos
		local why = protected_pos and "protected" or nil
		local base, floating, water_seen, blocker
		if why then
			if protected_pos.unknown then blocker = {node = "unknown"}
			else blocker = {x = protected_pos.x, y = protected_pos.y, z = protected_pos.z,
				node = get(protected_pos.x, protected_pos.y, protected_pos.z)} end
		end
		if not why then
			-- Search up to one node below the intended wall cap. This lets a
			-- raised edge support a shorter wall while ensuring at least one
			-- masonry node remains above its foundation; the cap stays level.
			for y = ground + 3, ground - M.DEPTH, -1 do
				local name = get(c.x, y, c.z)
				local stable, failure = supported(c.x, y, c.z)
				if stable then base = y; break end
				if failure then blocker = failure end
				if water(name) then water_seen = true end
				if not replaceable(name) and not vegetation(name) then
					why = "water or obstruction"; blocker = failure or {x = c.x, y = y, z = c.z, node = name}; break
				end
			end
			if not base and not why then
				if water_seen then
					why = "water bottom beyond reach"
					for y = ground - M.DEPTH, ground + 3 do
						local name = get(c.x, y, c.z)
						if water(name) then
							blocker = {x = c.x, y = y, z = c.z, node = name,
								search_limit_y = ground - M.DEPTH}
							break
						end
					end
				else floating = true end
			end
		end
		local candidate = {}
		local function add(x, y, z, name, param2)
			if why then return end
			local have = get(x, y, z)
			local reservation = c.clearance_protected
			local reserved_cell = type(reservation) == "table" and reservation[voxel_key(x, y, z)]
			if reserved_cell or protected({x = x, y = y, z = z}) then
				why = "protected"
				blocker = {x = x, y = y, z = z, node = have}
			elseif have == "ignore" or (node_info(have) and node_info(have).liquid and not water(have)) then
				why = "unloaded or non-water liquid obstruction"
				blocker = {x = x, y = y, z = z, node = have}
			elseif not replaceable(have) and not vegetation(have) and not (node_info(have) or {}).tree
					and (x ~= c.x or z ~= c.z) then why = "water or obstruction"; blocker = {x = x, y = y, z = z, node = have}
			else candidate[#candidate + 1] = {x = x, y = y, z = z, name = name, param2 = param2 or 0} end
		end
		if base or floating then
			local bottom = base and (base + 1) or (ground - M.DEPTH + 1)
			if is_roman then
				for _, n in ipairs(roman.column(c, ground, bottom, wall.seed or 0)) do
					add(n.x, n.y, n.z, n.name, n.param2)
				end
			else
				for y = bottom, ground + 4 do add(c.x, y, c.z, M.BRICK) end
			end
			local d = c.direction
			local px, pz = c.x + d.x, c.z + d.z
			if not is_roman and not why and not c.corner and not occupied[key(px, pz)] then
				-- A roof or protected node in the optional overhang must not
				-- prevent the supported wall itself from being built.
				local core = candidate
				candidate = {}
				local decoration_pos = reserved(c, "decoration_protected", 1)
				if decoration_pos then
					why = "protected"
					if decoration_pos.unknown then blocker = {node = "unknown"}
					else blocker = {x = decoration_pos.x, y = decoration_pos.y, z = decoration_pos.z,
						node = get(decoration_pos.x, decoration_pos.y, decoration_pos.z)} end
				end
				local axis = d.x ~= 0 and c.z or c.x
				if axis % 2 == 0 then
					-- VoxeLibre's upside-down stair placement swaps facedir 1 and 3.
					-- Values 20/22 therefore put the high side toward the wall on
					-- the +Z/-Z faces respectively; X already follows the same rule.
					local p2 = d.x == 1 and 21 or d.x == -1 and 23 or d.z == 1 and 22 or 20
					add(px, ground + 4, pz, M.STAIR, p2)
				end
				add(px, ground + 5, pz, M.BRICK)
				if why then
					omission(px, pz, "decoration: " .. why, blocker)
					why = nil
				else
					for _, change in ipairs(candidate) do core[#core + 1] = change end
				end
				candidate = core
			end
		end
		if why then
			for _, p in ipairs(staged_clear) do cleared[voxel_key(p.x,p.y,p.z)] = nil end
			omission(c.x, c.z, why, blocker)
		else
			local function append_clear(p)
				local vk = voxel_key(p.x,p.y,p.z)
				if not emitted_clear[vk] then
					emitted_clear[vk] = true
					changes[#changes + 1] = {x=p.x,y=p.y,z=p.z,name="air",param2=0,clearance=true}
				end
			end
			for _, p in ipairs(core_clear_by_cell[c] or {}) do
				append_clear(p)
			end
			for _, p in ipairs(staged_clear) do
				append_clear(p)
			end
			for _, change in ipairs(candidate) do changes[#changes + 1] = change end
			if is_roman and c.depth == 0 then strip_fill(c) end
		end
	end
	-- Cells under placed gates, towers and posterns are no longer in wall.cells;
	-- a postern footprint is narrower than the strip behind it, so its flanks
	-- still need the fill (passage columns are skipped via feature.strip).
	if is_roman then
		for _, c in ipairs(wall.masked_cells or {}) do
			if c.depth == 0 then strip_fill(c) end
		end
		-- Openings covered by a postern are no road any more: the two strip
		-- columns along each (the opening node and the next one out).
		for _, o in ipairs(wall.road_openings or {}) do
			if not live_road[key(o.x, o.z)] then
				fill_column({x = o.x, z = o.z})
				fill_column({x = o.x + o.direction.x, z = o.z + o.direction.z})
			end
		end
	end
	-- Extend every crossing by three nodes. Only fill gaps above stable support;
	-- avoid clearing solid terrain or structures in the approach headroom.
	for _, c in ipairs(wall.openings) do
		-- Openings graded by M.grade_openings are replaced by a ramp.
		for distance = 0, c.graded and -1 or 3 do
			local x, z = c.x + c.direction.x * distance, c.z + c.direction.z * distance
			-- Any protected node reserved anywhere along the opening preserves
			-- the original behavior: the complete road approach stays untouched.
			local protected_pos = reserved_any(c, "protected")
			local why = protected_pos and "protected" or nil
			local base, blocker, water_seen, water_blocker
			if why then
				if protected_pos.unknown then blocker = {node = "unknown"}
				else blocker = {x = protected_pos.x, y = protected_pos.y, z = protected_pos.z,
					node = get(protected_pos.x, protected_pos.y, protected_pos.z)} end
			end
			if not why then
				-- Probe only up to the road's fixed target surface. Raised
				-- approaches are reported below without clearing or filling them.
				for y = ground + 2, ground - M.DEPTH, -1 do
					local name = get(x, y, z)
					local stable, failure = supported(x, y, z)
					if stable then base = y; break end
					if failure then blocker = failure end
					if water(name) then
						water_seen = true
						water_blocker = {x = x, y = y, z = z, node = name}
					end
					if not replaceable(name) and not vegetation(name)
							and not (c.material and (node_info(name) or {}).tree) then
						why = "water or obstruction"; blocker = failure or {x = x, y = y, z = z, node = name}; break
					end
				end
				if not base and not why then
					why = water_seen and "water bottom beyond reach" or "unsupported drop"
					if water_seen then
						blocker = water_blocker
						blocker.search_limit_y = ground - M.DEPTH
					elseif not blocker then
						local y = ground - M.DEPTH
						blocker = {x = x, y = y, z = z, node = get(x, y, z)}
					end
				end
				-- A road approach must meet the town at its planned ground level.
				-- Leave a raised natural step untouched and report this crossing.
				if base and base > ground then why = "raised terrain"; blocker = {x = x, y = base, z = z, node = get(x, base, z)} end
			end
			local proposed = {}
			if base and not why then
				if (c.pave_surface or (c.material and (vegetation(get(x, ground, z))
						or (node_info(get(x, ground, z)) or {}).tree))) and base == ground then
					local name = get(x, ground, z)
					if protected({x = x, y = ground, z = z}) then
						why = "protected"; blocker = {x = x, y = ground, z = z, node = name}
					else
						proposed[#proposed + 1] = {x = x, y = ground, z = z,
							name = c.material or M.BRICK, param2 = 0}
					end
				end
				for y = base + 1, ground + 2 do
					local name = get(x, y, z)
					if protected({x = x, y = y, z = z}) then why = "protected"; blocker = {x = x, y = y, z = z, node = name}; break end
					if not replaceable(name) and not vegetation(name)
							and not (c.material and (node_info(name) or {}).tree) then
						why = "water or obstruction"; blocker = {x = x, y = y, z = z, node = name}; break
					end
					if y <= ground then
						proposed[#proposed + 1] = {x = x, y = y, z = z, name = c.material or M.BRICK, param2 = 0}
					elseif water(name) then
						why = "water in approach headroom"; blocker = {x = x, y = y, z = z, node = name}; break
					elseif vegetation(name) or (c.material and (node_info(name) or {}).tree) then
						proposed[#proposed + 1] = {x = x, y = y, z = z, name = "air", param2 = 0}
					end
				end
			end
			if why then omission(x, z, "approach: " .. why, blocker)
			else for _, change in ipairs(proposed) do changes[#changes + 1] = change end end
		end
	end
	if is_roman then
		-- Everything that depends on neighbouring columns: gallery fills and
		-- seals, stairwells and doorways, torches.
		local written = {}
		for _, c in ipairs(changes) do
			if c.name ~= "air" then written[voxel_key(c.x, c.y, c.z)] = c end
		end
		local towers = {}
		for _, f in ipairs(wall.placed_features or {}) do
			if f.tower or f.postern then towers[#towers + 1] = f end
		end
		for _, change in ipairs(roman.finish(wall, ground, written, protected, towers)) do
			changes[#changes + 1] = change
		end
	end
	local wall_written = {}
	for _, c in ipairs(changes) do
		if c.name ~= "air" then wall_written[voxel_key(c.x,c.y,c.z)] = true end
	end
	-- Trees and vegetation only, from `bottom` up to CLEARANCE_TOP, in one column
	-- of a placed feature (#587). Liquids, voxels the wall writes, protected and
	-- reserved voxels stay, and so does every other node.
	local function canopy_column(feature, x, z, bottom)
		for y = bottom, ground + M.CLEARANCE_TOP do
			local vk = voxel_key(x, y, z)
			local have = region.get(x, y, z)
			local info = node_info(have)
			if have ~= "air" and have ~= "ignore" and info and not info.liquid and (info.tree or info.vegetation)
					and not emitted_clear[vk] and not wall_written[vk] and not (feature.clearance_protected or {})[vk]
					and not protected({x = x, y = y, z = z}) then
				emitted_clear[vk] = true
				changes[#changes + 1] = {x = x, y = y, z = z, name = "air", param2 = 0, clearance = true}
			end
		end
	end
	-- Clear only around features actually placed, keeping all road and feature
	-- footprints and protected voxels intact.
	for _, feature in ipairs(wall.placed_features or {}) do
	 for _, p in ipairs(M.feature_clearance_positions(feature)) do
	  local k = key(p.x,p.z)
	  local r = feature.street_rect
	  local road = road_cells[k] or (r and p.x >= r.x1 and p.x <= r.x2 and p.z >= r.z1 and p.z <= r.z2)
	  for _, street in ipairs(wall.streets or {}) do
	   local sr = street.rect
	   if sr and p.x >= sr.x1 and p.x <= sr.x2 and p.z >= sr.z1 and p.z <= sr.z2 then road = true end
	  end
	  for _, approach in ipairs(feature.outside_approach or {}) do
	   for n = 0, (feature.approach_length or 4) - 1 do
	    if p.x == approach.x + n * approach.direction.x and p.z == approach.z + n * approach.direction.z then road = true end
	   end
	  end
	  if road and not feature_cells[k] and not wall_core[k] then
	   -- A road stub in the band keeps its road nodes; only canopy goes (#587).
	   canopy_column(feature, p.x, p.z, ground + 1)
	  end
	  if not road and not feature_cells[k] and not wall_core[k] then
	   for y = ground + 1, ground + M.CLEARANCE_TOP do
	    local vk = voxel_key(p.x,y,p.z)
	    local have = region.get(p.x,y,p.z)
	    local info = node_info(have)
	    local cut = y > clearance_cap(ground, p.k) or (info and (info.tree or info.vegetation))
	    if cut and have ~= "air" and have ~= "ignore" and not (info and info.liquid)
	      and not emitted_clear[vk] and not wall_written[vk] and not (feature.clearance_protected or {})[vk]
	      and not protected({x=p.x,y=y,z=p.z}) then
	     emitted_clear[vk] = true
	     changes[#changes+1] = {x=p.x,y=y,z=p.z,name="air",param2=0,clearance=true}
	    end
	   end
	  end
	 end
		-- The footprint itself (#587): trees and vegetation above a placed feature
		-- are cleared up to CLEARANCE_TOP, as above the wall. Liquids, other nodes
		-- and protected voxels stay.
		local box = M.feature_footprint_clearance_bounds(feature, ground)
		if box then
			for x = box.min.x, box.max.x do
				for z = box.min.z, box.max.z do canopy_column(feature, x, z, box.min.y) end
			end
		end
		-- The Roman strip between the street and a postern door (#587).
		for _, p in ipairs(feature.strip or {}) do canopy_column(feature, p.x, p.z, ground + 1) end
	end
	for _, change in ipairs(changes) do
		local existing = region.get(change.x, change.y, change.z)
		if existing ~= "air" and existing ~= "ignore" then change.clear_metadata = true end
	end
	return changes, omissions
end

-- A copy of `wall` with the wall rows rebuilt across the crossings in
-- `failures` (town_roads.grade omissions carrying `columns`), so that an
-- opening that has neither a gate nor a road is closed, never left as a hole.
-- The new cells are the rows plan() cut out; inspect() builds them as it does
-- any other wall cell.
function M.close_openings(wall, failures)
	local style = M.STYLES[wall.style or "medieval"]
	local closed, closing = {}, {}
	for _, f in ipairs(failures) do
		for _, o in ipairs(f.columns or {}) do closed[o] = true end
	end
	local out = {}
	for k, v in pairs(wall) do out[k] = v end
	out.cells, out.openings = {}, {}
	for _, c in ipairs(wall.cells) do out.cells[#out.cells + 1] = c end
	for _, o in ipairs(wall.openings) do
		if closed[o] then
			for distance = style.inner_offset - 1, style.inner_offset + style.thickness - 2 do
				out.cells[#out.cells + 1] = {x = o.x + o.direction.x * distance, z = o.z + o.direction.z * distance,
					direction = o.direction,
					depth = wall.style == "roman" and distance - (style.inner_offset - 1) or nil}
			end
		else out.openings[#out.openings + 1] = o end
	end
	return out
end

-- Grade bare openings, then inspect the wall. Ramp changes come last so they
-- win over wall clearance. A failed grade leaves the street ending at the wall
-- (no flat stub). Returns changes, omissions, ramp failures, and the footprint
-- of each graded ramp (for outskirts reservation), then the graded ramps with
-- their node profiles and the gate piers built instead (town_roads.grade).
-- With `close_failed` (walled towns), an opening whose ramp fails has no pier
-- either: the wall is built across it (close_openings).
function M.inspect_graded(wall, ground, region, node_info, protected, close_failed)
	local ramp, failures, footprints, graded, piers, flanks = M.grade_openings(wall.openings, ground, region,
		node_info, protected, close_failed)
	for _, c in ipairs(wall.openings) do c.graded = true end
	-- The flanks of a side street narrowed to its centre columns (#580) are
	-- closed with wall too, but are no failure to report.
	local closing = {}
	for _, f in ipairs(failures) do closing[#closing + 1] = f end
	if #flanks > 0 then closing[#closing + 1] = {columns = flanks} end
	local target = close_failed and #closing > 0 and M.close_openings(wall, closing) or wall
	local changes, omissions = M.inspect(target, ground, region, node_info, protected)
	for _, c in ipairs(ramp) do changes[#changes + 1] = c end
	return changes, omissions, failures, footprints, graded, piers
end

return M
