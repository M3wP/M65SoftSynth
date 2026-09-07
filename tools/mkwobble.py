"""SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
Copyright (c) 2026 M3wP

All rights reserved pending commercial terms.  See LICENSE.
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
                    devmap_chunk, default_map, drum_map,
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

#   The key is arbitrary - on a PERKEY channel it selects the patch
#   through the drum map and nothing else.  60 is what the map below
#   points at patch 0.
KEY = 60
VEL = 100

CC_MOD = 1

#   Full wheel is half a semitone of swing, which is the same 50 cents
#   the SID gets.  Nothing subtle: the question is whether it moves at
#   all, not how much.
WHEEL = 127

#   Channel 9 is the drum channel by convention; 10 is the one beside
#   it.  Both are PERKEY, and they differ only in the device they point
#   at - which is the entire experiment.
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

    for ch in (CH_DAC, CH_SID):
        add(0xC0 | ch, 0)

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

    chan = default_map()
    chan[CH_DAC] = [DEV_DAC, FLG_PKEY | 0]
    chan[CH_SID] = [DEV_SID | 0, FLG_PKEY | 0]

    #   The default map already gives SID 0 voice 0 to channel 0, and
    #   the control part has just taken it for channel 10.
    #   _benitoBindVoices lets the last claimant win, so this would
    #   have worked - but a file whose whole job is answering one
    #   question should not have an ambiguous map standing behind the
    #   answer.  Every other SID voice is claimed by channels 1-11 the
    #   same way, so there is nowhere uncontested to move to; clearing
    #   the other claimant is the fix.
    chan[0] = [DEV_NONE, 0]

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
    print('Two parts, one held note each, three phases of one second:')
    print()
    print('  1.  DAC kit, channel %d, PERKEY' % CH_DAC)
    print('      steady - then it should START WOBBLING - then steady again')
    print()
    print('  2.  SID kit, channel %d, PERKEY' % CH_SID)
    print('      a SAW, steady all the way through.  It must NOT wobble')
    print()
    print('Part 2 is the half that is easy to skip and is not optional.')
    print('A build that had simply deleted the guard would pass part 1')
    print('exactly as well, and would have given every SID and FM kit a')
    print('vibrato nobody asked for.')
    print()
    print('*** If part 2 makes NO SOUND, the control has failed rather')
    print('*** than passed.  A PERKEY SID channel has never been built')
    print('*** by hand here, so a dead one is entirely possible - and a')
    print('*** dead channel reports "it did not wobble" just as loudly')
    print('*** as a working guard does.  Say which it was.')
    print()
    print('Same note throughout each part, so the reference is the first')
    print('second of the very thing being judged - and the wobble has to')
    print('appear AND go away, which is harder to imagine hearing than a')
    print('wobble that is merely present.')


if __name__ == '__main__':
    main()
