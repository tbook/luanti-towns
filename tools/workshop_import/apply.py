#!/usr/bin/env python3
"""Apply a validated workshop import stage to the closed TownsWorkshop world.

The live world folder is copied to <worlds>/TownsWorkshop-backup-before-<label> first (a
durable copy, not /tmp) and the map is replaced.
"""
import argparse
import json
from pathlib import Path
import os
import shutil

from common import WORLDS, integrity_ok, sha256, world_is_open


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--stage', type=Path, required=True)
    ap.add_argument('--world', type=Path, default=WORLDS / 'TownsWorkshop')
    ap.add_argument('--label', required=True, help='Short name for the backup folder, e.g. roadside-536')
    args = ap.parse_args()
    world, stage = args.world.resolve(), args.stage.resolve()
    backup = world.parent / (world.name + '-backup-before-' + args.label)
    if world_is_open(world):
        raise SystemExit('TownsWorkshop is open; return to the menu before applying the import.')
    if (stage / 'PROVISIONAL').exists():
        raise SystemExit('This stage was made while the world was open. Close the game and re-run stage.py.')
    report = json.loads((stage / 'workshop-validation.json').read_text())
    if (not report.get('buildings') or report.get('place_failures') or report.get('verify_failures')
            or report.get('node_mismatches') or report.get('inventory_mismatches')
            or not report.get('outside_unchanged_place_pass') or not report.get('outside_unchanged_reloaded_pass')
            or report.get('provisional')):
        raise SystemExit('Stage validation did not pass: ' + json.dumps({k: v for k, v in report.items() if k != 'records'}))
    if not integrity_ok(stage / 'map.sqlite'):
        raise SystemExit('Staged map database failed its integrity check.')
    if sha256(stage / 'map.sqlite') != (stage / 'stage-map.sha256').read_text().strip():
        raise SystemExit('Staged map changed after validation.')
    if sha256(world / 'map.sqlite') != (stage / 'source-map.sha256').read_text().strip():
        raise SystemExit('TownsWorkshop changed since the stage was prepared; refusing to overwrite it. Re-run stage.py.')
    if backup.exists():
        raise SystemExit('Backup already exists: ' + str(backup))
    artifacts = [stage / 'workshop-import.md', stage / 'workshop-validation.json']
    artifacts += sorted((stage / 'schems').glob('workshop_*'))
    # The two root notes are named by label so they never overwrite the notes of an earlier import.
    root_names = {'workshop-import.md': args.label + '-import.md',
                  'workshop-validation.json': args.label + '-validation.json'}
    targets = [world / root_names[p.name] if p.parent == stage else world / 'schems' / p.name for p in artifacts]
    for target in targets:
        if target.exists():
            raise SystemExit('Refusing to overwrite existing workshop artifact: ' + str(target))
    (world / 'schems').mkdir(exist_ok=True)
    shutil.copytree(world, backup)
    if sha256(backup / 'map.sqlite') != sha256(world / 'map.sqlite'):
        raise SystemExit('Backup copy does not match the live map; nothing was changed.')
    db_tmp = world / 'map.workshop.sqlite'
    shutil.copy2(stage / 'map.sqlite', db_tmp)
    if sha256(db_tmp) != sha256(stage / 'map.sqlite'):
        db_tmp.unlink()
        raise SystemExit('Could not copy the staged map database intact.')
    os.replace(db_tmp, world / 'map.sqlite')
    if sha256(world / 'map.sqlite') != sha256(stage / 'map.sqlite') or not integrity_ok(world / 'map.sqlite'):
        rollback = world / 'map.workshop.rollback.sqlite'
        shutil.copy2(backup / 'map.sqlite', rollback)
        os.replace(rollback, world / 'map.sqlite')
        raise SystemExit('Applied map did not match the validated stage; restored the backup.')
    for source, target in zip(artifacts, targets):
        shutil.copy2(source, target)
    print('Applied %d workshop buildings to %s' % (len(report['records']), world))
    print('Backup:', backup)
    print('Notes:', world / root_names['workshop-import.md'])
    for r in report['records']:
        o, s = r['origin'], r['size']
        print('Teleport %s: (%d, 10, %d)' % (r['id'], o['x'] + s['x'] // 2, o['z'] - 5))


if __name__ == '__main__':
    main()
