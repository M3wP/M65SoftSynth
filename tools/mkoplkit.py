"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build an OPL test bank: a rhythm mode kit, and melodic patches beside it.

WHY THIS EXISTS.  Surveying 1198 imported SBI instruments found every one
of them melodic - no percussion role appears anywhere in a real collection,
because the SBI extended fields are unused in practice.  So rhythm mode is
the one part of the OPL design that no amount of importing can exercise.
These five have to be authored.

They are OURS, which is the other half of it: nothing imported ships, so
the drums that eventually do ship have to start here anyway.

    python tools/mkoplkit.py -o test/_opl/fm1.m65b --mid test/_opl/fm1.mma
    python tools/mkoplkit.py -o test/_opl/b.m65b --sbi test/_sbi --melodic 6

Output belongs in test/_opl, which .gitignore covers.  Not because the kit
is not ours - it is, and it is the only OPL material that could ever ship -
but because a bank DERIVED from imported SBI is not an .sbi file and the
rule that excludes those does not catch it.  Anything here worth keeping
gets moved out deliberately.

WHAT RHYTHM MODE ACTUALLY GIVES YOU.  Six melodic channels AND five
percussion voices at once, all five drivable from one MIDI channel through
PERKEY - each drum is its own hardware with its own key-on bit, so a kick,
a snare and a hat sound together with no allocation at all.  See
doc/OPL.md.

AND WHAT IT COSTS.  Only the bass drum is a full two operator voice, on
channel 6.  The other four are SINGLE operators borrowed from channels 7
and 8, and they share those channels' pitch in pairs: SD with HH, TOM with
TC.  So this kit sets each pair to the SAME fixed note.  That is not a
compromise being hidden - it is the hardware, and setting them equal makes
it explicit rather than letting whichever drum sounded last quietly retune
the other.

