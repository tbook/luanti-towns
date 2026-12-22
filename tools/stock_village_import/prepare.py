#!/usr/bin/env python3
"""Snapshot the repo's stock village templates (the source for the workshop copies).

Unlike the World 5 imports there is no world to capture: the source is the
repo's own schematics/templates/{tavern,well,library,blacksmith}.mts with their
.lua sidecars. This copies them to --output with hashes so stage.py works from
a fixed set of files.
"""
import argparse
import json
from pathlib import Path
import shutil

from common import HERE, ROOT, sha256


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--output', type=Path, required=True, help='New directory for the captures')
    args = ap.parse_args()
    if args.output.exists():
        raise SystemExit('Output directory already exists: ' + str(args.output))
    jobs = json.loads((HERE / 'buildings.json').read_text())
    args.output.mkdir(parents=True)
    records = []
    for j in jobs:
        src = ROOT / 'schematics/templates' / (j['id'] + '.mts')
        side = ROOT / 'schematics/templates' / (j['id'] + '.lua')
        shutil.copy2(src, args.output / src.name)
        shutil.copy2(side, args.output / side.name)
        records.append({'id': j['id'], 'mts_sha256': sha256(src), 'lua_sha256': sha256(side)})
    (args.output / 'captures.json').write_text(json.dumps(records, indent=2) + '\n')
    for r in records:
        print('%s: %s' % (r['id'], r['mts_sha256']))


if __name__ == '__main__':
    main()
