-- Apply the edit list in job.json (mode 'apply') or verify it on the reloaded map (mode 'verify').
local wp = core.get_worldpath()
local function read_json(path) local f = assert(io.open(path, 'r')); local v = assert(core.parse_json(f:read('*a'))); f:close(); return v end
local function write_json(path, value) local f = assert(io.open(path, 'w')); f:write(assert(core.write_json(value, true))); f:close() end
local job = read_json(wp .. '/job.json')
local mode = job.mode
local report = {mode = mode, failures = {}}
local function fail(m) report.failures[#report.failures + 1] = m end
local function key(p) return p.x .. ',' .. p.y .. ',' .. p.z end
local edited = {}
for _, e in ipairs(job.edits) do edited[key({x = e.ws[1], y = e.ws[2], z = e.ws[3]})] = e end
local function region_hash(box)
	local parts, n = {}, 0
	for z = box.min.z, box.max.z do for y = box.min.y, box.max.y do for x = box.min.x, box.max.x do
		local p = {x = x, y = y, z = z}
		if not edited[key(p)] then
			local node = core.get_node(p); n = n + 1
			parts[n] = node.name .. ':' .. node.param2
		end
	end end end
	return core.sha1(table.concat(parts, ',')), n
end
core.register_on_mods_loaded(function() core.after(0, function()
	local low, high = {x = 31000, y = 31000, z = 31000}, {x = -31000, y = -31000, z = -31000}
	for _, b in ipairs(job.boxes) do
		for _, k in ipairs({'x', 'y', 'z'}) do low[k] = math.min(low[k], b.min[k]); high[k] = math.max(high[k], b.max[k]) end
	end
	core.emerge_area(low, high, function(_, action, remaining)
		assert(action ~= core.EMERGE_CANCELLED and action ~= core.EMERGE_ERRORED, 'Emerge failed')
		if remaining ~= 0 then return end
		core.after(0, function()
			report.hashes = {}
			if mode == 'apply' then
				for i, b in ipairs(job.boxes) do local h0 = region_hash(b); report.hashes[i] = {before = h0} end
				for _, e in ipairs(job.edits) do
					local p = {x = e.ws[1], y = e.ws[2], z = e.ws[3]}
					local n = core.get_node(p)
					if n.name ~= e.before or n.param2 ~= e.before_p2 then fail('unexpected node before edit at ' .. key(p) .. ': ' .. n.name .. '/' .. n.param2) end
					local m = core.get_meta(p):to_table()
					if next(m.fields or {}) or next(m.inventory or {}) then fail('node to replace has metadata at ' .. key(p)) end
				end
				if #report.failures == 0 then
					for _, e in ipairs(job.edits) do
						local p = {x = e.ws[1], y = e.ws[2], z = e.ws[3]}
						core.swap_node(p, {name = e.name, param1 = 0, param2 = e.ws_p2})
						if e.meta then
							local meta = core.get_meta(p)
							for k, v in pairs(e.meta.fields or {}) do meta:set_string(k, v) end
						end
					end
				end
			end
			for i, b in ipairs(job.boxes) do
				local h, n = region_hash(b)
				report.hashes[i] = report.hashes[i] or {}
				report.hashes[i][mode == 'apply' and 'after' or 'reloaded'] = h; report.hashes[i].cells = n
			end
			for _, e in ipairs(job.edits) do
				local p = {x = e.ws[1], y = e.ws[2], z = e.ws[3]}
				local n = core.get_node(p)
				if n.name ~= e.name or n.param2 ~= e.ws_p2 then fail('edit not present at ' .. key(p) .. ': ' .. n.name .. '/' .. n.param2) end
				local meta = core.get_meta(p)
				for k, v in pairs((e.meta and e.meta.fields) or {}) do
					if meta:get_string(k) ~= v then fail('metadata ' .. k .. ' wrong at ' .. key(p)) end
				end
			end
			write_json(wp .. '/edit-' .. mode .. '.json', report)
			core.request_shutdown('edit ' .. mode .. ' done', false, 0)
		end)
	end)
end) end)
