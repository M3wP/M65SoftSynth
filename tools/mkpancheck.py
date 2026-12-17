"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build a fixture that says which side each DAC voice is wired to.

`valBenDSid0` in benito.s records the wiring, and everything downstream
trusts it: _benitoSetDACLvl computes a left gain and a right gain, then
uses the table to decide which of the two goes to the voice's OWN
register at $D729 + voice * 16 and which to the opposite side register
at $D71C + voice.  A wrong entry swaps them, and that one voice's pan
comes out mirrored.

The reason the table has been wrong twice is that almost nothing shows
it:

  * A CORRECT table makes a panned voice land in the same place
    whatever the wiring - that is the property the design wants.
  * Centre pan makes an INCORRECT one inaudible too, because the two
    gains are then within a step of each other.
  * All four voices power up centred.

So only a voice that actually pans reveals its own entry, and only its
own.  `test/pan1.mma` drives MIDI channels 12 and 13 - DAC voices 0 and
1 - which cannot separate the two candidate wirings at all, because the
tables under discussion differ in exactly entries 1 and 2.  A pan test
has to cover ALL FOUR voices or it is not a pan test.

Hence: each voice in turn, alone, hard left and then hard right, with a
different pitch each so the ear can tell which voice is speaking and a
silent voice cannot pass as a quiet one.  Then one slow sweep, which is
a separate question - whether the traverse is even.

The sample is a looping sine.  A sine because its peak IS its level, so
there is no crest factor to argue about when judging which side is
louder, and looping because the sweep needs a note that holds still for
two seconds while only the pan moves.
"""

import os
import sys
import math
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mkbank import (chunk, vlq, sample_patch,           # noqa: E402
                    devmap_chunk, default_map, RATE)


#   96 PPQN at the default 120bpm, so 96 ticks is half a second.
PPQN = 96

HOLD = 96
GAP = 48
#   A full second of silence between voices.  The judgement being asked
#   for is "which side", and two hits close together on opposite sides
#   are easier to hear as one moving thing than as two separate ones.
BREAK = 192

#   Rising, so the four voices are told apart by pitch and in an order
#   the ear can count.  A voice that does not sound is then a missing
#   step in an arpeggio rather than a gap of ambiguous length.
NOTES = [60, 64, 67, 72]
NAMES = ['C4', 'E4', 'G4', 'C5']
VEL = 100

#   MIDI channels 12-15 are the four audio DMA voices in the default
#   map, and the map is written into the file anyway rather than relied
#   on - a fixture that depends on a default cannot report on the
#   default.
CH0 = 12

CC_PAN = 10

LEFT, RIGHT = 0, 127

#   The sweep: 0 to 127 in steps of 4, a step every eighth note triplet
#   or so, which is about two seconds end to end.  Slow enough that a
#   dip at centre would be heard as a dip rather than as a transient.
SWEEP_STEP = 4
SWEEP_TICK = 12


def sine(cycles=32, rate=RATE, freq=440.0, peak=110):
    """One sine, signed 8 bit, an exact number of whole cycles.

    Whole cycles because this one really does loop - a fractional cycle
    puts a step at the loop point, and a click on every repeat is the
    last thing wanted under a level judgement.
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
        """MIDI has no rest.  Owe it to the next event instead - a
        delta on its own is read as an event, and takes the rest of
        the track down with it."""
        pend[0] += ticks

    for v in range(4):
        add(0xC0 | (CH0 + v), 0)

    #   Each voice alone, hard left then hard right.  Alone matters:
    #   two voices sounding at once would let a mirrored one hide
    #   inside a correct one and read as centre.
    for v in range(4):
        ch = CH0 + v
        for side in (LEFT, RIGHT):
            add(0xB0 | ch, CC_PAN, side)
            add(0x90 | ch, NOTES[v], VEL)
            rest(HOLD)
            add(0x80 | ch, NOTES[v], 0)
            rest(GAP)
        rest(BREAK - GAP)

    #   The sweep is a different question and belongs after the answer
    #   to the first one, not tangled up in it: the pan is constant
    #   power, so the traverse should be even with no dip as it crosses
    #   centre.  Voice 0, because voice 0 has never been in doubt.
    add(0xB0 | CH0, CC_PAN, LEFT)
    add(0x90 | CH0, NOTES[0], VEL)

    val = LEFT
    while val < RIGHT:
        val = min(RIGHT, val + SWEEP_STEP)
        rest(SWEEP_TICK)
        add(0xB0 | CH0, CC_PAN, val)

    rest(GAP)
    add(0x80 | CH0, NOTES[0], 0)

    rest(GAP)
    add(0xFF, 0x2F, 0x00)
    return bytes(ev)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', default='test/pancheck.mma')
    a = ap.parse_args()

    data = sine()

    #   Looping over the whole sample, so a held note holds.  lstrt and
    #   llen are counted in SAMPLES, which for 8 bit data is bytes.
    body = sample_patch(0, 'PANSINE', data, key=69, rate=RATE,
                        loopstart=0, looplen=len(data))

    chan = default_map()
    for v in range(4):
        chan[CH0 + v][1] = v

    #   M65D before M65B.  The loader reads records until a read FAILS,
    #   so anything after the bank is read as another record.
    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN))
    out += chunk(b"MTrk", song())
    out += devmap_chunk(chan)
    out += chunk(b'M65B', body)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    open(a.out, 'wb').write(out)

    print('wrote %s, %d bytes' % (a.out, len(out)))
    print()
    print('eight hits, then a sweep.  Each hit is half a second, alone,')
    print('and the pitch says which voice you are listening to:')
    print()
    print('  part  DAC voice  MIDI ch  note  CC 10   should arrive')
    print('  ----  ---------  -------  ----  -----   -------------')
    for v in range(4):
        for i, (side, word) in enumerate(((LEFT, 'LEFT'),
                                          (RIGHT, 'RIGHT'))):
            print('  %4s  %9d  %7d  %-4s  %5d   HARD %s' %
                  ('%d.%d' % (v + 1, i + 1), v, CH0 + v, NAMES[v],
                   side, word))
    print('     9          0  %7d  %-4s  0-127   an even sweep, left to '
          'right' % (CH0, NAMES[0]))
    print()
    print('Every voice must go left then right.  A voice whose two hits')
    print('arrive the wrong way round has ITS OWN valBenDSid0 entry')
    print('wrong, and says nothing about the other three - so report all')
    print('four, including the ones that were correct.')
    print()
    print('Part 9 asks a different thing: the pan is constant power, so')
    print('the sound should cross the middle at the same loudness it')
    print('leaves and arrives at.  A dip as it passes centre would mean')
    print('the sine table is not being applied.')


if __name__ == '__main__':
    main()
