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

The devmap mode writes only the M65D channel map, keeping whatever
M65B is already on the file - that is the one to use on a .mma the
InsDesigner has already put a bank into.

    python doc/mkbank.py devmap --mid test/poly1.mma --base none \\
                                --chan 0=SID0:0,POLY \\
                                --chan 1=SID2:0

Both modes will build SID voice patches as well:

    --voice 0=TRI,0,6,10,6,Bass  --voice 1=SAW,2,8,12,6,Accomp

The waveform field is a whole wave table when it needs to be - entries
separated by /, with Dn for a delay of n pulses and Jn to loop:

    --voice 2=TRI/D8/SAW/D8/J0,0,6,10,6,Buzz

A PULSE patch wants a pulse table beside it, or it plays a plain square:

    --voice 3=PULSE,0,0,15,8,PWM  --pulse 3=S100/W100/D15/W-100/D15/J1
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


# SID control bytes, GATE already in them.  The wave table hands its
# entry straight to the control register, so the gate bit has to be
# part of the value or the note never sounds.
WAVES = {'TRI': 0x11, 'SAW': 0x21, 'PULSE': 0x41, 'NOISE': 0x81}


def voice_patch(idx, name, table, atk, dcy, sus, rel):
    """A wave table and an envelope, which is a whole patch.

    The waveform lives in the wave table, not in the header - a voice
    patch with no table plays the default sawtooth whatever else it
    says.  One entry sets the waveform at note on and then runs out,
    which is a plain unmodulated instrument; more than one is a patch
    that moves.
    """
    head = meta8(name) + bytes([atk & 0x0F, dcy & 0x0F,
                                sus & 0x0F, rel & 0x0F, 0, 0])
    assert len(head) == 14, len(head)
    assert 0 < len(table) <= 255, 'wave table is 1 to 255 entries'
    body = b''.join(bytes(e) for e in table)
    return (rec(VAL_VTYP, idx, 0, head) +
            rec(VAL_VTYP, idx, 1, body))


MODS = {'SYNC': 0x02, 'RING': 0x04, 'TEST': 0x08}


def wave_entry(tok):
    """One wave table entry, as the two bytes the synth reads.

    The first byte goes STRAIGHT to the SID control register, so the
    mnemonics carry GATE with them - leaving it clear is the classic way
    to end up with a silent voice.

        TRI SAW NOISE      a waveform, gated
        TRI+SYNC           and the modulation bits, any order
        Dn                 delay: hold this entry for n pulses, 1 to 15
        OFF                inaudible - control register zero, but the
                           oscillator keeps running, which is what a
                           sync or ring modulator wants
        Jn                 jump to entry n
        NOP                advance, changing nothing
        $xx                a raw control byte

    A table ends when it runs out; Jn is how a patch loops instead.
    """
    t = tok.strip().upper()

    if t == 'NOP':
        return (0x00, 0x00)

    if t == 'OFF':
        return (0xE0, 0x00)

    if t.startswith('D') and t[1:].isdigit():
        n = int(t[1:])
        if not 1 <= n <= 15:
            raise SystemExit('wave entry %r: a delay is 1 to 15 pulses'
                             % tok)
        return (n, 0x00)

    if t.startswith('J') and t[1:].isdigit():
        n = int(t[1:])
        if not 0 <= n <= 254:
            raise SystemExit('wave entry %r: a jump target is 0 to 254'
                             % tok)
        return (0xFF, n)

    if t.startswith('$'):
        return (int(t[1:], 16) & 0xFF, 0x00)

    parts = t.split('+')
    if parts[0] in WAVES:
        v = WAVES[parts[0]]
        for m in parts[1:]:
            if m not in MODS:
                raise SystemExit('wave entry %r: modifier is one of %s'
                                 % (tok, ', '.join(sorted(MODS))))
            v |= MODS[m]
        return (v, 0x00)

    try:
        return (int(t, 16) & 0xFF, 0x00)
    except ValueError:
        raise SystemExit('wave entry %r: expected %s, Dn, Jn, OFF, NOP '
                         'or $xx' % (tok, ', '.join(sorted(WAVES))))


def wave_table(spec):
    """A whole table - entries separated by /."""
    return [wave_entry(t) for t in spec.split('/')]


