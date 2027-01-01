-- #597, run on a disposable copy of TownsWorkshop (helper mod installed by stage.py).
-- mode 'place': raise the bath four nodes (nodes, param2, metadata, inventories, timers), fill
--   Y 6..10 under it with stone, raise the dirt plinth ring to the same grade, place the captured
--   Testlandia labyrinth and grotto rotated 180, and verify every cell in memory.
-- mode 'verify': reload the saved map and compare hashes with the place pass.
local DY = 4
local BATH_LO, BATH_HI = {x = 101, y = 7, z = 398}, {x = 186, y = 24, z = 441}
local PLINTH_LO, PLINTH_HI = {x = 97, z = 397}, {x = 191, z = 444}
local FOOT_Y_LO, FOOT_Y_HI = 6, 28      -- footprint volume whose content changes
local RING_GROUND = 8                   -- ring dirt row that stays; Y 9..12 dirt and Y=13 grass are new
local NEW_GRADE = 13
local FILL_HI = 10                      -- stone in the bath columns up to Y=10

local function read_json(path)
 local f = assert(io.open(path, 'r')); local v = assert(core.parse_json(f:read('*a'))); f:close(); return v
end
local function write_json(path, value)
 local f = assert(io.open(path, 'w')); f:write(assert(core.write_json(value, true))); f:close()
end
local function plain(v)
 if type(v) == 'userdata' then return v.to_string and v:to_string() or tostring(v) end
 if type(v) ~= 'table' then return v end
 local t = {}; for k, w in pairs(v) do if w ~= nil then t[k] = plain(w) end end; return t
end
local function close_table(a, b)
 if type(a) ~= type(b) then return false end
 if type(a) ~= 'table' then return a == b end
 for k, v in pairs(a) do if not close_table(v, b[k]) then return false end end
 for k, v in pairs(b) do if not close_table(v, a[k]) then return false end end
 return true
end
local function timer_snapshot(p)
 local t = core.get_node_timer(p)
 if not t:is_started() then return nil end
 return {timeout = t:get_timeout(), elapsed = t:get_elapsed()}
end
local function restore_display(p, name)
 if name == 'mcl_armor_stand:armor_stand' then core.registered_nodes[name].on_construct(p)
 elseif name:find('mcl_itemframes:') and mcl_itemframes then mcl_itemframes.update_entity(p)
 elseif core.get_item_group(name, 'chest_entity') > 0 and mcl_chests then mcl_chests.select_and_spawn_entity(p, core.get_node(p))
 elseif name:find('mcl_signs:') and mcl_signs then mcl_signs.update_sign(p) end
end
local function ground(n)
 return n == 'mcl_core:dirt' or n == 'mcl_core:dirt_with_grass' or n == 'mcl_core:gravel' or n == 'mcl_core:stone'
  or n == 'mcl_core:granite' or n == 'mcl_core:diorite' or n == 'mcl_core:andesite' or n:find('^mcl_core:stone_with_') ~= nil
end
local function key(x, y, z) return x .. ',' .. y .. ',' .. z end
local function in_bath_column(x, z) return x >= BATH_LO.x and x <= BATH_HI.x and z >= BATH_LO.z and z <= BATH_HI.z end
local function in_footprint(x, y, z)
 return x >= PLINTH_LO.x and x <= PLINTH_HI.x and z >= PLINTH_LO.z and z <= PLINTH_HI.z and y >= FOOT_Y_LO and y <= FOOT_Y_HI
end
-- Testlandia to workshop (bath rotated 180, then raised): x = 163 - X, y = Y - 2, z = 746 - Z.
local function target(c) return {x = 163 - c.x, y = c.y - 2, z = 746 - c.z} end

local wp = core.get_worldpath()
local job = read_json(wp .. '/bath-grotto-job.json')
local report = {mode = job.mode, failures = {}}
local function fail(msg) if #report.failures < 100000 then report.failures[#report.failures + 1] = msg end end

local LOW = {x = 90, y = 0, z = 390}
local HIGH = {x = 198, y = 36, z = 452}

