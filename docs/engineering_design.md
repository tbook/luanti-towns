# Towns engineering design

Status: working plan for implementation epics. Based on the [design brief](design_brief.md)
and the locally installed VoxeLibre 0.92.3 and Living Villages code as of October 2026.
Phase 3 and later describe agreed implementation targets, not completed features.

## Goal and approach

Build one medieval town that is enjoyable to discover, recognize from a distance,
and explore on foot. Its cathedral or other large landmark, market square, streets,
and tight building frontage matter more than a historically exact layout or a fixed
population count. Later town styles are possible, but this plan does not build a
general town-style framework up front.

The first useful result is a town generated on demand in a test world. Natural
generation follows after the layout and construction are reliable. Each phase
below should end with something that can be judged in game, not just a set of
internal APIs.

## What the current code tells us

| Existing code | Consequence for Towns |
| --- | --- |
| `mcl_villages/init.lua` chooses candidate mapchunks with `blockseed % 77 == 17`, then calls `settlements.create_site_plan`, `terraform`, `paths`, and `place_schematics`. `build_a_settlement` is local to that file. | Towns should have its own planner and builder. Replacing the village planner would entangle two very different layouts; the existing call chain is not a public entry point for a second settlement type. |
| `mcl_villages/buildings.lua` places 10–25 buildings in widening rings. Its schematic list and terrain functions are global `settlements` state. | We can learn from its node handling, but dense blocks, streets, and landmarks need a different plan. Avoid adding Towns buildings to `settlements.schematic_table`. |
| `mcl_mapgen_core/api.lua` provides `register_generator(id, voxel_fn, node_fn, priority)`. `mcl_villages` uses a node generator and later `emerge_area` through a marker/LBM flow. | Large builds extend beyond one mapchunk, requiring explicit loading and duplicate prevention. The [#355 proposal](automatic_towns_design.md) triggers seed-derived sites at first envelope contact and suppresses overlapping village plans through a guarded planner wrapper. |
| `mcl_structures/api.lua` offers `place_schematic`, which calls `emerge_area` and then places one schematic asynchronously. The engine also provides `minetest.place_schematic`. | Use the helper where convenient for early prototypes. For a full town, emerge the whole area once and place components in a controlled sequence; measure before optimizing further. |
| `mcl_villages/buildings.lua` privately initializes certain placed nodes and spawns villagers at red beds after schematic placement. | Towns needs a small, explicit post-placement pass for the nodes it actually uses and for resident spawning. Copying that entire function would couple Towns to village internals. |
| Living Villages looks for a tavern jukebox within 48 nodes of a villager's bed (`tavern.lua`), and a recognizable well within 42 (`well.lua`). VoxeLibre sends villagers back if they wander over 50 nodes from their bed (`mobs_mc/villager.lua`). | Put services within neighborhood walking distance; do not expect every resident to cross the entire town for dinner or water. Test actual walking routes, doors, and crowding. |
| Living Villages' `site_planner.lua`, `village_terrain.lua`, and `village_smoothing.lua` handle difficult village terrain and cross-chunk loading. | Reuse lessons and small helpers where licensing and interfaces permit, but start Towns on flatter ground and reject troublesome sites. A giant terrain system is not an early requirement. |
| The installed WorldEdit has `//mtschemcreate`, which writes `.mts` files to a world's `schems` directory. | Begin handmade building capture with WorldEdit and a documented copy/register workflow. Add an in-game capture command only if repeated authoring makes it worthwhile. |

These are observations about the installed versions, not promises about future
VoxeLibre APIs. Keep engine-facing calls together so an upstream change is easy
to isolate.

## Thin technical shape

This is the target architecture, and `/towns_generate` follows it today: it
plans a populated town from the catalog (medieval or Roman), builds its terrain,
paving and real schematics, initializes functional nodes and spawns
residents. There is one planning path (a catalog-derived landmark profile,
or the authored Roman layout) and one construction path
(`builder.build_town`); the early test command, the nominal landmark
footprints and the temporary landmark blockouts have been removed.

The planner takes a site description, a deterministic seed, and a catalog of
available buildings. It returns a plain Lua town plan without changing the
world. A plan needs only the data used by the current builder: center, build
bounds and ground level, reserved spaces, street segments, building placements
with rotation, and later walls/gates and fringe sites. Start with rectangles
and an occupancy map at node or small grid-cell resolution; use a street graph
only if real routing problems call for one.

The builder validates that the plan fits, prepares the ground, lays streets
and squares, places schematics, performs node setup, then adds residents. It
must know exactly which area to emerge before writing, and report failures
without claiming an incomplete town is finished. Its ordering should be
simple and visible in logs. Building placement must use actual rotated
footprints and clearance around doors, not the `hsize` radius used by
VoxeLibre villages.

The current building catalog records stable IDs, `.mts` paths, full dimensions
and entrance XYZ offsets. Phase 3 will add the role classifications, role
filtering and planner snapshots specified in [#28](https://github.com/tbook/luanti-towns/issues/28).
The canonical front is the -Z axis; rotate
at placement time. Each schematic box fully contains the building, including
eaves and any deliberately captured side clearance. Boxes may touch with zero
nodes between them but must never overlap, including their air. There is no
separate plot model in Phase 3. Schematics should carry normal VoxeLibre nodes,
beds, and workstations rather than special Towns nodes where possible.

Add `mod.conf` dependencies only as they become real: `mcl_structures` for
its placement helper, `mcl_mapgen_core` for natural generation, and the
VoxeLibre mob/bed mods when Towns spawns residents. By product decision,
Living Villages is a required dependency for populated Phase 3 towns
([#46](https://github.com/tbook/luanti-towns/issues/46)); `mod.conf` lists
`living_villages`, `mcl_core`, `mcl_chests` and `mcl_itemframes`. Keep bed-claim setup in one adapter:
the current village spawner sets a villager's `_bed` and the bed metadata's
`villager` ID, but that is implementation detail we must check in game.

Use a local seeded random generator and stable iteration order for planning.
The same site and seed should give the same plan. Record the seed and bounds
with a generated town so a bad layout can be reproduced. Do not promise that
a town already built in a saved world will be regenerated identically after
the catalog changes.

## Proposed phases

### 1. Building workshop and visible test site

Delivered. The privileged test command used to prove this phase (`/towns_test`)
was removed once `/towns_generate` placed real catalog buildings in towns;
the capture and catalog pipeline remains, and a single schematic is inspected
with WorldEdit or `export.py --validate`.

**Result:** a developer can place one handmade building and a small paved
square at a chosen location, then inspect its orientation and ground contact.

- Document WorldEdit capture, naming, orientation, origin, and where `.mts`
  files go in this repo. Add a few tiny reference schematics or an intentionally
  simple test structure.
- Add a minimal catalog and a privileged, hand-triggered test command (since
  removed). It reported the building ID, rotation, and exact bounds, and could
  overwrite its chosen site immediately: it was for the disposable Testlandia
  Creative world and required the `server` privilege.
- Prove rotated footprints, entrance location, schematic placement, and
  basic terrain clearing on flat ground.

**Exit check:** capture a new structure in Creative, register it with little
metadata, and see it placed correctly in game. This is the content pipeline
for every later phase.

### 2. First walkable town plan

**Result:** a privileged `/towns_generate [seed]` builds, in a disposable
Creative world, a first fully procedural, walkable medieval town near the
player. From above it reads as a planned settlement; on foot, its main
destinations connect naturally.

Agreed behavior (replaces the earlier "modest rectangle, dry-run preview"
sketch):

- **Boundary.** Superseded in #184 (stage 3 of the row-grid planner): the
  town is a cross of building rows crossed by one north-south principal
  street, see `src/medieval_planner.lua`. The outline is simple and
  orthogonal and follows from the rows; the seed varies block lengths and
  the market length (stage 4 of #184, the arrangement): the market
  quadrant (four corners of the principals' crossing), the castle side
  (west or east end of the east-west principal) and a rigid 0/90/180/270
  turn of the whole plan about its centre (`medieval_planner.turn`, which
  re-derives each landmark site with `authored_plan.landmark_site` and then
  derives the frontage), 32 arrangements in all, drawn first from the
  planner's seeded rng; nothing is searched or retried. The outline is only
  ever turned, never mirrored. `tests/medieval_arrangement.lua` states the
  door, approach, gate and hall rules orientation-free and
  `tests/medieval_variation_tests.lua` runs them over every arrangement.
  Bounds are 210x151 (151x210 turned a quarter) for every arrangement. Site search reach
  follows `plan.bounds` (the fixed `ENVELOPE` constant is gone). The
  stepped outline described in earlier versions of this section was removed.
- **Parvis (#105).** A 12-wide (`PARVIS_WIDTH`) by 8-deep
  (`PARVIS_FRONT_DEPTH`) rect on the entrance side, touching the compound box
  edge and centred on the catalog door's lateral coordinate (not the compound
  midpoint). For an even width the extra node falls on the lower-coordinate
  (-x / -z) side in world space for every rotation. It does not span the
  compound front.
- **Sites.** Reserve a cathedral (with its parvis) and a castle as landmark
  sites and a separate market square, sized from the catalog schematics. (The
  first version used temporary physical blockouts while the handmade
  structures were being built; they were replaced in phase 3 and removed.)
- **Streets and blocks.** Orthogonal principal and secondary streets connect
  the market, parvis and castle gate; leftover blocks are left empty with
  recorded buildable frontage. One or two coherent
  paving materials.
- **Site search.** Search outward from the command player for a site whose
  middle 95% of surface heights span at most 16 nodes, with no water and
  fully loaded terrain. Exclude up to 2.5% of columns from each height tail,
  rounded down; every column must be within 24 nodes of the median. Search
  within 320 nodes and inspect heights within 48 nodes above and below the
  player’s ground level. Actual surface extremes determine the build bounds.
  The search is read-only and asynchronous (it emerges what it inspects).
  Water (ticket #104): only liquid or ice at the top of a column counts as
  surface water; buried pockets and caves are ignored by the search and are
  made safe by the builder (below). The site SEARCH of `/towns_generate` keeps
  the strict rule (any surface water or ice rejects, wet mode off). The
  builder changes below are shared: `/towns_generate` output also differs
  whenever liquid is buried in the cut or beside the town above ground
  level (previously `inspection_failed` or ignored). Flow is treated as
  4-neighbour horizontal; paved columns keep headroom unsealed. `/towns_place_town` opts into
  `WET_DEFAULTS`: a column covered by at most `MAX_WATER_DEPTH` = 6 nodes of
  water or ice (bed found within that depth) is "wet" and is landfilled; wet
  columns may be at most `MAX_WET_FRACTION` = 25% of the footprint, deeper
  water rejects as `too_deep_water`, more wet columns as `too_wet`, lava as `lava`.
  Air under a water surface is a cave roof (ticket #605): the first air node is
  the bed, the cave below is left alone, and the fill starts just above it. For range and median a wet column counts at its water surface; the
  finished ground is the median raised to the highest water surface in the
  footprint or in the one-node ring around it, so no water ends up above the
  ground. Fill is measured from the bed and still limited by the 24 node
  cut/fill cap. The failure message and the success report list rejection
  counts per reason.
- **Liquids in the build volume.** The builder replaces every liquid or ice
  node that lies at or below a column's surface inside the owned rows (cut
  volume, support rows, landfilled wet columns); liquid above a dry column's
  surface is a stale inspection and fails the build with nothing written. A
  liquid outside the town beside an open cell above ground level is sealed:
  the natural solid terrain cell is kept, otherwise stone is written (inside
  the town columns only). Deep pockets below the support rows are left alone.
- **Flattening.** The accepted town interior is cut and filled to the median
  surface height of its columns, with the natural surface node kept at the
  new ground level. Smoothing the terrain at and beyond the town edge is
  deferred: a visible step at the boundary is expected.
- **Direct build.** The command builds immediately on an accepted site. There
  is no preview, dry run or confirmation (for disposable Creative worlds
  only). It reports and logs the
  seed, chosen centre, ground level, exact bounds, landmark and square
  coordinates and street, block and frontage counts. A rejected site or
  failed search changes nothing and says why; only a failed engine write can
  leave a partial site, and is reported as such with its bounds.
- **Reproducibility.** The pure plan depends on the seed alone (the centre
  only translates it), so the same seed at the same centre reproduces the
  plan. Seeds are integers in +/-(2^30 - 1); larger values are rejected, not
  folded. A missing seed is generated and printed.
- **Not in this phase.** Natural generation, ordinary buildings, residents,
  walls, edge smoothing and real landmark schematics.

Implementation: `src/planner.lua` (dispatcher), `src/medieval_planner.lua`
and `src/roman_planner.lua` (layouts), `src/authored_plan.lua` (the one
validator for both town types) (pure plan),
`src/site_search.lua` (read-only candidate search), `src/builder.lua` with
`src/town_layout.lua` (ground and paving layout), and
`src/generate.lua` plus `src/generate_command.lua` (the command; pure
argument, seed and report logic with an injected `core` layer).

**Exit check:** a player can walk from the edge through the market to the
landmark sites without dead ends or accidental walls. A view from above shows
a distinct center, streets, and blocks. A failed site explains why and
changes nothing. At least two seeds were checked in a disposable world.

### 3. First populated town

**Result:** the empty blocks become dense handmade street fronts, the existing
cathedral and castle replace the temporary landmark blockouts of phase 2, a
city hall stands beside the market square, and residents begin using the town with Living Villages enabled.

Agreed scope:

- **User-authored library.** The user builds the initial houses, shop-houses,
  workshops, taverns, wells and city hall in Creative. An agent captures and
  registers each supplied structure, checking its full bounds, foundation,
  entrance and rotations. Additional variants are separate content tasks;
  code work can proceed with synthetic fixtures while buildings are authored.
- **Existing landmarks and town scale.** Import the intended complete castle
  and current cathedral from TownsWorkshop. Their footprints are much larger
  than the Phase 2 reservations (the original nominal footprints, since
  removed). Derive reservations and site approaches from the
  current schematics, keeping the parvis and connected streets. Enlargement of the town is authorized. Engineering trials began at
  a 192-node envelope, later 208 (#89); since #184 there is no
  envelope and the town is the row-grid plan's own 210x151 extent, with principal
  streets 6 wide and secondary streets 4 wide; the row depth is the catalog's
  deepest ordinary building (`docs/layout_comparison.md` describes the older
  spacing metrics). Tune the size for usable
  residential frontage and acceptable planning cost; this is not a fixed
  product size. Keep the current terrain acceptance limits.
- **Placement unit.** Pack the full schematic boxes, not separate lots. Their
  fronts must face the street or square, with entrances accessible from the
  pavement. Boxes can be immediately adjacent. Side windows, eaves and
  setbacks are authored inside each box, not added by the planner. Never
  stretch, crop, mirror or overlap a building to fill a run.
- **Frontage and corners.** Use seeded, stable packing with shared occupancy
  across all faces of a block. Leave space that no supplied building fits.
  A run end whose next node is street or square pavement is a corner. Each
  corner gets a building flush against it (ticket #127): `end_lot = "+x"`
  buildings (open +X side) only on the corner that side faces, `end_lot =
  "any"` buildings on either corner. Corner uses are spread across entries by
  a per-town count. Where no end-lot building fits, the usual non-filler then
  filler choice applies. A corner no box fits stays open ground, and a town
  holds at most one library.
- **Simple services first.** Reserve taverns and wells before ordinary
  buildings. Begin with tunable targets of three of each, selecting subsequent
  fitting placements far from earlier services of the same type. Report
  shortages rather than forcing overlaps. Wells include a usable apron and
  must match Living Villages' recognition rules; taverns contain accessible
  jukeboxes. No hard per-bed service coverage guarantee or optimizer yet.
- **City hall.** Add one user-authored tower, including a larger base if
  supplied, beside the market square (#106): the complete rotated box lies
  outside the open market rectangle, touching one market edge, its facade
  within that edge and its real (possibly off-centre or recessed) door facing
  across it, so the door approach is a market pavement node. The market is
  sized independently of the hall (it must only be as long as the facade, so
  no ring of pavement is reserved round the hall) and stays one contiguous
  open square. The hall keeps a street width from the cathedral, parvis and
  castle, is an obstacle for streets, blocks and routes, and ordinary
  buildings, services and roads respect its footprint; the other three
  market sides stay open to streets and building frontage. Since #184 the
  hall stands on the market's far edge from the north-south principal,
  centred in the market band and facing back across the market, in every
  market quadrant (the market band is deepened if the facade needs it); the
  earlier candidate tiers are gone.
- **Residents.** Require Living Villages. Spawn one resident per valid,
  complete, accessible bed inside placed buildings, including tavern and
  landmark beds. Support the game's bed colors, count each pair once, and
  claim beds through a narrow VoxeLibre adapter. No population cap, assigned
  profession, workplace quota, bed/workplace balancing or automatic replacement
  of dead residents in this phase.
  Caveats: initialization records are keyed by bed position and never
  validated against the world, so re-placing or clearing a town on identical
  coordinates reports "already initialized" until the records are cleared
  (server stopped; `sqlite3 <world>/mod_storage.sqlite "delete from entries
  where modname='towns' and key like 'resident:%'"`; also remove existing
  villagers and bed claims, which are respected). Mod storage is flushed
  periodically, so a hard crash can lose a pending or done record: a lost
  pending is the safe case (the bed meta is the second guard), a lost done
  with unsaved bed meta can allow a duplicate. Living Villages' own births
  can fill skipped beds with children; that is not a Towns cap or
  replenishment.
- **Construction.** Preflight selected assets, node names, placement geometry
  and complete emerged bounds before terrain writes. Bounds include the true
  schematic heights. Prepare ground and pavement, place schematics, initialize
  only required functional nodes, then spawn/claim residents. Persistent
  initialization records and existing claims prevent duplicate spawning on
  repeat calls or reload. Log interrupted resident initialization for
  inspection rather than blindly retrying it. Any failure after writes is
  reported as partial construction, with bounds and the failing stage.
- **Command.** Retain the privileged direct-build `/towns_generate [seed]`
  flow for disposable Creative worlds, with no preview or confirmation.
  Report actual bounds, selected catalog IDs, building/service counts,
  bed/resident counts and unmet targets. A fixed seed, center and catalog
  profile reproduces the plan; changing the library may change packing.

**Exit check:** inspect two fixed seeds with the actual initial library.
Street fronts are mostly continuous, doors are
accessible, city hall stands beside an open, walkable market, and the real landmarks fit
without damaging routes. Observe one full day/night cycle: residents can
sleep and use nearby services when their behavior triggers. Verify no duplicate
initial residents after reload, and record construction cost and the largest
navigation defects. Fix essential access/use failures; optimized service
coverage, employment balance and decorated interiors are not exit requirements.

Implementation is tracked in [Phase 3 epic #27](https://github.com/tbook/luanti-towns/issues/27).
Its 24 child tickets specify dependencies, narrow changes and acceptance checks.
Content variants should each use a separate capture ticket/PR. The work is split
into catalog/capture conventions; individual building imports; landmark and
city hall reservations; single-frontage packing; services; shared occupancy;
preflight/emergence; physical placement;
node setup; bed enumeration; resident spawning; command reporting; and in-game
validation. Pure geometry tickets can use synthetic fixtures while waiting
for user-authored buildings.

### 3b. Observe and tune the populated town

**Result:** improve the first populated town using evidence from the actual
buildings, leftover spaces and resident behavior. This is a bounded observation
and tuning pass, separate from Phase 4's natural generation and world safety.

- **Block interiors:** inspect their real shapes and access, then agree simple
  yards, gardens or other treatments with the user. The placeholder ticket is
  for design first, followed by small implementation tickets; do not build a
  general decoration or lot framework in advance.
- **Services:** assess tavern/well shortages, spacing, walking, visits and
  congestion. Tune the simple counts and placement rules. Discuss any new hard
  coverage guarantee or major service policy before implementation.
- **Beds and workplaces:** count available beds and usable workstations and
  observe employment/travel. Decide with the user whether to adjust authored
  content, building mix or placement. One workplace per bed is not an agreed
  requirement; one initial resident per valid bed remains the Phase 3 rule.
- Refine gaps, corners and building variety where the first streets reveal
  concrete problems. Additional content and any significant product changes
  get explicit, small follow-up tickets.

**Exit check:** record the observed issues and agreed changes, validate the
chosen improvements on the saved seeds, and resolve major access or resident-use
failures before natural generation. Perfect interiors, service optimization
and a fixed employment ratio are not prerequisites for Phase 4.

Deferred placeholders: [#51 — block interiors](https://github.com/tbook/luanti-towns/issues/51),
[#52 — service tuning](https://github.com/tbook/luanti-towns/issues/52), and
[#53 — bed/workplace assessment](https://github.com/tbook/luanti-towns/issues/53).
These call for observation and agreed design before follow-up implementation,
and are explicitly excluded from Phase 3 completion.

### 4. Natural generation and world safety

**Result:** new worlds occasionally generate towns without a command, in
places where they look intentional and do not damage nearby structures.

The [automatic towns design for #355](automatic_towns_design.md) proposes
seed-derived sites triggered when generation first touches their outer envelope.
The activation envelope includes village reach so reservations precede nearby
village planning.

- Inspect one position with the existing site search and an explicit reference.
  Reuse existing terrain rules; do not seek water or add new terrain profiles.
- Require first-generation coverage of the complete possible write envelope,
  including margins, walls, outside roads (#357), and outskirts. Reject old
  neighboring terrain; towns take precedence over pending village plans.
- Share the existing populated build pipeline and a single command/automatic
  build lock. Persist only accepted towns, including interrupted builds.
- Start with a frontier/freshness experiment. Survey acceptance rates, player
  terrain-loading delays, resource use, and construction pauses. Record fresh
  chunks from first contact at any height; activate inspection only at the
  surface. Enable automatic construction once freshness, containment, and
  village-coordination engine checks pass, then tune numerical targets in play.
  A rare pause of about five seconds is a starting tuning value; log completion
  time without special handling for players arriving after building starts.
- Use exploration-only discovery in v1, provisionally targeting a town encounter
  within 30 minutes on at least half of representative walking routes. Provide
  a developer lookup for testing.

**Exit check:** on fresh worlds, several known seeds produce towns in
different suitable sites, with no duplicate builds, obvious overlaps, or
extreme terrain scars. Generation cost is acceptable on the test machine.

**Roads integration (#458):** completed automatic towns publish verified road
exits, and a read-only `towns_api` exposes settlements, exclusions and writer
state to the optional Roads mod. See [Roads integration](roads_integration.md).

### 5. Defining silhouette and outskirts

**Result:** the town has a strong skyline and a believable transition to the
countryside.

- Tune the landmarks' setting: cathedral parvis, castle edge position, and
  views along important streets.
- Add a simple optional wall kit with straight sections, gatehouses where
  roads cross, and towers at selected corners or long runs. Skip a wall on a
  plan if the fit is poor; an unwalled town with good streets is preferable.
- Outside roads (issues #357, #386): `src/town_roads.lua` finds each town's
  road exits (`roads.exits(plan)`, the first column outside the boundary on
  every street that meets an edge) and grades them with a cobblestone ramp down
  to natural terrain. One width rule applies everywhere (#580): a street up
  to 4 wide keeps its width, and a wider one is narrowed to 4 (6 wide) or 3 (5
  wide), always centred, so an odd street gives an odd road and an even one an
  even road. In practice principal streets give 4, and side streets give 4, 3
  (the 5-wide Roman streets) or 2. A 4-wide side street
  whose road cannot be built or published across its full width falls back to
  its two centre columns, as the 2-wide road always was (`town_roads.grade`,
  with the same selection rule as the postern fallback below,
  `prefer_narrow`); a walled town closes the two flank openings with wall
  (`inspect_graded`). Principal and 5-wide streets have no fallback, because
  nothing narrower is both centred and accepted by Roads. A postern's stub is the exception (#494): 4 wide and
  centred on its 2-wide door, on all four sides of Roman and medieval walls
  (`outside_approach`). A Roman postern's stub is flagged `level_start` (#585), so its first block stays flat at ground level and the steps begin after it, clearing the door's lintel. When 4 columns do not fit, or only the door's own 2
  columns (`narrow_approach`) can be published to Roads, the stub and any dock
  fall back to the door's 2 columns; a postern is never lost for its stub. Walled towns grade bare
  openings (those without a gatehouse or postern) after the wall stage; towns
  without a wall (unwalled medieval, and Roman, whose eleven crossings are the
  two arch exit strips and every ring street that reaches an edge) grade all exits in a stage between city margins and the outskirts
  search. A crossing that cannot be graded (water, a building, a protected
  node, terrain not met within 16 columns) is reported and left alone: the
  street just ends at the boundary, with no flat stub. Unwalled graded ramps
  are added to the outskirts reservation footprints. A walled town never
  leaves a bare hole (#572): a gatehouse or postern is built even when its
  outside road fails (the outside approach only decides road, dock or
  nothing). On "water in approach" a dock (`roads.pier` in span mode, as wide
  as the passage columns, one dock centred on a double gatehouse) starts at the
  gate's outer face; otherwise the gate opens onto nothing. Neither is
  published as a Country Roads exit. A gate that cannot be placed at all
  leaves its bare opening: graded as a road when it can be, else closed with
  wall (`walls.close_openings`).
  A main exit (a principal street that is not a postern) facing wide water gets
  a stone pier instead (#595, `roads.stone_pier`): cobblestone steps down from
  the gate, then a stone brick deck with polished edges and a wider head,
  lantern bollards and no boat. If the water is too small, the steps are too
  long or anything is blocked, the wooden dock is built as before. Main exits
  reserve the larger `approach_bounds` region, which `auto_bounds` accounts for.
- Add a sparse fringe related to roads leaving the gates or town edge. Use a
  small set of rural structures and avoid spreading development everywhere.
- Tune building mix, block interiors, lighting, pacing,
  and visual variety by play-testing rather than adding a broad decoration
  framework.

**Exit check:** from a hill or Creative flight, the town is clearly different
from a large village; on foot, the gates, squares, streets, and landmarks
create a memorable route. The outskirts thin out naturally.

## Validation during the phases

Use small pure-Lua tests for planner geometry, rotation, overlap, and stable
seeds. Use fresh disposable worlds for construction and mapgen checks: those
behaviors depend on loaded mapblocks, structure order, and actual VoxeLibre
nodes. Save a few world seeds and screenshots as visual regressions. Keep a
short list of observed defects and tune the layout against them. In-game
walking and distant views are the final test of quality.

The main risks to watch are cross-mapchunk writes, partial builds after a
server stop, schematic doors or beds that are unusable after rotation,
villager pathfinding across a large town, and generation time. Address each
when its phase reaches it. Avoid a general-purpose zoning engine, economy,
complex lot model, river crossing, or theme framework until the first town
is fun to explore.

### Planner town types

`planner.plan(center, seed, opts)` and `planner.validate(plan)` remain the
shared entry points. Generated plans carry `town_type = "medieval"`; omitting
the field when validating an older plan leaves it to the same shared validator.
An authored Roman plan sets `town_type = "roman"` and supplies its bounds,
boundary rectangles, named sites, streets, blocks, and frontage. Roman
validation checks those authored fields and public pavement access to each
landmark approach without requiring medieval civic sites. Authored frontage
runs use the shared run schema from `planner.lua` (the one-node block edge row,
facing the street or square it borders). The Roman planner derives its blocks
from explicit rectangles in `roman_civic_plan.lua`, one catalog row depth
deep, and its runs from the pavement along their edges. The north arm ends in a terminal landmark (issue #351), Temple of
Jupiter behind a cobble forecourt, instead of an arch. The south arm ends at
the inhabited Roman palace (#462), directly connected to the cardo without a
forecourt. Its imported steps and 18 beds are preserved; ordinary building
selection excludes it. The Roman boundary is the
authored `main_rect` plus one compound rectangle around each terminal landmark
(the box grown by `margin` on the three sides away from the forum); `plan.bounds`
is their enclosing rectangle. Since #558 `main_rect` is x -89..81, z -87..79 (#596 moved the west edge from -91 to -89)
(trimmed of the cleared but unused ground around the town); every street that
reaches its edge leaves it as a road exit. A ring of eleven
secondary bands (issue #164; the outer north and south bands were added in
issue #202; west_outer, south_west and east_outer in issue #353) surrounds the forum: the north and north-outer bands cross the cardo
and the east and west bands, the east arm crosses the east band, the south and
south-outer bands run across the east band. The west and west_outer bands cross
the western decumanus and end against the bath’s north edge (#470); south,
south_west and east_outer meet their arms at T-junctions; two short four-wide
streets (bath_west and bath_east, #558) join south_west to the bath's two
south entrances. The theatre (#600, the owner's new theatre from TownsWorkshop)
stands against the forum's west side, rotation 0, with its front door facing the
decumanus. Its 23-node width runs from ring_west to the forum, and its 20-node
depth runs from the bath's north edge to the decumanus. The former west_forum_south
block is occupied by the theatre;
Three blocks face the new bath roads: west_bath_east and west_bath_middle
also face the decumanus, while west_bath_west stops south of the arch. The
theatre meets the bath directly, so no frontage is left between them. The south_west band (two wide, since #558) runs
nine nodes south of the bath, and a nine-deep row of blocks stands between them.
The main rectangle extends one node farther south to provide nine nodes of
building depth below south_outer. Blocks southeast_edge (east of the eastern
road) and palace_east_edge (a nine-node frontage east of the palace) use the
existing ring-block format (palace_east_edge now starts at x 6, beside the cardo, so no grass strip separates the palace from the town). The palace facade and its cardo approach stay open;
the eastern road extends to the new southern boundary. Three insulae (issue #202)
stand flush against the inner north and south bands on their outer side.
The imported basilica (issue #217) replaces the domus nearest the forum: it
stands on the south side of the east arm, inside the ring, with its front door
facing the decumanus (rotation 0). Its 23-node width runs from the forum edge to
ring_east, so the frontage is filled. The capture now includes the attached curia.
One public latrine (issue #218, the imported vespasianum) is a fixed landmark
at the far end of the east arm's north frontage: `arm = "east"`, `side = "+z"`,
`at = 15`, `rotation = 270`, so its -X opening faces the decumanus and its
approach is the paved street node beside it. It is pre-placed rather than
packed, and it originally trimmed block `east_forum_north` to nodes 0..14
(that block was later replaced by the odeon, #527). The vespasianum's water channel is enclosed
by its walls (no water-reachable cell touches the box exterior).
Blocks may stand flush against a ring band's inner or
outer side. Each ring band is a `bands` entry in `roman_civic_plan.lua`:
`name`, `arm` (the axis it runs along), `from..to` (nodes outward from the
forum edge) and `span = {lo, hi}` (its compass extent across the arm). A ring
block names a band and takes its direction from the band's arm. A Roman landmark
may likewise name a band: `ring` (the band name), `side` = `"inner"` or `"outer"`,
and `at` (the compass coordinate of the building's low edge along the band, as
for ring blocks) replace `arm` and compass `side`. Its footprint comes from the
catalog entry and rotation, it stands flush against the band on that side, and
its door must face the band: a rotation that turns it away is rejected. A ring
landmark may not set `arm` or `faces` (issue #201). Issue #354 adds ten
ordinary blocks in the gaps and corners that the new roads and the hippodrome
opened (`docs/roman_expansion_layout.md` sections 9 and 10), and extends
`outer_north_east` to x 81 and `outer_north_west` to x -89. Roman generation is
selected through `/towns_generate roman [seed]`, which passes `town_type =
"roman"` to the shared search and build (issue #151). Any other explicit type
is rejected with a reason.
Roman towns have no wall; their three arch exit streets (issue #385, four wide,
principal) are graded to natural terrain by the shared outside-road stage
described under "Defining silhouette and outskirts" (issue #386).
