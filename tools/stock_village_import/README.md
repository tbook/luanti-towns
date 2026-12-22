# Stock village templates into TownsWorkshop

Copies the four stock VoxeLibre village buildings (tavern, well, library,
blacksmith) from the repo's `schematics/templates/*.mts` and `.lua` sidecars into
TownsWorkshop, so the workshop copies are the source for `tools/reimport.py`.
Same staging-first flow as `tools/issue527_import`. Close the game first (every
script refuses an open world).

```sh
python3 tools/stock_village_import/survey.py --scratch <new dir>   # optional: pick free ground
python3 tools/stock_village_import/prepare.py --output <new dir>
python3 tools/stock_village_import/stage.py --captures <captures dir> --output <new dir>
python3 tools/stock_village_import/apply.py --stage <stage dir> --backup <new dir>
```

`buildings.json` holds the workshop `origin` of each building's file Y=0 row.
Each is placed unrotated, with the dirt ground row at world Y=8 (the workshop
ground datum), so the file's -Z front orientation is kept. `stage.py` copies
the world, checks that every footprint cell holds air or natural ground,
places the buildings with their `.lua` sidecar metadata and inventories, reloads
the saved map and verifies every node name, `param2`, metadata field and
inventory stack, and that every other cell in the loaded region is unchanged.
`apply.py` refuses a stage whose source map no longer matches the live
TownsWorkshop, backs the live map up to the `--backup` directory (which must not
exist) and replaces it.

Origins (inclusive boxes, 4 nodes between them, x 360..406, z 120..131):

| Building | Origin | Box (min to max) | Entrance |
| --- | --- | --- | --- |
| tavern | (360, 8, 120) | (360, 8, 120) to (369, 20, 131) | door (364, 10, 123) |
| well | (374, 8, 120) | (374, 8, 120) to (379, 14, 127) | opening (376, 9, 120) |
| library | (384, 8, 120) | (384, 8, 120) to (393, 15, 131) | door (387, 10, 122) |
| blacksmith | (398, 8, 120) | (398, 8, 120) to (406, 14, 126) | opening (400, 10, 121) |

The survey (`survey.py`) found the whole block free natural ground, well clear of
the castle (x <= 301) and the Roman forum (z >= 495). The exporter entries in
`tools/workshop_export/buildings.json` point at these boxes, with `rotation` 0.
Re-export after edits in TownsWorkshop with
`python3 tools/reimport.py apply --ids tavern,well,library,blacksmith`.
