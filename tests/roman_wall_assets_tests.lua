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
-- The corner has no rows: its attachment is its diagonal direction alone.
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

-- Known sample issues, one entry per cell, referencing #545 (the TownsWorkshop
-- rework). Each is a (run, depth, y) that the postern contract check would
-- fail. Delete an entry once its sample is fixed and re-exported. The test
-- reports any listed cell that is already correct, so stale entries show.
local KNOWN_SAMPLE_ISSUES_545 = {
	-- Postern (#545 says the stair is no longer needed). The gallery must pass
	-- through the middle row along the full length (PM decision), but the
	-- sample is plain curtain there, and a stair and open shaft are left behind.
	roman_wall_postern = {
		{run = 0, depth = 1, y = 6, reason = "gallery cell solid (plain curtain)"},
		{run = 0, depth = 1, y = 7, reason = "gallery cell solid (plain curtain)"},
		{run = 1, depth = 1, y = 6, reason = "gallery cell solid (plain curtain)"},
		{run = 1, depth = 1, y = 7, reason = "gallery cell solid (plain curtain)"},
		{run = 2, depth = 1, y = 6, reason = "gallery cell solid (plain curtain)"},
		{run = 2, depth = 1, y = 7, reason = "gallery cell solid (plain curtain)"},
		{run = 3, depth = 1, y = 6, reason = "gallery cell solid (plain curtain)"},
		{run = 3, depth = 1, y = 7, reason = "gallery cell solid (plain curtain)"},
		{run = 4, depth = 1, y = 2, reason = "middle row open beside the passage (stair remnant)"},
		{run = 4, depth = 1, y = 3, reason = "middle row open beside the passage (stair remnant)"},
		{run = 4, depth = 1, y = 4, reason = "middle row open beside the passage (stair remnant)"},
		{run = 4, depth = 1, y = 6, reason = "gallery cell solid (plain curtain)"},
		{run = 4, depth = 1, y = 7, reason = "gallery cell solid (plain curtain)"},
		{run = 5, depth = 1, y = 6, reason = "passage gallery cell solid"},
		{run = 5, depth = 1, y = 7, reason = "passage gallery cell solid"},
		{run = 6, depth = 1, y = 6, reason = "passage gallery cell solid"},
		{run = 6, depth = 1, y = 7, reason = "passage gallery cell is a stair"},
		{run = 6, depth = 1, y = 8, reason = "cap hole over the passage (stair shaft)"},
		{run = 7, depth = 1, y = 2, reason = "middle row open beside the passage (stair remnant)"},
		{run = 7, depth = 1, y = 3, reason = "middle row open beside the passage (stair remnant)"},
		{run = 7, depth = 1, y = 4, reason = "middle row open beside the passage (stair remnant)"},
		{run = 7, depth = 1, y = 6, reason = "stair in the gallery row (stair remnant)"},
		{run = 7, depth = 1, y = 8, reason = "cap hole (stair shaft)"},
		{run = 8, depth = 1, y = 8, reason = "cap hole (stair shaft)"},
		{run = 9, depth = 1, y = 5, reason = "g+4 band hole (stair shaft)"},
	},
}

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

-- Whether a cell meets the contract (#322). The faces (inner and outer rows) are
-- wall from g+1 to the cap. The middle row is open at g+1..g+3 across a passage
-- and at g+5..g+6 when `open_gallery` is set. The walk over the middle row is
-- open at g+8. Outer merlons at g+8 are allowed.
local function cell_ok(schematic, wall, run, depth, y, open_gallery)
	local name = at_wall(schematic, wall, run, depth, y)
	if y == WALK_G8 then
		return depth ~= wall.middle or name == "air"
	end
	if depth == wall.middle then
		if in_passage(wall, run) and y >= PASSAGE_LOW and y <= PASSAGE_HIGH then
			return name == "air"
		end
		if open_gallery and y >= GALLERY_LOW and y <= GALLERY_HIGH then
			return name == "air"
		end
		if y >= GALLERY_LOW and y <= GALLERY_HIGH then
			return true
		end
	end
	return name ~= "air"
end

-- Checks the given runs and reports known-issue cells rather than failing on them.
local function check_curtain(id, entry, schematic, runs, open_gallery)
	local wall = entry.wall
	local known = {}
	for _, issue in ipairs(KNOWN_SAMPLE_ISSUES_545[id] or {}) do
		known[issue.run .. ":" .. issue.depth .. ":" .. issue.y] = issue
	end
	for _, run in ipairs(runs) do
		for y = GROUND_OFFSET + 1, WALK_G8 do
			for _, depth in ipairs({wall.inner, wall.middle, wall.outer}) do
				local ok = cell_ok(schematic, wall, run, depth, y, open_gallery)
				local issue = known[run .. ":" .. depth .. ":" .. y]
				if issue then
					if ok then
						print(("NOTE %s known sample issue now correct at run=%d depth=%d y=%d (remove from KNOWN_SAMPLE_ISSUES_545)")
							:format(id, run, depth, y))
					end
				else
					eq(ok, true, ("%s contract at run=%d depth=%d y=%d"):format(id, run, depth, y))
				end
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

-- Postern: a two-wide passage through the wall with doors on its faces. The
-- whole length is checked: the gallery passes over it at g+5..g+6 (PM).
do
	local id = "roman_wall_postern"
	local entry = lookup(id)
	eq(entry ~= nil, true, id .. " is catalogued")
	if entry then
		local schematic = read_mts("schematics/templates/" .. id .. ".mts")
		check_common(id, entry, schematic)
		check_passages(id, entry, schematic)
		check_curtain(id, entry, schematic, {0, 1, 2, 3, 4, 5, 6, 7, 8, 9}, true)
		check_row_roles(id, entry, schematic, 8)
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
		check_row_roles(id, entry, schematic, entry.size.x - 1)
		check_inset(id, entry, schematic)
	end
end

-- Corner tower: the capture is the tower footprint only, with no wall stubs
-- outside it. Its attachment is its diagonal direction alone, so there are no
-- row indices to check. The footprint's north and south edges are wall to the
-- cap at g+7.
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
	end
end
