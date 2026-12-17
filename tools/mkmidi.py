"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Build a test Standard MIDI File without going near a DAW.

The DAW is the right tool for anything musical, but a test that has to
put an exact note on an exact voice at an exact tick is easier to write
than it is to draw - and easier to read back in six months.

    python tools/mkmidi.py ring1 --out test/ring1.mid

Then give it a bank and a channel map the usual way:

    python tools/mkbank.py devmap --mid test/ring1.mid --base none ...
"""
import argparse
import struct

PPQN = 96
BEAT = PPQN
BAR = PPQN * 4
HALF = PPQN * 2


def vlq(n):
    #	A negative delta is always a fixture bug - a controller placed
    #	before tick zero, usually.  It used to HANG rather than fail:
    #	shifting a negative right in Python never reaches zero.
    assert n >= 0, 'negative delta %d - an event before tick zero?' % n
    out = bytes([n & 0x7F])
    n >>= 7
    while n:
        out = bytes([(n & 0x7F) | 0x80]) + out
        n >>= 7
    return out


class Score(object):
    """Absolute-time events, sorted and delta-encoded on the way out.

    Note off sorts before note on at the same tick, which is what lets a
    part hand its voice straight to the next note instead of asking the
    allocator for a second one.
    """

    def __init__(self):
        self.ev = []

    def add(self, tick, order, data):
        self.ev.append((tick, order, len(self.ev), data))

    def prog(self, tick, ch, prg):
        self.add(tick, 0, bytes([0xC0 | ch, prg]))

    def cc(self, tick, ch, num, val):
        self.add(tick, 0, bytes([0xB0 | ch, num, val]))

    def note(self, tick, ch, key, length, vel=100):
        self.add(tick, 2, bytes([0x90 | ch, key, vel]))
        self.add(tick + length, 1, bytes([0x80 | ch, key, 0]))

    def cc14(self, tick, ch, msb_cc, lsb_cc, value):
        """A 14 bit controller, MSB first.

        MSB first is not a style choice - receiving an MSB zeroes the
        LSB, the way the MIDI spec says it should, so the halves in the
        other order would throw the fine half away.
        """
        self.cc(tick, ch, msb_cc, (value >> 7) & 0x7F)
        self.cc(tick, ch, lsb_cc, value & 0x7F)

    def sweep(self, tick, ticks, ch, lo, hi, bits=7, step=3):
        """Ramp the filter cutoff from lo to hi over ticks.

        lo and hi are 14 bit.  bits=7 sends CC 74 alone, which is all a
        single controller lane can carry; bits=14 adds CC 48 under it.

        A 7 bit sweep can only ever produce (hi - lo) / 128 distinct
        cutoffs no matter how often it is sent, so a sweep meant to
        compare the two has to ask for more positions than that - which
        means either a narrow range or a slow one.  Sweeping the whole
        range in 128 steps gets 128 cutoffs either way and proves
        nothing at all.
        """
        n = ticks // step
        for i in range(n + 1):
            v = lo + (hi - lo) * i // n
            if bits == 7:
                self.cc(tick + i * step, ch, 74, v >> 7)
            else:
                self.cc14(tick + i * step, ch, 74, 48, v)

    def bend(self, tick, ch, value):
        """Pitch wheel, 0 to 16383, centre 8192."""
        self.add(tick, 0, bytes([0xE0 | ch, value & 0x7F, (value >> 7) & 0x7F]))

    def bendrange(self, tick, ch, semitones):
        """RPN 0 - how far the wheel reaches, in semitones."""
        self.cc(tick, ch, 101, 0)
        self.cc(tick, ch, 100, 0)
        self.cc(tick, ch, 6, semitones)

    def ccramp(self, tick, ticks, ch, num, lo, hi, step=12):
        n = ticks // step
        for i in range(n + 1):
            self.cc(tick + i * step, ch, num, lo + (hi - lo) * i // n)

    def bendramp(self, tick, ticks, ch, lo, hi, step=6):
        n = ticks // step
        for i in range(n + 1):
            self.bend(tick + i * step, ch, lo + (hi - lo) * i // n)

    def tempo(self, bpm, tick=0):
        us = int(round(6e7 / bpm))
        self.add(tick, 0, b'\xFF\x51\x03' + struct.pack('>I', us)[1:])

    def render(self):
        body = b''
        last = 0
        for tick, _, _, data in sorted(self.ev):
            body += vlq(tick - last) + data
            last = tick
        body += vlq(0) + b'\xFF\x2F\x00'

        head = struct.pack('>HHH', 0, 1, PPQN)
        return (b'MThd' + struct.pack('>I', 6) + head +
                b'MTrk' + struct.pack('>I', len(body)) + body)


# --------------------------------------------------------------- tests
def ring1():
    """Ring modulation, in three parts, on two voices of one SID.

    Channel 0 is the carrier on chip voice 1, channel 1 the silent
    modulator on chip voice 0 - the SID rings voice n against voice
    n-1, so they have to be adjacent and in that order.

    Part 1  the modulator holds still and the carrier plays a melody,
            so the timbre changes with the interval between them
    Part 2  the carrier holds still and the modulator moves, which is
            the same relationship heard from the other side
    Part 3  part 1 again on a plain triangle, for the A/B

    The modulator's note ends where each part does, but its OSCILLATOR
    keeps running at that frequency - the frequency registers hold
    whatever was last written to them. It is re-noted each part only so
    the file says what it means.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 0)                     # carrier, ring
    s.prog(0, 1, 1)                     # modulator, silent

    # Part 1 - modulator parked on C3, carrier walks a C major arpeggio
    s.note(0, 1, 48, BAR * 4)
    mel = [60, 64, 67, 72, 67, 64, 60, 60]
    for i, k in enumerate(mel):
        s.note(i * HALF, 0, k, HALF)

    # Part 2 - carrier parked on C4, modulator walks
    t = BAR * 4
    s.note(t, 0, 60, BAR * 4)
    for i, k in enumerate([48, 52, 55, 58, 60, 62, 54, 48]):
        s.note(t + i * HALF, 1, k, HALF)

    # Part 3 - the same as part 1, plain triangle
    t = BAR * 8
    s.prog(t, 0, 2)
    s.note(t, 1, 48, BAR * 4)
    for i, k in enumerate(mel):
        s.note(t + i * HALF, 0, k, HALF)

    return s


