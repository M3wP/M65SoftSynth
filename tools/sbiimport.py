"""SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
Copyright (c) 2026 M3wP

All rights reserved pending commercial terms.  See LICENSE.
"""
"""Read AdLib SBI instruments and turn them into M65B OPL patch records.

WHY THIS EXISTS.  The only OPL patch that fits our format today is the
hard coded sine in herbie.s, and one sine cannot exercise velocity, rhythm
mode, the four waveforms, feedback or the loader.  Importing a few hundred
real instruments is an afternoon where authoring twenty by hand is a week
of an editor that is not built yet.

It also tests the format far harder than we can.  Data somebody else made,
to a spec we did not write, finds assumptions that data made to fit never
would - which is what --report is for.

    python tools/sbiimport.py --report patches/
    python tools/sbiimport.py -o bank.m65b patches/*.sbi

NOTHING IMPORTED EVER SHIPS.  Not "check the licence first" - the rule is
that this project distributes no patch it did not build, and no SBI at all,
because our own format is what this tool exists to produce and we never
need theirs on the far side of it.

That is stricter than checking, deliberately.  The collections that call
themselves free are labelled that way because nobody checked rather than
because anybody cleared them, the ones bundled with trackers and VSTs
included, and a rule needing no judgement at distribution time cannot have
the judgement go wrong.

Put them in test/_sbi/, which .gitignore keeps out of git entirely -
untracked is the only guard that cannot be forgotten.  mkdistro excludes
_sbi and the .sbi and .bnk extensions as well, for anything that got
committed by accident.

THE FORMAT.  An SBI is 52 bytes: a four byte signature, a 32 byte name,
eleven register bytes, and five extended bytes that are frequently unset
or junk.  The register bytes are INTERLEAVED - modulator, carrier,
modulator, carrier - where our record groups each operator's five
together, so importing de-interleaves.  See doc/OPL.md, "The record".
"""
import os
import re
import sys
import glob
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mkbank import rec, meta8, chunk                     # noqa: E402

#  The OPL patch record type, mirroring the device map's class nibble:
#  $10 voice, $20 sample, $30 OPL.  See DELIA.md.
VAL_OTYP = 0x30

SBI_SIG = b'SBI\x1a'
SBI_LEN = 52

#  Where the eleven register bytes sit, interleaved.
OFF_20, OFF_40, OFF_60, OFF_80, OFF_E0 = 36, 38, 40, 42, 44
OFF_C0 = 46

#  The extended five.  Present in the AdLib bank variant, absent or junk
#  in plenty of files that still call themselves SBI - so nothing here is
#  trusted without a sanity test.
OFF_PERC, OFF_TRANS, OFF_PNOTE = 47, 48, 49

#  Our record, from doc/OPL.md.
ROLE_MELODIC = 0x00
ROLES = {0: 'melodic', 1: 'BD', 2: 'SD', 3: 'TOM', 4: 'TC', 5: 'HH'}

#  The AdLib bank's percussion numbering is by hardware channel and
#  operator, not by our role byte, so it has to be translated rather than
#  copied.  6 is the bass drum's channel; 7 and 8 carry two voices each.
PERC_FROM_SBI = {6: 1, 7: 2, 8: 3, 9: 4, 10: 5}


class Patch(object):
    def __init__(self, path, raw):
        self.path = path
        self.name = raw[4:36].split(b'\x00')[0].decode('latin-1',
                                                       'replace').strip()
        if not self.name:
            self.name = os.path.splitext(os.path.basename(path))[0]

        self.mod = [raw[OFF_20], raw[OFF_40], raw[OFF_60],
                    raw[OFF_80], raw[OFF_E0]]
        self.car = [raw[OFF_20 + 1], raw[OFF_40 + 1], raw[OFF_60 + 1],
                    raw[OFF_80 + 1], raw[OFF_E0 + 1]]
        self.c0 = raw[OFF_C0]
        self.ext = raw[OFF_PERC:OFF_PERC + 5]

        self.notes = []
        self.role = ROLE_MELODIC
        self.transpose = 0
        self.fixed = 0
        self._extended(raw)
        self._check()

    def _extended(self, raw):
        """The last five bytes, believed only where they look sane.

        Refusing junk quietly would be worse than ignoring it: a
        transpose of -93 semitones from a byte that was never a transpose
        puts an instrument three octaves out and looks like our bug.
        """
        perc = raw[OFF_PERC]
        if perc in PERC_FROM_SBI:
            self.role = PERC_FROM_SBI[perc]
        elif perc not in (0,):
            self.notes.append('extended byte 47 is %d, not a percussion '
                              'voice - ignored' % perc)

        t = raw[OFF_TRANS]
        t = t - 256 if t > 127 else t
        if -36 <= t <= 36:
            self.transpose = t
        elif t:
            self.notes.append('extended transpose %+d is out of any '
                              'plausible range - ignored' % t)

        n = raw[OFF_PNOTE]
        if self.role != ROLE_MELODIC and 0 < n < 128:
            self.fixed = n

    def _check(self):
        """What the format cannot carry, said out loud."""
        for who, ops in (('modulator', self.mod), ('carrier', self.car)):
            ws = ops[4]
            if ws & 0xFC:
                self.notes.append('%s waveform byte is $%02X - bits above '
                                  'the low two are OPL3 and truncate to %d '
                                  'here' % (who, ws, ws & 0x03))
            elif ws & 0x03 > 3:
                pass

        if self.c0 & 0xF0:
            self.notes.append('$C0 high nibble is $%X - OPL3 output enables, '
                              'ignored by this core and not stored'
                              % (self.c0 >> 4))

    @property
    def ratio(self):
        return (self.mod[0] & 0x0F, self.car[0] & 0x0F)

    @property
    def additive(self):
        return bool(self.c0 & 0x01)

    def record(self):
        """The sixteen bytes of doc/OPL.md's layout."""
        body = bytes([self.fixed & 0x7F,
                      0x00,                      # fine tune, none from SBI
                      self.c0 & 0x0F])           # driver ORs $F0
        body += bytes(self.mod)
        body += bytes(self.car)
        body += bytes([self.role,
                       self.transpose & 0xFF,
                       0x00])
        assert len(body) == 16, len(body)
        return body


