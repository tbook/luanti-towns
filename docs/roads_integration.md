# Roads integration API (`towns_api`)

Towns publishes a small, versioned, read-only API so an optional consumer
(the Roads mod) can find completed settlements (automatic, or built with
`/towns_generate`) and their verified road exits, avoid Towns-built land, and avoid writing terrain while Towns is
writing. Issue #458. Towns generates no roads and never depends on Roads;
Roads lists `towns` in `optional_depends`.

The API is the global table `towns_api`, defined at the end of Towns' `init.lua`
(`src/towns_api.lua`). Roads must not read Towns mod storage or the internal
`towns` table. Every function returns fresh tables (deep copies), integer
coordinates, and a deterministic order. Functions are plain functions, not
methods: call `towns_api.settlements(pos, r)`.

## Version policy

`towns_api.version` is an integer, currently `1`. Within one version, fields
are only added, never removed or retyped; consumers ignore unknown fields.
A breaking change increments `version`; consumers check it and treat a higher
number as unsupported. Published data carries its own `format` (currently `1`)
inside Towns storage; consumers never see it.

## Functions

### `towns_api.available()` -> `true` | `false, reason`

True when the automatic-town record registry loaded and is healthy. When
false (for example the stored records were malformed) every other query
function except `writer()` fails with code `"unavailable"`; Roads should not
treat that as "no towns here" and should not write near unexplored land.

### `towns_api.completion_head()` -> `integer` | `nil, reason, code`

A durable world-wide high-water mark for published settlement completions,
initially 0. Each new published completion receives the next positive sequence in
the same save as its completed record. Failed saves and repeated updates do not
advance it. The head survives restart; `unavailable` means it cannot be read.
Detect this additive v1 function before using it with older Towns versions.
The head is a change signal, not a query cursor: settlement searches remain
spatial and capped. Existing published settlements from before this addition have
no sequence and do not contribute to the head. Do not compare heads between
different worlds or after restoring an older world backup. Downgrading Towns may
discard sequence fields and invalidate the monotonicity guarantee.

### `towns_api.settlements(pos, radius)` -> `list` | `nil, reason, code`

Completed, published settlements whose centre is within `radius` nodes
(horizontal distance) of `pos = {x, z}` (`y` ignored). `radius` is a number
from 0 to 1024. At most 32 are returned, sorted by distance to `pos`, then by
`id`. Codes: `invalid_position`, `invalid_radius`, `unavailable`.

Only settlements in state `complete` with valid published data are listed.
Candidates, building, interrupted, unsupported and invalid settlements are
never listed.

### `towns_api.settlement(id)` -> `settlement` | `nil, status, message`

One settlement by id. `status` is one of:

- `not_found`: no such record (including any malformed id).
- `incomplete`: the record exists but is `building` or `interrupted`.
- `unsupported`: complete, but without published exit data (see below).
- `invalid`: complete, but its stored published data was malformed and has been
  discarded.
- `unavailable`: the registry is not healthy.

### `towns_api.exclusions(rect)` -> `list` | `nil, reason, code`

`rect = {x1, z1, x2, z2}` (inclusive, integers, each side at most 2048 nodes).
Returns the areas Roads must not write into that intersect `rect`, sorted by
`kind` then `id`. More than 256 items returns `nil, reason, "too_many"`:
query a smaller rect. Codes: `invalid_rect`, `too_many`, `unavailable`.

Item: `{id, kind, state, rects = {{x1,z1,x2,z2}...}, y_min, y_max}`. A rect is
listed when any of its `rects` overlaps the query; `y_min`/`y_max` bound all of
the item's rects vertically.

- `kind = "settlement"`, `id` = the settlement id.
  - Complete with published data: `rects` = the town `outline` rects plus the
    `structures` rects (what Towns actually built). A settlement published
    without an `outline` reports its `core` instead. The rest of the
    reservation (the outskirts belt Towns owns but did not build on) is not an
    exclusion: roads may cross it. That includes the parts of `core` outside a
    non-rectangular town's `outline`, even where Towns smoothed or cleared
    terrain there.
  - Any other state (building, interrupted, or complete without published
    data): `rects` = one rect, the whole reservation envelope, because Towns may
    have written (or may be about to write) anywhere inside it.
  - `state` is the record state: `building`, `interrupted` or `complete`.
- `kind = "candidate"`, `id` = the automatic site id: a site contacted or being
  inspected in this session that Towns may yet build. `rects` = its maximum
  envelope; `y_min`/`y_max` are `-31000`/`31000` (unbounded vertically).
  `state` is `contacted` or `inspecting`. Candidates exist only in memory for
  the current session and disappear when declined.

