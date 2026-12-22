# Stock village templates: attribution

`schematics/templates/tavern.mts`, `schematics/templates/well.mts`,
`schematics/templates/library.mts`, `schematics/templates/blacksmith.mts`, and
`schematics/outskirts/farm.mts` and `schematics/outskirts/small_house.mts` are
derived from the VoxeLibre `mcl_villages` schematics of the same names
(VoxeLibre 0.92.3). The matching `.lua` sidecars in the same directories are
covered by this notice too.

- Author: MysticTempest ("Completely new schematics for VoxeLibre")
- Licence: Creative Commons Attribution-ShareAlike 4.0 (CC-BY-SA 4.0),
  https://creativecommons.org/licenses/by-sa/4.0/
- Changes: small_house is an unmodified copy. The farm is rebuilt as a 17 x 2
  x 13 open field with four irrigated beds, crossing paths and one accessible
  composter. The tavern's two
  fence-and-plate tables are replaced with tables, chairs and plates as Living
  Villages does at village generation; the
  library's wooden stair in the middle of the back bookshelf wall is replaced
  with a lectern, also as Living Villages does; the buried dirt layers are
  dropped except the top dirt row, which is kept as the ground row; every
  building is rotated so its door or opening faces -Z and empty outer rows
  and columns are trimmed. The well is unchanged apart from being captured
  with its full apron box. The blacksmith is unchanged apart from rotation
  and trimming.

The four village templates (tavern, well, library, blacksmith) were copied into
TownsWorkshop by `tools/stock_village_import/` and are now edited and re-exported
there (the workshop copy is the source). Their first workshop export normalized
stale wall variants (4 nodes in the tavern, 1 in the blacksmith); the licence is
unchanged. farm and small_house are unchanged by this.

See `tools/workshop_export/README.md` ("Stock village templates") for how the
files are regenerated.
