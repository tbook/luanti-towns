-- Placement of the Roman wall features (issue #549): corner towers, inline
-- towers, gatehouses and posterns around a walled Roman plan (plan.walled).
-- Pure geometry: no core.* dependency, nothing is written.
--
--   local cands = features.candidates(plan, wall, ground, entries, walls)
--
-- What is placed comes from plan.wall_layout (roman_civic_plan.lua, walled
-- variant): the street each gate or postern closes, the asset ids and the one
-- tower spacing number. Everything about an asset (size, passages, which rows
-- are the wall, the end insets) is read from its catalog `wall` metadata, so
-- re-exporting an asset needs no change here.
--
-- Frames. Each side of the boundary rectangle has an outward normal n and the
-- clockwise tangent t = {n.z, -n.x} (the right-hand side facing the wall from
-- inside). `s` is the position along t and `d` the distance beyond the town
-- rectangle (0 is its edge row), so the wall rows are d = 3 .. 5. Assets are
-- exported with their own outward normal (+x for towers and posterns, +z for
-- gatehouses, `diagonal` for the corner); rotating that onto the side's normal
-- gives the rotation, and the clockwise end of a run is the end toward +s.
--
-- Stairwells. Every tower, gatehouse and corner tower has one stairwell on its
-- clockwise side: k = 1 .. STAIRWELL_LENGTH beyond its body wall row, across
-- the three wall rows. Nothing else may stand in it, so each fixed feature
-- reserves that stretch and the inline towers are fitted into what is left.
local function sibling(name)
	local c = rawget(_G, "core")
	if c and c.get_modpath and c.get_current_modname then
		return dofile(c.get_modpath(c.get_current_modname()) .. "/src/" .. name)
	end
	local source = debug.getinfo(1, "S").source:sub(2)
	local root = source:match("^(.*)/src/roman_wall_features.lua$") or "."
	return dofile(root .. "/src/" .. name)
end
local profile = sibling("roman_wall_profile.lua")

local M = {}
M.STAIRWELL_LENGTH = profile.STAIRWELL_LENGTH
-- Free nodes kept between a tower's stairwell and whatever follows it.
M.GAP = 1
-- How far (nodes) an inline tower may slide along the wall to find room.
M.SLIDE = 14

-- Clockwise from north.
local SIDES = {
	{name = "north", n = {x = 0, z = 1}}, {name = "east", n = {x = 1, z = 0}},
	{name = "south", n = {x = 0, z = -1}}, {name = "west", n = {x = -1, z = 0}},
}

local SIDE_X = {east = 1, west = -1}

local function round(v) return math.floor(v + 0.5) end

local function rotate(r, v)
	if r == 0 then return {x = v.x, z = v.z} end
	if r == 90 then return {x = v.z, z = -v.x} end
	if r == 180 then return {x = -v.x, z = -v.z} end
	return {x = -v.z, z = v.x}
end
local function rotation_for(from, to)
	for _, r in ipairs({0, 90, 180, 270}) do
		local v = rotate(r, from)
		if v.x == to.x and v.z == to.z then return r end
	end
end

local function frame(R, side)
	local n = side.n
	local edge = n.x > 0 and R.x2 or n.x < 0 and -R.x1 or n.z > 0 and R.z2 or -R.z1
	return {name = side.name, n = n, t = {x = n.z, z = -n.x}, edge = edge}
end
local function to_world(f, s, d)
	return f.n.x * (f.edge + d) + f.t.x * s, f.n.z * (f.edge + d) + f.t.z * s
end
local function rect_of(f, s_lo, s_hi, d_lo, d_hi)
	local xa, za = to_world(f, s_lo, d_lo)
	local xb, zb = to_world(f, s_hi, d_hi)
	return {x1 = math.min(xa, xb), z1 = math.min(za, zb), x2 = math.max(xa, xb), z2 = math.max(za, zb)}
end
local function s_range(f, r)
	local lo, hi
	for _, x in ipairs({r.x1, r.x2}) do
		for _, z in ipairs({r.z1, r.z2}) do
			local s = x * f.t.x + z * f.t.z
			lo, hi = math.min(lo or s, s), math.max(hi or s, s)
		end
	end
	return lo, hi
end
local function overlap(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end

-- Canonical geometry of a walled asset, from its catalog metadata.
local function asset_geometry(entry, style)
	local w = entry and entry.wall
	if not (w and w.axis and w.inset) then return nil end
	if not (w.outer and w.inner and w.outer > w.inner) then return nil end
	local x_axis = w.axis == "x"
	local g = {
		w = w, entry = entry,
		n0 = x_axis and {x = 1, z = 0} or {x = 0, z = 1},
		run = x_axis and entry.size.z or entry.size.x,
		across = x_axis and entry.size.x or entry.size.z,
	}
	-- Sign of the clockwise tangent along the run's index.
	local t0 = {x = g.n0.z, z = -g.n0.x}
	g.sigma = x_axis and t0.z or t0.x
	-- Distances (beyond the town rectangle) of the footprint's two across edges.
	g.d_lo = style.inner_offset - w.inner
	g.d_hi = g.d_lo + g.across - 1
	g.plane = style.inner_offset + (w.middle - w.inner)
	return g
end

-- The footprint at run position s_lo (the low-s end) on side f.
local function place_run(id, g, f, s_lo, ground)
	local rotation = rotation_for(g.n0, f.n)
	local s_hi = s_lo + g.run - 1
	local r = rect_of(f, s_lo, s_hi, g.d_lo, g.d_hi)
	local y = ground - (g.entry.ground_offset or 0)
	local inset = {cw = g.w.inset.cw or 0, ccw = g.w.inset.ccw or 0}
	local plane_x, plane_z = to_world(f, s_lo, g.plane)
	return {
		asset = id, rotation = rotation, side = f.name,
		min = {x = r.x1, y = y, z = r.z1}, max = {x = r.x2, y = y + g.entry.size.y - 1, z = r.z2},
		direction = {x = f.n.x, z = f.n.z}, inset = inset,
		ground_offset = g.entry.ground_offset or 0,
		wall_plane = f.n.x ~= 0 and {x = plane_x} or {z = plane_z},
		s_lo = s_lo, s_hi = s_hi,
	}
end

-- Run position (low-s end) that puts the run's index `centre` at s = c.
local function low_end(g, c, centre)
	local s0 = round(c - g.sigma * centre)
	return g.sigma > 0 and s0 or s0 - (g.run - 1)
end

-- The corner tower. Its metadata gives the template's own axes: `diagonal` is
-- the outward direction and `middle` the template index, on each axis, of the
-- wall's middle row where the wall meets that face (the authored openings).
-- The middle row stands at distance inner_offset + (thickness - 1) / 2 beyond
-- the town rectangle, so the footprint's distance range on a template axis
-- follows from the index and the axis's outward sign. A template axis lands on
-- the world axis the rotation sends it to.
local function corner_candidate(id, entry, R, d, ground, style)
	local w = entry and entry.wall
	if not (w and w.diagonal and w.middle and entry.size.x == entry.size.z) then return nil end
	local size = entry.size.x
	local rotation = rotation_for(w.diagonal, d)
	if not rotation then return nil end
	local mid = style.inner_offset + math.floor((style.thickness - 1) / 2)
	local function range(axis)
		local sign = w.diagonal[axis]
		local a = mid + sign * (0 - w.middle[axis])
		local b = mid + sign * (size - 1 - w.middle[axis])
		return math.min(a, b), math.max(a, b)
	end
	-- The template axis that becomes the world x axis.
	local x_axis = rotate(rotation, {x = 1, z = 0}).x ~= 0 and "x" or "z"
	local z_axis = x_axis == "x" and "z" or "x"
	local function span(positive, lo_edge, hi_edge, axis)
		local lo, hi = range(axis)
		if positive then return hi_edge + lo, hi_edge + hi end
		return lo_edge - hi, lo_edge - lo
	end
	local x1, x2 = span(d.x > 0, R.x1, R.x2, x_axis)
	local z1, z2 = span(d.z > 0, R.z1, R.z2, z_axis)
	local y = ground - (entry.ground_offset or 0)
	return {
		asset = id, rotation = rotation,
		min = {x = x1, y = y, z = z1}, max = {x = x2, y = y + entry.size.y - 1, z = z2},
		corner = {direction = {x = d.x, z = d.z}}, tower = true,
		inset = {cw = w.inset and w.inset.cw or 0, ccw = w.inset and w.inset.ccw or 0},
		ground_offset = entry.ground_offset or 0,
	}
end

-- A gate or postern closing the exits of one street. A street with an exit on
-- both sides (ring_north) takes one spec per side, `side` = "east" or "west".
-- Returns the candidate and its frame, or nil.
local function exit_candidate(spec, kind, plan, wall, entries, ground, frames, walls, style)
	local g = asset_geometry(entries[spec.asset], style)
	if not g then return nil end
	local street
	for _, s in ipairs(plan.streets) do if s.name == spec.street then street = s end end
	if not street then return nil end
	local openings = {}
	for _, o in ipairs(wall.openings) do
		if o.street == street.id and (not spec.side or o.direction.x == SIDE_X[spec.side]) then
			openings[#openings + 1] = o
		end
	end
	if #openings == 0 then return nil end
	local d = openings[1].direction
	local f
	for _, candidate in ipairs(frames) do
		if candidate.n.x == d.x and candidate.n.z == d.z then f = candidate end
	end
	if not f then return nil end
	local smin, smax
	for _, o in ipairs(openings) do
		local s = o.x * f.t.x + o.z * f.t.z
		smin, smax = math.min(smin or s, s), math.max(smax or s, s)
	end
	-- Centre the passages on the street.
	local pmin, pmax
	for _, p in ipairs(g.w.passages or {}) do
		pmin, pmax = math.min(pmin or p.min, p.min), math.max(pmax or p.max, p.max)
	end
	local centre = pmin and (pmin + pmax) / 2 or (g.run - 1) / 2
	local c = place_run(spec.asset, g, f, low_end(g, (smin + smax) / 2, centre), ground)
	if kind == "postern" then c.postern = true else c.tower = true end
	local first = openings[1]
	c.street, c.kind, c.material, c.street_rect = street.id, first.kind, first.material, first.street_rect
	-- The outside road continues past the footprint. A gate's road is the
	-- narrowed crossing, widened to cover every passage column. A postern's stub
	-- is 4 wide and centred on its door passage (#494), whichever column the
	-- street crossing sits on; `narrow_approach` is the door's own columns, the
	-- fallback when 4 do not fit.
	local s0 = g.sigma > 0 and c.s_lo or c.s_hi
	local lo, hi
	if kind ~= "postern" then
		for _, columns in ipairs(walls.bare_crossings(openings)) do
			for _, o in ipairs(columns) do
				local s = o.x * f.t.x + o.z * f.t.z
				lo, hi = math.min(lo or s, s), math.max(hi or s, s)
			end
			break
		end
	end
	local plo, phi
	for _, p in ipairs(g.w.passages or {}) do
		for _, idx in ipairs({p.min, p.max}) do
			local s = s0 + g.sigma * idx
			lo, hi = math.min(lo or s, s), math.max(hi or s, s)
			plo, phi = math.min(plo or s, s), math.max(phi or s, s)
		end
	end
	local function approach(from, to)
		local list = {}
		for s = from or 0, to or -1 do
			local x, z = to_world(f, s, g.d_hi + 1)
			list[#list + 1] = {x = x, z = z, direction = {x = f.n.x, z = f.n.z},
				material = first.material, pave_surface = true, level_start = kind == "postern" or nil}
		end
		return list
	end
	c.outside_approach = approach(lo, hi)
	if kind == "postern" and plo and phi - plo + 1 == 2 then
		c.narrow_approach = approach(plo, phi)
		c.outside_approach = approach(plo - 1, phi + 1)
	end
	-- Reserve the footprint, the first road nodes and one column either side.
	local r = {x1 = c.min.x, z1 = c.min.z, x2 = c.max.x, z2 = c.max.z}
	for _, a in ipairs(c.outside_approach) do
		for n = 0, 3 do
			local x, z = a.x + a.direction.x * n, a.z + a.direction.z * n
			r.x1, r.x2 = math.min(r.x1, x), math.max(r.x2, x)
			r.z1, r.z2 = math.min(r.z1, z), math.max(r.z2, z)
		end
	end
	if f.n.x ~= 0 then r.z1, r.z2 = r.z1 - 1, r.z2 + 1 else r.x1, r.x2 = r.x1 - 1, r.x2 + 1 end
	c.reserve_rect = r
	-- The exits themselves lie one node outside a postern's footprint (the first
	-- strip beyond the town); the wall inspector must see them as covered too.
	-- Strip between the street's end (distance 0) and a footprint that starts
	-- farther out (a postern): pave it across each passage with the street's
	-- material, so no natural gap lies before a door.
	c.strip = {}
	for _, p in ipairs(g.w.passages or {}) do
		for idx = p.min, p.max do
			for dist = 1, g.d_lo - 1 do
				local x, z = to_world(f, s0 + g.sigma * idx, dist)
				c.strip[#c.strip + 1] = {x = x, z = z, material = first.material}
			end
		end
	end
	c.mask_rects = {}
	for _, o in ipairs(openings) do c.mask_rects[#c.mask_rects + 1] = {x1 = o.x, z1 = o.z, x2 = o.x, z2 = o.z} end
	return c, f, g
end

-- Candidates in priority order: gates, posterns, corner towers, inline towers.
-- `plan` is a walled Roman plan, `wall` its medieval_walls.plan, `walls` the
-- medieval_walls module. `log(message)` is called for anything left out.
function M.candidates(plan, wall, ground, entries, walls, log)
	local layout = plan.wall_layout
	local rects = plan.boundary and plan.boundary.rects
	if not (layout and rects and #rects == 1 and wall and wall.style == "roman") then return {} end
	log = log or function() end
	local R = rects[1]
	local style = walls.STYLES.roman
	local frames, by_name = {}, {}
	for i, side in ipairs(SIDES) do
		frames[i] = frame(R, side)
		by_name[side.name] = frames[i]
	end
	-- Per side: the fixed footprints along s, with the stairwell each carries.
	local items = {north = {}, east = {}, south = {}, west = {}}
	local function add_item(f, c, lo, hi, stair)
		local item = {lo = lo, hi = hi, stair = stair, anchor = c.postern ~= true, c = c}
		if stair then item.b = hi - (c.inset and c.inset.cw or 0) end
		table.insert(items[f.name], item)
	end

	local gates, posterns, corners, towers = {}, {}, {}, {}
	for _, spec in ipairs(layout.gates or {}) do
		local c, f = exit_candidate(spec, "gate", plan, wall, entries, ground, frames, walls, style)
		if c then
			gates[#gates + 1] = c
			add_item(f, c, c.s_lo, c.s_hi, true)
		else log(("towns: %s for %s left out"):format(spec.asset, spec.street)) end
	end
	for _, spec in ipairs(layout.posterns or {}) do
		local c, f = exit_candidate(spec, "postern", plan, wall, entries, ground, frames, walls, style)
		if c then
			posterns[#posterns + 1] = c
			add_item(f, c, c.s_lo, c.s_hi, false)
		else log(("towns: %s for %s left out"):format(spec.asset, spec.street)) end
	end
	-- The corner at the start of a side (in t order) carries its stairwell
	-- onto that side; the corner at its end only occupies it.
	local corner_entry = entries[layout.corner]
	for i, f in ipairs(frames) do
		local prev, nxt = frames[(i + 2) % 4 + 1], frames[i % 4 + 1]
		local ends = {{prev, true}, {nxt, false}}
		for _, e in ipairs(ends) do
			local d = {x = f.n.x + e[1].n.x, z = f.n.z + e[1].n.z}
			local c = corner_candidate(layout.corner, corner_entry, R, d, ground, style)
			if not c then
				log(("towns: %s at a corner left out"):format(tostring(layout.corner)))
			else
				local lo, hi = s_range(f, {x1 = c.min.x, z1 = c.min.z, x2 = c.max.x, z2 = c.max.z})
				if e[2] then
					corners[#corners + 1] = c
					add_item(f, c, lo, hi, true)
				else
					add_item(f, c, lo, hi, false)
				end
			end
		end
	end

	-- A fixed feature whose stairwell would run into the next feature along the
	-- wall, or the one column a gate or postern reserves beside itself (a corner
	-- tower beside a postern), is left stairless: the profile
	-- skips the stairwell and its ground doorway, and the wall walk is reached
	-- from the neighbouring towers through the gallery.
	for _, f in ipairs(frames) do
		for _, item in ipairs(items[f.name]) do
			if item.stair then
				for _, o in ipairs(items[f.name]) do
					local margin = o.c.reserve_rect and 1 or 0
					if o ~= item and o.hi + margin >= item.b + 1 and o.lo - margin <= item.b + M.STAIRWELL_LENGTH then
						item.stair = false
						item.c.stairless = true
						log(("towns: %s at the %s side has no stairwell: no room before the next feature"):format(
							item.c.asset, f.name))
						break
					end
				end
			end
		end
	end

	-- Inline towers, fitted between the fixed features of each side.
	local tower_geo = asset_geometry(entries[layout.tower], style)
	local spacing = layout.tower_spacing or 36
	if tower_geo then
		for _, f in ipairs(frames) do
			local list = items[f.name]
			table.sort(list, function(a, b) return a.lo < b.lo end)
			local anchors = {}
			for _, item in ipairs(list) do if item.anchor then anchors[#anchors + 1] = item end end
			local half = math.floor((tower_geo.run - 1) / 2)
			-- A tower may stand where it overlaps nothing on its side, and where
			-- no stairwell (its own or a neighbour's) runs into another feature.
			local function fits(lo, hi, b)
				for _, o in ipairs(list) do
					if lo <= o.hi + M.GAP and o.lo <= hi + M.GAP then return false end
					if o.hi < lo then
						if o.stair and lo < o.b + M.STAIRWELL_LENGTH + 1 + M.GAP then return false end
					elseif o.lo < b + M.STAIRWELL_LENGTH + 1 + M.GAP then
						return false
					end
				end
				return true
			end
			for i = 1, #anchors - 1 do
				local first, last = anchors[i], anchors[i + 1]
				local c_first, c_last = (first.lo + first.hi) / 2, (last.lo + last.hi) / 2
				local count = math.max(0, round((c_last - c_first) / spacing) - 1)
				for m = 1, count do
					local ideal = round(c_first + (c_last - c_first) * m / (count + 1))
					local placed = false
					for _, slide in ipairs(M.slides()) do
						local c = place_run(layout.tower, tower_geo, f, ideal + slide - half, ground)
						c.tower = true
						local b = c.s_hi - c.inset.cw
						if fits(c.s_lo, c.s_hi, b) then
							towers[#towers + 1] = c
							list[#list + 1] = {lo = c.s_lo, hi = c.s_hi, stair = true, b = b}
							placed = true
							break
						end
					end
					if not placed then
						log(("towns: %s on the %s side left out: no room near s=%d"):format(layout.tower, f.name, ideal))
					end
				end
			end
		end
	else
		log(("towns: %s unavailable; no inline towers"):format(tostring(layout.tower)))
	end

	local out = {}
	for _, list in ipairs({gates, posterns, corners, towers}) do
		for _, c in ipairs(list) do out[#out + 1] = c end
	end
	for _, c in ipairs(out) do c.s_lo, c.s_hi = nil, nil end
	return out
end

-- Pave changes for a feature's strip, on the finished ground. A node that is
-- protected is left alone; anything standing on the strip is cleared.
function M.strip_changes(feature, ground, region, node_info, protected)
	local out = {}
	for _, p in ipairs(feature.strip or {}) do
		if not protected({x = p.x, y = ground, z = p.z}) and p.material then
			local below = ground - 1
			while below > ground - 8 do
				local name = region.get(p.x, below, p.z)
				local info = node_info(name)
				if name ~= "air" and name ~= "ignore" and not (info and not info.walkable) then break end
				if name == "ignore" or protected({x = p.x, y = below, z = p.z}) then break end
				out[#out + 1] = {x = p.x, y = below, z = p.z, name = p.material, param2 = 0}
				below = below - 1
			end
			out[#out + 1] = {x = p.x, y = ground, z = p.z, name = p.material, param2 = 0}
			for y = ground + 1, ground + 2 do
				local name = region.get(p.x, y, p.z)
				if name ~= "air" and name ~= "ignore" and not protected({x = p.x, y = y, z = p.z}) then
					out[#out + 1] = {x = p.x, y = y, z = p.z, name = "air", param2 = 0, clearance = true}
				end
			end
		end
	end
	return out
end

-- Slide offsets 0, +1, -1, +2, -2 ... up to SLIDE.
function M.slides()
	local out = {0}
	for k = 1, M.SLIDE do out[#out + 1] = k; out[#out + 1] = -k end
	return out
end

return M
