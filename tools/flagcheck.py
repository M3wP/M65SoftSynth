"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build every flag combination that is worth building and report what came out.

A guarded engine has to be checked as a MATRIX, not as a build.  Seven of the
eight device combinations are legal and each one is a different program; a
guard that breaks one of them assembles perfectly in the other six, and the one
it breaks is whichever nobody happened to try.

Run it after every routine, not at the end.  A combination that stops building
is cheapest to fix while it is still the last thing that changed.

    python tools/flagcheck.py                 the device matrix
    python tools/flagcheck.py --effects       the effect flags
    python tools/flagcheck.py --all --prog delia

WHAT TO LOOK FOR, in order of how much it matters:

  ALL ON MUST NOT MOVE.  With every device and every effect in, the binary has
  to come out the size it was before the flags existed.  A .if that changes a
  build it is not supposed to change is a mis-nested .endif, and this is the
  only thing that catches one.

  every legal combination has to assemble AND link.  An assembly error is a
  guard whose .endif is in the wrong place; a link error is a reference that
  survived into a build whose module is gone.

  an illegal combination has to FAIL, with the REQUIRES FEATURE message rather
  than a pile of undefined symbols.

WHY THE EFFECT MODE IS NOT A MATRIX.  Thirteen effect flags is 8,192
combinations and eight device combinations on top of that, which is not a thing
to enumerate.  Four groups catch what a full sweep would:

  all on                      the mis-nested .endif
  each effect off ALONE       a dangling reference, in the one build it exists
  all effects off, per device where every fall-through bug converges, and the
                              build an embedder actually wants
  device-only effect, device off  must refuse by NAME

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

#  Every requested effect flag.  The derived three - PITCH, MODCLK and
#  PULSECLK - are deliberately absent: they are computed in austin.s and
#  passing one on the command line would be asking for a layer with nothing
#  above it.
EFFECTS = (
    'DEF_EFF_BEND', 'DEF_EFF_PORTA', 'DEF_EFF_VIB',
    'DEF_EFF_FILTER', 'DEF_EFF_WAVTBL', 'DEF_EFF_PLSTBL',
    'DEF_EFF_DACENV', 'DEF_EFF_PAN', 'DEF_EFF_LOOPSUP',
    'DEF_EFF_EXPR', 'DEF_EFF_PEDAL', 'DEF_EFF_LEGATO', 'DEF_EFF_ENVCC',
)

#  Which device each effect cannot live without.  These are the combinations
#  that must be REFUSED, and refused by naming the feature rather than by
#  failing to link.
NEEDS = {
    'DEF_EFF_FILTER': 'DEF_DEV_SID',
    'DEF_EFF_WAVTBL': 'DEF_DEV_SID',
    'DEF_EFF_PLSTBL': 'DEF_DEV_SID',
    'DEF_EFF_DACENV': 'DEF_DEV_DAC',
    'DEF_EFF_LOOPSUP': 'DEF_DEV_DAC',
    'DEF_EFF_PAN': 'DEF_DEV_DAC',
}


def run(args):
    return subprocess.run(args, cwd=ROOT, capture_output=True, text=True)


def first_error(text):
    for line in text.split('\n'):
        if 'rror' in line:
            return line.strip()[:120]
    return (text.strip().split('\n') or [''])[0][:88]


def build(prog, defs, tmp):
    """Assemble and link one combination.  defs is {FLAG: 0 or 1}; anything
    not named keeps whatever austin.s declares.  Returns (ok, size or why)."""
    obj = os.path.join(tmp, 'fc.o')
    prg = os.path.join(tmp, 'fc.prg')

    args = [CA65]
    for name in sorted(defs):
        args += ['-D', '%s=%d' % (name, defs[name])]
    args += ['-o', obj, 'src/%s.s' % prog]

    r = run(args)
    if r.returncode:
        return False, 'ASM   ' + first_error(r.stdout + r.stderr)

    r = run([CL65, '-t', 'none', '-C', 'src/m65.cfg', '-o', prg, obj])
    if r.returncode:
        return False, 'LINK  ' + first_error(r.stdout + r.stderr)

    return True, os.path.getsize(prg)


