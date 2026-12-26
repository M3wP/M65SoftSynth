"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Tokenise a BASIC 65 listing into a PRG that loads at $2001.

    python tools/bas65.py test/billy1.bas -o obj/billy1.prg

The keyword table is NOT copied here.  It is read from the MEGA65 ROM
source's own tools/keywordref.py, which is not under an open licence, so
this needs a checkout of it:

    --rom C:/Projects/_M65/mega65-rom     (the default)

The listing is plain text, one numbered line per line, in UPPER CASE -
that is what PETSCII calls unshifted, and what BASIC types.  Keywords are
matched longest first, anywhere outside a string, after a REM or inside
DATA, which is what the ROM's own cruncher does closely enough for
listings that do not hide keywords in variable names.  ? is PRINT.
"""

import argparse
import importlib.util
import os
import re
import sys

LOAD = 0x2001


def keywords(rom):
    path = os.path.join(rom, 'tools', 'keywordref.py')
    if not os.path.exists(path):
        sys.exit('no keyword table at %s - give --rom' % path)
    spec = importlib.util.spec_from_file_location('keywordref', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)

    table = {}
    for name, tok in mod.KEYWORDS.items():
        # LaTeX escapes in the source: CHR\\$ is CHR$.
        name = name.replace('\\', '')
        if name != name.upper():
            continue        # a description, not a keyword
        table[name] = bytes.fromhex(tok)
    return table


def crunch(text, table):
    words = sorted(table, key=len, reverse=True)
    out = bytearray()
    i = 0
    quote = False
    data = False
    while i < len(text):
        c = text[i]
        if quote:
            out.append(ord(c))
            quote = c != '"'
            i += 1
            continue
        if c == '"':
            out.append(ord(c))
            quote = True
            i += 1
            continue
        if data:
            out.append(ord(c))
            data = c != ':'
            i += 1
            continue
        if c == '?':
            out += table['PRINT']
            i += 1
            continue
        for w in words:
            if text.startswith(w, i):
                out += table[w]
                i += len(w)
                if w == 'REM':
                    out += text[i:].encode('ascii')
                    i = len(text)
                elif w == 'DATA':
                    data = True
                break
        else:
            out.append(ord(c))
            i += 1
    return bytes(out)


def build(src, table):
    lines = []
    for n, raw in enumerate(src.splitlines(), 1):
        raw = raw.rstrip()
        if not raw:
            continue
        m = re.match(r'\s*(\d+)\s?(.*)$', raw)
        if not m:
            sys.exit('line %d has no line number: %r' % (n, raw))
        if raw != raw.upper() and '"' not in raw:
            sys.exit('line %d is not upper case: %r' % (n, raw))
        num, body = int(m.group(1)), m.group(2)
        try:
            body.encode('ascii')
        except UnicodeEncodeError:
            sys.exit('line %d is not ASCII: %r' % (n, raw))
        lines.append((num, crunch(body, table)))

    out = bytearray(LOAD.to_bytes(2, 'little'))
    addr = LOAD
    last = -1
    for num, body in lines:
        if num <= last:
            sys.exit('line %d is out of order' % num)
        last = num
        addr += 2 + 2 + len(body) + 1
        out += addr.to_bytes(2, 'little') + num.to_bytes(2, 'little')
        out += body + b'\0'
    out += b'\0\0'
    return bytes(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('listing')
    ap.add_argument('-o', '--output', required=True)
    ap.add_argument('--rom', default='C:/Projects/_M65/mega65-rom')
    a = ap.parse_args()

    src = open(a.listing, encoding='ascii').read()
    prg = build(src, keywords(a.rom))
    with open(a.output, 'wb') as f:
        f.write(prg)
    print('%s: %d bytes' % (a.output, len(prg)))


if __name__ == '__main__':
    main()
