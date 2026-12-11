#!/usr/bin/env python3
"""Verify wall_postern_nostairs against wall_postern (#479).

Asserts that the new schematic equals the old one with the x=0 column removed
at every retained position (name, param1, param2), that the y-slice
probabilities match, that no stair-flight deepslate remains, and that the
sidecar metadata and required_nodes follow the same shift.

Run from anywhere:  python3 tools/issue479_nostairs/verify.py
"""
from pathlib import Path
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import reimport  # noqa: E402

TEMPLATES = ROOT / 'schematics/templates'
OLD = TEMPLATES / 'wall_postern'
NEW = TEMPLATES / 'wall_postern_nostairs'
DROPPED_X = 0

DUMP = r'''
local t = dofile(os.getenv("SIDECAR"))
for _, m in ipairs(t.metadata) do
  local f = {}
  for k, v in pairs(m.fields or {}) do f[#f + 1] = k .. "=" .. v end
  table.sort(f)
  print(table.concat({"meta", m.name, m.offset.x, m.offset.y, m.offset.z, table.concat(f, ";"), tostring(m.inventory)}, "|"))
end
for _, n in ipairs(t.required_nodes) do print("req|" .. n) end
'''


def sidecar(path):
    """Return (metadata tuples of name, x, y, z, fields, inventory) and required_nodes from a .lua sidecar."""
    out = subprocess.run(['lua5.1', '-e', DUMP], env=dict(os.environ, SIDECAR=str(path)),
                         capture_output=True, text=True, check=True).stdout.splitlines()
    meta = [tuple(line.split('|')[1:]) for line in out if line.startswith('meta|')]
    req = [line.split('|', 1)[1] for line in out if line.startswith('req|')]
    return meta, req


def check(label, ok, failures):
    print(('ok   ' if ok else 'FAIL ') + label)
    if not ok:
        failures.append(label)


def main():
    old = reimport.read_mts(OLD.with_suffix('.mts'))
    new = reimport.read_mts(NEW.with_suffix('.mts'))
    failures = []
    sx, sy, sz = old['size']
    kept = [x for x in range(sx) if x != DROPPED_X]
    check('new size is old size minus the dropped column', new['size'] == (len(kept), sy, sz), failures)

    mismatch = []
    for z in range(sz):
        for y in range(sy):
            for nx, ox in enumerate(kept):
                i_old = ox + sx * (y + sy * z)
                i_new = nx + len(kept) * (y + sy * z)
                if (old['names'][i_old], old['param1'][i_old], old['param2'][i_old]) != \
                        (new['names'][i_new], new['param1'][i_new], new['param2'][i_new]):
                    mismatch.append((ox, y, z))
    check('every retained node matches old (name, param1, param2) at x-1', not mismatch, failures)
    check('y-slice probabilities match old', new['slice_probs'] == old['slice_probs'], failures)
    check('no deepslate nodes remain', not any('deepslate' in n for n in new['names']), failures)

    dropped = {}
    for z in range(sz):
        for y in range(sy):
            n = old['names'][DROPPED_X + sx * (y + sy * z)]
            if n != 'air':
                dropped.setdefault(n, []).append((DROPPED_X, y, z))
    print('info dropped column non-air nodes:')
    for n in sorted(dropped):
        print('     %s x%d' % (n, len(dropped[n])))
    stair_nodes = sum(len(v) for k, v in dropped.items() if 'deepslate' in k)
    check('dropped column holds only deepslate and ground besides air',
          all('deepslate' in k or k in ('mcl_core:dirt', 'mcl_core:dirt_with_grass', 'mcl_core:gravel') for k in dropped),
          failures)

    old_meta, old_req = sidecar(OLD.with_suffix('.lua'))
    new_meta, new_req = sidecar(NEW.with_suffix('.lua'))
    expected_meta = []
    for name, x, y, z, fields, inv in old_meta:
        expected_meta.append((name, str(int(x) - 1), y, z, fields, inv))
    check('sidecar metadata is non-empty and equals old with x shifted by -1',
          len(old_meta) == 4 and new_meta == expected_meta, failures)
    non_air = sorted(set(new['names']) - {'air'})
    check('required_nodes equals sorted non-air names of the new schematic', new_req == non_air, failures)
    check('required_nodes is old minus the dropped deepslate nodes',
          new_req == [n for n in old_req if 'deepslate' not in n], failures)

    print('result: %s' % ('PASS' if not failures else 'FAIL (%d)' % len(failures)))
    print('stair-flight deepslate nodes in old x=0 column: %d' % stair_nodes)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
