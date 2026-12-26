-- Roman wall assets (#548): the five TownsWorkshop samples exported with their
-- attachment metadata (catalog `wall`). Heights are capture-local with the
-- foundation row at local y=0, so finished ground g is local y=1 and the
-- contract heights (#322) are g+k = local y 1+k:
--   L1 standing g+1 (y=2), L2 floor g+4 (y=5), L2 standing g+5 (y=6),
--   cap g+7 (y=8), walk standing g+8 (y=9).
-- For walled assets, `wall.inner`, `wall.middle` and `wall.outer` are
-- capture-local offsets across the wall (along `wall.axis`) from the inward
-- footprint edge. `wall.inset` counts the run-end rows beyond the body wall,
-- along the run: `cw` and `ccw` are the two ends (see check_inset). A passage
-- runs through the middle row over `wall.passages` along `wall.passage_axis`.
-- The corner has no axis or rows: its attachment is its diagonal direction and
-- `wall.middle`, the index of the middle row on each template axis.
-- Inset rows are rewritten by the generator below the roof ring, so their
-- contents below the top layer are not contract-checked.
local eq, catalog, geometry = ...
local read_mts = dofile("tests/mts_reader.lua")
-- catalog.get errors on unknown ids; look entries up directly.
local function lookup(id) return catalog.entries[id] end

local GROUND_OFFSET = 1
local FLOOR_G4, CAP_G7, WALK_G8 = GROUND_OFFSET + 4, GROUND_OFFSET + 7, GROUND_OFFSET + 8
local PASSAGE_LOW, PASSAGE_HIGH = GROUND_OFFSET + 1, GROUND_OFFSET + 3
local GALLERY_LOW, GALLERY_HIGH = GROUND_OFFSET + 5, GROUND_OFFSET + 6
local ROOF_LAYER = FLOOR_G4 + 7

local function is_door(name)
	return name:find("_door_", 1, true) ~= nil
end

-- Node at a depth (row index) and run position, in the file's orientation.
local function at_wall(schematic, wall, run, depth, y)
	if wall.axis == "x" then return schematic.at(depth, y, run) end
	return schematic.at(run, y, depth)
end

local function in_passage(wall, run)
	for _, p in ipairs(wall.passages or {}) do
		if run >= p.min and run <= p.max then return true end
	end
	return false
end

-- The vestibule: the runs directly beside a passage. The middle row may be open
-- there at g+1..g+3 (a small space between the doors); the faces stay solid.
local function in_vestibule(wall, run)
	for _, p in ipairs(wall.passages or {}) do
		if run == p.min - 1 or run == p.max + 1 then return true end
	end
	return false
end

-- Whether a cell meets the contract (#322) for g+1..g+4, the only heights the
-- template owns (the generator rewrites g+5 and up). Outside a passage the
-- curtain is solid, including the g+4 band. Inside a passage the middle row is
-- clear at g+1..g+3, and the doors on the faces are allowed. Beside a passage
-- (the vestibule) the middle row may be open at g+1..g+3; faces and band are solid.
local function cell_ok(schematic, wall, run, depth, y)
	local name = at_wall(schematic, wall, run, depth, y)
	local low_band = y >= PASSAGE_LOW and y <= PASSAGE_HIGH
	if in_passage(wall, run) and low_band then
		if depth == wall.middle then return name == "air" end
		return true
	end
	if in_vestibule(wall, run) and low_band and depth == wall.middle then
		return true
	end
	return name ~= "air"
end

-- Checks g+1..y_top of the given runs against the contract.
local function check_curtain(id, entry, schematic, runs, y_top)
	local wall = entry.wall
	for _, run in ipairs(runs) do
		for y = GROUND_OFFSET + 1, y_top do
			for _, depth in ipairs({wall.inner, wall.middle, wall.outer}) do
				eq(cell_ok(schematic, wall, run, depth, y), true,
					("%s contract at run=%d depth=%d y=%d"):format(id, run, depth, y))
			end
		end
	end
end

-- Every passage is two nodes wide through the middle row, clear at g+1..g+3,
-- and roofed by a solid lintel at g+4 across all three rows.
local function check_passages(id, entry, schematic)
	local wall = entry.wall
	for _, p in ipairs(wall.passages or {}) do
		eq(p.max - p.min + 1, 2, id .. " passage is two nodes wide")
		for run = p.min, p.max do
			for y = PASSAGE_LOW, PASSAGE_HIGH do
				eq(at_wall(schematic, wall, run, wall.middle, y), "air",
					("%s passage clear at run=%d, middle, y=%d"):format(id, run, y))
			end
			for _, depth in ipairs({wall.inner, wall.middle, wall.outer}) do
				eq(at_wall(schematic, wall, run, depth, FLOOR_G4) ~= "air", true,
					("%s passage lintel at g+4 run=%d depth=%d"):format(id, run, depth))
			end
		end
	end
end

-- Row roles: at g+5..g+6 the faces are wall and the middle row is the open one.
-- Run by run, a wrong row index fails here. This runs at an end row of the
-- gallery link, which the sample leaves open.
local function check_row_roles(id, entry, schematic, run)
	local wall = entry.wall
	for y = GALLERY_LOW, GALLERY_HIGH do
		eq(at_wall(schematic, wall, run, wall.inner, y) ~= "air", true,
			("%s inner face is wall at gallery run=%d y=%d"):format(id, run, y))
		eq(at_wall(schematic, wall, run, wall.outer, y) ~= "air", true,
			("%s outer face is wall at gallery run=%d y=%d"):format(id, run, y))
		eq(at_wall(schematic, wall, run, wall.middle, y), "air",
			("%s middle row is the open row at gallery run=%d y=%d"):format(id, run, y))
	end
end

-- Inset (along the run, PM decision): the number of capture rows at each run end
-- beyond the body wall. Tower: axis x, run along z, town side -X, so cw is the
-- low-z end. Gatehouses: axis z, run along x, town side -Z, so cw is the high-x
-- end. Check: the body row at each end has the body walls (across-wall edges)
-- solid below the roof, and every end row is solid across at the roof layer.
-- Assets with inset 0 have full-width rows at both ends and no ring.
local function check_inset(id, entry, schematic)
	local wall = entry.wall
	local inset = wall.inset
	eq(inset ~= nil, true, id .. " records inset")
	if not inset then return end
	local depth_size = wall.axis == "x" and entry.size.x or entry.size.z
	local run_size = wall.axis == "x" and entry.size.z or entry.size.x
	local low_inset, high_inset
	if wall.axis == "x" then
		low_inset, high_inset = inset.cw, inset.ccw
	else
		low_inset, high_inset = inset.ccw, inset.cw
	end
	local ring = inset.cw + inset.ccw > 0
	local lo_depth = ring and 1 or 0
	local hi_depth = ring and depth_size - 2 or depth_size - 1
	local lo_body, hi_body = low_inset, run_size - 1 - high_inset
	for _, run in ipairs({lo_body, hi_body}) do
		for y = PASSAGE_LOW, PASSAGE_HIGH do
			eq(at_wall(schematic, wall, run, lo_depth, y) ~= "air", true,
				("%s body edge at run=%d depth=%d y=%d"):format(id, run, lo_depth, y))
			eq(at_wall(schematic, wall, run, hi_depth, y) ~= "air", true,
				("%s body edge at run=%d depth=%d y=%d"):format(id, run, hi_depth, y))
		end
	end
	for run = 0, lo_body - 1 do
		for depth = 0, depth_size - 1 do
			eq(at_wall(schematic, wall, run, depth, ROOF_LAYER) ~= "air", true,
				("%s low end row roofed at run=%d depth=%d"):format(id, run, depth))
		end
	end
	for run = hi_body + 1, run_size - 1 do
		for depth = 0, depth_size - 1 do
			eq(at_wall(schematic, wall, run, depth, ROOF_LAYER) ~= "air", true,
				("%s high end row roofed at run=%d depth=%d"):format(id, run, depth))
		end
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

-- Shared checks: the catalog matches the file, the foundation row is kept, and
-- the entrance sits on finished ground.
local function check_common(id, entry, schematic)
	eq(entry.ground_offset, GROUND_OFFSET, id .. " ground offset is one foundation row")
	eq(schematic.size.x, entry.size.x, id .. " schematic width matches the catalog")
	eq(schematic.size.y, entry.size.y, id .. " schematic height matches the catalog")
	eq(schematic.size.z, entry.size.z, id .. " schematic depth matches the catalog")
	check_entrance(id, entry, schematic)
end

-- Inline tower: the wall runs along Z (rotation 0, town side -X). Its end rows
-- (run 0 and run 6) are inset and not contract-checked below the roof. Run 6 is
-- still the gallery-link row for the row-role check.
do
	local id = "roman_wall_tower"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		check_row_roles(id, entry, schematic, entry.size.z - 1)
		check_inset(id, entry, schematic)
		-- The L2 floor at g+4 is solid across the interior.
		for x = 2, 5 do
			for z = 2, 4 do
				eq(schematic.at(x, FLOOR_G4, z) ~= "air", true,
					("%s L2 floor at g+4 x=%d z=%d"):format(id, x, z))
			end
		end
	end
end

-- Postern: a two-wide passage through the wall with doors on its faces. Only
-- g+1..g+4 is checked along its whole length; the generator owns g+5 and up.
do
	local id = "roman_wall_postern"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		check_passages(id, entry, schematic)
		check_curtain(id, entry, schematic, {0, 1, 2, 3, 4, 5, 6, 7, 8, 9}, FLOOR_G4)
		check_inset(id, entry, schematic)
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
		check_passages(id, entry, schematic)
		check_row_roles(id, entry, schematic, entry.size.x - 1)
		check_inset(id, entry, schematic)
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
		check_passages(id, entry, schematic)
		-- Two 2-wide passages with a 2-wide solid pier between them (#545).
		local passages = entry.wall.passages
		eq(#passages, 2, id .. " has two passages")
		eq(passages[2].min - passages[1].max - 1, 2, id .. " pier between passages is two nodes wide")
		for run = passages[1].max + 1, passages[2].min - 1 do
			for y = PASSAGE_LOW, FLOOR_G4 do
				eq(at_wall(schematic, entry.wall, run, entry.wall.middle, y) ~= "air", true,
					("%s pier is solid at run=%d y=%d"):format(id, run, y))
			end
		end
		check_row_roles(id, entry, schematic, entry.size.x - 1)
		check_inset(id, entry, schematic)
	end
end

-- Corner tower: the capture is the tower footprint only, with no wall stubs
-- outside it. Its attachment is its diagonal direction and `wall.middle`, the
-- template index on each axis of the wall's middle row where the wall meets
-- the tower. The footprint's north and south edges are wall to the cap at g+7.
-- The two faces away from the diagonal carry the authored openings: the face
-- the wall running across x meets has one at x = middle.x at ground level
-- (g+1, g+2) and at the walk (g+8, g+9); the face the wall running across z
-- meets has one at z = middle.z at the walk only. Windows beside them may start
-- at g+9. A re-export that moves the openings fails here.
do
	local id = "roman_wall_corner"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		for x = 1, 4 do
			for _, z in ipairs({0, entry.size.z - 1}) do
				eq(schematic.at(x, CAP_G7, z) ~= "air", true,
					("%s cap at g+7 edge x=%d z=%d"):format(id, x, z))
			end
		end
		local w, size = entry.wall, entry.size.x
		for _, axis in ipairs({"x", "z"}) do
			local m = w.middle[axis]
			eq(m - 1 >= 0 and m + 1 <= size - 1, true, id .. " the three wall rows fit across " .. axis)
			-- The face on the other axis, away from the diagonal, is where the
			-- wall running across `axis` meets the tower.
			local other = axis == "x" and "z" or "x"
			local face = w.diagonal[other] > 0 and 0 or size - 1
			for _, h in ipairs({GROUND_OFFSET + 1, GROUND_OFFSET + 2, GROUND_OFFSET + 8, GROUND_OFFSET + 9}) do
				for i = 1, size - 2 do
					local node
					if axis == "x" then node = schematic.at(i, h, face) else node = schematic.at(face, h, i) end
					local ground_level = h <= GROUND_OFFSET + 2
					if i == m or h < GROUND_OFFSET + 9 then
						eq(node == "air", i == m and (axis == "x" or not ground_level),
							("%s opening at %s=%d on the %s=%d face, g+%d"):format(id, axis, i, other, face, h - GROUND_OFFSET))
					end
				end
			end
		end
	end
end
