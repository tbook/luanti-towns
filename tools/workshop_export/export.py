#!/usr/bin/env python3
"""Export edited templates using a read-only SQLite snapshot and Luanti."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
HELPER = Path(__file__).resolve().parent
DEFAULT_BUILDINGS = HELPER / 'buildings.json'
DEFAULT_OUTPUT = ROOT / 'schematics/templates'
DEFAULT_PATH_PREFIX = 'schematics/templates/'
# Keys the exporter reads itself. Any other key in a buildings entry (for example
# class or weight) is copied into the manifest record and the catalog entry.
EXPORT_KEYS = {'id', 'label', 'scan_min', 'scan_max', 'floor_y', 'rotation', 'entrance',
               'role', 'capture_min', 'capture_max', 'ground_y', 'label_position',
               'entrance_kind', 'clip_to_capture', 'excluded_resident_beds', 'entrance_facing'}


def world_name(value):
    # Manifests record the world folder name; older ones hold an absolute path.
    return Path(value).name


def lua(value):
    if isinstance(value, dict):
        return '{' + ','.join('[' + lua(k) + ']=' + lua(v) for k, v in value.items()) + '}'
    if isinstance(value, list):
        return '{' + ','.join(lua(v) for v in value) + '}'
    if isinstance(value, str):
        # Lua 5.1 needs decimal escapes for control characters, not JSON \u escapes.
        return '"' + ''.join('\\' + str(ord(c)).zfill(3) if ord(c) < 32 else '\\' + c if c in '\\"' else c for c in value) + '"'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if value is None:
        return 'nil'
    return str(value)


def seed_records(previous, only):
    """Manifest records carried over by a selective export, with per-record provenance."""
    records = {b['id']: b for b in previous.get('buildings', [])} if only else {}
    for record in records.values():
        # Derived assets are never captured, so they have no snapshot to record.
        if not record.get('derived_from'):
            record.setdefault('snapshot_sha256', previous.get('snapshot_sha256'))
    return records


def keep_derived(records, previous):
    """Hand-derived assets (e.g. wall_postern_nostairs) are not captured from the
    workshop; keep their manifest records so a full export does not drop them."""
    for old in previous.get('buildings', []):
        if old.get('derived_from') and old['id'] not in records:
            records[old['id']] = old


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--world', type=Path, required=True)
    parser.add_argument('--engine', default='/Applications/luanti.app/Contents/MacOS/luanti')
    parser.add_argument('--port', type=int, default=39487)
    parser.add_argument('--only', nargs='+', metavar='ID', help='Re-export only these buildings, preserving other templates')
    parser.add_argument('--buildings', type=Path, default=DEFAULT_BUILDINGS, help='Building list JSON (default: tools/workshop_export/buildings.json)')
    parser.add_argument('--output', type=Path, default=DEFAULT_OUTPUT, help='Directory for .mts, .lua, catalog.lua and manifest.json (default: schematics/templates/)')
    parser.add_argument('--path-prefix', default=DEFAULT_PATH_PREFIX, help='Catalog path prefix relative to the target mod (default: schematics/templates/)')
    parser.add_argument('--validate', action='store_true', help='Also check runtime placement, entrances and inventories at all four rotations (Towns only; needs the default --output)')
    args = parser.parse_args()
    if not args.path_prefix.endswith('/'):
        args.path_prefix += '/'
    output = args.output.resolve()
    if args.validate and (output != DEFAULT_OUTPUT.resolve() or args.path_prefix != DEFAULT_PATH_PREFIX):
        # --validate loads Towns' own catalog and placer, so it cannot check another mod's output.
        parser.error('--validate checks Towns placement and needs the default --output and --path-prefix; omit it when exporting for another mod')
    source = args.world.resolve()
    opened = subprocess.run(['lsof', '-F', 'n', str(source / 'map.sqlite')], capture_output=True, text=True)
    # lsof exits 1 with no output when nothing has the file open (same check as export_roman.py).
    if opened.returncode != 1 or opened.stdout:
        raise SystemExit(source.name + ' is open; return to the menu before exporting.')
    work = Path(tempfile.mkdtemp(prefix='towns-workshop-export-'))
    for name in ('world.mt', 'map_meta.txt'):
        shutil.copy2(source / name, work / name)
    with sqlite3.connect((source / 'map.sqlite').as_uri() + '?mode=ro', uri=True) as src:
        with sqlite3.connect(work / 'map.sqlite') as dst:
            src.backup(dst)
    snapshot_sha = hashlib.sha256((work / 'map.sqlite').read_bytes()).hexdigest()
    config = json.loads(args.buildings.read_text())
    extras = {b['id']: {k: v for k, v in b.items() if k not in EXPORT_KEYS} for b in config['buildings']}
    extras = {k: v for k, v in extras.items() if v}
    if args.only:
        unknown = set(args.only) - {b['id'] for b in config['buildings']}
        if unknown:
            parser.error('Unknown buildings: ' + ', '.join(sorted(unknown)))
        config['buildings'] = [b for b in config['buildings'] if b['id'] in args.only]
    (work / 'buildings.json').write_text(json.dumps(config))
    helper = work / 'worldmods/workshop_export'
    helper.mkdir(parents=True)
    shutil.copy2(HELPER / 'init.lua', helper / 'init.lua')
    (helper / 'mod.conf').write_text('name = workshop_export\n')
    (work / 'export').mkdir()
    (work / 'capture.conf').write_text('enable_ipv6 = false\nbind_address = 127.0.0.1\nserver_announce = false\n')
    print('Snapshot:', work, flush=True)
    with (work / 'stdout.log').open('w') as log:
        process = subprocess.run([args.engine, '--server', '--world', str(work), '--gameid', 'mineclone2', '--config', str(work / 'capture.conf'), '--port', str(args.port), '--logfile', str(work / 'engine.log')], stdout=log, stderr=subprocess.STDOUT, timeout=180)
    result_file = work / 'export/results.json'
    if process.returncode or not result_file.exists():
        raise SystemExit('Export failed; inspect ' + str(work / 'engine.log'))
    results = json.loads(result_file.read_text())
    entries = {}
    output.mkdir(parents=True, exist_ok=True)
    previous_path = output / 'manifest.json'
    previous = json.loads(previous_path.read_text()) if previous_path.exists() else {}
    records = seed_records(previous, args.only)
    manifest = {'world': source.name, 'snapshot_sha256': snapshot_sha,
                'last_export_buildings': [r['id'] for r in results], 'buildings': []}
    if args.only and previous.get('world'):
        # A selective export (possibly from a scratch world) must not rewrite
        # the top-level provenance; each building record keeps its own hash.
        manifest['world'] = world_name(previous['world'])
        manifest['snapshot_sha256'] = previous['snapshot_sha256']
    for result in results:
        name = result['id']
        shutil.copy2(work / 'export' / (name + '.mts'), output / (name + '.mts'))
        (output / (name + '.lua')).write_text('-- Generated by tools/workshop_export/export.py.\nreturn ' + lua({'metadata': result['metadata'], 'required_nodes': result['required_nodes']}) + '\n')
        record = {k: v for k, v in result.items() if k not in ('nodes', 'metadata')}
        record['snapshot_sha256'] = snapshot_sha
        if name in extras:
            record['extra'] = extras[name]
        records[name] = record
        print(name, result['size'], 'source', result['source_min'], result['source_max'])
    keep_derived(records, previous)
    manifest['buildings'] = list(records.values())
    for name, result in records.items():
        entries[name] = dict(result.get('extra', {}))
        entries[name].update({'path': args.path_prefix + name + '.mts', 'size': result['size'],
                              'entrance': result['entrance'], 'entrance_kind': result.get('entrance_kind', 'door'),
                              'data_path': args.path_prefix + name + '.lua'})
        if result.get('ground_offset'):
            entries[name]['ground_offset'] = result['ground_offset']
        if result.get('role'):
            entries[name]['role'] = result['role']
        if result.get('excluded_resident_beds'):
            entries[name]['excluded_resident_beds'] = result['excluded_resident_beds']
    (output / 'catalog.lua').write_text('-- Generated by tools/workshop_export/export.py.\nreturn ' + lua(entries) + '\n')
    (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print('Verified', sum(r['verified_nodes'] for r in results), 'nodes; workshop source was read only.')
    if args.validate:
        # Validate this checkout, even when a different towns version is installed.
        validation_mod = work / 'worldmods/towns'
        validation_mod.mkdir()
        for name in ('init.lua', 'mod.conf'):
            shutil.copy2(ROOT / name, validation_mod / name)
        for name in ('src', 'schematics'):
            shutil.copytree(ROOT / name, validation_mod / name)
        shutil.copy2(HELPER / 'validate.lua', helper / 'init.lua')
        (helper / 'mod.conf').write_text('name = workshop_export\ndepends = towns\n')
        with (work / 'world.mt').open('a') as config:
            config.write('\nload_mod_towns = worldmods/towns\n')
        with (work / 'capture.conf').open('a') as config:
            config.write('towns_export_repo = ' + str(validation_mod) + '\n')
        with (work / 'runtime-stdout.log').open('w') as log:
            process = subprocess.run([args.engine, '--server', '--world', str(work), '--gameid', 'mineclone2', '--config', str(work / 'capture.conf'), '--port', str(args.port), '--logfile', str(work / 'runtime.log')], stdout=log, stderr=subprocess.STDOUT, timeout=180)
        report = work / 'runtime-validation.json'
        if process.returncode or not report.exists():
            raise SystemExit('Runtime checks failed; inspect ' + str(work / 'runtime.log'))
        manifest['runtime_validation'] = json.loads(report.read_text())
        (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        print('Runtime checks:', manifest['runtime_validation'])


if __name__ == '__main__':
    main()
