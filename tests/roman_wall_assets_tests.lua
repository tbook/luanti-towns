-- Roman wall assets (#548): the four TownsWorkshop samples exported with
-- their attachment metadata (catalog `wall`). Heights are capture-local with
-- the foundation row at local y=0, so finished ground g is local y=1 and the
-- contract heights (#322) are g+k = local y 1+k:
--   L1 standing g+1 (y=2), L2 floor g+4 (y=5), L2 standing g+5 (y=6),
--   cap g+7 (y=8), walk standing g+8 (y=9).
-- The wall's inner, middle and outer rows are the `wall` indices along
-- `wall.axis`; a passage runs through the middle row over `wall.passages`
-- along `wall.passage_axis`.
local eq, catalog, geometry = ...
local read_mts = dofile("tests/mts_reader.lua")
-- catalog.get errors on unknown ids; look entries up directly.
local function lookup(id) return catalog.entries[id] end

local GROUND_OFFSET = 1
local FLOOR_G4, CAP_G7, WALK_G8 = GROUND_OFFSET + 4, GROUND_OFFSET + 7, GROUND_OFFSET + 8
local PASSAGE_LOW, PASSAGE_HIGH = GROUND_OFFSET + 1, GROUND_OFFSET + 3

local function is_door(name)
	return name:find("_door_", 1, true) ~= nil
end

-- Node at a depth (inner/middle/outer) and run position, in the file's orientation.
local function at_wall(schematic, wall, run, depth, y)
	if wall.axis == "x" then return schematic.at(depth, y, run) end
	return schematic.at(run, y, depth)
end

local function check_wall_metadata(id, entry, schematic)
	local wall = entry.wall
	eq(wall ~= nil, true, id .. " carries wall attachment metadata")
	if not wall then return end
	eq(wall.inner < wall.middle and wall.middle < wall.outer, true, id .. " wall rows run inner, middle, outer")
	local depth = wall.axis == "x" and entry.size.x or entry.size.z
	eq(wall.outer < depth, true, id .. " outer row lies inside the capture")
	eq(wall.axis == "x" or wall.axis == "z", true, id .. " wall axis is x or z")
	-- Every passage is a two-wide opening through the middle row, clear at
	-- g+1..g+3 and roofed by a solid lintel at g+4 across all three rows.
	for _, p in ipairs(wall.passages or {}) do
		eq(p.max - p.min + 1, 2, id .. " passage is two nodes wide")
		for run = p.min, p.max do
			for y = PASSAGE_LOW, PASSAGE_HIGH do
				eq(at_wall(schematic, wall, run, wall.middle, y), "air",
					("%s passage clear at run=%d, middle, y=%d"):format(id, run, y))
				-- The face nodes may hold doors (and wall above them); the middle row is what is clear.
			end
			for _, depth_index in ipairs({wall.inner, wall.middle, wall.outer}) do
				eq(at_wall(schematic, wall, run, depth_index, FLOOR_G4) ~= "air", true,
					("%s passage lintel at g+4 run=%d depth=%d"):format(id, run, depth_index))
			end
		end
	end
end

-- Curtain runs (outside towers, gates and passages): solid from g+1 to g+4 and
-- at the cap g+7 across all three rows. The middle row is open at the gallery
-- (g+5..g+6), and the walk above the middle row is open at g+8.
local GALLERY_LOW, GALLERY_HIGH = GROUND_OFFSET + 5, GROUND_OFFSET + 6
local function check_curtain(id, entry, schematic, runs)
	local wall = entry.wall
	for _, run in ipairs(runs) do
		for y = GROUND_OFFSET + 1, CAP_G7 do
			if y < GALLERY_LOW or y > GALLERY_HIGH then
				for _, depth_index in ipairs({wall.inner, wall.middle, wall.outer}) do
					eq(at_wall(schematic, wall, run, depth_index, y) ~= "air", true,
						("%s curtain solid at run=%d depth=%d y=%d"):format(id, run, depth_index, y))
				end
			end
		end
		eq(at_wall(schematic, wall, run, wall.middle, WALK_G8), "air",
			("%s walk open above the middle row at run=%d"):format(id, run))
	end
end

local function check_entrance(id, entry, schematic)
	local e = entry.entrance
	eq(e.y - entry.ground_offset, 1, id .. " entrance is one node above finished ground")
	local name = schematic.at(e.x, e.y, e.z)
	if entry.entrance_kind == "opening" then
		eq(name, "air", id .. " opening entrance is clear")
		eq(schematic.at(e.x, e.y + 1, e.z), "air", id .. " opening entrance has headroom")
	else
		eq(is_door(name) and name:find("_door_b_", 1, true) ~= nil, true,
			id .. " door entrance is a lower door")
	end
end

-- Shared sizes: every template keeps the foundation row and the same ground datum.
local function check_common(id, entry, schematic)
	eq(entry.ground_offset, GROUND_OFFSET, id .. " ground offset is one foundation row")
	eq(schematic.size.x, entry.size.x, id .. " schematic width matches the catalog")
	eq(schematic.size.y, entry.size.y, id .. " schematic height matches the catalog")
	eq(schematic.size.z, entry.size.z, id .. " schematic depth matches the catalog")
	check_wall_metadata(id, entry, schematic)
	check_entrance(id, entry, schematic)
end

-- Inline tower: the wall runs along Z (canonical rotation 0, inward -X).
do
	local id = "roman_wall_tower"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		eq(entry.size.x, 8, id .. " width: one node inward, the body, two outward")
		eq(entry.size.z, 7, id .. " run length")
		local wall = entry.wall
		eq(wall.inner, 2, id .. " inner face is one node in from the body")
		-- The tower body is 1..6 in x; the rows at x=2,3,4 are the wall.
		-- The L2 floor (g+4) is solid across the interior.
		for x = 2, 5 do
			for z = 2, 4 do
				eq(schematic.at(x, FLOOR_G4, z) ~= "air", true,
					("%s L2 floor at g+4 x=%d z=%d"):format(id, x, z))
			end
		end
		-- The cap at g+7 closes every row along the whole footprint.
		for z = 0, entry.size.z - 1 do
			for _, depth_index in ipairs({wall.inner, wall.middle, wall.outer}) do
				eq(at_wall(schematic, wall, z, depth_index, CAP_G7) ~= "air", true,
					("%s cap at g+7 depth=%d z=%d"):format(id, depth_index, z))
			end
		end
	end
end

-- Postern: a two-wide passage through the wall with doors on its faces.
-- Postern: a two-wide passage through the wall with doors on its faces.
do
	local id = "roman_wall_postern"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		eq(entry.size.x, 3, id .. " wall depth")
		eq(entry.size.z, 10, id .. " width with shoulders")
		eq(#entry.wall.passages, 1, id .. " has one passage")
	end
end

-- Single gatehouse: one two-wide passage on the decumanus.
do
	local id = "roman_wall_gatehouse"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		eq(entry.size.x, 16, id .. " width along the wall")
		eq(entry.size.z, 8, id .. " depth across the wall")
		eq(#entry.wall.passages, 1, id .. " has one passage")
	end
end

-- Double gatehouse on the cardo: two passages in the wall.
do
	local id = "roman_wall_gatehouse_double"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		eq(entry.size.x, 19, id .. " width along the wall")
		eq(#entry.wall.passages, 2, id .. " has two passages")
	end
end

-- Corner tower: capture is the tower footprint only; the wall stubs outside it
-- are left out, so the footprint edge is the wall for the generator to join.
do
	local id = "roman_wall_corner"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		eq(entry.size.x, 6, id .. " footprint width")
		eq(entry.size.z, 6, id .. " footprint depth")
		eq(entry.wall.inner, 1, id .. " inner face is the footprint's inward edge")
		-- The footprint's north and south edges are wall to the cap at g+7.
		for x = 1, 4 do
			for _, z in ipairs({0, entry.size.z - 1}) do
				eq(schematic.at(x, CAP_G7, z) ~= "air", true,
					("%s cap at g+7 edge x=%d z=%d"):format(id, x, z))
			end
		end
	end
end
