-- Towns: pack one street frontage run with touching schematic boxes
-- (ticket #40). Pure Lua 5.1: no core.* calls, no catalog require; the
-- catalog snapshot, seed and obstacles are all injected.
--
-- Usage: local packer = dofile(".../frontage_packer.lua")(geometry)
--        local result = packer.pack{run=, block=, entries=, seed=, occupied=}
--
--   run       one plan.frontage entry: {id, facing = {x,z}, rect = x1,z1,x2,z2}
--             (the one-node-thick block edge row that borders the street)
--   block     the plan.blocks entry {id, rect}; boxes stay wholly inside it
--   entries   catalog.snapshot()-style table id -> {size, entrance}; iterated
--             in sorted id order. Callers filter by role beforehand.
--   seed      integer; the same inputs and seed give the same result
--   occupied  optional list of inclusive rects {x1,z1,x2,z2} to avoid
--             (earlier placements on other faces, landmarks, reservations)
--   corners   optional {lo = bool, hi = bool}: a run end that is a street
--             corner (ticket #127). A corner gets a building flush against it.
--   corner_counts optional {[id] = n}: corner uses per entry so far in the
--             town; read only, lower counts are preferred (ticket #127)
--   no_corner optional {[id] = true}: entries never picked for a corner (they
--             may still fill mid-row) (ticket #127)
--
-- Returns {placements = {...}, unused = {...}, placed_length = n}
--   placements  {building_id, block, frontage, rect, rotation, entrance,
--               corner}
--               rect is the full rotated box (inclusive); entrance is the
--               world {x,z} of the door node from geometry.place; corner is
--               "lo" or "hi" for a corner building, else absent
--   unused      {rect, length} intervals of the run row not covered by any
--               box, in increasing coordinate order
-- Boxes are placed with zero automatic gap, flush against the run row, in a
-- single orientation (front toward run.facing). Buildings are never
-- stretched, cropped or mirrored. A run nothing fits returns no placements
-- and one unused interval covering the run.

return function(geometry)

local M = {}

-- File front is -Z; rotation that turns it toward a facing vector.
local ROTATION = {
	["0,-1"] = 0, ["-1,0"] = 90, ["0,1"] = 180, ["1,0"] = 270,
}

local MOD = 2147483647

-- Filler entries (ticket #499): a candidate at most this wide along the run
-- is only picked when no wider non-filler candidate fits at that position.
local FILLER_MAX_WIDTH = 6
M.FILLER_MAX_WIDTH = FILLER_MAX_WIDTH

-- Infill only (ticket #519): an entry this narrow is kept only when it touches
-- a placed building on both sides of the run, so it never ends a row or sits
-- on a corner. Two of them never touch, so the post-pass needs one sweep.
local INFILL_ONLY_MAX_WIDTH = 3
M.INFILL_ONLY_MAX_WIDTH = INFILL_ONLY_MAX_WIDTH
-- Chance (1 in this many) of taking a mid-row infill slot after a wider building.
local INFILL_CHANCE = 4
M.INFILL_CHANCE = INFILL_CHANCE

-- Corner lots (ticket #127): an entry with end_lot "+x" has an open side on
-- its file +X, so it suits the corner end that this side faces. World
-- direction of file +X for each rotation (matches geometry.place's front for
-- an entrance with facing "+X").
local FILE_PLUS_X = {
	[0] = {x = 1, z = 0}, [90] = {x = 0, z = -1},
	[180] = {x = -1, z = 0}, [270] = {x = 0, z = 1},
}

local function keep(list, pred)
	local out = {}
	for _, x in ipairs(list) do
		if pred(x) then out[#out + 1] = x end
	end
	return out
end

local function new_rng(seed)
	local s = seed % MOD
	for _ = 1, 8 do s = (s * 48271 + 1013904223) % MOD end
	return function(n) -- uniform integer in [1, n]
		s = (s * 48271 + 1013904223) % MOD
		return 1 + math.floor(s * n / MOD)
	end
end

local function intersects(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end

-- Clearance occupies the sides and rear of a building, keeping the street
-- face available for its entrance. The schematic rect remains unchanged.
local function reserved_rect(rect, front, clearance)
	if not clearance or clearance <= 0 then return rect end
	local r = {x1 = rect.x1, z1 = rect.z1, x2 = rect.x2, z2 = rect.z2}
	if front.x ~= 0 then
		r.z1, r.z2 = r.z1 - clearance, r.z2 + clearance
		if front.x < 0 then r.x2 = r.x2 + clearance else r.x1 = r.x1 - clearance end
	else
		r.x1, r.x2 = r.x1 - clearance, r.x2 + clearance
		if front.z < 0 then r.z2 = r.z2 + clearance else r.z1 = r.z1 - clearance end
	end
	return r
end

M.reserved_rect = reserved_rect

local function is_rect(r)
	return type(r) == "table" and type(r.x1) == "number" and type(r.z1) == "number"
		and type(r.x2) == "number" and type(r.z2) == "number"
		and r.x1 <= r.x2 and r.z1 <= r.z2
end

local function valid_entry(e)
	if type(e) ~= "table" then return false end
	local s, en = e.size, e.entrance
	return type(s) == "table" and type(en) == "table"
		and type(s.x) == "number" and type(s.y) == "number" and type(s.z) == "number"
		and s.x >= 1 and s.z >= 1 and s.x == math.floor(s.x) and s.z == math.floor(s.z)
		and type(en.x) == "number" and en.x >= 0 and en.x < s.x
end

function M.pack(args)
	assert(type(args) == "table", "frontage_packer: args table required")
	local run, block, entries = args.run, args.block, args.entries
	assert(type(run) == "table" and is_rect(run.rect) and type(run.facing) == "table",
		"frontage_packer: malformed run")
	assert(type(block) == "table" and is_rect(block.rect), "frontage_packer: malformed block")
	assert(type(entries) == "table", "frontage_packer: entries required")
	local seed = args.seed
	assert(type(seed) == "number" and seed == math.floor(seed), "frontage_packer: integer seed required")
	local rotation = ROTATION[run.facing.x .. "," .. run.facing.z]
	assert(rotation, "frontage_packer: facing must be an axis unit vector")
	local r, br = run.rect, block.rect
	assert(r.x1 == r.x2 or r.z1 == r.z2, "frontage_packer: run must be one node thick")

	local occupied = {}
	for _, o in ipairs(args.occupied or {}) do
		assert(is_rect(o), "frontage_packer: malformed occupied rect")
		occupied[#occupied + 1] = o
	end

	local ids = {}
	for id, e in pairs(entries) do
		if valid_entry(e) then ids[#ids + 1] = id end
	end
	table.sort(ids)

	-- Along-run axis: x for faces on a z edge, else z.
	local along_x = run.facing.z ~= 0
	local lo = along_x and r.x1 or r.z1
	local hi = along_x and r.x2 or r.z2
	local fx, fz = run.facing.x, run.facing.z
	-- The end an "+x" building's open side faces (ticket #127).
	local plus_vec = FILE_PLUS_X[rotation]
	local plus_side = (along_x and plus_vec.x or plus_vec.z) > 0 and "hi" or "lo"

	-- Box rect for a width/depth starting at coordinate c along the run.
	local function box(c, w, d)
		if along_x then
			if fz < 0 then return {x1 = c, x2 = c + w - 1, z1 = r.z1, z2 = r.z1 + d - 1} end
			return {x1 = c, x2 = c + w - 1, z1 = r.z2 - d + 1, z2 = r.z2}
		end
		if fx < 0 then return {x1 = r.x1, x2 = r.x1 + d - 1, z1 = c, z2 = c + w - 1} end
		return {x1 = r.x2 - d + 1, x2 = r.x2, z1 = c, z2 = c + w - 1}
	end

	local function free(b, reserve)
		if reserve.x1 < br.x1 or reserve.x2 > br.x2 or reserve.z1 < br.z1 or reserve.z2 > br.z2 then return false end
		for _, o in ipairs(occupied) do
			if intersects(reserve, o) then return false end
		end
		return true
	end

	local rng = new_rng(seed)
	local counts = args.corner_counts or {}
	local picks = {}
	local last = nil -- pick placed at the previous cursor, while the run is unbroken
	-- Last node the fill may use: the hi corner building (if any) moves it in.
	local top = hi

	-- Candidate for entry id with its box at cursor at, or nil if it does not fit.
	local function candidate(at, id)
		local s = entries[id].size
		-- Rotation turns file X into the run axis whatever the facing,
		-- so width along the run is always s.x and depth is s.z.
		local w, d = s.x, s.z
		if at + w - 1 > top then return nil end
		local b = box(at, w, d)
		local reserve = reserved_rect(b, run.facing, entries[id].clearance)
		if not free(b, reserve) then return nil end
		return {id = id, rect = b, reserved_rect = reserve, w = w,
			end_lot = entries[id].end_lot}
	end

	-- True when an entry wider than the infill limit fits with its box at at.
	local function wide_fits(at)
		for _, id in ipairs(ids) do
			local cand = candidate(at, id)
			if cand and cand.w > INFILL_ONLY_MAX_WIDTH then return true end
		end
		return false
	end

	-- Corner buildings (ticket #127): a building flush against a corner end,
	-- chosen by the variety rules before the fill. Tiers, best first: end_lot
	-- buildings facing this end, other buildings, "+x" buildings facing the
	-- other way, then fillers wider than the infill limit. Lowest count wins
	-- within a tier, a matching "+x" is preferred, then uniform random. The id
	-- used at the other end of this run is avoided when another one fits.
	local function corner_pick(side, avoid)
		local tiers = {{}, {}, {}, {}}
		for _, id in ipairs(ids) do
			local e = entries[id]
			local w = e.size.x
			local at = side == "lo" and lo or hi - w + 1
			local barred = args.no_corner and args.no_corner[id]
			local cand = not barred and at >= lo and candidate(at, id)
			if cand and cand.w > INFILL_ONLY_MAX_WIDTH then
				cand.plus = e.end_lot == "+x"
				local t
				if e.end_lot == "any" or (e.end_lot == "+x" and side == plus_side) then
					t = 1
				elseif e.end_lot == "+x" and cand.w > FILLER_MAX_WIDTH then
					t = 3
				elseif cand.w > FILLER_MAX_WIDTH then
					t = 2
				else
					t = 4
				end
				tiers[t][#tiers[t] + 1] = cand
			end
		end
		local function best(list)
			local low = math.huge
			for _, x in ipairs(list) do low = math.min(low, counts[x.id] or 0) end
			local out = keep(list, function(x) return (counts[x.id] or 0) == low end)
			local plus = keep(out, function(x) return x.plus end)
			if #plus > 0 then out = plus end
			return out[rng(#out)]
		end
		for _, t in ipairs(tiers) do
			local list = keep(t, function(x) return x.id ~= avoid end)
			if #list > 0 then return best(list) end
		end
		for _, t in ipairs(tiers) do
			if #t > 0 then return best(t) end
		end
		return nil
	end

	local corners = args.corners or {}
	local lo_pick, hi_pick = nil, nil
	if corners.lo then lo_pick = corner_pick("lo") end
	if lo_pick then
		lo_pick.corner, lo_pick.touch_prev = "lo", false
		picks[#picks + 1] = lo_pick
		occupied[#occupied + 1] = lo_pick.reserved_rect
		last = lo_pick
	end
	if corners.hi then
		hi_pick = corner_pick("hi", lo_pick and lo_pick.id)
		if hi_pick then
			hi_pick.corner = "hi"
			occupied[#occupied + 1] = hi_pick.reserved_rect
			top = (along_x and hi_pick.rect.x1 or hi_pick.rect.z1) - 1
		end
	end

	local c = lo_pick and (along_x and lo_pick.rect.x2 or lo_pick.rect.z2) + 1 or lo
	while c <= top do -- every pass advances c by at least one node
		local cands, fillers, plus = {}, {}, {}
		for _, id in ipairs(ids) do
			local cand = candidate(c, id)
			if cand then
				local list = cand.w <= FILLER_MAX_WIDTH and fillers
					or (cand.end_lot == "+x" and plus) or cands
				list[#list + 1] = cand
			end
		end
		local pick = nil
		-- Occasional mid-row infill (ticket #519): after a wider building, an
		-- infill-only entry may be picked even though wider ones fit. Only when
		-- a wider entry also fits right after it, so it does not end the row.
		-- The hi corner building counts as that wider entry (ticket #127).
		if last and last.w > INFILL_ONLY_MAX_WIDTH then
			local infill = keep(fillers, function(x)
				return x.w <= INFILL_ONLY_MAX_WIDTH
					and (wide_fits(c + x.w) or (hi_pick ~= nil and c + x.w == top + 1))
			end)
			if #infill > 0 and rng(INFILL_CHANCE) == 1 then
				pick = infill[rng(#infill)]
			end
		end
		if not pick then
			-- "+x" buildings are mid-row only when no other non-filler fits (ticket #127).
			if #cands == 0 then cands = plus end
			-- Fillers only when no non-filler fits here. With no fillers in the
			-- pool this is the plain uniform pick over cands, as before. Infill-only
			-- entries are never a fallback (ticket #519): they are picked only by the
			-- mid-row branch above, so a pick here is never dropped by the post-pass.
			if #cands == 0 then
				cands = keep(fillers, function(x) return x.w > INFILL_ONLY_MAX_WIDTH end)
			end
			-- No identical neighbour (ticket #519) unless it is the only fit. The
			-- hi corner building is a neighbour too when this pick ends at top.
			if last or hi_pick then
				local other = keep(cands, function(x)
					if last and x.id == last.id then return false end
					return not (hi_pick and c + x.w - 1 == top and x.id == hi_pick.id)
				end)
				if #other > 0 then cands = other end
			end
			if #cands > 0 then pick = cands[rng(#cands)] end
		end
		if not pick then
			last = nil
			c = c + 1
		else
			pick.touch_prev = last ~= nil
			picks[#picks + 1] = pick
			occupied[#occupied + 1] = pick.reserved_rect
			last = pick
			c = c + pick.w
		end
	end
	if hi_pick then
		hi_pick.touch_prev = last ~= nil
		picks[#picks + 1] = hi_pick
	end

	-- Infill post-pass: an infill-only entry needs a touching building on both
	-- sides, otherwise it is dropped and its space stays unused.
	local kept = {}
	for i, p in ipairs(picks) do
		local nxt = picks[i + 1]
		local infill_ok = p.touch_prev and nxt ~= nil and nxt.touch_prev
		if p.w > INFILL_ONLY_MAX_WIDTH or infill_ok then kept[#kept + 1] = p end
	end

	local placements, unused = {}, {}
	local placed_length = 0
	local cur = lo
	local function add_gap(upto)
		if cur <= upto then
			local rect = along_x
				and {x1 = cur, x2 = upto, z1 = r.z1, z2 = r.z2}
				or {x1 = r.x1, x2 = r.x2, z1 = cur, z2 = upto}
			unused[#unused + 1] = {rect = rect, length = upto - cur + 1}
		end
	end
	for _, pick in ipairs(kept) do
		local g = geometry.place(entries[pick.id], {x = pick.rect.x1, y = 0, z = pick.rect.z1}, rotation)
		placements[#placements + 1] = {
			building_id = pick.id, block = block.id, frontage = run.id,
			rect = pick.rect, reserved_rect = pick.reserved_rect, rotation = rotation,
			entrance = {x = g.entrance.x, z = g.entrance.z}, corner = pick.corner,
		}
		local a1 = along_x and pick.rect.x1 or pick.rect.z1
		local a2 = along_x and pick.rect.x2 or pick.rect.z2
		add_gap(a1 - 1)
		placed_length = placed_length + pick.w
		cur = a2 + 1
	end
	add_gap(hi)

	return {placements = placements, unused = unused, placed_length = placed_length}
end

return M

end
