-- Colonnade along a Roman principal street (issue #342). Pure Lua, no core.*
-- dependency. The positions and materials are data in src/roman_civic_plan.lua
-- (the `colonnade` table); this module draws the pattern from them.
--
--   local nodes = colonnade.nodes(spec, half)
--
-- Returns a list of {at, l, dy, name, param2}: `at` is nodes outward from the
-- forum edge (as for arm positions), `l` the column across the street (the
-- street spans -half .. half-1, so its kerbs are -half and half-1), `dy` the
-- height above the ground level g. Each cell is listed once.
--
-- Columns per side s (-1 west, +1 east): kerb = the outermost street column,
-- canopy = kerb + s (outside the street), post = canopy + s, inner = kerb - s
-- (just inside the street), middle = inner - s.
-- Stair param2 values assume a street running along z (north or south arm):
-- a stair's high side faces the street centre, 1 on the west side, 3 on the
-- east, plus 20 when upside down.
local M = {}

local function facing(side, upside_down)
	local p = side < 0 and 1 or 3
	if upside_down then p = p + 20 end
	return p
end

function M.nodes(spec, half)
	local out = {}
	local function put(at, l, dy, name, param2)
		out[#out + 1] = {at = at, l = l, dy = dy, name = name, param2 = param2 or 0}
	end
	local pillars = spec.pillars
	local first, last = pillars[1], pillars[#pillars]
	local crossing_from, crossing_to = spec.crossings[1], spec.crossings[#spec.crossings]
	local cross = {}
	for _, a in ipairs(spec.crossings) do cross[a] = true end

	-- Kerb pillars, +1..+4, at each listed position.
	for _, a in ipairs(pillars) do
		for _, kerb in ipairs({-half, half - 1}) do
			for dy = 1, 4 do put(a, kerb, dy, spec.stone) end
		end
	end
	-- Beam on the kerb at +5, rising to +6 across the ring-road crossing.
	for a = first, last do
		for _, kerb in ipairs({-half, half - 1}) do
			if not (a > crossing_from and a < crossing_to) then put(a, kerb, 5, spec.stone) end
			if a >= crossing_from and a <= crossing_to then put(a, kerb, 6, spec.stone) end
		end
	end
	-- Canopy slabs at +6 in the canopy column, continuous over the crossing.
	for a = first + 1, last - 1 do
		for _, canopy in ipairs({-half - 1, half}) do
			put(a, canopy, 6, spec.canopy)
		end
	end
	-- Ring-road crossing: diorite across the post and canopy columns at +5, a
	-- post column +1..+4 at its two mouths, and +5 in the post column between.
	for a = crossing_from, crossing_to do
		for _, side in ipairs({-1, 1}) do
			local post = side < 0 and -half - 2 or half + 1
			local canopy = side < 0 and -half - 1 or half
			if cross[a] then
				for dy = 1, 4 do put(a, post, dy, spec.stone) end
				put(a, canopy, 5, spec.stone)
			end
			put(a, post, 5, spec.stone)
		end
	end
	-- End arches: posts +1..+5, a lintel across the street at +6 with stairs on
	-- the canopy columns, brackets at +5 just inside the kerbs and a stair
	-- course at +7 over the four middle columns.
	for _, a in ipairs(spec.arches) do
		for _, side in ipairs({-1, 1}) do
			local kerb = side < 0 and -half or half - 1
			local canopy = side < 0 and -half - 1 or half
			local post = side < 0 and -half - 2 or half + 1
			local inner = kerb - side
			local middle = inner - side
			for dy = 1, 5 do put(a, post, dy, spec.stone) end
			put(a, canopy, 5, spec.stone)
			put(a, canopy, 6, spec.stair, facing(side, false))
			put(a, inner, 5, spec.stair, facing(side, true))
			put(a, inner, 7, spec.stair, facing(side, false))
			put(a, middle, 7, spec.stone)
		end
		for l = -half, half - 1 do put(a, l, 6, spec.stone) end
	end
	return out
end

return M