def sync1():
    """Hard sync, same two voices - a sawtooth carrier this time.

    Sync restarts the carrier's oscillator every time the modulator's
    completes a cycle, so the MODULATOR sets the pitch you hear and the
    carrier sets the timbre. That is backwards from ring mod, and it is
    why sweeping the carrier under a held modulator is the classic
    screaming lead.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 3)                     # carrier, sawtooth + sync
    s.prog(0, 1, 1)                     # modulator, silent

    # Modulator holds the pitch, carrier sweeps up in semitones
    s.note(0, 1, 48, BAR * 4)
    for i in range(8):
        s.note(i * HALF, 0, 48 + i * 2, HALF)

    # Now the other way about - carrier parked, modulator plays the tune
    t = BAR * 4
    s.note(t, 0, 60, BAR * 4)
    for i, k in enumerate([48, 50, 52, 55, 52, 50, 48, 48]):
        s.note(t + i * HALF, 1, k, HALF)

    return s


def sync2(res=64):
    """A sync lead under a resonant filter sweep, 7 bit against 14.

    Everything is held still except the filter: the modulator parks on
    C3 so the pitch never moves, and the carrier parks on D5 so the
    sync timbre never moves either.  D against C is deliberately not a
    round ratio - an octave or a fifth syncs to something close to
    harmonic and sounds tame.

    Bars 1-2 and 3-4 are the same NARROW sweep - a thousand of the
    fourteen bit range, which is eight steps of CC 74 and no more -
    first without the low byte and then with it.  Eight discrete jumps
    against a glide is not a subtle difference, and at full resonance
    each jump rings.

    Bars 5-8 then sweep the whole range up and down with the low byte
    in, because that is the one that sounds like something.

    Resonance defaults to 64 rather than the top.  A resonant peak is
    what makes the stepping audible, but the MEGA65's filters are not
    the chip's and are not kind, so --res is there to go up or down
    from a setting that will not take anybody's ears off.

    The cutoff is eleven bits, so across that range CC 74 alone can
    reach eight cutoffs and the pair can reach 128.  If bars 3-4 sound
    the same as bars 1-2, the low byte is not reaching the chip.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 3)                     # carrier, sawtooth + sync
    s.prog(0, 1, 1)                     # modulator, silent

    s.cc(0, 0, 70, 1)                   # low pass, and route us into it
    s.cc(0, 0, 71, res)                 # see --res

    s.note(0, 1, 48, BAR * 8)           # modulator parked on C3
    for i in range(16):                 # carrier retriggered on D5
        s.note(i * HALF, 0, 74, HALF)

    # The narrow A/B - 1024 of 16383, so CC 74 alone has eight steps
    s.sweep(0, BAR * 2, 0, 6144, 7168, bits=7)
    s.sweep(BAR * 2, BAR * 2, 0, 6144, 7168, bits=14)

    # Then the whole range, properly, for the sound of it
    s.sweep(BAR * 4, BAR * 2, 0, 0, 16383, bits=14)
    s.sweep(BAR * 6, BAR * 2, 0, 16383, 0, bits=14)

    return s