def pulse_entry(tok):
    """One pulse table entry, as its two bytes.

        Sxxx    set the width outright, xxx being 000 to FFF
        Wn      sweep: add n to the width every pulse, -128 to 127.
                It keeps running through the delays after it, which is
                what makes a slow drift three entries and not sixty
        Dn      delay: hold this entry for n pulses, 1 to 15
        Jn      jump to entry n
        NOP     advance, changing nothing
    """
    t = tok.strip().upper()

    if t == 'NOP':
        return (0x00, 0x00)

    if t.startswith('S'):
        try:
            v = int(t[1:], 16)
        except ValueError:
            raise SystemExit('pulse entry %r: Sxxx wants three hex digits'
                             % tok)
        if not 0 <= v <= 0xFFF:
            raise SystemExit('pulse entry %r: a width is $000 to $FFF'
                             % tok)
        return (0x10 | (v >> 8), v & 0xFF)

    if t.startswith('W'):
        try:
            v = int(t[1:], 10)
        except ValueError:
            raise SystemExit('pulse entry %r: Wn wants a signed rate'
                             % tok)
        if not -128 <= v <= 127:
            raise SystemExit('pulse entry %r: a sweep rate is -128 to 127'
                             % tok)
        return (0x20, v & 0xFF)

    if t.startswith('D') and t[1:].isdigit():
        n = int(t[1:])
        if not 1 <= n <= 15:
            raise SystemExit('pulse entry %r: a delay is 1 to 15 pulses'
                             % tok)
        return (n, 0x00)

    if t.startswith('J') and t[1:].isdigit():
        n = int(t[1:])
        if not 0 <= n <= 254:
            raise SystemExit('pulse entry %r: a jump target is 0 to 254'
                             % tok)
        return (0xFF, n)

    raise SystemExit('pulse entry %r: expected Sxxx, Wn, Dn, Jn or NOP'
                     % tok)


def pulse_table(spec):
    return [pulse_entry(t) for t in spec.split('/')]


def ptable_text(table):
    out = []
    for lo, hi in table:
        if lo == 0x00:
            out.append('NOP')
        elif lo <= 0x0F:
            out.append('D%d' % lo)
        elif lo <= 0x1F:
            out.append('S%03X' % (((lo & 0x0F) << 8) | hi))
        elif lo <= 0x2F:
            out.append('W%d' % (hi - 256 if hi > 127 else hi))
        elif lo == 0xFF:
            out.append('J%d' % hi)
        else:
            out.append('$%02X%02X' % (lo, hi))
    return '/'.join(out)


def parse_pulse(spec):
    """IDX=TABLE - "2=S100/W100/D15/W-100/D15/J1"."""
    idx, _, rest = spec.partition('=')
    if not rest:
        raise SystemExit('--pulse wants IDX=TABLE, got %r' % spec)
    idx = int(idx, 0)
    if not 0 <= idx <= 63:
        raise SystemExit('--pulse %r: patch number is 0 to 63' % spec)
    return idx, pulse_table(rest)


def pulses_from_args(a):
    """The pulse table records --pulse describes.

    Emitted AFTER the voice records on purpose: the loader zeroes the
    table pointers when it takes a patch's core, so a pulse page that
    arrived first would be thrown away by its own patch header.
    """
    body = b''
    lines = []
    for spec in a.pulse or []:
        idx, table = parse_pulse(spec)
        assert 0 < len(table) <= 255, 'pulse table is 1 to 255 entries'
        body += rec(VAL_VTYP, idx, 2, b''.join(bytes(e) for e in table))
        lines.append('  pulse table for patch %-2d  %s'
                     % (idx, ptable_text(table)))
    return body, lines


def table_text(table):
    """The table written back out the way it was asked for."""
    out = []
    for lo, hi in table:
        if lo == 0x00:
            out.append('NOP')
        elif lo <= 0x0F:
            out.append('D%d' % lo)
        elif lo == 0xFF:
            out.append('J%d' % hi)
        elif 0xE0 <= lo <= 0xEF:
            out.append('OFF')
        else:
            base = lo & 0xF1
            name = ([k for k, v in WAVES.items() if v == base]
                    or ['$%02X' % lo])[0]
            for m, b in sorted(MODS.items()):
                if lo & b:
                    name += '+' + m
            out.append(name)
    return '/'.join(out)


