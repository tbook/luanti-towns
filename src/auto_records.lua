-- Persistent records for accepted automatic-town sites (#399).
-- Pure registry with an injected key/value store and serializer. It does not
-- inspect terrain or start construction. Call begin immediately before the
-- first permitted write; failure to save must prevent that write.
-- Future orchestration calls record_for_site(descriptor, result), then begin
-- before any writer. The reservation uses descriptor.max_rect horizontally,
-- matching the temporary reservation and activation contract. Its vertical
-- bounds come from the inspected union read envelope.
--
-- Published settlement data (Roads integration, #458): a record may carry
-- `published` ({format, core, structures, exits, omitted}, see town_exits.lua)
-- and an informational `site_id` (the auto_sites id). published is accepted by
-- update only on the building -> complete transition and is saved in the same
-- write as the state change, so an interrupted, unsaved or failed town can
-- never advertise it. A complete record without published (written before
-- this field existed, or whose exit data was unavailable) is still an
-- accepted reservation but is "unsupported" as a Roads destination and is
-- never reconstructed. A malformed published value found at startup is
-- dropped, logged and flagged `published_invalid`; it never disables the
-- registry. The storage key stays towns.auto_records.v1 (published is
-- optional); an older Towns ignores the extra fields it does not know.

local M = {}

-- Pure sibling module; works under the engine and the plain-Lua tests.
local function sibling(name)
	local c = rawget(_G, "core")
	if c and c.get_modpath and c.get_current_modname then
		return dofile(c.get_modpath(c.get_current_modname()) .. "/src/" .. name)
	end
	local source = debug.getinfo(1, "S").source:sub(2)
	local root = source:match("^(.*)/src/auto_records.lua$") or "."
	return dofile(root .. "/src/" .. name)
end
local exits = sibling("town_exits.lua")

local KEY = "towns.auto_records.v1"
local SEED_LIMIT = 2 ^ 30 - 1
local SEQ_LIMIT = 2 ^ 31 - 1
local Registry = {}
Registry.__index = Registry

local function integer(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v == math.floor(v)
end

local function finite_number(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function valid_point(p, three)
	if type(p) ~= "table" or not integer(p.x) or not integer(p.z) then return false end
	return not three or integer(p.y)
end

local function valid_cell(c)
	return type(c) == "table" and integer(c.x) and integer(c.z)
end

local function cell_key(c)
	return c.x .. ":" .. c.z
end

local function overlaps(a, b)
	return a.min.x <= b.max.x and b.min.x <= a.max.x
		and a.min.z <= b.max.z and b.min.z <= a.max.z
end

local function copy(r)
	local out = {cell = {x = r.cell.x, z = r.cell.z}, version = r.version, seed = r.seed,
		town_type = r.town_type, center = {x = r.center.x, y = r.center.y, z = r.center.z},
		envelope = {min = {x = r.envelope.min.x, y = r.envelope.min.y, z = r.envelope.min.z},
			max = {x = r.envelope.max.x, y = r.envelope.max.y, z = r.envelope.max.z}}, state = r.state}
	if type(r.site_id) == "string" then out.site_id = r.site_id end
	if r.published ~= nil then out.published = exits.copy_published(r.published) end
	if r.published_invalid then out.published_invalid = true end
	if r.completion_seq ~= nil then out.completion_seq = r.completion_seq end
	return out
end

local function valid_record(r)
	if type(r) ~= "table" or not valid_cell(r.cell) or not integer(r.version) or r.version < 1
		or not integer(r.seed) or r.seed < 1 or r.seed > SEED_LIMIT
		or (r.town_type ~= "medieval" and r.town_type ~= "roman")
		or not valid_point(r.center, true) or type(r.envelope) ~= "table"
		or not valid_point(r.envelope.min, true) or not valid_point(r.envelope.max, true)
		or r.envelope.min.x > r.envelope.max.x or r.envelope.min.y > r.envelope.max.y
		or r.envelope.min.z > r.envelope.max.z
		or r.center.x < r.envelope.min.x or r.center.x > r.envelope.max.x
		or r.center.y < r.envelope.min.y or r.center.y > r.envelope.max.y
		or r.center.z < r.envelope.min.z or r.center.z > r.envelope.max.z
		or (r.state ~= "building" and r.state ~= "complete" and r.state ~= "interrupted")
		or (r.site_id ~= nil and type(r.site_id) ~= "string") then return false end
	return true
end

-- Convert the accepted loader handoff to the persistent reservation shape.
-- Reject a plan outside the maximum rather than silently shrinking protection.
function M.record_for_site(site, result)
	if type(site) ~= "table" or type(result) ~= "table" or not valid_point(site.center, false)
		or not valid_point(result.center, false) or result.center.x ~= site.center.x
		or result.center.z ~= site.center.z or not integer(result.ground_y)
		or type(site.max_rect) ~= "table" or type(result.read_envelope) ~= "table" then
		return nil, "invalid site or inspection", "invalid_record"
	end
	local m, read = site.max_rect, result.read_envelope
	if not integer(m.x1) or not integer(m.z1) or not integer(m.x2) or not integer(m.z2)
		or m.x1 > m.x2 or m.z1 > m.z2 or not valid_point(read.min, true)
		or not valid_point(read.max, true) or read.min.x > read.max.x
		or read.min.y > read.max.y or read.min.z > read.max.z
		or read.min.x < m.x1 or read.max.x > m.x2
		or read.min.z < m.z1 or read.max.z > m.z2 then
		return nil, "inspection exceeds or has invalid reservation bounds", "invalid_record"
	end
	local r = {cell = site.cell, version = site.version, seed = site.seed, town_type = site.town_type,
		center = {x = site.center.x, y = result.ground_y, z = site.center.z},
		envelope = {min = {x = m.x1, y = read.min.y, z = m.z1},
			max = {x = m.x2, y = read.max.y, z = m.z2}}, state = "building",
		site_id = type(site.id) == "string" and site.id or nil}
	if not valid_record(r) then return nil, "invalid automatic town record", "invalid_record" end
	return copy(r)
end

local function valid_records(records)
	if type(records) ~= "table" then return false end
	local seen = {}
	for k, r in pairs(records) do
		if type(k) ~= "string" or not valid_record(r) or k ~= cell_key(r.cell) then return false end
		if r.completion_seq ~= nil then
			local seq = r.completion_seq
			if not integer(seq) or seq < 1 or seq > SEQ_LIMIT or r.state ~= "complete" or seen[seq] then return false end
			seen[seq] = true
		end
	end
	return true
end

local function persist(self, records)
	local ok, encoded = pcall(self.serialize, records)
	if not ok or type(encoded) ~= "string" or encoded == "" then
		return false, "could not serialize automatic town records: " .. tostring(encoded)
	end
	local saved, err = pcall(self.store.set, KEY, encoded)
	if not saved or err == false then return false, "could not save automatic town records: " .. tostring(err) end
	return true
end

function M.new(opts)
	if type(opts) ~= "table" or type(opts.store) ~= "table" or type(opts.store.get) ~= "function"
		or type(opts.store.set) ~= "function" or type(opts.serialize) ~= "function"
		or type(opts.deserialize) ~= "function" then
		return nil, "store, serialize and deserialize functions are required", "invalid_options"
	end
	local self = setmetatable({store = opts.store, serialize = opts.serialize,
		deserialize = opts.deserialize, log = opts.log or function() end, records = {}, disabled = false}, Registry)
	local ok, raw = pcall(opts.store.get, KEY)
	if not ok then
		self.disabled = "could not read automatic town records: " .. tostring(raw)
	elseif raw ~= nil and raw ~= "" then
		local decoded, records = pcall(opts.deserialize, raw)
		if not decoded or not valid_records(records) then
			self.disabled = "malformed automatic town records; automatic processing disabled"
		else
			self.records = records
		end
	end
	if not self.disabled then
		local changed = false
		-- Published data is only valid on a complete record. Anything else is
		-- dropped (and flagged) rather than trusted or allowed to disable the registry.
		for k, r in pairs(self.records) do
			if r.published ~= nil then
				local ok, why = r.state == "complete", "published data on a record that is not complete"
				if ok then ok, why = exits.valid_published(r.published) end
				if not ok then
					r.published, r.published_invalid, changed = nil, true, true
					pcall(self.log, "error", "towns: dropped malformed published data for automatic town "
						.. k .. ": " .. tostring(why))
				end
			end
		end
		for _, r in pairs(self.records) do
			if r.state == "building" then r.state, changed = "interrupted", true end
		end
		if changed then
			local saved, why = persist(self, self.records)
			if not saved then self.disabled = why end
		end
	end
	if self.disabled then pcall(self.log, "error", "towns: " .. self.disabled) end
	return self
end

function Registry:is_enabled()
	return not self.disabled, self.disabled
end

-- Derived from immutable records; no separate counter can get out of sync.
function Registry:completion_head()
	if self.disabled then return nil, self.disabled, "disabled" end
	local head = 0
	for _, r in pairs(self.records) do
		if r.completion_seq and r.completion_seq > head then head = r.completion_seq end
	end
	return head
end

function Registry:lookup(cell)
	if self.disabled then return nil, self.disabled, "disabled" end
	if not valid_cell(cell) then return nil, "cell must have integer x and z", "invalid_cell" end
	local r = self.records[cell_key(cell)]
	return r and copy(r) or nil
end

function Registry:all()
	local out = {}
	for _, r in pairs(self.records) do out[#out + 1] = copy(r) end
	table.sort(out, function(a, b)
		if a.cell.z ~= b.cell.z then return a.cell.z < b.cell.z end
		if a.cell.x ~= b.cell.x then return a.cell.x < b.cell.x end
		return a.version < b.version
	end)
	return out
end

function Registry:begin(record)
	if self.disabled then return false, self.disabled, "disabled" end
	if type(record) ~= "table" or not valid_record(record) then
		return false, "invalid automatic town record", "invalid_record"
	end
	-- A new reservation never carries published data; it arrives with update.
	local plain = {}
	for k, v in pairs(record) do plain[k] = v end
	plain.published, plain.published_invalid, plain.completion_seq = nil, nil, nil
	local r = copy(plain)
	r.state = "building"
	if not valid_record(r) then return false, "invalid automatic town record", "invalid_record" end
	local k = cell_key(r.cell)
	if self.records[k] then return false, "cell already has an accepted town record", "already_accepted" end
	for _, existing in pairs(self.records) do
		if overlaps(existing.envelope, r.envelope) then
			return false, "envelope overlaps an already accepted town", "already_accepted"
		end
	end
	local updated = {}
	for old_key, old in pairs(self.records) do updated[old_key] = old end
	updated[k] = r
	local ok, why = persist(self, updated)
	if not ok then return false, why, "store_failed" end
	self.records = updated
	return true, copy(r)
end

-- update(cell, state, published): published (optional) is validated and stored
-- only with the building -> complete transition.
function Registry:update(cell, state, published)
	if self.disabled then return false, self.disabled, "disabled" end
	if not valid_cell(cell) then return false, "cell must have integer x and z", "invalid_cell" end
	if state ~= "complete" and state ~= "interrupted" then
		return false, "terminal state must be complete or interrupted", "invalid_state"
	end
	local k, old = cell_key(cell), self.records[cell_key(cell)]
	if not old then return false, "accepted town record not found", "not_found" end
	if published ~= nil then
		if state ~= "complete" then
			return false, "published data is only accepted with the complete state", "invalid_published"
		end
		if old.state ~= "building" then
			return false, "published data is only accepted on a building record", "terminal_state"
		end
		local valid, why = exits.valid_published(published)
		if not valid then return false, "invalid published data: " .. tostring(why), "invalid_published" end
	end
	if old.state == state then return true, copy(old) end
	if old.state ~= "building" then return false, "terminal town record cannot change state", "terminal_state" end
	local updated = {}
	for old_key, r in pairs(self.records) do updated[old_key] = r end
	local next_record = copy(old)
	next_record.state = state
	if published ~= nil then
		local head = self:completion_head()
		if head >= SEQ_LIMIT then return false, "completion sequence exhausted", "sequence_exhausted" end
		next_record.published = exits.copy_published(published)
		next_record.completion_seq = head + 1
	end
	updated[k] = next_record
	local ok, why = persist(self, updated)
	if not ok then return false, why, "store_failed" end
	self.records = updated
	return true, copy(next_record)
end

function Registry:nearest(pos)
	if self.disabled then return nil, self.disabled, "disabled" end
	if type(pos) ~= "table" or not finite_number(pos.x) or not finite_number(pos.y) or not finite_number(pos.z) then
		return nil, "position must have finite x, y and z", "invalid_position"
	end
	local best, best_d
	for _, r in pairs(self.records) do
		local dx, dz = pos.x - r.center.x, pos.z - r.center.z
		local d = dx * dx + dz * dz
		if not best or d < best_d or (d == best_d and (r.cell.z < best.cell.z
			or (r.cell.z == best.cell.z and r.cell.x < best.cell.x))) then best, best_d = r, d end
	end
	return best and copy(best) or nil, best_d and math.sqrt(best_d) or nil
end

function M.core_store(storage)
	return {get = function(key) local value = storage:get_string(key); return value ~= "" and value or nil end,
		set = function(key, value) storage:set_string(key, value) end}
end

function M.core_serializers(c)
	return function(value) return c.serialize(value) end,
		function(value) return c.deserialize(value, true) end
end

return M
