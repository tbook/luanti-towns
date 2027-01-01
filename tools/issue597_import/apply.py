#!/usr/bin/env python3
"""Apply a reviewed #597 stage to the closed TownsWorkshop world.

Copies the whole live world to <worlds>/TownsWorkshop-backup-before-bath-grotto-597 first, then
replaces map.sqlite, issue139-validation.json and issue139-import.md from the stage. Refuses if
the live map changed since staging. Use --world for a rehearsal on a scratch copy.
"""
import argparse
import json
from pathlib import Path
import os
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'workshop_import'))
from common import WORLDS, integrity_ok, sha256, world_is_open  # noqa: E402

FILES = ('issue139-validation.json', 'issue139-import.md')


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--stage', type=Path, required=True, help='the stage folder (<output>/stage)')
    ap.add_argument('--world', type=Path, default=WORLDS / 'TownsWorkshop')
    args = ap.parse_args()
    world, stage = args.world.resolve(), args.stage.resolve()
    backup = world.parent / (world.name + '-backup-before-bath-grotto-597')
    if world_is_open(world):
        raise SystemExit('TownsWorkshop is open; return to the menu before applying.')
    for suffix in ('-journal', '-wal', '-shm'):
        if (world / ('map.sqlite' + suffix)).exists():
            raise SystemExit('map.sqlite%s exists beside the live map (unclean shutdown?); open and close the world once first.' % suffix)
    try:
        validation = json.loads((stage / 'stage-validation.json').read_text())
    except FileNotFoundError:
        raise SystemExit('The stage has no success report (stage-validation.json); it did not finish.')
    if not (validation.get('ok') is True and validation.get('reloaded_matches') is True
            and validation.get('failures') == 0 and not any(validation['place']['bad'].values())):
        raise SystemExit('The stage success report does not show success.')
    if not integrity_ok(stage / 'map.sqlite'):
        raise SystemExit('Staged map failed its integrity check.')
    if sha256(stage / 'map.sqlite') != (stage / 'stage-map.sha256').read_text().strip():
        raise SystemExit('Staged map changed after validation.')
    if sha256(world / 'map.sqlite') != (stage / 'source-map.sha256').read_text().strip():
        raise SystemExit('TownsWorkshop changed since staging; refusing to overwrite it. Re-stage.')
    if backup.exists():
        raise SystemExit('Backup already exists: ' + str(backup))
    shutil.copytree(world, backup)
    if sha256(backup / 'map.sqlite') != sha256(world / 'map.sqlite'):
        raise SystemExit('Backup does not match the live map; nothing was changed.')
    tmp = world / 'map.bath-grotto.sqlite'
    try:
        shutil.copy2(stage / 'map.sqlite', tmp)
        if sha256(tmp) != sha256(stage / 'map.sqlite'):
            raise RuntimeError('Staged map copy checksum mismatch.')
        for name in FILES:
            shutil.copy2(stage / name, world / name)
        os.replace(tmp, world / 'map.sqlite')
        if sha256(world / 'map.sqlite') != sha256(stage / 'map.sqlite') or not integrity_ok(world / 'map.sqlite'):
            raise RuntimeError('Applied map does not match the stage.')
    except Exception:
        if tmp.exists():
            tmp.unlink()
        for name in ('map.sqlite',) + FILES:
            shutil.copy2(backup / name, world / (name + '.rollback'))
            os.replace(world / (name + '.rollback'), world / name)
        raise
    print('Applied the bath raise and grotto to', world)
    print('Backup:', backup)


if __name__ == '__main__':
    main()
