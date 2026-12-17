"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Check the OPL F-number table and the pitch arithmetic that reads it,
against the table actually present in src/herbie.s.

Three jobs.

It CHECKS the table: twelve entries, all inside the ten bit field, A where
the constant says it is, and each one's cents error against equal
temperament anchored on A.

It MODELS _herbieFreq exactly - the subtract, the divide-by-twelve loop, the
block cap - for every MIDI note, and says what each one actually sounds at.

And it models the INTERPOLATED bend that doc/OPL.md specifies and herbie
does not implement yet, across every note against every offset, because that
is where the design's one real hazard lives: entry 0 doubled is 1046, which
does NOT fit ten bits, so the normalise at $400 has to fire.  It only ever
fires on a deep bend near the top of an octave, which is exactly the kind of
thing that tests clean and fails in a piece of music.

With --rate it regenerates the table for a different measured sample rate,
so a re-measurement is one command rather than an afternoon.

    python tools/oplcheck.py
    python tools/oplcheck.py --rate 49124
"""
import re
import math
import argparse

SRC = open('C:/Projects/_M65/SoftSynth/src/herbie.s',
           'rb').read().decode('latin-1')

NAMES = ['G', 'G#', 'A', 'A#', 'B', 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#']

#	Index of A within the table.  It starts on G, so A is two up.
IA = 2

#	The F-number field is ten bits, and the block field three.
FNMAX = 0x3FF
BLKMAX_FIELD = 7


def grab(label, nxt=None):
    """Everything under `label`, up to the next top level label.

    `nxt` is accepted and ignored.  It used to be the anchor, which tied
    every table to whatever happened to be declared after it - and when
    the device split moved those neighbours into other files, str.split
    quietly returned the whole rest of the file rather than failing.
    """
    body = SRC.split(label + ':', 1)[1]
    m = re.search(r'^[A-Za-z_][A-Za-z0-9_]*:', body, re.M)
    return body[:m.start()] if m else body


def const(name):
    m = re.search(r'^%s\s*=\s*(\$?[0-9A-Fa-f]+)' % name, SRC, re.M)
    v = m.group(1)
    return int(v[1:], 16) if v.startswith('$') else int(v)


def cents(got, want):
    return 1200.0 * math.log2(got / want)


# ---- the table, as the assembler will see it ----
TBL = [int(x, 16) for x in
       re.findall(r'\$([0-9A-Fa-f]{3})', grab('valHrbFreq', 'valHrbA0'))]

NOTEOF = const('VAL_HRB_NOTEOF')
ANOM = const('VAL_HRB_ANOM')
BLKMAX = const('VAL_HRB_BLKMAX')
TA4 = const('VAL_HRB_TESTA4')
TA3 = const('VAL_HRB_TESTA3')

fail = []


def check(cond, msg):
    if not cond:
        fail.append(msg)
        print('  ** FAIL  ' + msg)


print('== the table in src/herbie.s ==')
check(len(TBL) == 12, 'table has %d entries, wanted 12' % len(TBL))
check(TBL[IA] == ANOM,
      'A is %d but VAL_HRB_ANOM says %d' % (TBL[IA], ANOM))

#	fs falls out of A.  A4 is index 2 at block 4, so 440 * 2^(20-4).
FS = 440.0 * (1 << 16) / TBL[IA]
print('  A = %d  ->  fs = %.2f Hz   (an AdLib card ran at 49715.90)' %
      (TBL[IA], FS))
print('  that is %+.2f cents from the AdLib rate' % cents(FS, 49715.90278))
print()

worst = 0.0
for i, v in enumerate(TBL):
    want = TBL[IA] * 2.0 ** ((i - IA) / 12.0)
    e = cents(v, want)
    worst = max(worst, abs(e))
    print('  %-2s %5d  $%03X  %+6.2f cents' % (NAMES[i], v, v, e))
    check(0 < v <= FNMAX, '%s = %d is outside the ten bit field' % (NAMES[i], v))
print('  worst entry %.2f cents' % worst)
check(worst < 2.0, 'an entry is more than 2 cents out')

#	Monotonic, or two notes collide.
check(all(TBL[i] < TBL[i + 1] for i in range(11)), 'table is not ascending')

#	The wrap.  This is the one that matters for bend.
print()
print('  wrap: entry above %s (%d) is 2 x %s = %d' %
      (NAMES[11], TBL[11], NAMES[0], 2 * TBL[0]))
if 2 * TBL[0] > FNMAX:
    print('  -> %d does NOT fit ten bits, so the interpolation MUST '
          'normalise' % (2 * TBL[0]))
    print('     (reach $400, halve, step the block - doc/OPL.md)')
check(2 * TBL[0] > TBL[11], 'the wrap value is below the top entry')


# ---- _herbieFreq, modelled instruction for instruction ----
def herbie_freq(note, adj=0):
    """Returns (fnum, block) or None where the note is off the bottom."""
    a = note - NOTEOF
    if a < 0:
        a = 0
    blk = 0
    while a >= 12:
        a -= 12
        blk += 1
    if blk > BLKMAX:
        blk = BLKMAX
    fn = TBL[a] + adj
    #	the clamp herbie applies, not a wrap
    if fn < 0:
        fn = 0
    elif fn > FNMAX:
        fn = FNMAX
    return fn, blk


def sounds(fn, blk):
    return fn * FS / float(1 << (20 - blk))


print()
print('== _herbieFreq across the keyboard ==')
worstn = 0.0
worstat = None
lo = NOTEOF
hi = NOTEOF + 12 * (BLKMAX + 1) - 1
for n in range(lo, hi + 1):
    fn, blk = herbie_freq(n)
    got = sounds(fn, blk)
    want = 440.0 * 2.0 ** ((n - 69) / 12.0)
    e = abs(cents(got, want))
    if e > worstn:
        worstn, worstat = e, n
print('  MIDI %d to %d, worst %.2f cents at note %d' %
      (lo, hi, worstn, worstat))
check(worstn < 2.0, 'a note is more than 2 cents out')

for n, label in ((TA4, 'A4, the anchor'), (TA3, 'A3, the second test note')):
    fn, blk = herbie_freq(n)
    got = sounds(fn, blk)
    want = 440.0 * 2.0 ** ((n - 69) / 12.0)
    print('  note %3d  fnum %4d  block %d  ->  %8.3f Hz  (%+.2f cents)  %s' %
          (n, fn, blk, got, cents(got, want), label))
    check(abs(cents(got, want)) < 1.0, 'note %d is off' % n)

#	Both test notes must be the same entry one block apart, or the
#	single constant herbieShow divides by is wrong.
f4, b4 = herbie_freq(TA4)
f3, b3 = herbie_freq(TA3)
check(f4 == f3 and b4 == b3 + 1,
      'the two test notes are not one block apart on the same entry')
print('  both test notes use fnum %d, blocks %d and %d - so herbieShow\'s '
      'single\n  constant 440 * 65536 = %d is right for either' %
      (f4, b3, b4, 440 * 65536))

#	Below the table, herbie clamps rather than wrapping.
fn, blk = herbie_freq(0)
check((fn, blk) == (TBL[0], 0), 'note 0 does not clamp to the bottom entry')
print('  below MIDI %d it clamps to fnum %d block 0, it does not wrap' %
      (NOTEOF, TBL[0]))


# ---- the interpolated bend doc/OPL.md specifies ----
def interp(note, off256):
    """Bend by off256 in 256ths of a semitone, per doc/OPL.md: the integer
    part picks the entry, the fraction interpolates toward the next, using
    twice entry 0 as the entry above the top, then normalise into ten bits
    by halving and stepping the block."""
    total = (note - NOTEOF) * 256 + off256
    if total < 0:
        total = 0
    semis, frac = divmod(total, 256)
    blk, idx = divmod(semis, 12)

    a = TBL[idx]
    b = 2 * TBL[0] if idx == 11 else TBL[idx + 1]
    fn = a + ((b - a) * frac) // 256

    while fn > FNMAX:
        fn >>= 1
        blk += 1
    if blk > BLKMAX:
        blk, fn = BLKMAX, min(fn, FNMAX)
    return fn, blk


print()
print('== the interpolated bend (designed, not yet implemented) ==')
worstb = 0.0
worstbat = None
overflow = 0
normalised = 0
for n in range(NOTEOF, NOTEOF + 12 * BLKMAX):
    for off in range(-2 * 256, 2 * 256 + 1, 8):
        fn, blk = interp(n, off)
        if fn > FNMAX or blk > BLKMAX_FIELD:
            overflow += 1
            continue
        semis = (n - NOTEOF) * 256 + off
        if semis < 0:
            continue
        want = 440.0 * 2.0 ** ((n - 69 + off / 256.0) / 12.0)
        e = abs(cents(sounds(fn, blk), want))
        if e > worstb:
            worstb, worstbat = e, (n, off)

#	How often the normalise actually fires, which is the whole point of
#	checking it: rarely, and only near the top of an octave.
for n in range(NOTEOF, NOTEOF + 12 * BLKMAX):
    for off in range(-2 * 256, 2 * 256 + 1, 8):
        total = (n - NOTEOF) * 256 + off
        if total < 0:
            continue
        semis, frac = divmod(total, 256)
        blk, idx = divmod(semis, 12)
        a = TBL[idx]
        b = 2 * TBL[0] if idx == 11 else TBL[idx + 1]
        if a + ((b - a) * frac) // 256 > FNMAX:
            normalised += 1

print('  +/- 2 semitones at every note, every 1/32 semitone:')
print('    worst %.2f cents, at note %d offset %+d' %
      (worstb, worstbat[0], worstbat[1]))
print('    the $400 normalise fires %d times - it is NOT dead code' %
      normalised)
check(overflow == 0, '%d bend results did not fit the fields' % overflow)
check(worstb < 3.0, 'interpolated bend is more than 3 cents out')
check(normalised > 0,
      'the normalise never fires, so this check is not testing it')

#	Monotonic under bend, which is what stops a slide going backwards.
bad = 0
for n in (NOTEOF, 60, 69, NOTEOF + 12 * BLKMAX - 1):
    prev = None
    for off in range(-512, 513):
        fn, blk = interp(n, off)
        v = sounds(fn, blk)
        if prev is not None and v < prev - 1e-9:
            bad += 1
        prev = v
check(bad == 0, 'bend is not monotonic in %d places' % bad)
print('  monotonic across a full four semitone sweep at four notes')


# ---- regenerate, if asked ----
ap = argparse.ArgumentParser(add_help=False)
ap.add_argument('--rate', type=float, default=None)
args, _ = ap.parse_known_args()

if args.rate:
    print()
    print('== regenerated for fs = %.2f Hz ==' % args.rate)
    a4 = int(round(440.0 * (1 << 16) / args.rate))
    new = [int(round(a4 * 2.0 ** ((i - IA) / 12.0))) for i in range(12)]
    w = max(abs(cents(v, a4 * 2.0 ** ((i - IA) / 12.0)))
            for i, v in enumerate(new))
    print('  A = %d, worst entry %.2f cents, top %d, wrap 2 x %d = %d' %
          (a4, w, new[11], new[0], 2 * new[0]))
    if new[11] > FNMAX:
        print('  ** the top entry does not fit ten bits at this rate')
    for r in range(0, 12, 4):
        print('	.word		' +
              ', '.join('$%03X' % v for v in new[r:r + 4]) +
              '      ; ' + '  '.join('%-2s' % NAMES[i]
                                     for i in range(r, r + 4)))

print()
if fail:
    print('%d CHECK(S) FAILED' % len(fail))
    for f in fail:
        print('  ' + f)
    raise SystemExit(1)
print('all checks passed')