-- Hash of every cell in the emerged region outside the footprint volume.
local function outside_hash()
 local parts, n = {}, 0
 for z = LOW.z, HIGH.z do for y = LOW.y, HIGH.y do for x = LOW.x, HIGH.x do
  if not in_footprint(x, y, z) then
   local node = core.get_node({x = x, y = y, z = z}); n = n + 1; parts[n] = node.name .. ':' .. node.param2
  end
 end end end
 return core.sha1(table.concat(parts, ',')), n
end
-- Hash of the new capture box (x 101..186, y 6..28, z 398..441) and its metadata count.
local function box_hash()
 local parts, n, meta = {}, 0, 0
 for z = BATH_LO.z, BATH_HI.z do for y = FOOT_Y_LO, FOOT_Y_HI do for x = BATH_LO.x, BATH_HI.x do
  local p = {x = x, y = y, z = z}; local node = core.get_node(p); n = n + 1
  parts[n] = node.name .. ':' .. node.param2
  local m = core.get_meta(p):to_table()
  if next(m.fields or {}) or next(m.inventory or {}) then meta = meta + 1 end
 end end end
 return core.sha1(table.concat(parts, ',')), meta
end

core.register_on_mods_loaded(function() core.after(0, function()
 core.emerge_area(LOW, HIGH, function(_, action, remaining)
  assert(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, 'Emerge failed')
  if remaining ~= 0 then return end
  core.after(0, function()
   if job.mode == 'verify' then
    local before = read_json(wp .. '/bath-grotto-place.json')
    report.outside_hash_after = outside_hash()
    if report.outside_hash_after ~= before.outside_hash_before then fail('cells outside the footprint differ after reload') end
    report.region_hash_after, report.box_metadata_nodes = box_hash()
    if report.box_metadata_nodes ~= before.box_metadata_nodes then fail('metadata node count changed after reload') end
    write_json(wp .. '/bath-grotto-verify.json', report)
    core.request_shutdown('bath grotto verify done', false, 0)
    return
   end

   -- Preflight.
   for z = PLINTH_LO.z, PLINTH_HI.z do for x = PLINTH_LO.x, PLINTH_HI.x do
    if not in_bath_column(x, z) then
     -- Ring cells up to the new grade are overwritten or kept: allow air, natural ground (the
     -- plinth, gravel paths, the trimmed columns' stone and grass bank) and flowers.
     for y = RING_GROUND, NEW_GRADE do
      local n = core.get_node({x = x, y = y, z = z}).name
      if not (n == 'air' or ground(n) or n:find('^mcl_flowers:')) then fail('ring holds ' .. n .. ' at ' .. x .. ',' .. y .. ',' .. z) end
     end
     for y = NEW_GRADE + 1, FOOT_Y_HI do
      local n = core.get_node({x = x, y = y, z = z}).name
      if n ~= 'air' then fail('ring not clear: ' .. n .. ' at ' .. x .. ',' .. y .. ',' .. z) end
     end
    else
     for y = BATH_HI.y + 1, FOOT_Y_HI do
      local n = core.get_node({x = x, y = y, z = z}).name
      if n ~= 'air' then fail('space above the bath not clear: ' .. n .. ' at ' .. x .. ',' .. y .. ',' .. z) end
     end
    end
   end end
   for _, o in ipairs(core.get_objects_in_area({x = PLINTH_LO.x - 2, y = FOOT_Y_LO - 1, z = PLINTH_LO.z - 2},
     {x = PLINTH_HI.x + 2, y = FOOT_Y_HI + 2, z = PLINTH_HI.z + 2})) do
    local e = o:get_luaentity()
    if e and e.name == '__builtin:item' then fail('item entity already in the footprint') end
   end
   if #report.failures > 0 then write_json(wp .. '/bath-grotto-place.json', report); core.request_shutdown('preflight failed', false, 0); return end
   report.outside_hash_before, report.outside_cells = outside_hash()

   -- Snapshot, clear and fill.
   local snapshot, metadata_count = {}, 0
   for z = BATH_LO.z, BATH_HI.z do for y = BATH_LO.y, BATH_HI.y do for x = BATH_LO.x, BATH_HI.x do
    local p = {x = x, y = y, z = z}; local n = core.get_node(p)
    assert(n.name ~= 'ignore', 'Unloaded bath cell')
    local meta = plain(core.get_meta(p):to_table())
    if next(meta.fields or {}) or next(meta.inventory or {}) then metadata_count = metadata_count + 1 end
    snapshot[#snapshot + 1] = {p = {x = x, y = y + DY, z = z}, node = n, meta = meta, timer = timer_snapshot(p)}
   end end end
   report.bath_cells, report.bath_metadata_nodes = #snapshot, metadata_count
   for z = BATH_LO.z, BATH_HI.z do for y = BATH_LO.y, BATH_HI.y do for x = BATH_LO.x, BATH_HI.x do
    core.set_node({x = x, y = y, z = z}, {name = 'air'})
   end end end
   -- Clearing runs each node's on_destruct (it removes chest and armor-stand entities), but a
   -- door or bed also digs its other half and drops an item. Remove those drops; none may
   -- pre-exist there (checked below).
   report.dropped_items_removed = 0
   for _, o in ipairs(core.get_objects_in_area({x = PLINTH_LO.x - 2, y = FOOT_Y_LO - 1, z = PLINTH_LO.z - 2},
     {x = PLINTH_HI.x + 2, y = FOOT_Y_HI + 2, z = PLINTH_HI.z + 2})) do
    local e = o:get_luaentity()
    if e and e.name == '__builtin:item' then
     assert(core.get_node(o:get_pos()) ~= nil)
     o:remove(); report.dropped_items_removed = report.dropped_items_removed + 1
    end
   end
   for z = BATH_LO.z, BATH_HI.z do for x = BATH_LO.x, BATH_HI.x do
    for y = FOOT_Y_LO, FILL_HI do core.set_node({x = x, y = y, z = z}, {name = 'mcl_core:stone'}) end
   end end
   local ring = 0
   for z = PLINTH_LO.z, PLINTH_HI.z do for x = PLINTH_LO.x, PLINTH_HI.x do
    if not in_bath_column(x, z) then
     ring = ring + 1
     for y = RING_GROUND + 1, NEW_GRADE - 1 do core.set_node({x = x, y = y, z = z}, {name = 'mcl_core:dirt'}) end
     core.set_node({x = x, y = NEW_GRADE, z = z}, {name = 'mcl_core:dirt_with_grass'})
    end
   end end
   report.ring_columns = ring

   -- Restore the bath four nodes higher.
   for _, e in ipairs(snapshot) do
    core.swap_node(e.p, e.node); core.get_meta(e.p):from_table(e.meta)
    if e.timer then core.get_node_timer(e.p):start(e.timer.timeout, e.timer.elapsed) end
    restore_display(e.p, e.node.name)
   end

   -- Labyrinth and grotto: one-node schematics placed at rotation 180 so the engine turns param2.
   local grotto, param2_map = {}, {}
   for _, c in ipairs(job.cells) do
    local t = target(c); grotto[key(t.x, t.y, t.z)] = c
    assert(core.place_schematic(t, {size = {x = 1, y = 1, z = 1}, data = {{name = c.name, param2 = c.param2, prob = 255, force_place = true}}}, '180', nil, true), 'place failed')
    local got = core.get_node(t)
    local m = c.name .. ' ' .. c.param2 .. '>' .. got.param2
    param2_map[m] = (param2_map[m] or 0) + 1
    if c.fields or c.inventory then
     local meta = core.get_meta(t)
     for k, v in pairs(c.fields or {}) do meta:set_string(k, v) end
     for list, items in pairs(c.inventory or {}) do local inv = meta:get_inventory(); inv:set_size(list, #items); inv:set_list(list, items) end
    end
   end
   local facing = {}
   for m, n in pairs(param2_map) do
    local name = m:match('^(%S+)')
    local def = core.registered_nodes[name]
    if def and def.paramtype2 ~= 'none' and def.paramtype2 ~= 'color' and def.paramtype2 ~= 'flowingliquid' and def.paramtype2 ~= 'leveled' then facing[m] = n end
   end
   report.rotated_param2 = facing
   report.grotto_cells = #job.cells

   -- Verify in memory.
   local bad = {nodes = 0, fields = 0, inventory = 0, fill = 0, ring = 0, grotto = 0}
   for _, e in ipairs(snapshot) do
    local k = key(e.p.x, e.p.y, e.p.z)
    if not grotto[k] then
     local n = core.get_node(e.p)
     if n.name ~= e.node.name or n.param2 ~= e.node.param2 then bad.nodes = bad.nodes + 1; fail('bath node differs at ' .. k) end
     local got = plain(core.get_meta(e.p):to_table())
     if not close_table(got.fields or {}, e.meta.fields or {}) then bad.fields = bad.fields + 1; fail('bath metadata differs at ' .. k) end
     local inv = core.get_meta(e.p):get_inventory()
     for list, items in pairs(e.meta.inventory or {}) do
      if inv:get_size(list) ~= #items then bad.inventory = bad.inventory + 1 end
      for i, item in ipairs(items) do
       local a, b = inv:get_stack(list, i), ItemStack(item)
       if a:get_name() ~= b:get_name() or a:get_count() ~= b:get_count() or a:get_wear() ~= b:get_wear() then bad.inventory = bad.inventory + 1 end
      end
     end
    end
   end
   for k, c in pairs(grotto) do
    local t = target(c); local n = core.get_node(t)
    if n.name ~= c.name then bad.grotto = bad.grotto + 1; fail('grotto node differs at ' .. k .. ': ' .. n.name) end
    local got = core.get_meta(t):to_table().fields or {}
    for fk, fv in pairs(c.fields or {}) do if got[fk] ~= fv then bad.grotto = bad.grotto + 1; fail('grotto metadata differs at ' .. k) end end
   end
   for z = BATH_LO.z, BATH_HI.z do for x = BATH_LO.x, BATH_HI.x do
    for y = FOOT_Y_LO, FILL_HI do
     if not grotto[key(x, y, z)] and core.get_node({x = x, y = y, z = z}).name ~= 'mcl_core:stone' then bad.fill = bad.fill + 1; fail('fill differs at ' .. key(x, y, z)) end
    end
   end end
   for z = PLINTH_LO.z, PLINTH_HI.z do for x = PLINTH_LO.x, PLINTH_HI.x do
    if not in_bath_column(x, z) then
     for y = RING_GROUND + 1, FOOT_Y_HI do
      local want = y == NEW_GRADE and 'mcl_core:dirt_with_grass' or (y < NEW_GRADE and 'mcl_core:dirt' or 'air')
      local name = core.get_node({x = x, y = y, z = z}).name
      if name ~= want then
       bad.ring = bad.ring + 1; fail('ring differs at ' .. key(x, y, z) .. ': ' .. name)
      end
     end
    end
   end end
   local entities = {}
   for _, o in ipairs(core.get_objects_in_area({x = PLINTH_LO.x - 2, y = FOOT_Y_LO - 1, z = PLINTH_LO.z - 2},
     {x = PLINTH_HI.x + 2, y = FOOT_Y_HI + 2, z = PLINTH_HI.z + 2})) do
    local e = o:get_luaentity()
    if e then
     local p = o:get_pos(); entities[#entities + 1] = {name = e.name, x = math.floor(p.x + 0.5), y = math.floor(p.y + 0.5), z = math.floor(p.z + 0.5)}
     if e.name == '__builtin:item' then fail('stray item entity at ' .. key(p.x, p.y, p.z)) end
    end
   end
   report.entities = entities
   report.bad = bad
   report.outside_hash_after = outside_hash()
   if report.outside_hash_after ~= report.outside_hash_before then fail('cells outside the footprint changed') end
   report.region_hash_after, report.box_metadata_nodes = box_hash()
   write_json(wp .. '/bath-grotto-place.json', report)
   core.request_shutdown('bath grotto placed', false, 0)
  end)
 end)
end) end)
