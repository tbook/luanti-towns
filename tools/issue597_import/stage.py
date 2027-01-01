#!/usr/bin/env python3
"""Stage #597: raise the workshop bath four nodes and add the Testlandia labyrinth and grotto.

1. Snapshot Testlandia (read-only, SQLite backup API, towns/roads mods removed) and capture the
   cells that differ from the current bath template (capture.lua -> grotto.json).
2. Copy TownsWorkshop, run place.lua twice (place, then verify after reloading the saved map).
The live workshop is never written; apply.py does that after the stage has been reviewed.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys

OLD_TEMPLATE_COMMIT = '48b2d43'
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / 'tools/workshop_import'))
from common import ENGINE, WORLDS, copy_world, install_helper, integrity_ok, run_server, sha256, world_is_open  # noqa: E402

# Testlandia bath: x 62 - X, z 348 - Z, y - 13 in the old template (rotated 180).
JOB = {
    'min': {'x': -23, 'y': 8, 'z': 305}, 'max': {'x': -1, 'y': 17, 'z': 320},
    'x_sum': 62, 'z_sum': 348, 'template_y0': 13,
    'skip_names': ['mcl_core:grass_path'],  # road stubs beside the maze, not the build
    'skip_names_below': ['mcl_core:cobble', 'mcl_core:mossycobble'],  # unrelated foundation
}


def strip_growth(world):
    lines = [l for l in (world / 'world.mt').read_text().splitlines()
             if not l.split('=')[0].strip().startswith(('load_mod_roads', 'load_mod_towns', 'load_mod_country_roads'))]
    (world / 'world.mt').write_text('\n'.join(lines) + '\n')


def capture(args, out):
    src = args.testlandia
    if world_is_open(src):
        raise SystemExit(src.name + ' is open; return to the menu first.')
    work = out / 'testlandia-copy'
    if copy_world(src, work) is None:
        raise SystemExit('Testlandia changed while copying.')
    strip_growth(work)
    # The template before this change (86x18x44); after it is committed the file on disk is the new one.
    old = subprocess.run(['git', 'show', OLD_TEMPLATE_COMMIT + ':schematics/imports/roman/bath.mts'],
                         cwd=ROOT, capture_output=True, check=True).stdout
    (work / 'bath-old.mts').write_bytes(old)
    (work / 'grotto-job.json').write_text(json.dumps(JOB))
    install_helper(work, 'grotto_capture', HERE / 'capture.lua')
    rc = run_server(work, args.port, args.engine, timeout=600)
    if rc or not (work / 'grotto.json').exists():
        raise SystemExit('Capture failed; inspect ' + str(work / 'engine.log'))
    shutil.copy2(work / 'grotto.json', out / 'grotto.json')
    shutil.rmtree(work)
    return json.loads((out / 'grotto.json').read_text())


def stage_world(args, out, grotto):
    world = args.world
    if world_is_open(world):
        raise SystemExit('TownsWorkshop is open; return to the menu before staging.')
    stage = out / 'stage'
    source_sha = copy_world(world, stage)
    if source_sha is None:
        raise SystemExit('TownsWorkshop changed while copying.')
    strip_growth(stage)
    for name in ('issue139-validation.json', 'issue139-import.md'):
        shutil.copy2(world / name, stage / name)
    (stage / 'source-map.sha256').write_text(source_sha + '\n')
    (stage / 'bath-grotto-job.json').write_text(json.dumps({'cells': grotto['cells'], 'mode': 'place'}))
    report = {}
    for mode in ('place', 'verify'):
        job = json.loads((stage / 'bath-grotto-job.json').read_text())
        job['mode'] = mode
        (stage / 'bath-grotto-job.json').write_text(json.dumps(job))
        if mode == 'verify':
            shutil.rmtree(stage / 'worldmods/bath_grotto')
            lines = [l for l in (stage / 'world.mt').read_text().splitlines() if 'bath_grotto' not in l]
            (stage / 'world.mt').write_text('\n'.join(lines) + '\n')
        install_helper(stage, 'bath_grotto', HERE / 'place.lua')
        rc = run_server(stage, args.port + 1, args.engine, timeout=900)
        path = stage / ('bath-grotto-%s.json' % mode)
        if not path.exists():
            raise SystemExit('%s pass failed; inspect %s' % (mode, stage / 'engine.log'))
        report[mode] = json.loads(path.read_text())
        if rc or report[mode]['failures']:
            raise SystemExit('%s pass failed:\n  %s' % (mode, '\n  '.join(report[mode]['failures'] or ['exit %d' % rc])))
    shutil.rmtree(stage / 'worldmods/bath_grotto')
    lines = [l for l in (stage / 'world.mt').read_text().splitlines() if 'bath_grotto' not in l]
    (stage / 'world.mt').write_text('\n'.join(lines) + '\n')
    if not integrity_ok(stage / 'map.sqlite'):
        raise SystemExit('Staged map failed its integrity check.')
    # Bath record: four nodes higher; the plinth ring follows it.
    validation = json.loads((stage / 'issue139-validation.json').read_text())
    record = next(r for r in validation['records'] if r['id'] == 'bath')
    record['origin']['y'] += 4
    record['pad']['y_min'] += 4
    record['pad']['y_max'] += 4
    validation['bath_grotto_597'] = {k: v for k, v in report['place'].items() if k != 'failures'}
    (stage / 'issue139-validation.json').write_text(json.dumps(validation, indent=2) + '\n')
    note = (stage / 'issue139-import.md').read_text()
    note += ('\nBath raise and grotto (#597): the bath was raised four nodes (ground Y=13, capture box '
             'x 101..186, y 6..28, z 398..441) and the Testlandia labyrinth and grotto were added '
             'rotated 180. The dirt plinth ring was raised to the same grade. Rows Y=6..10 under the '
             'bath are stone.\n')
    (stage / 'issue139-import.md').write_text(note)
    same = report['place']['region_hash_after'] == report['verify']['region_hash_after']
    if not same:
        raise SystemExit('Reloaded map differs from the placed map.')
    bad = report['place']['bad']
    if any(bad.values()) or report['place']['failures'] or report['verify']['failures']:
        raise SystemExit('Stage verification reported problems: ' + json.dumps(bad))
    # Written last: apply.py accepts only a stage that carries this success report.
    summary = {'ok': True, 'reloaded_matches': same, 'failures': 0,
               'place': {k: v for k, v in report['place'].items() if k != 'failures'}}
    (out / 'stage-summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    (stage / 'stage-validation.json').write_text(json.dumps(summary, indent=2) + '\n')
    (stage / 'stage-map.sha256').write_text(sha256(stage / 'map.sqlite') + '\n')
    print(json.dumps(summary, indent=2))
    print('Staged workshop:', stage)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--world', type=Path, default=WORLDS / 'TownsWorkshop')
    ap.add_argument('--testlandia', type=Path, default=WORLDS / 'Testlandia')
    ap.add_argument('--engine', default=ENGINE)
    ap.add_argument('--port', type=int, default=39551)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--capture-only', action='store_true')
    args = ap.parse_args()
    if args.output.exists():
        raise SystemExit('Output directory already exists: ' + str(args.output))
    args.output.mkdir(parents=True)
    grotto = capture(args, args.output)
    print('captured cells:', len(grotto['cells']), 'skipped noise:', len(grotto['skipped_noise']))
    if not args.capture_only:
        stage_world(args, args.output, grotto)


if __name__ == '__main__':
    main()
