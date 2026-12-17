"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""demo2 - the OPL playing a kit and a band at the same time.

This is what rhythm mode is FOR, and the reason it is worth the three
melodic channels it costs.  Channels 0 to 5 stay fully melodic while
the five percussion voices play, so one chip gives six FM parts and a
drum kit at once - and the whole kit runs from ONE MIDI channel,
because a PERKEY drum map turns each key into a patch and each patch
carries the role that IS its allocation.

Four melodic parts and a kit:

    channel 0   bass        MONO, one voice
    channel 1   chords      POLY, spreading into whatever is left
    channel 2   lead        MONO, one voice
    channel 9   drums       PERKEY, and it costs voices 6, 7 and 8

Channel 9 for the kit because that is where General MIDI puts drums
and where every sequencer will look for them.  The key numbers are
GM's too - 36 kick, 38 snare, 42 closed hat, 45 tom, 49 crash - so a
part written anywhere else drops straight in.

It is a real piece rather than a test pattern, which every other
fixture here deliberately is not.  The point of those is that a fault
is audible; the point of this one is that the DEVICE is audible, and
for that it has to sound like music somebody meant.
"""

import os
import sys
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mkbank import (chunk, vlq, opl_patch,                # noqa: E402
                    devmap_chunk, default_map, drum_map,
                    DEV_OPL, DEV_NONE, FLG_POLY, FLG_PKEY,
                    OPL_BD, OPL_SD, OPL_TOM, OPL_TC, OPL_HH)

from mkoplkit import op, MUTE                             # noqa: E402


PPQN = 96
BAR = PPQN * 4

BASS, CHORD, LEAD, DRUM = 0, 1, 2, 9

#   Patch indices in the bank.
P_BASS, P_CHORD, P_LEAD = 0, 1, 2
P_BD, P_SD, P_HH, P_TOM, P_TC = 3, 4, 5, 6, 7

#   GM drum keys, so a part written in any sequencer drops straight in.
GM_BD, GM_SD, GM_HH, GM_TOM, GM_TC = 36, 38, 42, 45, 49

#   SD and HH share channel 7's pitch; TOM and TC share channel 8's.
#   Each pair gets one fixed note, or whichever sounded last retunes
#   the other - which is the chip and not something we can route round.
NOTE_SD = 60
NOTE_TOM = 48


MELODIC = [
    #   BASS.  One operator's worth of movement on a 1:1 ratio, which
    #   is the reediest the chip gets, with the modulator well down so
    #   it stays a fundamental rather than turning into a buzz.  Fast
    #   attack, short-ish decay, sustaining - a plucked electric bass.
    ('BASS', op(mult=1, eg=1, tl=34, ar=15, dr=6, sl=3, rr=7),
             op(mult=1, eg=1, tl=0, ar=15, dr=7, sl=5, rr=7),
     0x06),

    #   CHORDS.  A 2:1 modulator is the hollow, woody one, and holding
    #   the modulator quiet keeps it from crowding the lead.  Slower
    #   attack so it sits behind rather than in front.
    ('CHORD', op(mult=2, eg=1, tl=40, ar=11, dr=4, sl=2, rr=6),
              op(mult=1, eg=1, tl=6, ar=12, dr=4, sl=3, rr=8),
     0x02),

    #   LEAD.  Feedback 5 and a hard modulator - this is the one meant
    #   to be heard, and on this chip that means harmonics rather than
    #   volume, because everything is competing for the same 16 bits.
    ('LEAD', op(mult=1, eg=1, tl=18, ar=15, dr=3, sl=1, rr=6),
             op(mult=1, eg=1, tl=0, ar=15, dr=5, sl=6, rr=7),
     0x0A),
]


KIT = [
    ('BD', OPL_BD, GM_BD,
     op(mult=1, tl=42, ar=15, dr=8, rr=4),
     op(mult=1, tl=0, ar=15, dr=6, rr=6),
     0x08),

    ('SD', OPL_SD, NOTE_SD,
     MUTE, op(mult=1, tl=0, ar=15, dr=10, rr=8), 0x00),

    ('HH', OPL_HH, NOTE_SD,
     MUTE, op(mult=2, tl=4, ar=15, dr=13, rr=13), 0x00),

    ('TOM', OPL_TOM, NOTE_TOM,
     MUTE, op(mult=1, tl=2, ar=15, dr=9, rr=7), 0x00),

    #   CRASH.  mult 8, and that is not a tuning choice - the chip
    #   derives a cymbal from the PHASE RELATIONSHIP between channel
    #   7's modulator and channel 8's carrier, and at a low
    #   multiplier that relationship makes a clang rather than a
    #   cymbal.  It is also the way round the shared pitch: MULT is
    #   per OPERATOR where the F-number is per CHANNEL, so this sits
    #   well above the tom without moving the tom.
    #
    #   tl 20 rather than near full, because the mixer sums into
    #   sixteen bits with no headroom and a crash at full scale
    #   clips the moment a kick lands under it.
    #
    #   rr 5 chosen against rr 6 on hardware.  6 is the better
    #   INSTRUMENT and 5 has more body, and body wins - a crash only
    #   ever exists in a mix, so one judged alone is being judged in
    #   the single context it will never be heard in.
    ('TC', OPL_TC, NOTE_TOM,
     MUTE, op(mult=8, tl=20, ar=15, dr=10, rr=5), 0x00),
]


#   Eight bars of i - VI - III - VII in A minor, which is four chords
#   that never need a leading note and therefore never need a fifth
#   voice.  The whole piece fits the six melodic channels rhythm mode
#   leaves, and that is the point being made.
CHORDS = [
    (45, [57, 60, 64]),     # Am
    (41, [53, 57, 60]),     # F
    (48, [55, 60, 64]),     # C
    (43, [55, 59, 62]),     # G
]

LEADLINE = [
    #   (note, length in sixteenths).  Rests are None.
    (69, 2), (72, 2), (76, 4), (74, 2), (72, 2), (69, 4),
    (67, 2), (69, 2), (72, 4), (69, 2), (67, 2), (64, 4),
    (65, 2), (69, 2), (72, 4), (76, 2), (74, 2), (72, 4),
    (71, 2), (74, 2), (79, 4), (76, 2), (74, 2), (71, 4),
]


#   The audition.  (label, TC mult, TC tl, TC dr, TC rr, HH mult).
#
#   MULT is per OPERATOR and the F-number is per CHANNEL, so raising
#   TC's multiplier lifts the cymbal without moving the tom it
#   shares channel 8 with.  That is the way round the shared pitch
#   constraint and it is why these vary MULT rather than the note.
#
#   HH moves too in the last three, because the chip derives both
#   the hat and the cymbal from the phase relationship BETWEEN
#   channel 7's modulator and channel 8's carrier - so they are not
#   independent and auditioning the cymbal alone can only get so
#   far.
#   Round one, kept because it is the record of what was actually
#   auditioned and why the answer is the answer.
ROUND1 = [
    ('as now      mult 1, loud',        1,  4,  6,  4, 2),
    ('quieter     mult 1, tl 20',       1, 20,  6,  4, 2),
    ('faster      mult 4',              4, 20,  6,  4, 2),
    ('faster      mult 8',              8, 20,  6,  4, 2),
    ('faster      mult 12',            12, 20,  6,  4, 2),
    ('shorter     mult 8, quick fall',  8, 20, 10,  8, 2),
    ('hat up      mult 8, HH mult 8',   8, 20,  6,  4, 8),
    ('both high   mult 12, HH mult 12', 12, 20, 6,  4, 12),
]

#   Round two.  Round one's sixth won - mult 8, quick fall - and
#   wants a longer tail on it.
#
#   RR is a RATE and not a time, so a longer release is a LOWER
#   number.  That inversion is the same one CC 72's mapping had to
#   turn round, and it is worth keeping in front of whoever reads
#   this next.
#
#   One variable: everything but RR is held, and the first entry IS
#   round one's winner, so the comparison is against the thing that
#   was chosen rather than a memory of it.
#
#   The last entry breaks that on purpose.  On a crash the key is
#   down for a sixteenth and everything after it is release, so DR
#   and RR are easy to confuse by ear - and if the slower DECAY
#   wins, the answer was never the release at all.
ROUND2 = [
    ('round 1 winner  rr 8',          8, 20, 10,  8, 2),
    ('longer          rr 7',          8, 20, 10,  7, 2),
    ('longer          rr 6',          8, 20, 10,  6, 2),
    ('longer          rr 5',          8, 20, 10,  5, 2),
    ('longer          rr 4',          8, 20, 10,  4, 2),
    ('longest         rr 3',          8, 20, 10,  3, 2),
    ('slower DECAY    rr 5, dr 8',    8, 20,  8,  5, 2),
]

ROUNDS = {1: ROUND1, 2: ROUND2}
CYMBALS = ROUND1


class Track:
    """Absolute-time events, merged and delta-encoded at the end.

    Four parts written independently and interleaved afterwards is the
    only sane way to write this by hand - the alternative is computing
    every delta against whatever another part happens to be doing.
    """

    def __init__(self):
        self.ev = []

    def add(self, t, *b):
        self.ev.append((t, len(self.ev), bytes(b)))

    def note(self, t, ch, key, vel, dur):
        self.add(t, 0x90 | ch, key, vel)
        self.add(t + dur, 0x80 | ch, key, 0)

    def render(self):
        out = bytearray()
        last = 0
        for t, _, b in sorted(self.ev, key=lambda e: (e[0], e[1])):
            out += vlq(t - last)
            out += b
            last = t
        out += vlq(0) + bytes([0xFF, 0x2F, 0x00])
        return bytes(out)


def song():
    tr = Track()
    six = PPQN // 4

    for ch, patch in ((BASS, P_BASS), (CHORD, P_CHORD), (LEAD, P_LEAD)):
        tr.add(0, 0xC0 | ch, patch)

    #   Two bars of kit alone, so the drums are heard on their own
    #   before anything else arrives to argue with them.
    for bar in range(10):
        t0 = bar * BAR

        #   Hats on every eighth, accented on the beat.  A hat that is
        #   the same every time sounds like a metronome rather than a
        #   player.
        for i in range(8):
            vel = 96 if i % 2 == 0 else 64
            tr.note(t0 + i * (PPQN // 2), DRUM, GM_HH, vel, six)

        #   Kick on 1 and the and-of-3, snare on 2 and 4.
        tr.note(t0, DRUM, GM_BD, 112, six)
        tr.note(t0 + PPQN * 2 + PPQN // 2, DRUM, GM_BD, 100, six)
        tr.note(t0 + PPQN, DRUM, GM_SD, 108, six)
        tr.note(t0 + PPQN * 3, DRUM, GM_SD, 108, six)

        #   A tom fill at the end of every fourth bar, and a crash on
        #   the downbeat after it.
        if bar % 4 == 3:
            for i in range(4):
                tr.note(t0 + PPQN * 3 + i * six, DRUM, GM_TOM,
                        80 + i * 12, six)
        if bar % 4 == 0 and bar:
            tr.note(t0, DRUM, GM_TC, 110, PPQN)

    #   Bass and chords from bar 2, the lead from bar 4 - so each part
    #   arrives on its own and can be heard arriving.
    for bar in range(2, 10):
        t0 = bar * BAR
        root, notes = CHORDS[(bar - 2) % 4]

        tr.note(t0, BASS, root, 110, PPQN - 8)
        tr.note(t0 + PPQN, BASS, root + 12, 90, PPQN // 2 - 8)
        tr.note(t0 + PPQN * 2, BASS, root, 105, PPQN - 8)
        tr.note(t0 + PPQN * 3, BASS, root + 7, 90, PPQN // 2 - 8)

        for n in notes:
            tr.note(t0 + PPQN // 2, CHORD, n, 78, PPQN * 3)

    t = 4 * BAR
    for note, length in LEADLINE:
        dur = length * six
        if note is not None:
            tr.note(t, LEAD, note, 104, dur - 6)
        t += dur

    return tr.render()


def cymbalsong():
    """Each variant: a crash alone, then a crash over the kit.

    Alone is where the timbre is judged; over the kit is where it
    is judged HONESTLY, because a cymbal that is fine on its own
    and clips the moment a kick lands under it is the case being
    tested for.
    """
    tr = Track()
    six = PPQN // 4
    t = 0

    for i in range(len(CYMBALS)):
        tr.add(t, 0xC0 | DRUM, 0)

        #  Alone.
        tr.note(t, DRUM, GM_TC + i, 110, six)
        t += PPQN * 2

        #  And over a bar of kit.
        tr.note(t, DRUM, GM_TC + i, 110, six)
        tr.note(t, DRUM, GM_BD, 112, six)
        tr.note(t + PPQN, DRUM, GM_SD, 108, six)
        tr.note(t + PPQN * 2, DRUM, GM_BD, 100, six)
        tr.note(t + PPQN * 3, DRUM, GM_SD, 108, six)
        for j in range(8):
            tr.note(t + j * (PPQN // 2), DRUM, GM_HH,
                    96 if j % 2 == 0 else 64, six)

        t += BAR + PPQN

    return tr.render()


def cymbalbank():
    """The kit, plus one TC and one HH per variant.

    Every variant needs its own HH as well, because three of them
    move the hat - and the hat and the cymbal are derived from the
    same phase relationship, so they cannot be auditioned apart.
    """
    body = b''
    idx = P_BD

    for name, role, fixed, mod, car, c0 in KIT:
        if name in ('TC', 'HH'):
            continue
        body += opl_patch(idx, name, mod, car, c0,
                          role=role, fixed=fixed)
        idx += 1

    keys = {GM_BD: P_BD, GM_SD: P_BD + 1, GM_TOM: P_BD + 2}

    #  One HH, from the FIRST variant, on the hat key - the kit
    #  under each crash has to be the same kit or the comparison is
    #  between two things at once.  The variants that move the hat
    #  are heard through the crash, which is where the interaction
    #  actually shows.
    hhi = idx
    body += opl_patch(idx, 'HH', MUTE,
                      op(mult=CYMBALS[0][5], tl=4, ar=15, dr=13,
                         rr=13),
                      0x00, role=OPL_HH, fixed=NOTE_SD)
    keys[GM_HH] = hhi
    idx += 1

    for i, (label, mult, tl, dr, rr, hhm) in enumerate(CYMBALS):
        body += opl_patch(idx, 'TC%d' % i, MUTE,
                          op(mult=mult, tl=tl, ar=15, dr=dr, rr=rr),
                          0x00, role=OPL_TC, fixed=NOTE_TOM)
        keys[GM_TC + i] = idx
        idx += 1

    return body, keys


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', default='test/demo2.mma')
    ap.add_argument('--cymbal', type=int, nargs='?', const=1,
                    choices=(1, 2),
                    help='write the CYMBAL AUDITION instead - each '
                         'crash alone and then over the kit.  1 is '
                         'the first round, 2 narrows on its winner')
    a = ap.parse_args()

    if a.cymbal:
        global CYMBALS
        CYMBALS = ROUNDS[a.cymbal]

        body, keys = cymbalbank()

        chan = default_map()
        for i in range(16):
            chan[i] = [DEV_NONE, 0]
        chan[DRUM] = [DEV_OPL, FLG_PKEY | 6]

        out = chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN))
        out += chunk(b'MTrk', cymbalsong())
        out += devmap_chunk(chan, drum_map(keys))
        out += chunk(b'M65B', body)

        d = os.path.dirname(a.out)
        if d:
            os.makedirs(d, exist_ok=True)
        open(a.out, 'wb').write(out)

        print('wrote %s, %d bytes' % (a.out, len(out)))
        print()
        print('eight crashes, each ALONE and then OVER THE KIT -')
        for i, c in enumerate(CYMBALS):
            print('  %d.  %s' % (i + 1, c[0]))
        print()
        print('alone is where the timbre is judged; over the kit is')
        print('where it is judged honestly, because a cymbal that is')
        print('fine alone and clips when a kick lands under it is')
        print('exactly the case being tested for.')
        return

    body = b''
    for i, (name, mod, car, c0) in enumerate(MELODIC):
        body += opl_patch(i, name, mod, car, c0)

    for i, (name, role, fixed, mod, car, c0) in enumerate(KIT):
        body += opl_patch(P_BD + i, name, mod, car, c0,
                          role=role, fixed=fixed)

    chan = default_map()
    for i in range(16):
        chan[i] = [DEV_NONE, 0]

    #   Bass and lead take one voice each; the chords are POLY and
    #   spread forward into whatever is left before the kit's
    #   reservation at 6.
    chan[BASS] = [DEV_OPL, 0]
    chan[CHORD] = [DEV_OPL, FLG_POLY | 2]
    chan[LEAD] = [DEV_OPL, 1]
    chan[DRUM] = [DEV_OPL, FLG_PKEY | 6]

    drums = drum_map({GM_BD: P_BD, GM_SD: P_SD, GM_HH: P_HH,
                      GM_TOM: P_TOM, GM_TC: P_TC})

    #   M65D before M65B.  The loader reads records until a read FAILS,
    #   so anything after the bank is read as another record.
    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN))
    out += chunk(b'MTrk', song())
    out += devmap_chunk(chan, drums)
    out += chunk(b'M65B', body)

    d = os.path.dirname(a.out)
    if d:
        os.makedirs(d, exist_ok=True)
    open(a.out, 'wb').write(out)

    #  And the plain SMF beside it, which every fixture here ships
    #  and FORTESTERS.md promises.  MThd and MTrk only, so a tester
    #  can open the part in a DAW and see what it is meant to play -
    #  it will not SOUND right anywhere else, because the
    #  instruments are OPL patches that live in the bank.
    mid = a.out[:-4] + '.mid' if a.out.endswith('.mma') else None
    if mid:
        open(mid, 'wb').write(
            chunk(b'MThd', struct.pack('>HHH', 0, 1, PPQN)) +
            chunk(b'MTrk', song()))

    print('wrote %s, %d bytes' % (a.out, len(out)))
    if mid:
        print('wrote %s, the plain SMF' % mid)
    print()
    print('  ch %d  bass    MONO, voice 0' % BASS)
    print('  ch %d  chords  POLY from voice 2 - spreads to 5, then the'
          % CHORD)
    print('                 kit stops it')
    print('  ch %d  lead    MONO, voice 1' % LEAD)
    print('  ch %d  drums   PERKEY - takes voices 6, 7 and 8' % DRUM)
    print()
    print('ten bars.  kit alone for two, bass and chords from bar 3,')
    print('lead from bar 5.  each part arrives on its own so it can be')
    print('heard arriving.')


if __name__ == '__main__':
    main()
