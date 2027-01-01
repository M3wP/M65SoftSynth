"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2027 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build a fixture for the drum maps per device, with a note per key.

A SID kit and a sample kit together, as songs use them: a SID tambourine
over sampled kick, snare and toms.  Two PERKEY channels, each on its own
device's map, and key 54 (the GM tambourine) is a different instrument on
each: the tambourine on the SID channel, the snare on the DAC channel.

Five parts, each stated as what it must sound like:

  1  SID key 54, eighths, 2 bars.  A bright, high, hissing tambourine: the
     map plays it at note 96.
  2  SID key 56, eighths, 2 bars.  THE SAME PATCH with no note in the map,
     so it plays at its own key: a far duller, lower noise.  If 1 and 2
     sound alike, the note map is not being read.
  3  DAC keys 41, 43, 45, quarters, 2 bars.  One tom sample three times,
     rising: its own rate, then a fifth up, then an octave up.
  4  DAC key 54, quarters, 1 bar.  A snare, not a tambourine: the same key
     as part 1, in the DAC's own map.
  5  Both channels, 4 bars.  Kick and snare on the DAC, the bright
     tambourine on the SID in eighths, key 54 sounding on both at once.
"""

import os
import sys
import math
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mkbank import (chunk, vlq, sample_patch, voice_patch,   # noqa: E402
                    devmap_chunk, drum_map, make_kick, make_snare,
                    normalise, envelope,
                    DEV_NONE, DEV_SID, DEV_DAC, FLG_PKEY, WAVES, RATE)

PPQN = 96
Q, E = PPQN, PPQN // 2
VEL = 100

CH_DAC = 9
CH_SID = 10

#   The keys.  54 is the GM tambourine, and both maps use it.
K_KICK, K_TAMB, K_DULL = 36, 54, 56
K_TOM = (41, 43, 45)

#   The SID map's note for the tambourine: high, so the noise is bright
TAMB_NOTE = 96

#   The tom is sampled at C4; its keys play it at its rate, a fifth up and
#   an octave up
TOM_ROOT = 60
TOM_NOTES = {41: 0xFF, 43: TOM_ROOT + 7, 45: TOM_ROOT + 12}

#   The DAC's patches
P_KICK, P_SNARE, P_TOM = 0, 1, 2
#   The SID's
P_TAMB = 0


def make_tom(ms=300, freq=261.63):
    """A sine at C4, falling a little, dying away: a tom."""
    n = int(RATE * ms / 1000)
    env = envelope(n, 5.0)
    out, ph = [], 0.0
    for i in range(n):
        f = freq * (1.0 + 0.3 * math.exp(-12.0 * i / n))
        ph += 2 * math.pi * f / RATE
        out.append(math.sin(ph) * env[i])
    return normalise(out)


def song():
    ev = bytearray()
    pend = [0]

    def add(*b):
        ev.extend(vlq(pend[0]))
        pend[0] = 0
        ev.extend(b)

    def rest(t):
        pend[0] += t

    def hits(ch, keys, step, count):
        """count hits, step apart, each key in turn, each held to the next:
        a DAC note off with no release stops the sample there"""
        for i in range(count):
            k = keys[i % len(keys)]
            add(0x90 | ch, k, VEL)
            rest(step)
            add(0x80 | ch, k, 0)

    hits(CH_SID, [K_TAMB], E, 16)                   # 1
    rest(Q * 2)
    hits(CH_SID, [K_DULL], E, 16)                   # 2
    rest(Q * 2)
    hits(CH_DAC, list(K_TOM), Q, 9)                 # 3
    rest(Q * 3)
    hits(CH_DAC, [K_TAMB], Q, 4)                    # 4
    rest(Q * 2)
    for bar in range(4):                            # 5
        for beat in range(4):
            dk = K_KICK if beat in (0, 2) else K_TAMB
            add(0x90 | CH_DAC, dk, VEL)
            add(0x90 | CH_SID, K_TAMB, VEL)
            rest(E)
            add(0x80 | CH_SID, K_TAMB, 0)
            add(0x90 | CH_SID, K_TAMB, VEL - 30)
            rest(E)
            add(0x80 | CH_SID, K_TAMB, 0)
            add(0x80 | CH_DAC, dk, 0)

    add(0xFF, 0x2F, 0x00)
    return bytes(ev)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', default='test/dmap1.mma')
    a = ap.parse_args()

    body = sample_patch(P_KICK, 'KICK', make_kick(), key=60, rate=RATE)
    body += sample_patch(P_SNARE, 'SNARE', make_snare(), key=60, rate=RATE)
    body += sample_patch(P_TOM, 'TOM', make_tom(), key=TOM_ROOT, rate=RATE)
    #   Noise, no sustain, a quick decay and release: a tambourine's
    #   shake.  The noise's pitch is its colour, which is what the map's
    #   note changes.
    body += voice_patch(P_TAMB, 'TAMB', [[WAVES['NOISE'], 1]], 0, 6, 0, 5)

    #   From nothing, not the default map: see mkwobble.py
    chan = [[DEV_NONE, 0] for _ in range(16)]
    chan[CH_DAC] = [DEV_DAC, FLG_PKEY | 0]
    chan[CH_SID] = [DEV_SID | 0, FLG_PKEY | 0]

    #   A map for each device, with notes; no shared one
    sid = drum_map({K_TAMB: P_TAMB, K_DULL: P_TAMB}, {K_TAMB: TAMB_NOTE})
    dac = drum_map({K_KICK: P_KICK, K_TAMB: P_SNARE,
                    **{k: P_TOM for k in K_TOM}},
                   {k: n for k, n in TOM_NOTES.items() if n != 0xFF})

    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN))
    out += chunk(b'MTrk', song())
    out += devmap_chunk(chan, drums={1: sid, 2: dac})
    out += chunk(b'M65B', body)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    open(a.out, 'wb').write(out)
    print('wrote %s, %d bytes' % (a.out, len(out)))
    print(__doc__.split('\n\n', 1)[1])


if __name__ == '__main__':
    main()
