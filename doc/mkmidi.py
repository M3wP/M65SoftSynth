"""Build a test Standard MIDI File without going near a DAW.

The DAW is the right tool for anything musical, but a test that has to
put an exact note on an exact voice at an exact tick is easier to write
than it is to draw - and easier to read back in six months.

    python doc/mkmidi.py ring1 --out test/ring1.mid

Then give it a bank and a channel map the usual way:

    python doc/mkbank.py devmap --mid test/ring1.mid --base none ...
"""
import argparse
import struct

PPQN = 96
BEAT = PPQN
BAR = PPQN * 4
HALF = PPQN * 2


def vlq(n):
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

    def tempo(self, bpm):
        us = int(round(6e7 / bpm))
        self.add(0, 0, b'\xFF\x51\x03' + struct.pack('>I', us)[1:])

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


TESTS = {'ring1': ring1, 'sync1': sync1, 'sync2': sync2}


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
