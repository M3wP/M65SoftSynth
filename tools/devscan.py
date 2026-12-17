"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Every place the engine branches on which device a channel drives.

    python tools/devscan.py            # the inventory
    python tools/devscan.py --strict   # exit 1 on an undocumented one

This exists for the build flag work.  A device flag has to cut a branch
out of each of these sites, and the failure mode is quiet: a removed
branch that falls through instead of leaving does not fail to build, it
plays the wrong thing.

THE RULE, and it is narrower than it first looks.  When a device is
flagged out, no channel can be mapped to it, so a chain that reaches the
missing device by elimination is simply never reached.  What matters is
the other direction:

    the device reached BY ELIMINATION is the one that cannot be
    flagged out without editing the site

Because that device has no test of its own - its arm is what the chain
falls into - so removing the arm leaves the fall-through running
whichever arm happens to sit next.  Every device that IS named can be
removed with its own CMP/BEQ pair and nothing else moves.

Three shapes come out of the source and only one needs care:

  guard       one device tested, the other path shared code.
              benitoSetChanMap asking "is this a SID voice, or is the
              index flat"; _benitoBindVoices filtering its loop; the
              mod wheel letting the DAC skip the PERKEY check.  Drop
              either device and each still reads correctly.

  complete    every device named, no match leaves.  Any one of them
              can be flagged out on its own.

  ELIMINATES  devices named and one more reached by falling past
              them.  These are the sites to edit, and each must carry
              a ;DEVSCAN: note in the source saying what a flag does
              there.  --strict fails on one that does not, so a new
              chain cannot arrive undocumented.