def load(path):
    raw = open(path, 'rb').read()
    if len(raw) < SBI_LEN:
        raise ValueError('%s is %d bytes, an SBI is %d'
                         % (path, len(raw), SBI_LEN))
    if raw[:4] != SBI_SIG:
        raise ValueError('%s does not start with the SBI signature'
                         % path)
    return Patch(path, raw)


def gather(args):
    paths = []
    for a in args:
        if os.path.isdir(a):
            paths += sorted(glob.glob(os.path.join(a, '*.[sS][bB][iI]')))
        else:
            paths += sorted(glob.glob(a)) or [a]
    return paths


def report(patches, bad):
    print('%d read, %d refused' % (len(patches), len(bad)))
    if bad:
        print()
        for path, why in bad:
            print('  refused  %s' % why)

    roles = {}
    algs = {'FM': 0, 'additive': 0}
    ratios = {}
    waves = [0, 0, 0, 0]
    opl3 = 0
    noted = 0

    for p in patches:
        roles[p.role] = roles.get(p.role, 0) + 1
        algs['additive' if p.additive else 'FM'] += 1
        ratios[p.ratio] = ratios.get(p.ratio, 0) + 1
        for ops in (p.mod, p.car):
            waves[ops[4] & 0x03] += 1
            if ops[4] & 0xFC:
                opl3 += 1
        if p.notes:
            noted += 1

    print()
    print('roles      ' + ', '.join('%s %d' % (ROLES[k], v)
                                    for k, v in sorted(roles.items())))
    print('algorithm  FM %d, additive %d' % (algs['FM'], algs['additive']))
    print('waveforms  sine %d, half %d, abs %d, quarter %d'
          % tuple(waves))
    if opl3:
        print('           %d operators carry OPL3 waveform bits that '
              'truncate here' % opl3)

    print()
    print('the ten commonest modulator:carrier ratios -')
    for (m, c), n in sorted(ratios.items(), key=lambda kv: -kv[1])[:10]:
        print('  %2d:%-2d  %4d' % (m, c, n))

    if noted:
        print()
        print('%d patches had something worth saying:' % noted)
        for p in patches:
            for n in p.notes:
                print('  %-24s %s' % (p.name[:24], n))


def main():
    ap = argparse.ArgumentParser(
        description='Import AdLib SBI instruments as M65B OPL records.')
    ap.add_argument('paths', nargs='+',
                    help='.sbi files, globs, or directories')
    ap.add_argument('-o', '--out', help='write an M65B chunk here')
    ap.add_argument('--report', action='store_true',
                    help='describe the collection instead of writing it')
    ap.add_argument('--first', type=int, default=None,
                    help='take only the first N, for a test bank')
    a = ap.parse_args()

    patches, bad = [], []
    for path in gather(a.paths):
        try:
            patches.append(load(path))
        except (ValueError, IndexError) as e:
            bad.append((path, str(e)))

    if a.first:
        patches = patches[:a.first]

    if a.report or not a.out:
        report(patches, bad)
        if not a.out:
            return

    if len(patches) > 32:
        print('note: %d patches, and benitoAcceptPBPage masks the index to '
              '31 today - only the first 32 will be reachable'
              % len(patches))

    body = b''.join(rec(VAL_OTYP, i, 0, meta8(p.name) + p.record())
                    for i, p in enumerate(patches))
    open(a.out, 'wb').write(chunk(b'M65B', body))
    print('wrote %s, %d patches, %d bytes'
          % (a.out, len(patches), len(body)))


if __name__ == '__main__':
    main()
