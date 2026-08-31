"""Build an M65B patch bank and append it to a Standard MIDI File.

The bank format is InsDesignerTypes.pas, record for record:

    sample header   $20 idx 0  len=16   8 bytes meta, key, rate hi/lo,
                                        depth, loopstart hi/lo, looplen hi/lo
    sample data     $20 idx 1  len      the raw bytes
    voice header    $10 idx 0  len=14   8 bytes meta, a, d, s, r, hrtype,
                                        hrpulse
    wave table      $10 idx 1  len      pairs

Depth is bit 7 set for signed, low two bits the TSampleDepth ordinal -
2 for 8 bit, 3 for 16 bit.  So 8 bit signed is $82.

Also synthesises placeholder drums, so a kit can be built without going
looking for samples.  Point --kick/--snare/--hat at .raw files (8 bit
signed mono) to use real ones instead.

    python doc/mkbank.py drums --mid test/perkey1.mid \\
                               --out test/perkey1.mma
"""
import argparse
import math
import os
import random
import struct
import sys

RATE = 22050
VAL_STYP = 0x20
VAL_VTYP = 0x10


# --------------------------------------------------------------- synthesis
def envelope(n, decay):
    """Exponential decay over n samples, 1.0 down to about 0.01."""
    return [math.exp(-decay * i / n) for i in range(n)]


def normalise(vals, peak=120):
    """Scale a list of floats so the loudest sample sits at `peak`.

    Without this the hat comes out around a quarter the level of the kick
    simply because filtered noise has a much lower peak than a sine, and
    a drum kit wants its parts at comparable levels.
    """
    m = max(abs(v) for v in vals) or 1.0
    return bytes(max(-128, min(127, int(round(v / m * peak)))) & 0xFF
                 for v in vals)


def make_kick(ms=170):
    n = int(RATE * ms / 1000)
    env = envelope(n, 5.0)
    out = []
    phase = 0.0
    for i in range(n):
        # pitch sweeps 120Hz down to 45Hz over the first third
        t = min(1.0, i / (n * 0.35))
        f = 120.0 - (120.0 - 45.0) * t
        phase += 2.0 * math.pi * f / RATE
        # a touch of click at the very start
        click = math.exp(-60.0 * i / n) * 0.35
        out.append(math.sin(phase) * env[i] * 0.9 + click)
    return normalise(out)


def make_snare(ms=180):
    n = int(RATE * ms / 1000)
    env = envelope(n, 6.0)
    nenv = envelope(n, 4.0)
    rnd = random.Random(1234)
    out = []
    phase = 0.0
    lp = 0.0
    for i in range(n):
        phase += 2.0 * math.pi * 185.0 / RATE
        noise = rnd.uniform(-1.0, 1.0)
        # one pole high pass, so it rattles rather than rumbles
        lp += 0.55 * (noise - lp)
        hp = noise - lp
        out.append(math.sin(phase) * env[i] * 0.35 + hp * nenv[i] * 0.75)
    return normalise(out)


def make_hat(ms=55):
    n = int(RATE * ms / 1000)
    env = envelope(n, 9.0)
    rnd = random.Random(4321)
    out = []
    lp = 0.0
    for i in range(n):
        noise = rnd.uniform(-1.0, 1.0)
        lp += 0.80 * (noise - lp)
        out.append((noise - lp) * env[i] * 0.85)
    return normalise(out, 100)


# --------------------------------------------------------------- bank
def meta8(name):
    s = (name + '        ')[:8]
    return s.encode('latin-1')


def rec(typ, idx, sub, payload):
    return (bytes([typ, idx, sub, (len(payload) >> 8) & 0xFF,
                   len(payload) & 0xFF]) + payload)


def sample_patch(idx, name, data, key=60, rate=RATE, signed=True,
                 bits=8, loopstart=0, looplen=0):
    depth = (0x80 if signed else 0x00) | (2 if bits == 8 else 3)
    head = (meta8(name) +
            bytes([key & 0x7F,
                   (rate >> 8) & 0xFF, rate & 0xFF,
                   depth,
                   (loopstart >> 8) & 0xFF, loopstart & 0xFF,
                   (looplen >> 8) & 0xFF, looplen & 0xFF]))
    assert len(head) == 16, len(head)
    return rec(VAL_STYP, idx, 0, head) + rec(VAL_STYP, idx, 1, data)


DEV_NONE, DEV_SID, DEV_DAC, DEV_OPL = 0x00, 0x10, 0x20, 0x30
FLG_POLY, FLG_PKEY = 0x80, 0x40


