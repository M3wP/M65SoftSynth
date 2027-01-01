"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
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

    python tools/mkbank.py drums --mid test/perkey1.mid \\
                               --out test/perkey1.mma

The devmap mode writes only the M65D channel map, keeping whatever
M65B is already on the file - that is the one to use on a .mma the
InsDesigner has already put a bank into.

    python tools/mkbank.py devmap --mid test/poly1.mma --base none \\
                                --chan 0=SID0:0,POLY \\
                                --chan 1=SID2:0

Both modes will build SID voice patches as well:

    --voice 0=TRI,0,6,10,6,Bass  --voice 1=SAW,2,8,12,6,Accomp

The waveform field is a whole wave table when it needs to be - entries
separated by /, with Dn for a delay of n pulses and Jn to loop:

    --voice 2=TRI/D8/SAW/D8/J0,0,6,10,6,Buzz

A PULSE patch wants a pulse table beside it, or it plays a plain square:

    --voice 3=PULSE,0,0,15,8,PWM  --pulse 3=S100/W100/D15/W-100/D15/J1

A sweep can bounce between bounds instead, which is that whole table in
three entries and never stops:

    --pulse 3=B48/S600/W16B/J2

And a PWM patch usually wants its notes to start somewhere different
from each other:

    --pwstart 3=KEEP