def demo1():
    """Everything at once, sixteen bars of A minor.

        ch 0   SID0 voice 1   sync lead carrier, filtered
        ch 1   SID0 voice 0   its silent modulator
        ch 2   SID1 voice 0   bass, with mod wheel and a bend
        ch 3   SID2 voice 0   POLY pad, spreading to 6, 7 and 8
        ch 9   DAC voice 0    kick and snare, PERKEY
        ch 10  DAC voice 1    hats, PERKEY

    The SIDs are wired R, R, L, L, so the lead and the bass come out
    of the right and the pad out of the left.  The drums are on the
    DACs and can be panned properly, so they sit in the middle and
    hold the two sides together.

    Chip 0 belongs entirely to the lead, which is what lets its filter
    sweep without touching anything else - the filter is chip state,
    and sharing a chip means sharing it.

    The lead's PITCH is on the modulator and its TIMBRE on the
    carrier, because that is how hard sync works: the carrier's
    oscillator restarts every time the modulator's completes a cycle.
    So the melody goes to channel 1 and channel 0 follows it a
    nineteenth above, which keeps the timbre constant while the tune
    moves.

    It builds: drums, then bass, then pad, then the lead over the top
    with the filter opening and closing under it.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 0)                     # sync carrier
    s.prog(0, 1, 1)                     # silent modulator
    s.prog(0, 2, 2)                     # bass
    s.prog(0, 3, 3)                     # pad

    s.cc(0, 9, 7, 110)                  # kick and snare, centred
    s.cc(0, 9, 10, 64)
    s.cc(0, 10, 7, 85)                  # hats, a little to the right
    s.cc(0, 10, 10, 80)

    s.bendrange(0, 2, 12)               # an octave of wheel on the bass

    # i - VI - III - VII, a bar each: root for the bass, triad for the pad
    prog = [(33, [57, 60, 64]),         # Am
            (29, [53, 57, 60]),         # F
            (36, [60, 64, 67]),         # C
            (31, [55, 59, 62])]         # G

    EIGHTH = BEAT // 2

    # ---- drums, all sixteen bars
    for bar in range(16):
        t = bar * BAR
        s.note(t, 9, 36, BEAT, 110)
        s.note(t + BEAT * 2, 9, 36, BEAT, 110)
        s.note(t + BEAT, 9, 38, BEAT, 100)

        for e in range(8):
            s.note(t + e * EIGHTH, 10, 42, EIGHTH, 70)

        # A roll closes each eight bar phrase.  It replaces the
        # backbeat rather than joining it - channel 9 is one DAC voice,
        # so two snares at once is one snare cutting the other, and the
        # roll may as well own the beat.
        if bar % 8 == 7:
            for e in range(4):
                s.note(t + BEAT * 3 + e * (EIGHTH // 2), 9, 38,
                       EIGHTH // 2 - 2, 90 + e * 10)
        else:
            s.note(t + BEAT * 3, 9, 38, BEAT, 100)

    # ---- bass from bar 3
    patt = [0, 0, 12, 0, 0, 12, 0, 7]
    for bar in range(2, 16):
        t = bar * BAR
        root = prog[bar % 4][0]
        for e, off in enumerate(patt):
            s.note(t + e * EIGHTH, 2, root + off, EIGHTH - 4, 100)

    # ---- pad from bar 7
    for bar in range(6, 16):
        t = bar * BAR
        for k in prog[bar % 4][1]:
            s.note(t, 3, k, BAR - 8, 85)

    # ---- lead from bar 11, pitch on the modulator, timbre on the carrier
    # The middle number is how far the carrier sits above the melody,
    # and it is the timbre control.  A round ratio syncs to something
    # close to harmonic and sounds tame - +12 is an octave, 2:1, and
    # the mildest of these - so it opens out bar by bar and the tone
    # gets harder as the solo goes on.  That climb IS the sync sound;
    # it is what a player would be doing with a knob.
    tune = [(10, 12, [(69, BEAT), (72, BEAT), (71, BEAT), (69, BEAT)]),
            (11, 16, [(65, BEAT), (69, BEAT), (67, BEAT), (65, BEAT)]),
            (12, 20, [(64, BEAT), (67, BEAT), (72, BEAT), (67, BEAT)]),
            (13, 24, [(74, BEAT), (71, BEAT), (67, BEAT), (62, BEAT)]),
            (14, 20, [(69, BEAT * 2), (72, BEAT * 2)]),
            (15, 17, [(69, BEAT * 4)])]

    for bar, lift, notes in tune:
        t = bar * BAR
        for k, ln in notes:
            s.note(t, 1, k, ln, 100)
            s.note(t, 0, k + lift, ln, 110)
            t += ln

    # ---- the lead's filter, on its own chip
    lead = 10 * BAR
    s.cc(lead, 0, 70, 1)                # low pass, and route the lead in
    s.cc(lead, 0, 71, 64)               # enough resonance to hear it move

    s.sweep(lead, BAR, 0, 2000, 14000, bits=14)
    s.sweep(lead + BAR, BAR, 0, 14000, 3000, bits=14)
    s.sweep(lead + BAR * 2, BAR, 0, 3000, 12000, bits=14)
    s.sweep(lead + BAR * 3, BAR, 0, 12000, 2000, bits=14)
    s.sweep(lead + BAR * 4, BAR * 2, 0, 2000, 16000, bits=14)

    # ---- mod wheel on the bass through the third phrase
    s.ccramp(12 * BAR, BAR, 2, 1, 0, 45)
    s.ccramp(14 * BAR, BAR, 2, 1, 45, 0)

    # ---- and a bend dive into the last phrase
    s.bendramp(13 * BAR + BEAT * 2, BEAT * 2, 2, 8192, 0)
    s.bend(14 * BAR, 2, 8192)

    return s


def wave1():
    """The wave table Delay command, at four speeds.

    Every part is the same four held notes on channel 0.  Only the patch
    changes:

        0  plain triangle - the reference, nothing moving at all
        1  TRI/SAW/J0, no delay - a step every 1/128 note, which at
           125bpm is 66 a second and reads as a TIMBRE rather than as
           two waveforms taking turns
        2  Delay 15 - about 225ms each, plainly an alternation
        3  three Delay 15s a side - about 675ms, slow enough to count

    Before the fix, parts 2 and 3 were indistinguishable from a single
    waveform: SBC #$10 wrapped, so every delay ran 241-255 pulses,
    longer than the note it was meant to be modulating.

    125bpm is chosen so a 1/128 note is 15ms, which makes the numbers
    above checkable by ear against a C64 raster player's 50Hz.
    """
    s = Score()
    s.tempo(125)

    keys = [48, 55, 60, 52]

    for part in range(4):
        t = part * BAR * 4
        s.prog(t, 0, part)

        for i, k in enumerate(keys):
            s.note(t + i * BAR, 0, k, BAR)

    return s


def pulse1():
    """The pulse table, and the pulse width working at all.

    Four parts, the same four held notes on channel 0 each time, all on
    the PULSE waveform - which until now was unusable, because the width
    was never written to the SID and the chip powered up at zero.

        0  no pulse table - the default $800, a plain square
        1  a static $100 - a narrow pulse, thin and nasal beside it
        2  the classic PWM sweep, $100 up and back about once every two
           seconds, which is the sound the table exists for
        3  a one way drift from $000 upward, ending pinned wide open -
           the saturation is the point, it should not click round

    125bpm again, so a 1/128 note is 15ms and a sweep rate of 50 moves
    the width by about 3300 a second - a full sweep in a little over a
    second.
    """
    s = Score()
    s.tempo(125)

    keys = [48, 55, 60, 52]

    for part in range(4):
        t = part * BAR * 4
        s.prog(t, 0, part)

        for i, k in enumerate(keys):
            s.note(t + i * BAR, 0, k, BAR)

    return s


def pulse2():
    """Bounds, bounce, once, and how a width starts.

    Held notes on channel 0, one patch a part, at 125bpm - so a 1/128
    note is 15ms and a sweep rate of 64 crosses the whole register in
    about a second.

        0  no bounds, a plain sweep from $200 - the control.  It is
           still opening when the note ends, which is the thing part 1
           is measured against
        1  the same start and rate, banded to B26.  It stops a third of
           the way up and FREEZES there, so it ends both narrower than
           part 0 and motionless while part 0 is still moving
        2  B48 and W16B - a PWM breathing in and out for ever, off
           THREE entries and no jump.  The one that has to sound good
           rather than merely correct
        3  sweeps to the top of B48, parks, and then the table widens
           the band to B0C - the sweep is still running, so it sets off
           again and ends at $CFF.  B0C and not B0F deliberately: $FFF
           is a spike one 4096th of a cycle wide and simply vanishes,
           which hides the very thing this part tests
        4  the same table with W64O - ONCE zeroed the rate at the
           bound, so widening the band changes nothing and it stays at
           $8FF.  3 and 4 must END DIFFERENTLY; if they sound the same,
           ONCE did nothing
        5  eight short repeated notes, hrp KEEP.  Each starts where the
           last ended, so the phrase drifts.  No two notes alike, and
           no click at any note on
        6  the same eight notes, hrp RANDOM.  Every note starts
           somewhere else in the register - scattered rather than
           drifting, which is what tells 5 and 6 apart.  RANDOM is the
           FULL register, so a note that lands near either end is thin
           or nearly absent; that is the design and not a fault

    The bank, which nothing else records:

        python tools/mkmidi.py pulse2 --out test/pulse2.mid
        python tools/mkbank.py devmap --mid test/pulse2.mid \
            --out test/pulse2.mma --base none --chan 0=SID0:0 \
            --voice 0=PULSE,0,0,15,8,Ctrl   --pulse 0=S200/W16 \
            --voice 1=PULSE,0,0,15,8,Bound  --pulse 1=B26/S200/W16 \
            --voice 2=PULSE,0,0,15,8,Bounce --pulse 2=B48/S400/W16B \
            --voice 3=PULSE,0,0,15,8,Park \
                --pulse 3=B48/S400/W64/D15/D15/B0C \
            --voice 4=PULSE,0,0,15,8,Once \
                --pulse 4=B48/S400/W64O/D15/D15/B0C \
            --voice 5=PULSE,0,0,15,8,Keep   --pulse 5=B48/W8B \
            --voice 6=PULSE,0,0,15,8,Rand   --pulse 6=B0F/W8B \
            --pwstart 5=KEEP --pwstart 6=RANDOM
    """
    s = Score()
    s.tempo(125)

    keys = [48, 55, 60, 52]

    for part in range(5):
        t = part * BAR * 4
        s.prog(t, 0, part)

        for i, k in enumerate(keys):
            s.note(t + i * BAR, 0, k, BAR)

    #  Short and repeated, because what 5 and 6 test is what happens AT
    #  a note on rather than during a note
    for part in (5, 6):
        t = part * BAR * 4
        s.prog(t, 0, part)

        for i in range(8):
            s.note(t + i * (BAR // 2), 0, 48 + (i % 2) * 7, BAR // 2)

    return s


def tempo1():
    """The same figure at two tempos.  Both halves must sound the same.

    Four parts, each two bars at 120bpm followed by the SAME two bars at
    60bpm:

        0  plain triangle - the reference.  Nothing is modulating, so
           this half-speeds and nothing else changes.  If this one
           sounds different between halves the fault is not the tables.
        1  TRI/D4/SAW/D4/J0 - eight steps a cycle, so four cycles a
           beat.  Four, in BOTH halves.
        2  the same at D8 - two cycles a beat, slow enough to count
           without concentrating
        3  a pulse sweep that runs up and back over one bar

    The test is not "does it sound nice", it is a count.  Hold the slow
    half against the fast one: the stutter must land on the same beats.

    Rene reads the tempo out of the file; Delia hears it as MIDI timing
    clock.  That makes this the A/B between them, and the DAW must be
    sending clock to the port for Delia's half to mean anything - with no
    clock Delia keeps its last tempo and the slow half comes out wrong,
    which is a true result rather than a broken test.
    """
    s = Score()

    for part in range(4):
        t = part * BAR * 4

        s.tempo(120, t)
        s.tempo(60, t + BAR * 2)

        s.prog(t, 0, part)

        for half in range(2):
            u = t + half * BAR * 2

            for bar in range(2):
                v = u + bar * BAR

                s.note(v, 0, 48, BEAT * 2)
                s.note(v + BEAT * 2, 0, 55, BEAT * 2)

    return s


def env1():
    """CC 72, 73 and 75 - release, attack and decay on a SID channel.

    These SET the patch's value rather than scaling it, and they take
    effect at the NEXT note on rather than under a sounding voice.  Both
    of those are decisions rather than accidents, so both are tested.

    Every part is the same four notes on channel 0 through one patch, so
    anything that changes is the controller and nothing else.

        0   the patch as designed - the reference
        1   CC 73 attack, 0/40/80/127 set BEFORE each note.  Instant,
            then an increasingly slow swell.
        2   CC 75 decay, the same four.  Wants a patch whose sustain is
            below its peak or there is nothing to hear.
        3   CC 72 release, the same four, on short notes with gaps so
            the tail is what you are listening to.
        4   the proof it does NOT follow a sounding note: a long note
            started with a fast attack, with CC 73 and CC 75 slammed to
            127 in the middle of it.  Nothing should happen.  The note
            after it is slow, which is the same controllers taking
            effect the only place they are meant to.
        5   CC 121, then part 0's first note again.  It should sound
            exactly as it did in part 0.

    Parts 1 to 3 each open with CC 121 so they do not inherit the part
    before them.
    """
    s = Score()
    s.tempo(120)
    s.prog(0, 0, 0)

    keys = [48, 52, 55, 60]
    vals = [0, 40, 80, 127]

    #	0 - the reference.  Nothing is sent at all.
    for i, k in enumerate(keys):
        s.note(i * BAR, 0, k, HALF)

    #	1, 2, 3 - one controller each, always set BEFORE the note
    for part, num in enumerate((73, 75, 72)):
        t = BAR * 4 * (part + 1)
        #	A beat early, so it cannot land after the controller set
        #	for this part's FIRST note, which sits at at - 1
        s.cc(t - BEAT, 0, 121, 0)

        for i, (k, v) in enumerate(zip(keys, vals)):
            at = t + i * BAR
            s.cc(at - 1, 0, num, v)
            s.note(at, 0, k, BEAT if num == 72 else HALF)

    #	4 - a sounding note must not follow the controller
    t = BAR * 16
    s.cc(t, 0, 121, 0)
    s.cc(t, 0, 73, 0)
    s.note(t + 1, 0, 48, BAR * 2)

    s.cc(t + BAR, 0, 73, 127)
    s.cc(t + BAR, 0, 75, 127)

    #	and the next note on, which does
    s.note(t + BAR * 2 + BEAT, 0, 48, BAR)

    #	5 - CC 121 hands the patch back
    t = BAR * 20
    s.cc(t, 0, 121, 0)
    s.note(t + BEAT, 0, keys[0], HALF)

    return s


def loop1():
    """CC 67 and CC 80, loop suppression, on a sample channel.

    The saw loops at sample 42092 for 2697, and is 64111 long - so
    there are 19322 samples of TAIL, about 440ms, that normal playback
    never reaches.  The loop runs until something stops it and playback
    never gets past it.  Suppressing the loop is the only way to hear
    that tail, which is the whole point: one sample, two endings.

        ch 9   DAC voice 0, the looping sampled saw

    Every note is six seconds long, which is four times the sample, so
    anything still sounding at the end of one is sounding because it
    LOOPED.

        0   the reference.  No pedal - it loops for the whole six
            seconds and stops because the note off says so.
        1   CC 67 down two seconds in.  The note should close out
            through its tail about 440ms later and then be SILENT for
            the remaining four seconds, with no click and no cut.
        2   CC 80 down BEFORE the note.  Same ending, but from the
            first pass - one second and a half of saw, then
            silence.  Two controller numbers, one control.
        3   CC 121, then the reference again.  It must loop like part
            0 did, which is what says the pedal lifts.

    Part 1 is the one that matters.  It is the only part that proves
    suppression reaches a note that is ALREADY sounding, which is why
    the control is on a pedal rather than in the file.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 9, 0)

    LONG = BAR * 3

    #	0 - the reference
    s.cc(BAR - BEAT, 9, 121, 0)
    s.note(BAR, 9, 60, LONG, 110)

    #	1 - the pedal, two seconds into a sounding note
    t = BAR * 5
    s.cc(t - BEAT, 9, 121, 0)
    s.note(t, 9, 60, LONG, 110)
    s.cc(t + BAR, 9, 67, 127)

    #	2 - CC 80, down before the note starts
    t = BAR * 9
    s.cc(t - BEAT, 9, 121, 0)
    s.cc(t - BEAT + 1, 9, 80, 127)
    s.note(t, 9, 60, LONG, 110)

    #	3 - and CC 121 puts it back
    t = BAR * 13
    s.cc(t - BEAT, 9, 121, 0)
    s.note(t, 9, 60, LONG, 110)

    return s


