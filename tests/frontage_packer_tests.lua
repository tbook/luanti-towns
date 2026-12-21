-- Focused tests for ticket #40: single-frontage packer.
-- Loaded by tests/run.lua with its helpers, or run alone:
--   lua5.1 tests/frontage_packer_tests.lua
local eq, fails, geometry = ...
local standalone = eq == nil
local failures, count = 0, 0
if standalone then
	geometry = dofile("src/geometry.lua")
	eq = function(a, e, label)
		count = count + 1
		if a ~= e then
			failures = failures + 1
			print(("FAIL %s: expected %s, got %s"):format(label, tostring(e), tostring(a)))
		end
	end
	fails = function(fn, pat, label)
		count = count + 1
		local ok, err = pcall(fn)
		if ok or not tostring(err):find(pat, 1, true) then
			failures = failures + 1
			print("FAIL " .. label)
		end
	end
end
local packer = dofile("src/frontage_packer.lua")(geometry)

local function R(x1, z1, x2, z2) return {x1 = x1, z1 = z1, x2 = x2, z2 = z2} end
local function overlap(a, b)
	return a.x1 <= b.x2 and b.x1 <= a.x2 and a.z1 <= b.z2 and b.z1 <= a.z2
end
local function inside(a, o)
	return a.x1 >= o.x1 and a.x2 <= o.x2 and a.z1 >= o.z1 and a.z2 <= o.z2
end

-- Unequal widths/depths; door offsets inside the box. File front is -Z.
local E = {
	narrow = {size = {x = 3, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}},
	wide   = {size = {x = 6, y = 5, z = 7}, entrance = {x = 2, y = 1, z = 0}},
	deep   = {size = {x = 4, y = 5, z = 12}, entrance = {x = 3, y = 1, z = 0}},
}

-- Block 20x20 at (10..29); the run is the block edge row on each side.
local block = {id = 7, rect = R(10, 10, 29, 29)}
local RUNS = {
	["-z"] = {id = 3, facing = {x = 0, z = -1}, rect = R(10, 10, 29, 10), rot = 0},
	["+z"] = {id = 4, facing = {x = 0, z = 1}, rect = R(10, 29, 29, 29), rot = 180},
	["-x"] = {id = 5, facing = {x = -1, z = 0}, rect = R(10, 10, 10, 29), rot = 90},
	["+x"] = {id = 6, facing = {x = 1, z = 0}, rect = R(29, 10, 29, 29), rot = 270},
}

