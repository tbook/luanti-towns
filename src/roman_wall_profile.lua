-- Roman wall geometry (#547). Pure functions over plain tables; the wall
-- planner and inspector in medieval_walls.lua call these when wall.style is
-- "roman". Heights are offsets from the planner ground g.
--
-- A Roman wall is three rows thick (depth 0 inner face, 1 middle, 2 outer):
--   g, g+1         smooth stone plinth (visible)
--   below g        stone brick foundation, where the wall is carried down
--                  to low ground (as in medieval walls)
--   g+2, g+3       mottled sandstone
--   g+4            brick band, plain brick blocks
--   g+5, g+6       mottled sandstone; the middle row is the gallery (air)
--   g+7            sandstone cap, the walk is stood on at g+8
--   g+8            merlons on the outer row only, 2 on and 1 off
local M = {}

M.ENVELOPE_TOP = 8
M.FOUNDATION = "mcl_core:stone_smooth" -- visible plinth at g and g+1
M.STONE_BRICK = "mcl_core:stonebrick" -- same node as medieval walls' BRICK; fill below g
M.PLAIN = "mcl_core:sandstone"
M.SMOOTH = "mcl_core:sandstonesmooth"
M.SMOOTH2 = "mcl_core:sandstonesmooth2"
M.BRICK = "mcl_core:brick_block"
M.STAIR = "mcl_stairs:stair_brick_block"
M.TORCH = "mcl_torches:torch_wall"
M.NODES = {M.FOUNDATION, M.STONE_BRICK, M.PLAIN, M.SMOOTH, M.SMOOTH2, M.BRICK, M.STAIR, M.TORCH}

-- Mottling weights, from the TownsWorkshop sample. Tune in #550.
M.MOTTLE_SMOOTH2, M.MOTTLE_SMOOTH, M.MOTTLE_PLAIN = 58, 32, 9
-- Merlons along the outer face: 1 is a merlon, repeating along the wall.
M.MERLON_PATTERN = {1, 1, 0}
-- Heights above g where someone stands: tower level 1, tower level 2 (the
-- gallery floor is one lower), and the walk on the cap.
M.L1_STAND, M.L2_STAND, M.WALK_STAND = 1, 5, 8
M.TORCH_SPACING = 8
-- Wallmounted param2 of a torch fixed to the wall on the given outer normal.
local TORCH_PARAM2 = {["1:0"] = 2, ["-1:0"] = 3, ["0:1"] = 4, ["0:-1"] = 5}

local PLINTH = 1
local BAND = 4
local GALLERY_BOTTOM, GALLERY_TOP = 5, 6
local CAP = M.WALK_STAND - 1
local MERLON = M.WALK_STAND

-- 2^26 - 5 is prime; squares stay below 2^52, exact in a double.
local MODULUS = 67108859
local function wrap(v) return v % 1048576 end

-- Deterministic position hash in [0, MODULUS). Each coordinate is folded in
-- and then squared, a nonlinear step, so neighbouring positions are
-- effectively independent (a purely affine hash makes stripes).
local function mix(h)
	h = (h * h + 40503 * h + 12345) % MODULUS
	h = (h * h + 9973) % MODULUS
	return h
end
local function hash(seed, x, y, z)
	local h = mix((wrap(seed) * 2654435 + 12345) % MODULUS)
	for _, v in ipairs({x, y, z}) do
		h = mix((h + wrap(v) * 7919 + 1) % MODULUS)
	end
	return mix(h)
end

-- The sandstone at a position: mostly smooth2, some smooth, a little plain.
function M.mottle(seed, x, y, z)
	local total = M.MOTTLE_SMOOTH2 + M.MOTTLE_SMOOTH + M.MOTTLE_PLAIN
	local r = hash(seed, x, y, z) % total
	if r < M.MOTTLE_SMOOTH2 then return M.SMOOTH2 end
	if r < M.MOTTLE_SMOOTH2 + M.MOTTLE_SMOOTH then return M.SMOOTH end
	return M.PLAIN
end

-- Nodes of one wall column (cell c) from `bottom` up. Each entry is
-- {x, y, z, name, param2}. The gallery in the middle row is left as air.
function M.column(c, ground, bottom, seed)
	local out = {}
	local function add(y, name) out[#out + 1] = {x = c.x, y = y, z = c.z, name = name, param2 = 0} end
	for y = bottom, ground - 1 do add(y, M.STONE_BRICK) end
	for y = math.max(bottom, ground), ground + PLINTH do add(y, M.FOUNDATION) end
	for y = math.max(bottom, ground + PLINTH + 1), ground + MERLON do
		local h = y - ground
		if h == BAND then add(y, M.BRICK)
		elseif h == CAP then add(y, M.PLAIN)
		elseif h == MERLON then
			-- Outer row only. The pattern runs along the wall; a corner
			-- square always keeps its merlon.
			local d = c.direction
			local along = d.x ~= 0 and c.z or c.x
			if c.depth == 2 and (c.corner or M.MERLON_PATTERN[along % #M.MERLON_PATTERN + 1] == 1) then
				add(y, M.PLAIN)
			end
		elseif h >= GALLERY_BOTTOM and h <= GALLERY_TOP and c.depth == 1 then
			-- gallery
		else add(y, M.mottle(seed, c.x, y, c.z)) end
	end
	return out
end

local FACEDIR = {["0:1"] = 0, ["1:0"] = 1, ["0:-1"] = 2, ["-1:0"] = 3}

-- Stairwell, middle row. For each k (1 at the tower's clockwise face): a = air,
-- s = stair, f = mottled fill, by height above g. Anything unlisted keeps the
-- curtain profile. A player steps up half a node at a time with a box 1.8 tall
-- that still overlaps the column behind, so the column before each step, and
-- the stair itself, need 3 free nodes above the surface (2 elsewhere): the
-- column before a flight's first step and every step that has a higher one
-- after it. The gallery is only 2 high, so the last step of the lower flight
-- (which arrives level with the gallery) keeps its 2.
--
-- k=1,2 are plain tunnel and gallery, so the cap stays whole beside the tower
-- and there is room to walk round the opening in the walk. The upper stair
-- climbs from the gallery over k=4..6 to the walk, its approach (k=3) and
-- steps opening the cap. The lower tunnel is flat for k=1..5 and climbs over
-- k=6..9 to the gallery, its headroom cut through the band and under the
-- upper flight's fill.
local STAIRWELL = {
	[1] = {a = {1, 2, 5, 6}},
	[2] = {a = {1, 2, 5, 6}},
	[3] = {a = {1, 2, 5, 6, 7}},
	[4] = {a = {1, 2, 6, 7}, s = {5}},
	[5] = {a = {1, 2, 3, 7}, f = {5}, s = {6}},
	[6] = {a = {2, 3, 4}, f = {5, 6}, s = {1, 7}},
	[7] = {a = {3, 4, 5}, f = {6}, s = {2}},
	[8] = {a = {4, 5, 6}, s = {3}},
	[9] = {s = {4}},
}
M.STAIRWELL_LENGTH = #STAIRWELL

local function has(list, h)
	for _, v in ipairs(list or {}) do if v == h then return true end end
	return false
end
local function vk(x, y, z) return x .. ":" .. y .. ":" .. z end
local function key(x, z) return x .. ":" .. z end

-- Shared state for the post passes. `written` maps a voxel key to its change
-- (non-air wall nodes); edits mutate those changes and append new ones to
-- `out`.
local function context(wall, ground, written, protected)
	local ctx = {wall = wall, ground = ground, written = written, protected = protected,
		out = {}, filled = {}, cells = {}, features = {}, roads = {}, inset = {}}
	for _, c in ipairs(wall.cells) do
		if c.depth then ctx.cells[key(c.x, c.z)] = c end
	end
	for _, r in ipairs(wall.feature_footprints or {}) do
		for x = r.x1, r.x2 do for z = r.z1, r.z2 do ctx.features[key(x, z)] = true end end
	end
	for _, o in ipairs(wall.openings or {}) do
		for n = 0, 3 do ctx.roads[key(o.x + o.direction.x * n, o.z + o.direction.z * n)] = true end
	end
	return ctx
end

-- A cell counts as built when its cap is written.
local function built(ctx, c)
	return c ~= nil and ctx.written[vk(c.x, ctx.ground + CAP, c.z)] ~= nil
end

-- Set a node. A voxel the wall already wrote is edited in place, otherwise a
-- new change is appended unless the voxel is protected. Returns success.
local function put(ctx, x, y, z, name, param2, force)
	local k = vk(x, y, z)
	local have = ctx.written[k]
	if have then
		have.name, have.param2 = name, param2 or 0
		if name == "air" then ctx.written[k] = nil end
		return true
	end
	if name == "air" and not force then return true end
	-- `force` marks a feature's own volume, which was inspected with the feature.
	if not force and ctx.protected({x = x, y = y, z = z}) then return false end
	local change = {x = x, y = y, z = z, name = name, param2 = param2 or 0}
	ctx.out[#ctx.out + 1] = change
	if name ~= "air" then ctx.written[k] = change end
	return true
end

-- Fill a built middle cell's gallery with sandstone so it ends in solid wall.
local function fill_gallery(ctx, c, seed)
	local ok = true
	for y = ctx.ground + GALLERY_BOTTOM, ctx.ground + GALLERY_TOP do
		ok = put(ctx, c.x, y, c.z, M.mottle(seed, c.x, y, c.z)) and ok
	end
	ctx.filled[key(c.x, c.z)] = true
	return ok
end

-- Steps 1 and 2: the gallery never opens onto a void. A middle cell whose
-- inner or outer sibling is missing (partial station), or whose neighbour
-- along the wall is an opening or an omission, is filled solid. Wall features
-- end the gallery themselves, so footprints are left alone.
local function seal(ctx, seed)
	local cells = {}
	for _, c in ipairs(ctx.wall.cells) do
		if c.depth == 1 and built(ctx, c) then cells[#cells + 1] = c end
	end
	local function present(x, z, depth)
		if ctx.features[key(x, z)] then return true end
		local n = ctx.cells[key(x, z)]
		return n ~= nil and n.depth == depth and built(ctx, n)
	end
	local seal_list = {}
	for _, c in ipairs(cells) do
		local d = c.direction
		local missing = not present(c.x - d.x, c.z - d.z, 0) or not present(c.x + d.x, c.z + d.z, 2)
		local ends
		if c.corner then ends = {{c.x - d.x, c.z}, {c.x, c.z - d.z}}
		elseif d.x ~= 0 then ends = {{c.x, c.z - 1}, {c.x, c.z + 1}}
		else ends = {{c.x - 1, c.z}, {c.x + 1, c.z}} end
		for _, e in ipairs(ends) do
			if not present(e[1], e[2], 1) then missing = true end
		end
		if missing then seal_list[#seal_list + 1] = c end
	end
	for _, c in ipairs(seal_list) do fill_gallery(ctx, c, seed) end
end

-- The runs a tower attaches to: {m = wall normal, s = +1 clockwise side, -1
-- counter-clockwise side}. A corner tower's clockwise side is the run with
-- the x normal when its diagonal is NE or SW, otherwise the z normal.
local function runs_of(p)
	if p.corner and p.corner.direction then
		local d = p.corner.direction
		local mx, mz = {x = d.x, z = 0}, {x = 0, z = d.z}
		local cw, ccw = mz, mx
		if d.x == d.z then cw, ccw = mx, mz end
		return {{m = cw, s = 1}, {m = ccw, s = -1}}
	elseif p.direction and (p.direction.x == 0 or p.direction.z == 0) then
		return {{m = p.direction, s = 1}, {m = p.direction, s = -1}}
	end
	return {}
end

-- The gallery voxels at k must still be open unless the stairwell fills them.
local function stairwell_fits(ctx, mid, t, seed)
	local g = ctx.ground
	local plan = {}
	for k = 1, #STAIRWELL do
		local spec = STAIRWELL[k]
		local x, z = mid.x + (k - 1) * t.x, mid.z + (k - 1) * t.z
		for r = -1, 1 do
			local c = ctx.cells[key(x + r * ctx.m.x, z + r * ctx.m.z)]
			if not (c and c.depth == r + 1 and not c.corner and c.direction.x == ctx.m.x
					and c.direction.z == ctx.m.z and built(ctx, c))
					or (ctx.features[key(c.x, c.z)] and not ctx.inset[key(c.x, c.z)])
					or ctx.roads[key(c.x, c.z)] then
				return nil
			end
		end
		for h = GALLERY_BOTTOM, GALLERY_TOP do
			if not has(spec.f, h) and ctx.written[vk(x, g + h, z)] then return nil end
		end
		for _, h in ipairs(spec.a or {}) do
			if h < GALLERY_BOTTOM or h > GALLERY_TOP then
				if not ctx.written[vk(x, g + h, z)] then return nil end
			end
		end
		for _, h in ipairs(spec.s or {}) do plan[#plan + 1] = {x, g + h, z, "s"} end
		for _, h in ipairs(spec.f or {}) do plan[#plan + 1] = {x, g + h, z, "f"} end
		for _, h in ipairs(spec.a or {}) do plan[#plan + 1] = {x, g + h, z, "a"} end
	end
	for _, v in ipairs(plan) do
		if v[4] ~= "a" and not ctx.written[vk(v[1], v[2], v[3])]
				and ctx.protected({x = v[1], y = v[2], z = v[3]}) then
			return nil
		end
	end
	return plan
end

local function doorway(ctx, x, z, bottom)
	for y = ctx.ground + bottom, ctx.ground + bottom + 1 do put(ctx, x, y, z, "air", 0, true) end
end

-- The generator owns a feature's inset rows below its roof ring: rewrite the
-- three wall rows there with the curtain profile (gallery included), whatever
-- the template left. Rows are cu = edge - j for j = 0 .. n-1 along u.
local function rewrite_inset(ctx, c0, u, m, n, seed)
	local g = ctx.ground
	for j = 1, n do
		for r = -1, 1 do
			local x, z = c0.x - j * u.x + r * m.x, c0.z - j * u.z + r * m.z
			local cell = {x = x, z = z, direction = m, depth = r + 1}
			local nodes = {}
			for _, nd in ipairs(M.column(cell, g, g + 1, seed)) do nodes[nd.y] = nd end
			for y = g + 1, g + M.WALK_STAND do
				local nd = nodes[y]
				put(ctx, x, y, z, nd and nd.name or "air", 0, true)
			end
			ctx.cells[key(x, z)] = cell
			ctx.inset[key(x, z)] = true
		end
	end
end

-- Step 3: stairwells and doorways for tower placements.
--
-- Placement contract (#549): {min, max, direction or corner = {direction},
-- tower = true for towers and gates (postern = true for posterns, see
-- rewrite_postern), inset = {cw = n, ccw = n}}. `inset` is
-- the number of footprint rows, measured along the wall run at each end,
-- beyond the tower's body wall (1 thick); default 0. With t the clockwise
-- tangent and e the footprint's last row along t, the body wall row is
-- b = e - inset.cw * t. Doorways are cut in b (middle row only), stairwell
-- station k = 1 is b + t, so stations 1 .. inset fall inside the footprint.
-- The counter-clockwise side is the same with inset.ccw: its L2 doorway is in
-- the body wall row. Inset rows are rewritten with the curtain profile first.
-- A postern ({min, max, direction, postern = true}) supplies only g+1..g+4
-- (passage, doors, band). The generator owns g+5..g+8 over its whole
-- footprint: all three rows are rewritten with the curtain column, so the
-- gallery runs on over it. The geometry comes from the footprint alone. The
-- gallery is sealed solid at a footprint end whose neighbouring wall column is
-- missing or omitted, so it never opens onto a void (a neighbouring feature
-- footprint closes it itself). Posterns get no doorways or stairwell. A tower
-- with stairless = true keeps its L2 doorway but gets no stairwell.
local function rewrite_postern(ctx, p, seed)
	local m = p.direction
	if not (m and (m.x == 0 or m.z == 0)) then return end
	local g = ctx.ground
	local function cm(q) return q.x * m.x + q.z * m.z end
	local lo, hi = math.min(cm(p.min), cm(p.max)), math.max(cm(p.min), cm(p.max))
	-- Middle row: the planned wall row inside the footprint's span, or the
	-- centre of a three-deep footprint.
	local mid
	for _, c in ipairs(ctx.wall.cells) do
		if c.depth == 1 and not c.corner and c.direction.x == m.x and c.direction.z == m.z
				and cm(c) >= lo and cm(c) <= hi then
			mid = cm(c)
			break
		end
	end
	if not mid and hi - lo == 2 then mid = lo + 1 end
	if not mid then return end
	-- Tangent range of the footprint.
	local axis_x = m.x == 0
	local first = axis_x and p.min.x or p.min.z
	local last = axis_x and p.max.x or p.max.z
	local function pos(a, r)
		local n = (mid + r) * (m.x ~= 0 and m.x or m.z)
		if axis_x then return a, n end
		return n, a
	end
	local function end_open(a, step)
		local x, z = pos(a + step, 0)
		if ctx.features[key(x, z)] then return true end
		local c = ctx.cells[key(x, z)]
		return c ~= nil and c.depth == 1 and built(ctx, c)
	end
	local seal_first = not end_open(first, -1)
	local seal_last = not end_open(last, 1)
	for a = first, last do
		for r = -1, 1 do
			local x, z = pos(a, r)
			local nodes = {}
			for _, nd in ipairs(M.column({x = x, z = z, direction = m, depth = r + 1}, g, g + 5, seed)) do
				nodes[nd.y] = nd
			end
			local sealed = r == 0 and ((a == first and seal_first) or (a == last and seal_last))
			for y = g + 5, g + M.WALK_STAND do
				local name = nodes[y] and nodes[y].name or "air"
				if sealed and y <= g + GALLERY_TOP then name = M.mottle(seed, x, y, z) end
				put(ctx, x, y, z, name, 0, true)
			end
		end
	end
end

local function carve_towers(ctx, placements, seed)
	for _, p in ipairs(placements or {}) do
		if p.postern and not p.tower and p.min and p.max then
			rewrite_postern(ctx, p, seed)
		elseif p.tower and p.min and p.max then
			for _, run in ipairs(runs_of(p)) do
				local m = run.m
				local t = {x = m.z, z = 0 - m.x}
				local u = {x = run.s * t.x, z = run.s * t.z}
				local function cu(q) return q.x * u.x + q.z * u.z end
				local function cm(q) return q.x * m.x + q.z * m.z end
				local edge = math.max(cu(p.min), cu(p.max))
				local lo, hi = math.min(cm(p.min), cm(p.max)), math.max(cm(p.min), cm(p.max))
				-- c0: the first real middle cell beyond the footprint.
				local c0
				for _, c in ipairs(ctx.wall.cells) do
					if c.depth == 1 and not c.corner and c.direction.x == m.x and c.direction.z == m.z
							and cu(c) == edge + 1 and cm(c) >= lo and cm(c) <= hi then
						c0 = c
						break
					end
				end
				if c0 and built(ctx, c0) then
					local n = (p.inset and (run.s == 1 and p.inset.cw or p.inset.ccw)) or 0
					local g = ctx.ground
					local open = not ctx.filled[key(c0.x, c0.z)]
						and not ctx.written[vk(c0.x, g + GALLERY_BOTTOM, c0.z)]
					rewrite_inset(ctx, c0, u, m, n, seed)
					if open then
						local bx, bz = c0.x - (n + 1) * u.x, c0.z - (n + 1) * u.z
						doorway(ctx, bx, bz, M.L2_STAND)
						if run.s == 1 and not p.stairless then
							ctx.m = m
							local mid = {x = c0.x - n * u.x, z = c0.z - n * u.z}
							local plan = stairwell_fits(ctx, mid, t, seed)
							if plan then
								local p2 = FACEDIR[t.x .. ":" .. t.z]
								for _, v in ipairs(plan) do
									local x, y, z, op = v[1], v[2], v[3], v[4]
									if op == "s" then put(ctx, x, y, z, M.STAIR, p2)
									elseif op == "f" then put(ctx, x, y, z, M.mottle(seed, x, y, z))
									else put(ctx, x, y, z, "air", 0) end
								end
								doorway(ctx, bx, bz, M.L1_STAND)
							end
						end
					end
				end
			end
		end
	end
end

-- Step 4: a wall torch at g+6 in the middle row every TORCH_SPACING along
-- straight runs, fixed to the outer row.
local function torches(ctx)
	local g = ctx.ground
	for _, c in ipairs(ctx.wall.cells) do
		if c.depth == 1 and not c.corner and built(ctx, c) then
			local d = c.direction
			local along = d.x ~= 0 and c.z or c.x
			local outer = ctx.cells[key(c.x + d.x, c.z + d.z)]
			if along % M.TORCH_SPACING == 0 and built(ctx, outer)
					and not ctx.written[vk(c.x, g + GALLERY_TOP, c.z)] then
				put(ctx, c.x, g + GALLERY_TOP, c.z, M.TORCH, TORCH_PARAM2[d.x .. ":" .. d.z])
			end
		end
	end
end

-- Stairwells and doorways for tower placements ({min, max, direction or
-- corner = {direction}, tower = true, inset = {cw, ccw}}), on their own. `written` maps
-- voxel keys to the wall's non-air changes; returns new changes and edits
-- written changes in place.
--
-- WRITE ORDER: doorways, inset rows and postern roofs are forced writes into a
-- feature's own volume. They skip protection (the feature was inspected with
-- its template) and they overwrite whatever the template put there, so the
-- wall changes returned by inspect for a wall with `placed_features` must be
-- applied AFTER the feature templates are placed; applied before, the
-- template would erase them.
function M.carve(wall, placements, ground, written, protected)
	local ctx = context(wall, ground, written, protected)
	carve_towers(ctx, placements, wall.seed or 0)
	return ctx.out
end

-- All the passes that look past a single column (see the write-order note on
-- carve: apply the result after the feature templates), in order: fill partial
-- stations, seal gallery ends, stairwells and doorways, torches.
function M.finish(wall, ground, written, protected, placements)
	local ctx = context(wall, ground, written, protected)
	local seed = wall.seed or 0
	seal(ctx, seed)
	carve_towers(ctx, placements, seed)
	torches(ctx)
	return ctx.out
end

return M