THESE VALUES ARE A STARTING POINT AND ARE MEANT TO BE TUNED BY EAR.  FM
percussion is not something anybody gets right from arithmetic; what
matters here is that the five voices exist, are distinguishable, and
exercise every path the driver has.  The registers are laid out one per
line with what each field does, so they can be pushed around without
decoding a hex constant first.
"""
import os
import sys
import struct
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mkbank import (chunk, opl_patch, OPL_ROLES, vlq,     # noqa: E402
                    devmap_chunk, default_map,
                    DEV_OPL, FLG_POLY,
                    OPL_BD, OPL_SD, OPL_TOM, OPL_TC, OPL_HH)


def op(mult=1, ksr=0, eg=0, vib=0, am=0,
       tl=0, ksl=0, ar=15, dr=8, sl=0, rr=8, ws=0):
    """One operator's five registers, written as what they mean.

    eg=0 is PERCUSSIVE: the envelope keeps falling past the sustain level
    instead of holding there, which is what every one of these wants - a
    drum that sustained while the key was held would be a drone.
    """
    return [(am << 7) | (vib << 6) | (eg << 5) | (ksr << 4) | (mult & 0x0F),
            (ksl << 6) | (tl & 0x3F),
            ((ar & 0x0F) << 4) | (dr & 0x0F),
            ((sl & 0x0F) << 4) | (rr & 0x0F),
            ws & 0x03]


#   Silent operator, for the four voices that only have one.  A single
#   operator voice takes the CARRIER slot - _setup_rhythm offsets by +8 -
#   so the modulator half of its record is never written to the chip.
#   Filling it with attenuation rather than zeroes means that if one is
#   ever loaded onto a melodic channel by mistake it is quiet, not loud.
MUTE = op(tl=63, ar=15, dr=15, rr=15)


#   Two pitches, not four.  SD and HH are both on channel 7 and TOM and
#   TC are both on channel 8, so each pair shares one F-number and the
#   second to sound would otherwise retune the first.
NOTE_SD = 60
NOTE_TOM = 48

KIT = [
    #   BASS DRUM.  The only two operator percussion voice, on channel 6,
    #   and therefore the only one that is really FM.  The modulator adds
    #   the click and the carrier the body; feedback sharpens the click
    #   further.  CNT 0 is FM - additive here would just be two sines.
    ('BD', OPL_BD, 36,
     op(mult=1, tl=42, ar=15, dr=8, rr=4),          # modulator: the click
     op(mult=1, tl=0, ar=15, dr=6, rr=6),           # carrier: the body
     0x08),                                          # FB 4, CNT 0 (FM)

    #   SNARE, channel 7's carrier.  In rhythm mode the chip drives this
    #   from its noise generator rather than a clean phase, so the
    #   envelope is most of what shapes it - a fast fall with a little
    #   body left behind it.
    ('SD', OPL_SD, NOTE_SD,
     MUTE,
     op(mult=1, tl=0, ar=15, dr=10, rr=8),
     0x00),

    #   HI HAT, channel 7's modulator.  Noise again, and the shortest
    #   envelope in the kit - a hat that outlasts the snare sounds wrong
    #   even when both are individually fine.
    ('HH', OPL_HH, NOTE_SD,
     MUTE,
     op(mult=2, tl=4, ar=15, dr=13, rr=13),
     0x00),

    #   TOM, channel 8's modulator.  The one TONAL voice of the four -
    #   the chip gives it an ordinary phase generator, not noise - so a
    #   plain sine and a slower decay make it read as a pitch rather than
    #   a hit.
    ('TOM', OPL_TOM, NOTE_TOM,
     MUTE,
     op(mult=1, tl=0, ar=15, dr=5, rr=5),
     0x00),

    #   TOP CYMBAL, channel 8's carrier.  Tuned by ear on hardware
    #   over two rounds - see below for what each number is doing and
    #   why the obvious values were all wrong.
    #
    #   mult 8, and that is not a tuning choice - the chip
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
     MUTE,
     op(mult=8, tl=20, ar=15, dr=10, rr=5),
     0x00),
]


#   And one melodic instrument of our own, because every voice in the
#   kit has a fixed note - so a scale on any of them is eight
#   identical thumps, which is the fixed note field working as
#   designed and no use for hearing whether the notes are right.
#
#   EG-type 1 on both operators is what makes it SUSTAIN: the
#   envelope holds at the sustain level while the key is down instead
#   of continuing to fall, which is the difference between an
#   instrument and a drum.  Modulator TL 20 is enough modulation to
#   be audibly FM rather than a sine, and feedback 2 gives it an edge
#   without tipping into noise.
OURS = [
    ('REED', op(mult=1, eg=1, tl=20, ar=15, dr=4, sl=2, rr=6),
             op(mult=1, eg=1, tl=0, ar=15, dr=4, sl=2, rr=6),
     0x04),
]


def melodic(path, count):
    """A few imported instruments to fill the six melodic channels.

    Imported material never ships - see LICENSE - so this is for local
    testing and the bank it writes is as untracked as its input.
    """
    from sbiimport import gather, load
    out, seen = [], set()
    for p in gather([path]):
        try:
            pa = load(p)
        except (ValueError, IndexError):
            continue
        #   Spread across ratios rather than taking the first N
        #   alphabetically, which would be six basses.
        if pa.ratio in seen:
            continue
        seen.add(pa.ratio)
        out.append(pa)
        if len(out) >= count:
            break
    return out


def song(patch, poly):
    """A scale, a chord and a bend, on channel 0.

    Deliberately plain.  The first thing anybody needs to know is
    whether the notes are the RIGHT notes, and anything musical would
    hide a semitone error inside an arrangement.

    The scale is an octave up from A3 to A4, so it crosses a block
    boundary and lands on the one note whose pitch is known exactly -
    A4 is the anchor the whole F-number table was measured against.
    """
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    add(0, 0xC0, patch)

    #  A3 up to A4, one note at a time.
    for n in (57, 59, 61, 62, 64, 66, 68, 69):
        add(0, 0x90, n, 100)
        add(48, 0x80, n, 0)

    add(96, 0x90, 69, 100)
    if poly:
        #  A chord, which needs POLY and more than one voice - so it
        #  is also the test of whether the spread worked.
        add(0, 0x90, 73, 100)
        add(0, 0x90, 76, 100)
    add(192, 0x80, 69, 0)
    if poly:
        add(0, 0x80, 73, 0)
        add(0, 0x80, 76, 0)

    #  And a bend across a whole tone, up and back, on one held note.
    #  Vibrato and portamento reach the chip the same way, so this is
    #  all three of them being tested at once.
    add(96, 0x90, 69, 100)
    for v in (0x2000, 0x2800, 0x3000, 0x3FFF, 0x3000, 0x2800,
              0x2000, 0x1800, 0x1000, 0x0000, 0x1000, 0x2000):
        add(12, 0xE0, v & 0x7F, (v >> 7) & 0x7F)
    add(96, 0x80, 69, 0)

    add(0, 0xFF, 0x2F, 0x00)
    return bytes(ev)


#   The running order, printed as well as played - a section that is
#   silent when it should not be is only diagnosable if you know
#   which one it was.
CCPLAN = [
    'velocity      5 notes, 127 100 70 40 15 - each quieter than the last',
    'CC 74         one held note, brightness 0 up to 127 and back',
    'CC 71         one held note, feedback stepped through all 8',
    'CC 73         3 notes, attack fast then slower then slowest',
    'CC 75         3 notes, decay fast then slower then slowest',
    'CC 72         3 notes, release fast then slower then slowest',
    'CC 64         pedal DOWN, 4 staccato notes, they should all ring',
    'CC 64         pedal UP - all four stop together',
    'CC 11         one held note, expression down to nothing and BACK UP',
    '  the return is the part that matters - a SID cannot do it',
    'CC 7          TWO notes on two channels, fader on channel 0 only',
    '  the second note must not move - on a SID it would',
    'CC 121        reset, then one plain note - the patch as authored',
]


def ccsong(patch):
    """One controller a section, two beats of silence between.

    Nothing musical anywhere, for the same reason the scale fixture
    has none: a tune hides a wrong nibble inside an arrangement.
    """
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    def cc(n, v, delay=0):
        add(delay, 0xB0, n, v)

    def note(n, vel, hold, gap=0):
        add(0, 0x90, n, vel)
        add(hold, 0x80, n, 0)
        if gap:
            add(gap, 0xB0, 0x7A, 0x00)      # local control, a no-op pad

    GAP = 192                               # two beats

    add(0, 0xC0, patch)

#   1.  Velocity.  Uneven steps, because total level is logarithmic
#       and even steps in the controller are not even to the ear.
    for v in (127, 100, 70, 40, 15):
        note(69, v, 72)
        add(24, 0xB0, 0x7A, 0x00)

#   2.  CC 74, brightness, under ONE held note - it is heard for as
#       long as the note lasts, so a live sweep is the whole point.
    add(GAP, 0x90, 69, 100)
    for v in (0, 16, 32, 48, 64, 80, 96, 112, 127,
              112, 96, 80, 64, 48, 32, 16, 0):
        cc(0x4A, v, 24)
    add(24, 0x80, 69, 0)
    cc(0x4A, 64)

#   3.  CC 71, feedback.  Eight states, so eight steps and no more -
#       a finer sweep would just repeat itself.
    add(GAP, 0x90, 69, 100)
    for v in (0, 18, 36, 54, 72, 90, 108, 127):
        cc(0x47, v, 48)
    add(48, 0x80, 69, 0)
    cc(0x47, 0)

#   4, 5, 6.  The envelope trio, on SEPARATE notes.  These take
#       effect at the next note on by decision, so a sweep under a
#       held note would prove nothing and would look exactly like
#       the feature being broken.
#
#       96 rather than 127 at the slow end: the mapping puts 127 at
#       rate 1, which on this chip is seconds, and a correct
#       implementation would sound like silence.
#       And the release section holds its gap open for two beats
#       rather than half of one.  A release is only audible AFTER
#       the note off and the next note on drops KEY-ON again, so
#       that gap is the entire window the controller can be heard
#       in - and the slowest setting takes several times half a
#       beat.  Attack and decay do not want it: both happen with
#       the key still down, and the silence only makes the section
#       harder to follow.
    for num in (0x49, 0x4B, 0x48):
        tail = 192 if num == 0x48 else 48
        add(GAP, 0xB0, 0x7A, 0x00)
        for v in (0, 56, 96):
            cc(num, v)
            note(69, 100, 144)
            add(tail, 0xB0, 0x7A, 0x00)
        cc(num, 0)

#   7.  The pedal.  Four staccato notes that should all still be
#       ringing when the fourth ends, then stop together on the lift.
    add(GAP, 0xB0, 0x40, 127)
    for n in (57, 61, 64, 69):
        add(0, 0x90, n, 100)
        add(24, 0x80, n, 0)
        add(24, 0xB0, 0x7A, 0x00)

    cc(0x40, 0, 192)

#   8.  CC 11, expression, under ONE held note - down to nothing and
#       BACK UP, which is the entire claim.  A SID cannot do the
#       second half: its sustain is a ceiling the envelope can only
#       fall to, so _benitoVExpr carries an explicit refusal.  Total
#       level is a direct attenuator and _herbieVApply rebuilds it
#       from the patch shadow every time, so both directions sound.
#
#       A section that only faded away would look exactly like this
#       one working.  The return is what to listen for.
    add(GAP, 0x90, 69, 100)
    for v in (127, 96, 64, 32, 8, 0, 8, 32, 64, 96, 127):
        cc(0x0B, v, 36)
    add(36, 0x80, 69, 0)
    cc(0x0B, 127)

#   9.  CC 7, and that it is PER CHANNEL.  Two FM voices sound
#       together, a fifth apart so they are told apart by ear, on
#       channels 0 and 1.  The fader moves on channel 0 ONLY.
#
#       Channel 1 holding its level throughout is the result.  On a
#       SID this controller is master volume for the whole chip and
#       the pair would move together - the OPL has a total level per
#       operator, so nothing has to be shared.
    add(GAP, 0xC1, patch)
    add(0, 0x90, 69, 100)
    add(0, 0x91, 62, 100)
    for v in (127, 96, 64, 32, 8, 0, 8, 32, 64, 96, 127):
        cc(0x07, v, 36)
    add(36, 0x80, 69, 0)
    add(0, 0x81, 62, 0)
    cc(0x07, 127)

#   10. Reset, then one plain note - the patch exactly as authored.
    add(GAP, 0xB0, 0x79, 0x00)
    note(69, 100, 192)

    add(96, 0xFF, 0x2F, 0x00)
    return bytes(ev)


MODPLAN = [
    'vibrato       one held note, wheel 0 up to 127 and back to 0',
    'glide         legato + portamento, four notes climbing - each',
    '              one SLIDES to the next instead of jumping',
    'glide time    the same four, slower',
    'all three     a held note with the wheel up, bent, while it',
    '              is still gliding - they must ADD, not fight',
]


def modsong(patch):
    """Vibrato, then glide, then all of it at once.

    The last section is the point.  Each alone proves only that it
    arrives; together is what proves they COMPOSE - and three
    features that each work but cannot be combined is a worse
    outcome than one that plainly does not, because it looks like
    success right up until somebody uses two of them.
    """
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    def cc(n, v, delay=0):
        add(delay, 0xB0, n, v)

    GAP = 192

    add(0, 0xC0, patch)

#   1.  Vibrato alone.  The wheel up and back under one held note.
    add(0, 0x90, 69, 100)
    for v in (0, 16, 32, 48, 64, 80, 96, 112, 127,
              112, 96, 80, 64, 48, 32, 16, 0):
        cc(0x01, v, 24)
    add(24, 0x80, 69, 0)

#   2.  Glide alone.  CC 68 as well as CC 65 - the glide is seated
#       on a LEGATO CONTINUATION, so without the legato switch the
#       notes retrigger and there is nothing to glide from.  This
#       catches everybody once.
#
#       Overlapping note ons with no note off between them, which
#       is what a continuation IS.
    add(GAP, 0xB0, 0x44, 127)
    cc(0x41, 127)
    cc(0x05, 40)

    add(0, 0x90, 57, 100)
    for n in (60, 64, 69):
        add(96, 0x90, n, 100)
    add(192, 0x80, 69, 0)

#   3.  The same again with a longer glide time, so a wrong step
#       table shows up as the two sections sounding alike.
    cc(0x05, 100, GAP)

    add(0, 0x90, 57, 100)
    for n in (60, 64, 69):
        add(96, 0x90, n, 100)
    add(288, 0x80, 69, 0)

#   4.  All three.  A glide still running, the wheel up, and a bend
#       on top - every one of them an offset in 256ths of a
#       semitone, so they must ADD.
    cc(0x01, 64, GAP)

    add(0, 0x90, 57, 100)
    add(48, 0x90, 69, 100)

    for v in (0x2000, 0x2A00, 0x3400, 0x3FFF, 0x3400, 0x2A00,
              0x2000, 0x1600, 0x0C00, 0x0000, 0x0C00, 0x2000):
        add(24, 0xE0, v & 0x7F, (v >> 7) & 0x7F)

    add(96, 0x80, 69, 0)

    cc(0x01, 0)
    cc(0x41, 0)
    cc(0x44, 0)

    add(96, 0xFF, 0x2F, 0x00)
    return bytes(ev)


POLYPLAN = [
    'nine         a nine note chord, all at once - every voice',
    'arpeggio     nine notes entering one at a time, then all off',
    'middle       three notes, the MIDDLE one released - the other',
    '             two must keep sounding, and it must actually stop',
    'steal        ten notes onto nine voices - the FIRST one goes',
    'pedal        four notes, pedal down, all four ring on and stop',
    '             together when it lifts',
]


#   Nine notes that are unmistakably nine.  Stacked fourths rather
#   than a triad: every voice lands on its own pitch class, so a
#   missing one is a hole rather than a slightly thinner chord.
NINE = (45, 50, 55, 60, 65, 70, 75, 80, 85)


def polysong(patch):
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    def cc(n, v, delay=0):
        add(delay, 0xB0, n, v)

    GAP = 192

    add(0, 0xC0, patch)

#   1.  All nine at once.
    for n in NINE:
        add(0, 0x90, n, 100)
    add(288, 0x80, NINE[0], 0)
    for n in NINE[1:]:
        add(0, 0x80, n, 0)

#   2.  The same nine entering one at a time, so a voice that never
#       arrives can be counted rather than guessed at.
    add(GAP, 0xB0, 0x7A, 0x00)
    for n in NINE:
        add(0, 0x90, n, 100)
        add(36, 0xB0, 0x7A, 0x00)
    add(192, 0x80, NINE[0], 0)
    for n in NINE[1:]:
        add(0, 0x80, n, 0)

#   3.  THE ONE THAT MATTERS.  Three notes, release the middle.
#
#       Getting note off wrong here does not drop a note, it
#       STRANDS one - sounding for ever with no note off that can
#       ever find it - and a plain chord test passes either way.
#
#       Two things to hear: the outer two keep going, and the
#       middle one actually stops.
    add(GAP, 0xB0, 0x7A, 0x00)
    for n in (60, 64, 67):
        add(0, 0x90, n, 100)
    add(192, 0x80, 64, 0)
    add(288, 0x80, 60, 0)
    add(0, 0x80, 67, 0)

#   4.  Ten onto nine.  It has to steal, and it has to steal the
#       OLDEST - so the first note is the one that goes and the
#       last nine are what is left.  A wrong round robin still
#       sounds like a chord, it just loses the wrong voice.
    add(GAP, 0xB0, 0x7A, 0x00)
    for n in NINE:
        add(0, 0x90, n, 100)
        add(24, 0xB0, 0x7A, 0x00)
    add(0, 0x90, 90, 100)
    add(288, 0x80, 90, 0)
    for n in NINE:
        add(0, 0x80, n, 0)

#   5.  The pedal, with more than one voice under it.
    add(GAP, 0xB0, 0x40, 127)
    for n in (60, 64, 67, 72):
        add(0, 0x90, n, 100)
        add(24, 0x80, n, 0)
        add(24, 0xB0, 0x7A, 0x00)
    cc(0x40, 0, 288)

    add(192, 0xFF, 0x2F, 0x00)
    return bytes(ev)


STRESSPLAN = [
    'nine idle     nine voices sounding, NOTHING modulating -',
    '              yellow should be a hairline.  If it is wide the',
    '              gate is broken and the cost is a bug, not a price',
    'nine moving   the same nine with the wheel up and a bend',
    '              running - yellow at full width.  This is the',
    '              number, and it is only a number because the',
    '              hairline came immediately before it',
]


def stresssong(patch):
    """Nine voices idle, then the same nine all modulating.

    Every other fixture exercises one thing at a time, which finds
    out whether it works and nothing about what it costs.  This is
    the opposite and it is deliberately the worst case: nine
    _herbieVPitch calls a tick, four port writes each.
    """
    ev = bytearray()

    def add(delay, *b):
        ev.extend(vlq(delay))
        ev.extend(b)

    def cc(n, v, delay=0):
        add(delay, 0xB0, n, v)

    GAP = 192

    add(0, 0xC0, patch)

#   1.  Nine voices, nothing moving.  The walk still runs and still
#       tests every voice - this is what that costs.
    cc(0x01, 0)
    for n in NINE:
        add(0, 0x90, n, 100)
    add(384, 0x80, NINE[0], 0)
    for n in NINE[1:]:
        add(0, 0x80, n, 0)

#   2.  The same nine, everything moving.  The wheel up before the
#       notes so that the first tick they exist for is already a
#       full one - starting the wheel afterwards would put a
#       comparison boundary in the middle of the section.
    cc(0x01, 127, GAP)

    for n in NINE:
        add(0, 0x90, n, 100)

    for v in (0x2400, 0x2800, 0x2C00, 0x3000, 0x2C00, 0x2800,
              0x2000, 0x1C00, 0x1800, 0x1400, 0x1800, 0x2000):
        add(32, 0xE0, v & 0x7F, (v >> 7) & 0x7F)

    add(96, 0x80, NINE[0], 0)
    for n in NINE[1:]:
        add(0, 0x80, n, 0)

    cc(0x01, 0)

    add(192, 0xFF, 0x2F, 0x00)
    return bytes(ev)


def playable(bank, patch, poly, cc=False, mod=False, pol=False,
             stress=False):
    """MThd, MTrk, the bank, and a map pointing channel 0 at the OPL."""
    if stress:
        trk = stresssong(patch)
    elif pol:
        trk = polysong(patch)
    elif mod:
        trk = modsong(patch)
    elif cc:
        trk = ccsong(patch)
    else:
        trk = song(patch, poly)
    chan = default_map()
    chan[0] = [DEV_OPL, (FLG_POLY if poly else 0) | 0]

    #  A second FM channel, for the controller fixture's CC 7
    #  section and nothing else - the whole point of that section is
    #  a voice on another channel that must NOT move, and one
    #  channel cannot show it.  Only for --cc, so no other fixture's
    #  map changes.
    if cc:
        chan[1] = [DEV_OPL, 1]

    #  M65D BEFORE M65B, which is the order every working fixture uses
    #  and is not cosmetic: the patch loader reads records until a read
    #  FAILS, so anything after the bank is read as another record.  Put
    #  the map last and its chunk tag becomes a descriptor claiming a
    #  vast size, the read runs off the end of the file, and the load
    #  dies at the very end having already stored every patch correctly.
    #  Which is exactly what it did - error 272, with the bank in memory.
    out = chunk(b'MThd', struct.pack('>HHH', 0, 1, 96))
    out += chunk(b'MTrk', trk)
    out += devmap_chunk(chan)
    out += chunk(b'M65B', bank)
    return out


def main():
    ap = argparse.ArgumentParser(
        description='Build an OPL test bank with a rhythm mode kit.')
    ap.add_argument('-o', '--out', required=True)
    ap.add_argument('--sbi', help='a collection to take melodic patches from')
    ap.add_argument('--melodic', type=int, default=0,
                    help='how many melodic patches to add')
    ap.add_argument('--mid',
                    help='also write a playable SMF here: a scale, a '
                         'chord and a bend on channel 0, with a map '
                         'pointing it at the OPL')
    ap.add_argument('--patch', type=int, default=5,
                    help='which patch the SMF selects (default 5, REED '
                         '- the melodic one, and the only patch here '
                         'without a fixed note)')
    ap.add_argument('--poly', action='store_true',
                    help='map channel 0 POLY, and put a chord in the SMF')
    ap.add_argument('--stress', action='store_true',
                    help='write the WORST CASE fixture - nine voices '
                         'idle, then nine all modulating under a '
                         'bend.  Implies --poly')
    ap.add_argument('--polytest', action='store_true',
                    help='write the POLY fixture - nine voices, note '
                         'off matching, and stealing.  Implies --poly')
    ap.add_argument('--mod', action='store_true',
                    help='write the MODULATION fixture - vibrato, '
                         'glide, and both together under a bend')
    ap.add_argument('--cc', action='store_true',
                    help='write the CONTROLLER fixture instead of the '
                         'scale - velocity, 71, 72, 73, 74, 75 and the '
                         'pedal, one to a section')
    a = ap.parse_args()

    body = b''
    idx = 0

    print('rhythm kit -')
    for name, role, note, mod, car, c0 in KIT:
        body += opl_patch(idx, name, mod, car, c0, role=role, fixed=note)
        print('  %2d  %-4s %-8s fixed note %3d  $C0 $%02X'
              % (idx, OPL_ROLES[role], name, note, c0))
        idx += 1

    print()
    print('melodic, ours -')
    for name, mod, car, c0 in OURS:
        body += opl_patch(idx, name, mod, car, c0)
        print('  %2d  %-8s sustaining, FM, feedback %d'
              % (idx, name, (c0 >> 1) & 7))
        idx += 1

    if a.melodic:
        if not a.sbi:
            ap.error('--melodic needs --sbi')
        got = melodic(a.sbi, a.melodic)
        print()
        print('melodic, one per ratio so they are not six of the same thing -')
        for pa in got:
            body += opl_patch(idx, pa.name, pa.mod, pa.car, pa.c0,
                              transpose=pa.transpose)
            print('  %2d  %-16s ratio %2d:%-2d  %s'
                  % (idx, pa.name[:16], pa.ratio[0], pa.ratio[1],
                     'additive' if pa.additive else 'FM'))
            idx += 1

    open(a.out, 'wb').write(chunk(b'M65B', body))
    print()
    print('wrote %s, %d patches, %d bytes' % (a.out, idx, len(body)))

    if a.mid:
        if a.patch >= idx:
            ap.error('--patch %d, but the bank only has %d'
                     % (a.patch, idx))
        open(a.mid, 'wb').write(playable(body, a.patch,
                                         a.poly or a.polytest
                                         or a.stress,
                                         a.cc, a.mod, a.polytest,
                                         a.stress))
        print('wrote %s, playing patch %d on channel 0%s'
              % (a.mid, a.patch, ', POLY' if a.poly else ''))

        if a.cc or a.mod or a.polytest or a.stress:
            print()
            print('running order, two beats of silence between each -')
            n = 0
            plan = (STRESSPLAN if a.stress
                    else POLYPLAN if a.polytest
                    else MODPLAN if a.mod else CCPLAN)
            for line in plan:
                if line.startswith('  '):
                    print('      %s' % line.strip())
                else:
                    n += 1
                    print('  %d.  %s' % (n, line))
        if a.sbi:
            print()
            print('*** --sbi was used, so this file CONTAINS IMPORTED')
            print('*** INSTRUMENTS.  It is local testing material and must')
            print('*** not be committed - see LICENSE, "No third party')
            print('*** instrument data".  Build without --sbi for anything')
            print('*** that ships.')
    print()
    print('SD and HH share channel 7\'s pitch, TOM and TC share channel 8\'s -')
    print('so each pair is set to the same fixed note (%d and %d) rather than'
          % (NOTE_SD, NOTE_TOM))
    print('letting whichever sounded last retune the other.')


if __name__ == '__main__':
    main()
