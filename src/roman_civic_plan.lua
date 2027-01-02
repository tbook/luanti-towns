-- Roman civic layout (issue #148), authored as data. Tune the town here; the
-- planner (src/roman_planner.lua) derives every rectangle, rotated box and
-- entrance from this file and the catalog's template sizes.
--
-- Frame: the planner centre is the middle of the forum. Each arm is a straight
-- street leaving one forum edge, running outward until the near face of its
-- terminal arch (or terminal landmark). Positions along an arm are measured outward in nodes ("at"),
-- starting at 0 on the first street node beside the forum, so retuning a
-- street length or the forum size never requires editing other coordinates.
--
-- Rotations are geometry.lua rotations. A rotation must turn the template's
-- entrance toward the street (toward the forum for an arch, or for a landmark
-- with faces = "forum"); the planner rejects the layout otherwise. Compass
-- sides: "+x" east, "-x" west, "+z" north, "-z" south.
return {
	-- Even, so a two-node arch opening can sit exactly mid-street.
	street_width = 6,
	street_material = "mcl_core:cobble",
	forum_material = "mcl_core:cobble",
	-- Even edge length; the forum is centred on the planner centre.
	forum_size = 30,
	-- Margin of a terminal landmark's compound (its box grown by this on the
	-- three sides away from the forum).
	margin = 4,
	-- Main city rectangle (issue #351), authored, offsets from the forum centre.
	-- The boundary is this plus each terminal compound; no other site, street or
	-- block may leave it.
	main_rect = {x1 = -89, z1 = -87, x2 = 81, z2 = 79},

	-- Street profiles (issue #172), by name; an arm picks one with `profile`.
	-- A lane is `width` nodes across, centred on the street, paved with
	-- `material` (a bottom slab, so the lane sits half a node below the full
	-- blocks at the edges). width must be even, and at least one node of the
	-- street's width must remain on each side. Lanes run from the forum edge
	-- to the node before the arch or forecourt (see roman_planner.lua).
	profiles = {
		lane = {material = "mcl_stairs:slab_cobble", width = 4},
	},

	-- length: street nodes from the forum edge to the near face of the arch.
	-- arch_rotation: turns the arch opening toward the forum.
	-- profile: optional street profile from `profiles` (principal arms only).
	arms = {
		-- The north arm ends in a terminal landmark (issue #351) instead of an arch:
		-- a forecourt square `depth` nodes deep, then the landmark, both as wide as
		-- the landmark and centred on the street. Its rotation must turn the
		-- entrance toward the forum. The boundary gains a compound around it.
		north = {
			street = "cardo_north", length = 57, profile = "lane",
			terminal = {name = "temple_of_jupiter", id = "temple_of_jupiter", rotation = 0,
				forecourt = {name = "jupiter_forecourt", depth = 8}},
		},
		-- Keep the palace beyond the southern neighborhoods and cross streets.
		-- The cardo meets its portico directly, without a forecourt (#462).
		south = {street = "cardo_south", length = 72, profile = "lane",
			terminal = {name = "roman_palace", id = "roman_palace", rotation = 90}},
		east = {street = "decumanus_east", length = 58, arch = "arch_east", arch_rotation = 90, profile = "lane"},
		west = {street = "decumanus_west", length = 59, arch = "arch_west", arch_rotation = 270, profile = "lane"},
	},
	arch_id = "arch",

	-- Colonnade (issue #342) along one principal street, drawn by rule after
	-- the buildings (src/colonnade.lua). `at` as for landmarks. pillars: the
	-- kerb columns; arches: the two end arches; crossings: the ring-road
	-- mouths, whose outer posts stand at the first and last.
	colonnade = {
		arm = "north",
		pillars = {1, 4, 7, 10, 13, 16, 19, 23, 25, 28, 31, 34, 37, 40, 43, 46, 49, 51},
		arches = {1, 51},
		crossings = {19, 23},
		stone = "mcl_core:diorite_smooth",
		canopy = "mcl_stairs:slab_sprucewood",
		stair = "mcl_stairs:stair_diorite_smooth",
	},

	-- Ring street (issue #164): a loop behind the main streets, as secondary
	-- bands five nodes wide (issue #461), except west and south_outer, four wide
	-- (#522, #558), south_west, two wide, and the two four-wide bath streets.
	-- Position bands to meet the adjacent landmarks. Each band is the node range
	-- from..to outward from the forum edge (as arm positions) along the axis
	-- of its arm, and span = {lo, hi}, the compass extent across it (x for
	-- north and south bands, z for east and west). The north bands cross the
	-- cardo; the north and north_outer bands cross the east and west bands; the
	-- south and south_outer bands run across the east band. The west and
	-- west_outer bands cross the decumanus and reach the bath; south, south_west
	-- and east_outer meet their arms at T-junctions. south_west runs south of the
	-- bath, nine nodes from it; bath_west and bath_east join it to the bath's two
	-- south entrances (#558). Every band that reaches the boundary leaves it as a
	-- road exit (src/town_roads.lua). Listed in street order.
	band_material = "mcl_core:gravel",
	bands = {
		-- #490: continue west beside the hippodrome to the site boundary.
		{name = "north", arm = "north", from = 19, to = 23, span = {-89, 81}},
		{name = "north_outer", arm = "north", from = 51, to = 55, span = {-89, 81}},
		{name = "south", arm = "south", from = 27, to = 31, span = {3, 81}},
		{name = "south_outer", arm = "south", from = 59, to = 62, span = {3, 81}},
		-- #464: east reaches the south boundary; west reaches the north boundary.
		-- These bypass the terminal landmarks using the existing secondary streets.
		{name = "east", arm = "east", from = 23, to = 27, span = {-87, 70}},
		-- #470: both western bands cross the decumanus and end at the bath.
		{name = "west", arm = "west", from = 23, to = 26, span = {-23, 79}},
		-- Issue #353: west_outer ends at the hippodrome’s south side;
		-- south_west meets the southern cardo beside the bath; east_outer links domus_3.
		{name = "west_outer", arm = "west", from = 52, to = 56, span = {-23, 40}},
		{name = "south_west", arm = "south", from = 61, to = 62, span = {-89, -4}},
		-- Extend one node south to keep the junction with the narrowed south band.
		{name = "east_outer", arm = "east", from = 52, to = 56, span = {-42, -4}},
		-- Short streets from the bath's two south entrances to south_west: the
		-- west one lines up with west_outer, the east one with west.
		{name = "bath_west", arm = "west", from = 52, to = 55, span = {-76, -68}},
		{name = "bath_east", arm = "west", from = 24, to = 27, span = {-76, -68}},
	},

	-- arm/side: street arm and which side of it the building stands on.
	-- at: nodes from the forum edge to the building's nearest edge; the
	-- building is flush against the street so its entrance approach is paved.
	landmarks = {
		-- Temples face the forum: rotation 270 turns the door to -z, and at = 0
		-- puts the approach on the forum's north edge.
		{name = "temple_east", id = "temple", arm = "north", side = "+x", at = 0, rotation = 270, faces = "forum"},
		{name = "temple_west", id = "temple", arm = "north", side = "-x", at = 0, rotation = 270, faces = "forum"},
		-- Temple of Vesta (issue #352) on the south edge, east of the cardo: its
		-- cella-facing side (rotation 180) opens north onto the forum.
		{name = "temple_of_vesta", id = "temple_of_vesta", arm = "south", side = "+x", at = 0, rotation = 180, faces = "forum"},
		-- Outside the ring, east arm, north side: the north-east outer corner.
		{name = "amphitheater", id = "amphitheater", arm = "east", side = "+z", at = 28, rotation = 0},
		-- Insulae stand flush against the inner north and south bands, on their
		-- outer side (ring + side); `at` is the low edge along the band.
		{name = "insula_north_east", id = "insula", ring = "north", side = "outer", at = 3, rotation = 0},
		{name = "insula_north_west", id = "insula", ring = "north", side = "outer", at = -38, rotation = 0},
		{name = "insula_south", id = "insula", ring = "south", side = "outer", at = 3, rotation = 180},
		-- The basilica stands inside the ring; the others stand outside it.
		{name = "domus_1", id = "domus", ring = "east", side = "outer", at = 39, rotation = 0},
		-- Rotation 0 keeps its front door (+Z) facing the decumanus. The basilica and its
		-- attached curia fill the forum-edge frontage from the forum edge to ring_east.
		{name = "basilica", id = "basilica", arm = "east", side = "-z", at = 0, rotation = 0},
		{name = "domus_3", id = "domus", arm = "east", side = "-z", at = 29, rotation = 90},
		{name = "domus_4", id = "small_domus", arm = "west", side = "+z", at = 28, rotation = 0},
		-- Public latrine (#218) at the far end of the east arm's north frontage,
		-- beyond block east_forum_north (which keeps the forum-edge run). Rotation
		-- 270 turns its -X opening toward -z, the decumanus; the approach is paved.
		{name = "vespasianum_east", id = "vespasianum", arm = "east", side = "+z", at = 15, rotation = 270},
		-- #470: meet the forum, freeing the western roads to reach the bath. Rotation 0
		-- keeps the owner's theatre front (+Z, the door) facing the decumanus (#600).
		{name = "theatre", id = "theatre", arm = "west", side = "-z", at = 0, rotation = 0},
		-- Align the bath entrance with the south ring across the cardo (#469).
		{name = "bath", id = "bath", arm = "south", side = "-x", at = 8, rotation = 180},
		-- Hippodrome (issue #353) in the north-west interior; its long-side portico
		-- (rotation 180) opens +z onto ring_north_outer. Its entrance lines up with the
		-- west_outer road (#495), and its south edge meets that road.
		{name = "hippodrome", id = "hippodrome", ring = "north_outer", side = "inner", at = -88, rotation = 180},
		-- Publican's office (#527) on the forum's south edge, west of the cardo and
		-- mirroring Vesta: it ends at the bath (bath at = 8), door toward the forum.
		{name = "publican_office", id = "roman_publican_office", arm = "south", side = "-x", at = 0, rotation = 180, faces = "forum"},
		-- Odeon (#527) on the forum's east edge, north of the decumanus; its door faces
		-- the decumanus. It replaces the former block east_forum_north.
		{name = "odeon", id = "roman_odeon", arm = "east", side = "+z", at = 0, rotation = 0},
		-- Flesh market on the forum's west edge, north of the decumanus. Its main
		-- door (+x, rotation 0 as in the workshop) opens onto the forum; it is flush
		-- with the forum, the decumanus and ring_west. It replaces the blocks
		-- west_forum_north and ring_west_inner_north.
		{name = "flesh_market", id = "roman_flesh_market", arm = "west", side = "+z", at = 0, rotation = 0, faces = "forum"},
	},

	-- Buildable blocks for ordinary buildings: explicit rectangles in the
	-- same arm terms as landmarks. from..to: nodes outward from the forum
	-- edge (both inclusive); side: which side of the arm. The block is flush
	-- against the street and as deep as the shared catalog row depth (the
	-- planner derives it), so retuning a catalog never needs edits here. One
	-- block per free stretch: a monument interrupts a row, so the stretches
	-- on either side of it are separate blocks. Stretches narrower than the
	-- smallest building are left open. A block that starts at 0 also borders
	-- the forum edge; its frontage faces the forum there.
	--
	-- A block with ring = a band name (see bands) instead of arm stands
	-- flush against that ring band: side "outer" (away from the forum) or
	-- "inner". from..to are compass coordinates along the band, relative to
	-- the forum centre (x for north and south bands, z for east and west).
	blocks = {
		{name = "south_east_inner", arm = "south", side = "+x", from = 11, to = 25},
		{name = "ring_north_inner_east", ring = "north", side = "inner", from = 15, to = 37},
		{name = "outer_north_east", ring = "north_outer", side = "outer", from = 10, to = 81},
		-- Leave the five-node west street corridor open to the north boundary (#464).
		{name = "outer_north_west", ring = "north_outer", side = "outer", from = -89, to = -45},
		{name = "outer_north_west_east", ring = "north_outer", side = "outer", from = -38, to = -11},
		{name = "ring_east_outer_south", ring = "east", side = "outer", from = -74, to = -48},
		-- Issue #354: ordinary blocks in the gaps and corners opened by #351..#353
		-- (docs/roman_expansion_layout.md sections 9 and 10).
		{name = "ring_south_inner_east", ring = "south", side = "inner", from = 12, to = 37},
		{name = "ring_north_inner_west", ring = "north", side = "inner", from = -38, to = -16},
		{name = "ring_east_inner_north", ring = "east", side = "inner", from = 13, to = 23},
		{name = "ring_south_outer_east", ring = "south", side = "outer", from = 53, to = 81},
		{name = "ring_south_outer_inner_east", ring = "south_outer", side = "inner", from = 53, to = 81},
		{name = "west_outer_west", ring = "west_outer", side = "outer", from = 6, to = 33},
		{name = "south_west_outer", ring = "south_west", side = "outer", from = -89, to = -7},
		-- Nine deep, between south_west and the bath, split round the bath's two
		-- entrance streets (x -71..-68 and -43..-40).
		{name = "south_west_inner_west", ring = "south_west", side = "inner", from = -89, to = -72},
		{name = "south_west_inner_middle", ring = "south_west", side = "inner", from = -67, to = -44},
		{name = "south_west_inner_east", ring = "south_west", side = "inner", from = -39, to = -4},
		{name = "east_amph_north", ring = "north", side = "inner", from = 73, to = 81},
		{name = "east_outer_east", ring = "east_outer", side = "outer", from = -41, to = -7},
		-- #470: develop both sides of west_outer and the west side of west.
		-- The two interior blocks also face the decumanus; leave the arch clear.
		-- East of west, the theatre (#600) now stands flush against the bath: no gap is left.
		{name = "west_bath_east", ring = "west", side = "outer", from = -23, to = -4},
		{name = "west_bath_middle", ring = "west_outer", side = "inner", from = -23, to = -4},
		{name = "west_bath_west", ring = "west_outer", side = "outer", from = -23, to = -7},
		-- One extra southern boundary node allows ordinary nine-deep blocks.
		-- Keep the palace frontage open; the smaller block starts east of it.
		{name = "southeast_edge", ring = "south_outer", side = "outer", from = 43, to = 81},
		{name = "palace_east_edge", ring = "south_outer", side = "outer", from = 6, to = 37},
		-- #522: ordinary buildings in the strip between the hippodrome and ring_west.
		{name = "hippodrome_east", ring = "west", side = "outer", from = 39, to = 65},
	},

	-- Walled variant (issue #546): about half of Roman towns are walled and omit
	-- the temple of Jupiter and the palace, so the boundary is just main_rect.
	-- roman_planner.walled_layout applies this section: `arms` replace whole arms
	-- (gate_end = the street runs to the boundary, 6 wide, with no arch, terminal
	-- or exit stub, where the gate will go), `block_patches` override fields of
	-- the named blocks above, and `blocks` are appended. The east and west arms,
	-- the ring streets and every landmark are unchanged.
	walled_variant = {
		arms = {
			-- Street z 15..79 (main_rect z2 = 79).
			north = {street = "cardo_north", length = 65, profile = "lane", gate_end = true},
			-- Street z -16..-87 (main_rect z1 = -87).
			south = {street = "cardo_south", length = 72, profile = "lane", gate_end = true},
		},
		block_patches = {
			-- The cardo's end is flanked by ordinary blocks where the forecourt
			-- and palace were: these run flush to the street edge (x = 3 / x = -4).
			outer_north_east = {from = 3},
			outer_north_west_east = {to = -4},
			palace_east_edge = {from = 3},
			south_west_outer = {to = -4},
		},
		-- Wall features (issue #549), placed by src/roman_wall_features.lua from
		-- the catalog's `wall` metadata, so re-exporting an asset needs no edit
		-- here. Gates and posterns name the street whose boundary exit they close;
		-- the exit is already translated with the centre, so each opening is
		-- centred on that street. Corner towers always stand at the four corners.
		wall = {
			-- Target distance between towers along a side (also from a gate or a
			-- corner tower). Tune this one number; 30 to 40 reads well.
			tower_spacing = 36,
			corner = "roman_wall_corner",
			tower = "roman_wall_tower",
			-- Double gatehouses on the cardo; single gatehouses on the decumanus,
			-- beyond the triumphal arches.
			gates = {
				{asset = "roman_wall_gatehouse_double", street = "cardo_north"},
				{asset = "roman_wall_gatehouse_double", street = "cardo_south"},
				{asset = "roman_wall_gatehouse", street = "decumanus_east_exit"},
				{asset = "roman_wall_gatehouse", street = "decumanus_west_exit"},
			},
			-- Every ring street that reaches the boundary; ring_north and
			-- ring_north_outer leave on both sides, one postern per side.
			posterns = {
				{asset = "roman_wall_postern", street = "ring_north", side = "east"},
				{asset = "roman_wall_postern", street = "ring_north", side = "west"},
				{asset = "roman_wall_postern", street = "ring_west"},
				{asset = "roman_wall_postern", street = "ring_east"},
				{asset = "roman_wall_postern", street = "ring_north_outer", side = "east"},
				{asset = "roman_wall_postern", street = "ring_north_outer", side = "west"},
				{asset = "roman_wall_postern", street = "ring_south"},
				{asset = "roman_wall_postern", street = "ring_south_outer"},
				{asset = "roman_wall_postern", street = "ring_south_west"},
			},
		},
	},
}