"""
import argparse
import math
import os
import random
import re
import struct
import sys

RATE = 22050
VAL_STYP = 0x20
VAL_VTYP = 0x10
VAL_OTYP = 0x30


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


#  How much sample data goes in one record.  The size field is sixteen
#  bits, so a bigger sample is split across consecutive page 1 records for
#  the same patch and the synth adds them up.  32K rather than the full
#  65,535 because a round number is easier to spot in a dump, and matches
#  VAL_INS_SPLIT in InsDesignerTypes.pas.
SPLIT = 0x8000


def rec(typ, idx, sub, payload):
    #  The size field is sixteen bits and this used to shift a larger
    #  number into it, which does not fail - it writes a record whose
    #  length is the low half of the truth and whose tail is read as the
    #  next record's header.  Refuse instead.
    if len(payload) > 0xFFFF:
        raise ValueError('record %02X/%d/%d is %d bytes, size field is 16 bit'
                         % (typ, idx, sub, len(payload)))

    return (bytes([typ, idx, sub, (len(payload) >> 8) & 0xFF,
                   len(payload) & 0xFF]) + payload)


NOTES = {'c': 0, 'd': 2, 'e': 4, 'f': 5, 'g': 7, 'a': 9, 'b': 11}

SMPNAME = re.compile(r'^(?P<name>.+?)\s+(?P<rate>\d+)'
                     r'(?:\s+(?P<key>[A-Ga-g][#b]?-?\d+))?'
                     r'\s+(?P<depth>\d+)(?P<sign>[su])'
                     r'(?:\s+\[(?P<ls>\d+)\s+(?P<ll>\d+)\])?$')


def parse_note(tok):
    """C4 to 60, the same middle C the fixtures count from."""
    m = re.match(r'^([A-Ga-g])([#b]?)(-?\d+)$', tok)
    if not m:
        return None
    n = NOTES[m.group(1).lower()]
    if m.group(2) == '#':
        n += 1
    elif m.group(2) == 'b':
        n -= 1
    return n + (int(m.group(3)) + 1) * 12


def parse_smpname(path):
    """Pull what a sample says about itself out of its filename.

        Saw 44100 C4 8s [42092 2697].raw

    is a saw, 44100Hz, rooted at middle C, 8 bit signed, looping at
    sample 42092 for 2697 samples.  The rate and the format half of this
    convention predate the rest by a long way - the loop was simply the
    part nobody could express, so it lived in somebody's head instead,
    and the root key was left at 60 and hoped for.

    The key is optional and so is the loop, so every name already in
    test/ still parses.

    Returns a dict of whatever it could read, empty if the name does not
    follow the convention.  NOTHING is inferred from a name that does
    not parse: a file called kick14.raw says nothing about itself, and
    guessing at it would be worse than the flags this replaces.
    """
    stem = os.path.splitext(os.path.basename(path))[0]
    m = SMPNAME.match(stem)
    if not m:
        return {}

    out = {'name': m.group('name'),
           'rate': int(m.group('rate')),
           'bits': int(m.group('depth')),
           'signed': m.group('sign') == 's'}

    if m.group('key'):
        k = parse_note(m.group('key'))
        if k is not None:
            out['key'] = k

    if m.group('ls') is not None:
        out['loopstart'] = int(m.group('ls'))
        out['looplen'] = int(m.group('ll'))

    return out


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

    out = rec(VAL_STYP, idx, 0, head)

    #  As many data records as it takes.  benitoAcceptPBPage adds
    #  consecutive page 1 records for one index together rather than
    #  letting each replace the last, which is what carries a sample past
    #  the sixteen bit size field.
    off = 0
    while off < len(data):
        out += rec(VAL_STYP, idx, 1, data[off:off + SPLIT])
        off += SPLIT

    return out


# SID control bytes, GATE already in them.  The wave table hands its
# entry straight to the control register, so the gate bit has to be
# part of the value or the note never sounds.
WAVES = {'TRI': 0x11, 'SAW': 0x21, 'PULSE': 0x41, 'NOISE': 0x81}


#  hrp's low nibble: how the pulse width starts at note on.  RANDOM is
#  the full register and does not honour BOUNDS, which have not been set
#  by any table entry at the moment it is read.
PWSTART = {'SQUARE': 0, 'KEEP': 1, 'RANDOM': 2}


def voice_patch(idx, name, table, atk, dcy, sus, rel, hrp=0):
    """A wave table and an envelope, which is a whole patch.

    The waveform lives in the wave table, not in the header - a voice
    patch with no table plays the default sawtooth whatever else it
    says.  One entry sets the waveform at note on and then runs out,
    which is a plain unmodulated instrument; more than one is a patch
    that moves.
    """
    head = meta8(name) + bytes([atk & 0x0F, dcy & 0x0F,
                                sus & 0x0F, rel & 0x0F, 0, hrp & 0x0F])
    assert len(head) == 14, len(head)
    assert 0 < len(table) <= 255, 'wave table is 1 to 255 entries'
    body = b''.join(bytes(e) for e in table)
    return (rec(VAL_VTYP, idx, 0, head) +
            rec(VAL_VTYP, idx, 1, body))


#  The OPL roles.  0 is melodic; the rest are the five rhythm mode
#  voices, numbered as the old driver's valBenMDVDRtbl has them.
OPL_MELODIC, OPL_BD, OPL_SD, OPL_TOM, OPL_TC, OPL_HH = range(6)
OPL_ROLES = {OPL_MELODIC: 'melodic', OPL_BD: 'BD', OPL_SD: 'SD',
             OPL_TOM: 'TOM', OPL_TC: 'TC', OPL_HH: 'HH'}


def opl_core(mod, car, c0, role=OPL_MELODIC, fixed=0, fine=0,
             transpose=0):
    """The sixteen bytes of an OPL patch - see doc/OPL.md, "The record".

    mod and car are each five register bytes in $20 $40 $60 $80 $E0
    order.  That is NOT the order an SBI stores them in - SBI
    interleaves the two operators - so sbiimport de-interleaves on the
    way in and this never sees the interleaved form.

    Only the low nibble of c0 is kept.  The high nibble is OPL3 output
    enables, ignored by this core, and the driver ORs $F0 back on when
    it writes - so storing it would only give a patch a way to be
    wrong about something that cannot matter.
    """
    if len(mod) != 5 or len(car) != 5:
        raise ValueError('an operator is five registers, got %d and %d'
                         % (len(mod), len(car)))
    if role not in OPL_ROLES:
        raise ValueError('role %r is not one of %s'
                         % (role, sorted(OPL_ROLES)))
    if not 0 <= fixed < 128:
        raise ValueError('fixed note %d is not a MIDI note' % fixed)

    body = bytes([fixed, fine & 0xFF, c0 & 0x0F])
    body += bytes(b & 0xFF for b in mod)
    body += bytes(b & 0xFF for b in car)
    body += bytes([role, transpose & 0xFF, 0x00])
    assert len(body) == 16, len(body)
    return body


def opl_patch(idx, name, mod, car, c0, **kw):
    """One whole OPL patch record.  One page, unlike a voice patch -
    there is no table to follow it."""
    return rec(VAL_OTYP, idx, 0, meta8(name) + opl_core(mod, car, c0,
                                                        **kw))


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
        WnB     the same, bouncing off each bound instead of parking
        WnO     the same, stopping dead at the first bound it reaches
        Bxy     bounds: the sweep may travel between sixteenth x and
                sixteenth y, so B48 is $400 to $8FF.  Voice state, so
                one at the top of a table governs every sweep below it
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
        body, flags = t[1:], 0
        while body and body[-1] in 'BO':
            flags |= 1 if body[-1] == 'B' else 2
            body = body[:-1]
        if flags == 3:
            raise SystemExit('pulse entry %r: B and O together are a bad '
                             'entry - the engine takes B and ignores O'
                             % tok)
        try:
            v = int(body, 10)
        except ValueError:
            raise SystemExit('pulse entry %r: Wn wants a signed rate'
                             % tok)
        if not -128 <= v <= 127:
            raise SystemExit('pulse entry %r: a sweep rate is -128 to 127'
                             % tok)
        return (0x20 | flags, v & 0xFF)

    if t.startswith('B'):
        if len(t) != 3:
            raise SystemExit('pulse entry %r: Bxy wants two hex digits - '
                             'the low and high sixteenth' % tok)
        try:
            lo, hi = int(t[1], 16), int(t[2], 16)
        except ValueError:
            raise SystemExit('pulse entry %r: Bxy wants two hex digits'
                             % tok)
        if lo > hi:
            raise SystemExit('pulse entry %r: the low bound is above the '
                             'high one - the engine would take it as the '
                             'whole register' % tok)
        return (0x30, (lo << 4) | hi)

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

    raise SystemExit('pulse entry %r: expected Sxxx, Wn, Bxy, Dn, Jn or '
                     'NOP' % tok)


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
            out.append('W%d%s' % (hi - 256 if hi > 127 else hi,
                                  'B' if lo & 1 else 'O' if lo & 2 else ''))
        elif lo == 0x30:
            out.append('B%X%X' % (hi >> 4, hi & 0x0F))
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
    starts = {}
    for spec in a.pwstart or []:
        i, _, mode = spec.partition('=')
        mode = mode.strip().upper()
        if mode not in PWSTART:
            raise SystemExit('--pwstart %r: mode is one of %s'
                             % (spec, ', '.join(sorted(PWSTART))))
        starts[int(i, 0)] = PWSTART[mode]

    for spec in a.voice or []:
        idx, name, table, adsr = parse_voice(spec)
        hrp = starts.pop(idx, 0)
        body += voice_patch(idx, name, table, *adsr, hrp=hrp)
        lines.append('  voice patch %-2d %-8s A%d D%d S%d R%d  %s%s'
                     % (idx, name, adsr[0], adsr[1], adsr[2], adsr[3],
                        table_text(table),
                        '' if not hrp else '  width %s'
                        % [k for k, v in PWSTART.items() if v == hrp][0]))

    if starts:
        raise SystemExit('--pwstart names patch %s, which has no --voice'
                         % ', '.join(str(i) for i in sorted(starts)))

    pb, pl = pulses_from_args(a)

    return body + pb, lines + pl


DEV_NONE, DEV_SID, DEV_DAC, DEV_OPL = 0x00, 0x10, 0x20, 0x30
FLG_POLY, FLG_PKEY, FLG_WIDE = 0x80, 0x40, 0x20

# The $50 chip global record's flag byte.  See herbieGlobals.
#
# NOWSE reads backwards on purpose: waveform select is normally ON and
# the flag exists only to turn it off deliberately, so zero - what every
# bank without this record has - has to mean the ordinary state.
GLB_NOWSE, GLB_NOTESEL, GLB_AMDEP, GLB_VIBDEP = 0x01, 0x02, 0x04, 0x08

GLOBALS = {'NOWSE': GLB_NOWSE, 'NOTESEL': GLB_NOTESEL,
           'AMDEP': GLB_AMDEP, 'VIBDEP': GLB_VIBDEP}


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


def drum_map(entries, notes=None):
    """128 notes, $FF meaning the key is empty and the note is dropped.
    With notes, {key: note}, 256: then the note each key plays, $FF the key."""
    m = [0xFF] * 128
    for note, patch in entries.items():
        m[note] = patch
    if notes is not None:
        n = [0xFF] * 128
        for key, note in notes.items():
            n[key] = note
        m += n
    return bytes(m)


def globals_record(flags):
    """The $50 chip global record.  Four bytes, one of them used.

    The other three are reserved for OPL3 and are sent as zero.  They
    are not optional: the engine takes the record only at exactly four
    bytes, and Rene's walk over M65D has no length to skip by, so a
    short one would leave the next record header misaligned.
    """
    return rec(0x50, 0, 0, bytes([flags & 0xFF, 0, 0, 0]))


def devmap_chunk(chan, drums=None, glob=None):
    #  Two channels claiming one device and voice is a bad map.  The
    #  synth does not validate - that is the tool's job, and this is
    #  the tool.  A warning rather than a refusal because a POLY
    #  channel legitimately spreads onto the voices after its base
    #  and nothing here can see that.
    seen = {}
    for ch, (dev, voi) in enumerate(chan):
        if not dev:
            continue
        key = (dev, voi & 0x0F)
        if key in seen:
            print('*** WARNING: channels %d and %d both claim device '
                  '$%02X voice %d.  _benitoBindVoices lets the LAST '
                  'one win, so channel %d owns the reverse binding - '
                  'the earlier channel will still start notes and will '
                  'ignore its own controllers.'
                  % (seen[key], ch, dev, voi & 0x0F, ch))
        seen[key] = ch

    body = bytearray()
    for dev, voi in chan:
        body += bytes([dev, voi])
    assert len(body) == 32, len(body)
    out = b''
    # Settings first, so the chip is configured before the map that
    # brings rhythm mode up.  herbieGlobals is a read-modify-write on
    # the $BD shadow and does not actually care, but a reader of the
    # file should not have to know that.
    if glob:
        out += globals_record(glob)
    out += rec(0x40, 0, 0, bytes(body))
    # drums: one map for every device, or {index: map}, the index 1 SID,
    # 2 DAC, 3 OPL, 0 every one
    if isinstance(drums, dict):
        for idx in sorted(drums):
            out += rec(0x40, idx, 1, drums[idx])
    elif drums is not None:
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


def globals_from_args(a):
    """The chip global flags named on the command line, as one byte.

    None when nothing was named, which is not the same as zero: zero
    writes a record saying "all of these are off" and None writes no
    record at all.  They configure the chip identically - that is the
    whole point of the default being zero - but only one of them costs
    a record, and a bank should not carry one it does not need.
    """
    if not getattr(a, 'chip', None):
        return None

    flags = 0
    for name in a.chip:
        key = name.strip().upper()
        if key not in GLOBALS:
            raise SystemExit('unknown chip setting %r - one of %s'
                             % (name, ', '.join(sorted(GLOBALS))))
        flags |= GLOBALS[key]

    return flags


def cmd_devmap(a):
    """Write an M65D channel map, keeping the M65B already on the file."""
    chan = map_from_args(a)
    drums, entries = drums_from_args(a)
    glob = globals_from_args(a)

    dev = devmap_chunk(chan, drums, glob)
    sid, dac = bind(chan)

    print('M65D chunk: %d bytes' % len(dev))

    if glob is not None:
        print('  chip globals: $%.2x  %s'
              % (glob, ', '.join(sorted(k for k, v in GLOBALS.items()
                                        if glob & v)) or 'all off'))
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


# --------------------------------------------------------------- sysex
# Carrying the whole device - channel map, drum map and patch bank - over
# MIDI system exclusive, so an edit in the designer reaches the synth over
# the session that is already up, with no file and no SD card.
#
# The framing is the SAME framing rec() writes into an .mma.  Nothing below
# knows what a record MEANS: records are walked by their length field, which
# is what leaves room for OPL patches to travel through untouched the day
# the InsDesigner starts writing them.

SYX_MFR = 0x7D                  # non-commercial.  No registration needed,
SYX_DEV = 0x44                  # and $7E/$7F are the universal IDs, so out.
SYX_VER = 0x01

CMD_IDENT = 0x01
CMD_BEGIN = 0x10
CMD_OPEN = 0x11
CMD_DATA = 0x12
CMD_CLOSE = 0x13
CMD_END = 0x14
CMD_EDIT = 0x15
CMD_ABORT = 0x16

# Decoded bytes per REC DATA.
#
# A REC DATA carries a byte OFFSET rather than a chunk number, so this is a
# free choice rather than something the receiver's addressing dictates.  128
# packs to 147 and makes a 156 byte message, which sits well inside the 256
# byte output buffer that several sending tools default to - 256 byte chunks
# made 302 byte messages and MIDI-OX simply refused them.
#
# The last group of a chunk is part filled unless the size is a multiple of
# seven.  That path has to exist for the last chunk of a record anyway, so
# there is nothing to be gained by avoiding it here.
CHUNK = 128

TYPE_NAMES = {0x10: 'voice', 0x20: 'sample', 0x30: 'OPL',
              0x40: 'map', 0x50: 'settings'}

# Reserved in the protocol, not yet in the synth.  Delia receives and
# verifies these in full and then refuses them at REC CLOSE, so the day the
# driver lands it is one branch there and nothing here changes.
#   $30 came off this list when herbie arrived, and scott.s came off
#   it in the same change - this one was simply missed, and went on
#   printing "Delia will refuse this" against every OPL patch in a
#   bank Delia takes perfectly well.
#
#   $50 came off it on 2026-09-07, when herbieSetGlob landed and
#   _scottSet stopped NAKing one.  The list is empty and is kept for
#   the next type rather than deleted - the machinery below is the
#   part that was worth building.
TYPE_RESERVED = ()


def vlq(n):
    """A MIDI file variable length quantity."""
    out = bytes([n & 0x7F])
    n >>= 7
    while n:
        out = bytes([(n & 0x7F) | 0x80]) + out
        n >>= 7
    return out


def smf_sysex(msgs, spacing=1, ppqn=96, tempo=480000):
    """A format 0 SMF whose entire content is the device dump.

    The tempo is set so a tick really is the five milliseconds the spacing
    is chosen for - 125bpm at 96 PPQN.  Without it a player picks its own
    default and the spacing means whatever that happens to be.

    A file event wraps the message differently from the wire: the leading
    $F0 is the event type and the length that follows counts everything
    after it, terminator included.
    """
    trk = bytearray()
    trk += b'\x00\xff\x51\x03' + bytes([(tempo >> 16) & 0xFF,
                                          (tempo >> 8) & 0xFF,
                                          tempo & 0xFF])
    first = True
    for m in msgs:
        trk += vlq(0 if first else spacing)
        first = False
        trk += b'\xf0' + vlq(len(m) - 1) + m[1:]
    trk += b'\x00\xff\x2f\x00'

    return (chunk(b'MThd', struct.pack('>HHH', 0, 1, ppqn))
            + chunk(b'MTrk', bytes(trk)))


def read_vlq(b, i):
    v = 0
    while True:
        v = (v << 7) | (b[i] & 0x7F)
        more = b[i] & 0x80
        i += 1
        if not more:
            return v, i


def smf_with_song(msgs, song, spacing=1, gap=96, tempo=480000):
    """The device dump, a gap, then the song.

    `song` is the source file's own MThd and MTrk.  Its header decides the
    division, because its events are spliced in unchanged and re-timing them
    would mean re-encoding every delta in the file.

    The dump's tempo is set so a tick really is the five milliseconds the
    spacing is chosen for.  The song's own tempo meta, wherever it sits,
    takes over from there - tempo is running state, not a header field.
    """
    head = find_chunk(song, b'MThd')
    trk = find_chunk(song, b'MTrk')
    if not head or not trk:
        raise SystemExit('the source has no MThd/MTrk to carry')

    fmt, ntrk, div = struct.unpack('>HHH', head[8:14])
    if fmt != 0 or ntrk != 1:
        raise SystemExit('only a format 0, one track source can be spliced '
                         'this way (this one is format %d, %d tracks)'
                         % (fmt, ntrk))

    body = trk[8:]

    out = bytearray()
    out += b'\x00\xff\x51\x03' + bytes([(tempo >> 16) & 0xFF,
                                          (tempo >> 8) & 0xFF,
                                          tempo & 0xFF])
    first = True
    for m in msgs:
        out += vlq(0 if first else spacing)
        first = False
        out += b'\xf0' + vlq(len(m) - 1) + m[1:]

    # The song's first delta, pushed past the dump.  DEVICE END has to have
    # landed and been acted on before the first note arrives, or the note is
    # dropped by a synth that is still NOT READY.
    d0, i = read_vlq(body, 0)
    out += vlq(d0 + gap)
    out += body[i:]

    return chunk(b'MThd', struct.pack('>HHH', 0, 1, div)) + chunk(b'MTrk',
                                                                  bytes(out))


def seven(v):
    """A 16 bit value as three 7 bit bytes, most significant first."""
    return bytes([(v >> 14) & 0x7F, (v >> 7) & 0x7F, v & 0x7F])


def unseven(b):
    return (b[0] << 14) | (b[1] << 7) | b[2]


def pack7(data):
    """7 in 8 packing, the MIDI Sample Dump Standard idiom.

    Seven data bytes become eight MIDI bytes, the first carrying their seven
    top bits.  A short final group carries only as many as it has.
    """
    out = bytearray()
    for i in range(0, len(data), 7):
        grp = data[i:i + 7]
        msb = 0
        for n, v in enumerate(grp):
            if v & 0x80:
                msb |= 1 << n
        out.append(msb)
        out += bytes(v & 0x7F for v in grp)
    return bytes(out)


def unpack7(data):
    out = bytearray()
    i = 0
    while i < len(data):
        msb = data[i]
        i += 1
        for n in range(7):
            if i >= len(data):
                break
            out.append(data[i] | (0x80 if msb & (1 << n) else 0))
            i += 1
    return bytes(out)


def message(cmd, payload=b''):
    """One complete SysEx message, checksum and all.

    The sum is negated so that cmd through checksum inclusive adds to zero
    mod 128.  The receiver can then add bytes as they pass and check for
    zero at the end, holding no extra state - which matters when the bytes
    are arriving one at a time across several packets.
    """
    body = bytes([cmd]) + bytes(payload)
    if any(v & 0x80 for v in body):
        raise ValueError('command %02X has a payload byte with bit 7 set'
                         % cmd)
    ck = (-sum(body)) & 0x7F
    return bytes([0xF0, SYX_MFR, SYX_DEV, SYX_VER]) + body + bytes([ck, 0xF7])


def walk_records(body):
    """Every record in an M65B or M65D body, as (type, index, page, payload).

    By LENGTH, never by type.  A record this tool has never heard of is
    carried through with the rest instead of stopping here.
    """
    out = []
    i = 0
    while i + 5 <= len(body):
        typ, idx, page = body[i], body[i + 1], body[i + 2]
        sz = (body[i + 3] << 8) | body[i + 4]
        i += 5
        if i + sz > len(body):
            raise ValueError('record %02X/%d/%d claims %d bytes and only %d '
                             'are left' % (typ, idx, page, sz, len(body) - i))
        out.append((typ, idx, page, body[i:i + sz]))
        i += sz
    if i != len(body):
        raise ValueError('%d trailing bytes after the last record'
                         % (len(body) - i))
    return out


def record_messages(rec):
    """REC OPEN, one REC DATA per chunk, then REC CLOSE."""
    typ, idx, page, payload = rec
    for v, name in ((typ, 'type'), (idx, 'index'), (page, 'page')):
        if v > 0x7F:
            raise ValueError('%s %d does not fit a 7 bit field' % (name, v))

    out = [message(CMD_OPEN, bytes([typ, idx, page]) + seven(len(payload)))]
    for off in range(0, len(payload), CHUNK):
        out.append(message(CMD_DATA,
                           seven(off) + pack7(payload[off:off + CHUNK])))
    out.append(message(CMD_CLOSE, seven(sum(payload) & 0xFFFF)))
    return out


def device_messages(recs, edit=False):
    """The whole transaction: BEGIN, every record, END with the count.

    The count is what the .mid route has instead of ACKs.  Per record
    checksums catch a corrupted record; nothing but counting catches one
    that never arrived at all.
    """
    out = [message(CMD_EDIT if edit else CMD_BEGIN)]
    for r in recs:
        out += record_messages(r)
    out.append(message(CMD_END, bytes([(len(recs) >> 7) & 0x7F,
                                       len(recs) & 0x7F])))
    return out


def decode_messages(msgs):
    """Read a message list back to records, the way Delia will.

    This is the encoder's whole test.  It re-implements the receiver rather
    than reusing the builders above, so a mistake shared by both would still
    show up as a mismatch against the source .mma.
    """
    recs = []
    begun = False
    cur = None

    for m in msgs:
        if m[0] != 0xF0 or m[-1] != 0xF7:
            raise ValueError('message is not F0 ... F7')
        if m[1] != SYX_MFR or m[2] != SYX_DEV:
            raise ValueError('not ours: %02X %02X' % (m[1], m[2]))
        if m[3] != SYX_VER:
            raise ValueError('protocol version %d' % m[3])

        body = m[4:-1]                          # cmd through checksum
        if any(v & 0x80 for v in body):
            raise ValueError('data byte with bit 7 set')
        if sum(body) & 0x7F:
            raise ValueError('checksum')

        cmd, payload = body[0], body[1:-1]

        if cmd in (CMD_BEGIN, CMD_EDIT):
            begun, recs, cur = True, [], None
        elif cmd == CMD_OPEN:
            if not begun:
                raise ValueError('REC OPEN with no transaction open')
            cur = [payload[0], payload[1], payload[2],
                   unseven(payload[3:6]), bytearray()]
        elif cmd == CMD_DATA:
            if cur is None:
                raise ValueError('REC DATA with no record open')
            off = unseven(payload[0:3])
            dat = unpack7(payload[3:])
            end = off + len(dat)
            if len(cur[4]) < end:
                cur[4] += bytes(end - len(cur[4]))
            cur[4][off:end] = dat
        elif cmd == CMD_CLOSE:
            if cur is None:
                raise ValueError('REC CLOSE with no record open')
            if len(cur[4]) != cur[3]:
                raise ValueError('record %02X/%d/%d: %d bytes, %d declared'
                                 % (cur[0], cur[1], cur[2],
                                    len(cur[4]), cur[3]))
            if unseven(payload) != (sum(cur[4]) & 0xFFFF):
                raise ValueError('record %02X/%d/%d: sum'
                                 % (cur[0], cur[1], cur[2]))
            recs.append((cur[0], cur[1], cur[2], bytes(cur[4])))
            cur = None
        elif cmd == CMD_END:
            n = (payload[0] << 7) | payload[1]
            if n != len(recs):
                raise ValueError('END says %d records, saw %d'
                                 % (n, len(recs)))
            begun = False
        else:
            raise ValueError('command %02X' % cmd)

    if begun:
        raise ValueError('stream ends with the transaction still open')
    return recs


def cmd_sysex(a):
    """Turn an .mma's device map and patch bank into a SysEx stream."""
    if not a.mma:
        print('sysex needs --mma')
        return 1

    with open(a.mma, 'rb') as f:
        src = f.read()

    # The map FIRST, matching the order the .mma is written in and the
    # order the disk loader needs.  One envelope carries both.
    recs = []
    for tag in (b'M65D', b'M65B'):
        c = find_chunk(src, tag)
        if not c:
            print('%s: no %s chunk' % (os.path.basename(a.mma),
                                       tag.decode('latin-1')))
            continue
        got = walk_records(c[8:])
        print('%s: %d records, %d bytes'
              % (tag.decode('latin-1'), len(got), len(c) - 8))
        recs += got

    if not recs:
        print('nothing to send')
        return 1

    print('')
    reserved = 0
    for typ, idx, page, payload in recs:
        chunks = (len(payload) + CHUNK - 1) // CHUNK
        flag = ''
        if typ in TYPE_RESERVED:
            flag = '   RESERVED - Delia will refuse this'
            reserved += 1
        print('  %-9s %2d page %d  %6d bytes  %3d chunk%s%s'
              % (TYPE_NAMES.get(typ, '?%02X' % typ), idx, page,
                 len(payload), chunks, ' ' if chunks == 1 else 's', flag))

    msgs = device_messages(recs, edit=a.edit)
    raw = b''.join(msgs)
    print('\n%s, %d records, %d messages, %d bytes on the wire'
          % ('EDIT' if a.edit else 'DEVICE', len(recs), len(msgs), len(raw)))

    if reserved:
        print('  %d reserved record(s) - DEVICE END will fail its count and '
              'the synth\n  will stay NOT READY, which is the honest answer '
              'until the driver exists' % reserved)

    if a.verify:
        back = decode_messages(msgs)
        if back != recs:
            for n, (x, y) in enumerate(zip(back, recs)):
                if x != y:
                    raise SystemExit('record %d differs: %r vs %r'
                                     % (n, x[:3], y[:3]))
            raise SystemExit('%d records out, %d in' % (len(back), len(recs)))
        print('verify: %d records round tripped byte for byte' % len(back))

    if a.syx:
        with open(a.syx, 'wb') as f:
            f.write(raw)
        print('wrote %s, %d bytes' % (a.syx, len(raw)))

    if a.mid:
        if a.song:
            smf = smf_with_song(msgs, src, spacing=a.spacing, gap=a.gap)
        else:
            smf = smf_sysex(msgs, spacing=a.spacing)
        with open(a.mid, 'wb') as f:
            f.write(smf)
        secs = (len(msgs) * a.spacing + (a.gap if a.song else 0)) * 5.0 / 1000
        print('wrote %s, %d bytes, %s%.1fs before the first note'
              % (a.mid, len(smf),
                 'song included, ' if a.song else 'bank only, ', secs))
        if len(msgs) > 40:
            print('  one way, so nothing retries.  DEVICE END still catches')
            print('  a short delivery, but for a bank this size the live')
            print('  route with its ACKs is the one to trust.')
        else:
            print('  one way, so nothing retries - but small enough that')
            print('  one pass will do it.')

    if not a.syx and not a.mid:
        print('no --syx or --mid given, so nothing was written')