CASCADES COUNT AS ONE CHAIN.  _benitoChanDev tests SID, runs its arm,
and sends the rest to @tstdac, which tests DAC and sends the rest to
@tstopl.  Read as three chains that is two false alarms; followed
through each no-match target it is one chain naming all three and
leaving.  The first cut of this tool did the former and cried wolf about
six sites, which is how a checker gets ignored.
"""

import argparse
import os
import re
import sys


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FILES = ('src/benito.s', 'src/robbie.s', 'src/amy.s', 'src/herbie.s',
         'src/rene.s', 'src/delia.s')

CMP = re.compile(
        r'^\s+(?:CMP|CPX|CPY)\s+#VAL_BEN_DEV_(SID|DAC|OPL)\s*(?:;.*)?$')
BRA = re.compile(r'^\s+(L?B(?:EQ|NE))\s+(\S+?)\s*(?:;.*)?$')
TOP = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*):')
CHEAP = re.compile(r'^(@[A-Za-z0-9_]+):')
NOTE = re.compile(r';\s*DEVSCAN:')

ALL = ('SID', 'DAC', 'OPL')

#	How far above a chain to look for its ;DEVSCAN: note.  The comment
#	blocks in this source run long.
NOTE_REACH = 30


def read(rel):
    path = os.path.join(ROOT, rel)
    return open(path, 'rb').read().decode('utf-8').replace(
            '\r\n', '\n').split('\n')


def skip_fluff(lines, i):
    while i < len(lines) and (not lines[i].strip()
                              or lines[i].lstrip().startswith(';')):
        i += 1
    return i


def chain_at(lines, i):
    """The compare/branch pairs starting at line i, or None."""
    pairs = []
    while i < len(lines):
        m = CMP.match(lines[i])
        if not m:
            break
        j = skip_fluff(lines, i + 1)
        b = BRA.match(lines[j]) if j < len(lines) else None
        if not b:
            break
        pairs.append((m.group(1), b.group(1), b.group(2)))
        i = skip_fluff(lines, j + 1)
    return (pairs, i) if pairs else (None, i)


def scan(rel):
    lines = read(rel)

    tops = {}
    cheap = {}
    routine = '(file scope)'
    for n, line in enumerate(lines):
        m = TOP.match(line)
        if m:
            routine = m.group(1)
            tops[n] = routine
            continue
        m = CHEAP.match(line)
        if m:
            cheap[(routine, m.group(1))] = n

    order = sorted(tops)

    def routine_at(n):
        best = '(file scope)'
        for k in order:
            if k <= n:
                best = tops[k]
            else:
                break
        return best

    out = []
    consumed = set()
    n = 0
    while n < len(lines):
        if n in consumed or not CMP.match(lines[n]):
            n += 1
            continue

        rout = routine_at(n)
        start = n
        tested = []
        seen = set()
        here = n

        while True:
            pairs, after = chain_at(lines, here)
            if not pairs:
                break
            for k in range(here, after):
                consumed.add(k)
            for dev, _, _ in pairs:
                if dev not in tested:
                    tested.append(dev)

            dev, op, tgt = pairs[-1]
            if not op.endswith('NE'):
                nomatch, falls = '(the code below)', True
                break

            nomatch, falls = tgt, False
            nxt = cheap.get((rout, tgt))
            if nxt is None or nxt in seen:
                break
            seen.add(nxt)
            probe = skip_fluff(lines, nxt + 1)
            if probe >= len(lines) or not CMP.match(lines[probe]):
                break
            here = probe

        missing = [d for d in ALL if d not in tested]
        if len(tested) < 2:
            verdict = 'guard'
        elif not missing:
            #  Every device named, so whatever falls past all three is
            #  VAL_BEN_DEV_NONE and not a device arm at all.  It does not
            #  matter whether the last branch was BEQ or BNE.
            verdict = 'complete'
        else:
            verdict = 'ELIMINATES'

        noted = any(NOTE.search(lines[k])
                    for k in range(max(0, start - NOTE_REACH), start + 1))

        out.append({'file': rel, 'line': start + 1, 'routine': rout,
                    'tested': tested, 'missing': missing, 'noted': noted,
                    'nomatch': nomatch, 'verdict': verdict})
        n = max(n + 1, here)

    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--strict', action='store_true',
                    help='exit 1 on an ELIMINATES chain with no ;DEVSCAN: note')
    args = ap.parse_args()

    rows = []
    for rel in FILES:
        rows += scan(rel)

    print('== device dispatch, %d chains ==' % len(rows))
    print()
    for r in rows:
        mark = '' if r['verdict'] != 'ELIMINATES' else (
                '  [noted]' if r['noted'] else '  [NO NOTE]')
        print('  %-10s %s:%-5d %-20s %-16s no match -> %s%s'
              % (r['verdict'], r['file'], r['line'], r['routine'],
                 '/'.join(r['tested']), r['nomatch'], mark))

    guard = [r for r in rows if r['verdict'] == 'guard']
    done = [r for r in rows if r['verdict'] == 'complete']
    elim = [r for r in rows if r['verdict'] == 'ELIMINATES']
    undoc = [r for r in elim if not r['noted']]

    print()
    print('  guard      %2d   one device tested, the other path is shared'
          % len(guard))
    print('  complete   %2d   every device named; any one can be flagged out'
          % len(done))
    print('  ELIMINATES %2d   a device reached by falling past the others'
          % len(elim))

    if elim:
        print()
        print('The device reached by elimination is the one that cannot be')
        print('flagged out without editing the site:')
        print()
        for r in elim:
            print('  %s:%d  %s' % (r['file'], r['line'], r['routine']))
            print('      names %s; %s falls through%s'
                  % ('/'.join(r['tested']),
                     '/'.join(r['missing']) or 'the last arm',
                     '' if r['noted'] else '   <-- NO ;DEVSCAN: NOTE'))

    if undoc:
        print()
        print('%d chain(s) reach a device by elimination and say nothing'
              ' about it.' % len(undoc))
        print('Put a ;DEVSCAN: note above each saying what a flag does there.')

    return 1 if (args.strict and undoc) else 0


if __name__ == '__main__':
    sys.exit(main())