def parse_voice(spec):
    """IDX=TABLE,A,D,S,R[,NAME] - "0=TRI,0,6,10,6,Bass".

    A D S R are the SID nibbles, 0 to 15, exactly as the chip takes
    them.  Velocity scales the sustain down from there at note on, so
    write the patch as it should sound at full velocity.

    TABLE is one wave entry or several separated by /, so the simple
    case stays one word and a patch that moves is still one argument:

        0=TRI/D8/SAW/D8/J0,0,6,10,6,Buzz
    """
    idx, _, rest = spec.partition('=')
    if not rest:
        raise SystemExit('--voice wants IDX=TABLE,A,D,S,R[,NAME], got %r'
                         % spec)
    idx = int(idx, 0)
    if not 0 <= idx <= 63:
        raise SystemExit('--voice %r: patch number is 0 to 63' % spec)

    p = rest.split(',')
    if len(p) < 5:
        raise SystemExit('--voice %r: wants TABLE,A,D,S,R and an optional '
                         'name' % spec)

    table = wave_table(p[0])

    adsr = [int(v, 0) for v in p[1:5]]
    for v in adsr:
        if not 0 <= v <= 15:
            raise SystemExit('--voice %r: A D S R are 0 to 15' % spec)

    name = p[5] if len(p) > 5 else 'Patch%d' % idx
    return idx, name, table, adsr


def voices_from_args(a):
    """The voice patch records --voice describes, and a line about each."""
    body = b''
    lines = []
    for spec in a.voice or []:
        idx, name, table, adsr = parse_voice(spec)
        body += voice_patch(idx, name, table, *adsr)
        lines.append('  voice patch %-2d %-8s A%d D%d S%d R%d  %s'
                     % (idx, name, adsr[0], adsr[1], adsr[2], adsr[3],
                        table_text(table)))

    pb, pl = pulses_from_args(a)

    return body + pb, lines + pl


DEV_NONE, DEV_SID, DEV_DAC, DEV_OPL = 0x00, 0x10, 0x20, 0x30
FLG_POLY, FLG_PKEY, FLG_WIDE = 0x80, 0x40, 0x20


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


FLAGS = {'POLY': FLG_POLY, 'PKEY': FLG_PKEY, 'WIDE': FLG_WIDE}
DEVS = {'NONE': DEV_NONE, 'DAC': DEV_DAC, 'OPL': DEV_OPL,
        'SID0': DEV_SID | 0, 'SID1': DEV_SID | 1,
        'SID2': DEV_SID | 2, 'SID3': DEV_SID | 3}


def parse_chan(spec):
    """CH=DEV[:voice][,FLAG...] - "0=SID0:0,POLY", "9=DAC:1,PKEY".

    The voice is within the device: 0 to 2 on a SID, 0 to 3 on the DAC.
    Flags are POLY, PKEY and WIDE in any order.
    """
    ch, _, rest = spec.partition('=')
    if not rest:
        raise SystemExit('--chan wants CH=DEV[:voice][,FLAG...], got %r'
                         % spec)
    ch = int(ch, 0)
    if not 0 <= ch <= 15:
        raise SystemExit('--chan %r: channel is 0 to 15' % spec)

    parts = rest.upper().split(',')
    dev, _, voi = parts[0].partition(':')
    if dev not in DEVS:
        raise SystemExit('--chan %r: device is one of %s'
                         % (spec, ', '.join(sorted(DEVS))))

    flg = 0
    for f in parts[1:]:
        if f not in FLAGS:
            raise SystemExit('--chan %r: flag is one of %s'
                             % (spec, ', '.join(sorted(FLAGS))))
        flg |= FLAGS[f]

    return ch, [DEVS[dev], flg | (int(voi or '0', 0) & 0x0F)]


