-- Towns: /towns_generate logic (ticket #16). Pure Lua 5.1: argument parsing,
-- seed generation, message formatting and the command controller. Every
-- core.* dependency is injected (see M.new), so tests/generate_tests.lua
-- drives the whole command with fakes; src/generate_command.lua is the thin
-- layer that registers the chat command and supplies the real dependencies.
--
-- WARNING (also in the help text and README): the command overwrites the
-- chosen site immediately, with no preview and no confirmation. Disposable
-- Creative worlds only.
--
--   local generate = dofile(".../generate.lua")(planner)
--   generate.parse_args(param)         -> {town_type, force_walls, seed} | nil, message
--                                         (each field nil when omitted)
--   generate.type_for_seed(seed)       -> "medieval" | "roman" (omitted type)
--   generate.random_seed(entropy, rng) -> integer seed in 1..SEED_LIMIT
--   generate.format_report(summary, command) -> {lines}   (success)
--   generate.format_search_failure(message) -> string
--   generate.format_build_failure(message, code, result) -> string
--   generate.HELP                      -> help/description text
--   local c = generate.new(deps)       -> controller, c.run(name, param)
--
-- Concurrency: ONE search/build at a time per server. A second command while
-- one is in progress is refused with a message naming its owner. Only an old
-- search can be replaced as abandoned; an active build keeps the lock until
-- its callback completes.
--
-- deps (all required unless noted):
--   get_player_pos(name) -> {x,y,z} | nil   nil when the player is not online
--   search(pos, seed, town_type, done)      "medieval" | "roman"; done(result,
--                                           nil, details) / done(nil, msg, details)
--   walled(plan, force) -> boolean           the plan's resolved wall choice
--                                           (medieval_walls.selected in production)
--   build(result, done)                    done(summary, message, code, extra)
--   send(name, msg)    chat to the player; must tolerate an offline player
--   log(level, msg)
--   entropy() -> number                     clock/world derived (random_seed)
--   rng(lo, hi) -> integer   optional; injectable RNG for random_seed
--   now() -> seconds         optional, for the stale-search guard
--   command_name             optional text such as "/towns_generate", shown
--                            in the success report (default /towns_generate)

return function(planner, lock_factory)

local M = {}

-- Keep the original generate.new(deps) factory usage working for command-only
-- callers that do not inject a shared lock. Production wiring passes the
-- module factory and the command controller receives the shared instance.
local function local_lock()
	local active
	return {
		acquire = function(owner, phase, started, stale_seconds)
			if active then
				local stale = stale_seconds ~= nil and active.phase == "search"
					and started - active.started > stale_seconds
				if not stale then return nil, active.owner, active.phase end
			end
			active = {owner = owner, phase = phase, started = started}
			return active
		end,
		owns = function(token) return active == token end,
		set_phase = function(token, phase)
			if active ~= token then return false end
			token.phase = phase
			return true
		end,
		release = function(token)
			if active ~= token then return false end
			active = nil
			return true
		end,
		current = function()
			if not active then return nil end
			return {owner = active.owner, phase = active.phase, started = active.started}
		end,
	}
end

local LIMIT = planner.SEED_LIMIT
M.SEED_LIMIT = LIMIT
M.STALE_SECONDS = 600

M.USAGE = "Usage: /towns_generate [roman|medieval] [walled|unwalled] [seed], options in any order, "
	.. "each optional; seed is an integer from -" .. LIMIT .. " to " .. LIMIT .. "."

-- Words accepted by the command (case-insensitive). Omitted options are chosen
-- at random: the type from the seed (M.type_for_seed), the walls by the
-- existing selection in medieval_walls / roman_planner.
local TYPE_WORDS = {medieval = "medieval", roman = "roman"}
local WALL_WORDS = {walled = true, unwalled = false}
local KIND_NAME = {type = "town type", wall = "wall option", seed = "seed"}

M.HELP = "WARNING: builds a town on the chosen site immediately, OVERWRITING it "
	.. "with no preview and no confirmation; for disposable Creative worlds "
	.. "only. Searches near you for a suitable site (you must stand on solid "
	.. "ground) and builds a populated town there at once. Options, in any order: "
	.. "'roman' or 'medieval', 'walled' or 'unwalled', and a seed (an integer from -"
	.. LIMIT .. " to " .. LIMIT .. "). Omitted options are chosen at random with the "
	.. "standard probabilities, and a generated seed is printed. The same arguments "
	.. "at the same centre reproduce the same town. Requires the 'server' privilege. "
	.. "Usage: /towns_generate [roman|medieval] [walled|unwalled] [seed]"

-- Parses the command parameter: up to one town type, one wall option and one
-- seed, in any order, case-insensitive. Returns {town_type, force_walls, seed}
-- where each field is nil when omitted (town_type is "medieval" or "roman";
-- force_walls is true, false or nil), or nil plus a message. Rejects unknown
-- words, a repeated kind (including contradictory types or wall options), and
-- seeds that are not integers or are outside planner.check_seed's range.
function M.parse_args(param)
	local s = tostring(param or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local out, seen = {}, {}
	for tok in s:gmatch("%S+") do
		local word = tok:lower()
		local kind, seed
		if TYPE_WORDS[word] then
			kind = "type"
		elseif WALL_WORDS[word] ~= nil then
			kind = "wall"
		elseif word:match("^[%+%-%.%d]") or tonumber(word) then
			kind = "seed"
			if not word:match("^[+-]?%d+$") then
				return nil, "Invalid seed '" .. tok .. "': it must be an integer. " .. M.USAGE
			end
			seed = tonumber(word) + 0 -- turns -0 into 0
			local ok, msg = planner.check_seed(seed)
			if not ok then
				return nil, "Invalid seed '" .. tok .. "': " .. msg .. ". " .. M.USAGE
			end
		else
			return nil, "Unknown argument '" .. tok .. "'. " .. M.USAGE
		end
		if seen[kind] then
			return nil, ("Only one %s allowed: '%s' and '%s'. %s"):format(
				KIND_NAME[kind], seen[kind], tok, M.USAGE)
		end
		seen[kind] = tok
		if kind == "type" then out.town_type = TYPE_WORDS[word]
		elseif kind == "wall" then out.force_walls = WALL_WORDS[word]
		else out.seed = seed end
	end
	return out
end

-- Town type when the type word is omitted: Roman about half the time, chosen
-- from the seed (after a generated seed, too). A separate multiplicative hash:
-- the wall hashes (medieval_walls.selected, roman_planner.selected_walled) use
-- other multipliers and stay uncorrelated with it (sweep in tests/generate_tests.lua).
function M.type_for_seed(seed)
	return ((seed + 1073741824) * 16807 % 2147483647) % 2 == 0 and "roman" or "medieval"
end

-- A generated seed in 1..SEED_LIMIT. `entropy` is any number (clock/world
-- derived by the caller); `rng(lo, hi)` is optional and, when given, decides
-- the value (tests inject it). Pure and deterministic.
function M.random_seed(entropy, rng)
	if rng then
		local v = rng(1, LIMIT)
		if type(v) ~= "number" or v ~= math.floor(v) or v < 1 or v > LIMIT then
			error("towns generate: rng returned " .. tostring(v) .. ", expected an integer in 1.."
				.. LIMIT)
		end
		return v
	end
	local e = tonumber(entropy) or 0
	if e ~= e or e == math.huge or e == -math.huge then e = 0 end
	local s = math.floor(math.abs(e)) % 2147483648
	-- A few LCG rounds (all intermediates < 2^53) so near entropies differ.
	for _ = 1, 6 do
		s = (s * 48271 + 1013904223) % 2147483648
	end
	return s % LIMIT + 1
end

local function rect_str(r)
	return ("x %d..%d, z %d..%d"):format(r.x1, r.x2, r.z1, r.z2)
end

local function bounds_str(b)
	local minp, maxp = b.min or b.minp, b.max or b.maxp
	return ("(%d,%d,%d) to (%d,%d,%d)"):format(minp.x, minp.y, minp.z,
		maxp.x, maxp.y, maxp.z)
end

local function same_bounds(a, b)
	return a.min.x == b.min.x and a.min.y == b.min.y and a.min.z == b.min.z
		and a.max.x == b.max.x and a.max.y == b.max.y and a.max.z == b.max.z
end

local SIDE_NAME = {["-x"] = "-x (west)", ["+x"] = "+x (east)",
	["-z"] = "-z (south)", ["+z"] = "+z (north)"}

-- Post-write stages that did not complete cleanly (the town itself is
-- placed). Returns a list of short strings; empty means a clean build.
function M.report_problems(summary)
	local out = {}
	local t = type(summary) == "table" and summary.town
	if not t then return out end
	if t.beds_error then out[#out + 1] = "bed enumeration failed" end
	if t.residents_error then out[#out + 1] = "resident initialization failed" end
	local r = t.residents
	if type(r) == "table" then
		if (tonumber(r.failed) or 0) > 0 then
			out[#out + 1] = ("%d resident(s) not spawned"):format(r.failed)
		end
		if (tonumber(r.interrupted) or 0) > 0 then
			out[#out + 1] = ("%d resident initialization(s) interrupted"):format(r.interrupted)
		end
	end
	return out
end

-- Success report: array of lines (also logged). `summary` is the builder's.
-- `command` (optional) is the chat command name shown for repeating the
-- seed; the town placement entry point (ticket #45) passes its own.
-- `summary.town_type` (set by the controller; medieval when absent) selects
-- the title, the named sites listed. `summary.walled` (set by the controller
-- from the plan's resolved wall choice; unwalled when absent) selects the
-- title. The repeat instruction spells out both choices and the seed.
function M.format_report(summary, command)
	local s = summary
	local town = s.town_type or "medieval"
	-- The wall word is omitted (title and repeat command) when the choice is
	-- unknown (summary.walled nil), rather than claiming unwalled.
	local wall_word = s.walled == nil and "" or (s.walled and "walled" or "unwalled")
	command = (command or "/towns_generate") .. " " .. town
		.. (wall_word ~= "" and " " .. wall_word or "")
	local wall = s.walled == nil and "" or (s.walled and "Walled " or "Unwalled ")
	local title
	if wall == "" then
		title = (town == "roman" and "Roman" or "Medieval") .. " town"
	else
		title = wall .. (town == "roman" and "Roman" or "medieval") .. " town"
	end
	local g = s.ground_y
	local lines = {}
	local function add(fmt, ...) lines[#lines + 1] = fmt:format(...) end
	local problems = M.report_problems(s)
	if #problems > 0 then
		add("%s built but INCOMPLETE (%s); the town itself is placed and the "
			.. "world was modified. Seed %d (repeat it with %s %d from the same place).",
			title, table.concat(problems, "; "), s.seed, command, s.seed)
	else
		add("%s built. Seed %d (repeat it with %s %d from the same place).",
			title, s.seed, command, s.seed)
	end
	add("Centre (%d,%d), ground level y=%d.", s.center.x, s.center.z, g)
	add("Site bounds %s.", bounds_str(s.bounds))
	local urban_write_bounds = s.urban_write_bounds or s.write_bounds or s.bounds
	add("Urban builder write envelope %s.", bounds_str(urban_write_bounds))
	if s.wall then
		add("Medieval wall: %d masonry nodes placed, %d clearance nodes removed, %d columns omitted; possible write envelope %s.",
			s.wall.placed or 0, s.wall.clearance or 0, #(s.wall.omissions or {}), bounds_str(s.wall.attempted_bounds))
		if s.wall.features then add("Wall towers placed: %d.", #s.wall.features) end
	end
	if s.roads then
		add("Outside roads: %d of %d road exits graded, %d left ungraded; possible write envelope %s.",
			s.roads.graded or 0, (s.roads.graded or 0) + (s.roads.failed or 0), s.roads.failed or 0,
			bounds_str(s.roads.attempted_bounds))
	end
	if type(s.write_bounds) == "table" and not same_bounds(s.write_bounds, urban_write_bounds) then
		add("Possible overall write envelope %s; bounds include attempted volumes and do not mean every node changed.",
			bounds_str(s.write_bounds))
	end
	local margins = s.margins
	if type(margins) == "table" then
		local status = tostring(margins.status or "incomplete")
		local stats = type(margins.stats) == "table" and margins.stats or {}
		if type(stats.written) == "table" then
			add("Margin recorded write envelope %s.", bounds_str(stats.written))
		end
		local parts = {}
		for _, key in ipairs({"changed", "cut", "filled", "max_movement", "steps_over_one", "tree_removed"}) do
			local value = tonumber(stats[key])
			if value then parts[#parts + 1] = key .. " " .. tostring(value) end
		end
		local detail = #parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or ""
		local reason = margins.reason and (": " .. tostring(margins.reason)) or ""
		add("City margins %s%s%s.", status, detail, reason)
	end
	for _, warning in ipairs(s.warnings or {}) do
		local margin_warning = type(margins) == "table" and margins.reason
			and ("city margins " .. tostring(margins.status or "incomplete") .. ": "
				.. tostring(margins.reason))
		local is_margin_warning = margin_warning and warning == margin_warning
		if not is_margin_warning then add("Build warning: %s.", tostring(warning)) end
	end
	local function landmark(label, key, door, facing)
		local site = s.sites[key]
		if not site then return end
		local e = site.entrance
		local where = ("%s at (%d,%d,%d)"):format(door, e.x, site.entrance_y or (g + 1), e.z)
		if facing then
			where = where .. " facing " .. SIDE_NAME[site.facing.x > 0 and "+x" or site.facing.x < 0 and "-x" or site.facing.z > 0 and "+z" or "-z"]
		end
		add("%s: %s; %s.", label, rect_str(site.rect), where)
	end
	local function square(label, key)
		local site = s.sites[key]
		if site then add("%s: %s.", label, rect_str(site.rect)) end
	end
	if town == "roman" then
		-- The authored sites this plan actually has, by name (sorted). A site
		-- with an entrance is a monument; one without is a square. Facing is
		-- not listed: authored sides are not entrance directions.
		local names = {}
		for name in pairs(s.sites) do names[#names + 1] = name end
		table.sort(names)
		for _, name in ipairs(names) do
			local label = name:gsub("_", " "):gsub("^%l", string.upper)
			if s.sites[name].entrance then
				landmark(label, name, "entrance", false)
			else
				square(label, name)
			end
		end
	else
		landmark("Cathedral", "cathedral", "entrance", true)
		square("Parvis", "parvis")
		square("Market", "market")
		landmark("Castle", "castle", "gate", true)
	end
	local c = s.counts
	add("Streets %d (%d principal, %d secondary), blocks %d, frontage runs %d.",
		c.streets, c.principal, c.secondary, c.blocks, c.frontage)
	if s.nodes then add("%d nodes changed.", s.nodes.changed) end
	local lq = s.liquids
	if type(lq) == "table" and (lq.buried > 0 or lq.sealed > 0) then
		add("Replaced %d buried liquid/ice nodes; sealed %d open cells beside outside water.",
			lq.buried, lq.sealed)
	end
	local site = s.site
	if type(site) == "table" then
		if site.wet and site.wet.count > 0 then
			add("Landfilled %d water/ice columns (deepest %d nodes) up to ground level y=%d.",
				site.wet.count, site.wet.max_depth, g)
		end
		if type(site.rejections) == "table" and next(site.rejections) then
			local codes = {}
			for code, n in pairs(site.rejections) do codes[#codes + 1] = code .. " x" .. n end
			table.sort(codes)
			add("Skipped %d candidate sites on the way: %s.", site.candidates_tried and
				(site.candidates_tried - 1) or 0, table.concat(codes, ", "))
		end
	end
	local outskirts = s.outskirts
	if type(outskirts) == "table" then
		local labels = {farm = "farms", hut = "huts", villa = "villas", chapel = "chapels"}
		local counts = outskirts.counts or {}
		local requested = counts.requested or {}
		local actual = {}
		for _, b in ipairs(outskirts.structures or {}) do
			local class = b.role
			if labels[class] then actual[class] = (actual[class] or 0) + 1 end
		end
		local parts = {}
		for _, class in ipairs({"farm", "hut", "villa", "chapel"}) do
			local want = tonumber(requested[class])
			if want then
				parts[#parts + 1] = ("%s %d/%d"):format(labels[class], actual[class] or 0, want)
			end
		end
		if #parts > 0 then add("Outskirts placed: %s.", table.concat(parts, ", ")) end
		local rejected = counts.rejected
		if type(rejected) == "table" and next(rejected) then
			local codes = {}
			for code, n in pairs(rejected) do codes[#codes + 1] = code .. " x" .. n end
			table.sort(codes)
			add("Outskirts candidate rejections: %s.", table.concat(codes, ", "))
		end
		local skipped = outskirts.skipped or {}
		for _, item in ipairs(skipped) do
			if item.code and item.reason then
				add("Outskirts skipped %s: %s (%s).", tostring(item.plot), tostring(item.code), tostring(item.reason))
			else
				add("Outskirts skipped %s: %s.", tostring(item.plot), tostring(item.code or item.reason))
			end
		end
		for _, item in ipairs(outskirts.warnings or {}) do
			add("Outskirts warning %s: %s (%s).", tostring(item.plot), tostring(item.code), tostring(item.reason))
		end
		local totals, has_stats = {}, false
		for _, item in ipairs(outskirts.terraform or {}) do
			local stats = item.stats
			if type(stats) == "table" then
				for _, key in ipairs({"changed", "cut", "filled", "steepest", "steps_over_one",
						"walls", "wall_max", "unloaded_blocks"}) do
					local value = tonumber(stats[key])
					if value then
						has_stats = true
						if key == "steepest" or key == "wall_max" then
							totals[key] = math.max(totals[key] or value, value)
						else
							totals[key] = (totals[key] or 0) + value
						end
					end
				end
			end
		end
		if has_stats then
			add("Outskirts terraform: %d changed columns (%d cut, %d filled), steepest %d, %d steps over one, walls %d (max %d), %d unloaded blocks.",
				totals.changed or 0, totals.cut or 0, totals.filled or 0,
				totals.steepest or 0, totals.steps_over_one or 0, totals.walls or 0,
				totals.wall_max or 0, totals.unloaded_blocks or 0)
		end
	end
	if s.town then
		local kinds, ids, idorder = {}, {}, {}
		local structures = s.town.structures or {}
		local urban_structure_count = s.town.urban_structure_count or #structures
		for index, b in ipairs(structures) do
			if index > urban_structure_count then break end
			kinds[b.kind] = (kinds[b.kind] or 0) + 1
			if not ids[b.id] then ids[b.id] = 0; idorder[#idorder + 1] = b.id end
			ids[b.id] = ids[b.id] + 1
			if b.kind == "city_hall" then
				add("City hall: %s; door at (%d,%d,%d).", rect_str(b.rect),
					b.entrance.x, b.entrance.y, b.entrance.z)
			end
		end
		local urban_placed = s.town.urban_placed or s.town.placed
		add("Placed %d buildings; all %d door approach routes are walkable.",
			urban_placed - (kinds.object or 0), #s.town.doors)
		if kinds.object then add("Outdoor objects: %d.", kinds.object) end
		if s.town.structures then
			-- Separate outdoor objects from all building categories; named
			-- landmarks include the Roman monuments.
			add("Buildings: %d landmarks/city hall/jail, %d services, %d houses/shops/workshops.",
				urban_structure_count - (kinds.service or 0) - (kinds.content or 0) - (kinds.object or 0),
				kinds.service or 0, kinds.content or 0)
			table.sort(idorder)
			local parts = {}
			for _, id in ipairs(idorder) do parts[#parts + 1] = id .. " x" .. ids[id] end
			add("Catalog ids: %s.", table.concat(parts, ", "))
		end
		for _, sh in ipairs(s.town.shortages or {}) do
			add("Unmet target: %s wanted %s, placed %s (%s).", tostring(sh.role),
				tostring(sh.wanted), tostring(sh.placed), tostring(sh.reason))
		end
		local st = s.town.setup
		if st then
			add("Node setup: %d functional nodes initialized (%d placements, %d unhandled).",
				st.initialized, st.placements, #st.unhandled)
			for _, u in ipairs(st.unhandled) do
				add("Unhandled initialization: %s (%s) in %s.", u.name, u.reason,
					table.concat(u.structures, ", "))
			end
		end
		local beds = s.town.beds
		if beds then
			add("Beds: %d valid, %d skipped.", beds.count, #beds.skipped)
			local by, order = {}, {}
			for _, k in ipairs(beds.skipped) do
				local key = k.category .. ", " .. k.reason
				if not by[key] then by[key] = 0; order[#order + 1] = key end
				by[key] = by[key] + 1
			end
			table.sort(order)
			for _, key in ipairs(order) do add("Skipped beds (%s): %d.", key, by[key]) end
		elseif s.town.beds_error then
			add("Bed enumeration failed: %s.", s.town.beds_error)
		end
		local res = s.town.residents
		if res then
			add("%s", res.summary)
		elseif s.town.residents_error then
			add("Resident initialization failed: %s.", s.town.residents_error)
		end
	end
	local aq = s.aqueduct
	if type(aq) == "table" then
		if aq.status == "built" then
			add("Aqueduct built: %s side, %d nodes long, rising %d.", tostring(aq.side),
				tonumber(aq.length) or 0, tonumber(aq.rise) or 0)
			if aq.spout_written == false then add("Aqueduct spout could not be written; the channel is dry.") end
		else
			add("Aqueduct skipped: %s.", tostring(aq.reason))
		end
	end
	if s.unpublished then add("Town not published for Roads: %s.", s.unpublished) end
	return lines
end

function M.format_search_failure(message)
	local m = tostring(message)
	if not m:find("Nothing was changed", 1, true) then
		m = m .. " Nothing was changed."
	end
	return "Town not built: " .. m
end

-- Builder failure: `code` is the builder's. Only write_failed may have
-- written anything (terrain, schematic placement, node initialization) and is
-- reported as possibly partial, with the bounds; the other codes, including a
-- failed preflight, happen before the first write ("Nothing was changed").
-- Residents are initialized after the build; their failure is a report
-- problem (report_problems), not a build failure.
function M.format_build_failure(message, code, result, extra)
	local m = tostring(message)
	if code == "write_failed" then
		if type(extra) == "table" then
			local d = {}
			if extra.reason then d[#d + 1] = "stage " .. tostring(extra.reason) end
			if type(extra.urban_bounds) == "table" then
				d[#d + 1] = "urban bounds " .. bounds_str(extra.urban_bounds)
			end
			if type(extra.margin_bounds) == "table" then
				d[#d + 1] = "margin possible bounds " .. bounds_str(extra.margin_bounds)
			end
			if type(extra.rural_bounds) == "table" then
				d[#d + 1] = "rural possible bounds " .. bounds_str(extra.rural_bounds)
			end
			if type(extra.terrain_attempts) == "table" and #extra.terrain_attempts > 0 then
				d[#d + 1] = tostring(#extra.terrain_attempts) .. " outskirts terrain attempts"
			end
			if type(extra.placement_attempts) == "table" and #extra.placement_attempts > 0 then
				d[#d + 1] = tostring(#extra.placement_attempts) .. " outskirts placement attempts"
			end
			if type(extra.building) == "table" then
				d[#d + 1] = "building " .. tostring(extra.building.id)
			end
			if extra.placed and extra.total then
				d[#d + 1] = ("%s of %s buildings placed"):format(
					tostring(extra.placed), tostring(extra.total))
			end
			if #d > 0 then m = m .. " (" .. table.concat(d, ", ") .. ")" end
		end
		local where = ""
		if type(extra) == "table" and type(extra.bounds) == "table" then
			return "Town construction FAILED while writing (write_failed): " .. m
				.. ". The site may be PARTIALLY written within possible envelope "
				.. bounds_str(extra.bounds) .. "; the envelope includes attempted volumes."
		end
		if type(result) == "table" and type(result.write_bounds) == "table" then
			where = bounds_str(result.write_bounds)
			return "Town construction FAILED while writing (write_failed): " .. m
				.. ". The site may be PARTIALLY written within possible envelope "
				.. where .. "; the envelope includes attempted volumes."
		end
		if type(result) == "table" and type(result.build_bounds) == "table" then
			where = " Site bounds " .. bounds_str(result.build_bounds)
				.. "; the written region may extend a few nodes below them."
		end
		return "Town construction FAILED while writing (write_failed): " .. m
			.. ". The site may be PARTIALLY written." .. where
	end
	return "Town not built (" .. tostring(code or "error") .. "): " .. m
		.. ". Nothing was changed."
end

-- The controller. See the deps contract in the header.
function M.new(deps)
	local C = {}
	local lock = deps.lock or (lock_factory and lock_factory()) or local_lock()

	local function now()
		return deps.now and deps.now() or 0
	end

	function C.busy()
		local active = lock.current()
		return active ~= nil, active and active.owner
	end

	-- Runs the command. Returns ok, message for the command return value.
	-- Later outcomes arrive through deps.send as chat messages.
	function C.run(name, param)
		local args, err = M.parse_args(param)
		if not args then return false, err end
		local before = lock.current()
		local token, owner = lock.acquire(name, "search", now(), M.STALE_SECONDS)
		if not token then
			return false, "A town search or build is already in progress (started by "
				.. tostring(owner) .. "); wait for it to finish."
		end
		local mine = token
		local function release()
			lock.release(mine)
		end
		local pos, seed, generated, town
		local initialized, init_err = pcall(function()
			if before then
				deps.log("warning", "towns_generate: dropping stale search started by "
					.. tostring(before.owner))
			end
			pos = deps.get_player_pos(name)
			if not pos then return end
			seed = args.seed
			generated = false
			if not seed then
				seed = M.random_seed(deps.entropy and deps.entropy() or 0, deps.rng)
				generated = true
			end
			town = args.town_type or M.type_for_seed(seed)
			deps.log("action", ("towns_generate (%s): %s seed %d%s, searching near (%.1f,%.1f,%.1f)"):format(
				name, town, seed, generated and " (generated)" or "", pos.x, pos.y, pos.z))
		end)
		if not initialized then
			release()
			error(init_err, 0)
		end
		if not pos then
			release()
			return false, "You must be in game to use this command."
		end

		local returning, sync_ok, sync_msg = true
		local function finish(ok, lines)
			deps.log(ok and "action" or "warning", "towns_generate (" .. name .. "): "
				.. table.concat(lines, " | "))
			if returning then
				sync_ok, sync_msg = ok, table.concat(lines, "\n")
			else
				for _, l in ipairs(lines) do
					local sent, serr = pcall(deps.send, name, (ok and "" or "Error: ") .. l)
					if not sent then
						deps.log("warning", "towns_generate (" .. name .. "): could not send chat: "
							.. tostring(serr))
						break
					end
				end
			end
		end

		local search_done = false
		local function on_done(result, message)
			if search_done then return end
			search_done = true
			local replaced = not lock.owns(mine)
			if replaced then
				-- A stale takeover started a newer search; never build for this one.
				return finish(false, {"A newer /towns_generate replaced this search; "
					.. "nothing was changed."})
			end
			if not result then
				release()
				return finish(false, {M.format_search_failure(message)})
			end
			result.force_walls = args.force_walls
			local walled_ok, walled = pcall(deps.walled, result.plan, args.force_walls)
			if not walled_ok then
				release()
				return finish(false, {"Town not built: " .. tostring(walled)
					.. ". Nothing was changed."})
			end
			lock.set_phase(mine, "build")
			local build_done = false
			local function on_build(summary, bmsg, code, extra)
				if build_done then return end
				build_done = true
				release()
				if not summary then
					return finish(false, {M.format_build_failure(bmsg, code, result, extra)})
				end
				summary.town_type = town
				summary.walled = walled
				if type(summary.write_bounds) == "table" then
					deps.log("action", "towns_generate (" .. name .. "): write bounds "
						.. bounds_str(summary.write_bounds))
				end
				return finish(#M.report_problems(summary) == 0,
					M.format_report(summary, deps.command_name))
			end
			local called, build_err = pcall(deps.build, result, on_build)
			if not called and not build_done then
				on_build(nil, build_err, "write_failed")
			end
		end

		local searched, serr = pcall(deps.search, pos, seed, town, on_done, args.force_walls)
		if not searched and not search_done then
			search_done = true
			release()
			returning = false
			return false, "Town not built: " .. tostring(serr) .. ". Nothing was changed."
		end
		returning = false
		if sync_msg then
			return sync_ok, sync_msg
		end
		return true, ("Searching for a %s town site near you with seed %d%s. This can take a "
			.. "while; you will be told when it is done. It builds immediately on the "
			.. "first suitable site, OVERWRITING it with no preview or confirmation."):format(
			town == "roman" and "Roman" or "medieval", seed, generated and " (generated)" or "")
	end

	return C
end

return M

end
