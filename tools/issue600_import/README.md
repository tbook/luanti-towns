# Issue 600: Roman theatre from TownsWorkshop

Replaces the Roman theatre (#213 capture) with the owner's new theatre, built in the
Creative world. The box is copied into TownsWorkshop as `theatre_2` with the shared
workshop import flow (`tools/workshop_import`), then exported as the Roman `theatre`
through `tools/issue139_import/export_roman.py` (the basilica pattern, #583).

`buildings.json` holds the one box: source `Creative`, min (-1022, 31, -568), max
(-1000, 41, -549) (23 x 11 x 20; the cornice column at x=-1023 is cut), origin
(500, 8, 500). The origin is the applied workshop location: x 500..522, y 8..18,
z 500..519, with the ground row at y=8.

```sh
python3 tools/workshop_import/prepare.py --buildings tools/issue600_import/buildings.json --output <scratch>/captures
python3 tools/workshop_import/stage.py --buildings tools/issue600_import/buildings.json --captures <scratch>/captures --output <scratch>/stage
python3 tools/workshop_import/apply.py --stage <scratch>/stage --label theatre-600
```

The applied notes are `theatre-600-import.md` and `theatre-600-validation.json` in
TownsWorkshop (the root notes are label-named so they do not overwrite earlier imports).
The backup is `worlds/TownsWorkshop-backup-before-theatre-600`.

Export: the theatre is a fixed box in `FIXED_BOXES` (x 500..522, y 6..18, z 500..519),
with two dirt rows under the datum (Y=6..7). Re-export with
`python3 tools/issue139_import/export_roman.py --only theatre`.