# --------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['drums', 'devmap', 'sysex'])
    ap.add_argument('--mid', help='SMF to append the bank to')
    ap.add_argument('--mma', help='sysex: the .mma to read the device '
                                  'map and patch bank out of')
    ap.add_argument('--syx', help='sysex: where to write the raw SysEx '
                                  'stream')
    ap.add_argument('--edit', action='store_true',
                    help='sysex: open with EDIT BEGIN rather than DEVICE '
                         'BEGIN, so the records that follow are added to '
                         'what the synth already holds instead of '
                         'replacing it.  This is the one to use for a '
                         'single changed patch.')
    ap.add_argument('--verify', action='store_true',
                    help='sysex: decode the output back to records and '
                         'check it equals the source, byte for byte')
    ap.add_argument('--song', action='store_true',
                    help='sysex: put the .mma\'s own MIDI track after the '
                         'dump, so one file loads its instruments and then '
                         'plays them')
    ap.add_argument('--gap', type=int, default=96,
                    help='sysex: ticks between the end of the dump and the '
                         'first note of the song.  DEVICE END has to have '
                         'landed before a note arrives or the note is '
                         'dropped by a synth that is still NOT READY. '
                         'Default 96, a beat.')
    ap.add_argument('--spacing', type=int, default=1,
                    help='sysex: MIDI file ticks between messages, five '
                         'milliseconds each.  0 piles them all on tick '
                         'zero, which is faster and risks the sender '
                         'outrunning the controller.  Default 1.')
    ap.add_argument('--out', help='where to write the .mma')
    ap.add_argument('--kick')
    ap.add_argument('--snare')
    ap.add_argument('--hat')
    ap.add_argument('--loop', action='append', metavar='IDX=START,LEN',
                    help='give sample patch IDX a loop, overriding what '
                         'its filename says.  Counted in SAMPLES, not '
                         'bytes - the synth doubles them itself for a 16 '
                         'bit patch.  e.g. 0=42092,2697')
    ap.add_argument('--name', action='append', metavar='IDX=NAME',
                    help='rename sample patch IDX, overriding its '
                         'filename.  The three are Kick, Snare and Hat '
                         'when nothing else says otherwise, which is '
                         'wrong the moment one of them is a trumpet.')
    ap.add_argument('--key', action='append', metavar='IDX=NOTE',
                    help='the root key sample patch IDX was recorded at, '
                         'as a MIDI number or a note name.  Overrides the '
                         'filename; 60 when neither says.  IGNORED on a '
                         'PERKEY channel, which plays every sample at its '
                         'own rate.')
    ap.add_argument('--rawdir', default='test',
                    help='where to drop the generated .raw files')
    ap.add_argument('--rate', type=int, default=None,
                    help='the rate to assume for supplied .raw files whose '
                         'NAME does not say - %d when nothing does.  A file '
                         'called "Trumpet 44100 8s.raw" says, and is '
                         'believed over this.  Getting it wrong plays a '
                         'sample at the wrong speed: a 44100 file declared '
                         'as 22050 comes out an octave low and half speed.'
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
                         'Sxxx sets the width, Wn sweeps it by n a pulse '
                         '(WnB bounces, WnO stops at the bound), Bxy '
                         'bounds the sweep to sixteenths x through y, '
                         'Dn delays, Jn loops.  '
                         'e.g. 2=B48/S600/W16B/J2')
    ap.add_argument('--pwstart', action='append',
                    metavar='IDX=MODE',
                    help='how a voice patch starts its pulse width at note '
                         'on: SQUARE (the default), KEEP to carry on from '
                         'the last note, or RANDOM.  e.g. 2=KEEP')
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
    ap.add_argument('--chip', action='append', metavar='SETTING',
                    help='devmap: a chip global - NOWSE, NOTESEL, '
                         'AMDEP or VIBDEP.  Repeatable.  Writes a $50 '
                         'record; omit it entirely and none is written')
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

    if a.what == 'sysex':
        return cmd_sysex(a)

    def conditio(raw, name, path, rate):
        """Trim the inaudible tail, then normalise.

        Normalising is about RESOLUTION as much as loudness.  An 8 bit
        sample peaking at 36 is using under six of its eight bits; bring
        it to full scale and set the balance with CC 7 instead, and the
        same mix arrives with less quantisation noise in it.
        """
        s = [x - 256 if x > 127 else x for x in raw]
        ms = len(raw) / float(rate) * 1000.0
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

    said = {}

    def load(idx, path, fallback, name):
        if path:
            said[idx] = parse_smpname(path)
            with open(path, 'rb') as f:
                d = f.read()

            #  Trimming a LOOPED sample cuts the tail its loop points
            #  are measured against, so the loop would end up pointing
            #  past the end of the data.  Refuse rather than produce a
            #  patch that is quietly wrong.
            if a.trim > 0.0 and said[idx].get('looplen'):
                raise SystemExit('--trim would invalidate the loop '
                                 'declared by %s' % os.path.basename(path))

            rate = said[idx].get('rate') or a.rate or RATE
            return conditio(d, name, path, rate)
        d = fallback()
        out = os.path.join(a.rawdir, '%s 22050 8s.raw' % name)
        with open(out, 'wb') as f:
            f.write(d)
        print('  %-6s synthesised -> %s, %d bytes' % (name, out, len(d)))
        said[idx] = {'rate': RATE}
        return d

    print('samples:')
    kick = load(0, a.kick, make_kick, 'kick')
    snare = load(1, a.snare, make_snare, 'snare')
    hat = load(2, a.hat, make_hat, 'hat')

    def pairs(args, what):
        out = {}
        for spec in args or []:
            idx, _, rest = spec.partition('=')
            if not rest:
                raise SystemExit('--%s wants IDX=%s' % (what, what.upper()))
            out[int(idx)] = rest
        return out

    loops = pairs(a.loop, 'loop')
    names = pairs(a.name, 'name')
    keys = pairs(a.key, 'key')

    def smp(idx, dflt, data):
        #  Flag, then filename, then the fallback: explicit over
        #  inferred over assumed.  All three are printed, so none of it
        #  is silent - a sample declared at the wrong rate is the
        #  quietest way there is to get an instrument wrong.
        spoke = said.get(idx, {})

        rate = a.rate or spoke.get('rate') or RATE
        name = names.get(idx) or spoke.get('name') or dflt

        if idx in keys:
            key = parse_note(keys[idx])
            if key is None:
                key = int(keys[idx])
        else:
            key = spoke.get('key', 60)

        if idx in loops:
            ls, ll = (int(v) for v in loops[idx].split(','))
        else:
            ls = spoke.get('loopstart', 0)
            ll = spoke.get('looplen', 0)

        print('  patch %d  %-12s %6dHz  root %3d%s'
              % (idx, name, rate, key,
                 '  loops at %d for %d' % (ls, ll) if ll else '  one shot'))

        return sample_patch(idx, name, data, key=key, rate=rate,
                            loopstart=ls, looplen=ll)

    print('sample patches:')
    body = (smp(0, 'Kick', kick) +
            smp(1, 'Snare', snare) +
            smp(2, 'Hat', hat))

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
    print('  8 bit signed throughout; see the sample patch list above')
    print('  root keys are IGNORED on a PERKEY channel, which plays every')
    print('  sample at its own rate.')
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
