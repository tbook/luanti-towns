-- No bare holes in walled towns (#572): a wall opening whose road cannot be
-- graded is closed with wall rather than left open, for Roman and medieval walls.
local eq = ...
local walls = dofile("src/medieval_walls.lua")

local G = 10
local function node_info(name)
	if name == "air" then return {walkable = false} end
	if name == "test:water" then return {liquid = true, walkable = false} end
	return {walkable = true}
end
local function never() return false end
local function vk(x, y, z) return x .. ":" .. y .. ":" .. z end

local R = {x1 = 1, z1 = 1, x2 = 20, z2 = 16}
local function plan_for(town_type)
	return {town_type = town_type, seed = 5, walled = true, boundary = {rects = {R}},
		streets = {{id = 1, kind = "principal", rect = {x1 = 8, z1 = 1, x2 = 13, z2 = 16}, name = "main"}}}
end
-- Land to the ground level, and water over the whole strip outside the town
-- (seabed well below the deepest ramp), so the outside road cannot be graded.
local function flooded(x, y, z)
	local outside = x < R.x1 - 1 or x > R.x2 + 1 or z < R.z1 - 1 or z > R.z2 + 1
	if not outside then return y <= G and "mcl_core:stone" or "air" end
	if y <= G - 4 then return "mcl_core:stone" end
	return y <= G - 1 and "test:water" or "air"
end

for _, town_type in ipairs({"medieval", "roman"}) do
	local wall = walls.plan(plan_for(town_type), true)
	eq(#wall.openings > 0, true, town_type .. ": the plan has road openings")
	-- Without closing, the failed crossing leaves a gap in the wall.
	local grid = {}
	local open_changes = walls.inspect_graded(wall, G, {get = flooded}, node_info, never)
	for _, c in ipairs(open_changes) do grid[vk(c.x, c.y, c.z)] = c.name end
	local style = walls.STYLES[wall.style or "medieval"]
	local failed_columns = {}
	for _, columns in ipairs(walls.bare_crossings(wall.openings)) do
		for _, o in ipairs(columns) do failed_columns[#failed_columns + 1] = o end
	end
	local function open_count(grid_)
		local open = 0
		for _, o in ipairs(failed_columns) do
			for distance = style.inner_offset - 1, style.inner_offset + style.thickness - 2 do
				local x, z = o.x + o.direction.x * distance, o.z + o.direction.z * distance
				if (grid_[vk(x, G + 1, z)] or "air") == "air" then open = open + 1 end
			end
		end
		return open
	end
	eq(open_count(grid) > 0, true, town_type .. ": an ungraded crossing is open without closing")

	local fresh = walls.plan(plan_for(town_type), true)
	local changes, _, failures, footprints, graded, piers = walls.inspect_graded(fresh, G, {get = flooded},
		node_info, never, true)
	local closed = {}
	for _, c in ipairs(changes) do closed[vk(c.x, c.y, c.z)] = c.name end
	eq(#failures > 0 and #graded == 0 and #piers == 0 and #footprints == 0, true,
		town_type .. ": nothing is graded or docked through a closed crossing")
	eq(open_count(closed), 0, town_type .. ": no open wall column at a closed crossing")

	-- The closing columns are the ordinary wall: the same nodes, heights, crenellation
	-- and foundation as the full ring (a plan with no street) builds in the same world.
	local ring = walls.plan({town_type = town_type, seed = 5, walled = true, boundary = {rects = {R}}, streets = {}}, true)
	local ring_changes = walls.inspect(ring, G, {get = flooded}, node_info, never)
	local function column(list, x, z)
		local out = {}
		for _, c in ipairs(list) do
			if c.x == x and c.z == z and not c.clearance then out[#out + 1] = c.y .. "=" .. c.name .. "/" .. (c.param2 or 0) end
		end
		table.sort(out)
		return table.concat(out, ",")
	end
	for _, o in ipairs(failed_columns) do
		for distance = style.inner_offset - 1, style.inner_offset + style.thickness - 2 do
			local x, z = o.x + o.direction.x * distance, o.z + o.direction.z * distance
			local expected = column(ring_changes, x, z)
			eq(expected ~= "", true, town_type .. ": the reference wall has a column at " .. x .. "," .. z)
			eq(column(changes, x, z), expected, town_type .. ": closed column " .. x .. "," .. z .. " matches the wall")
			local lowest, highest = math.huge, -math.huge
			for _, c in ipairs(changes) do
				if c.x == x and c.z == z and not c.clearance then
					lowest, highest = math.min(lowest, c.y), math.max(highest, c.y)
				end
			end
			eq(lowest <= G + 1 and highest >= G + 4, true, town_type .. ": closed column stands on the ground to full height")
			if town_type == "roman" then
				eq(lowest < G - 1, true, "roman: the closed column is founded down through the water")
			end
		end
	end
end