### `towns_api.writer()` -> `nil` | `{kind, phase, since}`

`nil` when no Towns terrain writer is active. Otherwise `kind` is `"automatic"`
(a first-touch cell job) or `"manual"` (`/towns_generate`), `phase` is the lock
phase (`"search"`, `"loading"` or `"build"`) and `since` is the time the
operation started (seconds on a monotonic clock; compare only with other
`since` values, not with `core.get_gametime()`).

## Shapes

### Settlement

```
{
  id          = "auto:<cx>:<cz>" | "manual:<n>",   -- treat as opaque
  site_id     = "...",              -- the auto_sites id; informational, absent on manual towns
  completion_seq = integer,        -- optional; absent on older published records
  state       = "complete",
  town_type   = "medieval" | "roman",
  center      = {x, y, z},          -- y is the town ground level
  reservation = {min = {x,y,z}, max = {x,y,z}},   -- everything Towns owns (read envelope)
  core        = {x1, z1, x2, z2},   -- bounding box: town plan bounds widened by 1 node
  outline     = {{x1,z1,x2,z2}...}, -- optional; the town's actual shape: its (possibly
                                    --   overlapping) plan rects, each widened by 2 nodes
                                    --   to take in the wall and its parapet; sorted
  structures  = {{x1,z1,x2,z2}...}, -- outskirts structures/terraform and wall features
                                    --   not inside one outline rect (not inside `core`
                                    --   when there is no outline), sorted, at most 128
  exits       = {exit...},          -- sorted by id, at most 32
}
```

`id` is stable for the life of the world: it is derived from the persistent
record's cell (automatic) or number (manual; numbers are never reused). `site_id` is not a stable key (candidate ids change when the
site lattice version changes); do not use it for identity. If more than 128
outside rects exist, Towns publishes one rect: their union (only ever more
protective).

**Town footprint.** To ask "is this point inside the town?" (choosing road
targets and arrival landings), use `outline` plus `structures`, and fall back
to `core` plus `structures` when `outline` is absent. `core` is only a bounding
box: on a recessed side of a town it covers open ground that published exits
lead into. `outline` can extend one node beyond `core`. Settlements published
before `outline` was added never gain one.

The built exit ramps are not part of `outline` or `structures` unless they
happen to lie inside them: a consumer that must not write over them uses the
`exits` geometry.

### Exit

```
{
  id        = "+x:<x>:<z>",   -- direction label and first column, see below
  source    = "street" | "wall_gatehouse" | "wall_postern" | "wall_opening",
  direction = {x, z},         -- outward unit vector: one of (1,0) (-1,0) (0,1) (0,-1)
  columns   = {{x, z}...},    -- the n = 0 cells, 1 to 4 of them (2, 3 or 4 in practice; Roads accepts 3 from its #241), sorted
                              --   by transverse position
  length    = L,              -- 4 to 16 steps built
  profile   = {{y, name, param2}...},   -- one entry per step n = 0 .. L-1
}
```

The full exit id is `settlement_id .. "/" .. exit.id`. The exit `id` is the
direction label (`+x`, `-x`, `+z`, `-z`) followed by the x and z of the
column with the lowest transverse coordinate (z for east/west roads, x for
north/south), so it depends only on the built geometry, not on build or
iteration order.

Geometry. Column `c` at step `n` is the node
`(c.x + direction.x * n, profile[n + 1].y, c.z + direction.z * n)`. The
profile is the same for every column: `y`, node `name` and `param2` of the road
surface node at that step. The **landing** is step `L - 1` (the last built
node); the **connector seam** is step `L`, the first node beyond it, which is
the natural terrain surface the ramp meets. Roads is responsible for
everything from step `L` outward. A flat exit is all
`mcl_core:cobble`, `param2 = 0`, the same `y`; a graded exit uses
`mcl_stairs:stair_cobble` (with a facedir `param2`), `mcl_stairs:slab_cobble`
and `mcl_core:cobble` to follow the terrain. Towns guarantees these nodes were
read back from the world and matched when the town completed; Roads should
still check what it needs at write time.

