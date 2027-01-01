-- Real capture metadata and noncanonical entrance directions (#147).
local eq, fails, geometry, catalog, placement = ...
local read = dofile("tests/mts_reader.lua")
local preflight = dofile("src/preflight.lua")
local planner = dofile("src/planner.lua")
local builder = dofile("src/builder.lua")(placement, planner)
local fixtures = {
	-- size, entrance Y, ground depth, rotated entrance X/Z, rotated fronts
	arch = {{12,11,8}, 1, 0, {{5,0},{0,6},{6,7},{7,5}}, 1},
	temple = {{18,11,12}, 2, 0, {{3,5},{5,14},{14,6},{6,3}}, 2},
	domus = {{38,11,22}, 2, 1, {{1,9},{9,36},{36,12},{12,1}}, 2},
	theatre = {{21,11,14}, 5, 3, {{10,1},{1,10},{10,12},{12,10}}, 1},
	amphitheater = {{29,13,29}, 7, 6, {{15,0},{0,13},{13,28},{28,15}}, 1},
	bath = {{86,23,44}, 9, 7, {{4,21},{21,81},{81,22},{22,4}}, 2},
	insula = {{35,20,27}, 3, 2, {{17,2},{2,17},{17,24},{24,17}}, 1},
	vespasianum = {{10,8,8}, 3, 2, {{1,3},{3,8},{8,4},{4,1}}, 2},
	basilica = {{23,14,28}, 3, 2, {{14,23},{23,8},{8,4},{4,14}}, 3},
	temple_of_jupiter = {{20,15,27}, 3, 1, {{9,8},{8,10},{10,18},{18,9}}, 1},
	temple_of_vesta = {{12,11,11}, 2, 0, {{6,3},{3,5},{5,7},{7,6}}, 1},
	hippodrome = {{37,22,25}, 8, 7, {{18,3},{3,18},{18,21},{21,18}}, 1},
}
local fronts = {{0,-1},{-1,0},{0,1},{1,0}}
local cache = {}
local invalid = catalog.verify(function(path)
	local s = read(path)
	cache[path] = s
	return s
end, ".")
eq(next(invalid), nil, "actual catalog schematics pass verification")
local snapshot = catalog.snapshot()
for id, f in pairs(fixtures) do
	local e = catalog.get(id)
	local s = cache["./" .. e.path]
	eq(e.role, "landmark", id .. " fixed landmark role")
	eq(e.path, "schematics/imports/roman/" .. id .. ".mts", id .. " original capture")
	eq(e.data_path, "schematics/imports/roman/" .. id .. ".lua", id .. " original sidecar")
	local data = dofile(e.data_path)
	eq(type(data.metadata), "table", id .. " metadata readable")
	eq(type(data.required_nodes), "table", id .. " node list readable")
	for i, k in ipairs({"x","y","z"}) do eq(e.size[k], f[1][i], id .. " measured size " .. k) end
	eq(e.ground_offset, f[3], id .. " measured ground")
	eq(snapshot[id].entrance.facing, e.entrance.facing, id .. " snapshot preserves facing")
	local name = s.at(e.entrance.x, e.entrance.y, e.entrance.z)
	if e.entrance_kind == "door" then
		eq(name:find("_door_b_", 1, true) ~= nil, true, id .. " actual entrance door")
	else
		eq(name, "air", id .. " actual opening feet")
		eq(s.at(e.entrance.x, e.entrance.y + 1, e.entrance.z), "air", id .. " opening head")
	end
	eq(s.at(e.entrance.x, e.entrance.y - 1, e.entrance.z) ~= "air", true, id .. " entrance floor")
	for i, rotation in ipairs(geometry.ROTATIONS) do
		local b = geometry.place(snapshot[id], {x = 100, y = 20 - f[3], z = 200}, rotation)
		local front = fronts[(f[5] + i - 2) % 4 + 1]
		local label = id .. " at " .. rotation
		eq(b.min.y, 20 - f[3], label .. " foundation")
		eq(b.max.y, 19 - f[3] + f[1][2], label .. " top")
		eq(b.size.x, f[1][i % 2 == 1 and 1 or 3], label .. " width")
		eq(b.size.z, f[1][i % 2 == 1 and 3 or 1], label .. " depth")
		eq(b.entrance.x, 100 + f[4][i][1], label .. " entrance x")
		eq(b.entrance.z, 200 + f[4][i][2], label .. " entrance z")
		eq(b.entrance.y, 20 - f[3] + f[2], label .. " entrance y")
		eq(b.front.x, front[1], label .. " front x")
		eq(b.front.z, front[2], label .. " front z")
		eq(b.outside.x, b.entrance.x + front[1], label .. " approach x")
		eq(b.outside.z, b.entrance.z + front[2], label .. " approach z")
		local rect = {x1=b.min.x,z1=b.min.z,x2=b.max.x,z2=b.max.z}
		local composed = assert(preflight.compose({bounds=rect,sites={
			monument={kind="landmark",id=id,rotation=rotation,rect=rect},
		}}, snapshot, 20))
		local st = composed.structures[1]
		eq(st.id, id, label .. " shared composition id")
		eq(st.min.y, 20 - f[3], label .. " shared composition depth")
		eq(st.entrance.x, b.entrance.x, label .. " shared composition entrance x")
		eq(st.entrance.y, b.entrance.y, label .. " shared composition entrance y")
		eq(st.entrance.z, b.entrance.z, label .. " shared composition entrance z")
		eq(st.front.x, b.front.x, label .. " shared composition front x")
		eq(st.front.z, b.front.z, label .. " shared composition front z")
	end
end
eq(table.concat(catalog.ids_for_role("landmark"), ","),
	"amphitheater,arch,basilica,bath,domus,hippodrome,insula,roman_flesh_market,roman_odeon,roman_palace,roman_publican_office,small_domus,temple,temple_of_jupiter,temple_of_vesta,theatre,vespasianum", "fixed Roman templates")
local small = catalog.get("small_domus")
eq(small.role, "landmark", "small domus is a fixed landmark")
eq(small.size.x, 21, "small domus width")
eq(small.size.y, 15, "small domus height")
eq(small.size.z, 31, "small domus depth")
eq(small.ground_offset, 1, "small domus foundation depth")
eq(small.entrance.x, 10, "small domus entrance x")
eq(small.entrance.y, 2, "small domus entrance y")
eq(small.entrance.z, 1, "small domus entrance z")
eq(cache["./" .. small.path].at(10, 2, 1):find("_door_b_", 1, true) ~= nil, true, "small domus front door")
-- #527: the odeon and publican's office, imported from the World 5 forum.
do
	local odeon, office = catalog.get("roman_odeon"), catalog.get("roman_publican_office")
	eq(odeon.role, "landmark", "odeon is a fixed landmark")
	eq(odeon.size.x == 11 and odeon.size.y == 10 and odeon.size.z == 21, true, "odeon size")
	eq(odeon.entrance.x == 5 and odeon.entrance.y == 2 and odeon.entrance.z == 1, true, "odeon entrance")
	eq(cache["./" .. odeon.path].at(5, 2, 1):find("_door_b_", 1, true) ~= nil, true, "odeon front door")
	eq(office.role, "landmark", "publican's office is a fixed landmark")
	eq(office.size.x == 12 and office.size.y == 9 and office.size.z == 8, true, "publican's office size")
	eq(office.entrance.x == 6 and office.entrance.y == 2 and office.entrance.z == 1, true, "publican's office entrance")
	eq(cache["./" .. office.path].at(6, 2, 1):find("_door_b_", 1, true) ~= nil, true, "publican's office front door")
end
-- The flesh market: a landmark whose door faces +X (entrance_facing, rotation 0).
do
	local market = catalog.get("roman_flesh_market")
	eq(market.role, "landmark", "flesh market is a fixed landmark")
	eq(market.size.x == 23 and market.size.y == 11 and market.size.z == 22, true, "flesh market size")
	eq(market.ground_offset, 2, "flesh market foundation depth")
	eq(market.entrance.x == 22 and market.entrance.y == 4 and market.entrance.z == 5, true, "flesh market entrance")
	eq(market.entrance.facing, "+X", "flesh market door faces +X")
	eq(cache["./" .. market.path].at(22, 4, 5):find("_door_b_", 1, true) ~= nil, true, "flesh market front door")
	-- The door's outward front turns with the rotation: +x at 0, then clockwise.
	local want = {[0] = {1, 0}, [90] = {0, -1}, [180] = {-1, 0}, [270] = {0, 1}}
	for _, rotation in ipairs(geometry.ROTATIONS) do
		local placed = geometry.place(market, {x = 0, y = 0, z = 0}, rotation)
		eq(placed.front.x == want[rotation][1] and placed.front.z == want[rotation][2], true,
			"flesh market front at rotation " .. rotation)
	end
end
eq(catalog.entries.villa, nil, "villa remains outside the urban catalog")
eq(catalog.entries.aqueduct, nil, "aqueduct remains import only")
local profile = assert(planner.landmark_profile(snapshot))
for id in pairs(fixtures) do
	eq(profile.content[id], nil, id .. " absent from medieval random pool")
end

-- Integration regression: composition preserves a +Z facing and the shared
-- builder checks that edge. Block the other three footprint edges completely.
do
	local entry = {size={x=3,y=3,z=3}, ground_offset=0,
		entrance={x=1,y=1,z=2,facing="+Z"}}
	local entries = {oriented_test=entry}
	local g = 40
	for _, rotation in ipairs(geometry.ROTATIONS) do
		local placed = geometry.place(entry, {x=100,y=g,z=100}, rotation)
		local rect = {x1=placed.min.x,z1=placed.min.z,x2=placed.max.x,z2=placed.max.z}
		local comp = assert(preflight.compose({bounds=rect,sites={
			monument={kind="landmark",id="oriented_test",rotation=rotation,rect=rect},
		}}, entries, g))
		local st = comp.structures[1]
		eq(st.front.x, placed.front.x, "shared front x at " .. rotation)
		eq(st.front.z, placed.front.z, "shared front z at " .. rotation)
		local function node(x,y,z)
			local ring = (x == rect.x1-1 or x == rect.x2+1) and z >= rect.z1-1 and z <= rect.z2+1
				or (z == rect.z1-1 or z == rect.z2+1) and x >= rect.x1-1 and x <= rect.x2+1
			if ring and not (x == placed.outside.x and z == placed.outside.z)
					and (y == g+1 or y == g+2) then
				return {walkable=true}, "mcl_walls:stone"
			end
			if y <= g then return {walkable=true}, "mcl_core:stone" end
			if x == placed.entrance.x and z == placed.entrance.z and y == placed.entrance.y then
				return {walkable=true,door=true}, "mcl_doors:wooden_door_b_1"
			end
			return {walkable=false}, "air"
		end
		local route, why = builder.check_door(st, g, node)
		eq(route ~= nil, true, "builder finds facing approach at " .. rotation .. ": " .. tostring(why))
		if route then
			eq(route.approach.x, placed.outside.x, "builder approach x at " .. rotation)
			eq(route.approach.z, placed.outside.z, "builder approach z at " .. rotation)
		end
	end
end

-- The whole arch opening has headroom, including above its half-slab floor.
local arch = cache["./" .. catalog.get("arch").path]
for x = 5, 6 do for z = 0, 7 do for y = 2, 3 do
	eq(arch.at(x,y,z), "air", "arch through-opening headroom")
end end end
local bath = cache["./" .. catalog.get("bath").path]
eq(bath.at(0,6,0), "mcl_core:dirt", "bath lower plinth layer")
eq(bath.at(0,7,0), "mcl_core:dirt_with_grass", "bath surface datum")
eq(bath.at(40,6,34), "mcl_beds:bed_brown_bottom", "bath basement retained below datum")
-- Issue #370: file Z=0 is the pediment row at workshop Z=398 (copper slabs, file Y 17..21 since #597).
eq(bath.at(18,17,0), "mcl_stairs:slab_copper_oxidized_cut_top", "bath -Z pediment row outer corner")
eq(bath.at(25,21,0), "mcl_stairs:slab_copper_oxidized_cut", "bath -Z pediment row apex")
-- Issue #597: the rear labyrinth and grotto (imported from Testlandia, rotated 180). The five new
-- rows below the old template (file Y 0..4) are stone around the grotto's water shaft.
eq(bath.at(73,8,29), "mcl_core:water_source", "bath grotto spring source")
eq(bath.at(73,8,30), "mcl_core:water_flowing", "bath grotto water runs off the spring")
for _, cell in ipairs({{72,4,35},{73,4,35},{74,4,35},{73,5,35}}) do
	eq(bath.at(cell[1],cell[2],cell[3]), "air", "bath grotto chamber air")
end
eq(bath.at(75,4,35), "mcl_decor:chair_wooden", "bath grotto chair")
eq(bath.at(71,4,35), "mcl_decor:chair_wooden", "bath grotto second chair")
eq(bath.at(73,1,38), "mcl_core:water_flowing", "bath grotto drain")
eq(bath.at(73,0,38), "mcl_core:stone", "bath grotto drain floor is solid")
eq(bath.at(0,0,0), "mcl_core:stone", "bath new bottom rows are plain stone")
for _, z in ipairs({43,42,41,40,39,38,37,36,34,33,32,31,30,29,28}) do
	local n = bath.at(85, 9, z)
	eq(n == "mcl_core:leaves" or n == "air", true, "bath maze hedge top on x=85 at z=" .. z)
end
eq(bath.at(85,9,43), "mcl_core:leaves", "bath maze hedge corner")
eq(bath.at(85,9,35), "air", "bath maze opening in the back edge")
eq(bath.at(85,8,35), "air", "bath maze opening is two high")
eq(bath.at(85,9,36), "mcl_core:leaves", "bath maze hedge beside the opening")
-- Leaves keep player_leaves metadata so felled trunks do not decay them.
local with_leaf_meta = {}
for _, m in ipairs(dofile(catalog.get("bath").data_path).metadata) do
	if m.fields and m.fields.player_leaves == "1" then
		with_leaf_meta[m.offset.x .. "," .. m.offset.y .. "," .. m.offset.z] = true
	end
end
local hedge_leaves = 0
for x = 0, 85 do for y = 0, 22 do for z = 0, 43 do
	if bath.at(x,y,z) == "mcl_core:leaves" then
		hedge_leaves = hedge_leaves + 1
		eq(with_leaf_meta[x .. "," .. y .. "," .. z], true, "bath hedge leaf has player_leaves at " .. x .. "," .. y .. "," .. z)
	end
end end end
eq(hedge_leaves, 103, "bath hedge has 103 leaf nodes")

-- Temple (#134): the terrain row sits below the quartz platform, so the floor
-- is row 1, the door is on it, and row 0 (the ground datum) is dirt/grass.
local temple = cache["./" .. catalog.get("temple").path]
local te = catalog.get("temple").entrance
eq(te.y, 2, "temple door sits on the platform row above the ground row")
eq(catalog.get("temple").ground_offset, 0, "temple ground row is row 0")
eq(temple.at(te.x, te.y, te.z), "mcl_doors:spruce_door_b_1", "temple entrance is the door")
eq(temple.at(te.x - 1, te.y, te.z), "air", "temple outside the door is open")
eq(temple.at(te.x - 1, 0, te.z), "mcl_core:stone_smooth", "temple ground row is stone-smooth paving outside the door")
eq(temple.at(te.x, 1, te.z), "mcl_nether:quartz_smooth", "temple floor under the door is the platform")

-- Malformed facing must be rejected before placement; explicit +X also works.
local entrance = catalog.get("temple").entrance
local facing = entrance.facing
for _, bad in ipairs({false, 90, "north", ""}) do
	entrance.facing = bad
	eq(catalog.verify(function(path) return cache[path] end, ".").temple ~= nil, true,
		"catalog rejects invalid facing " .. tostring(bad))
	fails(function() geometry.place(catalog.get("temple"), {x=0,y=0,z=0}, 0) end,
		"invalid entrance facing", "geometry rejects facing " .. tostring(bad))
end
entrance.facing = "+X"
for i, rotation in ipairs(geometry.ROTATIONS) do
	local b = geometry.place(catalog.get("temple"), {x=0,y=0,z=0}, rotation)
	local front = fronts[(i + 2) % 4 + 1]
	eq(b.front.x, front[1], "+X facing rotates x")
	eq(b.front.z, front[2], "+X facing rotates z")
end
entrance.facing = "bad"
fails(function() geometry.place(catalog.get("temple"), {x=0,y=0,z=0}, 0) end,
	"invalid entrance facing", "geometry rejects invalid facing")
entrance.facing = facing
snapshot.temple.entrance.facing = "+X"
eq(entrance.facing, "-X", "snapshot facing is independent")
catalog.verify(function(path) return cache[path] end, ".")

-- #422: the colosseum retains its deep basement and the raised entrance datum.
do
 local s = cache["./schematics/imports/roman/amphitheater.mts"]
 eq(s.at(18,0,6), "mcl_core:stone", "colosseum basement floor retained")
 eq(s.at(18,1,6), "mcl_farming:hay_block", "colosseum basement furnishing retained")
 eq(s.at(14,2,10), "mcl_doors:iron_door_b_1", "colosseum basement door retained")
 eq(s.at(15,3,8), "mcl_dispensers:dispenser_down", "colosseum basement mechanism retained")
 eq(s.at(0,6,0), "mcl_core:dirt_with_grass", "colosseum raised outside datum")
end

-- #593: every fixed landmark's door is reachable from the street at all four
-- rotations on flat ground, including doors standing on a stair (the flesh market).
do
	local schem = dofile("src/schematic.lua")
	-- Crude walkability by name: torches, flowers and tallgrass are not walkable,
	-- doors and gates are passable, other non-air nodes are solid.
	local function info_of(name)
		if name == "air" or name:find("torch", 1, true) or name:find("flower", 1, true)
				or name:find("tallgrass", 1, true) then
			return {}
		end
		if name:find("door", 1, true) or name:find("gate", 1, true) then
			return {walkable = true, door = true}
		end
		return {walkable = true}
	end
	for _, id in ipairs(catalog.ids_for_role("landmark")) do
		local entry = catalog.get(id)
		local s = cache["./" .. entry.path]
		local g = 40
		for _, rotation in ipairs(geometry.ROTATIONS) do
			local pos = {x = 100, y = g - (entry.ground_offset or 0), z = 200}
			local b = geometry.place(entry, pos, rotation)
			-- Inverse of schematic.rotate_offset: world column -> file column.
			local inv = {}
			for z = 0, s.size.z - 1 do
				for x = 0, s.size.x - 1 do
					local o = schem.rotate_offset(s.size, {x = x, y = 0, z = z}, rotation)
					inv[(b.min.x + o.x) .. "," .. (b.min.z + o.z)] = {x, z}
				end
			end
			local function node(x, y, z)
				local f = inv[x .. "," .. z]
				local name
				if f and y >= pos.y and y <= b.max.y then
					name = s.at(f[1], y - pos.y, f[2])
				elseif y <= g then
					name = "mcl_core:stone"
				else
					name = "air"
				end
				return info_of(name), name
			end
			local st = {rotation = rotation, front = b.front, entrance = b.entrance,
				min = b.min, max = b.max,
				rect = {x1 = b.min.x, z1 = b.min.z, x2 = b.max.x, z2 = b.max.z}}
			local route, why = builder.check_door(st, g, node)
			eq(route ~= nil, true, id .. " door reachable at rotation " .. rotation .. ": " .. tostring(why))
		end
	end
end