for _, side in ipairs({"-z", "+z", "-x", "+x"}) do
	local run = RUNS[side]
	local res = packer.pack{run = run, block = block, entries = E, seed = 11}
	eq(#res.placements > 1, true, side .. " packs several")
	local covered, prev_end = 0, nil
	local horiz = side == "-z" or side == "+z"
	for i, p in ipairs(res.placements) do
		local lbl = side .. " #" .. i
		eq(p.rotation, run.rot, lbl .. " rotation")
		eq(p.block, 7, lbl .. " block")
		eq(p.frontage, run.id, lbl .. " frontage")
		eq(inside(p.rect, block.rect), true, lbl .. " inside block")
		for j = 1, i - 1 do
			eq(overlap(p.rect, res.placements[j].rect), false, lbl .. " no overlap " .. j)
		end
		-- Rect matches geometry's rotated footprint and door.
		local g = geometry.place(E[p.building_id], {x = p.rect.x1, y = 0, z = p.rect.z1}, run.rot)
		eq(g.max.x, p.rect.x2, lbl .. " max x")
		eq(g.max.z, p.rect.z2, lbl .. " max z")
		eq(p.entrance.x, g.entrance.x, lbl .. " door x")
		eq(p.entrance.z, g.entrance.z, lbl .. " door z")
		-- Front edge flush on the run row, door's outside node on the street.
		local ok
		if side == "-z" then ok = p.rect.z1 == 10 and g.outside.z == 9
		elseif side == "+z" then ok = p.rect.z2 == 29 and g.outside.z == 30
		elseif side == "-x" then ok = p.rect.x1 == 10 and g.outside.x == 9
		else ok = p.rect.x2 == 29 and g.outside.x == 30 end
		eq(ok, true, lbl .. " front on street row")
		local a1 = horiz and p.rect.x1 or p.rect.z1
		local a2 = horiz and p.rect.x2 or p.rect.z2
		eq(a1 >= 10 and a2 <= 29, true, lbl .. " within run")
		local door = horiz and p.entrance.x or p.entrance.z
		eq(door >= 10 and door <= 29, true, lbl .. " door aligned with run")
		if prev_end then eq(a1 > prev_end, true, lbl .. " ordered") end
		prev_end = a2
		covered = covered + (a2 - a1 + 1)
	end
	eq(res.placed_length, covered, side .. " placed_length")
	local gap_total = 0
	for _, u in ipairs(res.unused) do gap_total = gap_total + u.length end
	eq(covered + gap_total, 20, side .. " run fully accounted")
end

-- Touching: a single 5-wide entry fills a 20-run with four boxes, zero gap.
local one = {a = {size = {x = 5, y = 3, z = 5}, entrance = {x = 2, z = 0}}}
local res = packer.pack{run = RUNS["-z"], block = block, entries = one, seed = 1}
eq(#res.placements, 4, "four touching boxes")
eq(#res.unused, 0, "no unused")
for i = 2, #res.placements do
	eq(res.placements[i].rect.x1, res.placements[i - 1].rect.x2 + 1, "touch " .. i)
end

-- Remainder reported explicitly (23-node run, 5-wide boxes -> 3 left over).
res = packer.pack{run = {id = 1, facing = {x = 0, z = -1}, rect = R(10, 10, 32, 10)},
	block = {id = 1, rect = R(10, 10, 32, 29)}, entries = one, seed = 1}
eq(#res.placements, 4, "23-run holds four")
eq(#res.unused, 1, "one leftover")
eq(res.unused[1].length, 3, "leftover length")
eq(res.unused[1].rect.x1, 30, "leftover x1")
eq(res.unused[1].rect.x2, 32, "leftover x2")

-- Obstacles: occupied rect blocks one slot; nothing overlaps it.
local obst = R(15, 10, 19, 14)
res = packer.pack{run = RUNS["-z"], block = block, entries = one, seed = 1, occupied = {obst}}
for i, p in ipairs(res.placements) do eq(overlap(p.rect, obst), false, "obstacle clear " .. i) end
eq(#res.placements, 3, "three fit around obstacle")
local u = 0
for _, x in ipairs(res.unused) do u = u + x.length end
eq(u, 5, "obstacle gap unused")

-- Depth: entries deeper than the block are excluded. A 3-wide entry is infill
-- only (ticket #519), so the pool also needs a 4-wide one to place anything.
local QUAD = {size = {x = 4, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}}
res = packer.pack{run = RUNS["-z"], block = {id = 7, rect = R(10, 10, 29, 14)},
	entries = {deep = E.deep, narrow = E.narrow, quad = QUAD}, seed = 2}
for _, p in ipairs(res.placements) do eq(p.building_id ~= "deep", true, "deep excluded") end
eq(#res.placements > 0, true, "shallow entries still pack")

-- No fit: empty placements and one full-run unused interval.
res = packer.pack{run = RUNS["-x"], block = block, entries = {w = E.wide}, seed = 3,
	occupied = {R(10, 10, 29, 29)}}
eq(#res.placements, 0, "no-fit empty")
eq(#res.unused, 1, "no-fit one interval")
eq(res.unused[1].length, 20, "no-fit interval length")
res = packer.pack{run = RUNS["-x"], block = block, entries = {}, seed = 3}
eq(#res.placements, 0, "empty catalog")
res = packer.pack{run = {id = 1, facing = {x = 0, z = -1}, rect = R(10, 10, 11, 10)},
	block = block, entries = one, seed = 3}
eq(#res.placements, 0, "run shorter than any entry")

-- Stable seeds.
local function sig(seed)
	local out = packer.pack{run = RUNS["+z"], block = block, entries = E, seed = seed}
	local t = {}
	for _, p in ipairs(out.placements) do t[#t + 1] = p.building_id .. "@" .. p.rect.x1 end
	return table.concat(t, ",")
end
eq(sig(5), sig(5), "same seed same result")
local differ = false
for s = 6, 20 do if sig(s) ~= sig(5) then differ = true end end
eq(differ, true, "seeds vary result")

fails(function() packer.pack{run = RUNS["-z"], block = block, entries = E, seed = 1.5} end,
	"integer seed", "non-integer seed rejected")

-- Fillers (ticket #499): width <= FILLER_MAX_WIDTH is only used when no
-- wider candidate fits at that position.
eq(packer.FILLER_MAX_WIDTH, 6, "filler threshold is 6")

-- No fillers in the pool, seeds 1-6. Baseline updated for ticket #519: no
-- identical touching neighbour unless it is the only fit (seeds 1,3-6 changed).
local NOFILL = {
	big  = {size = {x = 8, y = 5, z = 7}, entrance = {x = 2, y = 1, z = 0}},
	huge = {size = {x = 11, y = 5, z = 9}, entrance = {x = 3, y = 1, z = 0}},
	mid  = {size = {x = 7, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}},
}
local wide_block = {id = 7, rect = R(10, 10, 49, 29)}
local wide_run = {id = 4, facing = {x = 0, z = 1}, rect = R(10, 29, 49, 29)}
local BASELINE = {
	[1] = "mid@10,huge@17,big@28,mid@36,mid@43",
	[2] = "mid@10,big@17,huge@25,big@36",
	[3] = "big@10,huge@18,mid@29,huge@36",
	[4] = "huge@10,mid@21,huge@28,big@39",
	[5] = "mid@10,huge@17,mid@28,huge@35",
	[6] = "big@10,huge@18,mid@29,big@36",
}
local function sig_of(out)
	local t = {}
	for _, p in ipairs(out.placements) do t[#t + 1] = p.building_id .. "@" .. p.rect.x1 end
	return table.concat(t, ",")
end
for seed = 1, 6 do
	local out = packer.pack{run = wide_run, block = wide_block, entries = NOFILL, seed = seed}
	eq(sig_of(out), BASELINE[seed], "no fillers unchanged seed " .. seed)
end

-- A filler is not picked while a larger building fits. The 16-wide run takes
-- two 8-wide buildings, so the filler-bearing pool must match the big-only pool.
local BIG = {big = NOFILL.big}
local WITH_TINY = {big = NOFILL.big, tiny = {size = {x = 3, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}}}
local sixteen = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 25, 29)}
for seed = 1, 6 do
	local a = packer.pack{run = sixteen, block = wide_block, entries = BIG, seed = seed}
	local b = packer.pack{run = sixteen, block = wide_block, entries = WITH_TINY, seed = seed}
	eq(sig_of(b), sig_of(a), "filler not used when larger fits seed " .. seed)
	eq(sig_of(b), "big@10,big@18", "two bigs seed " .. seed)
end

-- A 6-node gap that only 3-wide tiny buildings could fill stays unused: they
-- are infill only and may not end a row (ticket #519).
local six = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 15, 29)}
for seed = 1, 6 do
	local out = packer.pack{run = six, block = wide_block, entries = WITH_TINY, seed = seed}
	eq(sig_of(out), "", "3-wide only gap stays empty seed " .. seed)
	eq(#out.unused, 1, "3-wide only gap unused seed " .. seed)
	eq(out.unused[1].length, 6, "3-wide only gap length seed " .. seed)
end

-- Mixed pool: the 8-wide building takes the first 8 nodes, then the 6-node
-- gap at the run end is left unused: the 3-wide would end the row.
local fourteen = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 23, 29)}
for seed = 1, 6 do
	local out = packer.pack{run = fourteen, block = wide_block, entries = WITH_TINY, seed = seed}
	eq(sig_of(out), "big@10", "big then no 3-wide at run end seed " .. seed)
	eq(out.unused[1].length, 6, "run end gap unused seed " .. seed)
end

-- A 4-wide filler is not infill only: it may stand at a run end or start.
local QUAD_ONLY = {big = NOFILL.big, quad = QUAD}
local twelve = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 21, 29)}
local six_quad = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 15, 29)}
for seed = 1, 6 do
	local out = packer.pack{run = twelve, block = wide_block, entries = QUAD_ONLY, seed = seed}
	eq(sig_of(out), "big@10,quad@18", "4-wide at run end seed " .. seed)
	out = packer.pack{run = six_quad, block = wide_block, entries = QUAD_ONLY, seed = seed}
	eq(sig_of(out), "quad@10", "4-wide at run start seed " .. seed)
end

-- Ticket #519 (review): an infill-only entry is never a fallback at a run
-- start or after a gap, so an 8-node run takes two 4-wide buildings, not one.
local eight = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 17, 29)}
local TINY_QUAD = {tiny = WITH_TINY.tiny, quad = QUAD}
for seed = 1, 10 do
	local out = packer.pack{run = eight, block = wide_block, entries = TINY_QUAD, seed = seed}
	eq(sig_of(out), "quad@10,quad@14", "two quads in 8-run seed " .. seed)
	eq(#out.unused, 0, "8-run fully covered seed " .. seed)
end

-- Ticket #519: no two touching placed buildings share an id while another
-- candidate fits. Pool of two same-size entries on a long run.
local TWIN = {
	a = {size = {x = 5, y = 3, z = 5}, entrance = {x = 2, y = 1, z = 0}},
	b = {size = {x = 5, y = 3, z = 5}, entrance = {x = 2, y = 1, z = 0}},
}
for seed = 1, 10 do
	local out = packer.pack{run = wide_run, block = wide_block, entries = TWIN, seed = seed}
	eq(#out.placements > 4, true, "twin run packs seed " .. seed)
	for i = 2, #out.placements do
		local p, q = out.placements[i - 1], out.placements[i]
		if q.rect.x1 == p.rect.x2 + 1 then
			eq(q.building_id ~= p.building_id, true, "no touching repeat seed " .. seed .. " #" .. i)
		end
	end
end

-- Fallback: with one entry the only fit is a repeat, so repeats still happen.
local SOLO = {only = TWIN.a}
local solo_out = packer.pack{run = wide_run, block = wide_block, entries = SOLO, seed = 3}
eq(#solo_out.placements > 2, true, "solo entry repeats")
for _, p in ipairs(solo_out.placements) do eq(p.building_id, "only", "solo id") end

-- Ticket #519: infill-only entries (width <= 3) touch a placed building on
-- both sides and never sit at a run start or end, across several seeds.
-- The obstacle is set back from the street row, so a 3-wide fits in its gap
-- while the wider entries do not; a plain run leaves no middle gap to infill.
local INFILL_POOL = {big = NOFILL.big, mid = NOFILL.mid, tiny = WITH_TINY.tiny,
	five = {size = {x = 5, y = 5, z = 3}, entrance = {x = 1, y = 1, z = 0}}}
local tiny_total = 0
for seed = 1, 8 do
	local out = packer.pack{run = wide_run, block = wide_block, entries = INFILL_POOL, seed = seed,
		occupied = {R(20, 15, 21, 26)}}
	local ps = out.placements
	for i, p in ipairs(ps) do
		eq(p.rect.x1 > 10 and p.rect.x2 < 49 or p.building_id ~= "tiny", true,
			"tiny not at run end seed " .. seed .. " #" .. i)
		if p.building_id == "tiny" then
			tiny_total = tiny_total + 1
			local l, rr = ps[i - 1], ps[i + 1]
			eq(l ~= nil and l.rect.x2 + 1 == p.rect.x1, true, "tiny touches left seed " .. seed .. " #" .. i)
			eq(rr ~= nil and rr.rect.x1 == p.rect.x2 + 1, true, "tiny touches right seed " .. seed .. " #" .. i)
		end
	end
end
eq(tiny_total > 0, true, "infill entries are placed between buildings")

-- Mid-row infill (ticket #519): on a plain run with no obstacles, a 3-wide
-- sometimes survives between wider buildings, and each survivor touches both sides.
local PLAIN_POOL = {big = NOFILL.big, mid = NOFILL.mid, tiny = WITH_TINY.tiny}
local plain_tiny = 0
for seed = 1, 10 do
	local out = packer.pack{run = wide_run, block = wide_block, entries = PLAIN_POOL, seed = seed}
	local ps = out.placements
	for i, p in ipairs(ps) do
		if p.building_id == "tiny" then
			plain_tiny = plain_tiny + 1
			local l, rr = ps[i - 1], ps[i + 1]
			eq(l ~= nil and l.rect.x2 + 1 == p.rect.x1, true, "plain tiny touches left seed " .. seed .. " #" .. i)
			eq(rr ~= nil and rr.rect.x1 == p.rect.x2 + 1, true, "plain tiny touches right seed " .. seed .. " #" .. i)
		end
	end
end
eq(plain_tiny >= 1, true, "3-wide survives mid-row across seeds 1-10")

-- Boundary: a 6-wide entry is a filler, a 7-wide entry is not.
local SIX_SEVEN = {
	six   = {size = {x = 6, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}},
	seven = {size = {x = 7, y = 5, z = 4}, entrance = {x = 1, y = 1, z = 0}},
}
local seven_run = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 16, 29)}
local six_run = {id = 9, facing = {x = 0, z = 1}, rect = R(10, 29, 15, 29)}
for seed = 1, 6 do
	-- 7 nodes: the 7-wide is a normal candidate and the 6-wide filler is not picked.
	local out = packer.pack{run = seven_run, block = wide_block, entries = SIX_SEVEN, seed = seed}
	eq(sig_of(out), "seven@10", "6-wide not picked while 7-wide fits seed " .. seed)
	-- 6 nodes: only the 6-wide fits, so the filler fallback picks it.
	out = packer.pack{run = six_run, block = wide_block, entries = SIX_SEVEN, seed = seed}
	eq(sig_of(out), "six@10", "6-wide filler fallback seed " .. seed)
end

if standalone then
	print(("%d checks, %d failures"):format(count, failures))
	os.exit(failures == 0 and 0 or 1)
end