`source` records provenance: `street` (an unwalled town's street ramp),
`wall_gatehouse` and `wall_postern` (an outside approach of a placed gatehouse
or postern feature; a postern built without its stair flight, `wall_postern_nostairs`,
still reports `wall_postern`; its stub is 4 columns wide, centred on the door, or the door's 2 columns when 4 do not fit or cannot be published, #494), `wall_opening` (a bare wall opening graded like a street).
Planned openings from the planner are not exits: an exit exists only after its
nodes were written and verified.

**Apron (#576).** The ground at the connector seam is eased so a road can start
there. A ramp does not end on a lip: while the next row is 1 or 2 nodes higher,
or 2 lower, than its last node, it keeps grading for at most 3 more rows (the
first row that ends it cleanly is the fallback). If the continuation then
meets water, an obstruction, a protected node or no clean ending, the road
ends at that fallback row instead of being lost. Past the ramp the natural
ground, over the exit's columns plus 2 nodes each side, is cut or filled with
its own surface material (never cobble). Rows 0 to 3 past the ramp (`k = 0` is
the seam) are flush with the last ramp node, so a one-node drop is filled
level. From row 4 the natural ground is left alone while it is within
`floor(k / 4)` nodes of the landing level (1 in 4); otherwise the apron moves
toward it by at most one node per row, so it rejoins the ground without a new
wall (where the ground itself is 1 in 1 or steeper it may not converge). The
side bank steps by at most one node per column. The apron runs 12 rows, or
fewer when a long ramp leaves less room in the reserved approach (19 rows).
Trunks standing on a changed column are cleared whole. The apron is not part
of `profile` and is not verified. Water, buildings, unknown nodes and
protected nodes are never touched. Only the first 4 rows (the seam row and the landing cap Roads needs)
are required: if one of the road's width columns there meets such a node, if it
needs more than 4 nodes of cut or fill, or if a 16-row ramp leaves fewer than 4
rows of the reserved approach, the stub is kept and the exit is **not
published** (logged as omitted, with the reason). A problem in a later row
just ends the apron there, backing up a row at a time if stopping would leave
a step of more than one node to the natural ground. Beside the road a blocked
column is simply skipped. Mud (`mcl_mud:mud`) counts as natural ground in the
apron, as it does for Roads, and so do muddy mangrove roots (`mcl_mangrove:mangrove_mud_roots`). Plain mangrove roots (`mcl_mangrove:mangrove_roots`) are cleared like trunks, with any trunk or roots above them on a changed column; waterlogged roots stay an obstacle. The ramp itself still treats all roots as obstructions. Flat ground is not
changed. The apron fits the access corridor below and the town's
automatic-envelope approach bounds, which are unchanged.

**Access corridor (#481).** Towns keeps a strip beyond each published exit free
of outskirts plots and outskirts terraforming. Its far end is at step `L`
(the connector seam) and it runs 12 nodes outward from there; across the
exit it covers the exit's columns plus 4 nodes on each side. Corridors are
not listed in `outline` or `structures`, so `exclusions()` does not report
them and Roads writes there under the usual rules. Corridors are derived
while the town is built, so an exit that later fails verification was still
kept clear during the build. Towns published before this change have no
corridors and are not backfilled.

## Lifecycle and the publish rule

1. Before the first write Towns saves a `building` record (reservation).
   A town that is not built and fully populated ends `interrupted`.
2. During the build, each approach that was graded and written is recorded as
   an *unverified* candidate in memory only.
3. After the town is built and populated, Towns re-reads every column and step
   of every candidate with `core.get_node` and keeps an exit only if every node
   matches `name` and `param2`. A mismatch or an unloaded node omits the exit
   and logs the reason. If verification itself fails, the town is published
   with no exits.
4. The record changes `building` -> `complete` **and** stores the published
   data in one save. Only then does `settlements()` list it. If the save fails
   the record stays `building` in memory and on disk; nothing is published.
5. A restart converts any `building` record to `interrupted`; interrupted
   records are never published, and a published record can never be changed.
   An interrupted or failed town is an exclusion over its whole reservation
   until `/towns_generate` builds over it (see Manual towns).

Published data is limited to 32 exits (the rest are recorded as omitted),
128 outside rects and 32 omission entries. Omitted exits are not exposed
through the API; they are logged by Towns.

## Manual towns (`/towns_generate`)

Manual towns follow the same lifecycle and are published the same way, with
ids `manual:<n>`. This does not depend on `towns_auto_mode` or the mapgen.

- The reservation is the plan bounds widened by 104 nodes on every side (the
  reach of the Roman aqueduct, which is further than the outskirts).
  Automatic towns whose reservation would overlap it are not built.
- The command refuses, before writing anything, a site whose reservation
  overlaps that of a completed town (manual or automatic, with or without
  published exits). An automatic town's reservation is large, about 245 nodes
  each way from its centre.
- It may build over `interrupted` (failed) records. They are removed in the
  same save that reserves the new town, just before its first write, so they
  survive a command that fails before writing.
- If the registry is disabled or the record cannot be saved, the town is still
  built and the command reports that it was not published.
- Manual records are stored under their own mod storage key,
  `towns.manual_records.v1`. An older Towns ignores it (and does not protect
  those towns).

## Unsupported settlements (no backfill)

Only settlements completed by a Towns version that records them have
published data. Towns never reconstructs exits from a centre, seed or by
scanning for cobblestone. The following are *unsupported destinations*:

- towns built by `/towns_generate` before manual towns were recorded: they
  have no record at all, so they are neither listed nor excluded, and the
  command does not refuse to build over them. They are not backfilled: the
  plan bounds and verified exit data were never saved;
- automatic towns completed before this feature (a `complete` record without
  published data);
- automatic towns whose stored published data is malformed (reported
  `invalid`; the data is dropped and logged, and the registry keeps working).

Unsupported records are still reservations: `exclusions()` reports their whole
reservation envelope, so Roads never writes over them, but they are never
returned by `settlements()` and `settlement(id)` reports `unsupported`.

**Downgrade.** The storage key is unchanged (`towns.auto_records.v1`); the new
fields are optional. An older Towns that reads this data ignores them (and
drops them if it rewrites the records), leaving complete records that this
version treats as unsupported. No other behaviour changes.

## Writer coordination

Roads emerging terrain can itself trigger Towns generation: Towns starts a
cell job from `on_generated` when a chunk first touches a site's activation
area, then loads and builds asynchronously. "Emerge finished" is therefore not
a safe point to write. Towns provides these guarantees:

- **G1.** Towns writes only into freshly generated chunks that are recorded in a
  live cell and lie inside the candidate's maximum envelope (`max_rect`).
  Terrain Roads has already generated is never a Towns write target, and any
  land that could still become one is reported by `exclusions()` as a
  `candidate` (or, once accepted, a `settlement`).
- **G2.** `writer()` is non-nil for the entire span of every Towns write,
  automatic or manual, from before the first write until after the last
  (including population, finalization and the cosmetic Roman aqueduct).
- **G3.** A cell triggered by a newly generated chunk either declines or takes
  the generation lock synchronously inside `on_generated`, before the emerge
  callback of that chunk reaches Roads. So when Roads' callback runs,
  `writer()` and `exclusions()` already show any job or candidate the new
  terrain caused.
- **G4.** Towns never calls into, waits for, or holds a lock on behalf of
  Roads. Every Towns job is ended by Towns' own timers (the emerge watchdogs
  fail a job whose terrain never arrives), so a stuck or slow Roads job cannot
  deadlock Towns and a stuck Towns job ends by itself.

Towns offers no lock for Roads to hold and no `claim(rect)`; a claim API is
deferred. Roads is protected from Towns only by G1 and by the procedure below.

### Recommended Roads procedure

1. Emerge the area for a slice of the road.
2. Poll `towns_api.writer()` with `core.after` until it returns `nil`, with a
   time limit (suggested 180 s). On timeout, abandon the slice and report
   `towns_busy`; do not write.
3. Query `towns_api.exclusions(rect)` for the slice's rect.
4. In the same callback that writes the slice, check that `writer()` is `nil`
   and that no returned exclusion overlaps the slice (honouring `y_min`/`y_max`
   if it works vertically). Otherwise defer again.
5. Never hold the road job across `writer()` being non-nil by looping; always
   yield with `core.after`.

Steps 3 and 4 repeat per slice: a slice written later can see a settlement that
completed after an earlier slice was checked.

## Coverage, bounds and caps (summary)

| Item | Bound |
| --- | --- |
| `settlements` radius | 0 .. 1024 nodes; 32 results |
| `exclusions` rect side | 2048 nodes; 256 items (else `too_many`) |
| exits per settlement | 32 |
| structure rects per settlement | 128 (collapsed to their union above that) |
| outline rects per settlement | 128 (omitted above that) |
| exit columns / length | 1..4 columns, 4..16 steps |
| omission entries | 32 |

## Tests and demonstration

`lua5.1 tests/run.lua` covers the pure modules (`town_exits`, `auto_records`,
`towns_api`), the coordination cases in `tests/automatic_integration_tests.lua`
and manual publication in `tests/outskirts_integration_tests.lua`.
`tools/roads_api_demo/` runs the API in a scratch world against an actual
automatically generated settlement (see its README).
