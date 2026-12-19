-- Colonnade (issue #342): the pattern drawn by src/colonnade.lua, the nodes the
-- Roman plan carries, and no conflict with the real templates that stand next
-- to cardo_north. Loaded by tests/run.lua:
--   loadfile("tests/colonnade_tests.lua")(eq, fails, planner, catalog, placement, builder_factory)
local eq, fails, planner, catalog, placement, builder_factory = ...
local colonnade = dofile("src/colonnade.lua")
local schematic = dofile("src/schematic.lua")
local read_mts = dofile("tests/mts_reader.lua")
local spec = dofile("src/roman_civic_plan.lua").colonnade
local HALF, GROUND_Y = 3, 40
local DIORITE = "mcl_core:diorite_smooth"

------------------------------------------------------------------------
-- The pattern, by (at, l, dy). l = -3 and 2 are the kerbs of the street.
------------------------------------------------------------------------
local nodes = colonnade.nodes(spec, HALF)
local by_cell = {}
local valid = {[DIORITE] = true, [spec.canopy] = true, [spec.stair] = true}
local bad_height = 0
for _, n in ipairs(nodes) do
	local key = n.at .. "," .. n.l .. "," .. n.dy
	eq(by_cell[key], nil, "colonnade cell drawn once " .. key)
	by_cell[key] = n
	eq(valid[n.name], true, "colonnade node material " .. n.name)
	if n.dy < 1 or n.dy > 7 then bad_height = bad_height + 1 end
end
eq(bad_height, 0, "colonnade heights lie between +1 and +7")

local function name_at(a, l, dy)
	local n = by_cell[a .. "," .. l .. "," .. dy]
	return n and n.name, n and n.param2
end

-- Kerb pillars and the beam, with the ring-road rise to +6.
eq(name_at(1, -3, 1), DIORITE, "kerb pillar at the first position")
eq(name_at(4, 2, 4), DIORITE, "kerb pillar top")
eq(name_at(4, 2, 5), DIORITE, "beam on the kerb at +5")
eq(name_at(10, -3, 5), DIORITE, "beam between pillars")
eq(name_at(20, -3, 5), nil, "no beam at +5 across the crossing")
eq(name_at(20, -3, 6), DIORITE, "kerb rises to +6 across the crossing")
eq(name_at(19, 2, 5), DIORITE, "beam at the crossing mouth +5")
eq(name_at(19, 2, 6), DIORITE, "beam at the crossing mouth +6")

-- Canopy slabs: bottom slabs, continuous over the crossing, not at the ends.
eq(name_at(2, -4, 6), spec.canopy, "canopy slab at the first slab")
eq(name_at(21, 3, 6), spec.canopy, "canopy slab over the crossing")
eq(name_at(50, 3, 6), spec.canopy, "canopy slab at the last slab")
eq(name_at(1, -4, 6), spec.stair, "no canopy slab at the arch")
eq(select(2, name_at(2, -4, 6)), 0, "canopy slab is a bottom slab")

-- Ring-road crossing: post column at +1..+4 at the mouths, +5 between.
eq(name_at(19, -5, 4), DIORITE, "crossing post pillar")
eq(name_at(21, -5, 5), DIORITE, "crossing post beam between the mouths")
eq(name_at(21, -4, 5), nil, "no canopy beam between the mouths")
eq(name_at(21, -5, 4), nil, "no post pillar between the mouths")
eq(name_at(23, 4, 4), DIORITE, "crossing post pillar on the east")

-- End arch at 51: posts, lintel at +6, brackets at +5 and the +7 course.
eq(name_at(51, -5, 5), DIORITE, "arch post")
eq(name_at(51, -4, 5), DIORITE, "arch canopy at +5")
eq(name_at(51, -4, 6), spec.stair, "arch canopy stair at +6")
eq(select(2, name_at(51, -4, 6)), 1, "west canopy stair faces the centre")
eq(select(2, name_at(51, 3, 6)), 3, "east canopy stair faces the centre")
eq(name_at(51, -2, 5), spec.stair, "upside-down bracket inside the kerb")
eq(select(2, name_at(51, -2, 5)), 21, "west bracket faces the centre, upside down")
eq(select(2, name_at(51, 1, 5)), 23, "east bracket faces the centre, upside down")
eq(select(2, name_at(51, -2, 7)), 1, "west stair of the +7 course")
eq(name_at(51, -1, 7), DIORITE, "middle of the +7 course")
eq(name_at(51, 0, 7), DIORITE, "middle of the +7 course, east")
for l = -HALF, HALF - 1 do
	eq(name_at(51, l, 6), DIORITE, "lintel at +6 spans the street, kerb to kerb (l=" .. l .. ")")
end

------------------------------------------------------------------------
-- The Roman plan carries the nodes in world coordinates (north arm).
------------------------------------------------------------------------
local center = {x = 10, z = -20}
local rplan = assert(planner.plan(center, 7, {town_type = "roman"}))
local h = 15 -- half the 30-node forum
eq(#rplan.colonnade, #nodes, "roman plan carries every colonnade node")
local found = 0
for _, c in ipairs(rplan.colonnade) do
	if c.x == center.x - 3 and c.z == center.z + h + 1 and c.dy == 1 and c.name == DIORITE then
		found = found + 1
	end
end
eq(found, 1, "first kerb pillar lands on the west kerb, at = 1 past the forum edge")
local medieval = assert(planner.plan({x = 0, z = 0}, 1024,
	{landmarks = assert(planner.landmark_profile(catalog.snapshot()))}))
eq(medieval.colonnade, nil, "medieval plans carry no colonnade")

------------------------------------------------------------------------
-- No conflict with the real templates: every colonnade node that falls
-- inside a structure's box is air in that template (the canopy sits in the
-- empty first columns of the temple and insula boxes).
------------------------------------------------------------------------
do
	local builder = builder_factory(placement, planner)
	local entries = builder.preflight.entries(catalog.entries)
	local zero = assert(planner.plan({x = 0, z = 0}, 1, {town_type = "roman"}))
	local comp = assert(builder.preflight.compose(zero, entries, GROUND_Y))
	local templates = {}
	local inside, conflicts = 0, {}
	for _, b in ipairs(comp.structures) do
		if b.kind ~= "object" then
			local path = entries[b.id].path
			local t = templates[path]
			if not t then t = read_mts(path); templates[path] = t end
			-- Template cell for each rotated offset (schematic.place puts the
			-- template origin at the box minimum).
			local map = {}
			for x = 0, t.size.x - 1 do
				for z = 0, t.size.z - 1 do
					local r = schematic.rotate_offset(t.size, {x = x, y = 0, z = z}, b.rotation)
					map[r.x] = map[r.x] or {}
					map[r.x][r.z] = {x = x, z = z}
				end
			end
			for _, c in ipairs(zero.colonnade) do
				local y = GROUND_Y + c.dy
				local lx, lz = c.x - b.min.x, c.z - b.min.z
				if c.x >= b.min.x and c.x <= b.max.x and y >= b.min.y and y <= b.max.y
						and c.z >= b.min.z and c.z <= b.max.z then
					inside = inside + 1
					local cell = map[lx] and map[lx][lz]
					local name = cell and t.at(cell.x, y - b.min.y, cell.z)
					if name and name ~= "air" then conflicts[#conflicts + 1] = b.id .. " " .. name end
				end
			end
		end
	end
	eq(inside > 0, true, "colonnade lies inside the real temple or insula boxes")
	eq(#conflicts, 0, "colonnade nodes are air in every real template: " .. table.concat(conflicts, "; "))
end
