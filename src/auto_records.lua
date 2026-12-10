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
-- `published` ({format, core, outline?, structures, exits, omitted}, see town_exits.lua)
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
--
-- Manual towns (/towns_generate, #480) share the registry: a record has a
-- `manual` number instead of a `cell`, and is referred to as {manual = n}
-- wherever a cell is accepted by lookup and update. They are stored under
-- their own key (towns.manual_records.v1), because an older Towns would treat
-- a record without a cell as malformed and disable the whole registry.
-- begin_manual replaces overlapping records that never completed.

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
local MANUAL_KEY = "towns.manual_records.v1"
-- Reservation of a manual town beyond its plan bounds: far enough for the
-- aqueduct (100 nodes), which reaches further than the outskirts.
M.MANUAL_MARGIN = 104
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

local function valid_manual(n)
	return integer(n) and n >= 1
end

-- A reference is an automatic cell {x, z} or {manual = n} (a manual record is one).
local function valid_ref(ref)
	if type(ref) ~= "table" then return false end
	if ref.manual ~= nil then return valid_manual(ref.manual) end
	return valid_cell(ref)
end

local function ref_key(ref)
	if ref.manual then return "manual:" .. ref.manual end
	return cell_key(ref)
end

local function record_key(r)
	return ref_key(r.manual and r or r.cell)
end

-- Automatic records by cell, then manual records by number.
local function record_before(a, b)
	if a.manual or b.manual then
		if a.manual and b.manual then return a.manual < b.manual end
		return b.manual ~= nil
	end
	if a.cell.z ~= b.cell.z then return a.cell.z < b.cell.z end
	if a.cell.x ~= b.cell.x then return a.cell.x < b.cell.x end
	return a.version < b.version
end

local function overlaps(a, b)
	return a.min.x <= b.max.x and b.min.x <= a.max.x
		and a.min.z <= b.max.z and b.min.z <= a.max.z
end

local function copy(r)
	local out = {version = r.version, seed = r.seed, manual = r.manual,
		town_type = r.town_type, center = {x = r.center.x, y = r.center.y, z = r.center.z},
		envelope = {min = {x = r.envelope.min.x, y = r.envelope.min.y, z = r.envelope.min.z},
			max = {x = r.envelope.max.x, y = r.envelope.max.y, z = r.envelope.max.z}}, state = r.state}
	if r.cell then out.cell = {x = r.cell.x, z = r.cell.z} end
	if type(r.site_id) == "string" then out.site_id = r.site_id end
	if r.published ~= nil then out.published = exits.copy_published(r.published) end
	if r.published_invalid then out.published_invalid = true end
	if r.completion_seq ~= nil then out.completion_seq = r.completion_seq end
	return out
end

local function valid_record(r)
	if type(r) ~= "table" then return false end
	if r.manual ~= nil then
		if r.cell ~= nil or not valid_manual(r.manual) then return false end
	elseif not valid_cell(r.cell) then
		return false
	end
	-- A player may choose any seed; automatic sites use positive ones.
	local min_seed = r.manual and -SEED_LIMIT or 1
	if not integer(r.version) or r.version < 1
		or not integer(r.seed) or r.seed < min_seed or r.seed > SEED_LIMIT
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

-- Reservation of a manual town, from its accepted site search result.
-- begin_manual assigns the real `manual` number.
function M.record_for_manual(result)
	if type(result) ~= "table" or type(result.plan) ~= "table" or type(result.plan.bounds) ~= "table"
		or not valid_point(result.center, false) or not integer(result.ground_y)
		or type(result.build_volume) ~= "table" or not valid_point(result.build_volume.min, true)
		or not valid_point(result.build_volume.max, true) then
		return nil, "invalid site", "invalid_record"
	end
	local b, v, g, m = result.plan.bounds, result.build_volume, result.ground_y, M.MANUAL_MARGIN
	if not integer(b.x1) or not integer(b.z1) or not integer(b.x2) or not integer(b.z2) then
		return nil, "invalid plan bounds", "invalid_record"
	end
	-- Vertically: the outskirts are built within 48 nodes of the town's ground.
	local r = {manual = 1, version = 1, seed = result.plan.seed, town_type = result.plan.town_type,
		center = {x = result.center.x, y = g, z = result.center.z},
		envelope = {min = {x = b.x1 - m, y = math.min(v.min.y, g - 64), z = b.z1 - m},
			max = {x = b.x2 + m, y = math.max(v.max.y, g + 80), z = b.z2 + m}}, state = "building"}
	if not valid_record(r) then return nil, "invalid manual town record", "invalid_record" end
	return copy(r)
end

local function valid_records(records, manual)
	if type(records) ~= "table" then return false end
	local seen = {}
	for k, r in pairs(records) do
		if type(k) ~= "string" or not valid_record(r) or (r.manual ~= nil) ~= manual
			or k ~= record_key(r) then return false end
		if r.completion_seq ~= nil then
			local seq = r.completion_seq
			if not integer(seq) or seq < 1 or seq > SEQ_LIMIT or r.state ~= "complete" or seen[seq] then return false end
			seen[seq] = true
		end
	end
	return true
end

local function persist(self, records)
	local automatic, manual = {}, {}
	for k, r in pairs(records) do
		if r.manual then manual[k] = r else automatic[k] = r end
	end
	-- Manual first: if the second save fails, a new manual reservation is kept
	-- rather than losing the records it replaces. A manual record is never
	-- removed without a newer one, so an empty set needs no write.
	local writes = {{KEY, automatic}}
	if next(manual) then table.insert(writes, 1, {MANUAL_KEY, manual}) end
	for _, w in ipairs(writes) do
		local ok, encoded = pcall(self.serialize, w[2])
		if not ok or type(encoded) ~= "string" or encoded == "" then
			return false, "could not serialize town records: " .. tostring(encoded)
		end
		w[2] = encoded
	end
	for _, w in ipairs(writes) do
		local saved, err = pcall(self.store.set, w[1], w[2])
		if not saved or err == false then return false, "could not save town records: " .. tostring(err) end
	end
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
	local function load(key, manual)
		local ok, raw = pcall(opts.store.get, key)
		if not ok then
			self.disabled = "could not read town records: " .. tostring(raw)
		elseif raw ~= nil and raw ~= "" then
			local decoded, records = pcall(opts.deserialize, raw)
			if not decoded or not valid_records(records, manual) then
				self.disabled = "malformed " .. (manual and "manual" or "automatic")
					.. " town records; automatic processing disabled"
			else
				for k, r in pairs(records) do self.records[k] = r end
			end
		end
	end
	load(KEY, false)
	if not self.disabled then load(MANUAL_KEY, true) end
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
					pcall(self.log, "error", "towns: dropped malformed published data for town "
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
	if not valid_ref(cell) then return nil, "cell must have integer x and z", "invalid_cell" end
	local r = self.records[ref_key(cell)]
	return r and copy(r) or nil
end

function Registry:all()
	local out = {}
	for _, r in pairs(self.records) do out[#out + 1] = copy(r) end
	table.sort(out, record_before)
	return out
end

function Registry:begin(record)
	if self.disabled then return false, self.disabled, "disabled" end
	if type(record) ~= "table" or not valid_record(record) or record.manual then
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

-- Reserve a manual town immediately before its first write. A completed town
-- in the way refuses it ("overlaps_complete"). Overlapping records that never
-- completed are replaced in the same save; the caller holds the generation
-- lock, so none of them is still being built.
function Registry:begin_manual(record)
	if self.disabled then return false, self.disabled, "disabled" end
	if type(record) ~= "table" or not valid_record(record) or not record.manual then
		return false, "invalid manual town record", "invalid_record"
	end
	local r = copy(record)
	r.state, r.published, r.published_invalid, r.completion_seq = "building", nil, nil, nil
	local updated, replaced, blocking, last = {}, {}, nil, 0
	for k, old in pairs(self.records) do
		-- Numbers are never reused: a record is only removed here, by a newer one.
		if old.manual and old.manual > last then last = old.manual end
		if not overlaps(old.envelope, r.envelope) then
			updated[k] = old
		elseif old.state ~= "complete" then
			replaced[#replaced + 1] = k
		elseif not blocking or record_before(old, blocking) then
			blocking = old
		end
	end
	if blocking then
		return false, ("this site overlaps the completed town centred at (%d, %d); move further away and try again")
			:format(blocking.center.x, blocking.center.z), "overlaps_complete"
	end
	r.manual = last + 1
	updated[record_key(r)] = r
	local ok, why = persist(self, updated)
	if not ok then return false, why, "store_failed" end
	self.records = updated
	table.sort(replaced)
	for _, k in ipairs(replaced) do
		pcall(self.log, "action", "towns: manual town " .. r.manual .. " replaces unfinished town record " .. k)
	end
	return true, copy(r)
end

-- update(cell, state, published): published (optional) is validated and stored
-- only with the building -> complete transition.
function Registry:update(cell, state, published)
	if self.disabled then return false, self.disabled, "disabled" end
	if not valid_ref(cell) then return false, "cell must have integer x and z", "invalid_cell" end
	if state ~= "complete" and state ~= "interrupted" then
		return false, "terminal state must be complete or interrupted", "invalid_state"
	end
	local k = ref_key(cell)
	local old = self.records[k]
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
		if not best or d < best_d or (d == best_d and record_before(r, best)) then best, best_d = r, d end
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
