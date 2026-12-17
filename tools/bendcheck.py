"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Model the bend / vibrato integer arithmetic against the ideal, using the
tables actually present in src/benito.s."""
import re
import math

SRC = open('C:/Projects/_M65/SoftSynth/src/benito.s',
           'rb').read().decode('latin-1')

M32 = 0xFFFFFFFF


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


# ---- note table (milliHz), stored as .loword low / .loword high halves ----
lo = [int(x) for x in re.findall(r'\.loword\((\d+)\)',
                                 grab('valBenNFL0', 'valBenNFH0'))]
hi = [int(x) for x in re.findall(r'\.hiword\((\d+)\)',
                                 grab('valBenNFH0', 'valBenSBA0'))]
assert len(lo) == len(hi), (len(lo), len(hi))
# the source writes the same milliHz value twice, low half then high half
assert lo == hi
NF = lo[:]
MAXN = len(NF) - 1

# ---- fraction table ----
def bytes_of(label, nxt):
    return [int(x, 16) for x in re.findall(r'\$([0-9A-F]{2})',
                                           grab(label, nxt))]


frl = bytes_of('valBenFrL0', 'valBenFrH0')
frh = bytes_of('valBenFrH0', 'recBenVPc0')
assert len(frl) == 256 and len(frh) == 256, (len(frl), len(frh))
FRAC = [h << 8 | l for l, h in zip(frl, frh)]

# ---- constants ----
def const(name):
    return int(re.search(r'^%s\s*=\s*(\d+)' % name, SRC, re.M).group(1))


PBRNGMAX = const('VAL_BEN_PBRNGMAX')
MODFAC = const('VAL_BEN_MODFAC')
MODSCL = const('VAL_BEN_MODSCL')
#  VAL_BEN_CNTNTSCS was one constant used both as the SID clock and,
#  reciprocally, as the CIA tick rate - which is self consistent only
#  when Fsid * Fcia = 10^12.  df79606 split them, and this went on
#  asking for the old name and CRASHING rather than saying so.
#
#  It was broken from that commit until 2026-09-06, which is a long time
#  for a checker to be silent.  A tool that raises is no worse than one
#  that lies, but it is no better either: nobody reads a traceback as a
#  result.
CLK = const('VAL_BEN_SIDNTSCS')


# ---- _benitoCalcSIDFreq, exactly as the asm does it ----
def sid_table(clock):
    q = (0x01000000 << 32) // (clock * 1000)
    frac32 = q & M32
    out = []
    for n in range(MAXN + 1):
        p = NF[n] * frac32
        t1 = (p >> 32) & M32
        q2 = (t1 << 32) // M32
        out.append(q2 & 0xFFFF)
    return out


SFQ = sid_table(CLK)


def cents(a, b):
    return 1200.0 * math.log(a / b, 2) if a > 0 and b > 0 else float('nan')


print('== SID note table sanity (NTSC, %d Hz) ==' % CLK)
for n in (24, 48, 60, 84, 106):
    hz = SFQ[n] * CLK / float(1 << 24)
    print('  note %3d  reg %5d  %10.3f Hz  vs %10.3f  %+.3f cents'
          % (n, SFQ[n], hz, NF[n] / 1000.0, cents(hz, NF[n] / 1000.0)))

# ---- fraction table accuracy ----
print('\n== fraction table (256 steps to the semitone) ==')
worst = 0.0
for f in range(256):
    got = 1.0 + FRAC[f] / 65536.0
    want = 2.0 ** (f / 3072.0)
    worst = max(worst, abs(cents(got, want)))
print('  worst deviation from 2^(f/3072): %.4f cents' % worst)
print('  step size: %.3f cents' % (100.0 / 256))


# ---- _benitoPBUpdate ----
def pb_offset(raw, rng):
    v = raw - 8192
    neg = v < 0
    v = abs(v)
    prod = (v * rng) & 0xFFFFFF
    prod >>= 5
    return -prod if neg else prod


print('\n== bend offset, (raw - 8192) * range / 32 ==')
for rng in (2, 7, 12, PBRNGMAX):
    top = pb_offset(16383, rng)
    bot = pb_offset(0, rng)
    print('  range %2d semitones: raw 16383 -> %+5d (%.4f st), '
          'raw 0 -> %+5d (%.4f st)'
          % (rng, top, top / 256.0, bot, bot / 256.0))


# ---- _benitoCalcBFrq ----
def calc_bfrq(key, off):
    s = off >> 8              # arithmetic, floors
    f = off & 0xFF
    n = key + s
    n = 0 if n < 0 else (MAXN if n > MAXN else n)
    base = SFQ[n]
    prod = base * FRAC[f]
    res = base + ((prod >> 16) & 0xFFFF)
    if res > 0xFFFF:
        return 0xFFFF
    if (prod >> 15) & 1:      # round on bit 15
        res += 1
    return min(res, 0xFFFF)


print('\n== bent frequency vs ideal ==')
worst = 0.0
for key in (24, 36, 48, 60, 72, 84):
    for rng in (2, 7, 12):
        for raw in range(0, 16384, 173):
            off = pb_offset(raw, rng)
            reg = calc_bfrq(key, off)
            n = key + (off >> 8)
            if n < 0 or n > MAXN:
                continue
            got = reg * CLK / float(1 << 24)
            want = NF[key] / 1000.0 * 2.0 ** (off / 3072.0)
            e = abs(cents(got, want))
            worst = max(worst, e)
print('  worst error across keys 24-84, ranges 2/7/12, full sweep: '
      '%.3f cents' % worst)

print('\n  a two semitone sweep at C-4, every 1/8 of the range:')
for k in range(9):
    raw = int(round(k * 16383 / 8.0))
    off = pb_offset(raw, 2)
    reg = calc_bfrq(60, off)
    got = reg * CLK / float(1 << 24)
    print('    raw %5d  off %+5d  reg %5d  %8.3f Hz  %+8.2f cents from C-4'
          % (raw, off, reg, got, cents(got, NF[60] / 1000.0)))

# ---- vibrato depth ----
print('\n== vibrato depth ==')
for depth in (1, 32, 64, 127):
    mfac = depth * MODFAC
    key = 60
    bfrq = SFQ[key]
    prod = (bfrq * (127 * mfac)) >> 24
    up = bfrq + prod
    print('  CC1 %3d -> mfac %5d, peak deviation %+d reg = %+.2f cents'
          % (depth, mfac, prod, cents(up, bfrq)))

# check the widest register the swing can reach
bfrq = SFQ[MAXN]
prod = (bfrq * (127 * 127 * MODFAC)) >> 24
print('  top of the note table: reg %d + %d = %d (16 bit limit %d)'
      % (bfrq, prod, bfrq + prod, 0xFFFF))

# ---- LFO rate ----
print('\n== LFO rate vs tempo ==')
for bpm, ppqn in ((120, 48), (120, 96), (120, 960), (60, 960), (200, 960)):
    us = int(round(60000000.0 / bpm / ppqn))
    inc = ((us * MODSCL) >> 16) & 0xFFFF
    inc = max(inc, 1)
    hz = inc * (1000000.0 / us) / 65536.0
    print('  %3d bpm, %4d PPQN: %6d us/pulse, inc %4d -> %.3f Hz'
          % (bpm, ppqn, us, inc, hz))
