"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Dump the MIDI event stream of a .mma (SMF + appended M65B chunk)."""
import sys
import struct

CC = {1: 'Modulation', 6: 'Data Entry MSB', 7: 'Volume', 10: 'Pan',
      11: 'Expression', 38: 'Data Entry LSB', 64: 'Sustain', 74: 'Cutoff',
      98: 'NRPN LSB', 99: 'NRPN MSB', 100: 'RPN LSB', 101: 'RPN MSB',
      120: 'All Sound Off', 121: 'Reset Controllers', 123: 'All Notes Off'}

NAMES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B']


def note(n):
    return '%s%d' % (NAMES[n % 12], n // 12 - 1)


def main(path):
    d = open(path, 'rb').read()
    pos = 0
    rpn = {}
    while pos < len(d) - 8:
        tag = d[pos:pos + 4]
        ln = struct.unpack('>I', d[pos + 4:pos + 8])[0]
        body = d[pos + 8:pos + 8 + ln]
        print('== chunk %s, %d bytes ==' % (tag.decode('latin-1', 'replace'), ln))
        if tag == b'MThd':
            fmt, trk, div = struct.unpack('>HHH', body[:6])
            print('   format %d, %d track(s), %d PPQN' % (fmt, trk, div))
        elif tag == b'MTrk':
            dump(body, rpn)
        pos += 8 + ln


def vlq(b, i):
    v = 0
    while True:
        v = (v << 7) | (b[i] & 0x7F)
        more = b[i] & 0x80
        i += 1
        if not more:
            return v, i


def dump(b, rpn):
    i = 0
    t = 0
    run = None
    while i < len(b):
        dt, i = vlq(b, i)
        t += dt
        if b[i] & 0x80:
            run = b[i]
            i += 1
        st = run
        hi, ch = st & 0xF0, st & 0x0F
        pre = '  t=%-7d ch%-3d' % (t, ch)
        if st == 0xFF:
            typ = b[i]
            i += 1
            ln, i = vlq(b, i)
            data = b[i:i + ln]
            i += ln
            if typ == 0x51:
                us = data[0] << 16 | data[1] << 8 | data[2]
                print('  t=%-7d      meta tempo %d us/qn (%.2f bpm)'
                      % (t, us, 60000000.0 / us))
            elif typ == 0x2F:
                print('  t=%-7d      meta end of track' % t)
            else:
                print('  t=%-7d      meta %02X %r' % (t, typ, bytes(data)))
            continue
        if st in (0xF0, 0xF7):
            ln, i = vlq(b, i)
            i += ln
            continue
        if hi in (0xC0, 0xD0):
            print('%s %s %d' % (pre, 'program' if hi == 0xC0 else 'aftertouch',
                                b[i]))
            i += 1
            continue
        a, c = b[i], b[i + 1]
        i += 2
        if hi == 0x90 and c:
            print('%s note on   %-4s vel %d' % (pre, note(a), c))
        elif hi == 0x80 or (hi == 0x90 and not c):
            print('%s note off  %-4s' % (pre, note(a)))
        elif hi == 0xE0:
            raw = (c << 7) | a
            print('%s PITCH BEND raw %5d  (%+d from centre)'
                  % (pre, raw, raw - 8192))
        elif hi == 0xB0:
            name = CC.get(a, '')
            extra = ''
            if a == 101:
                rpn[(ch, 'm')] = c
            elif a == 100:
                rpn[(ch, 'l')] = c
            elif a == 6:
                sel = (rpn.get((ch, 'm'), 127), rpn.get((ch, 'l'), 127))
                extra = '   <- RPN %s%s' % (
                    sel, ' = PITCH BEND RANGE, %d semitones' % c
                    if sel == (0, 0) else ' (not RPN 0, ignored by Rene)')
            elif a == 38:
                extra = '   (Rene ignores the cents)'
            print('%s CC %-3d %-18s = %-3d%s' % (pre, a, name, c, extra))
        else:
            print('%s %02X %d %d' % (pre, st, a, c))


for p in sys.argv[1:]:
    print('#### %s' % p)
    main(p)
    print()
