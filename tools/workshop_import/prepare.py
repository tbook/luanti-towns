#!/usr/bin/env python3
"""Capture the source boxes in --buildings from read-only snapshots of their source worlds.

One engine run per distinct `source` world name. Each source is looked up under --worlds
(default: the Luanti worlds folder) and snapshotted through SQLite's backup API, so the
real world is never written. The snapshot's world.mt has the roads and towns mods removed
so no growth runs in the throwaway copy.
"""
import argparse
import json
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
WORLDS = Path.home() / 'Library/Application Support/minetest/worlds'
SKIP_MODS = ('load_mod_roads', 'load_mod_towns')

from common import world_is_open  # noqa: E402


def snapshot(source, target):
    lines = [l for l in (source / 'world.mt').read_text().splitlines()
             if not l.split('=')[0].strip().startswith(SKIP_MODS)]
    (target / 'world.mt').write_text('\n'.join(lines) + '\n')
    shutil.copy2(source / 'map_meta.txt', target / 'map_meta.txt')
    with sqlite3.connect((source / 'map.sqlite').as_uri() + '?mode=ro', uri=True) as src:
        with sqlite3.connect(target / 'map.sqlite') as dst:
            src.backup(dst)


def run_capture(engine, port, source, jobs, output):
    work = Path(tempfile.mkdtemp(prefix='towns-workshop-capture-'))
    if world_is_open(source):
        raise SystemExit(source.name + ' is open; return to the menu before capturing.')
    snapshot(source, work)
    (work / 'workshop.json').write_text(json.dumps(jobs))
    (work / 'schems').mkdir()
    mod = work / 'worldmods/workshop_capture'
    mod.mkdir(parents=True)
    shutil.copy2(HERE / 'capture.lua', mod / 'init.lua')
    (mod / 'mod.conf').write_text('name = workshop_capture\n')
    with (work / 'world.mt').open('a') as f:
        f.write('\nload_mod_workshop_capture = worldmods/workshop_capture\n')
    (work / 'capture.conf').write_text('enable_ipv6 = false\nbind_address = 127.0.0.1\nserver_announce = false\n')
    with (work / 'stdout.log').open('w') as log:
        proc = subprocess.run([engine, '--server', '--world', str(work), '--gameid', 'mineclone2',
                               '--config', str(work / 'capture.conf'), '--port', str(port),
                               '--logfile', str(work / 'engine.log')], stdout=log,
                              stderr=subprocess.STDOUT, timeout=240)
    report = work / 'workshop-report.json'
    if proc.returncode or not report.exists():
        raise RuntimeError('Capture failed; inspect ' + str(work / 'engine.log'))
    records = json.loads(report.read_text())
    for record in records:
        shutil.copy2(work / 'schems' / (record['id'] + '.mts'), output / (record['id'] + '.mts'))
    shutil.rmtree(work)  # the throwaway copy can be a full map; keep it only when the capture fails
    return records


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', default='/Applications/luanti.app/Contents/MacOS/luanti')
    ap.add_argument('--port', type=int, default=39491)
    ap.add_argument('--buildings', type=Path, default=HERE / 'buildings.json',
                    help='JSON list of boxes: id, label, source, min, max, origin')
    ap.add_argument('--worlds', type=Path, default=WORLDS, help='Folder holding the source worlds')
    ap.add_argument('--output', type=Path, default=Path('/tmp/towns-workshop-captures'))
    args = ap.parse_args()
    jobs = json.loads(args.buildings.read_text())
    args.output.mkdir(parents=True, exist_ok=True)
    all_records = []
    for name in sorted({j['source'] for j in jobs}):
        subset = [j for j in jobs if j['source'] == name]
        all_records.extend(run_capture(args.engine, args.port, args.worlds / name, subset, args.output))
        args.port += 1
    (args.output / 'captures.json').write_text(json.dumps(all_records, indent=2) + '\n')
    for record in all_records:
        print('%s: %s x %s x %s at source %s..%s; %d metadata nodes, %d door nodes' %
              (record['id'], record['size']['x'], record['size']['y'], record['size']['z'],
               record['min'], record['max'], len(record.get('metadata') or []),
               len(record.get('doors') or [])))


if __name__ == '__main__':
    main()