def port1():
    """CC 5 and CC 65, portamento, on a SID channel and a sample channel.

    A glide is a third pitch offset alongside the bend and the vibrato,
    and it is TRIGGERED by legato - glide when the note continues, jump
    when it does not.  So every part here overlaps its notes except the
    one that exists to show what happens when you do not.

        ch 0   SID0 voice 0, a sustained saw
        ch 9   DAC voice 0, the looping sampled saw

    An octave each way, because a glide you have to strain for is not a
    glide you can tell is wrong.  Each device gets four parts:

        0   legato on, portamento OFF.  The reference - the pitch
            JUMPS an octave and back, with no re-attack.
        1   CC 65 on, CC 5 = 40.  About half a second an octave.
        2   CC 5 = 72.  About two and a half seconds an octave, so the
            glide is still travelling for most of the note.
        3   portamento still on, but the notes no longer OVERLAP.
            Nothing should glide: each note attacks on its own pitch.
            That is the trigger rule, and it is the part that fails if
            the glide is seated from anything other than legato.

    Then CC 121, which puts both switches back.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 0)
    s.prog(0, 9, 0)

    LONG = BAR + BEAT

    for half, ch in enumerate((0, 9)):
        base = BAR + half * BAR * 16

        for part in range(4):
            t = base + part * BAR * 4

            s.cc(t - BEAT, ch, 121, 0)
            s.cc(t - BEAT + 1, ch, 68, 127)

            if part:
                s.cc(t - BEAT + 2, ch, 65, 127)
                s.cc(t - BEAT + 3, ch, 5, (0, 40, 72, 40)[part])

            if part == 3:
                #	No overlap, so no legato, so no glide
                for i, k in enumerate((48, 60, 48)):
                    s.note(t + i * BAR, ch, k, BEAT, 110)
            else:
                for i, k in enumerate((48, 60, 48)):
                    s.note(t + i * BAR, ch, k, LONG, 110)

        s.cc(base + BAR * 16 - BEAT, ch, 121, 0)

    return s


def leg1():
    """CC 68, legato, on a SID channel and a sample channel.

    A note on for a channel that is already sounding changes the PITCH
    instead of retriggering.  That only means anything when notes
    OVERLAP, so every legato part here overlaps them on purpose - which
    also tests the other half of it, because the note off for a key the
    voice has already left behind has to be dropped rather than
    stopping the phrase.

        ch 0   SID0 voice 0, a sustained saw
        ch 9   DAC voice 0, the long kick - pitched, NOT per key

    Each device gets the same four parts, SID first:

        0   the reference.  Four separate notes, gaps between them,
            legato off.  Four attacks.
        1   CC 68 on, the same four notes OVERLAPPING by a beat.  One
            attack and the pitch stepping under it.  A second attack
            anywhere in here is the bug.
        2   the arpeggio, which is the same feature and the reason
            there is not an arpeggio feature.  Thirty seconds of a
            three note figure at 1/32, each note one tick longer than
            its slot so the next one lands before the last one's off.
        3   CC 121, then two separate notes again - they must attack
            like part 0 did, which is what says CC 121 lifts it.

    The sample channel is deliberately not PERKEY.  On a PERKEY channel
    the key picks the PATCH and every sample plays at its own rate, so
    legato there changes nothing audible - a drum channel and a glide
    are a contradiction rather than a case to handle.
    """
    s = Score()
    s.tempo(120)

    s.prog(0, 0, 0)                     # sustained saw
    s.prog(0, 9, 0)                     # the long kick, pitched

    keys = [48, 52, 55, 60]
    ARP = 12                            # a 1/32 at 96 PPQN

    for half, ch in enumerate((0, 9)):
        base = half * BAR * 12

        #	0 - the reference.  Separate notes, legato off.
        s.cc(base, ch, 121, 0)
        for i, k in enumerate(keys):
            s.note(base + i * BAR, ch, k, BEAT, 110)

        #	1 - the same four, overlapping, legato on
        t = base + BAR * 4
        s.cc(t - BEAT, ch, 68, 127)
        for i, k in enumerate(keys):
            s.note(t + i * BEAT, ch, k, BEAT * 2, 110)

        #	2 - the arpeggio.  One tick of overlap is all it takes: the
        #	next note on lands before the last note off, so the voice
        #	never un-gates and the stale off is dropped.
        t = base + BAR * 8
        for i in range(BAR * 2 // ARP):
            s.note(t + i * ARP, ch, keys[i % 3], ARP + 1, 110)

        #	3 - CC 121 puts it back
        t = base + BAR * 10
        s.cc(t, ch, 121, 0)
        s.note(t + BEAT, ch, keys[0], BEAT, 110)
        s.note(t + BAR, ch, keys[3], BEAT, 110)

    return s


def denv1():
    """CC 73 and CC 72 on a SAMPLE channel - the DAC envelope, and that
    its clock starts when the VOICE sounds.

    Nothing tested the sample envelope before this.  env1 is a SID
    fixture - channel 0, a voice patch - and the two envelopes share
    only their controller numbers.

    Channel 9 is one DAC voice, PERKEY, so the key picks the patch.
    Everything here is note 36 bar one snare, so anything that changes
    is the controller and nothing else.

    Note 36 is deliberately a LONG kick, the open one cut at 1250ms.
    It once got that length by playing a short kick an octave down.  The
    first version of this used the synthesised 170ms one and could not
    test its own subject: an attack of 346ms against 170ms of audio
    never gets past half way, and one of 2.7s never starts, so three of
    the four test points sounded nearly the same and the fixture looked
    like an engine fault.  The sample has to outlast the longest thing being
    measured.

        0   the kit as designed - four hits, nothing sent
        1   CC 73 attack, 0/40/80/127 before each hit, on half bar
            notes.  Instant, a softened transient, a clear swell, then
            a swell so slow the sample runs out inside it.
        2   CC 72 release, the same four, on one beat notes with a bar
            of air after each so the tail is the only thing to listen
            to.  Note off falls at 500ms with 750ms of sample left, so
            the first three releases differ audibly and the fourth is
            slow enough that the data runs out first.
        3   a retrigger while the voice is still sounding: a kick
            held a whole bar and a snare started halfway through it,
            so the second note takes the voice while the first is
            still gated.  That is the case the gate clear in
            _benitoDACEnvOn guards, and it is a FAULT test - both
            notes must simply be there and swell normally.  The
            timing error it prevents is under a millisecond and
            nobody can hear it; what would be audible is the fault it
            would become if the clear were dropped and the voice were
            left waiting for a gate that had already been consumed.
        4   the shortest notes a MIDI file can express, one tick, four
            of them, with an attack set so they go pending.  Nothing
            should stick and nothing should hang.  CC 121 lands
            BEFORE the hit that follows, so that hit really is
            ordinary and really does say the channel came back - the
            first version left the attack standing and the "ordinary"
            hit came out quiet, which proved nothing about anything.
        5   CC 121, then part 0 again.  It should sound exactly as
            part 0 did, which is what says 3 and 4 left nothing
            behind.

    Every part opens with CC 121 so it does not inherit the one before
    it.  Parts 3 and 4 then set their own attack, because CC 121 puts
    it back to $FF - and $FF is the INSTANT path, which seats no
    pending phase at all.  A part that meant to test pending and
    opened with only a reset would test nothing.
    """
    s = Score()
    s.tempo(120)

    vals = [0, 40, 80, 127]

    #	The reference.  Nothing is sent at all.
    for i in range(4):
        s.note(i * BAR, 9, 36, HALF, 110)

    #	1 and 2 - one controller each, always set BEFORE the note
    for part, num in enumerate((73, 72)):
        t = BAR * 4 * (part + 1)
        #	A beat early, so it cannot land after the controller set for
        #	this part's FIRST note, which sits at at - 1
        s.cc(t - BEAT, 9, 121, 0)

        for i, v in enumerate(vals):
            at = t + i * BAR
            s.cc(at - 1, 9, num, v)
            s.note(at, 9, 36, HALF if num == 73 else BEAT, 110)

    #	3 - a second note takes the voice while the first is still
    #	gated, which is the case the gate clear in _benitoDACEnvOn
    #	guards.
    #
    #	279ms rather than the slowest there is: the kick is 170ms, so
    #	an attack of 2 seconds reaches under a tenth of full before the
    #	sample runs out and there is nothing left to listen to.
    t = BAR * 12
    s.cc(t - BEAT, 9, 121, 0)
    s.cc(t - BEAT + 1, 9, 73, 80)

    s.note(t, 9, 36, BAR, 110)
    s.note(t + BEAT * 2, 9, 38, HALF, 110)

    #	4 - one tick notes, with an attack set so they actually go
    #	pending.  Then an ordinary hit to say the channel came back.
    t = BAR * 14
    s.cc(t - BEAT, 9, 121, 0)
    s.cc(t - BEAT + 1, 9, 73, 80)

    for i in range(4):
        s.note(t + i * BEAT, 9, 36, 1, 110)

    #	The attack goes back FIRST.  Without this the hit meant to
    #	prove the channel recovered is itself running a 346ms attack,
    #	which makes it quiet - and a quiet hit here reads as the fault
    #	the part exists to rule out.
    s.cc(t + BAR - 1, 9, 121, 0)
    s.note(t + BAR, 9, 36, HALF, 110)

    #	5 - CC 121 hands the patch back
    t = BAR * 16
    s.cc(t, 9, 121, 0)

    for i in range(4):
        s.note(t + BEAT + i * BAR, 9, 36, HALF, 110)

    return s


def svol1():
    """CC 7 on a SID channel - master volume, and that it is CHIP state.

    Channels 0 and 1 sit on two voices of the SAME SID.  Channel 2 is on
    a different chip and is the control.

        0   channel 0 alone, CC 7 swept down and back up under one held
            note.  It follows immediately in BOTH directions, which is
            what separates it from expression - expression can only pull
            a sounding note down.
        1   channels 0 and 1 both holding, sweep channel 0 only.  BOTH
            move, because they share a chip.  That is the documented
            consequence of the design and not a fault.
        2   channels 0 and 2 both holding, on different chips, sweep
            channel 0 only.  Channel 2 must NOT move.
        3   CC 7 of 0 on channel 0 silences its whole chip - channels 0
            and 1 together - while channel 2 plays on.

    Before this CC 7 did nothing whatever on a SID channel, so part 0
    failing entirely is the old behaviour rather than a subtle one.
    """
    s = Score()
    s.tempo(120)

    for ch in (0, 1, 2):
        s.prog(0, ch, 0)

    #	0 - one voice, down and back up under a held note
    s.note(0, 0, 48, BAR * 2)
    s.ccramp(0, BAR, 0, 7, 127, 0)
    s.ccramp(BAR, BAR, 0, 7, 0, 127)

    #	1 - two channels on one chip
    t = BAR * 3
    s.note(t, 0, 48, BAR * 2)
    s.note(t, 1, 55, BAR * 2)
    s.ccramp(t, BAR, 0, 7, 127, 0)
    s.ccramp(t + BAR, BAR, 0, 7, 0, 127)

    #	2 - two channels on two chips
    t = BAR * 6
    s.note(t, 0, 48, BAR * 2)
    s.note(t, 2, 55, BAR * 2)
    s.ccramp(t, BAR, 0, 7, 127, 0)
    s.ccramp(t + BAR, BAR, 0, 7, 0, 127)

    #	3 - zero silences the chip, not the channel
    t = BAR * 9
    s.cc(t, 0, 7, 0)
    s.note(t + 1, 0, 48, BAR)
    s.note(t + 1, 1, 55, BAR)
    s.note(t + 1, 2, 60, BAR)

    s.cc(t + BAR + BEAT, 0, 7, 127)

    return s


TESTS = {'ring1': ring1, 'sync1': sync1, 'sync2': sync2, 'demo1': demo1,
         'wave1': wave1, 'pulse1': pulse1, 'pulse2': pulse2,
         'tempo1': tempo1,
         'env1': env1, 'svol1': svol1, 'denv1': denv1,
         'leg1': leg1, 'port1': port1, 'loop1': loop1}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=sorted(TESTS))
    ap.add_argument('--out', required=True)
    ap.add_argument('--res', type=int, default=64,
                    help='sync2 only: filter resonance, 0 to 127.  The '
                         'default is deliberately short of the top.')
    a = ap.parse_args()

    fn = TESTS[a.what]
    d = (fn(res=a.res) if fn is sync2 else fn()).render()
    with open(a.out, 'wb') as f:
        f.write(d)
    print('wrote %s, %d bytes' % (a.out, len(d)))


if __name__ == '__main__':
    main()
