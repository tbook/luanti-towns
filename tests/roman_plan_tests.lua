-- Roman civic plan: counts, separation, connectivity and invariance (issue #148).
local eq, fails, planner = ...
local roman = dofile("src/roman_planner.lua")
local medieval_profile = assert(planner.landmark_profile(dofile("src/catalog.lua").snapshot()))

local row_depth = planner.row_depth(roman.content_profile())
local function copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = copy(v) end
	return out
end
-- Most tests exercise the full unwalled layout; walls are forced off (issue #546).
local function plan_at(x, z, seed, walls)
	local plan, why = planner.plan({x = x, z = z}, seed,
		{town_type = "roman", force_walls = walls or false})
	assert(plan, why)
	return plan
end
local function overlap(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end
local function landmarks(plan)
	local list = {}
	for _, name in ipairs(plan.site_order) do
		if plan.sites[name].kind == "landmark" then list[#list + 1] = plan.sites[name] end
	end
	return list
end

local plan = plan_at(100, -50, 7)
eq(plan.town_type, "roman", "Roman plan carries its town type")
eq(planner.validate(plan), true, "selected Roman plan passes authored validation")

-- Exact monument census: 21 placements from sixteen templates (vespasianum, #218;
-- temple_of_vesta, #352; hippodrome, #353; roman_odeon and roman_publican_office, #527;
-- roman_flesh_market on the forum's west edge).
local list = landmarks(plan)
eq(#list, 22, "22 monument placements")
local counts, names, n = {}, {}, 0
for _, s in ipairs(list) do
	counts[s.id] = (counts[s.id] or 0) + 1
	eq(names[s.name], nil, s.name .. " name is unique")
	names[s.name] = true
	eq(plan.sites[s.name], s, s.name .. " is keyed by its own name")
end
for id, want in pairs({arch = 2, roman_palace = 1, temple_of_jupiter = 1, temple_of_vesta = 1, temple = 2, domus = 2, small_domus = 1, basilica = 1, theatre = 1, amphitheater = 1, bath = 1, insula = 3, vespasianum = 1, hippodrome = 1, roman_odeon = 1, roman_publican_office = 1, roman_flesh_market = 1}) do
	eq(counts[id], want, id .. " count")
	n = n + 1
end
eq(counts.villa, nil, "villa remains absent from the Roman authored plan")
eq(n, 17, "seventeen templates")
eq(#plan.site_order, 24, "forum, forecourt and 22 monuments in site order")

-- Vespasianum (#218): one latrine at the far end of the east arm's north
-- frontage. Its -X opening turns to -z (rotation 270), toward the decumanus,
-- and its approach is the paved decumanus node just outside the opening.
do
	local v = plan.sites.vespasianum_east
	eq(v.id, "vespasianum", "vespasianum_east is a vespasianum")
	eq(v.arm, "east", "vespasianum_east on the east arm")
	eq(v.rotation, 270, "vespasianum rotation turns its opening to the decumanus")
	eq(v.facing.x == 0 and v.facing.z == -1, true, "vespasianum opening faces -z")
	-- This plan is centred at (100,-50): the origin rect 30..37 x 3..12 and
	-- approach (34,2) translate by the centre (the literal pins are below).
	local cx, cz = plan.center.x, plan.center.z
	eq(v.rect.x1 == cx + 30 and v.rect.z1 == cz + 3 and v.rect.x2 == cx + 37 and v.rect.z2 == cz + 12, true,
		"vespasianum rect at origin plan")
	eq(v.approach.pos.x == cx + 34 and v.approach.pos.z == cz + 2, true, "vespasianum approach on the decumanus")
end

-- Odeon and publican's office (#527), imported from the World 5 forum. The plan is
-- centred at (100,-50); the origin rects (odeon 15..25 x 3..23, office -15..-4 x
-- -23..-16) and entrances (20,4), (-10,-17) translate by the centre.
do
	local cx, cz = plan.center.x, plan.center.z
	local function at(r, x1, z1, x2, z2) return r.x1 == cx + x1 and r.z1 == cz + z1 and r.x2 == cx + x2 and r.z2 == cz + z2 end
	local o = plan.sites.odeon
	eq(o.id, "roman_odeon", "odeon template")
	eq(o.arm, "east", "odeon on the east arm")
	eq(o.rotation, 0, "odeon rotation 0")
	eq(o.facing.x == 0 and o.facing.z == -1, true, "odeon door faces -z, the decumanus")
	eq(at(o.rect, 15, 3, 25, 23), true, "odeon rect beside the forum's east edge")
	eq(o.entrance.x == cx + 20 and o.entrance.z == cz + 4, true, "odeon entrance")
	eq(o.approach.pos.x == cx + 20 and o.approach.pos.z == cz + 2, true, "odeon approach on the decumanus")
	local po = plan.sites.publican_office
	eq(po.id, "roman_publican_office", "publican's office template")
	eq(po.arm, "south", "publican's office on the south arm")
	eq(po.rotation, 180, "publican's office rotation 180")
	eq(po.facing.x == 0 and po.facing.z == 1, true, "publican's office door faces +z, the forum")
	eq(at(po.rect, -15, -23, -4, -16), true, "publican's office rect beside the cardo_south and forum")
	eq(po.entrance.x == cx - 10 and po.entrance.z == cz - 17, true, "publican's office entrance")
	eq(po.approach.pos.z == cz - 15, true, "publican's office approach on the forum's south edge")
	eq(po.rect.z1 - 1, plan.sites.bath.rect.z2, "publican's office meets the bath")
	-- Flesh market (#527 follow-up) on the forum's west edge, north of the decumanus.
	-- Its door (+x, rotation 0 as in the workshop) opens onto the forum; the rect
	-- is flush with the forum, the decumanus and ring_west.
	local m = plan.sites.flesh_market
	eq(m.id, "roman_flesh_market", "flesh market template")
	eq(m.arm, "west", "flesh market on the west arm")
	eq(m.rotation, 0, "flesh market rotation 0")
	eq(m.facing.x == 1 and m.facing.z == 0, true, "flesh market door faces +x, the forum")
	eq(at(m.rect, -38, 3, -16, 24), true, "flesh market rect beside the forum's west edge")
	eq(m.entrance.x == cx - 16 and m.entrance.z == cz + 8, true, "flesh market entrance")
	eq(m.approach.pos.x == cx - 15 and m.approach.pos.z == cz + 8, true, "flesh market approach on the forum paving")
	local ring_west, decumanus_west
	for _, st in ipairs(plan.streets) do
		if st.name == "ring_west" then ring_west = st end
		if st.name == "decumanus_west" then decumanus_west = st end
	end
	eq(m.rect.x1 - 1, ring_west.rect.x2, "flesh market flush with ring_west")
	eq(m.rect.z1 - 1, decumanus_west.rect.z2, "flesh market flush with the decumanus")
	eq(m.rect.x2 + 1, cx - 15, "flesh market flush with the forum's west edge")
	for _, other in ipairs(plan.site_order) do
		if other ~= "flesh_market" and plan.sites[other].rect then
			eq(overlap(m.rect, plan.sites[other].rect), false, "flesh market overlaps no site: " .. other)
		end
	end
	for _, b in ipairs(plan.blocks) do
		eq(overlap(m.rect, b.rect), false, "flesh market overlaps no block: " .. b.name)
	end

	for _, name in ipairs({"odeon", "publican_office"}) do
		for _, other in ipairs(plan.site_order) do
			if other ~= name and plan.sites[other].rect then
				eq(overlap(plan.sites[name].rect, plan.sites[other].rect), false, name .. " overlaps no site: " .. other)
			end
		end
		for _, b in ipairs(plan.blocks) do
			eq(overlap(plan.sites[name].rect, b.rect), false, name .. " overlaps no block: " .. b.name)
		end
	end
end

-- Arms: the theatre and amphitheater differ, and the bath uses the south arm.
eq(plan.sites.theatre.arm, "west", "theatre on the west arm")
-- Theatre (#600): the owner's theatre keeps rotation 0, so its front door (+Z) faces the
-- decumanus; the 23 x 20 footprint runs from the forum to ring_west and down to the bath.
eq(plan.sites.theatre.rotation, 0, "theatre rotation 0 (front door toward the decumanus)")
eq(plan.sites.theatre.rect.x1 == 62 and plan.sites.theatre.rect.z1 == -73
	and plan.sites.theatre.rect.x2 == 84 and plan.sites.theatre.rect.z2 == -54, true, "theatre rect at origin plan")
eq(plan.sites.theatre.entrance.x == 72 and plan.sites.theatre.entrance.z == -57, true, "theatre front door on the decumanus side of the footprint")
eq(plan.sites.amphitheater.arm, "east", "amphitheater on the east arm, outside the ring")
eq(plan.sites.bath.arm, "south", "bath on the south arm")
for _, name in ipairs({"temple_east", "temple_west"}) do
	eq(plan.sites[name].arm, "north", name .. " beside the cardo")
	local r, f = plan.sites[name].rect, plan.sites.forum.rect
	eq(r.z1 - f.z2 <= 5, true, name .. " is near the forum")
end

-- No overlaps among monuments, forum and streets; all inside the boundary.
local solids = {}
for _, name in ipairs(plan.site_order) do solids[#solids + 1] = plan.sites[name] end
for i = 1, #solids do
	local r = solids[i].rect
	local inside, inside_main = false, false
	for k, b in ipairs(plan.boundary.rects) do
		local ok = r.x1 >= b.x1 and r.z1 >= b.z1 and r.x2 <= b.x2 and r.z2 <= b.z2
		inside = inside or ok
		if k == 1 then inside_main = ok end
	end
	eq(inside, true, solids[i].name .. " inside the construction boundary")
	eq(inside_main, not solids[i].terminal, solids[i].name .. " in the main rectangle unless terminal")
	for j = i + 1, #solids do
		eq(overlap(r, solids[j].rect), false, solids[i].name .. " / " .. solids[j].name .. " disjoint")
	end
end
-- Streets: four principal arms, the nine ring bands (issues #164, #202,
-- #353), then one exit strip beyond each arch (issue #385).
eq(#plan.streets, 17, "four arms, eleven ring bands and two arch exits")
local arm_streets, ring_streets = {}, {}
for i, st in ipairs(plan.streets) do
	eq(st.kind, (i <= 4 or st.exit) and "principal" or "secondary", st.name .. " kind")
	if st.kind == "secondary" then
		-- #522: ring_west narrows to four; #558: ring_south_outer and the bath
		-- streets are four wide and ring_south_west two; the other bands stay five.
		local want_width = ({ring_west = 4, ring_south_outer = 4, ring_south_west = 2,
			ring_bath_west = 4, ring_bath_east = 4})[st.name] or 5
		eq(st.width, want_width, st.name .. " width metadata")
		eq(math.min(st.rect.x2 - st.rect.x1 + 1, st.rect.z2 - st.rect.z1 + 1), want_width,
			st.name .. " paved width")
	end
	if st.exit then eq(i > 15, true, st.name .. " follows the ring bands")
	elseif i <= 4 then arm_streets[st.arm] = st else ring_streets[st.ring] = st end
end
for _, st in ipairs(plan.streets) do
	for _, s in ipairs(list) do
		eq(overlap(st.rect, s.rect), false, st.name .. " does not enter " .. s.name)
	end
end
-- Streets meet only at designed junctions. Crossings (overlap): the north
-- bands cross the cardo, the north and north_outer bands cross the east and
-- west bands, the east arm crosses the east band, and (#353) the south and
-- south_outer bands run on across the east band. Abutments (touching, no
-- overlap): south, south_west and east_outer meet their arms at T-junctions,
-- and east_outer ends against the south band. Both western bands cross the
-- decumanus to reach the bath (#470).
local function abuts(a, b)
	if overlap(a, b) then return false end
	local side_x = a.x2 + 1 == b.x1 or b.x2 + 1 == a.x1
	local side_z = a.z2 + 1 == b.z1 or b.z2 + 1 == a.z1
	if side_x then return b.z1 <= a.z2 and a.z1 <= b.z2 end
	if side_z then return b.x1 <= a.x2 and a.x1 <= b.x2 end
	return false
end
local crossings = {
	["cardo_north/ring_north"] = true, ["cardo_north/ring_north_outer"] = true,
	["decumanus_east/ring_east"] = true,
	["ring_north/ring_east"] = true, ["ring_north/ring_west"] = true, ["decumanus_west/ring_west"] = true,
	["ring_north/ring_west_outer"] = true,
	["decumanus_west/ring_west_outer"] = true,
	["ring_north_outer/ring_east"] = true, ["ring_north_outer/ring_west"] = true,
	["ring_south/ring_east"] = true, ["ring_south_outer/ring_east"] = true,
}
local abutments = {
	["cardo_south/ring_south"] = true,
	["cardo_south/ring_south_outer"] = true,
	["cardo_south/ring_south_west"] = true,
	["ring_south_west/ring_bath_west"] = true, ["ring_south_west/ring_bath_east"] = true,
	["decumanus_east/ring_east_outer"] = true, ["ring_south/ring_east_outer"] = true,
}
for i = 1, #plan.streets do for j = i + 1, #plan.streets do
	local a, b = plan.streets[i], plan.streets[j]
	local name = a.name .. "/" .. b.name
	eq(overlap(a.rect, b.rect), crossings[name] == true, name .. " overlap only at designed crossings")
	eq(abuts(a.rect, b.rect), abutments[name] == true, name .. " abuts only at designed junctions")
end end
local R = {n = ring_streets.north.rect, e = ring_streets.east.rect,
	s = ring_streets.south.rect, w = ring_streets.west.rect}
-- Declared band spans (issue #200): each band's compass extent across its arm.
for _, band in ipairs(roman.layout.bands) do
	local r = ring_streets[band.name].rect
	local x_axis = band.arm == "north" or band.arm == "south"
	local c = x_axis and plan.center.x or plan.center.z
	local lo, hi = x_axis and r.x1 or r.z1, x_axis and r.x2 or r.z2
	eq(lo, band.span[1] + c, band.name .. " band starts at its declared span")
	eq(hi, band.span[2] + c, band.name .. " band ends at its declared span")
end
-- Literal pins (issues #200, #202): the ring at the origin, as x1, z1, x2, z2.
-- Issue #461 narrows each band to five nodes from its forum-facing edge.
-- The east_outer span extends south by one node to retain its T-junction.
do
	local p0 = assert(planner.plan({x = 0, z = 0}, 1, {town_type = "roman"}))
	local pins = {
		north = {-89, 34, 81, 38}, north_outer = {-89, 66, 81, 70},
		south = {3, -47, 81, -43}, south_outer = {3, -78, 81, -75},
		east = {38, -87, 42, 70}, west = {-42, -23, -39, 79},
		west_outer = {-72, -23, -68, 40}, south_west = {-89, -78, -4, -77},
		bath_west = {-71, -76, -68, -68}, bath_east = {-43, -76, -40, -68},
		east_outer = {67, -42, 71, -4},
	}
	for name, want in pairs(pins) do
		local r
		for _, st in ipairs(p0.streets) do if st.ring == name then r = st.rect end end
		assert(r, "ring band " .. name .. " is planned")
		local got = {r.x1, r.z1, r.x2, r.z2}
		for i, k in ipairs({"x1", "z1", "x2", "z2"}) do
			eq(got[i], want[i], "ring " .. name .. " " .. k .. " at the origin")
		end
	end
end
eq(R.n.z2 - R.n.z1 + 1, 5, "ring is five nodes wide")
-- Outer bands use the same five-node width.
eq(ring_streets.north_outer.rect.z2 - ring_streets.north_outer.rect.z1 + 1, 5, "north outer band is five nodes wide")
eq(ring_streets.south_outer.rect.z2 - ring_streets.south_outer.rect.z1 + 1, 4, "south outer band is four nodes wide")
-- Crossings: the north and east arms pass through the ring.
for _, arm in ipairs({"north", "east"}) do
	local a, band = arm_streets[arm].rect, ring_streets[arm].rect
	local beyond = arm == "north" and a.z2 > band.z2 or a.x2 > band.x2
	eq(beyond, true, arm .. " arm continues past the ring")
	eq(overlap(a, band), true, arm .. " arm crosses its ring band")
end
-- The south band abuts its arm; the west band crosses its arm (#470).
local sa, wa = arm_streets.south.rect, arm_streets.west.rect
eq(R.s.x1, sa.x2 + 1, "south band starts beside the south arm")
eq(R.s.z1 >= sa.z1 and R.s.z2 <= sa.z2, true, "south band meets the south arm")
eq(overlap(R.s, sa), false, "south band does not cross the south arm")
eq(R.w.z1, plan.sites.bath.rect.z2 + 1, "west band reaches the bath")
eq(R.w.x1 >= wa.x1 and R.w.x2 <= wa.x2, true, "west band meets the west arm")
eq(overlap(R.w, wa), true, "west band crosses the west arm")
-- The western bands meet the bath on the north (#470); south_west meets it
-- on the south (#353), stopping short of the east (door) face. Other bands
-- keep three nodes clear.
local bath = plan.sites.bath.rect
eq(plan.sites.bath.entrance.z * 2, R.s.z1 + R.s.z2, "bath entrance aligns with the south ring centre")
local cx0, cz0 = plan.center.x, plan.center.z
for name, st in pairs(ring_streets) do
	if name ~= "south_west" and name ~= "west" and name ~= "west_outer"
			and name ~= "bath_west" and name ~= "bath_east" then
		eq(overlap(st.rect, {x1 = bath.x1 - 3, z1 = bath.z1 - 3, x2 = bath.x2 + 3, z2 = bath.z2 + 3}), false,
			"ring " .. name .. " keeps 3 nodes clear of the bath")
		eq(st.rect.x2 >= cx0 - 3 or st.rect.z2 >= cz0 - 3, true, "ring " .. name .. " is outside the south-west quadrant")
	end
end
do
	local sw = ring_streets.south_west.rect
	eq(overlap(sw, bath), false, "ring south_west does not overlap the bath")
	eq(sw.x2 <= bath.x2, true, "ring south_west does not reach past the bath's east (door) face")
	eq(sw.x1, bath.x1, "ring south_west starts at the bath's west edge")
	-- #558: two short streets join the bath's south entrances to south_west.
	-- Each meets the bath face and south_west and covers its entrance steps.
	for name, steps in pairs({bath_west = {-71, -68}, bath_east = {-43, -40}}) do
		local c = ring_streets[name].rect
		eq(c.z2, bath.z1 - 1, "ring " .. name .. " meets the bath face")
		eq(c.z1, sw.z2 + 1, "ring " .. name .. " meets ring south_west")
		eq(c.x1 <= steps[1] + cx0 and c.x2 >= steps[2] + cx0, true, "ring " .. name .. " covers its bath entrance")
		eq(c.x1 >= bath.x1 and c.x2 <= bath.x2, true, "ring " .. name .. " lies in front of the bath")
	end
end

-- Monuments: the basilica inside the ring, the domus and the amphitheater outside.
local function inside_ring(r)
	return r.x1 > R.w.x2 and r.x2 < R.e.x1 and r.z1 > R.s.z2 and r.z2 < R.n.z1
end
local function outside_ring(r)
	for _, b in pairs(R) do if overlap(r, b) then return false end end
	return not inside_ring(r)
end
eq(inside_ring(plan.sites.basilica.rect), true, "basilica is inside the ring")
for _, name in ipairs({"domus_1", "domus_3", "domus_4", "amphitheater"}) do
	eq(outside_ring(plan.sites[name].rect), true, name .. " is outside the ring")
end
eq(plan.sites.domus_1.ring, "east", "domus_1 flush against the east band")
eq(plan.sites.domus_1.arm, nil, "domus_1 has no arm")
eq(plan.sites.basilica.arm, "east", "basilica on the east arm")
eq(plan.sites.basilica.rotation, 0, "basilica rotation keeps its door (+z) to the decumanus")
eq(plan.sites.basilica.facing.x == 0 and plan.sites.basilica.facing.z == 1, true, "basilica door faces +z")
-- The basilica with its curia fills the forum-edge frontage from the forum to ring_east.
eq(plan.sites.basilica.rect.x1 == plan.sites.forum.rect.x2 + 1, true, "basilica is flush with the forum edge")
eq(plan.sites.basilica.rect.x2 + 1 == R.e.x1, true, "basilica meets ring_east")
eq(plan.sites.domus_3.arm, "east", "domus_3 on the east arm")
eq(plan.sites.domus_4.arm, "west", "domus_4 on the west arm")
-- The amphitheater stands in the north-east, beyond the ring's east band.
local amph = plan.sites.amphitheater.rect
eq(amph.x1 > R.e.x2 and amph.z1 > cz0, true, "amphitheater is in the north-east outside the ring")
eq(amph.x1 == R.e.x2 + 1, true, "amphitheater is flush with the east band (#518)")
-- East/west arms reach arches at 59; north reaches its forecourt at 57;
-- south extends to the palace at 72 (#462).
for arm, st in pairs(arm_streets) do
	local r = st.rect
	eq(math.max(r.x2 - r.x1 + 1, r.z2 - r.z1 + 1), arm == "north" and 57 or arm == "south" and 72 or arm == "east" and 58 or 59, arm .. " arm length")
end

-- Pavement: every approach node is paved and connected to the forum.
local paved = {}
local function pave(r)
	for z = r.z1, r.z2 do for x = r.x1, r.x2 do paved[x .. "," .. z] = true end end
end
pave(plan.sites.forum.rect)
pave(plan.sites.jupiter_forecourt.rect)
for _, st in ipairs(plan.streets) do pave(st.rect) end
-- Arch passages are walkable connections, but are not street pavement.
local walkable = copy(paved)
for _, site in ipairs(list) do
 if site.passage then
  local r = site.passage
  for z = r.z1, r.z2 do for x = r.x1, r.x2 do walkable[x .. "," .. z] = true end end
 end
end
local seen, queue = {}, {{plan.sites.forum.approach.pos.x, plan.sites.forum.approach.pos.z}}
seen[queue[1][1] .. "," .. queue[1][2]] = true
local qi = 1
while qi <= #queue do
	local p = queue[qi]; qi = qi + 1
	for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
		local x, z = p[1] + d[1], p[2] + d[2]
		local k = x .. "," .. z
		if walkable[k] and not seen[k] then seen[k] = true; queue[#queue + 1] = {x, z} end
	end
end
for _, s in ipairs(list) do
	local k = s.approach.pos.x .. "," .. s.approach.pos.z
	eq(paved[k], true, s.name .. " approach is paved")
	eq(seen[k], true, s.name .. " approach reaches the forum")
end

-- #464: every boundary opening reaches the forum through paved streets.
for _, e in ipairs(dofile("src/town_roads.lua").exits(plan)) do
 local x, z = e.x - e.direction.x, e.z - e.direction.z
 eq(seen[x .. "," .. z], true, "boundary exit reaches forum")
end

-- Each street ends at its arch's near face with the opening on the centreline.
local cx, cz = plan.center.x, plan.center.z
local by_arm = {}
for _, st in ipairs(plan.streets) do if st.arm and not st.exit then by_arm[st.arm] = st end end
for arm, st in pairs(by_arm) do
	local arch = plan.sites[roman.layout.arms[arm].arch or ""]
	if arch then
		local a = arch.approach.pos
		eq(st.rect.x1 <= a.x and a.x <= st.rect.x2 and st.rect.z1 <= a.z and a.z <= st.rect.z2, true,
			arm .. " arch approach lies on its street")
		local step = ({north = {0, 1}, south = {0, -1}, east = {1, 0}, west = {-1, 0}})[arm]
		eq(paved[(a.x + step[1]) .. "," .. (a.z + step[2])], nil, arm .. " street stops at the arch")
		eq(arch.facing.x, -step[1], arm .. " arch faces the forum x")
		eq(arch.facing.z, -step[2], arm .. " arch faces the forum z")
		local lateral = step[1] == 0 and a.x - cx or a.z - cz
		eq(lateral == -1 or lateral == 0, true, arm .. " arch opening sits mid-street")
		local entry = dofile("src/catalog.lua").entries.arch
		eq(arch.size.x * arch.size.z, entry.size.x * entry.size.z, arm .. " arch uses the full catalog box")
	end
end

-- Doors face their streets, including the recessed bath and basilica doors.
for _, name in ipairs({"bath", "basilica"}) do
	local s = plan.sites[name]
	local e, a = s.entrance, s.approach.pos
	eq(overlap(s.rect, {x1 = a.x, z1 = a.z, x2 = a.x, z2 = a.z}), false,
		name .. " approach is outside its box")
	eq((a.x - e.x) * s.facing.x + (a.z - e.z) * s.facing.z > 1, true, name .. " door is recessed")
end

-- Temple doors face the forum (-z from the north arm) and their approach is
-- forum pavement; the recessed door still sits inside its box.
for _, name in ipairs({"temple_east", "temple_west"}) do
	local s = plan.sites[name]
	local e, a = s.entrance, s.approach.pos
	local f = plan.sites.forum.rect
	eq(s.rotation, 270, name .. " rotation turns the door to the forum")
	eq(s.facing.x == 0 and s.facing.z == -1, true, name .. " door faces -z, the forum")
	eq(overlap(f, {x1 = a.x, z1 = a.z, x2 = a.x, z2 = a.z}), true, name .. " approach lies on the forum")
	eq(overlap(s.rect, {x1 = a.x, z1 = a.z, x2 = a.x, z2 = a.z}), false,
		name .. " approach is outside its box")
	eq(overlap(s.rect, {x1 = e.x, z1 = e.z, x2 = e.x, z2 = e.z}), true, name .. " entrance is inside its box")
	eq((a.x - e.x) * s.facing.x + (a.z - e.z) * s.facing.z > 1, true, name .. " door is recessed")
end

-- Lanes (issue #172): each principal arm carries a central lane of cobble
-- slabs, two nodes narrower than the street, from the forum edge to the node
-- before its arch. Edge nodes stay blocks, the arch approach stays a block.
for _, arm in ipairs({"north", "south", "east", "west"}) do
	local st = arm_streets[arm]
	local lane = st.lane
	eq(lane ~= nil and lane.material, "mcl_stairs:slab_cobble", arm .. " arm has a cobble slab lane")
	local r = st.rect
	local along = (arm == "north" or arm == "south") and "z" or "x"
	local across = along == "z" and "x" or "z"
	local arch_far = arm == "north" or arm == "east" -- the arch sits at the far end
	local e = {x1 = r.x1, z1 = r.z1, x2 = r.x2, z2 = r.z2}
	e[across .. "1"] = r[across .. "1"] + 1
	e[across .. "2"] = r[across .. "2"] - 1
	if arch_far then e[along .. "2"] = r[along .. "2"] - 1 else e[along .. "1"] = r[along .. "1"] + 1 end
	eq(lane.rect.x1 == e.x1 and lane.rect.z1 == e.z1 and lane.rect.x2 == e.x2 and lane.rect.z2 == e.z2, true,
		arm .. " lane is the central four nodes up to the arch approach")
	eq(overlap(lane.rect, plan.sites.forum.rect), false, arm .. " lane stays off the forum")
	for _, s in ipairs(list) do
		eq(overlap(lane.rect, s.rect), false, arm .. " lane stays off " .. s.name)
	end
	eq(lane.rect[across .. "2"] - lane.rect[across .. "1"] + 1, 4, arm .. " lane is four nodes across")
	local spec = roman.layout.arms[arm]
	local end_site = plan.sites[spec.arch or (spec.terminal.forecourt and spec.terminal.forecourt.name or spec.terminal.name)]
	local ap = end_site.approach.pos
	eq(overlap(lane.rect, {x1 = ap.x, z1 = ap.z, x2 = ap.x, z2 = ap.z}), false,
		arm .. " end approach is not laned")
end
for _, st in ipairs(plan.streets) do
	if st.kind == "secondary" then eq(st.lane, nil, st.name .. " (ring) has no lane") end
end
eq(plan.sites.forum.lane, nil, "forum has no lane")
for _, s in ipairs(list) do eq(s.lane, nil, s.name .. " has no lane") end
local medieval_lanes = 0
for _, st in ipairs(planner.plan({x = 0, z = 0}, 1, {landmarks = medieval_profile}).streets) do
	if st.lane then medieval_lanes = medieval_lanes + 1 end
end
eq(medieval_lanes, 0, "medieval streets have no lanes")
local lane_layout = copy(roman.layout)
lane_layout.profiles.lane.width = 6
local no_lane, lane_why = roman.plan({x = 0, z = 0}, 1, lane_layout, row_depth)
eq(no_lane, nil, "a lane as wide as the street is rejected")
eq(lane_why:find("does not fit", 1, true) ~= nil, true, "lane width reason")
lane_layout = copy(roman.layout)
lane_layout.arms.north.profile = "missing"
no_lane, lane_why = roman.plan({x = 0, z = 0}, 1, lane_layout, row_depth)
eq(no_lane, nil, "an unknown street profile is rejected")
eq(lane_why:find("unknown profile", 1, true) ~= nil, true, "unknown profile reason")

-- Blocks and frontage (issue #149).
eq(#plan.blocks > 0 and #plan.frontage > 0, true, "plan has blocks and frontage")
eq(row_depth, 9, "catalog row depth for ordinary templates")
local function in_rect(r, x, z) return x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 end
local function owner_rect(f)
	if f.square then return plan.sites[f.square].rect, plan.sites[f.square].material end
	return plan.streets[f.street].rect, plan.streets[f.street].material
end
local arms_faced, ring_faced, forum_runs = {}, {}, 0
for i, b in ipairs(plan.blocks) do
	eq(b.id, i, "block " .. i .. " id is contiguous")
	for _, s in ipairs(list) do
		eq(overlap(b.rect, s.rect), false, b.name .. " avoids " .. s.name)
		local a = s.approach.pos
		eq(in_rect(b.rect, a.x, a.z), false, b.name .. " leaves " .. s.name .. " approach open")
	end
	eq(overlap(b.rect, plan.sites.forum.rect), false, b.name .. " avoids the forum")
	for _, st in ipairs(plan.streets) do eq(overlap(b.rect, st.rect), false, b.name .. " avoids " .. st.name) end
	for j = 1, i - 1 do eq(overlap(b.rect, plan.blocks[j].rect), false, b.name .. " disjoint from block " .. j) end
	for _, fid in ipairs(b.frontage) do eq(plan.frontage[fid].block, i, "frontage " .. fid .. " belongs to " .. b.name) end
end
for i, f in ipairs(plan.frontage) do
	eq(f.id, i, "frontage " .. i .. " id is contiguous")
	local b = plan.blocks[f.block]
	local dx, dz = f.facing.x, f.facing.z
	eq(f.side, ({["0,-1"] = "-z", ["0,1"] = "+z", ["-1,0"] = "-x", ["1,0"] = "+x"})[dx .. "," .. dz],
		"frontage " .. i .. " side matches facing")
	eq((f.rect.x2 - f.rect.x1 + 1) * (f.rect.z2 - f.rect.z1 + 1), f.length, "frontage " .. i .. " length")
	local depth = dx == 0 and b.size.z or b.size.x
	eq(depth >= row_depth, true, "frontage " .. i .. " block is at least one row deep")
	local sr, material = owner_rect(f)
	eq(f.material, material, "frontage " .. i .. " material")
	for z = f.rect.z1, f.rect.z2 do for x = f.rect.x1, f.rect.x2 do
		eq(in_rect(b.rect, x, z), true, "frontage " .. i .. " lies in its block")
		eq(in_rect(sr, x + dx, z + dz), true, "frontage " .. i .. " faces its pavement")
		eq((dx == 0 and (z == (dz < 0 and b.rect.z1 or b.rect.z2)))
			or (dz == 0 and (x == (dx < 0 and b.rect.x1 or b.rect.x2))), true,
			"frontage " .. i .. " is on the block edge")
	end end
	if f.square then
		eq(f.square == "forum" or f.square == "jupiter_forecourt", true, "square frontage names the forum or forecourt")
		if f.square == "forum" then forum_runs = forum_runs + 1 end
	else
		local st = plan.streets[f.street]
		if st.arm then arms_faced[st.arm] = true else ring_faced[st.ring] = true end
	end
end
for _, arm in ipairs({"south", "west"}) do
	eq(arms_faced[arm], true, arm .. " arm has street frontage")
end
-- #527: the odeon replaces block east_forum_north, so the east arm has none.
eq(arms_faced.east, nil, "east arm has no block frontage")
-- Issue #202: the authored block list gives the north arm no block frontage.
eq(arms_faced.north, nil, "north arm has no block frontage")
for _, band in ipairs({"north", "north_outer", "east", "south", "west"}) do
	eq(ring_faced[band], true, band .. " ring band has frontage")
end
-- Ring-relative blocks stand flush against the ring's outer and inner sides.
local ring_blocks = {}
for _, b in ipairs(plan.blocks) do
	if b.ring then
		ring_blocks[#ring_blocks + 1] = b
		local band = ring_streets[b.ring].rect
		local side = b.side
		local flush = (side == "+z" and b.rect.z1 == band.z2 + 1) or (side == "-z" and b.rect.z2 == band.z1 - 1)
			or (side == "+x" and b.rect.x1 == band.x2 + 1) or (side == "-x" and b.rect.x2 == band.x1 - 1)
		eq(flush, true, b.name .. " is flush against the ring")
		local faces = false
		for _, fid in ipairs(b.frontage) do
			if plan.frontage[fid].street_name == "ring_" .. b.ring then faces = true end
		end
		eq(faces, true, b.name .. " has frontage facing the ring")
	end
end
eq(#ring_blocks, 23, "twenty-three ring-relative blocks including the bath-side row, southern edge and hippodrome_east")
-- Issue #354: ten ring blocks follow the earlier blocks (northwest split by #464).
local ring_sides = {"-z", "+z", "+z", "+z", "+x", "+z", "-z", "-x", "-z", "+z", "-x", "-z", "+z", "+z", "+z", "-z", "+x", "-x", "+x", "-x", "-z", "-z", "-x"}
for i, want in ipairs(ring_sides) do
	eq(ring_blocks[i] and ring_blocks[i].side, want, "ring block " .. i .. " uses the expected side")
end
-- Issue #352: Vesta takes the south forum edge, so block south_east_inner's
-- forum run is gone. The theatre (#470) replaces the southwest run too. The
-- flesh market now takes the west edge (its block west_forum_north is gone),
-- and the odeon (#527) the east edge: every forum edge holds a landmark.
eq(forum_runs, 0, "no forum edge carries block frontage")
local forum_sides = {}
for _, f in ipairs(plan.frontage) do if f.square == "forum" then forum_sides[f.side] = true end end
eq(forum_sides["+x"], nil, "the west forum edge carries no frontage (flesh market)")
eq(forum_sides["-x"], nil, "the east forum edge carries no frontage (odeon, #527)")
eq(forum_sides["+z"], nil, "the south forum edge carries no frontage (Vesta, #352)")
eq(plan_at(5, 5, 1).blocks[1].rect.x1 - 5, plan.blocks[1].rect.x1 - 100, "blocks translate with the centre")
local none0, why0 = roman.plan({x = 0, z = 0}, 1)
eq(none0, nil, "blocks need a catalog row depth")
eq(why0:find("row depth", 1, true) ~= nil, true, "missing row depth reason")
local shallow = roman.plan({x = 0, z = 0}, 1, nil, row_depth - 1)
-- Depth is the axis perpendicular to the block's side: x for east/west sides,
-- z for north/south sides. blocks[1] is south_east_inner, on a +x side.
local sb = shallow.blocks[1]
local depth = (sb.side == "+x" or sb.side == "-x") and sb.size.x or sb.size.z
eq(sb.side, "+x", "first block is on a +x side")
eq(depth, row_depth - 1, "block depth follows the row depth policy")

-- Same civic arrangement for every seed; a different centre only translates it.
-- Population (issue #150) is seeded and is compared in roman_population_tests.
local function normalise(p, dx, dz)
	local out = copy(p)
	out.seed, out.center = nil, nil
	out.reservations, out.shortages, out.content, out.objects = nil, nil, nil, nil
	local function shift(t)
		if type(t) ~= "table" then return end
		for _, k in ipairs({"x", "x1", "x2"}) do if t[k] then t[k] = t[k] - dx end end
		for _, k in ipairs({"z", "z1", "z2"}) do if t[k] then t[k] = t[k] - dz end end
		for k, v in pairs(t) do
			if k ~= "size" and k ~= "facing" and k ~= "width" and k ~= "depth" then shift(v) end
		end
	end
	shift(out)
	return out
end
local function same(a, b, path, bad)
	if type(a) ~= "table" or type(b) ~= "table" then
		if a ~= b then bad[#bad + 1] = path end
		return
	end
	for k, v in pairs(a) do same(v, b[k], path .. "." .. tostring(k), bad) end
	for k in pairs(b) do if a[k] == nil then bad[#bad + 1] = path .. "." .. tostring(k) end end
end
local base = normalise(plan, 100, -50)
for _, c in ipairs({{100, -50, 123456}, {100, -50, 1}, {-3000, 777, 42}, {0, 0, 0}}) do
	local other = normalise(plan_at(c[1], c[2], c[3]), c[1], c[2])
	local bad = {}
	same(base, other, "plan", bad)
	eq(#bad, 0, ("civic geometry identical at (%d,%d) seed %d %s"):format(c[1], c[2], c[3], bad[1] or ""))
end
eq(plan_at(0, 0, 9).seed, 9, "seed is recorded")

-- Bad layouts are reported, not built.
local bad_layout = copy(roman.layout)
bad_layout.landmarks[1].rotation = 90
local none, why = roman.plan({x = 0, z = 0}, 1, bad_layout, row_depth)
eq(none, nil, "a door turned away from its street is rejected")
eq(why:find("does not face its street", 1, true) ~= nil, true, "rotation mismatch reason")
bad_layout = copy(roman.layout)
bad_layout.landmarks[1].at = bad_layout.landmarks[4].at
none, why = roman.plan({x = 0, z = 0}, 1, bad_layout, row_depth)
eq(none, nil, "overlapping monuments fail validation")
eq(why:find("overlap", 1, true) ~= nil, true, "overlap reason")
bad_layout = copy(roman.layout)
bad_layout.landmarks[2].name = bad_layout.landmarks[1].name
local detail
none, why, detail = roman.plan({x = 0, z = 0}, 1, bad_layout, row_depth)
eq(none, nil, "duplicate monument names are rejected")
eq(detail and detail.code, "invalid_layout", "duplicate monument name reports invalid_layout")
eq(why:find("duplicate site name", 1, true) ~= nil, true, "duplicate name reason")
-- Ring bands (issue #200): an unknown arm, a missing or malformed span and a
-- duplicate band name are rejected.
local function band_edit(edit)
	local l = copy(roman.layout)
	edit(l.bands)
	return roman.plan({x = 0, z = 0}, 1, l, row_depth)
end
none, why = band_edit(function(b) b[1].arm = "up" end)
eq(none, nil, "a ring band on an unknown arm is rejected")
eq(why:find("unknown arm", 1, true) ~= nil, true, "unknown band arm reason")
none, why = band_edit(function(b) b[2].span = nil end)
eq(none, nil, "a ring band without a span is rejected")
eq(why:find("malformed span", 1, true) ~= nil, true, "missing band span reason")
none, why = band_edit(function(b) b[3].span = {38, -47} end)
eq(none, nil, "a ring band with a reversed span is rejected")
eq(why:find("malformed span", 1, true) ~= nil, true, "reversed band span reason")
none, why = band_edit(function(b) b[4].span = {3} end)
eq(none, nil, "a ring band with a one-element span is rejected")
none, why, detail = band_edit(function(b) b[2].name = b[1].name end)
eq(none, nil, "duplicate ring band names are rejected")
eq(detail and detail.code, "invalid_layout", "duplicate band name reports invalid_layout")
eq(why:find("duplicate band name", 1, true) ~= nil, true, "duplicate band name reason")
none, why = band_edit(function(b) b[1] = 5 end)
eq(none, nil, "a band entry that is not a table is rejected")
eq(why:find("band entries must be tables", 1, true) ~= nil, true, "non-table band reason")
none, why = band_edit(function(b) b[1].from = "18" end)
eq(none, nil, "a non-numeric band from is rejected")
eq(why:find("malformed from..to", 1, true) ~= nil, true, "non-numeric band from reason")
none, why = band_edit(function(b) b[2].to = nil end)
eq(none, nil, "a missing band to is rejected")
eq(why:find("malformed from..to", 1, true) ~= nil, true, "missing band to reason")
none, why = band_edit(function(b) b[1].to = 17 end)
eq(none, nil, "a band with from past to is rejected")
eq(why:find("from past to", 1, true) ~= nil, true, "reversed band from/to reason")
none, why = band_edit(function(b) b[3].from = 22.5 end)
eq(none, nil, "a fractional band from is rejected")
eq(why:find("whole nodes", 1, true) ~= nil, true, "fractional band from/to reason")

-- Input checks are shared with the medieval entry point; medieval stays default.
fails(function() planner.plan({x = 0.5, z = 0}, 1, {town_type = "roman"}) end,
	"site_center", "Roman planning checks the centre")
fails(function() planner.plan({x = 0, z = 0}, 2 ^ 40, {town_type = "roman"}) end,
	"seed", "Roman planning checks the seed")
local medieval = planner.plan({x = 0, z = 0}, 1, {landmarks = medieval_profile})
eq(medieval.town_type, "medieval", "default town type remains medieval")
eq(medieval.sites.cathedral ~= nil, true, "default plan keeps medieval civic sites")

-- Lane invariants (issue #172). These run in the quick group, unlike the
-- builder tests. A door approach must never lie on a lane cell: the floor of
-- an approach must be a full block, because preflight.check_door rejects a
-- door whose approach floor is a partial (slab) node. Only arms carry lanes.
do
	local function in_r(r, x, z) return x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 end
	local function lane_cells_of(plan)
		local out = {}
		for _, st in ipairs(plan.streets) do if st.lane then out[#out + 1] = st.lane.rect end end
		return out
	end
	for _, seed in ipairs({1, 2, 3, 7, 11, 23}) do
		local p, why = planner.plan({x = 0, z = 0}, seed, {town_type = "roman"})
		assert(p, why)
		local lanes = lane_cells_of(p)
		eq(#lanes, 4, "seed " .. seed .. " has four arm lanes")
		local cells = {}
		for _, name in ipairs(p.site_order) do cells[#cells + 1] = {p.sites[name].approach.pos, name} end
		for _, b in ipairs(p.content.buildings) do cells[#cells + 1] = {b.approach, b.building_id} end
		local res = {p.reservations.jail}
		for _, s in ipairs(p.reservations.services) do res[#res + 1] = s end
		for _, r in ipairs(res) do
			if r.approach then cells[#cells + 1] = {r.approach, r.building_id} end
		end
		eq(#p.content.buildings > 0, true, "seed " .. seed .. " is populated")
		for _, c in ipairs(cells) do
			for _, lr in ipairs(lanes) do
				eq(in_r(lr, c[1].x, c[1].z), false,
					"seed " .. seed .. " approach of " .. c[2] .. " is not on a lane cell")
			end
		end
	end
end

-- Crossing precedence (issue #172): where a ring band crosses an arm's lane,
-- the lane cell is a slab (beats the gravel ring and the cobble street); ring
-- cells beside the arm are gravel; the street's edge columns stay cobble.
do
	local function in_r(r, x, z) return x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 end
	local TL = dofile("src/town_layout.lua")
	local p = planner.plan({x = 0, z = 0}, 1, {town_type = "roman"})
	assert(p)
	local pav = TL.pavement_map(p)
	local function at(x, z) return pav[x] and pav[x][z] end
	local ring_of = {}
	for _, st in ipairs(p.streets) do if st.ring then ring_of[st.ring] = st end end
	for _, arm in ipairs({"north", "east"}) do
		local st = nil
		for _, s in ipairs(p.streets) do if s.arm == arm and not s.exit then st = s end end
		local lane, band = st.lane.rect, ring_of[arm].rect
		-- along: the arm's axis, the band's thin axis; across: the other one.
		local along = (arm == "north" or arm == "south") and "z" or "x"
		local across = along == "z" and "x" or "z"
		local function cell(a, c)
			if along == "z" then return c, a end
			return a, c
		end
		local a = band[along .. "1"]
		local lx, lz = cell(a, lane[across .. "1"])
		eq(in_r(lane, lx, lz) and in_r(band, lx, lz), true, arm .. " crossing lane cell lies in the ring band")
		eq(at(lx, lz), "mcl_stairs:slab_cobble", arm .. " crossing lane cell is a slab")
		local gx, gz = cell(a, st.rect[across .. "1"] - 1)
		eq(in_r(band, gx, gz) and not in_r(st.rect, gx, gz), true, arm .. " gravel probe lies in the ring beside the arm")
		eq(at(gx, gz), ring_of[arm].material, arm .. " ring cell beside the arm is gravel")
		local ex, ez = cell(a, st.rect[across .. "1"])
		eq(at(ex, ez), "mcl_core:cobble", arm .. " crossing edge column stays cobble")
	end
end

-- Ring landmarks (issue #201): ring, side ("inner" or "outer") and at (the
-- compass coordinate of the low edge along the band) replace arm and side. The
-- fixture widens the four bands so one insula fits on each side, and it drops
-- the other monuments and the blocks. Rects are pinned: an offset by one node
-- along the band, or a flipped side, must fail here.
do
	local FIX = {
		{name = "north_outer", ring = "north", side = "outer", at = 6, rotation = 0,
			rect = {6, 61, 40, 87}, facing = {0, -1}},
		{name = "south_outer", ring = "south", side = "outer", at = 6, rotation = 180,
			rect = {6, -88, 40, -62}, facing = {0, 1}},
		{name = "west_outer", ring = "west", side = "outer", at = -42, rotation = 270,
			rect = {-88, -42, -62, -8}, facing = {1, 0}},
		{name = "east_outer", ring = "east", side = "outer", at = -42, rotation = 90,
			rect = {61, -42, 87, -8}, facing = {-1, 0}},
		{name = "north_inner", ring = "north", side = "inner", at = -38, rotation = 180,
			rect = {-38, 28, -4, 54}, facing = {0, 1}},
		{name = "south_inner", ring = "south", side = "inner", at = 3, rotation = 0,
			rect = {3, -55, 37, -29}, facing = {0, -1}},
		{name = "west_inner", ring = "west", side = "inner", at = -38, rotation = 90,
			rect = {-55, -38, -29, -4}, facing = {-1, 0}},
		{name = "east_inner", ring = "east", side = "inner", at = 3, rotation = 270,
			rect = {28, 3, 54, 37}, facing = {1, 0}},
	}
	local function ring_plan_with(edit)
		local specs = {}
		for i, w in ipairs(FIX) do
			specs[i] = {name = w.name, id = "insula", ring = w.ring, side = w.side, at = w.at, rotation = w.rotation}
		end
		if edit then edit(specs) end
		local l = copy(roman.layout)
		l.blocks, l.landmarks, l.main_rect = {}, specs, nil -- derived boundary: the fixture rings may leave main_rect
		l.arms.north = {street = "cardo_north", length = 59, profile = "lane", arch = "arch_north", arch_rotation = 0}
		l.arms.south = {street = "cardo_south", length = 59, profile = "lane", arch = "arch_south", arch_rotation = 180}
		l.bands = {
			{name = "north", arm = "north", from = 40, to = 45, span = {-54, 54}},
			{name = "south", arm = "south", from = 40, to = 45, span = {-54, 54}},
			{name = "east", arm = "east", from = 40, to = 45, span = {-54, 54}},
			{name = "west", arm = "west", from = 40, to = 45, span = {-54, 54}},
		}
		return roman.plan({x = 0, z = 0}, 1, l, row_depth)
	end

	local ring_plan, why = ring_plan_with()
	assert(ring_plan, why)
	eq(planner.validate(ring_plan), true, "ring landmark fixture passes authored validation")
	for _, w in ipairs(FIX) do
		local s = ring_plan.sites[w.name]
		eq(s ~= nil and s.kind == "landmark", true, w.name .. " is planned as a landmark")
		local r = s.rect
		eq(r.x1 == w.rect[1] and r.z1 == w.rect[2] and r.x2 == w.rect[3] and r.z2 == w.rect[4], true,
			w.name .. " stands flush against its band at the pinned rect")
		eq(s.facing.x == w.facing[1] and s.facing.z == w.facing[2], true, w.name .. " door faces the band")
		eq(s.ring, w.ring, w.name .. " records its ring")
		eq(s.arm, nil, w.name .. " has no arm")
		local band
		for _, st in ipairs(ring_plan.streets) do if st.ring == w.ring then band = st end end
		local a = s.approach.pos
		eq(in_rect(band.rect, a.x, a.z), true, w.name .. " approach lies on its ring band")
	end

	-- Every wrong rotation is rejected: the door must turn toward the band.
	for i, w in ipairs(FIX) do
		for _, delta in ipairs({90, 180}) do
			local bad, reason = ring_plan_with(function(s)
				s[i].rotation = (w.rotation + delta) % 360
			end)
			eq(bad, nil, w.name .. " rotation +" .. delta .. " is rejected")
			eq(reason:find("does not face its street", 1, true) ~= nil, true, w.name .. " wrong rotation reason")
		end
	end
	-- A flipped side (outer for inner) turns the door away from the band.
	for i, w in ipairs(FIX) do
		local bad, reason = ring_plan_with(function(s)
			s[i].side = w.side == "outer" and "inner" or "outer"
		end)
		eq(bad, nil, w.name .. " with the other side is rejected")
		eq(reason:find("does not face its street", 1, true) ~= nil, true, w.name .. " flipped side reason")
	end

	-- Malformed ring landmarks are reported, not built.
	local bad, reason, detail = ring_plan_with(function(s) s[1].ring = "missing" end)
	eq(bad, nil, "an unknown ring is rejected")
	eq(detail and detail.code, "invalid_layout", "unknown ring reports invalid_layout")
	eq(reason:find("invalid ring or side", 1, true) ~= nil, true, "unknown ring reason")
	bad, reason = ring_plan_with(function(s) s[2].side = "+x" end)
	eq(bad, nil, "a compass side on a ring landmark is rejected")
	eq(reason:find("invalid ring or side", 1, true) ~= nil, true, "compass side on ring reason")
	bad, reason = ring_plan_with(function(s) s[3].at = "-42" end)
	eq(bad, nil, "a non-numeric at is rejected")
	eq(reason:find("malformed at", 1, true) ~= nil, true, "non-numeric at reason")
	bad, reason = ring_plan_with(function(s) s[4].at = -41.5 end)
	eq(bad, nil, "a fractional at is rejected")
	eq(reason:find("malformed at", 1, true) ~= nil, true, "fractional at reason")
	bad, reason = ring_plan_with(function(s) s[5].arm = "north" end)
	eq(bad, nil, "a landmark with both ring and arm is rejected")
	eq(reason:find("sets both ring and arm", 1, true) ~= nil, true, "ring and arm reason")
	bad, reason = ring_plan_with(function(s) s[6].faces = "forum" end)
	eq(bad, nil, "a ring landmark with faces is rejected")
	eq(reason:find("sets faces on a ring landmark", 1, true) ~= nil, true, "ring faces reason")
end

-- Insulae and the authored layout (issue #202). Side coverage counts the
-- outside nodes of each insula side that are paved; `paved` above is built
-- from the forum and the streets alone, not from the planner's own numbers.
do
	local function side_nodes(r, side)
		local out = {}
		if side == "-z" then for x = r.x1, r.x2 do out[#out + 1] = {x, r.z1 - 1} end
		elseif side == "+z" then for x = r.x1, r.x2 do out[#out + 1] = {x, r.z2 + 1} end
		elseif side == "-x" then for z = r.z1, r.z2 do out[#out + 1] = {r.x1 - 1, z} end
		else for z = r.z1, r.z2 do out[#out + 1] = {r.x2 + 1, z} end end
		return out
	end
	-- Every side of each insula meets pavement.
	local want = {
		insula_north_east = {["-z"] = 35, ["+z"] = 35, ["-x"] = 27, ["+x"] = 27},
		insula_north_west = {["-z"] = 35, ["+z"] = 35, ["-x"] = 27, ["+x"] = 27},
		insula_south = {["-z"] = 35, ["+z"] = 35, ["-x"] = 27, ["+x"] = 27},
	}
	for _, name in ipairs({"insula_north_east", "insula_north_west", "insula_south"}) do
		local r = plan.sites[name].rect
		eq(plan.sites[name].id, "insula", name .. " is an insula")
		for _, side in ipairs({"-z", "+z", "-x", "+x"}) do
			local nodes = side_nodes(r, side)
			local n = 0
			for _, c in ipairs(nodes) do if paved[c[1] .. "," .. c[2]] then n = n + 1 end end
			eq(#nodes, (side == "-z" or side == "+z") and 35 or 27, name .. " " .. side .. " side length")
			eq(n, want[name][side], name .. " " .. side .. " side paved nodes")
		end
	end

	-- No monument overlaps the southern arch or Jupiter (the northern arch is gone).
	eq(plan.sites.arch_north, nil, "no northern arch")
	for _, s in ipairs(list) do
		if s.id ~= "arch" then
			for _, other in ipairs({"roman_palace", "temple_of_jupiter"}) do
				if s.name ~= other then
					eq(overlap(s.rect, plan.sites[other].rect), false, s.name .. " clear of " .. other)
				end
			end
		end
	end

	-- Boundary (#351, #462): the main rectangle plus both terminal compounds.
	local b = plan.boundary.rects[1]
	eq(b.x2 - b.x1 + 1, 171, "main rectangle is 171 nodes across")
	eq(b.z2 - b.z1 + 1, 167, "main rectangle is 167 nodes deep")
	eq(#plan.boundary.rects, 3, "main rectangle and two compounds")
	local k = plan.boundary.rects[2]
	eq(k.x2 - k.x1 + 1, 28, "compound is 28 nodes across")
	eq(k.z2 - k.z1 + 1, 31, "compound is 31 nodes deep")
	-- The palace compound extends site-search reach to 153 nodes from centre.
	local c = plan.center
	local pb = plan.bounds
	eq(math.max(c.x - pb.x1, pb.x2 - c.x, c.z - pb.z1, pb.z2 - c.z), 153, "bounds edge is 153 from the centre")

	-- Literal rects at the origin (seed 1): a one-node slip in any of these fails.
	local origin = assert(planner.plan({x = 0, z = 0}, 1, {town_type = "roman"}))
	local pins = {
		{"domus_1", 43, 39, 80, 60}, {"basilica", 15, -31, 37, -4},
		{"domus_3", 44, -41, 65, -4}, {"domus_4", -64, 3, -44, 33},
		{"amphitheater", 43, 3, 71, 31}, {"vespasianum_east", 30, 3, 37, 12},
		{"insula_north_east", 3, 39, 37, 65}, {"insula_north_west", -38, 39, -4, 65},
		{"insula_south", 3, -74, 37, -48},
		{"jupiter_forecourt", -10, 72, 9, 79}, {"temple_of_jupiter", -10, 80, 9, 106},
		{"temple_of_vesta", 3, -26, 14, -16}, {"hippodrome", -88, 41, -52, 65},
		-- #527: the odeon on the forum's east edge and the publican's office on its south edge.
		{"odeon", 15, 3, 25, 23}, {"publican_office", -15, -23, -4, -16},
		-- The flesh market on the forum's west edge (replaces west_forum_north and ring_west_inner_north).
		{"flesh_market", -38, 3, -16, 24},
	}
	local function rect_pin(r, pin, label)
		eq(r.x1, pin[2], label .. " x1")
		eq(r.z1, pin[3], label .. " z1")
		eq(r.x2, pin[4], label .. " x2")
		eq(r.z2, pin[5], label .. " z2")
	end
	for _, pin in ipairs(pins) do
		rect_pin(origin.sites[pin[1]].rect, pin, pin[1] .. " rect at the origin")
	end
	local block_pins = {
		{"south_east_inner", 3, -41, 11, -27},
		{"ring_north_inner_east", 15, 25, 37, 33},
		{"outer_north_east", 10, 71, 81, 79}, {"outer_north_west", -89, 71, -45, 79}, {"outer_north_west_east", -38, 71, -11, 79},
		{"ring_east_outer_south", 43, -74, 51, -48},
		-- Issue #354: the ten new blocks, in the authored order.
		{"ring_south_inner_east", 12, -42, 37, -34}, {"ring_north_inner_west", -38, 25, -16, 33},
		{"ring_east_inner_north", 29, 13, 37, 23},
		{"ring_south_outer_east", 53, -56, 81, -48}, {"ring_south_outer_inner_east", 53, -74, 81, -66},
		{"west_outer_west", -81, 6, -73, 33}, {"south_west_outer", -89, -87, -7, -79},
		-- #558: the nine-deep row between south_west and the bath, split round the bath streets.
		{"south_west_inner_west", -89, -76, -72, -68}, {"south_west_inner_middle", -67, -76, -44, -68},
		{"south_west_inner_east", -39, -76, -4, -68},
		{"east_amph_north", 73, 25, 81, 33}, {"east_outer_east", 72, -41, 80, -7},
		{"west_bath_east", -51, -23, -43, -4},
		{"west_bath_middle", -67, -23, -59, -4},
		{"west_bath_west", -81, -23, -73, -7},
		{"southeast_edge", 43, -87, 81, -79},
		{"palace_east_edge", 6, -87, 37, -79},
		-- #522: the row beside the hippodrome, between it and ring_west.
		{"hippodrome_east", -51, 39, -43, 65},
	}
	eq(#origin.blocks, #block_pins, "block count matches the authored list")
	local by_name = {}
	for _, b in ipairs(origin.blocks) do by_name[b.name] = b end
	for _, pin in ipairs(block_pins) do
		eq(by_name[pin[1]] ~= nil, true, pin[1] .. " block is planned")
		if by_name[pin[1]] then rect_pin(by_name[pin[1]].rect, pin, pin[1] .. " block rect at the origin") end
	end

	-- Many seeds and several centres validate.
	for _, c in ipairs({{0, 0}, {100, -50}, {-3000, 777}}) do
		for seed = 1, 100 do
			local p = planner.plan({x = c[1], z = c[2]}, seed, {town_type = "roman"})
			eq(p ~= nil and planner.validate(p) == true, true,
				("seed %d at (%d,%d) validates"):format(seed, c[1], c[2]))
		end
	end
end

-- Terminal landmark (issue #351): Jupiter ends the north arm behind a cobble
-- forecourt and projects out of the main rectangle in its own compound.
for _, c in ipairs({{0, 0}, {777, -333}, {-4200, 3100}}) do
	local p = plan_at(c[1], c[2], 1)
	local cx, cz = c[1], c[2]
	local function pin(r, x1, z1, x2, z2, label)
		eq(r.x1 == cx + x1 and r.z1 == cz + z1 and r.x2 == cx + x2 and r.z2 == cz + z2, true,
			label .. " at centre " .. cx .. "," .. cz)
	end
	local fore, jup, street = p.sites.jupiter_forecourt, p.sites.temple_of_jupiter, p.streets[1]
	eq(p.sites.arch_north, nil, "no northern arch")
	eq(jup.terminal, true, "Jupiter is the terminal landmark")
	eq(jup.rotation, 0, "Jupiter rotation")
	eq(fore.kind, "square", "the forecourt is a square")
	eq(fore.material, "mcl_core:cobble", "the forecourt is cobble")
	pin(fore.rect, -10, 72, 9, 79, "forecourt")
	pin(jup.rect, -10, 80, 9, 106, "Jupiter")
	pin(street.rect, -3, 15, 2, 71, "cardo_north")
	eq(fore.approach.pos.x == cx - 1 and fore.approach.pos.z == cz + 72, true, "forecourt approach")
	eq(jup.approach.pos.x == cx - 1 and jup.approach.pos.z == cz + 79, true, "Jupiter approach is on the forecourt")
	eq(jup.entrance.x == cx - 1 and jup.entrance.z == cz + 88, true, "Jupiter entrance")
	eq(jup.facing.x == 0 and jup.facing.z == -1, true, "Jupiter faces the forum")
	-- The street ends where the forecourt starts, and the forecourt abuts Jupiter.
	eq(street.rect.z2 + 1, fore.rect.z1, "street meets the forecourt")
	eq(fore.rect.z2 + 1, jup.rect.z1, "forecourt meets Jupiter")
	-- Pavement: forum -> cardo -> forecourt -> Jupiter's approach, node by node.
	local paved = {}
	for _, r in ipairs({p.sites.forum.rect, street.rect, fore.rect}) do
		for z = r.z1, r.z2 do for x = r.x1, r.x2 do paved[x .. "," .. z] = true end end
	end
	for z = cz, jup.approach.pos.z do
		eq(paved[(cx - 1) .. "," .. z], true, "pavement along the axis at z " .. (z - cz))
	end
	-- Boundary: main rectangle plus the terminal compounds, bounds their enclosure.
	eq(#p.boundary.rects, 3, "main rectangle plus two compounds")
	pin(p.boundary.rects[1], -89, -87, 81, 79, "main rectangle")
	pin(p.boundary.rects[2], -14, 80, 13, 110, "Jupiter compound")
	pin(p.boundary.rects[3], -30, -153, 29, -88, "palace compound")
	pin(p.bounds, -89, -153, 81, 110, "bounds")
	local m = p.boundary.rects
	local function member(x, z)
		for _, r in ipairs(m) do
			if x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2 then return true end
		end
		return false
	end
	eq(member(cx + 13, cz + 110), true, "compound corner is in the boundary")
	eq(member(cx - 14, cz + 100), true, "compound west apron is in the boundary")
	eq(member(cx - 15, cz + 100), false, "north of the main rectangle beside the compound is outside")
	eq(member(cx + 14, cz + 90), false, "east of the compound is outside")
	eq(member(cx + 60, cz + 100), false, "the north-east corner of the bounds is not graded")
end
do
	-- A site other than a terminal landmark may not leave the main rectangle.
	local l = copy(roman.layout)
	l.main_rect.z2 = 70
	local p, why = roman.plan({x = 0, z = 0}, 1, l, row_depth)
	eq(p, nil, "a layout leaving its main rectangle is rejected")
	eq(tostring(why):find("main rectangle", 1, true) ~= nil, true, "the reason names the main rectangle")
	-- Other arms keep their arches.
	local q = plan_at(0, 0, 1)
	for _, name in ipairs({"arch_east", "arch_west"}) do
		eq(q.sites[name] ~= nil and q.sites[name].id == "arch", true, name .. " remains")
	end
end

-- Temple of Vesta (issue #352): an arm landmark on the south edge, east of the
-- cardo. Its footprint stays off forum pavement, its entrance opens onto the
-- forum, and the fountain, principal street connections and the northern vista
-- toward Jupiter are untouched. Checked at the origin and translated centres.
local function point_in(r, x, z)
	return x >= r.x1 and x <= r.x2 and z >= r.z1 and z <= r.z2
end
for _, c in ipairs({{0, 0}, {777, -333}, {-4200, 3100}}) do
	local p = plan_at(c[1], c[2], 1)
	local cx, cz = c[1], c[2]
	local v = p.sites.temple_of_vesta
	local f = p.sites.forum.rect
	local at = " at centre " .. cx .. "," .. cz
	local function pin(r, x1, z1, x2, z2, label)
		eq(r.x1 == cx + x1 and r.z1 == cz + z1 and r.x2 == cx + x2 and r.z2 == cz + z2, true, label .. at)
	end

	-- Placement: the existing arm mechanism, flush with the cardo and the forum.
	eq(v.id, "temple_of_vesta", "Vesta is the temple_of_vesta template" .. at)
	eq(v.arm, "south", "Vesta is on the south arm" .. at)
	eq(v.rotation, 180, "Vesta rotation 180" .. at)
	eq(v.facing.x == 0 and v.facing.z == 1, true, "Vesta faces the forum (+z)" .. at)
	pin(v.rect, 3, -26, 14, -16, "Vesta footprint")

	-- Footprint outside forum pavement and every other square.
	eq(overlap(v.rect, f), false, "Vesta footprint is outside the forum" .. at)
	for _, name in ipairs(p.site_order) do
		local s = p.sites[name]
		if s.kind == "square" then
			eq(overlap(v.rect, s.rect), false, "Vesta footprint is outside " .. name .. at)
		end
	end

	-- Entrance and approach: the cella opening (6,2,3) rotated to (8,-19); the
	-- approach is the forum node it faces, and the route between them is inside
	-- the footprint.
	local e, a = v.entrance, v.approach.pos
	eq(e.x == cx + 8 and e.z == cz - 19, true, "Vesta entrance" .. at)
	eq(a.x == cx + 8 and a.z == cz - 15, true, "Vesta approach" .. at)
	eq(point_in(f, a.x, a.z), true, "Vesta approach is on the forum pavement" .. at)
	eq(a.z == v.rect.z2 + 1 and a.x == e.x, true, "Vesta approach is the node past the north face" .. at)
	eq(point_in(v.rect, e.x, e.z), true, "Vesta entrance is inside its footprint" .. at)
	for z = e.z, a.z - 1 do
		eq(point_in(v.rect, e.x, z), true, "Vesta route node inside footprint at z " .. (z - cz) .. at)
	end

	-- Fountain: still on the forum centre, clear of Vesta.
	local fountain
	for _, o in ipairs(p.objects) do if o.id == "roman_fountain" then fountain = o end end
	eq(fountain ~= nil, true, "fountain is planned" .. at)
	if fountain then
		eq(overlap(fountain.rect, v.rect), false, "fountain is clear of Vesta" .. at)
		eq(overlap(fountain.rect, f), true, "fountain stays on the forum" .. at)
	end

	-- Principal street connections: the cardo still meets the forum's south
	-- edge and runs beside Vesta's west face, unobstructed.
	local cardo
	for _, st in ipairs(p.streets) do if st.name == "cardo_south" then cardo = st end end
	pin(cardo.rect, -3, -87, 2, -16, "cardo_south rect")
	eq(cardo.rect.z2 + 1 == f.z1, true, "cardo_south meets the forum edge" .. at)
	eq(v.rect.x1 == cardo.rect.x2 + 1, true, "Vesta stands beside the cardo" .. at)
	eq(overlap(cardo.rect, v.rect), false, "cardo_south is clear of Vesta" .. at)

	-- Vesta's joining column (x 14) fills what was a one-node strip: it meets the
	-- basilica's west wall with no gap (the Vesta/curia join).
	local basilica = p.sites.basilica
	eq(basilica.rect.x1 - v.rect.x2 - 1 == 0, true, "Vesta meets the basilica with no gap" .. at)

	-- Northern vista: the corridor from the forum to Jupiter's forecourt holds
	-- no site or block except Jupiter and its forecourt.
	local vista = {x1 = cx - 3, z1 = cz + 15, x2 = cx + 2, z2 = cz + 110}
	for _, name in ipairs(p.site_order) do
		if name ~= "temple_of_jupiter" and name ~= "jupiter_forecourt" and name ~= "forum" then
			eq(overlap(p.sites[name].rect, vista), false, name .. " keeps the vista toward Jupiter" .. at)
		end
	end
	for _, b in ipairs(p.blocks) do
		eq(overlap(b.rect, vista), false, b.name .. " keeps the vista toward Jupiter" .. at)
	end
end

-- Secondary road extensions and the hippodrome (issue #353): geometry from
-- docs/roman_expansion_layout.md sections 4, 5.1 and 9, at the origin and at
-- a translated centre, over two seeds.
for _, c in ipairs({{0, 0}, {777, -333}}) do for _, seed in ipairs({1, 2}) do
	local p = plan_at(c[1], c[2], seed)
	local cx, cz = c[1], c[2]
	local at = " at centre " .. cx .. "," .. cz .. " seed " .. seed
	local function pin(r, x1, z1, x2, z2, label)
		eq(r.x1 == cx + x1 and r.z1 == cz + z1 and r.x2 == cx + x2 and r.z2 == cz + z2, true, label .. at)
	end
	local street = {}
	for _, st in ipairs(p.streets) do street[st.name] = st end
	local main = p.boundary.rects[1]
	local function inside(r, b) return r.x1 >= b.x1 and r.z1 >= b.z1 and r.x2 <= b.x2 and r.z2 <= b.z2 end

	-- Paved set: streets and the squares; flood fill from the forum approach.
	local paved, n_paved = {}, 0
	local function pave(r)
		for z = r.z1, r.z2 do for x = r.x1, r.x2 do
			if not paved[x .. "," .. z] then paved[x .. "," .. z] = true; n_paved = n_paved + 1 end
		end end
	end
	for _, st in ipairs(p.streets) do pave(st.rect) end
	for _, name in ipairs(p.site_order) do
		if p.sites[name].kind == "square" then pave(p.sites[name].rect) end
	end
	-- Arch through-passages are walkable but unpaved (issue #385).
	local passage = {}
	for _, name in ipairs(p.site_order) do
		local r = p.sites[name].passage
		if r then
			for z = r.z1, r.z2 do for x = r.x1, r.x2 do passage[x .. "," .. z] = true end end
		end
	end
	local seen, queue, n_seen = {}, {{p.sites.forum.approach.pos.x, p.sites.forum.approach.pos.z}}, 0
	seen[queue[1][1] .. "," .. queue[1][2]] = true
	local head = 1
	while head <= #queue do
		local x, z = queue[head][1], queue[head][2]
		head = head + 1
		if paved[x .. "," .. z] then n_seen = n_seen + 1 end
		for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
			local k = (x + d[1]) .. "," .. (z + d[2])
			if (paved[k] or passage[k]) and not seen[k] then seen[k] = true; queue[#queue + 1] = {x + d[1], z + d[2]} end
		end
	end
	eq(n_seen, n_paved, "all pavement is one connected network" .. at)

	-- #470: the theatre meets the forum; both western roads end at the bath.
	eq(p.sites.theatre.rect.x2 + 1, p.sites.forum.rect.x1, "theatre meets forum" .. at)
	-- #600: the theatre's west side touches ring_west, and its decumanus-side edge touches
	-- the bath, without overlapping either.
	eq(p.sites.theatre.rect.x1 - 1, street.ring_west.rect.x2, "theatre touches ring_west" .. at)
	eq(overlap(p.sites.theatre.rect, street.ring_west.rect), false, "theatre clear of ring_west" .. at)
	eq(p.sites.theatre.rect.z1 - 1, p.sites.bath.rect.z2, "theatre touches bath" .. at)
	eq(overlap(p.sites.theatre.rect, p.sites.bath.rect), false, "theatre clear of bath" .. at)
	for _, name in ipairs({"ring_west", "ring_west_outer"}) do
		eq(street[name].rect.z1, p.sites.bath.rect.z2 + 1, name .. " reaches bath" .. at)
		eq(overlap(street[name].rect, street.decumanus_west.rect), true, name .. " crosses decumanus" .. at)
	end

	-- Southern edge development keeps the palace facade and approach open.
	local palace = p.sites.roman_palace.rect
	for _, b in ipairs(p.blocks) do
		if b.name == "southeast_edge" or b.name == "palace_east_edge" then
			-- #558: palace_east_edge stands beside the cardo, on the grass north of
			-- the palace, which it must not overlap.
			eq(overlap(b.rect, palace), false, b.name .. " clear of the palace" .. at)
			eq(b.rect.x1 > street.cardo_south.rect.x2, true, b.name .. " stays east of the cardo" .. at)
			eq(b.rect.z1, p.boundary.rects[1].z1, b.name .. " fits inside southern boundary" .. at)
		end
	end

	-- Band extensions and additions.
	pin(street.ring_north.rect, -89, 34, 81, 38, "ring_north reaches west boundary")
	local d = p.sites.domus_4
	eq(d.id, "small_domus", "small domus replaces the western domus" .. at)
	eq(d.rotation, 0, "small domus faces the decumanus" .. at)
	eq(d.rect.z2 + 1, street.ring_north.rect.z1, "small domus clears the extended road" .. at)
	eq(overlap(street.ring_north.rect, street.ring_west_outer.rect), true, "extended road crosses west_outer" .. at)
	local exit_count = 0
	for _, e in ipairs(dofile("src/town_roads.lua").exits(p)) do
		if e.direction.x == -1 and e.x == cx - 90 and e.z >= cz + 34 and e.z <= cz + 38 then
			exit_count = exit_count + 1
		end
	end
	eq(exit_count, 5, "extended road exposes a west boundary exit" .. at)
	pin(street.ring_north_outer.rect, -89, 66, 81, 70, "ring_north_outer spans -89..81")
	pin(street.ring_south.rect, 3, -47, 81, -43, "ring_south spans to x 81")
	pin(street.ring_south_outer.rect, 3, -78, 81, -75, "ring_south_outer spans to x 81")
	pin(street.ring_west_outer.rect, -72, -23, -68, 40, "ring_west_outer")
	pin(street.ring_south_west.rect, -89, -78, -4, -77, "ring_south_west")
	pin(street.ring_east_outer.rect, 67, -42, 71, -4, "ring_east_outer")
	local order = {}
	for i, st in ipairs(p.streets) do order[st.name] = i end
	eq(order.ring_west_outer == 11 and order.ring_south_west == 12 and order.ring_east_outer == 13
		and order.ring_bath_west == 14 and order.ring_bath_east == 15, true,
		"new bands are appended in order" .. at)

	-- Every added road meets existing public pavement (another street) and
	-- stays inside the main rectangle, clear of every site.
	for _, name in ipairs({"ring_west_outer", "ring_south_west", "ring_east_outer"}) do
		local r, touches = street[name].rect, 0
		local grown = {x1 = r.x1 - 1, z1 = r.z1 - 1, x2 = r.x2 + 1, z2 = r.z2 + 1}
		for _, st in ipairs(p.streets) do
			if st.name ~= name and overlap(grown, st.rect) then touches = touches + 1 end
		end
		eq(touches >= 1, true, name .. " touches existing pavement" .. at)
		eq(seen[r.x1 .. "," .. r.z1], true, name .. " is on the connected network" .. at)
	end
	for _, st in ipairs(p.streets) do
		eq(inside(st.rect, main), true, st.name .. " inside the main rectangle" .. at)
		for _, name in ipairs(p.site_order) do
			if p.sites[name].kind ~= "square" then
				eq(overlap(st.rect, p.sites[name].rect), false, st.name .. " clear of " .. name .. at)
			end
		end
	end
	local bath = p.sites.bath.rect
	for _, name in ipairs({"ring_north", "ring_north_outer", "ring_south", "ring_south_outer",
			"ring_west_outer", "ring_south_west", "ring_east_outer"}) do
		eq(overlap(street[name].rect, bath), false, name .. " does not cross the bath" .. at)
	end

	-- Hippodrome: footprint, approach and entrance.
	local h = p.sites.hippodrome
	eq(h ~= nil and h.id == "hippodrome" and h.rotation == 180, true, "hippodrome placed at rotation 180" .. at)
	pin(h.rect, -88, 41, -52, 65, "hippodrome footprint")
	eq(inside(h.rect, main), true, "hippodrome inside the main rectangle" .. at)
	eq(h.entrance.x == cx - 70 and h.entrance.z == cz + 62, true, "hippodrome entrance" .. at)
	eq(h.approach.pos.x == cx - 70 and h.approach.pos.z == cz + 66, true, "hippodrome approach" .. at)
	eq(h.entrance.x, cx + (street.ring_west_outer.rect.x1 + street.ring_west_outer.rect.x2 - 2 * cx) / 2, "hippodrome entrance lines up with west_outer" .. at)
	eq(h.rect.z1 - 1, street.ring_west_outer.rect.z2, "hippodrome meets west_outer" .. at)
	eq(seen[h.approach.pos.x .. "," .. h.approach.pos.z], true, "hippodrome approach is connected pavement" .. at)
	eq(h.rect.z2 + 1, street.ring_north_outer.rect.z1, "hippodrome meets ring_north_outer" .. at)
	for x = h.approach.pos.x - 2, h.approach.pos.x + 2 do
		eq(paved[x .. "," .. h.approach.pos.z], true, "paved frontage beside the approach at x " .. (x - cx) .. at)
	end
	for _, name in ipairs(p.site_order) do
		if name ~= "hippodrome" then
			eq(overlap(p.sites[name].rect, h.rect), false, name .. " clear of the hippodrome" .. at)
		end
	end

	-- Removed blocks stay gone; nothing planned overlaps a road or landmark.
	for _, gone in ipairs({"west_end_north", "east_end_south", "ring_west_outer_north"}) do
		for _, b in ipairs(p.blocks) do eq(b.name ~= gone, true, gone .. " block removed" .. at) end
	end
	local function check_clear(r, label)
		for _, st in ipairs(p.streets) do eq(overlap(r, st.rect), false, label .. " clear of " .. st.name .. at) end
		for _, name in ipairs(p.site_order) do
			eq(overlap(r, p.sites[name].rect), false, label .. " clear of " .. name .. at)
		end
	end
	for _, b in ipairs(p.blocks) do check_clear(b.rect, "block " .. b.name) end
	for i, b in ipairs(p.content.buildings) do check_clear(b.rect, "building " .. i) end
	for _, r in ipairs(p.reservations.services) do check_clear(r.rect, "service " .. r.building_id) end
	check_clear(p.reservations.jail.rect, "jail")
end end

-- Palace (#462): opposite Jupiter, directly connected to the cardo, without
-- a forecourt. Its broad footprint clears the preserved southern neighborhoods.
for _, c in ipairs({{0, 0}, {777, -333}, {-4200, 3100}}) do
	local p = plan_at(c[1], c[2], 1)
	local palace = p.sites.roman_palace
	local street
	for _, st in ipairs(p.streets) do if st.name == "cardo_south" then street = st end end
	eq(p.sites.arch_south, nil, "palace replaces the southern arch")
	eq(p.sites.palace_forecourt, nil, "no palace forecourt")
	eq(palace.terminal, true, "palace is a terminal landmark")
	eq(palace.rotation, 90, "palace portico faces the forum")
	eq(palace.facing.x == 0 and palace.facing.z == 1, true, "palace faces toward Jupiter")
	eq(palace.rect.x1 == c[1] - 26 and palace.rect.x2 == c[1] + 25
		and palace.rect.z1 == c[2] - 149 and palace.rect.z2 == c[2] - 88, true, "palace footprint")
	eq(street.rect.z1, palace.rect.z2 + 1, "cardo directly abuts palace")
	local ap = palace.approach.pos
	eq(ap.x == c[1] - 1 and ap.z == c[2] - 87, true, "portico approach is on full-height cardo pavement")
	eq(ap.x >= street.rect.x1 and ap.x <= street.rect.x2, true, "entrance aligns with street")
	for _, st in ipairs(p.streets) do
		eq(overlap(st.rect, palace.rect), false, st.name .. " clears palace")
	end
	for _, block in ipairs(p.blocks) do
		eq(overlap(block.rect, palace.rect), false, block.name .. " clears palace")
	end
	local comp = assert(dofile("src/preflight.lua").compose(p, dofile("src/catalog.lua").snapshot(), 42))
	local found = 0
	for _, st in ipairs(comp.structures) do if st.id == "roman_palace" then
		found = found + 1
		eq(st.min.y, 42, "palace uses town ground elevation")
		eq(st.swaps, nil, "palace retains its authored Roman materials")
		eq(st.entrance.y, 44, "palace keeps raised floor and entrance steps")
	end end
	eq(found, 1, "exactly one palace enters the build/resident pipeline")
end

-- Walled variant (issue #546) ------------------------------------------
do
	-- Unwalled plans are exactly what they were before walls existed: a digest of
	-- the full serialised plan (sorted keys). Re-pinned for the #558 layout, and again for the
	-- Vesta/curia join (only temple_of_vesta's rect.x2 and size.x changed, 13->14 and 11->12); the
	-- walled variant must not change the unwalled plan. Re-pinned for #596: the west edge moved
	-- from -91 to -89 (main rect, bands, west blocks, bath size 88->86), so the three
	-- blocks shortened at that edge pack different houses; other plan fields change only as expected.
	-- Re-pinned for #600: the theatre's rotation (0), size (23x20) and rect/entrance moved; no other site or block changed.
	local function ser(v, out)
		if type(v) ~= "table" then out[#out + 1] = tostring(v) return end
		local keys = {}
		for k in pairs(v) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		out[#out + 1] = "{"
		for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "="; ser(v[k], out); out[#out + 1] = "," end
		out[#out + 1] = "}"
	end
	local function digest(s)
		local h1, h2 = 5381, 0
		for i = 1, #s do
			local c = s:byte(i)
			h1 = (h1 * 33 + c) % 4294967291
			h2 = (h2 * 131 + c) % 4294967279
		end
		return h1, h2
	end
	local want = {
		{0, 0, 1, 64478, 733980729, 3507354202},
		{100, -50, 7, 65779, 3608120318, 870263498},
		{-3000, 777, 42, 69358, 2449205016, 3741637348},
	}
	for _, w in ipairs(want) do
		local out = {}
		ser(plan_at(w[1], w[2], w[3], false), out)
		local s = table.concat(out)
		local a, b = digest(s)
		eq(#s == w[4] and a == w[5] and b == w[6], true,
			("unwalled plan unchanged at (%d,%d) seed %d"):format(w[1], w[2], w[3]))
	end

	-- Selection: deterministic per seed, about half walled, overridable.
	local walled_count, total = 0, 600
	for seed = 1, total do
		local a = roman.selected_walled(seed)
		eq(a, roman.selected_walled(seed), "selection is deterministic for seed " .. seed)
		if a then walled_count = walled_count + 1 end
	end
	eq(walled_count > total * 0.4 and walled_count < total * 0.6, true,
		"about half of Roman towns are walled (" .. walled_count .. " of " .. total .. ")")
	eq(roman.selected_walled(5, true), true, "walls=on forces a walled town")
	eq(roman.selected_walled(5, false), false, "walls=off forces an unwalled town")
	local on, off
	for seed = 1, 50 do
		if roman.selected_walled(seed) then on = on or seed else off = off or seed end
	end
	local natural_on = assert(planner.plan({x = 0, z = 0}, on, {town_type = "roman"}))
	local natural_off = assert(planner.plan({x = 0, z = 0}, off, {town_type = "roman"}))
	eq(natural_on.walled, true, "an unforced selected seed plans walled")
	eq(natural_off.walled, nil, "an unforced unselected seed plans unwalled")
	eq(assert(planner.plan({x = 0, z = 0}, on, {town_type = "roman", force_walls = false})).walled, nil,
		"walls=off overrides a selected seed")
	eq(assert(planner.plan({x = 0, z = 0}, off, {town_type = "roman", force_walls = true})).walled, true,
		"walls=on overrides an unselected seed")

	-- Walled plans.
	local main = roman.layout.main_rect
	for _, c in ipairs({{0, 0, 1}, {100, -50, 7}, {-3000, 777, 42}}) do
		local label = ("walled plan at (%d,%d) seed %d: "):format(c[1], c[2], c[3])
		local w = plan_at(c[1], c[2], c[3], true)
		eq(w.walled, true, label .. "records that it is walled")
		eq(planner.validate(w), true, label .. "validates")
		eq(#w.boundary.rects, 1, label .. "has a single boundary rect")
		local r = w.boundary.rects[1]
		eq(r.x1 == main.x1 + c[1] and r.z1 == main.z1 + c[2] and r.x2 == main.x2 + c[1]
			and r.z2 == main.z2 + c[2], true, label .. "boundary is the main rectangle")
		eq(w.bounds.x1 == r.x1 and w.bounds.z2 == r.z2 and w.bounds.z1 == r.z1, true, label .. "bounds equal it")
		for _, id in ipairs({"temple_of_jupiter", "jupiter_forecourt", "roman_palace"}) do
			eq(w.sites[id], nil, label .. "has no " .. id)
		end
		for _, s in pairs(w.sites) do eq(s.terminal, nil, label .. s.name .. " is not a terminal") end
		eq(w.sites.arch_east ~= nil and w.sites.arch_west ~= nil, true, label .. "keeps both triumphal arches")
		local north, south
		for _, st in ipairs(w.streets) do
			if st.name == "cardo_north" then north = st elseif st.name == "cardo_south" then south = st end
		end
		eq(north.rect.z2, r.z2, label .. "north cardo reaches the boundary")
		eq(south.rect.z1, r.z1, label .. "south cardo reaches the boundary")
		eq(north.width == 6 and north.rect.x2 - north.rect.x1 + 1 == 6, true, label .. "north cardo is 6 wide")
		eq(south.width == 6 and south.rect.x2 - south.rect.x1 + 1 == 6, true, label .. "south cardo is 6 wide")
		for _, st in ipairs(w.streets) do
			eq(st.rect.x1 >= r.x1 and st.rect.x2 <= r.x2 and st.rect.z1 >= r.z1 and st.rect.z2 <= r.z2, true,
				label .. st.name .. " stays inside the boundary")
		end
		-- The freed ends are filled: ordinary blocks stand beside the cardo ends.
		local function block_beside(rect_z, side_x)
			for _, b in ipairs(w.blocks) do
				if b.rect.x1 == side_x and b.rect.z1 <= rect_z and b.rect.z2 >= rect_z then return true end
			end
			return false
		end
		eq(block_beside(c[2] + 75, c[1] + 3), true, label .. "a block fills the north end east of the cardo")
		eq(block_beside(c[2] + 75, c[1] - 38), true, label .. "a block fills the north end west of the cardo")
		eq(block_beside(c[2] - 84, c[1] + 3), true, label .. "a block fills the south end east of the cardo")
	end

	-- The unwalled layout is untouched by the variant section.
	local u = plan_at(0, 0, 1, false)
	eq(u.walled, nil, "unwalled plan is not marked walled")
	eq(#u.boundary.rects, 3, "unwalled plan keeps its two terminal compounds")
	eq(roman.layout.walled, nil, "the base layout is not marked walled")
	eq(roman.layout.arms.north.terminal ~= nil and roman.layout.arms.south.terminal ~= nil, true,
		"building the variant leaves the base arms alone")

	-- Exits of the walled plan at centre 0,0 (#558: every street that reaches the
	-- boundary leaves it). East: decumanus (4), ring_north (5), ring_north_outer
	-- (5), ring_south (5), ring_south_outer (4). West: decumanus (4), ring_north
	-- (5), ring_north_outer (5), ring_south_west (2). North and south: the
	-- six-wide cardo ends with ring_west (4) and ring_east (5).
	local seen = {}
	for _, e in ipairs(dofile("src/town_roads.lua").exits(plan_at(0, 0, 1, true))) do
		local key = e.direction.x ~= 0 and ("x" .. e.x) or ("z" .. e.z)
		seen[key] = (seen[key] or 0) + 1
	end
	eq(seen.x82, 4 + 5 + 5 + 5 + 4, "east edge: decumanus and the four ring exits")
	eq(seen["x-90"], 4 + 5 + 5 + 2, "west edge: decumanus, ring_north, ring_north_outer and ring_south_west")
	eq(seen.z80, 6 + 4, "north edge: cardo (6) and ring_west (4)")
	eq(seen["z-88"], 6 + 5, "south edge: cardo (6) and ring_east (5)")
end
