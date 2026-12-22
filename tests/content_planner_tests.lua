-- Frontage content tests (ticket #42). Loaded by tests/run.lua:
--   loadfile("tests/content_planner_tests.lua")(eq, fails, planner, catalog, geometry)
local eq, fails, planner, catalog, geometry = ...
local authored_plan = dofile("src/authored_plan.lua")

local packer = dofile("src/frontage_packer.lua")(geometry)
local jailmod = dofile("src/jail_reservation.lua")(packer)
local content = dofile("src/content_planner.lua")(geometry, packer, jailmod.occupied_rects)

local function overlaps(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end
local function same_rect(a, b)
	return a.x1 == b.x1 and a.z1 == b.z1 and a.x2 == b.x2 and a.z2 == b.z2
end
local function entry(role, w, d, ex, ez)
	return {role = role, size = {x = w, y = 5, z = d}, entrance = {x = ex or 0, y = 1, z = ez or 0}}
end

-- Square block 0..19 with a street on every side.
local function square_fixture()
	local streets = {
		{rect = {x1 = -4, z1 = 0, x2 = -1, z2 = 19}},
		{rect = {x1 = 20, z1 = 0, x2 = 23, z2 = 19}},
	}
	return {
		seed = 7,
		sites = {
			market = {kind = "square", rect = {x1 = -4, z1 = -4, x2 = 23, z2 = -1}},
			parvis = {kind = "square", rect = {x1 = -4, z1 = 20, x2 = 23, z2 = 23}},
		},
		streets = streets,
		blocks = {{id = 1, rect = {x1 = 0, z1 = 0, x2 = 19, z2 = 19}}},
		frontage = {
			{id = 1, block = 1, square = "market", facing = {x = 0, z = -1}, rect = {x1 = 0, z1 = 0, x2 = 19, z2 = 0}},
			{id = 2, block = 1, square = "parvis", facing = {x = 0, z = 1}, rect = {x1 = 0, z1 = 19, x2 = 19, z2 = 19}},
			{id = 3, block = 1, street = 3, facing = {x = -1, z = 0}, rect = {x1 = 0, z1 = 0, x2 = 0, z2 = 19}},
			{id = 4, block = 1, street = 4, facing = {x = 1, z = 0}, rect = {x1 = 19, z1 = 0, x2 = 19, z2 = 19}},
		},
	}
end

-- Square block, four faces, one 6x5 recessed-door house: the first face wins
-- the corners, later faces respect them, everything validates.
do
	local plan = square_fixture()
	local entries = {h = entry("house", 6, 5, 2, 1)} -- door one node in
	local r = content.plan(plan, entries, {seed = 3})
	eq(#r.buildings > 4, true, "square: several buildings")
	eq(#r.rejected, 0, "square: none rejected")
	eq(content.validate(plan, r, entries), true, "square validates")
	for i, b in ipairs(r.buildings) do
		local run = plan.frontage[b.frontage]
		local g = geometry.place(entries.h, {x = b.rect.x1, y = 0, z = b.rect.z1}, b.rotation)
		local f = run.facing
		eq(g.front.x == f.x and g.front.z == f.z, true, "square facing " .. i)
		if run.square then
			local pavement = plan.sites[run.square].rect
			eq(b.approach.x >= pavement.x1 and b.approach.x <= pavement.x2
				and b.approach.z >= pavement.z1 and b.approach.z <= pavement.z2,
				true, "square door reaches named pavement " .. i)
		end
		-- Recessed door: the approach is not geometry.place().outside.
		eq(b.approach.x ~= g.outside.x or b.approach.z ~= g.outside.z, true, "square recessed " .. i)
		for j = i + 1, #r.buildings do
			eq(overlaps(b.rect, r.buildings[j].rect), false, "square disjoint " .. i .. "," .. j)
		end
	end
	local a = content.plan(square_fixture(), entries, {seed = 3})
	eq(#a.buildings, #r.buildings, "square repeat count")
	for i, b in ipairs(r.buildings) do
		eq(same_rect(a.buildings[i].rect, b.rect), true, "square repeat " .. i)
	end
	local owner
	for _, b in ipairs(r.buildings) do
		if b.rect.x1 == 0 and b.rect.z1 == 0 then owner = b.frontage end
	end
	eq(owner, 1, "square face owns the corner")
end

-- A reserved jail and service are never overlapped.
do
	local plan = square_fixture()
	plan.reservations = {jail = {rect = {x1 = 0, z1 = 0, x2 = 9, z2 = 4}},
		services = {{rect = {x1 = 10, z1 = 0, x2 = 19, z2 = 4}}}}
	local entries = {h = entry("house", 5, 5, 2)}
	local r = content.plan(plan, entries, {seed = 1})
	eq(#r.buildings > 0, true, "reserved: buildings")
	eq(content.validate(plan, r, entries), true, "reserved validates")
	for i, b in ipairs(r.buildings) do
		eq(overlaps(b.rect, plan.reservations.jail.rect), false, "clear of jail " .. i)
		eq(overlaps(b.rect, plan.reservations.services[1].rect), false, "clear of service " .. i)
	end
end

-- Missing ordinary content: empty frontage, no invalid geometry.
do
	local plan = square_fixture()
	local r = content.plan(plan, {t = entry("tavern", 5, 5)}, {seed = 1})
	eq(#r.buildings, 0, "no content: no buildings")
	eq(#r.empty_runs, 4, "no content: four empty runs")
	eq(r.empty_runs[1], 1, "no content: first square run reported empty")
	eq(r.empty_runs[2], 2, "no content: second square run reported empty")
	eq(#r.unused, 4, "no content: unused intervals")
	eq(type(r.reason), "string", "no content: reason")
	local big = content.plan(plan, {h = entry("house", 30, 5)}, {seed = 1})
	eq(#big.buildings, 0, "too big: none")
	eq(#big.empty_runs, 4, "too big: empty runs")
	eq(big.reason, nil, "too big: not a catalog shortage")
end

-- Counts add up and unused intervals are recorded.
do
	local plan = square_fixture()
	local r = content.plan(plan, {h = entry("house", 7, 3), s = entry("shop", 7, 3)}, {seed = 2})
	local sum = 0
	for _, n in pairs(r.counts) do sum = sum + n end
	eq(sum, #r.buildings, "counts add up")
	eq(#r.unused > 0, true, "unused intervals recorded")
end

-- Stock catalog content on a small explicit plan: a 120x30 block fronting a
-- street and, on its other long side, a market square.
local base = assert(planner.landmark_profile(catalog.snapshot()))
eq(base.content ~= nil, true, "profile carries content")
do
	local plan = dofile("tests/frontage_plan_fixture.lua"){length = 120, depth = 30, square_face = true}
	plan.streets = {{kind = "principal", rect = {x1 = 0, z1 = 30, x2 = 119, z2 = 33}}}
	plan.frontage[2] = {id = 2, block = 1, street = 1, facing = {x = 0, z = 1},
		rect = {x1 = 0, z1 = 29, x2 = 119, z2 = 29}}
	local c = content.plan(plan, base.content, {seed = 1})
	eq(#c.buildings > 4, true, "stock content: several buildings")
	eq(#c.rejected, 0, "stock content: none rejected")
	eq(content.validate(plan, c, base.content), true, "stock content validates")
	local on_square, on_street = 0, 0
	for _, b in ipairs(c.buildings) do
		if plan.frontage[b.frontage].square then on_square = on_square + 1 else on_street = on_street + 1 end
	end
	eq(on_square > 0 and on_street > 0, true, "stock content fills square and street faces")
	local again = content.plan(plan, base.content, {seed = 1})
	eq(#again.buildings, #c.buildings, "stock content repeat count")
	for i, b in ipairs(c.buildings) do
		eq(same_rect(b.rect, again.buildings[i].rect) and b.building_id == again.buildings[i].building_id,
			true, "stock content repeat " .. i)
	end
end

local civic = {cathedral = base.cathedral, castle = base.castle,
	city_hall = base.city_hall, jail = base.jail, services = base.services,
	service_variants = base.service_variants}

-- Generated plans: civic planning is unchanged by content and the content
-- validates. Seed 1 by default; seeds 1-8 under TOWNS_TEST_FULL=1.
local FULL = os.getenv("TOWNS_TEST_FULL") == "1"
for _, seed in ipairs(FULL and {1, 2, 3, 4, 5, 6, 7, 8} or {1}) do
	local label = "content seed " .. seed
	local plan = assert(planner.plan({x = 10, z = -30}, seed, {landmarks = base}))
	local without = assert(planner.plan({x = 10, z = -30}, seed,
		{landmarks = civic}))
	eq(authored_plan.validate(plan), true, label .. " validates")
	eq(without.content, nil, label .. " no content without profile entry")
	eq(#plan.blocks, #without.blocks, label .. " blocks")
	eq(#plan.frontage, #without.frontage, label .. " frontage")
	for i, b in ipairs(plan.blocks) do
		eq(same_rect(b.rect, without.blocks[i].rect), true, label .. " block rect " .. i)
	end
	eq(#plan.reservations.services, #without.reservations.services, label .. " services")
	for i, s in ipairs(plan.reservations.services) do
		eq(same_rect(s.rect, without.reservations.services[i].rect), true, label .. " service " .. i)
	end
	eq(same_rect(plan.reservations.jail.rect, without.reservations.jail.rect), true, label .. " jail")
	eq(#plan.shortages, #without.shortages, label .. " shortages")

	local c = plan.content
	eq(#c.buildings > 0, true, label .. " has buildings")
	eq(#c.rejected, 0, label .. " no rejected picks")
	eq(content.validate(plan, c, base.content), true, label .. " content validates")
	local civic_rects = {}
	for _, s in pairs(plan.sites) do civic_rects[#civic_rects + 1] = s.rect end
	civic_rects[#civic_rects + 1] = plan.reservations.jail.rect
	for _, s in ipairs(plan.reservations.services) do civic_rects[#civic_rects + 1] = s.rect end
	for i, b in ipairs(c.buildings) do
		for _, r in ipairs(civic_rects) do
			eq(overlaps(b.rect, r), false, label .. " clear of civic " .. i)
		end
	end
end

-- Rejection path: picks whose door approach is not on pavement are dropped
-- and the frontage they would have covered is reported as unused.
do
	local plan = square_fixture()
	plan.streets = {}
	plan.sites = {}
	local entries = {h = entry("house", 6, 5, 2)}
	local r = content.plan(plan, entries, {seed = 3})
	eq(#r.buildings, 0, "rejected: no buildings")
	eq(#r.rejected > 0, true, "rejected: recorded")
	eq(next(r.counts), nil, "rejected: no counts")
	eq(#r.empty_runs, 4, "rejected: empty runs")
	local total = 0
	for _, u in ipairs(r.unused) do total = total + u.length end
	eq(total, 80, "rejected: whole frontage unused")
end

-- opts.landmarks.content is validated.
do
	local function with(c)
		return function()
			planner.plan({x = 0, z = 0}, 2, {landmarks = {cathedral = base.cathedral,
				castle = base.castle, content = c}})
		end
	end
	fails(with(5), "content must be a table", "content non-table")
	fails(with({h = {role = "tavern", size = {x = 5, y = 5, z = 5}, entrance = {x = 0, z = 0}}}),
		"role must be house", "content bad role")
	fails(with({h = {role = "house", size = {x = 5, y = 5, z = 5}, entrance = {x = 9, z = 0}}}),
		"entrance lies outside", "content bad entrance")
	fails(with({h = 3}), "not a table", "content bad entry")
end

-- A profile with no ordinary entries reports empty frontage on a valid plan.
do
	local prof = {cathedral = base.cathedral, castle = base.castle, content = {}}
	local plan = assert(planner.plan({x = 0, z = 0}, 2, {landmarks = prof}))
	eq(#plan.content.buildings, 0, "empty content: none")
	eq(type(plan.content.reason), "string", "empty content: reason")
	eq(#plan.content.empty_runs > 0, true, "empty content: empty runs")
	eq(authored_plan.validate(plan), true, "empty content validates")
end

-- Corner lots (ticket #127). Pavement rects of a plan, for corner checks.
local function pavement_rects(plan)
	local out = {}
	for _, s in ipairs(plan.streets or {}) do out[#out + 1] = s.rect end
	for _, s in pairs(plan.sites) do
		if s.kind == "square" and s.rect then out[#out + 1] = s.rect end
	end
	return out
end

-- Buildings that stand flush on a run end which is a street corner.
local function corner_buildings(plan, result)
	local paved = pavement_rects(plan)
	local out = {}
	for _, b in ipairs(result.buildings) do
		local run = plan.frontage[b.frontage]
		if run.street or run.square then
			local rc = content.run_corners(run, paved)
			local rr, r = run.rect, b.rect
			local along = run.facing.z ~= 0
			local at_lo = (along and r.x1 == rr.x1) or (not along and r.z1 == rr.z1)
			local at_hi = (along and r.x2 == rr.x2) or (not along and r.z2 == rr.z2)
			if (rc.lo and at_lo) or (rc.hi and at_hi) then out[#out + 1] = b end
		end
	end
	return out
end

-- Corner detection: a run end is a corner when the node beyond it is pavement.
do
	local plan = square_fixture()
	local paved = pavement_rects(plan)
	local c1 = content.run_corners(plan.frontage[1], paved)
	eq(c1.lo and c1.hi, true, "corner: square face, both street ends")
	local c3 = content.run_corners(plan.frontage[3], paved)
	eq(c3.lo and c3.hi, true, "corner: street face, market and parvis ends")
	local without = {}
	for _, r in ipairs(paved) do
		if r ~= plan.streets[2].rect then without[#without + 1] = r end
	end
	local c1b = content.run_corners(plan.frontage[1], without)
	eq(c1b.lo, true, "corner: lo end kept")
	eq(c1b.hi, false, "corner: hi end lost without the east street")
	local mid = {id = 9, facing = {x = 0, z = -1}, rect = {x1 = 5, z1 = 0, x2 = 10, z2 = 0}}
	local cm = content.run_corners(mid, paved)
	eq(cm.lo or cm.hi, false, "corner: mid-row run has no corner")
end

-- Library cap (ticket #127): at most one library, and the corners of a run
-- are not lost to a second one.
do
	local plan = square_fixture()
	for seed = 1, 6 do
		plan.seed = seed
		local entries = {
			library = {role = "shop", end_lot = "any", size = {x = 6, y = 5, z = 5},
				entrance = {x = 2, y = 1, z = 0}},
			h = {role = "house", end_lot = "any", size = {x = 6, y = 5, z = 5},
				entrance = {x = 2, y = 1, z = 0}},
		}
		local r = content.plan(plan, entries, {seed = seed})
		local libs = 0
		for _, b in ipairs(r.buildings) do
			if b.building_id == "library" then libs = libs + 1 end
		end
		eq(libs <= 1, true, "library cap seed " .. seed)
		eq(content.validate(plan, r, entries), true, "library cap validates seed " .. seed)
	end
end

-- Corner counts carry between runs: two equal end_lot entries share the
-- corners of the square fixture rather than one taking all of them.
do
	local plan = square_fixture()
	local entries = {
		a = {role = "house", end_lot = "any", size = {x = 6, y = 5, z = 5}, entrance = {x = 2, y = 1, z = 0}},
		b = {role = "house", end_lot = "any", size = {x = 6, y = 5, z = 5}, entrance = {x = 2, y = 1, z = 0}},
	}
	local r = content.plan(plan, entries, {seed = 3})
	local n = {a = 0, b = 0}
	for _, b in ipairs(corner_buildings(plan, r)) do n[b.building_id] = (n[b.building_id] or 0) + 1 end
	eq(n.a > 0 and n.b > 0, true, "corner counts spread both ids")
	eq(math.abs(n.a - n.b) <= 1, true, "corner counts balanced")
	eq(content.validate(plan, r, entries), true, "corner counts validate")
end

-- Generated plans, medieval and Roman, a few seeds: they validate, no entry
-- takes more than a third of the corner lots, "+x" entries sit on the corner
-- they face, and mid-row "+x" entries are rare.
do
	local ROMAN = assert(planner.roman_profile(catalog.snapshot())).content
	local FP = {[0] = {x = 1, z = 0}, [90] = {x = 0, z = -1}, [180] = {x = -1, z = 0}, [270] = {x = 0, z = 1}}
	for _, ty in ipairs({"medieval", "roman"}) do
		local tot, most_n, plus_corner, plus_mid = 0, {}, 0, 0
		for seed = 1, 4 do
			local label = ty .. " corner lots seed " .. seed
			local opts = ty == "medieval" and {landmarks = base} or {town_type = "roman"}
			local plan = assert(planner.plan({x = 0, z = 0}, seed, opts))
			local c = plan.content
			local entries = ty == "medieval" and base.content or ROMAN
			eq(#c.rejected, 0, label .. " no rejected picks")
			eq(content.validate(plan, c, entries), true, label .. " validates")
			local on_corner = {}
			for _, b in ipairs(corner_buildings(plan, c)) do
				on_corner[b] = true
				tot = tot + 1
				most_n[b.building_id] = (most_n[b.building_id] or 0) + 1
				if b.building_id == "soup_shop" or b.building_id == "corner_house" then
					plus_corner = plus_corner + 1
					local run = plan.frontage[b.frontage]
					local along = run.facing.z ~= 0
					local hi_dir = along and {x = 1, z = 0} or {x = 0, z = 1}
					local f = FP[b.rotation]
					local at_hi = (along and b.rect.x2 == run.rect.x2) or (not along and b.rect.z2 == run.rect.z2)
					local want = at_hi and hi_dir or {x = -hi_dir.x, z = -hi_dir.z}
					eq(f.x == want.x and f.z == want.z, true, label .. " +x faces its corner")
				end
			end
			for _, b in ipairs(c.buildings) do
				if (b.building_id == "soup_shop" or b.building_id == "corner_house") and not on_corner[b] then
					plus_mid = plus_mid + 1
				end
			end
		end
		eq(tot > 0, true, ty .. " has corner lots")
		local most = 0
		for _, n in pairs(most_n) do most = math.max(most, n) end
		eq(most * 3 <= tot, true, ty .. " corner lots spread over entries")
		eq(plus_corner > 0, true, ty .. " +x entries on corners")
		eq(plus_mid * 4 <= plus_corner + plus_mid, true, ty .. " +x mid-row is rare")
	end
end

-- Library repack (ticket #127 review): a run whose packer picks two libraries,
-- one of them on a corner, keeps exactly one library and both corners filled.
-- The wrapper records the runs where that happens, so the test checks the case
-- was reached.
do
	local ENTRIES = {
		library = {role = "shop", end_lot = "any", size = {x = 6, y = 5, z = 5}, entrance = {x = 2, y = 1, z = 0}},
		a = {role = "house", end_lot = "any", size = {x = 6, y = 5, z = 5}, entrance = {x = 2, y = 1, z = 0}},
		b = {role = "house", end_lot = "any", size = {x = 6, y = 5, z = 5}, entrance = {x = 2, y = 1, z = 0}},
	}
	local function end_filled(plan, result, run, which)
		local rc = content.run_corners(run, pavement_rects(plan))
		if not rc[which] then return true end
		local along = run.facing.z ~= 0
		local rr = run.rect
		local want = which == "lo" and (along and rr.x1 or rr.z1) or (along and rr.x2 or rr.z2)
		for _, b in ipairs(result.buildings) do
			if b.frontage == run.id then
				local r = b.rect
				local got = which == "lo" and (along and r.x1 or r.z1) or (along and r.x2 or r.z2)
				if got == want then return true end
			end
		end
		return false
	end
	local reached = 0
	for seed = 1, 60 do
		local plan = square_fixture()
		plan.seed = seed
		local dup_run = nil
		local wrapped = {pack = function(args)
			local r = packer.pack(args)
			local libs, corner_lib = 0, false
			for _, p in ipairs(r.placements) do
				if p.building_id == "library" then
					libs = libs + 1
					if p.corner then corner_lib = true end
				end
			end
			if libs >= 2 and corner_lib and not args.no_corner then dup_run = args.run.id end
			return r
		end, reserved_rect = packer.reserved_rect}
		local probe = dofile("src/content_planner.lua")(geometry, wrapped, jailmod.occupied_rects)
		local r = probe.plan(plan, ENTRIES, {seed = seed})
		if dup_run then
			reached = reached + 1
			local libs = 0
			for _, b in ipairs(r.buildings) do
				if b.building_id == "library" then libs = libs + 1 end
			end
			local run = plan.frontage[dup_run]
			local lbl = "library repack seed " .. seed
			eq(libs, 1, lbl .. " exactly one library")
			eq(end_filled(plan, r, run, "lo"), true, lbl .. " lo corner filled")
			eq(end_filled(plan, r, run, "hi"), true, lbl .. " hi corner filled")
			eq(content.validate(plan, r, ENTRIES), true, lbl .. " validates")
		end
	end
	eq(reached > 0, true, "library repack case reached")
end

-- pavement(plan) lists streets and square sites (used by well corner preference).
do
	local pv = content.pavement({streets = {{rect = {x1 = 0, z1 = 0, x2 = 1, z2 = 1}}},
		sites = {m = {kind = "square", rect = {x1 = 5, z1 = 5, x2 = 6, z2 = 6}}, h = {rect = {x1 = 9, z1 = 9, x2 = 9, z2 = 9}}}})
	eq(#pv, 2, "pavement lists streets and squares only")
end