def bind(chan):
    """What _benitoBindVoices makes of a map: voice -> owning channel.

    Kept in step with the synth deliberately.  Being able to see which
    voices a POLY channel actually ends up with, before putting the
    file on the machine, is most of the value of the tool.
    """
    sid = [None] * 12
    dac = [None] * 4

    for ch, (dev, voi) in enumerate(chan):
        v = voi & 0x0F
        if dev & 0xF0 == DEV_SID:
            v += (dev & 0x0F) * 3
            if v < 12:
                sid[v] = ch
        elif dev & 0xF0 == DEV_DAC and v < 4:
            dac[v] = ch

    for ch, (dev, voi) in enumerate(chan):
        if not voi & FLG_POLY or dev & 0xF0 != DEV_SID:
            continue
        v = (voi & 0x0F) + (dev & 0x0F) * 3
        if v >= 12:
            continue
        end = 11 if voi & FLG_WIDE else v - v % 3 + 2
        while v < end:
            v += 1
            if sid[v] is not None:
                break
            sid[v] = ch

    return sid, dac


def report(chan, sid, dac):
    names = {DEV_NONE: '-', DEV_DAC: 'DAC', DEV_OPL: 'OPL'}
    for ch, (dev, voi) in enumerate(chan):
        if dev == DEV_NONE:
            print('  ch %-2d  -' % ch)
            continue
        name = names.get(dev, 'SID%d' % (dev & 0x0F))
        flg = [f for f in ('POLY', 'WIDE', 'PKEY') if voi & FLAGS[f]]
        if dev & 0xF0 == DEV_SID:
            own = [v for v, o in enumerate(sid) if o == ch]
        elif dev & 0xF0 == DEV_DAC:
            own = [v for v, o in enumerate(dac) if o == ch]
        else:
            own = []
        print('  ch %-2d  %-5s voice %d %-11s %s'
              % (ch, name, voi & 0x0F, ' '.join(flg),
                 ('-> %s %s' % ('voices' if len(own) > 1 else 'voice',
                                ','.join(str(v) for v in own)))
                 if own else '-> NOTHING, the map has it taken'))


def find_chunk(d, tag):
    p = 0
    while p + 8 <= len(d):
        ln = struct.unpack('>I', d[p + 4:p + 8])[0]
        if d[p:p + 4] == tag:
            return d[p:p + 8 + ln]
        p += 8 + ln
    return b''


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


def map_from_args(a):
    """The channel map --base and --chan describe."""
    if a.base == 'none':
        chan = [[DEV_NONE, 0] for _ in range(16)]
    else:
        chan = default_map()

    for spec in a.chan or []:
        ch, ent = parse_chan(spec)
        chan[ch] = ent

    return chan


def drums_from_args(a):
    """The drum map --drum describes, or None for no map at all."""
    if not a.drum:
        return None, {}

    entries = {}
    for spec in a.drum:
        note, _, patch = spec.partition('=')
        entries[int(note, 0)] = int(patch, 0)

    return drum_map(entries), entries


def cmd_devmap(a):
    """Write an M65D channel map, keeping the M65B already on the file."""
    chan = map_from_args(a)
    drums, entries = drums_from_args(a)

    dev = devmap_chunk(chan, drums)
    sid, dac = bind(chan)

    print('M65D chunk: %d bytes' % len(dev))
    report(chan, sid, dac)

    free = [v for v, o in enumerate(sid) if o is None]
    if free:
        print('  SID voices no channel owns: %s'
              % ', '.join(str(v) for v in free))
    if drums is not None:
        print('  drum map: %s'
              % ', '.join('%d -> %d' % kv for kv in sorted(entries.items())))

    if not a.mid:
        print('\nno --mid given, so nothing was written')
        return

    with open(a.mid, 'rb') as f:
        src = f.read()

    body = find_chunk(src, b'M65B')[8:]
    extra, lines = voices_from_args(a)

    print('')
    if body and extra:
        print('M65B chunk: %d bytes kept from %s, %d bytes added'
              % (len(body), os.path.basename(a.mid), len(extra)))
    elif body:
        print('M65B chunk: %d bytes, carried over unchanged' % len(body))
    elif extra:
        print('M65B chunk: %d bytes, all of it built here' % len(extra))
    else:
        print('M65B chunk: NONE ON THE FILE - every channel will play '
              'the default patch')

    for ln in lines:
        print(ln)

    body += extra
    bank = chunk(b'M65B', body) if body else b''

    # M65D first.  The patch loader reads records to the end of the
    # FILE rather than the end of its chunk, so nothing may follow M65B.
    out = strip_bank(src) + dev + bank
    dest = a.out or (os.path.splitext(a.mid)[0] + '.mma')
    with open(dest, 'wb') as f:
        f.write(out)
    print('wrote %s, %d bytes' % (dest, len(out)))


