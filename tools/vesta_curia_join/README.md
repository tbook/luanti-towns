# Vesta / curia join: workshop edit record

Record of the one-off edit that carried the owner's hand edits of a generated town
(Testlandia, around (-64, 24, -83)) into TownsWorkshop. `edits.json` lists every node
(town and workshop coordinates, node before/after, workshop param2, metadata); `edit.lua`
is the helper mod that applied it to a scratch copy of the workshop (`swap_node`, expected
"before" node asserted, outside-region hash compared before, after and after a reload).
The staged map was checked block by block against the original (only these 36 cells
differed), then the live workshop was backed up to
`TownsWorkshop-backup-before-vesta-curia-join` and its `map.sqlite` replaced.
Workshop param2 of the upright pillars is 0 (like their neighbours); the town's 0 is the same
pillar rotated a quarter turn about its own axis. The lintel pillar is 8 so that a 180 degree
placement gives the owner's 6. A second pass (`edits_gravel.json`, same helper) replaced the new column's grass ground row
(ws x=139, y=8, z 500..510) with gravel, the strip's ground in the PM's town. Re-export with
`python3 tools/reimport.py apply --ids temple_of_vesta,basilica`.
