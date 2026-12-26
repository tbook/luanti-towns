-- Headless disposable-world check for ticket #45; only ever installed in a
-- scratch world by tools/place_check/run.py. It searches for a site in the
-- disposable scratch world, builds a town with real schematics through the
-- production code (towns.populated, driven through the /towns_generate controller) and re-reads the world to verify the
-- result independently of the builder's own checks. Ticket #46 additions:
-- functional node initialization, idempotence and Living Villages
-- recognition of the tavern jukebox and the well.
local seed = tonumber(core.settings:get('towns_place_check_seed')) or 5
-- nil = medieval; 'roman' selects the authored Roman plan (run.py --town-type).
local town_type = core.settings:get('towns_place_check_town_type')
if town_type == '' then town_type = nil end
local entries = assert(towns.outskirts.assets(towns.preflight.entries(towns.catalog.entries)))
local report = {seed = seed, town_type = town_type or 'medieval', checks = {}, failures = {}}
local original_emerge_area, emerge_wrapped = core.emerge_area, false
local function check(ok, label)
 report.checks[#report.checks + 1] = {ok = ok and true or false, label = label}
 if not ok then report.failures[#report.failures + 1] = label end
end
local function finish()
 if emerge_wrapped then core.emerge_area = original_emerge_area; emerge_wrapped = false end
 report.ok = #report.failures == 0
 local f = assert(io.open(core.get_worldpath() .. '/place-check.json', 'w'))
 f:write(core.write_json(report, true))
 f:close()
 core.request_shutdown('place check done', false, 0)
end
local function rect_gap(a, b)
 local dx = math.max(a.x1 - b.x2, b.x1 - a.x2, 0)
 local dz = math.max(a.z1 - b.z2, b.z1 - a.z2, 0)
 return dx, dz
end

-- Phase 2 (ticket #48): a fresh server process on the world phase 1 built.
-- Re-enumerates the saved boxes, runs the resident initialization again with
-- the persisted mod-storage record and checks no villager is added.
local function restart_phase()
 local ok, err = pcall(function()
  local f = assert(io.open(core.get_worldpath() .. '/place-check.json', 'r'))
  local prev = core.parse_json(f:read('*a'))
  f:close()
  local boxes = assert(prev.resident_boxes, 'phase 1 left no resident boxes')
  local lo, hi
  for _, b in ipairs(boxes) do
   lo = lo and vector.new(math.min(lo.x, b.min.x), math.min(lo.y, b.min.y), math.min(lo.z, b.min.z)) or vector.new(b.min.x, b.min.y, b.min.z)
   hi = hi and vector.new(math.max(hi.x, b.max.x), math.max(hi.y, b.max.y), math.max(hi.z, b.max.z)) or vector.new(b.max.x, b.max.y, b.max.z)
  end
  core.emerge_area(vector.subtract(lo, 16), vector.add(hi, 16), function(_, action, remaining)
   if remaining > 0 then return end
   -- No player is connected, so nothing activates stored objects: forceload
   -- every mapblock of the town (max_forceloaded_blocks is raised to 4096 in check.conf).
   local a, b = vector.subtract(lo, 16), vector.add(hi, 16)
   local nblocks = 0
   for bx = math.floor(a.x / 16), math.floor(b.x / 16) do
    for by = math.floor(a.y / 16), math.floor(b.y / 16) do
     for bz = math.floor(a.z / 16), math.floor(b.z / 16) do
      if core.forceload_block({x = bx * 16, y = by * 16, z = bz * 16}, true) then nblocks = nblocks + 1 end
     end
    end
   end
   report.forceloaded_blocks = nblocks
   core.after(3, function()
    local ok2, err2 = pcall(function()
     assert(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, 'emerge failed')
     local env = towns.residents.core_env(core)
     local rep = towns.residents.enumerate(boxes, env)
     check(rep.count == prev.resident_bed_count, 'restart: same valid bed count (' .. rep.count .. ' vs ' .. tostring(prev.resident_bed_count) .. ')')
     local function villagers()
      local n = 0
      for _, o in ipairs(core.get_objects_inside_radius(vector.multiply(vector.add(lo, hi), 0.5), 400)) do
       local le = o:get_luaentity()
       if le and le.name == 'mobs_mc:villager' then n = n + 1 end
      end
      return n
     end
     local before = villagers()
     -- Every recorded resident must have persisted. Villagers beyond those
     -- are reported, not failed: Living Villages (births.lua) breeds a child
     -- into any free bed, which includes the beds enumeration skipped.
     local rec_ids = {}
     for _, b in ipairs(rep.beds) do
      local rec = towns.populated.store.get(towns.residents.record_key(b.pos))
      if rec then rec_ids[(rec:gsub('^done:', ''))] = true end
     end
     local found, extra, seen = 0, {}, {}
     for _, o in ipairs(core.get_objects_inside_radius(vector.multiply(vector.add(lo, hi), 0.5), 400)) do
      local le = o:get_luaentity()
      if le and le.name == 'mobs_mc:villager' then
       if rec_ids[le._id] then
        -- distinct recorded ids: a duplicate entity does not count twice
        if not seen[le._id] then seen[le._id] = true; found = found + 1 end
       else extra[#extra + 1] = core.pos_to_string(vector.round(o:get_pos())) .. ' bed=' .. tostring(le._bed and core.pos_to_string(le._bed)) .. ' child=' .. tostring(le.child) end
      end
     end
     report.unrecorded_villagers = extra
     check(found >= rep.count, 'restart: every recorded resident persisted (' .. found .. ' of ' .. rep.count .. ')')
     local r = towns.residents.initialize(rep.beds, env, towns.populated.store)
     report.restart = {villagers_before = before, spawned = r.spawned, already_done = r.already_done,
      claimed = r.claimed, interrupted = r.interrupted, failed = r.failed}
     check(r.spawned == 0 and r.failed == 0 and r.already_done == rep.count, 'restart: initialization spawns nothing (' .. r.spawned .. ' spawned, ' .. r.already_done .. ' already done)')
     check(villagers() == before, 'restart: villager count unchanged (' .. villagers() .. ')')
    end)
    if not ok2 then check(false, 'restart verification error: ' .. tostring(err2)) end
    local out = assert(io.open(core.get_worldpath() .. '/place-check-restart.json', 'w'))
    report.ok = #report.failures == 0
    out:write(core.write_json(report, true))
    out:close()
    core.request_shutdown('place check restart done', false, 0)
   end)
  end)
 end)
 if not ok then check(false, 'restart startup error: ' .. tostring(err)); finish() end
end

-- Water scenario (ticket #104): towns_place_check_scenario = 'water' first
-- finds the site on the untouched world, then builds into that footprint a
-- hill holding buried water pockets, a pond inside it, a pond straddling its
-- edge and deep pockets under the ground, and searches again. The checks
-- below confirm the site is accepted and the finished town is dry.
local scenario = core.settings:get('towns_place_check_scenario') or ''
local timing = {search_ms = 0}
local pending_margin_volume
local terrain = rawget(_G, 'living_villages') and living_villages.terrain
local PLAYER_POS = {x = 0, y = 9, z = 0}
local WATER, STONE = 'mcl_core:water_source', 'mcl_core:stone'
local function prepare_world(result)
 local g, rects = result.ground_y, result.plan.boundary.rects
 local big
 for _, r in ipairs(rects) do
  if r.x2 - r.x1 >= 26 and r.z2 - r.z1 >= 12 and (not big or (r.x2 - r.x1) * (r.z2 - r.z1) > (big.x2 - big.x1) * (big.z2 - big.z1)) then big = r end
 end
 assert(big, 'no footprint rectangle large enough for the water scenario')
 local x1, z1 = big.x1, big.z1
 local function fill(xa, xb, ya, yb, za, zb, name)
  for x = xa, xb do for y = ya, yb do for z = za, zb do core.set_node({x = x, y = y, z = z}, {name = name}) end end end
 end
 -- Hill (surface g+3) with two buried pockets inside the cut and one under it.
 fill(x1 + 2, x1 + 11, g + 1, g + 3, z1 + 2, z1 + 9, STONE)
 fill(x1 + 4, x1 + 6, g + 1, g + 2, z1 + 4, z1 + 6, WATER)
 fill(x1 + 8, x1 + 9, g - 2, g - 1, z1 + 7, z1 + 8, WATER)
 -- Deep pockets (untouched by the builder, below the support rows).
 fill(x1 + 13, x1 + 15, g - 9, g - 8, z1 + 2, z1 + 4, WATER)
 if scenario == 'water' then -- 'buried' stops at the pockets
  -- Pond inside the footprint: bed g-3, water g-2..g.
  fill(x1 + 15, x1 + 22, g - 2, g, z1 + 6, z1 + 11, WATER)
  -- Pond straddling the east edge of the rectangle.
  fill(big.x2 - 3, big.x2 + 4, g - 1, g, z1 + 1, z1 + 5, WATER)
 end
 report.scenario = {name = scenario, rect = big, ground_y = g}
end
local function search_then(cb)
 local function loaded_result(result, message)
  if not result then return cb(result, message) end
  -- There is no connected player in this probe. Keep the completed city
  -- resident while asynchronous margin/rural emerges generate distant blocks;
  -- otherwise get_node can report ignore for an unloaded, unchanged building.
  local b, g = result.plan.bounds, result.ground_y
  local lo = {x=b.x1,y=math.min(g-48,result.build_bounds.min.y),z=b.z1}
  local hi = {x=b.x2,y=math.max(g+40,result.build_bounds.max.y),z=b.z2}
  local started, failed = core.get_us_time(), false
  original_emerge_area(lo, hi, function(_, action, remaining)
   failed = failed or action == core.EMERGE_CANCELLED or action == core.EMERGE_ERRORED
   if remaining > 0 then return end
   if failed then return cb(nil, 'validation city volume emerge failed') end
   local pinned, wanted = 0, 0
   for x=math.floor(lo.x/16),math.floor(hi.x/16) do
    for y=math.floor(lo.y/16),math.floor(hi.y/16) do
     for z=math.floor(lo.z/16),math.floor(hi.z/16) do
      wanted = wanted + 1
      if core.forceload_block({x=x*16,y=y*16,z=z*16},true) then pinned=pinned+1 end
     end
    end
   end
   report.validation_load = {ms=(core.get_us_time()-started)/1000,blocks=pinned,wanted=wanted}
   if pinned ~= wanted then return cb(nil, 'validation could not keep all city blocks active') end
   cb(result, message)
  end)
 end
 if not emerge_wrapped then
  timing.emerge_calls = 0
  core.emerge_area = function(minp, maxp, callback, ...)
   timing.emerge_calls = timing.emerge_calls + 1
   local started, settled = core.get_us_time(), false
   local margin = pending_margin_volume
   local is_margin = margin and minp.x == margin.minp.x and minp.y == margin.minp.y
    and minp.z == margin.minp.z and maxp.x == margin.maxp.x
    and maxp.y == margin.maxp.y and maxp.z == margin.maxp.z
   if is_margin then pending_margin_volume = nil end
   return original_emerge_area(minp, maxp, function(...)
    if select(3, ...) == 0 and not settled then
     settled = true
     local ms = (core.get_us_time() - started) / 1000
     timing.emerge_ms = (timing.emerge_ms or 0) + ms
     if is_margin then timing.margin_api.emerge_ms = ms end
    end
    return callback(...)
   end, ...)
  end
  emerge_wrapped = true
 end
 local started = core.get_us_time()
 towns.populated.search(PLAYER_POS, seed, town_type, function(result, msg)
  timing.search_ms = timing.search_ms + (core.get_us_time() - started) / 1000
  if scenario == '' or not result then return loaded_result(result, msg) end
  local ok, e = pcall(prepare_world, result)
  if not ok then return cb(nil, 'scenario setup: ' .. tostring(e)) end
  local first = result.center
  towns.populated.search(PLAYER_POS, seed, town_type, function(r2, m2)
   if r2 then
    report.scenario.first_center, report.scenario.center = first, r2.center
    report.scenario.rejections, report.scenario.wet = r2.rejections, r2.wet and {count = r2.wet.count, max_depth = r2.wet.max_depth}
   end
   loaded_result(r2, m2)
  end)
 end)
end
local function scenario_checks(result, summary, town)
 if scenario == '' then return end
 local g = result.ground_y
 local top = result.build_bounds.max.y
 local function in_structure(x, y, z)
  for _, b in ipairs(town.structures) do
   if x >= b.min.x and x <= b.max.x and y >= b.min.y and y <= b.max.y and z >= b.min.z and z <= b.max.z then return true end
  end
  return false
 end
 local inside = {}
 for _, r in ipairs(result.plan.boundary.rects) do
  for x = r.x1, r.x2 do inside[x] = inside[x] or {}; for z = r.z1, r.z2 do inside[x][z] = true end end
 end
 local function liquid(p)
  local d = core.registered_nodes[core.get_node(p).name]
  return d ~= nil and d.liquidtype ~= nil and d.liquidtype ~= 'none'
 end
 local function open(p)
  local d = core.registered_nodes[core.get_node(p).name]
  return d ~= nil and d.walkable == false and not liquid(p)
 end
 local wet_cells, adjacent, floating, columns = 0, 0, 0, 0
 for x, col in pairs(inside) do
  for z in pairs(col) do
   columns = columns + 1
   for y = g - 3, top do
    if not in_structure(x, y, z) and liquid({x = x, y = y, z = z}) then wet_cells = wet_cells + 1 end
   end
   if not in_structure(x, g, z) then
    local d = core.registered_nodes[core.get_node({x = x, y = g, z = z}).name]
    if d == nil or d.walkable == false then floating = floating + 1 end
   end
   for _, dd in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
    local nx, nz = x + dd[1], z + dd[2]
    if not (inside[nx] and inside[nx][nz]) then
     for y = g + 1, top do
      if liquid({x = nx, y = y, z = nz}) and open({x = x, y = y, z = z}) and not in_structure(x, y, z) then adjacent = adjacent + 1 end
     end
    end
   end
  end
 end
 report.scenario.checked_columns, report.scenario.wet_cells = columns, wet_cells
 report.scenario.liquid_adjacent_open, report.scenario.unsupported_ground = adjacent, floating
 report.scenario.liquids = summary.liquids
 check(summary.liquids ~= nil and summary.liquids.buried >= 3, 'buried liquid cells were replaced (' .. tostring(summary.liquids and summary.liquids.buried) .. ')')
 if scenario == 'water' then check(result.wet ~= nil and result.wet.count >= 1, 'pond columns were landfilled (' .. tostring(result.wet and result.wet.count) .. ')') end
 check(wet_cells == 0, 'no liquid between g-3 and the build top inside the footprint outside buildings (' .. wet_cells .. ')')
 check(adjacent == 0, 'no open cell above ground beside outside liquid (' .. adjacent .. ')')
 check(floating == 0, 'ground row is walkable under every non-building column (' .. floating .. ' bad)')
end

core.register_on_mods_loaded(function() core.after(0, function()
 if core.settings:get('towns_place_check_phase') == '2' then return restart_phase() end
 local ok, err = pcall(function()
  local root = towns.modpath
  -- The scratch world has no map yet: generate the start area first.
  core.emerge_area({x = -48, y = -64, z = -48}, {x = 48, y = 128, z = 48}, function(_, action, remaining)
   if remaining > 0 then return end
   assert(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, 'start area emerge failed')
   -- Flat runs keep the historic origin. On a non-flat mapgen, use the
   -- actual surface at the origin so the production search has a valid player.
   for y = 128, -64, -1 do
    local node = core.get_node({x = 0, y = y, z = 0})
    local def = core.registered_nodes[node.name]
    if def and def.walkable then PLAYER_POS.y = y + 1; break end
   end
   report.player_pos = PLAYER_POS
  -- Drive the production controller (lock, report, failure wording) with
  -- the real search/build halves and a fake player standing at the origin.
  local built, chat = nil, {}
  local verify
  local controller
  controller = towns.generate.new({
   command_name = '/towns_generate',
   walled = function(plan, force) return towns.medieval_walls.selected(plan, force) end,
   get_player_pos = function() return {x = 0, y = 9, z = 0} end,
   search = function(pos, s, o, done)
    return search_then(function(result, msg)
     done(result, msg)
     local function complete_when_idle()
      if controller.busy() then return core.after(0.1, complete_when_idle) end
      report.chat = chat
      report.controller_busy_after = (controller.busy())
      local text = table.concat(chat, '\n')
      if result then
       check(not controller.busy(), 'controller lock released after the build')
       check(text:find('Town built', 1, true) ~= nil, 'controller reported success')
       check(text:find('Catalog ids:', 1, true) ~= nil, 'report lists catalog ids')
       check(text:find('Beds:', 1, true) ~= nil and text:find('Residents:', 1, true) ~= nil, 'report has beds and residents')
       check(text:find('Nothing was changed', 1, true) == nil, 'success report does not claim nothing changed')
      end
      -- Rural residents can already be static in this player-free probe. Load
      -- their boxes as well as the city before inspecting live entities.
      local summary = built and built[1]
      local structures = summary and summary.town and summary.town.structures
      if not structures or #structures == 0 then return verify(result, msg) end
      local lo, hi = vector.new(structures[1].min), vector.new(structures[1].max)
      for _, st in ipairs(structures) do
       for _, axis in ipairs({"x", "y", "z"}) do
        lo[axis], hi[axis] = math.min(lo[axis], st.min[axis]), math.max(hi[axis], st.max[axis])
       end
      end
      lo, hi = vector.subtract(lo, 16), vector.add(hi, 16)
      return original_emerge_area(lo, hi, function(_, action, remaining)
       if remaining > 0 then return end
       check(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, "resident inspection emerge succeeded")
       for x=math.floor(lo.x/16),math.floor(hi.x/16) do
        for y=math.floor(lo.y/16),math.floor(hi.y/16) do
         for z=math.floor(lo.z/16),math.floor(hi.z/16) do
          core.forceload_block({x=x*16,y=y*16,z=z*16}, true)
         end
        end
       end
       core.after(3, function() verify(result, msg) end)
      end)
     end
     return complete_when_idle()
    end)
   end,
  build = function(r, done)
    local started = core.get_us_time()
    local original_urban_build = towns.builder.build_town
    local snapshot_margin_stage, snapshot_boundary, snapshot_ground
    local urban_snapshot, margin_snapshot
    local function snapshot_changes(before, after)
     local changed, examples = 0, {}
     for key, value in pairs(before or {}) do
      if after[key] ~= value then
       changed = changed + 1
       if #examples < 8 then
        local old_rows, new_rows = {}, {}
        for row in value:gmatch('([^\n]*)\n') do old_rows[#old_rows + 1] = row end
        for row in after[key]:gmatch('([^\n]*)\n') do new_rows[#new_rows + 1] = row end
        for i, row in ipairs(old_rows) do
         if row ~= new_rows[i] then
          examples[#examples + 1] = {column=key,y=snapshot_ground-49+i,
           before=row:gsub('%z', ' param2='),after=(new_rows[i] or ''):gsub('%z', ' param2=')}
          break
         end
        end
       end
      end
     end
     return {changed_columns = changed, examples = examples}
    end
    local original_terraform = terrain and terrain.terraform
    if original_terraform then
     timing.terraform_calls, timing.terraform_ms = 0, 0
     terrain.terraform = function(...)
      local call_started = core.get_us_time()
      timing.terraform_calls = timing.terraform_calls + 1
      local result = {original_terraform(...) }
      timing.terraform_ms = timing.terraform_ms + (core.get_us_time() - call_started) / 1000
     return unpack(result)
     end
    end
    local original_boundary_volume = terrain and terrain.boundary_volume
    local original_smooth_boundary = terrain and terrain.smooth_boundary
    if original_boundary_volume and original_smooth_boundary then
     timing.margin_api = {}
     terrain.boundary_volume = function(...)
      local t = core.get_us_time()
      local result = {original_boundary_volume(...) }
      timing.margin_api.volume_ms = (core.get_us_time() - t) / 1000
      pending_margin_volume = result[1]
      return unpack(result)
     end
     local function interior_snapshot(boundary, ground_y)
      local columns, signatures, samples, digest_a, digest_b = {}, {}, {}, 1, 0
      for _, r in ipairs(boundary) do
       for x = r.x0, r.x1 do
        columns[x] = columns[x] or {}
        for z = r.z0, r.z1 do columns[x][z] = true end
       end
      end
      local column_count, node_count, unloaded_count = 0, 0, 0
      for x, zs in pairs(columns) do
       for z in pairs(zs) do
        column_count = column_count + 1
        local words = {}
        for y = ground_y - 48, ground_y + 40 do
         local node = core.get_node({x = x, y = y, z = z})
         if node.name == 'ignore' then unloaded_count = unloaded_count + 1 end
         local word = node.name .. '\0' .. tostring(node.param2 or 0) .. '\n'
         words[#words + 1] = word
         for i = 1, #word do
          digest_a = (digest_a + word:byte(i)) % 65521
          digest_b = (digest_b + digest_a) % 65521
         end
         node_count = node_count + 1
         if #samples < 12 then samples[#samples + 1] = {pos = {x=x,y=y,z=z}, name = node.name, param2 = node.param2 or 0} end
        end
        signatures[x .. ',' .. z] = table.concat(words)
       end
      end
      return signatures, {columns = column_count, nodes = node_count, unloaded=unloaded_count,
       digest = string.format('%04x%04x', digest_b, digest_a), samples = samples}
     end
     snapshot_margin_stage = interior_snapshot
     towns.builder.build_town = function(result, ...)
      local values = {original_urban_build(result, ...)}
      if values[1] then
       snapshot_boundary = {}
       for i, rect in ipairs(result.plan.boundary.rects) do
        snapshot_boundary[i] = {x0=rect.x1,z0=rect.z1,x1=rect.x2,z1=rect.z2}
       end
       snapshot_ground = result.ground_y
       urban_snapshot = interior_snapshot(snapshot_boundary, snapshot_ground)
      end
      return unpack(values)
     end
     local function section_start(boundary)
      local function inside(x, z)
       for _, r in ipairs(boundary) do
        if x >= r.x0 and x <= r.x1 and z >= r.z0 and z <= r.z1 then return true end
       end
       return false
      end
      local start
      for _, r in ipairs(boundary) do
       for _, side in ipairs({{1,0,r.x1,r.z0 + math.floor((r.z1-r.z0)/2)}, {-1,0,r.x0,r.z0 + math.floor((r.z1-r.z0)/2)},
         {0,1,r.x0 + math.floor((r.x1-r.x0)/2),r.z1}, {0,-1,r.x0 + math.floor((r.x1-r.x0)/2),r.z0}}) do
        local ok = true
        for d = 1, 24 do if inside(side[3] + side[1] * d, side[4] + side[2] * d) then ok = false; break end end
        if ok then start = side; break end
       end
       if start then break end
      end
      return start
     end
     local function section(boundary, ground_y)
      local start = section_start(boundary)
      if not start then return {} end
      local out = {}
      for d = 1, 24 do
       local x, z = start[3] + start[1] * d, start[4] + start[2] * d
       local distance = math.huge
       for _, r in ipairs(boundary) do
        local dx, dz = math.max(r.x0 - x, 0, x - r.x1), math.max(r.z0 - z, 0, z - r.z1)
        distance = math.min(distance, math.floor(math.sqrt(dx * dx + dz * dz) + 0.5))
       end
       local surface
       for y = ground_y + 40, ground_y - 48, -1 do
        local name = core.get_node({x=x,y=y,z=z}).name
        local def = core.registered_nodes[name]
        if def and def.walkable and (core.get_item_group(name, 'soil') > 0
            or def.is_ground_content == true) then surface = y; break end
       end
       out[#out + 1] = {distance = distance, x = x, z = z, surface_y = surface}
      end
      return out
     end
     local function fixture(boundary, ground_y)
      local start = section_start(boundary)
      if not start then return nil end
      local dx, dz = start[1], start[2]
      local px, pz = -dz, dx
      -- The flat test world's void is classified as a foreign structure.
      -- Replace it only under this sampled boundary corridor so it can grade.
      if scenario == 'margins' then
       local replaced = 0
       for across = -5, 5 do for distance = 1, 21 do
        local x = start[3] + dx * distance + px * across
        local z = start[4] + dz * distance + pz * across
        for y = ground_y - 48, ground_y + 48 do
         local p = {x=x,y=y,z=z}
         if core.get_node(p).name == 'mcl_core:void' then
          core.swap_node(p, {name='mcl_core:stone'})
          replaced = replaced + 1
         end
        end
       end end
       report.margin_substrate_replaced = replaced
      end
      local function inside(x, z)
       for _, r in ipairs(boundary) do
        if x >= r.x0 and x <= r.x1 and z >= r.z0 and z <= r.z1 then return true end
       end
       return false
      end
      local function pos(distance, across, y)
       return {x = start[3] + dx * distance + px * across, y = y,
        z = start[4] + dz * distance + pz * across}
      end
      local points = {wall = pos(3, 0, ground_y + 1), trench = pos(8, 0, ground_y),
       pond = pos(11, 0, ground_y), ice = pos(14, 0, ground_y), tree = pos(17, 0, ground_y + 1),
       structure = pos(19, 0, ground_y + 1)}
      local protected_nodes = {}
      local function set_fixture(name, p)
       if inside(p.x, p.z) then return end
       core.set_node(p, {name = name})
       if name == WATER or name == 'mcl_core:ice' or name == 'mcl_core:cobble' then
        protected_nodes[#protected_nodes + 1] = {x=p.x,y=p.y,z=p.z,name=name,param2=core.get_node(p).param2 or 0}
       end
      end
      for across = -2, 2 do for distance = 2, 5 do for y = ground_y + 1, ground_y + 35 do
       local p = pos(distance, across, y)
       set_fixture('mcl_core:dirt_with_grass', p)
      end end end
      for across = -2, 2 do for distance = 7, 9 do for y = ground_y - 2, ground_y + 1 do
       local p = pos(distance, across, y)
       if not inside(p.x, p.z) then core.set_node(p, {name = 'air'}) end
      end end end
      for across = -1, 1 do for distance = 11, 12 do for y = ground_y - 1, ground_y do
       local p = pos(distance, across, y)
       set_fixture(WATER, p)
      end end end
      local ice = points.ice
      set_fixture('mcl_core:ice', ice)
      for y = ground_y + 1, ground_y + 5 do
       local p = points.tree; p.y = y; set_fixture('mcl_core:tree', p)
      end
      for across = -1, 1 do for y = ground_y + 4, ground_y + 5 do
       local p = pos(17, across, y)
       set_fixture('mcl_core:leaves', p)
      end end
      for across = -1, 1 do for y = ground_y + 1, ground_y + 3 do
       local p = pos(19, across, y)
       set_fixture('mcl_core:cobble', p)
      end end
      local cells = {}
      for name, p in pairs(points) do
       local node = core.get_node(p)
       cells[name] = {pos = p, name = node.name, param2 = node.param2}
      end
      report.margin_fixtures_before = cells
      report.margin_protected_nodes = protected_nodes
      return points
     end
     terrain.smooth_boundary = function(boundary, ground_y, options)
      local fixtures
      if scenario == 'margins' or scenario == 'margin-fail' then fixtures = fixture(boundary, ground_y) end
      local before, evidence = interior_snapshot(boundary, ground_y)
      report.margin_stage_changes = {before_smoothing = snapshot_changes(urban_snapshot, before)}
      report.margin_interior_before = evidence
      report.margin_section_before = section(boundary, ground_y)
      if scenario == 'margin-fail' then
       timing.margin_api.forced_failure = true
       local start = section_start(boundary)
       local partial = {x=start[3]+start[1],y=ground_y+1,z=start[4]+start[2]}
       core.set_node(partial,{name='mcl_core:dirt'})
       report.margin_partial_write = {pos=partial,name=core.get_node(partial).name}
       local after, after_evidence = interior_snapshot(boundary, ground_y)
       local changed = 0
       for key, sig in pairs(before) do if after[key] ~= sig then changed = changed + 1 end end
       report.margin_interior_after, report.margin_interior_changed = after_evidence, changed
       margin_snapshot = after
       report.margin_stage_changes.after_smoothing = snapshot_changes(before, after)
       report.margin_section_after = section(boundary, ground_y)
       return false, 'place_check forced margin failure'
      end
      local t = core.get_us_time()
      local ok, stats = original_smooth_boundary(boundary, ground_y, options)
      timing.margin_api.smooth_total_ms = (core.get_us_time() - t) / 1000
      local after, after_evidence = interior_snapshot(boundary, ground_y)
      margin_snapshot = after
      report.margin_stage_changes.after_smoothing = snapshot_changes(before, after)
      local changed = 0
      for key, sig in pairs(before) do if after[key] ~= sig then changed = changed + 1 end end
      report.margin_interior_after, report.margin_interior_changed = after_evidence, changed
      report.margin_section_after = section(boundary, ground_y)
      report.margin_surface_checks = {cap = options and options.cap,
       within_cap = not stats or stats.max_movement == nil or stats.max_movement <= (options and options.cap or 20),
       changed_columns = stats and stats.changed, max_movement = stats and stats.max_movement,
       steps_over_one = stats and stats.steps_over_one, steepest = stats and stats.steepest,
       cut = stats and stats.cut, filled = stats and stats.filled, tree_removed = stats and stats.tree_removed}
      report.margin_phase_ms = stats and stats.profile
      local section_changes = {}
      for i, row in ipairs(report.margin_section_before) do
       local after_row = report.margin_section_after[i]
       if after_row and row.surface_y and after_row.surface_y then
        section_changes[#section_changes + 1] = {distance = row.distance, before = row.surface_y,
         after = after_row.surface_y, movement = after_row.surface_y - row.surface_y}
       end
      end
      report.margin_section_changes = section_changes
      if fixtures then
       report.margin_fixtures_after = {}
       for name, p in pairs(fixtures) do
        local node = core.get_node(p)
        report.margin_fixtures_after[name] = {pos = p, name = node.name, param2 = node.param2}
       end
       local intact, changed = 0, {}
       for _, p in ipairs(report.margin_protected_nodes or {}) do
        local node = core.get_node(p)
        if node.name == p.name and (node.param2 or 0) == p.param2 then intact = intact + 1
        else changed[#changed + 1] = {pos={x=p.x,y=p.y,z=p.z},before=p.name,after=node.name} end
       end
       report.margin_protected_checks = {total=#(report.margin_protected_nodes or {}),intact=intact,changed=changed}
      end
      return ok, stats
     end
    end
    -- Exercise the automatic exit capture/publication path for Roman checks.
    local automatic_context
    if town_type == 'roman' then
     local bounds = {min = {x=r.center.x-512,y=r.ground_y-128,z=r.center.z-512},
      max = {x=r.center.x+512,y=r.ground_y+128,z=r.center.z+512}}
     automatic_context = {read_bounds=bounds, write_bounds=bounds,
      before_write=function() return true end, check_ownership=function() return true end,
      ensure_loaded=function(lo, hi, callback)
       core.emerge_area(lo, hi, function(_, action, remaining)
        if remaining == 0 then callback(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED) end
       end)
      end}
    end
    towns.populated.build(r, function(summary, bmsg, code, extra)
     built = {summary, bmsg, code, extra}
     towns.builder.build_town = original_urban_build
     if snapshot_margin_stage and snapshot_boundary and margin_snapshot then
      local final_snapshot = snapshot_margin_stage(snapshot_boundary, snapshot_ground)
      report.margin_stage_changes.after_rural = snapshot_changes(margin_snapshot, final_snapshot)
     end
     if original_terraform then terrain.terraform = original_terraform end
     if original_boundary_volume then terrain.boundary_volume = original_boundary_volume end
     if original_smooth_boundary then terrain.smooth_boundary = original_smooth_boundary end
     timing.build_ms = (core.get_us_time() - started) / 1000
     done(summary, bmsg, code, extra)
    end, automatic_context)
   end,
   send = function(_, m) chat[#chat + 1] = m end,
   log = function() end,
   now = os.time,
  })
  function verify(result, msg)
   local ok2, err2 = pcall(function()
    if not result then report.search_failure = msg; check(false, 'site search: ' .. tostring(msg)); return finish() end
    report.center, report.ground_y = result.center, result.ground_y
    local summary, bmsg, code, extra = unpack(built or {})
    report.timings = timing
    report.build_message, report.build_code = bmsg, code
    check(summary ~= nil, 'build_town succeeded' .. (bmsg and (': ' .. bmsg) or ''))
    if not summary then
     report.extra = extra
     -- Diagnostic: nodes along the failing building's door route.
     local site = extra and extra.building and result.plan.sites[extra.building.kind]
     if site and site.entrance then
      local e, ap = site.entrance, site.approach.pos
      local dump = {}
      local function ch(n)
       if n == 'air' then return '.' end
       if n:find('stair') then return 's' end
       if n:find('slab') then return '_' end
       if n:find('door') then return 'D' end
       if n:find('fence') or n:find('wall') then return 'f' end
       local d = core.registered_nodes[n]
       if d and d.walkable == false then return '~' end
       return '#'
      end
      for y = result.ground_y, result.ground_y + 7 do
       dump[#dump + 1] = 'y=' .. y .. ' (rows z high to low, columns x ' .. (math.min(e.x, ap.x) - 4) .. '..' .. (math.max(e.x, ap.x) + 2) .. ')'
       for z = e.z + 10, e.z - 10, -1 do
        local row = {}
        for x = math.min(e.x, ap.x) - 4, math.max(e.x, ap.x) + 2 do
         row[#row + 1] = ch(core.get_node({x = x, y = y, z = z}).name)
        end
        dump[#dump + 1] = string.format('%4d ', z) .. table.concat(row)
       end
      end
      report.dump = dump
      report.door = {entrance = e, approach = ap}
     end
     return finish()
    end
    local town = summary.town
    check(town and town.complete, 'summary marked complete')
    report.counts = {structures = #town.structures, nodes_changed = summary.nodes.changed}
    if town_type == 'roman' then
     local published = summary.published
     check(published ~= nil, 'Roman verified exit publication present')
     report.road_exits = published
     local directions = {}
     for _, exit in ipairs(published and published.exits or {}) do
      local d = exit.direction
      directions[d.x .. ',' .. d.z] = true
      local matching = true
      for _, col in ipairs(exit.columns) do
       for n = 0, exit.length - 1 do
        local expected = exit.profile[n + 1]
        local node = core.get_node({x = col.x + d.x * n, y = expected.y, z = col.z + d.z * n})
        if node.name ~= expected.name or node.param2 ~= expected.param2 then matching = false end
       end
      end
      check(matching, 'published Roman exit matches built nodes: ' .. exit.id)
     end
     -- A side may lack a published exit only when the road stage recorded a
     -- approach that failed on water there (shoreline site); other failures still fail.
     local failed_sides = {}
     for _, f in ipairs(summary.roads and summary.roads.failures or {}) do
      if f.direction and f.reason == 'approach: water in approach' then failed_sides[f.direction.x .. ',' .. f.direction.z] = f.reason end
     end
     -- A gate pier (#511) replaces the road where the approach meets water.
     for _, p in ipairs(summary.roads and summary.roads.piers or {}) do
      if p.direction then failed_sides[p.direction.x .. ',' .. p.direction.z] = 'dock' end
     end
     report.road_failed_sides = failed_sides
     for _, direction in ipairs({'1,0', '-1,0', '0,1', '0,-1'}) do
      check(directions[direction] or failed_sides[direction] ~= nil,
       'Roman published road approach faces ' .. direction
       .. (not directions[direction] and ' (unpublished: ' .. tostring(failed_sides[direction]) .. ')' or ''))
     end
    end

    if summary.margins then
     report.margins = {status = summary.margins.status, reason = summary.margins.reason,
      stats = summary.margins.stats, attempted_bounds = summary.margins.attempted_bounds}
     local expected = scenario == 'margin-fail' and summary.margins.status == 'incomplete'
       or scenario == 'margins' and summary.margins.status == 'smoothed'
       or scenario ~= 'margin-fail' and scenario ~= 'margins'
        and (summary.margins.status == 'smoothed' or summary.margins.status == 'skipped'
         or summary.margins.status == 'incomplete')
     check(expected,
      'city margin stage status: ' .. tostring(summary.margins.status))
    end
    -- Only the synchronous writer interval is a no-change invariant. Between
    -- asynchronous stages, normal ABMs may grow crops or normalize node state.
    local immediate = report.margin_stage_changes and report.margin_stage_changes.after_smoothing
    if immediate then
     check(immediate.changed_columns == 0,
      'urban interior preserved during smoothing (' .. immediate.changed_columns .. ' changed columns)')
     check(report.margin_interior_before.unloaded == 0 and report.margin_interior_after.unloaded == 0,
      'interior snapshot contains no unloaded nodes')
    end
    local margin_stats = summary.margins and summary.margins.stats
    if margin_stats and type(margin_stats.max_movement) == 'number' then
     check(margin_stats.max_movement <= 20, 'margin API reports movement within cap')
    end
    if scenario == 'margins' and report.margin_surface_checks then
     local m = report.margin_surface_checks
     check(report.margin_interior_changed == 0, 'full interior name/param2 snapshot unchanged (' .. tostring(report.margin_interior_changed) .. ' changed columns)')
     check(m.changed_columns ~= nil and m.changed_columns > 0, 'margin changed eligible exterior soil columns (' .. tostring(m.changed_columns) .. ')')
     check(m.within_cap and (m.max_movement or 0) <= 20, 'observed surface movement stays within the 20-node cap (' .. tostring(m.max_movement) .. ')')
     local over_radius, over_cap = 0, 0
     for _, row in ipairs(report.margin_section_changes or {}) do
      if row.movement ~= 0 and row.distance >= 20 then over_radius = over_radius + 1 end
      if math.abs(row.movement) > 20 then over_cap = over_cap + 1 end
     end
     check(over_radius == 0, 'sampled soil changes obey strict radius < 20 (' .. over_radius .. ' outside)')
     check(over_cap == 0, 'sampled soil changes stay within cap (' .. over_cap .. ' over)')
     local before, after = report.margin_fixtures_before or {}, report.margin_fixtures_after or {}
     local preserved = 0
     for _, name in ipairs({'pond', 'ice', 'structure'}) do
      local a, b = before[name], after[name]
      if a and b and a.name == b.name and a.param2 == b.param2 then preserved = preserved + 1 end
     end
     check(preserved == 3, 'pond, ice and foreign structure fixtures remain intact (' .. preserved .. ' of 3)')
     local protected = report.margin_protected_checks or {}
     check((protected.total or 0) > 0 and protected.intact == protected.total,
      'every protected pond, ice and cobble node keeps name and param2 (' .. tostring(protected.intact) .. ' of ' .. tostring(protected.total) .. ')')
    end
    if scenario == 'margin-fail' then
     check(report.margin_partial_write and report.margin_partial_write.name == 'mcl_core:dirt',
      'forced margin failure follows a real exterior write')
     check(summary.outskirts ~= nil, 'rural generation continues after forced margin failure')
     check(town.residents ~= nil and town.residents.spawned > 0,
      'urban residents are initialized after forced margin failure')
    end
    if summary.outskirts then
     local rural = summary.outskirts
     local placed = {}
     local margin_farms = {}
     for _, st in ipairs(rural.structures or {}) do
      local class = st.role
      if class then placed[class] = (placed[class] or 0) + 1 end
      if class == 'farm' then
       local distance = math.huge
       for _, b in ipairs(result.plan.boundary.rects) do
        local dx = math.max(b.x1-st.max.x,st.min.x-b.x2,0)
        local dz = math.max(b.z1-st.max.z,st.min.z-b.z2,0)
        distance = math.min(distance,math.floor(math.sqrt(dx*dx+dz*dz)+0.5))
       end
       if distance < 20 then margin_farms[#margin_farms+1] = {plot=st.plot,distance=distance} end
      end
     end
     report.farms_in_margin_band = margin_farms
     local terrain = {}
     for _, row in ipairs(rural.terraform or {}) do
      local stat = row.stats
      terrain[#terrain + 1] = {plot = row.plot, code = row.code,
       changed = stat and stat.changed, cut = stat and stat.cut, filled = stat and stat.filled,
       steepest = stat and stat.steepest, steps_over_one = stat and stat.steps_over_one,
       walls = stat and stat.walls, wall_max = stat and stat.wall_max,
       unloaded_blocks = stat and stat.unloaded_blocks}
     end
     report.outskirts = {requested = rural.counts and rural.counts.requested,
      planned = rural.counts and rural.counts.planned,
      rejected = rural.counts and rural.counts.rejected, placed = placed,
      skipped = rural.skipped, warnings = rural.warnings, terraform = terrain}
    end
    if summary.outskirts and town.beds then
     local composters, urban_bed_positions, beds_in_range, urban_beds = {}, {}, 0, 0
     for _, structure in ipairs(summary.outskirts.structures or {}) do
      if structure.role == 'farm' then
       for _, pos in ipairs(core.find_nodes_in_area(structure.min, structure.max,
         {'mcl_composters:composter'})) do composters[#composters + 1] = pos end
      end
     end
     for _, bed in ipairs(town.beds.beds or {}) do
      if bed.kind ~= 'outskirts' then
       urban_beds = urban_beds + 1
       urban_bed_positions[#urban_bed_positions + 1] = bed.spawn
       for _, pos in ipairs(composters) do
        if math.abs(pos.x - bed.spawn.x) <= 48 and math.abs(pos.y - bed.spawn.y) <= 48
          and math.abs(pos.z - bed.spawn.z) <= 48 then
         beds_in_range = beds_in_range + 1
         break
        end
       end
      end
     end
     local reachable_composters = 0
     for _, pos in ipairs(composters) do
      for _, bed in ipairs(urban_bed_positions) do
       if math.abs(pos.x - bed.x) <= 48 and math.abs(pos.y - bed.y) <= 48
         and math.abs(pos.z - bed.z) <= 48 then
        reachable_composters = reachable_composters + 1
        break
       end
      end
     end
     report.farm_job_reach = {urban_beds = urban_beds,
      beds_with_composter_within_48 = beds_in_range, composters = #composters,
      composters_with_urban_bed_within_48 = reachable_composters,
      note = 'geometric bed-spawn reach only; does not observe profession claims or navigation'}
    end
    -- Re-read every structure against its schematic, rotation by rotation.
    -- Colonnade nodes (issue #342) are not part of any schematic; they are
    -- checked below, and they may sit in the empty columns of a box.
    local drawn = {}
    for _, c in ipairs(result.plan.colonnade or {}) do
     drawn[c.x .. ',' .. (result.ground_y + c.dy) .. ',' .. c.z] = true
    end
    local mismatches, compared, mismatch_samples = 0, 0, {}
    -- Wall towers may deliberately overwrite cathedral and castle blocks (#320).
    local function in_tower(p)
     for _, t in ipairs(town.structures) do
      if t.kind == 'wall_feature' and p.x >= t.min.x and p.x <= t.max.x
        and p.y >= t.min.y and p.y <= t.max.y and p.z >= t.min.z and p.z <= t.max.z then
       return true
      end
     end
     return false
    end
    for _, b in ipairs(town.structures) do
     local entry = entries[b.id]
     local s = assert(core.read_schematic(root .. '/' .. entry.path, {}))
     for z = 0, s.size.z - 1 do for y = 0, s.size.y - 1 do for x = 0, s.size.x - 1 do
      local want = s.data[z * s.size.x * s.size.y + y * s.size.x + x + 1]
      local p = vector.add(b.min, towns.schematic.rotate_offset(s.size, {x = x, y = y, z = z}, b.rotation))
      local have = core.get_node(p).name
      local expected = (b.swaps and b.swaps[want.name]) or want.name
      expected = towns.schematic.turn_armchair(expected, b.rotation / 90)
      -- Placement repairs wall connection names after rotation (#166).
      -- Compare with that intended connected variant, not the captured name.
      if core.get_item_group(expected, 'wall') > 0 then
       expected = towns.schematic.wall_name(expected, function(dx,dy,dz)
        local q = vector.offset(p,dx,dy,dz)
        if q.x < b.min.x or q.x > b.max.x or q.y < b.min.y or q.y > b.max.y
          or q.z < b.min.z or q.z > b.max.z then return nil end
        local n = core.get_node(q).name
        return n ~= 'air' and n or nil
       end)
      end
      local intruded = (b.kind == 'cathedral' or b.kind == 'castle') and in_tower(p)
      if not intruded then compared = compared + 1 end
      -- Normal simulation continues during asynchronous construction: grass
      -- decays under opaque floors or spreads to exposed dirt; crops grow.
      local grass_decay = expected == "mcl_core:dirt_with_grass" and have == "mcl_core:dirt"
       and core.get_item_group(core.get_node(vector.offset(p,0,1,0)).name, "opaque") > 0
      local grass_growth = expected == "mcl_core:dirt" and have == "mcl_core:dirt_with_grass"
       and core.get_item_group(core.get_node(vector.offset(p,0,1,0)).name, "opaque") == 0
      local crop, stage = expected:match("^(mcl_farming:%a+)_(%d+)$")
      local actual_crop, actual_stage = have:match("^(mcl_farming:%a+)_(%d+)$")
      local crop_growth = crop and crop == actual_crop and tonumber(actual_stage) >= tonumber(stage)
       and core.get_item_group(expected, "plant") > 0 and core.get_item_group(have, "plant") > 0
      if not intruded and not drawn[p.x .. ',' .. p.y .. ',' .. p.z] and have ~= expected
        and not grass_decay and not grass_growth and not crop_growth then
       mismatches = mismatches + 1
       if #mismatch_samples < 12 then mismatch_samples[#mismatch_samples+1] = {id=b.id,have=have,want=expected,pos=p} end
      end
     end end end
    end
    report.compared_nodes, report.mismatched_nodes = compared, mismatches
    report.mismatch_samples = mismatch_samples
    check(mismatches == 0, 'every schematic node matches (' .. mismatches .. ' of ' .. compared .. ' differ)')
    -- Colonnade (issue #342): every node the builder wrote is in place.
    if result.plan.colonnade then
     local present = 0
     for _, c in ipairs(result.plan.colonnade) do
      if core.get_node({x = c.x, y = result.ground_y + c.dy, z = c.z}).name == c.name then
       present = present + 1
      end
     end
     local written = town.colonnade and town.colonnade.written or 0
     report.colonnade = {nodes = #result.plan.colonnade, present = present, written = written}
     check(written > 0 and present == written, 'colonnade nodes are in place (' .. present .. ' present, '
      .. written .. ' written of ' .. #result.plan.colonnade .. ')')
    end
    -- Real cathedral and castle schematics present (medieval only: the Roman
    -- plan has neither).
    if town_type == nil then
     local kinds = {}
     for _, b in ipairs(town.structures) do kinds[b.kind] = (kinds[b.kind] or 0) + 1 end
     check(kinds.cathedral == 1 and kinds.castle == 1, 'real cathedral and castle placed')
    end
    -- Outdoor objects use the same composition and placement path, but have
    -- no building door. Their reserved approach stays walkable after writing.
    local object_counts = {}
    for _, o in ipairs(result.plan.objects or {}) do
     object_counts[o.id] = (object_counts[o.id] or 0) + 1
     local reachable = true
     for _, p in ipairs(o.access or {}) do
      local feet = core.get_node({x=p.x,y=result.ground_y+1,z=p.z}).name
      local head = core.get_node({x=p.x,y=result.ground_y+2,z=p.z}).name
      local floor = core.get_node({x=p.x,y=result.ground_y,z=p.z}).name
      local fd, hd, gd = core.registered_nodes[feet], core.registered_nodes[head], core.registered_nodes[floor]
      reachable = reachable and fd and hd and gd and not fd.walkable and not hd.walkable and gd.walkable
     end
     check(reachable, o.id .. ' reserved access is walkable after town construction')
    end
    report.objects = object_counts
    -- Doors: independent walk of the route cells in the finished world.
    local g = result.ground_y
    report.door_steps = {}
    for _, d in ipairs(town.doors) do
     report.door_steps[#report.door_steps + 1] = d.id .. ':' .. d.steps
     local e = d.entrance
     local feet, head = core.get_node(e).name, core.get_node(vector.add(e, {x = 0, y = 1, z = 0})).name
     local def = core.registered_nodes[feet]
     check(def ~= nil and (feet == 'air' or def.walkable == false or feet:find('door') ~= nil
       or feet:find('gate') ~= nil), d.kind .. ' ' .. d.id .. ' door node usable: ' .. feet)
     local ap = d.approach
     local floor = core.registered_nodes[core.get_node({x = ap.x, y = g, z = ap.z}).name]
     check(floor ~= nil and floor.walkable ~= false, d.id .. ' approach floor walkable')
     local st
     for _, b in ipairs(town.structures) do if b.id == d.id and b.entrance.x == e.x and b.entrance.z == e.z then st = b end end
     local route, why = towns.builder.check_door(st, g, function(x, y, z)
      local n = core.get_node({x = x, y = y, z = z}).name
      if n == 'air' then return {walkable = false}, n end
      return towns.placement.node_info(core.registered_nodes, n), n
     end)
     check(route ~= nil, d.id .. ' door route walked in the finished world' .. (why and (': ' .. why) or ''))
    end
    -- Touching buildings: pairs of ordinary structures with zero gap.
    local touching = 0
    for i = 1, #town.structures do for j = i + 1, #town.structures do
     local a, c = town.structures[i], town.structures[j]
     local dx, dz = rect_gap(a.rect, c.rect)
     if dx == 0 and dz <= 1 or dz == 0 and dx <= 1 then touching = touching + 1 end
    end end
    report.touching_pairs = touching
    local content_n = 0
    for _, b in ipairs(town.structures) do if b.kind == 'content' then content_n = content_n + 1 end end
    if content_n >= 2 then check(touching >= 1, 'at least one pair of adjacent buildings (' .. touching .. ')') end
    local plan = result.plan
    -- City hall (#106) stands beside the market: the market node in front
    -- of its door is pavement, its facade end cells are not.
    local hall = plan.sites.city_hall
    if hall then
     local r, f = hall.rect, hall.facing
     local side = f.x > 0 and '+x' or f.x < 0 and '-x' or f.z > 0 and '+z' or '-z'
     local ends
     if side == '-z' then ends = {{r.x1, r.z1}, {r.x2, r.z1}}
     elseif side == '+z' then ends = {{r.x1, r.z2}, {r.x2, r.z2}}
     elseif side == '-x' then ends = {{r.x1, r.z1}, {r.x1, r.z2}}
     else ends = {{r.x2, r.z1}, {r.x2, r.z2}} end
     for i, e in ipairs(ends) do
      local n = core.get_node({x = e[1], y = g, z = e[2]}).name
      report['hall_facade_end_' .. i] = n
      check(n ~= 'mcl_core:cobble' and n ~= 'mcl_core:gravel',
       'city hall facade end ' .. i .. ' not pavement: ' .. n)
     end
     local p = hall.approach.pos
     local n = core.get_node({x = p.x, y = g, z = p.z}).name
     report.hall_approach = n
     check(n == 'mcl_core:cobble', 'market node in front of the hall door is pavement: ' .. n)
    end
    -- Functional node initialization (ticket #46), verified in the engine.
    local setup = town.setup
    check(setup ~= nil, 'node setup report present')
    if setup then
     report.node_setup = {initialized = setup.initialized, by_name = setup.by_name,
      failed = #setup.failed, unregistered = #setup.unregistered, unhandled = setup.unhandled}
     check(#setup.failed == 0 and #setup.unregistered == 0, 'node setup: no failed or unregistered nodes')
     check(#setup.unhandled == 0, 'node setup: no unhandled required initialization (' .. #setup.unhandled .. ')')
     check(setup.initialized > 0, 'node setup initialized nodes: ' .. setup.initialized)
    end
    -- Containers and devices carry the lists their constructors define.
    local EXPECT = {
     ['mcl_jukebox:jukebox'] = {main = 1}, ['mcl_barrels:barrel_closed'] = {main = 27},
     ['mcl_furnaces:furnace'] = {src = 1, fuel = 1, dst = 1}, ['mcl_smoker:smoker'] = {src = 1, fuel = 1, dst = 1},
     ['mcl_blast_furnace:blast_furnace'] = {src = 1, fuel = 1, dst = 1},
     ['mcl_chests:chest_small'] = {main = 27}, ['mcl_chests:chest_left'] = {main = 27},
     ['mcl_chests:chest_right'] = {main = 27}, ['mcl_chests:trapped_chest_small'] = {main = 27},
     ['mcl_chests:trapped_chest_left'] = {main = 27}, ['mcl_chests:trapped_chest_right'] = {main = 27},
     ['mcl_itemframes:frame'] = {main = 1}, ['mcl_itemframes:plate'] = {main = 1},
     ['mcl_books:bookshelf'] = {main = 27}, ['mcl_brewing:stand_000'] = {input = 1, fuel = 1, stand = 3},
     ['mcl_composters:composter'] = {src = 1, dst = 1}, ['mcl_dispensers:dispenser'] = {main = 9},
    }
    local FORMSPEC = {['mcl_furnaces:furnace'] = true, ['mcl_smoker:smoker'] = true,
     ['mcl_blast_furnace:blast_furnace'] = true, ['mcl_brewing:stand_000'] = true,
     ['mcl_dispensers:dispenser'] = true, ['mcl_grindstone:grindstone'] = true}
    local counts, bad, snapshots = {}, 0, {}
    -- Canonical text form: core.serialize numbers shared references in
    -- pairs() order, which differs between identical tables.
    local function signature(meta)
     local t = meta:to_table()
     local parts = {}
     local keys = {}
     for k in pairs(t.fields) do keys[#keys + 1] = k end
     table.sort(keys)
     for _, k in ipairs(keys) do parts[#parts + 1] = 'f:' .. k .. '=' .. tostring(t.fields[k]) end
     local lists = {}
     for l in pairs(t.inventory) do lists[#lists + 1] = l end
     table.sort(lists)
     for _, l in ipairs(lists) do
      local strs = {}
      for i, st in ipairs(t.inventory[l]) do strs[i] = st:to_string() end
      parts[#parts + 1] = 'l:' .. l .. '=[' .. table.concat(strs, '|') .. ']'
     end
     return table.concat(parts, '\n')
    end
    local names = {}
    for n in pairs(EXPECT) do names[#names + 1] = n end
    for n in pairs(FORMSPEC) do if not EXPECT[n] then names[#names + 1] = n end end
    names[#names + 1] = 'mcl_fences:fence_gate'
    for _, b in ipairs(town.structures) do
     for _, p in ipairs(core.find_nodes_in_area(b.min, b.max, names)) do
      local n = core.get_node(p).name
      counts[n] = (counts[n] or 0) + 1
      local meta = core.get_meta(p)
      local inv = meta:get_inventory()
      for list, size in pairs(EXPECT[n] or {}) do
       if inv:get_size(list) < size then bad = bad + 1; check(false, b.id .. ' ' .. n .. ' list ' .. list .. ' at ' .. core.pos_to_string(p) .. ' has size ' .. inv:get_size(list)) end
      end
      if FORMSPEC[n] and meta:get_string('formspec') == '' then bad = bad + 1; check(false, n .. ' has no formspec at ' .. core.pos_to_string(p)) end
      if n == 'mcl_fences:fence_gate' and meta:get_string('state') == '' then bad = bad + 1; check(false, 'fence gate state unset at ' .. core.pos_to_string(p)) end
      snapshots[core.pos_to_string(p)] = signature(meta)
     end
    end
    report.functional_nodes = counts
    check(bad == 0, 'functional nodes carry their inventories and formspecs')
    -- Every chest has its entity.
    local chests, missing_entity = 0, 0
    for _, b in ipairs(town.structures) do
     for _, p in ipairs(core.find_nodes_in_area(b.min, b.max, {'group:chest_entity'})) do
      chests = chests + 1
      local found = false
      for _, o in ipairs(core.get_objects_inside_radius(p, 0.6)) do
       local le = o:get_luaentity()
       if le and le.name and le.name:find('^mcl_chests:') then found = true end
      end
      if not found then missing_entity = missing_entity + 1 end
     end
    end
    report.chest_entities = {chests = chests, missing = missing_entity}
    check(missing_entity == 0, 'every chest has its entity (' .. missing_entity .. ' of ' .. chests .. ' missing)')
    -- Idempotence: a second adapter call on a fresh state changes no metadata.
    do
     local env = towns.node_setup.core_env(core, {itemframes = rawget(_G, 'mcl_itemframes'), chests = rawget(_G, 'mcl_chests')},
      function(b) local e = entries[b.id]; return e and towns.schematic.required_nodes(e, towns.modpath) end)
     local function entity_count()
      local n = 0
      for _, b in ipairs(town.structures) do
       for _, o in ipairs(core.get_objects_in_area(b.min, vector.add(b.max, {x = 1, y = 1, z = 1}))) do
        local le = o:get_luaentity()
        if le and le.name and (le.name:find('^mcl_chests:') or le.name:find('^mcl_armor_stand:')) then n = n + 1 end
       end
      end
      return n
     end
     local entities_before = entity_count()
     local state = {}
     local again = towns.node_setup.initialize(town.structures, env, {})
     check(#again.failed == 0, 'second node setup call has no failures')
     local changed = 0
     for key, before in pairs(snapshots) do
      local x, y, z = key:match('%((-?%d+),(-?%d+),(-?%d+)%)')
      local p = {x = tonumber(x), y = tonumber(y), z = tonumber(z)}
      if signature(core.get_meta(p)) ~= before then changed = changed + 1; report.changed_node = key .. ' ' .. core.get_node(p).name .. ' ' .. before .. ' => ' .. signature(core.get_meta(p)) end
     end
     report.entities = {before = entities_before, after = entity_count()}
     check(report.entities.after == entities_before, 'second node setup call adds no entities (' .. entities_before .. ' -> ' .. report.entities.after .. ')')
     -- Same state twice: the completed placements are skipped outright.
     local first = towns.node_setup.initialize(town.structures, env, state)
     local third = towns.node_setup.initialize(town.structures, env, state)
     check(third.already_done == third.placements and third.initialized == 0,
      'same-state repeat skips completed placements (' .. third.already_done .. ' of ' .. third.placements .. ')')
     check(entity_count() == entities_before, 'same-state repeat adds no entities')
     report.repeat_changed_nodes = changed
     check(changed == 0, 'second node setup call preserves metadata (' .. changed .. ' nodes changed)')
    end
    -- Bed enumeration (ticket #47): the summary's report, re-derived from
    -- the schematics' own bed nodes, plus Living Villages' view of the bed.
    do
     local beds = town.beds
     check(beds ~= nil, 'bed enumeration report present' .. (town.beds_error and (': ' .. town.beds_error) or ''))
     if beds then
      local per, expected_pairs, mismatch = {}, 0, 0
      for i, b in ipairs(town.structures) do
       local entry = entries[b.id]
       local s = assert(core.read_schematic(root .. '/' .. entry.path, {}))
       local n = 0
       for _, node in ipairs(s.data) do
        if node.name:find('^mcl_beds:.*_bottom$') then n = n + 1 end
       end
       local sum = beds.by_structure[i]
       local row = {id = b.id, kind = b.kind, path = entry.path, schematic_beds = n, valid = sum.valid, skipped = sum.skipped}
       per[#per + 1] = row
       if b.id == "roman_palace" then
        check(sum.valid == 20 and sum.skipped == 0, "palace has 20 usable resident beds")
       end
       expected_pairs = expected_pairs + n
       if sum.valid + sum.skipped ~= n then
        mismatch = mismatch + 1
        check(false, 'bed count for ' .. b.id .. ' matches its schematic: ' .. sum.valid .. '+' .. sum.skipped .. ' vs ' .. n)
       end
      end
      report.beds = {valid = beds.count, skipped = #beds.skipped, schematic_beds = expected_pairs,
       by_color = beds.by_color, per_structure = per}
      report.bed_skips = {}
      for _, k in ipairs(beds.skipped) do
       report.bed_skips[#report.bed_skips + 1] = k.id .. ' ' .. k.name .. ' ' .. core.pos_to_string(k.pos) .. ' ' .. k.reason
      end
      check(mismatch == 0, 'every building bed count matches its schematic')
      check(beds.count + #beds.skipped == expected_pairs, 'valid + skipped beds equal the schematic pairs (' .. beds.count .. '+' .. #beds.skipped .. ' vs ' .. expected_pairs .. ')')
      -- Every valid bed: bottom and top nodes as reported, spawn cell standable.
      local bad = 0
      -- As strong as the enumeration: open (or carpet) feet cell, open head
      -- cell, walkable harmless floor below.
      local function open(p)
       local d = core.registered_nodes[core.get_node(p).name]
       return d ~= nil and d.walkable == false
      end
      local function spawn_ok(p)
       local feet = core.get_node(p).name
       local fd = core.registered_nodes[feet]
       local floor = core.registered_nodes[core.get_node({x = p.x, y = p.y - 1, z = p.z}).name]
       return fd ~= nil and (open(p) or core.get_item_group(feet, 'carpet') > 0)
        and open({x = p.x, y = p.y + 1, z = p.z})
        and floor ~= nil and floor.walkable ~= false
        and (floor.damage_per_second or 0) <= 0
        and (floor.liquidtype == nil or floor.liquidtype == 'none')
      end
      for i, bed in ipairs(beds.beds) do
       if i > 1 then
        local a, c = beds.beds[i - 1].pos, bed.pos
        if not (a.x < c.x or (a.x == c.x and (a.y < c.y or (a.y == c.y and a.z < c.z)))) then bad = bad + 1 end
       end
       local nb, nt = core.get_node(bed.pos), core.get_node(bed.top)
       local d = core.facedir_to_dir(nb.param2)
       if core.get_item_group(nb.name, 'bed') ~= 1 or core.get_item_group(nt.name, 'bed') ~= 2
         or nt.param2 ~= nb.param2 or not vector.equals(bed.top, vector.add(bed.pos, d))
         or not spawn_ok(bed.spawn) then
        bad = bad + 1
       end
       -- mcl_beds' own top-lookup agrees with the reported top.
       if mcl_beds and mcl_beds.get_bed_top and not vector.equals(mcl_beds.get_bed_top(bed.pos), bed.top) then bad = bad + 1 end
      end
      check(bad == 0, 'reported beds are sorted, paired and have a free spawn cell (' .. bad .. ' bad)')
     end
    end
    -- Residents (ticket #48): the build already spawned one villager per
    -- valid bed; verify against the world, then repeat and simulate an
    -- interrupted attempt. Phase 2 (a fresh server start on the same world)
    -- re-checks persistence.
    do
     local beds = town.beds
     local res = town.residents
     check(res ~= nil, 'resident initialization report present' .. (town.residents_error and (': ' .. town.residents_error) or ''))
     if beds and res then
      report.residents = {spawned = res.spawned, failed = res.failed, already_done = res.already_done,
       claimed = res.claimed, interrupted = res.interrupted, line = res.summary}
      check(res.spawned == beds.count and res.failed == 0, 'one resident spawned per valid bed (' .. res.spawned .. ' of ' .. beds.count .. ', ' .. res.failed .. ' failed)')
      local mid = vector.multiply(vector.add(town.bounds.min, town.bounds.max), 0.5)
      local function villagers()
       local out = {}
       for _, o in ipairs(core.get_objects_inside_radius(mid, 400)) do
        local le = o:get_luaentity()
        if le and le.name == 'mobs_mc:villager' then out[#out + 1] = le end
       end
       return out
      end
      local vs = villagers()
      check(#vs >= beds.count, 'villager entities cover the valid beds (' .. #vs .. ' vs ' .. beds.count .. ')')
      local bed_at = {}
      for _, b in ipairs(beds.beds) do bed_at[core.pos_to_string(b.pos)] = b end
      local bad, used = 0, {}
      for _, le in ipairs(vs) do
       local b = le._bed and bed_at[core.pos_to_string(le._bed)]
       local meta = b and core.get_meta(b.pos)
       if not b or used[core.pos_to_string(b.pos)] or not le._id or meta:get_string('villager') ~= le._id
         or meta:get_string('player') ~= '' then
        bad = bad + 1
       else
        used[core.pos_to_string(b.pos)] = true
        -- The villager's own validate_bed/take_bed rule: within 2 of the node.
        if vector.distance(le.object:get_pos(), b.pos) > 4 then bad = bad + 1 end
       end
      end
      report.missing_residents = {}
      for _, bed in ipairs(beds.beds) do
       if not used[core.pos_to_string(bed.pos)] then
        report.missing_residents[#report.missing_residents + 1] = {id=bed.id,kind=bed.kind,pos=bed.pos}
       end
      end
      check(bad == 0, 'each villager owns exactly one valid bed and the bed meta agrees (' .. bad .. ' bad)')
      local meta_claims = 0
      for _, b in ipairs(beds.beds) do
       if core.get_meta(b.pos):get_string('villager') ~= '' then meta_claims = meta_claims + 1 end
      end
      check(meta_claims == beds.count, 'every valid bed carries a villager claim (' .. meta_claims .. ')')
      local store = towns.populated.store
      local again = towns.residents.initialize(beds.beds, towns.residents.core_env(core), store)
      report.residents.repeat_call = {spawned = again.spawned, already_done = again.already_done}
      check(again.spawned == 0 and again.already_done == beds.count and again.failed == 0, 'repeated initialization spawns nothing (' .. again.spawned .. ' spawned, ' .. again.already_done .. ' already done)')
      check(#villagers() == beds.count, 'villager count unchanged after repeat')
      -- Interrupted attempt: a leftover pending record is reported, not retried.
      if beds.beds[1] then
       local k = towns.residents.record_key(beds.beds[1].pos)
       local saved = store.get(k)
       store.set(k, 'pending')
       local pend = towns.residents.initialize(beds.beds, towns.residents.core_env(core), store)
       store.set(k, saved)
       check(pend.interrupted == 1 and pend.spawned == 0, 'pending record is reported and not retried')
       check(#villagers() == beds.count, 'villager count unchanged after pending restart')
      end
      local ids = {}
      for _, b in ipairs(town.structures) do
       -- excluded_beds must travel with the box: the restart enumeration
       -- skips them exactly as the build did (issue #222).
       ids[#ids + 1] = {id = b.id, kind = b.kind, min = b.min, max = b.max, excluded_beds = b.excluded_beds}
      end
      report.resident_boxes = ids
      report.resident_bed_count = beds.count
     end
    end
    -- Living Villages recognizes the tavern jukebox (its own keeper.lua claim
    -- logic) and the well (its own well.lua examine), by calling its modules.
    do
     local lv = core.get_modpath('living_villages')
     check(lv ~= nil, 'living_villages is loaded')
     if lv then
      local keeper = dofile(lv .. '/keeper.lua')
      local well_mod = dofile(lv .. '/well.lua')
      local taverns, jukeboxes, claimed, wells, recognized_wells = 0, 0, 0, 0, 0
      for _, b in ipairs(town.structures) do
       if b.role == 'tavern' then
        taverns = taverns + 1
        for _, p in ipairs(core.find_nodes_in_area(b.min, b.max, {'mcl_jukebox:jukebox'})) do
         jukeboxes = jukeboxes + 1
         local meta = core.get_meta(p)
         local before = meta:get_string('villager')
         local villager = {_id = 'towns-place-check', _profession = 'unemployed', child = false}
         if before == '' and keeper.employ(villager, p) and meta:get_string('villager') == 'towns-place-check'
           and villager._villages_keeper == true and keeper.claimed_jukebox(villager) ~= nil then
          claimed = claimed + 1
         end
         meta:set_string('villager', before)
        end
       elseif b.role == 'well' then
        wells = wells + 1
        local found = false
        for _, p in ipairs(core.find_nodes_in_area(b.min, b.max, {'mcl_core:water_source'})) do
         if not found and core.get_node({x = p.x + 1, y = p.y, z = p.z}).name == 'mcl_core:water_source'
          and core.get_node({x = p.x, y = p.y, z = p.z + 1}).name == 'mcl_core:water_source'
          and core.get_node({x = p.x + 1, y = p.y, z = p.z + 1}).name == 'mcl_core:water_source' then
          local w = well_mod.examine(p)
          if w then found = true; recognized_wells = recognized_wells + 1; report.well_at = p end
         end
        end
       end
      end
      report.living_villages = {taverns = taverns, jukeboxes = jukeboxes, claimable_jukeboxes = claimed,
       wells = wells, recognized_wells = recognized_wells}
      check(taverns >= 1, 'the town contains a tavern (' .. taverns .. ')')
      check(jukeboxes >= 1 and claimed == jukeboxes, 'every tavern jukebox is claimable by a Living Villages keeper (' .. claimed .. ' of ' .. jukeboxes .. ')')
      check(wells >= 1, 'the town contains a well (' .. wells .. ')')
      check(wells >= 1 and recognized_wells == wells, 'every well is recognized by Living Villages well.lua (' .. recognized_wells .. ' of ' .. wells .. ')')
     end
    end
    scenario_checks(result, summary, town)
    finish()
   end)
   if not ok2 then check(false, 'verification error: ' .. tostring(err2)); finish() end
  end
  local started = controller.run('place_check', 'medieval ' .. seed)
  check(started == true, 'controller accepted /towns_generate ' .. seed)
  end)
 end)
 if not ok then check(false, 'startup error: ' .. tostring(err)); finish() end
end) end)