# --------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['drums', 'devmap'])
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
    ap.add_argument('--voice', action='append',
                    metavar='IDX=TABLE,A,D,S,R[,NAME]',
                    help='build a voice patch, repeatable.  TABLE is one '
                         'wave entry or several separated by /.  '
                         'e.g. 0=TRI,0,6,10,6,Bass  '
                         '1=TRI/D8/SAW/D8/J0,0,6,10,6,Buzz')
    ap.add_argument('--pulse', action='append',
                    metavar='IDX=TABLE',
                    help='give a voice patch a pulse table, repeatable.  '
                         'Sxxx sets the width, Wn sweeps it by n a pulse, '
                         'Dn delays, Jn loops.  '
                         'e.g. 2=S100/W100/D15/W-100/D15/J1')
    ap.add_argument('--keep-bank', action='store_true',
                    help='drums: keep the M65B records already on --mid '
                         'and add the samples to them, which is how a '
                         'kit joins the voice patches the InsDesigner '
                         'drew')
    ap.add_argument('--base', choices=['default', 'none'],
                    default='default',
                    help='what the channels not named by --chan '
                         'are.  "default" is the map the synth has with '
                         'no chunk at all, one voice each; "none" leaves '
                         'them driving nothing, which is what frees the '
                         'voices for a POLY channel to spread over.')
    ap.add_argument('--chan', action='append', metavar='CH=DEV[:V][,FLAG]',
                    help='map one channel, repeatable.  '
                         'e.g. 0=SID0:0,POLY  1=SID2:0  9=DAC:1,PKEY')
    ap.add_argument('--drum', action='append', metavar='NOTE=PATCH',
                    help='one drum map entry, repeatable.  In devmap '
                         'mode, no --drum means no drum map at all; in '
                         'drums mode it means the GM three, 36=0 38=1 '
                         '42=2.')
    ap.add_argument('--trim', type=float, default=0.0,
                    help='drop the tail below this many dB under the '
                         'peak, 0 to keep it all')
    a = ap.parse_args()

    if a.what == 'devmap':
        return cmd_devmap(a)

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

    src = b''
    if a.mid:
        with open(a.mid, 'rb') as f:
            src = f.read()

    # An M65B is a flat run of records and the type byte says what each
    # one is, so voice patches drawn in the InsDesigner and sample
    # patches made here go in the same bank with nothing to reconcile.
    kept = 0
    if a.keep_bank:
        old = find_chunk(src, b'M65B')[8:]
        kept = len(old)
        body = old + body

    extra, lines = voices_from_args(a)
    body += extra

    bank = chunk(b'M65B', body)

    if a.chan:
        chan = map_from_args(a)
    else:
        # Channel 9 kick and snare, channel 10 hats, both PERKEY on their
        # own DAC voice.  Channels 12 and 13 have to move off voices 0
        # and 1 or they would claim them straight back - the binding runs
        # in channel order and the last claim wins.
        chan = default_map()
        chan[9] = [DEV_DAC, FLG_PKEY | 0]
        chan[10] = [DEV_DAC, FLG_PKEY | 1]
        chan[12] = [DEV_DAC, 2]
        chan[13] = [DEV_DAC, 3]
        chan[14] = [DEV_NONE, 0]
        chan[15] = [DEV_NONE, 0]

    drums, entries = drums_from_args(a)
    if drums is None:
        entries = {36: 0, 38: 1, 42: 2}
        drums = drum_map(entries)

    dev = devmap_chunk(chan, drums)
    sid, dac = bind(chan)

    print('')
    print('M65D chunk: %d bytes' % len(dev))
    report(chan, sid, dac)
    print('  drum map: %s'
          % ', '.join('%d -> %d' % kv for kv in sorted(entries.items())))
    print('\nM65B chunk: %d bytes' % len(bank))
    if kept:
        print('  %d bytes of records carried over from %s'
              % (kept, os.path.basename(a.mid)))
    print('  sample patch 0 Kick, 1 Snare, 2 Hat - 8 bit signed, %d Hz, '
          'no loop' % a.rate)
    print('  root keys are left at 60 and are IGNORED on a PERKEY channel,')
    print('  which plays every sample at its own rate.')
    for ln in lines:
        print(ln)

    if a.mid:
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
