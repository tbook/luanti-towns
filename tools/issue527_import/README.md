# Issue 527: odeon and publican's office into TownsWorkshop

Copies the two buildings from the Roman forum of World 5 into TownsWorkshop so
the workshop copies are the canonical source for `tools/reimport.py` and
`tools/workshop_export`. Same staging-first flow as `tools/issue341_import`.
Close the game first (every script refuses an open world).

```sh
python3 tools/issue527_import/survey.py --scratch /tmp/towns-issue527-survey   # optional: pick a free area
python3 tools/issue527_import/prepare.py --output /tmp/towns-issue527-captures
python3 tools/issue527_import/stage.py --captures /tmp/towns-issue527-captures --output /tmp/towns-issue527-stage
python3 tools/issue527_import/apply.py --stage /tmp/towns-issue527-stage
```

`buildings.json` holds the World 5 source boxes (inclusive) and the workshop
`origin` of each building's file Y=0 row. Both are placed unrotated, with their
terrain row (world Y=8, the same datum as the workshop ground) kept, so each
sits exactly as in World 5. `prepare.py` snapshots World 5 read-only and
captures each box. `stage.py` copies TownsWorkshop, checks that every cell of
each footprint holds air or natural ground, places the buildings, restores
metadata, reloads the saved map and verifies every node name, `param2`,
metadata field and inventory stack, and that every other cell in the loaded
region is unchanged (also at the mapblock level). `apply.py` refuses a stage
whose source map no longer matches the live TownsWorkshop map, backs the live
map up (default `/tmp/towns-workshop-before-issue527`) and replaces it.

Origins (applied): odeon (400, 8, 500), x 400..410, z 500..520; publican's
office (420, 8, 500), x 420..431, z 500..507. The area east of the palace
(x >= 380) was all natural ground; the nearest existing build is the palace,
about 30 nodes west. The exporter entries in `tools/workshop_export/buildings.json`
point at these coordinates. Re-export with
`python3 tools/workshop_export/export.py --world <TownsWorkshop> --only roman_odeon roman_publican_office --validate`.
