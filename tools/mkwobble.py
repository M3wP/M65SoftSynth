"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build a fixture for the mod wheel on a PERKEY channel.

`@modwhl` blocked CC 1 on any PERKEY channel under the rule "drums do
not wobble".  That is a fair rule for a SID or an FM kit - those are
synthesised percussion and a vibrato on them is a mistake nobody asked
for - and the wrong rule for a SAMPLE kit, which is where the tracker
idiom lives and where a wobble on a held hit is one of its oldest
gestures.  The guard now bypasses on the DAC and still blocks the other
two.

So the fixture has to show BOTH halves.  A fixture that only proved
sample drums wobble would pass just as happily if the guard had been
deleted outright, and the SID and OPL kits would have quietly gained a
vibrato nobody asked for.

Each part is ONE held note in three phases: steady, wheel up, wheel
down again.  Same note throughout, so the reference is the first second
of the very thing being judged rather than a separate note that could
differ for its own reasons - and the wobble has to APPEAR and then GO
AWAY, which is harder to imagine hearing than a wobble that is simply
present.

The DAC part must wobble in its middle phase.  The SID part must not,
and that is a result rather than a formality.

One caveat on the control, worth stating plainly: a PERKEY SID channel
has never been built by hand on this project, so it is untested in its
own right.  If part 2 is SILENT the control is inconclusive, not
passing - a dead channel does not wobble either.
"""

import os
import sys
import math
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mkbank import (chunk, vlq, sample_patch, voice_patch,   # noqa: E402
                    devmap_chunk, drum_map,
                    DEV_NONE, DEV_SID, DEV_DAC, FLG_PKEY,
                    WAVES, RATE)


PPQN = 96

#   96 ticks is half a second at the default 120bpm.  A second of each
#   phase, so the ear has time to decide the tone is steady before it is
#   asked whether it has started moving.
PHASE = 192
BREAK = 192

#   A PERKEY channel plays a sample at its own rate and does not
#   transpose, so the pitch here is the sine's, not the key's.  220Hz
#   is low enough to hear half a semitone of swing plainly and high
#   enough not to sound like a fault in itself.
FREQ = 220.0

#   The sample's own root key, and the drum map points it at patch 0.
#   It has to be the root: a PERKEY channel plays at the native rate
#   whatever the key, so only at the root does the MELODIC control
#   part come out at the same pitch - and the whole value of that
#   part is that it differs from the PERKEY one in the flag alone.
KEY = 69
VEL = 100

CC_MOD = 1

#   Full wheel is half a semitone of swing, which is the same 50 cents
#   the SID gets.  Nothing subtle: the question is whether it moves at
#   all, not how much.
WHEEL = 127

#   Channel 9 is the drum channel by convention and 10 is the one
#   beside it.  12 is a plain melodic sample channel in the default
#   map and is the POSITIVE control - the same patch at the same
#   pitch with no PERKEY flag, which is the only difference between
#   it and channel 9.
CH_MEL = 12
CH_DAC = 9
CH_SID = 10


def sine(cycles=64, rate=RATE, freq=FREQ, peak=110):
    """One sine, signed 8 bit, an exact number of whole cycles.

    Whole cycles because it loops - a fractional one puts a step at the
    loop point, and a click on every repeat would be heard as part of
    the modulation.
    """
    n = int(round(cycles * rate / freq))
    return bytes((int(round(peak * math.sin(2 * math.pi * i * freq / rate)))
                  & 0xFF) for i in range(n))


def song():
    ev = bytearray()
    pend = [0]

    def add(*b):
        """One event, carrying however much silence is owed to it."""
        ev.extend(vlq(pend[0]))
        pend[0] = 0
        ev.extend(b)

    def rest(ticks):
        """MIDI has no rest.  Owe it to the next event - a delta with no
        event after it is read AS an event and takes the rest of the
        track down with it."""
        pend[0] += ticks

    def part(ch):
        add(0xB0 | ch, CC_MOD, 0)
        add(0x90 | ch, KEY, VEL)
        rest(PHASE)
        add(0xB0 | ch, CC_MOD, WHEEL)
        rest(PHASE)
        add(0xB0 | ch, CC_MOD, 0)
        rest(PHASE)
        add(0x80 | ch, KEY, 0)
        rest(BREAK)

    for ch in (CH_MEL, CH_DAC, CH_SID):
        add(0xC0 | ch, 0)

    part(CH_MEL)
    part(CH_DAC)
    part(CH_SID)

    add(0xFF, 0x2F, 0x00)
    return bytes(ev)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', default='test/wobble1.mma')
    a = ap.parse_args()

    data = sine()

    #   Patch 0 in BOTH tables, because the drum map is one table for
    #   the whole file: note 60 means "patch 0", and which table that
    #   indexes is decided by what the channel drives.  So the sample
    #   patch and the voice patch are both index 0 and one map entry
    #   serves both channels.
    body = sample_patch(0, 'WOBSINE', data, key=69, rate=RATE,
                        loopstart=0, looplen=len(data))

    #   Sustain 15 with no attack or decay, so the SID part HOLDS for
    #   the three phases the same way the sample does.  A percussive
    #   envelope would have decayed away before the wheel went up and
    #   the control would have proved nothing.
    body += voice_patch(0, 'WOBSAW', [[WAVES['SAW'], 1]], 0, 0, 15, 0)

    #   FROM NOTHING, not from default_map.  A fixture that starts
    #   from the default inherits fifteen claims it never asked for,
    #   and any channel it then moves collides with whichever default
    #   channel already held that voice.  This file lost a whole
    #   hardware round to exactly that: channel 9 took DAC voice 1,
    #   which channel 13 already had, and _benitoBindVoices lets the
    #   LAST claimant win - so channel 13 kept the reverse binding.
    #
    #   The note still sounded, because note on travels the other way
    #   through valBenChVce0.  Only the reverse binding was stolen,
    #   and that is what every per-tick walk uses - so the voice
    #   played and ignored its own channel's controllers, which reads
    #   exactly like a controller that does not work.
    chan = [[DEV_NONE, 0] for _ in range(16)]

    #   PERKEY on the second DAC voice and NOT on the first, so the
    #   two sample parts differ in that flag and in nothing else -
    #   same patch, same key, same rate, separate voices so they
    #   cannot interfere.
    chan[CH_MEL] = [DEV_DAC, 0]
    chan[CH_DAC] = [DEV_DAC, FLG_PKEY | 1]
    chan[CH_SID] = [DEV_SID | 0, FLG_PKEY | 0]

    #   M65D before M65B.  The loader reads records until a read FAILS,
    #   so anything after the bank is read as another record.
    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN))
    out += chunk(b'MTrk', song())
    out += devmap_chunk(chan, drums=drum_map({KEY: 0}))
    out += chunk(b'M65B', body)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    open(a.out, 'wb').write(out)

    print('wrote %s, %d bytes' % (a.out, len(out)))
    print()
    print('Three parts, one held note each, three phases of one second:')
    print()
    print('  1.  MELODIC sample channel %d - the POSITIVE control'
          % CH_MEL)
    print('      steady, then WOBBLING, then steady again.')
    print('      This one has always worked.  If it does not wobble,')
    print('      the fixture is at fault and parts 2 and 3 mean nothing.')
    print()
    print('  2.  PERKEY sample channel %d - THE CHANGE' % CH_DAC)
    print('      the same patch at the same pitch as part 1, differing')
    print('      in the PERKEY flag and nothing else.  It should now')
    print('      sound identical to part 1, wobble and all.')
    print()
    print('  3.  PERKEY SID channel %d - the NEGATIVE control' % CH_SID)
    print('      a SAW, steady all the way through.  It must NOT wobble.')
    print()
    print('Part 3 is easy to skip and is not optional: a build that had')
    print('deleted the guard rather than narrowing it passes part 2 just')
    print('as well, and would have given every SID and FM kit a vibrato')
    print('nobody asked for.')
    print()
    print('*** A part that makes NO SOUND has told you nothing about the')
    print('*** wheel.  Silence and a blocked wheel report identically.')
    print('*** Say for each part whether you heard a HELD TONE at all,')
    print('*** separately from whether it moved.  Part 3 especially - a')
    print('*** PERKEY SID channel has never been built by hand here.')
    print()
    print('Same note throughout each part, so the reference is the first')
    print('second of the very thing being judged - and the wobble has to')
    print('appear AND go away, which is harder to imagine hearing than a')
    print('wobble that is merely present.')


if __name__ == '__main__':
    main()
