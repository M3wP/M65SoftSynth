"""SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
Copyright (c) 2026 M3wP

All rights reserved pending commercial terms.  See LICENSE.
"""
"""Build every device flag combination and report what came out.

A guarded engine has to be checked as a MATRIX, not as a build.  Seven of the
eight device combinations are legal and each one is a different program; a
guard that breaks one of them assembles perfectly in the other six, and the one
it breaks is whichever nobody happened to try.

Run it after every routine, not at the end.  A combination that stops building
is cheapest to fix while it is still the last thing that changed.

    python tools/flagcheck.py
    python tools/flagcheck.py --prog delia

WHAT TO LOOK FOR, in order of how much it matters:

  ALL ON MUST NOT MOVE.  With every device in, the binary has to come out the
  same size it was before the flags existed.  A .if that changes a build it is
  not supposed to change is a mis-nested .endif, and this is the only thing
  that catches one.

  every legal combination has to assemble AND link.  An assembly error is a
  guard whose .endif is in the wrong place; a link error is a reference that
  survived into a build whose module is gone.

  all three off must FAIL, with the REQUIRES FEATURE message rather than a
  pile of undefined symbols.

The sizes are reported and deliberately not asserted against a table.  An
expected-bytes table goes stale the first time anybody adds a routine, and a
check that cries wolf is a check nobody reads - the build prints its own
FEATURES LIST instead, which cannot go stale because it IS the flags.
"""
import argparse
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CA65 = 'C:/cc65/bin/ca65'
CL65 = 'C:/cc65/bin/cl65'

DEVICES = ('DEF_DEV_SID', 'DEF_DEV_DAC', 'DEF_DEV_OPL')


def run(args):
    return subprocess.run(args, cwd=ROOT, capture_output=True, text=True)


def first_error(text):
    for line in text.split('\n'):
        if 'rror' in line:
            return line.strip()[:88]
    return (text.strip().split('\n') or [''])[0][:88]


def build(prog, combo, tmp):
    """Assemble and link one combination.  Returns (ok, size or message)."""
    obj = os.path.join(tmp, 'fc.o')
    prg = os.path.join(tmp, 'fc.prg')

    args = [CA65]
    for name, on in zip(DEVICES, combo):
        args += ['-D', '%s=%d' % (name, on)]
    args += ['-o', obj, 'src/%s.s' % prog]

    r = run(args)
    if r.returncode:
        return False, 'ASM   ' + first_error(r.stdout + r.stderr)

    r = run([CL65, '-t', 'none', '-C', 'src/m65.cfg', '-o', prg, obj])
    if r.returncode:
        return False, 'LINK  ' + first_error(r.stdout + r.stderr)

    return True, os.path.getsize(prg)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--prog', default='rene', choices=('rene', 'delia'),
                    help='which program to build the matrix for')
    a = ap.parse_args()

    tmp = os.path.join(ROOT, 'obj')
    if not os.path.isdir(tmp):
        os.makedirs(tmp)

    print('%s, every device combination\n' % a.prog)

    full = None
    bad = 0

    for s in (1, 0):
        for d in (1, 0):
            for o in (1, 0):
                combo = (s, d, o)
                names = ' '.join(n[-3:] for n, on in zip(DEVICES, combo) if on)
                label = names or '(none)'

                ok, what = build(a.prog, combo, tmp)

                if ok:
                    if combo == (1, 1, 1):
                        full = what
                        extra = ''
                    else:
                        extra = '   -%d' % (full - what) if full else ''
                    print('  ok    %-16s %7d bytes%s' % (label, what, extra))
                elif combo == (0, 0, 0):
                    #  The one that is SUPPOSED to fail, and it has to fail
                    #  by naming the feature rather than by not linking.
                    if 'REQUIRES FEATURE' in what:
                        print('  ok    %-16s refused: REQUIRES FEATURE'
                              % label)
                    else:
                        print('  WRONG %-16s failed, but not with REQUIRES '
                              'FEATURE:' % label)
                        print('        %s' % what)
                        bad += 1
                else:
                    print('  FAIL  %-16s %s' % (label, what))
                    bad += 1

    print()
    if full:
        print('  all devices in: %d bytes - this number must not move when a'
              % full)
        print('  guard is added or the .endif is in the wrong place')
    else:
        print('  ALL DEVICES IN DID NOT BUILD, which is the only one that'
              ' always must')
        bad += 1

    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
