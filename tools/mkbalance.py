"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build a fixture for balancing the three sound sources against each
other.

Nobody has ever had a SID, a sample voice and the OPL playing into this
mixer at once, so nobody knows what the coefficients should be.  There
is no way to work it out on paper either: the mixer is a plain summing
one into sixteen bits with no headroom management, the SID's output
level depends on its waveform, a sample's depends on how hot it was
recorded, and the OPL's depends on the patch.  It has to be heard.

So this plays one note - the same note, at the same velocity, for the
same length - on each source alone, then on each pair, then on all
three.  Nothing else.  Anything musical would make the comparison
harder rather than easier, and anything that moved would hide a level
difference behind a timbre difference.

Every source is deliberately given as PLAIN a patch as it can have:

  * the SID a sawtooth, which is its most characteristic waveform and
    the one whose level is easiest to judge
  * the sample a sine, because a sine's peak IS its level and there is
    no crest factor to argue about
  * the OPL the REED patch from mkoplkit, which is the melodic patch we
    authored and therefore the one whose level actually matters

The note is A4 on all three, which is the pitch the OPL's F-number
table was measured against - so if two of them beat, that is a tuning
result as well as a level one, and worth knowing either way.
"""

import os
import sys
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mkbank import (chunk, vlq, rec,                    # noqa: E402
                    voice_patch, sample_patch, opl_patch,
                    devmap_chunk,
                    DEV_NONE, DEV_SID, DEV_DAC, DEV_OPL,
                    WAVES, RATE)

from mkoplkit import op                                 # noqa: E402


#   A4, because that is the pitch the OPL table was measured at - so
#   two sources beating against each other is a tuning answer as well
#   as a level one.
NOTE = 69
VEL = 100

#   Long enough to judge a level on, short enough that eleven of them
#   is not a wait.  96 PPQN at 120bpm, so 192 is a whole second.
HOLD = 192
GAP = 96


def sine(cycles=64, rate=RATE, freq=440.0, peak=110):
    """One sine, signed 8 bit, an exact number of whole cycles.

    Whole cycles because the sample loops - a fractional one puts a
    step at the loop point, and a step is a click on every repeat that
    would be heard as part of the level.
    """
    import math
    n = int(round(cycles * rate / freq))
    return bytes(((int(round(peak * math.sin(2 * math.pi * i * freq / rate)))
                   & 0xFF) for i in range(n)))


#   The REED patch, as mkoplkit authors it.  Imported rather than
#   copied so the two cannot drift - a balance measured against a patch
#   that no longer exists is worse than no measurement.
REED_MOD = op(mult=1, eg=1, tl=20, ar=15, dr=4, sl=2, rr=6)
REED_CAR = op(mult=1, eg=1, tl=0, ar=15, dr=4, sl=2, rr=6)
REED_C0 = 0x04


#   Which channel each source sits on, and the order they are played
#   in.  Alone first, then pairs, then all three - so the ear has each
#   one on its own to remember before it has to hear it in company.
SID, DAC, OPL = 0, 1, 2
NAMES = {SID: 'SID', DAC: 'DAC', OPL: 'OPL'}

ORDER = [
    (SID,),
    (DAC,),
    (OPL,),
    (SID, DAC),
    (SID, OPL),
    (DAC, OPL),
    (SID, DAC, OPL),
]


def song():
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    for ch in (SID, DAC, OPL):
        add(0, 0xC0 | ch, ch)

    for group in ORDER:
        for ch in group:
            add(0, 0x90 | ch, NOTE, VEL)
        add(HOLD, 0x80 | group[0], NOTE, 0)
        for ch in group[1:]:
            add(0, 0x80 | ch, NOTE, 0)
        add(GAP, 0xB0, 0x7A, 0x00)

    add(0, 0xFF, 0x2F, 0x00)
    return bytes(ev)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', default='test/_opl/bal1.mma')
    a = ap.parse_args()

    #  Patch 0 SID, patch 1 DAC, patch 2 OPL - index matching channel,
    #  so the program changes above need no table.
    body = voice_patch(SID, 'SAW', [[WAVES['SAW'], 1]], 0, 0, 15, 6)
    body += sample_patch(DAC, 'SINE', sine(), key=69, rate=RATE)
    body += opl_patch(OPL, 'REED', REED_MOD, REED_CAR, REED_C0)

    #   From nothing rather than from default_map.  The default gives
    #   DAC voice 0 to channel 12, and channel 1 wants it here - and
    #   _benitoBindVoices lets the LAST claimant win, so channel 12
    #   kept the reverse binding that _benitoSetDACLvl reads.
    #
    #   The levels came out right regardless, neither channel having
    #   sent CC 7, 10 or 11 - but a fixture that exists to measure
    #   levels should not be reading another channel's level state by
    #   accident, and the accident would have become audible the
    #   first time somebody added a fader to it.
    chan = [[DEV_NONE, 0] for _ in range(16)]
    chan[SID] = [DEV_SID, 0]
    chan[DAC] = [DEV_DAC, 0]
    chan[OPL] = [DEV_OPL, 0]

    #  M65D before M65B.  The loader reads records until a read FAILS,
    #  so anything after the bank is read as another record.
    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, 96))
    out += chunk(b'MTrk', song())
    out += devmap_chunk(chan)
    out += chunk(b'M65B', body)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    open(a.out, 'wb').write(out)

    print('wrote %s, %d bytes' % (a.out, len(out)))
    print()
    print('note %d at velocity %d, one second each, in this order -' %
          (NOTE, VEL))
    for i, group in enumerate(ORDER):
        print('  %2d.  %s' % (i + 1, ' + '.join(NAMES[c] for c in group)))
    print()
    print('the three alone are the levels to compare; the pairs and the')
    print('trio are where clipping would show, since this mixer sums into')
    print('sixteen bits with no headroom of its own.')
    print()
    print('Expect the first pass to be hard to read.  The three differ in')
    print('harmonic content AND in position: the SIDs are wired R, R, L, L')
    print('so the SID part arrives on the right, while the sample sits')
    print('centred and the OPL is mono.  Only the SID cannot be moved -')
    print('there is no per-voice opposite-side volume on that chip, so its')
    print('placement is a mixer-coefficient question.  Judge the levels')
    print('across the whole run rather than on the first comparison.')
    print()
    print('*** THE DAC IS ABOUT 4dB LOUDER than the last time this was')
    print('*** judged.  VAL_BEN_CHVOLDEF went from 64 - the Amiga')
    print('*** nominal full volume, and a register habit rather than a')
    print('*** MIDI number - to the General MIDI default of 100, because')
    print('*** the OPL now reads the same array as an attenuation.  So')
    print('*** part 2 is the one to listen to hardest, and any')
    print('*** coefficient set before this is stale.')
    print()
    print('the knobs, if the answer is that something has to move -')
    print('  valMnchLLVol / LRVol / RLVol / RRVol   munch.s, the digi')
    print('                                         sources, $B31A')
    print('  valHrbMixer                            herbie.s, the OPL,')
    print('                                         also $B31A')
    print('  valMnchMsVol                           munch.s, master')
    print()
    print('$B31A is about -3dB and is deliberately NOT full scale: this')
    print('mixer has no headroom management, so a source at full scale')
    print('clips the moment anything else plays.  Which is what parts 4')
    print('to 7 are for.')


if __name__ == '__main__':
    main()
