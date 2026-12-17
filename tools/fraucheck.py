"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.  It is MIT because frau.s is, and a checker that
cannot travel with the thing it checks is not much use.
"""
"""Decode Frau's mDNS response out of the assembly itself.

    python tools/fraucheck.py

The response in frau.s is a fixed block of bytes with compression pointers
threaded through it, and a compression pointer is an OFFSET.  Get one wrong
and the packet still assembles, still sends, and arrives as a name made of
whatever happened to be at the address it pointed at instead - which the
browser at the far end will quietly decline to show.

So this reads the .byte directives straight out of src/frau.s, builds the
same bytes the assembler will, and walks them as a DNS message.  It is
checking the source rather than a copy of it, which is the only way this
kind of table can be checked at all without a MEGA65 and a packet capture.
"""

import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

TYPE = {1: 'A', 12: 'PTR', 16: 'TXT', 33: 'SRV', 255: 'ANY'}


# ------------------------------------------------------------- the assembly
def constants(text):
    out = {}
    for m in re.finditer(r'^(\w+)\s*=\s*(\d+)\s*$', text, re.M):
        out[m.group(1)] = int(m.group(2))
    return out


def term(tok, consts):
    """One .byte operand: $XX, a decimal, a "string", or >NAME / <NAME."""
    tok = tok.strip()
    if tok.startswith('"') and tok.endswith('"'):
        return list(tok[1:-1].encode('ascii'))
    if tok.startswith('$'):
        return [int(tok[1:], 16)]
    if tok.startswith('>') or tok.startswith('<'):
        v = consts[tok[1:].strip()]
        return [(v >> 8) & 0xFF if tok[0] == '>' else v & 0xFF]
    return [int(tok)]


def block(text, start, end, consts):
    """The bytes emitted between two labels, and where each label landed."""
    lines = text.split('\n')
    i = next(n for n, l in enumerate(lines) if l.startswith(start + ':'))
    out, marks = [], {}
    while i < len(lines):
        line = lines[i]
        i += 1
        m = re.match(r'^(\w+):', line)
        if m:
            marks[m.group(1)] = len(out)
            if m.group(1) == end:
                break
            continue
        m = re.match(r'^\s*\.byte\s+(.*?)\s*$', line)
        if not m:
            continue
        body = re.split(r',(?=(?:[^"]*"[^"]*")*[^"]*$)', m.group(1))
        for tok in body:
            out += term(tok, consts)
    return bytes(out), marks


# ------------------------------------------------------------------ the DNS
def name_at(d, i, seen=None):
    """A DNS name, following compression pointers, as dotted text."""
    seen = seen or set()
    parts = []
    while True:
        if i >= len(d):
            raise ValueError('name runs off the end of the message')
        n = d[i]
        if n == 0:
            return '.'.join(parts), i + 1
        if n & 0xC0 == 0xC0:
            if i + 1 >= len(d):
                raise ValueError('truncated compression pointer')
            ptr = ((n & 0x3F) << 8) | d[i + 1]
            if ptr in seen:
                raise ValueError('compression pointer loop at %d' % ptr)
            if ptr >= len(d):
                raise ValueError('pointer to %d, past the end (%d)'
                                 % (ptr, len(d)))
            seen.add(ptr)
            tail, _ = name_at(d, ptr, seen)
            parts.append(tail)
            return '.'.join(parts), i + 2
        if n & 0xC0:
            raise ValueError('label length %02X has reserved bits set' % n)
        parts.append(d[i + 1:i + 1 + n].decode('ascii', 'replace'))
        i += 1 + n


def records(d):
    qd, an, ns, ar = struct.unpack('>HHHH', d[4:12])
    i = 12
    for _ in range(qd):
        _, i = name_at(d, i)
        i += 4
    out = []
    for _ in range(an + ns + ar):
        nm, i = name_at(d, i)
        t, cls, ttl, rdl = struct.unpack('>HHIH', d[i:i + 10])
        i += 10
        rd, end = d[i:i + rdl], i + rdl
        out.append((nm, t, cls, ttl, rd, i))
        i = end
    return (qd, an, ns, ar), out, i


FAILED = []


def check(what, cond, note=''):
    print('  %-50s %s%s' % (what, 'ok' if cond else 'FAILED',
                            '  ' + note if note else ''))
    if not cond:
        FAILED.append(what)


def main():
    src = open(os.path.join(ROOT, 'src', 'frau.s'),
               encoding='utf-8').read().replace('\r\n', '\n')
    fox = open(os.path.join(ROOT, 'src', 'foxxy.s'),
               encoding='utf-8').read().replace('\r\n', '\n')
    consts = constants(src)
    consts.update(constants(fox))

    d, marks = block(src, 'datFrauRsp', 'datFrauEnd', consts)

    print('response: %d bytes' % len(d))
    for k in ('datFrauSvc', 'datFrauLcl', 'datFrauInst', 'datFrauHost',
              'datFrauAddr'):
        print('  %-14s at %d' % (k, marks[k]))
    print()

    print('header')
    counts, recs, used = records(d)
    check('every byte is accounted for', used == len(d),
          '%d parsed of %d' % (used, len(d)))
    check('it is a response, authoritative',
          d[2] & 0x80 and d[2] & 0x04, 'flags %02X%02X' % (d[2], d[3]))
    check('no questions, one answer, three additional',
          counts == (0, 1, 0, 3), str(counts))

    print('\nrecords')
    got = {}
    for nm, t, cls, ttl, rd, at in recs:
        tn = TYPE.get(t, str(t))
        got[tn] = (nm, cls, rd, at)
        print('  %-4s %-36s class %04X ttl %-5d %d bytes'
              % (tn, nm, cls, ttl, len(rd)))

    print()
    check('the four records are all there',
          set(got) == {'PTR', 'SRV', 'TXT', 'A'}, ' '.join(sorted(got)))

    svc = '_apple-midi._udp.local'
    check('the PTR is for the service',
          got['PTR'][0].lower() == svc, got['PTR'][0])

    inst, _ = name_at(d, got['PTR'][3])
    check('and points at our instance',
          inst.lower().endswith('.' + svc) and inst.startswith('DELIA-'),
          inst)

    check('the SRV is named for that instance',
          got['SRV'][0] == inst, got['SRV'][0])

    prio, wt, port = struct.unpack('>HHH', got['SRV'][2][:6])
    check('the SRV carries the control port',
          port == consts['VAL_FOX_CTRLP'], 'port %d' % port)

    target, _ = name_at(d, got['SRV'][3] + 6)
    check('its target is our host name',
          target.lower().endswith('.local') and target.startswith('DELIA-'),
          target)

    check('the A record answers for that exact name',
          got['A'][0] == target, got['A'][0])
    check('the A record holds four bytes',
          len(got['A'][2]) == 4, '%d' % len(got['A'][2]))

    check('the TXT is named for the instance', got['TXT'][0] == inst)
    check('the TXT is a single empty string',
          got['TXT'][2] == b'\x00')

    print('\ncache flush, which decides what a browser may evict')
    check('the PTR is SHARED - no flush bit',
          not got['PTR'][1] & 0x8000,
          'every synth on the LAN answers with its own')
    for k in ('SRV', 'TXT', 'A'):
        check('the %s is unique - flush bit set' % k,
              bool(got[k][1] & 0x8000))

    print('\nthe question templates')
    q, _ = block(src, 'datFrauQSvc', 'datFrauQHost', consts)
    nm, i = name_at(q, 0)
    check('the service template matches the service',
          nm.lower() == svc and i == len(q), nm)

    qh, _ = block(src, 'datFrauQHost', 'datFrauMIP', consts)
    nm, i = name_at(qh, 0)
    check('the host template matches the SRV target',
          nm.lower() == target.lower() and i == len(qh), nm)

    print('\nthe group')
    g, _ = block(src, 'datFrauMIP', 'datFrauMMAC', consts)
    check('the address is 224.0.0.251', tuple(g) == (224, 0, 0, 251),
          '.'.join(str(b) for b in g))
    m, _ = block(src, 'datFrauMMAC', 'cntFrauAnnc', consts)
    check('the MAC is the one that address maps to',
          tuple(m) == (0x01, 0x00, 0x5E, 0x00, 0x00, 0xFB),
          ':'.join('%02X' % b for b in m))

    print()
    if FAILED:
        print('%d FAILED' % len(FAILED))
        return 1
    print('all good')
    return 0


if __name__ == '__main__':
    sys.exit(main())
