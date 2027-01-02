-- Hand-measured metadata for the Roman workshop captures.
-- Coordinates are file-local; see README.md for ground and approach evidence.
-- These are fixed landmarks, including domus; never random house candidates.
local entries = {
	arch = {
		size = {x = 12, y = 11, z = 8},
		entrance = {x = 5, y = 1, z = 0},
		entrance_kind = "opening", ground_offset = 0,
	},
	temple = {
		size = {x = 18, y = 11, z = 12},
		entrance = {x = 3, y = 2, z = 5, facing = "-X"},
		entrance_kind = "door", ground_offset = 0,
	},
	domus = {
		size = {x = 38, y = 11, z = 22},
		entrance = {x = 1, y = 2, z = 9, facing = "-X"},
		entrance_kind = "door", ground_offset = 1,
	},
	theatre = {
		size = {x = 23, y = 13, z = 20},
		entrance = {x = 10, y = 4, z = 16, facing = "+Z"},
		entrance_kind = "door", ground_offset = 2,
	},
	amphitheater = {
		size = {x = 29, y = 13, z = 29},
		entrance = {x = 15, y = 7, z = 0},
		entrance_kind = "opening", ground_offset = 6,
	},
	bath = {
		size = {x = 86, y = 23, z = 44},
		entrance = {x = 4, y = 9, z = 21, facing = "-X"},
		entrance_kind = "door", ground_offset = 7,
	},
	insula = {
		size = {x = 35, y = 20, z = 27},
		entrance = {x = 17, y = 3, z = 2},
		entrance_kind = "door", ground_offset = 2,
	},
	vespasianum = {
		size = {x = 10, y = 8, z = 8},
		entrance = {x = 1, y = 3, z = 3, facing = "-X"},
		entrance_kind = "opening", ground_offset = 2,
	},
	basilica = {
		size = {x = 23, y = 14, z = 28},
		entrance = {x = 14, y = 3, z = 23, facing = "+Z"},
		entrance_kind = "door", ground_offset = 2,
	},
	temple_of_jupiter = {
		size = {x = 20, y = 15, z = 27},
		entrance = {x = 9, y = 3, z = 8},
		entrance_kind = "door", ground_offset = 1,
	},
	temple_of_vesta = {
		size = {x = 12, y = 11, z = 11},
		entrance = {x = 6, y = 2, z = 3},
		entrance_kind = "opening", ground_offset = 0,
	},
	hippodrome = {
		size = {x = 37, y = 22, z = 25},
		entrance = {x = 18, y = 8, z = 3},
		entrance_kind = "opening", ground_offset = 7,
	},
}
for id, entry in pairs(entries) do
	entry.path = "schematics/imports/roman/" .. id .. ".mts"
	entry.data_path = "schematics/imports/roman/" .. id .. ".lua"
	entry.role = "landmark"
end
return entries
