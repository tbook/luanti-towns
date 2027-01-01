# Issue 597: bath labyrinth and grotto

Raises the TownsWorkshop bath four nodes (ground Y=9 to Y=13), fills Y=6..10 under it with
stone, raises the surrounding dirt plinth ring (x 97..191, z 397..444) to the same grade and
imports the labyrinth and grotto built behind the bath in Testlandia, rotated 180. Close both
worlds first; Testlandia is only read (SQLite backup API, towns and roads mods removed).

```sh
python3 tools/issue597_import/stage.py --output /tmp/towns-597
# review /tmp/towns-597/stage-summary.json, then (world closed):
python3 tools/issue597_import/apply.py --stage /tmp/towns-597/stage
python3 tools/issue139_import/export_roman.py --only bath
```

`stage.py` captures the cells that differ from the current template (excluding `grass_path`
road noise and an unrelated cobble foundation), places them on a copy of the workshop with
the engine turning param2, verifies every cell, metadata field and inventory in memory and
again after reloading the saved map. `apply.py` backs the whole world up to
`TownsWorkshop-backup-before-bath-grotto-597` and refuses if the live map changed since
staging. Mapping: x = 163 - X, y = Y - 2, z = 746 - Z (Testlandia to workshop).

`apply.py` also refuses a stage without `stage-validation.json` (written last, only when every check passed) and a live map with a `-journal`, `-wal` or `-shm` file beside it. Clearing the old bath runs each node's `on_destruct`; doors and beds drop items, so `place.lua` removes those item entities and checks that the chest and armor-stand entities end up four nodes higher.
