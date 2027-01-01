-- Read-only capture of the bath labyrinth and grotto from a Testlandia snapshot (#597).
-- Reads grotto-job.json and writes grotto.json: the cells that belong to the new build,
-- in Testlandia coordinates, with node name, param2 and metadata.
--   Y >= job.template_y0: cells whose node name differs from the old bath template
--     (mapped with file = sum - world, y - template_y0), minus job.skip_names (road noise).
--   Y <  job.template_y0: cells that are not natural ground (air, water, chairs) and not
--     in job.skip_names_below (an unrelated cobble foundation).
local function read_json(path)
 local f = assert(io.open(path, 'r')); local v = assert(core.parse_json(f:read('*a'))); f:close(); return v
end
local function plain(v)
 if type(v) == 'userdata' then return v.to_string and v:to_string() or tostring(v) end
 if type(v) ~= 'table' then return v end
 local t = {}; for k, w in pairs(v) do if w ~= nil then t[k] = plain(w) end end; return t
end
local NATURAL = {['mcl_core:stone'] = true, ['mcl_core:dirt'] = true, ['mcl_core:gravel'] = true,
 ['mcl_core:granite'] = true, ['mcl_core:diorite'] = true, ['mcl_core:andesite'] = true}
local function natural(n) return NATURAL[n] or n:find('^mcl_core:stone_with_') ~= nil end

core.register_on_mods_loaded(function() core.after(0, function()
 local wp = core.get_worldpath()
 local job = read_json(wp .. '/grotto-job.json')
 local lo, hi = job.min, job.max
 local tmpl = assert(core.read_schematic(wp .. '/bath-old.mts', {}))
 local ts = tmpl.size
 local skip, skip_below = {}, {}
 for _, n in ipairs(job.skip_names) do skip[n] = true end
 for _, n in ipairs(job.skip_names_below) do skip_below[n] = true end
 core.emerge_area(lo, hi, function(_, action, remaining)
  assert(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, 'Emerge failed')
  if remaining ~= 0 then return end
  core.after(0, function()
   local cells, skipped = {}, {}
   for z = lo.z, hi.z do for y = lo.y, hi.y do for x = lo.x, hi.x do
    local p = {x = x, y = y, z = z}
    local n = core.get_node(p)
    assert(n.name ~= 'ignore', 'Unloaded cell ' .. core.pos_to_string(p))
    local keep
    if y >= job.template_y0 then
     local fx, fy, fz = job.x_sum - x, y - job.template_y0, job.z_sum - z
     assert(fx >= 0 and fx < ts.x and fy < ts.y and fz >= 0 and fz < ts.z, 'outside template at ' .. core.pos_to_string(p))
     local t = tmpl.data[fz * ts.x * ts.y + fy * ts.x + fx + 1]
     if t.name ~= n.name then
      if skip[n.name] then skipped[#skipped + 1] = p else keep = true end
     end
    else
     keep = not natural(n.name) and not skip_below[n.name]
    end
    if keep then
     local meta = plain(core.get_meta(p):to_table())
     local c = {x = x, y = y, z = z, name = n.name, param2 = n.param2}
     if next(meta.fields or {}) or next(meta.inventory or {}) then c.fields = meta.fields; c.inventory = meta.inventory end
     cells[#cells + 1] = c
    end
   end end end
   local f = assert(io.open(wp .. '/grotto.json', 'w'))
   f:write(assert(core.write_json({cells = cells, skipped_noise = skipped}, true))); f:close()
   core.request_shutdown('grotto captured', false, 0)
  end)
 end)
end) end)
