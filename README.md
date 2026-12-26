# Towns

Towns is a Luanti mod for generating large, planned settlements in VoxeLibre.
Its first target is a medieval town with a dense center, streets, public spaces,
landmarks, and surrounding development. It is intended to work alongside
[Living Villages](https://github.com/tbook/luanti-villages), which handles
villager behavior.

The mod builds populated towns automatically in newly generated terrain and on
demand with `/towns_generate` (see below). Towns include landmarks, services,
ordinary buildings, and Living Villages residents. See the [design brief](docs/design_brief.md) for the intended direction
and the [engineering design](docs/engineering_design.md) for implementation phases.

To add a building, see the [building workflow](docs/building_workflow.md),
which covers capturing `.mts` schematics from a local world with WorldEdit.
The catalog includes `demo_house`, the cleaned `castle` and `cathedral` compound, and thirteen
edited Home buildings. Workshop buildings can be
[re-exported automatically](tools/workshop_export/README.md) with saved bounds,
entrance choices, and inventory/decoration data.

## Town command

`/towns_generate [roman|medieval] [walled|unwalled] [seed]` (needs the `server`
privilege) searches near you for a site and builds a populated town there.
Every option is optional and may come in any order. Omitted options are chosen
at random with the standard probabilities: the type from the seed (50% Roman,
50% medieval), and the walls by the existing selection (medieval about 80%
walled, Roman about 50%). The medieval town has the real
cathedral and its parvis, a market square with a central fountain and the city hall, the castle, a
jail, taverns, wells and chapels, ordinary houses, shops and workshops on the
street frontage, initialized functional nodes (chests,
item frames, jukebox, well), and then one villager spawned and bed-claimed
per valid bed.

`/towns_generate roman` builds the first-version Roman town through
the same search, build, node setup and resident stages. Its civic layout is
authored in `src/roman_civic_plan.lua`: a forum square with a central bell fountain, arches at the
ends of the two decumanus streets, an inhabited palace at the south end of the cardo, the Temple of Jupiter
at the north end of the cardo behind a paved forecourt, the Temple of Vesta on the forum's
south edge, east of the cardo, opening onto the square, a temple on each side of the north
street, an amphitheatre, a theatre, a bath, three domus monuments and a
basilica, with paved blocks and street frontage. Ordinary houses, shops, workshops,
services and the jail come from the shared catalog where they fit,
and any shortfall is reported. The Roman layout has no cathedral, castle,
city hall or market square; the Roman report names only the sites it
actually has. The civic layout is the same for every seed unless the town is
walled: a walled Roman town (`walled`, or chosen by the seed when omitted)
omits the Temple of Jupiter and the palace. The seed otherwise changes only
the surrounding content, and is recorded for repeat instructions.

The former opt-in `/towns_place_town` command and its
`towns_enable_place_town` setting were removed; `/towns_generate` is the one
production path.

> **WARNING: it OVERWRITES the chosen site immediately, with no preview and
> no confirmation.** Use it only in disposable Creative worlds (such as
> Testlandia). It flattens the town interior to the median surface height,
> clears trees and terrain inside it, and does no edge smoothing.

- Stand on solid ground, then run the command. It looks for a site within
  about 320 nodes. Shallow water and ice (up to 6 nodes deep, over at most
  25% of the footprint) is landfilled to ground level; deep water, lava and
  too-wet footprints reject the site. The middle 95% of surface heights must
  span at most 16 nodes (up to 2.5% of columns at each extreme are ignored,
  rounded down). Every column must be within 24 nodes of the median height,
  limiting cutting and filling. Terrain is inspected within 48 nodes above
  and below your ground level.
  The search runs in the background; you are told when it starts and when it
  finishes. Only one search or build runs at a time on the server; a second
  command is refused until it finishes.
- A site that overlaps the reserved land of an already completed town (manual
  or automatic) is refused and nothing is changed; move further away. Land of a
  failed or interrupted town can be built over.
- `roman` or `medieval`, `walled` or `unwalled` (case-insensitive), and a
  seed may each be given at most once, in any order. Unknown words (including
  the former `walls=on|walls=off`), repeated or contradictory options,
  decimals, and seeds outside the range are rejected with the usage and
  nothing is changed. `seed` is an integer from -1073741823 to 1073741823. If
  omitted, a seed is generated and printed. The same arguments and chosen
  centre reproduce the same town, and the seed alone fixes the omitted type
  and walls. The success report repeats every choice, e.g.
  `/towns_generate roman walled 42`.
- On success it reports and logs the seed, centre, ground level, bounds,
  cathedral, parvis, market, castle and city hall coordinates (for a Roman
  town, each named monument and square it has), building,
  service counts, the catalog ids used, valid and skipped beds,
  spawned residents and any unmet service targets. If a stage after the
  town was placed (bed enumeration or resident spawning) did not complete,
  the first line says the build is INCOMPLETE and names the problem; the
  town itself is still in the world.
- The report lists landfilled water/ice columns, replaced buried liquids
  and how many candidate sites were skipped and why.
- Zero-write failures (no suitable site, deep water, lava, too-wet, an uneven or unloaded
  surface, a missing schematic or unregistered node found by the preflight)
  say why and "Nothing was changed". A failure once writing began (terrain,
  a schematic, node initialization) is reported as a partly built site with
  the stage, building and bounds; it never says nothing changed.
- Residents are recorded per bed in mod storage (keys `resident:x,y,z` in
  the Towns mod's storage, `mod_storage.sqlite` in the world directory) so a
  bed is never spawned twice, even if you rebuild the same site. To re-test
  from scratch, remove the villagers (or use a fresh world) and, with the
  server stopped, delete the `resident:` rows for the `towns` mod from
  `mod_storage.sqlite` (or delete that file to reset every mod's storage).

## Roman import command

`/towns_import_roman <building_id> [rotation]` (needs the `server` privilege;
rotation is 0, 90, 180 or 270) manually places one of the Issue 139 Roman
imports a few nodes in front of you. It **overwrites its volume immediately,
with no preview or confirmation**: use it only in disposable Creative worlds.
Town buildings are otherwise placed only as part of a town by
`/towns_generate`; to look at one catalog schematic on its own, place it with
WorldEdit (`//mtschemplace`).

## Installation

Place this repository in a directory named `towns` under Luanti's `mods`
directory or a world's `worldmods` directory. Enable it for a VoxeLibre world.

**Required mods** (`mod.conf`): [Living Villages](https://github.com/tbook/luanti-villages)
(`living_villages`, which itself needs `mobs_mc`, `mcl_beds`, `mcl_villages`,
`mcl_decor`, `mcl_itemframes`, `mcl_lectern` and `mcl_wool`), plus the VoxeLibre
mods Towns calls directly: `mcl_core`, `mcl_chests` and `mcl_itemframes`.
Living Villages supplies the pulpit node used by the cathedral and chapel
templates and recognizes the tavern jukebox and the well by node and shape;
the Towns node setup (`src/node_setup.lua`, run by `/towns_generate`) only
prepares those nodes and never reimplements villager behaviour.

## Settings

`towns_auto_mode` defaults to `on`: eligible unexplored sites on supported
VoxeLibre v7 and flat overworlds can become towns. Automatic construction can
overwrite existing structures at accepted sites and does not honor protection-mod
claims. Set `towns_auto_mode = off`
to disable new automatic towns, or `towns_auto_mode = survey` to inspect sites
without building. Survey and on can load unexplored terrain and suppress nearby
village planning. Unsupported mapgens and integrations disable automatic jobs.
See [automatic town validation](docs/automatic_towns_validation.md) for tested
scenarios and remaining assumptions.

## Roads integration

Towns publishes a small read-only `towns_api` (completed settlements, both
automatic and built with `/towns_generate`, verified road exits, exclusion areas
and a writer-busy query) for the optional Roads mod, so `/roads_outward` works
from either. Towns works without Roads. Towns generated by command before this
was added are not published. See
[Roads integration](docs/roads_integration.md) for the contract, bounds and
unsupported settlements.

The headless check `python3 tools/place_check/run.py` repeats a
`/towns_generate` build in a scratch superflat world through the command
controller and re-reads it.

## Tests

Geometry and catalog logic are pure Lua and tested with plain Lua 5.1. From the
mod root:

    lua5.1 tests/run.lua

The default run exercises every production stage (planner, streets and
frontage, reservations, content, site search, preflight, builder, node setup,
residents, generate, Roman planner and population, layout comparison). Component
suites use small explicit plans and fake terrain; a few real medieval and Roman
generation and build cases are kept as integration checks. Run
`TOWNS_TEST_FULL=1 lua5.1 tests/run.lua` to add the broad seed and fuzz sweeps
(about 3-4 minutes of CPU), or `TOWNS_TEST_ONLY=tests/x_tests.lua lua5.1 tests/run.lua`
for one group. Each test group prints its elapsed time and check count.

GitHub Actions runs the default command on every pull request and on pushes to
`main` (see `.github/workflows/tests.yml`).

## Releasing

ContentDB packages are built from the git tree with:

    git archive --format=zip --prefix=towns/ -o towns.zip HEAD

`.gitattributes` marks docs, SVG previews, and development tooling
(`tools/`, `tests/`, `.github/`, `CLAUDE.md`, `.claude/`) as `export-ignore`, so
they are left out of the archive.

## License

- **Code** (Lua and tooling): GPL-3.0, Copyright (C) 2026 Theodore Book; see
  [LICENSE](LICENSE).
- **Media** (all `.mts` schematics and their `.lua` sidecars under
  `schematics/`): CC-BY-SA 4.0, https://creativecommons.org/licenses/by-sa/4.0/
  - Schematics authored for Towns: Copyright (C) 2026 Theodore Book, CC-BY-SA 4.0.
  - Exception (third-party): these six files and their matching `.lua` sidecars
    are derived from VoxeLibre `mcl_villages` schematics by MysticTempest,
    CC-BY-SA 4.0:
    - `schematics/templates/tavern.mts`
    - `schematics/templates/well.mts`
    - `schematics/templates/library.mts`
    - `schematics/templates/blacksmith.mts`
    - `schematics/outskirts/farm.mts`
    - `schematics/outskirts/small_house.mts`

    See [schematics/templates/NOTICE-stock-village.md](schematics/templates/NOTICE-stock-village.md)
    for the changes made.