class Report(object):
    """Counts what went wrong and remembers the all-on size, which every
    saving is quoted against."""

    def __init__(self):
        self.bad = 0
        self.full = None

    def ok(self, label, size, note=''):
        extra = ''
        if self.full is not None and size != self.full:
            extra = '   -%d' % (self.full - size)
        print('  ok    %-30s %7d bytes%s%s' % (label, size, extra, note))

    def fail(self, label, why):
        print('  FAIL  %-30s %s' % (label, why))
        self.bad += 1


def devices(prog, tmp, rep):
    """The original matrix: every device combination, all effects in."""
    print('%s, every device combination\n' % prog)

    for s in (1, 0):
        for d in (1, 0):
            for o in (1, 0):
                combo = (s, d, o)
                defs = dict(zip(DEVICES, combo))

                #  An effect whose device has gone has to go with it, or the
                #  build refuses for a reason this group is not testing.
                for eff, dev in NEEDS.items():
                    if not defs[dev]:
                        defs[eff] = 0

                names = ' '.join(n[-3:] for n, on in zip(DEVICES, combo) if on)
                label = names or '(none)'

                ok, what = build(prog, defs, tmp)

                if ok:
                    if combo == (1, 1, 1):
                        rep.full = what
                    rep.ok(label, what)
                elif combo == (0, 0, 0):
                    #  The one that is SUPPOSED to fail, and it has to fail
                    #  by naming the feature rather than by not linking.
                    if 'REQUIRES FEATURE' in what:
                        print('  ok    %-30s refused: REQUIRES FEATURE'
                              % label)
                    else:
                        rep.fail(label, 'failed, but not with REQUIRES '
                                        'FEATURE: %s' % what)
                else:
                    rep.fail(label, what)

    print()
    if rep.full:
        print('  all devices in: %d bytes - this number must not move when a'
              % rep.full)
        print('  guard is added or the .endif is in the wrong place')
    else:
        print('  ALL DEVICES IN DID NOT BUILD, which is the only one that'
              ' always must')
        rep.bad += 1


def effects(prog, tmp, rep):
    """The four groups that catch what a 8,192 way sweep would."""
    print('\n%s, effect flags\n' % prog)

    if rep.full is None:
        ok, what = build(prog, {}, tmp)
        if not ok:
            rep.fail('all on', what)
            return
        rep.full = what
        rep.ok('all on', what)

    print('\n  each effect off alone:\n')
    for eff in EFFECTS:
        ok, what = build(prog, {eff: 0}, tmp)
        if ok:
            rep.ok('no ' + eff[8:].lower(), what)
        else:
            rep.fail('no ' + eff[8:].lower(), what)

    print('\n  all effects off, per device combination:\n')
    off = dict((e, 0) for e in EFFECTS)
    for s in (1, 0):
        for d in (1, 0):
            for o in (1, 0):
                combo = (s, d, o)
                if combo == (0, 0, 0):
                    continue

                defs = dict(off)
                defs.update(zip(DEVICES, combo))

                label = ' '.join(n[-3:] for n, on in zip(DEVICES, combo) if on)

                ok, what = build(prog, defs, tmp)
                if ok:
                    rep.ok(label + ', bare', what)
                else:
                    rep.fail(label + ', bare', what)

    print('\n  a device-only effect with its device off, which must refuse:\n')
    for eff, dev in sorted(NEEDS.items()):
        defs = dict((e, 0) for e in NEEDS if NEEDS[e] == dev)
        defs[eff] = 1
        defs[dev] = 0

        label = '%s without %s' % (eff[8:].lower(), dev[-3:])

        ok, what = build(prog, defs, tmp)
        if ok:
            rep.fail(label, 'BUILT, and it must not have')
        elif 'REQUIRES FEATURE' in what:
            print('  ok    %-30s refused: REQUIRES FEATURE' % label)
        else:
            rep.fail(label, 'failed, but not with REQUIRES FEATURE: %s' % what)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--prog', default='rene', choices=('rene', 'delia'),
                    help='which program to build the matrix for')
    ap.add_argument('--effects', action='store_true',
                    help='the effect groups instead of the device matrix')
    ap.add_argument('--all', action='store_true',
                    help='both')
    a = ap.parse_args()

    tmp = os.path.join(ROOT, 'obj')
    if not os.path.isdir(tmp):
        os.makedirs(tmp)

    rep = Report()

    if a.all or not a.effects:
        devices(a.prog, tmp, rep)
    if a.all or a.effects:
        effects(a.prog, tmp, rep)

    return 1 if rep.bad else 0


if __name__ == '__main__':
    sys.exit(main())
