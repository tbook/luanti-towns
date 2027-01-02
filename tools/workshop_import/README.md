# Workshop import: copying builds into TownsWorkshop

A generic tool that copies hand-built boxes from a source world into
TownsWorkshop, so the workshop copies are the canonical source for
`tools/reimport.py` and `tools/workshop_export`. It began as the #527 import
(`buildings.json` here: odeon and publican's office from World 5, the Roman
forum); the same flow serves later imports such as #536. Close the game first:
every script refuses an open world.

```sh
python3 tools/workshop_import/survey.py --scratch /tmp/towns-workshop-survey   # optional: pick a free area
python3 tools/workshop_import/prepare.py --buildings <json> --output /tmp/towns-workshop-captures
python3 tools/workshop_import/stage.py --buildings <json> --captures /tmp/towns-workshop-captures --output /tmp/towns-workshop-stage
python3 tools/workshop_import/apply.py --stage /tmp/towns-workshop-stage --label <label>
```

Options:

- `prepare.py --worlds <folder>`: where the source worlds live (default: the
  Luanti `worlds` folder). Each distinct `source` name in the JSON is looked up
  there, so one JSON can name several source worlds.
- `stage.py --buildings <json>` (default `buildings.json` here): pass the same
  JSON as `prepare.py`.
- `apply.py --label <label>` (required): before replacing anything it copies the
  whole live TownsWorkshop folder to `<worlds>/TownsWorkshop-backup-before-<label>`.
  That is a durable copy next to the world, not a `/tmp` file. It refuses to run
  if that folder already exists. Use `--world` for a scratch copy in a rehearsal.
  The two root notes are written as `<label>-import.md` and `<label>-validation.json`
  (for example `theatre-600-import.md`), so they never overwrite an earlier import's
  notes. The `schems/workshop_*` targets keep their names, and every refusal still applies.

## Buildings JSON

A list of boxes (bounds inclusive):

```json
[
  {"id":"roman_odeon","label":"Roman odeon","source":"World 5",
   "min":{"x":-822,"y":8,"z":173},"max":{"x":-812,"y":17,"z":193},
   "origin":{"x":400,"y":8,"z":500}}
]
```

- `id`: catalog ID; the schematic is written as `schems/workshop_<id>.mts`.
- `source`: source world folder name, under `--worlds`.
- `min`, `max`: the source box, copied verbatim. There is no terrain filtering.
- `origin`: where the box's min corner goes in TownsWorkshop. The box is placed
  unrotated, with its source Y kept. The workshop ground datum is y = 8, so
  keep `origin.y` at 8 for boxes whose bottom row is the ground row.

## Steps

1. `prepare.py`: for each source world, it checks the world is closed, snapshots
   `map.sqlite` through SQLite's backup API (read-only on the source), and runs a
   throwaway engine capture of its boxes. The snapshot's `world.mt` has the
   `load_mod_roads` and `load_mod_towns` lines removed, so no growth runs.
2. `stage.py`: copies TownsWorkshop, checks that every cell of each footprint is
   air or natural ground at or below y = 8, places the boxes, restores metadata,
   and reloads the saved map. It verifies every node name, `param2`, metadata
   field and inventory stack, and that the rest of the loaded region is unchanged
   (also at the mapblock level). Output: `workshop-validation.json` and
   `workshop-import.md`.
3. `apply.py`: refuses a stage whose source map no longer matches the live
   TownsWorkshop map. It copies the live folder to the backup (see `--label`),
   replaces `map.sqlite`, and adds the schematics and notes.

Limitations: a box that overlaps existing non-natural nodes is refused, not
merged. The origin Y datum is fixed at 8. Rotation is not applied at import.

## #527 record

Origins (applied): odeon (400, 8, 500), x 400..410, z 500..520; publican's
office (420, 8, 500), x 420..431, z 500..507. The area east of the palace
(x >= 380) was all natural ground; the nearest existing build is the palace,
about 30 nodes west. The exporter entries in `tools/workshop_export/buildings.json`
point at these coordinates. Re-export with
`python3 tools/workshop_export/export.py --world <TownsWorkshop> --only roman_odeon roman_publican_office --validate`.