def default_map():
    """The mapping the synth has when no chunk says otherwise.

    Channels 0-11 are the twelve SID voices in order, 12-15 the four
    audio DMA channels.  The device byte is a class in the high nibble
    and an instance in the low; the voicing byte is flags plus a voice
    number within that device.
    """
    m = []
    for ch in range(12):
        m.append([DEV_SID | (ch // 3), ch % 3])
    for ch in range(4):
        m.append([DEV_DAC, ch])
    return m


def drum_map(entries):
    """128 notes, $FF meaning the key is empty and the note is dropped."""
    m = [0xFF] * 128
    for note, patch in entries.items():
        m[note] = patch
    return bytes(m)


def devmap_chunk(chan, drums=None):
    body = bytearray()
    for dev, voi in chan:
        body += bytes([dev, voi])
    assert len(body) == 32, len(body)
    out = rec(0x40, 0, 0, bytes(body))
    if drums is not None:
        out += rec(0x40, 0, 1, drums)
    return chunk(b'M65D', out)


def chunk(tag, body):
    return tag + struct.pack('>I', len(body)) + body


def strip_bank(d):
    """Return the SMF chunks of d, dropping any M65B/M65D already there."""
    out = bytearray()
    p = 0
    while p + 8 <= len(d):
        tag = d[p:p + 4]
        ln = struct.unpack('>I', d[p + 4:p + 8])[0]
        if tag in (b'MThd', b'MTrk'):
            out += d[p:p + 8 + ln]
        p += 8 + ln
    return bytes(out)


# --------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['drums'])
    ap.add_argument('--mid', help='SMF to append the bank to')
    ap.add_argument('--out', help='where to write the .mma')
    ap.add_argument('--kick')
    ap.add_argument('--snare')
    ap.add_argument('--hat')
    ap.add_argument('--rawdir', default='test',
                    help='where to drop the generated .raw files')
    ap.add_argument('--rate', type=int, default=RATE,
                    help='the sample rate the supplied .raw files really '
                         'are, default %d.  Getting this wrong plays them '
                         'at the wrong speed - a 44100 file declared as '
                         '22050 comes out an octave low and half speed.'
                         % RATE)
    ap.add_argument('--peak', type=int, default=120,
                    help='normalise supplied samples to this peak, 0 to '
                         'leave them alone')
    ap.add_argument('--trim', type=float, default=0.0,
                    help='drop the tail below this many dB under the '
                         'peak, 0 to keep it all')
    a = ap.parse_args()

    def conditio(raw, name, path):
        """Trim the inaudible tail, then normalise.

        Normalising is about RESOLUTION as much as loudness.  An 8 bit
        sample peaking at 36 is using under six of its eight bits; bring
        it to full scale and set the balance with CC 7 instead, and the
        same mix arrives with less quantisation noise in it.
        """
        s = [x - 256 if x > 127 else x for x in raw]
        ms = len(raw) / float(a.rate) * 1000.0
        pk = max(abs(v) for v in s) or 1
        note = []

        if a.trim > 0.0:
            thr = pk * (10.0 ** (-a.trim / 20.0))
            last = 0
            for i, v in enumerate(s):
                if abs(v) > thr:
                    last = i
            if last + 1 < len(s):
                note.append('trimmed %d bytes of tail' % (len(s) - last - 1))
                s = s[:last + 1]

        if a.peak > 0 and pk != a.peak:
            note.append('peak %d -> %d' % (pk, a.peak))
            s = [int(round(v / float(pk) * a.peak)) for v in s]

        out = bytes(max(-128, min(127, v)) & 0xFF for v in s)
        print('  %-6s %-18s %6d bytes  %6.1f ms%s'
              % (name, os.path.basename(path or '(synthesised)'), len(out),
                 ms, '  ' + ', '.join(note) if note else ''))
        return out

    def load(path, fallback, name):
        if path:
            with open(path, 'rb') as f:
                d = f.read()
            return conditio(d, name, path)
        d = fallback()
        out = os.path.join(a.rawdir, '%s 22050 8s.raw' % name)
        with open(out, 'wb') as f:
            f.write(d)
        print('  %-6s synthesised -> %s, %d bytes' % (name, out, len(d)))
        return d

    print('samples:')
    kick = load(a.kick, make_kick, 'kick')
    snare = load(a.snare, make_snare, 'snare')
    hat = load(a.hat, make_hat, 'hat')

    body = (sample_patch(0, 'Kick', kick, rate=a.rate) +
            sample_patch(1, 'Snare', snare, rate=a.rate) +
            sample_patch(2, 'Hat', hat, rate=a.rate))
    bank = chunk(b'M65B', body)

    # Channel 9 kick and snare, channel 10 hats, both PERKEY on their own
    # DAC voice.  Channels 12 and 13 have to move off voices 0 and 1 or
    # they would claim them straight back - the binding runs in channel
    # order and the last claim wins.
    chan = default_map()
    chan[9] = [DEV_DAC, FLG_PKEY | 0]
    chan[10] = [DEV_DAC, FLG_PKEY | 1]
    chan[12] = [DEV_DAC, 2]
    chan[13] = [DEV_DAC, 3]
    chan[14] = [DEV_NONE, 0]
    chan[15] = [DEV_NONE, 0]

    drums = drum_map({36: 0, 38: 1, 42: 2})
    dev = devmap_chunk(chan, drums)

    print('')
    print('M65D chunk: %d bytes' % len(dev))
    print('  ch 9  DAC voice 0 PERKEY    ch 12 DAC voice 2')
    print('  ch 10 DAC voice 1 PERKEY    ch 13 DAC voice 3')
    print('  ch 14 and 15 unmapped, so nothing claims a voice back')
    print('  drum map: note 36 -> patch 0, 38 -> 1, 42 -> 2')
    print('\nM65B chunk: %d bytes, 3 sample patches' % len(bank))
    print('  patch 0 Kick, 1 Snare, 2 Hat - 8 bit signed, %d Hz, no loop'
          % a.rate)
    print('  root keys are left at 60 and are IGNORED on a PERKEY channel,')
    print('  which plays every sample at its own rate.')

    if a.mid:
        with open(a.mid, 'rb') as f:
            src = f.read()
        # M65D FIRST.  The patch loader reads records until the
        # FILE ends rather than until its chunk does, so nothing
        # may follow M65B.
        out = strip_bank(src) + dev + bank
        dest = a.out or (os.path.splitext(a.mid)[0] + '.mma')
        with open(dest, 'wb') as f:
            f.write(out)
        print('\nwrote %s, %d bytes' % (dest, len(out)))
    else:
        print('\nno --mid given, so nothing was written')


if __name__ == '__main__':
    main()
