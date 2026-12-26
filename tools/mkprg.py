"""SPDX-License-Identifier: MIT
Copyright (c) 2026 Daniel England (M3wP)

Free for anything, including commercial use, provided the notice stays
attached.  See LICENSE.
"""
"""Put a two byte load address in front of a raw image.

    python tools/mkprg.py obj/benito.bin 2000 -o obj/benito.prg

BASIC's BLOAD with P(...) skips the two bytes and loads where it is told,
so for the engine the address only says where it is linked.  Loaded
without P it would land there, which in BASIC 65 is the program text -
so always give P.
"""

import argparse


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('image')
    ap.add_argument('address', help='hex, 16 bit')
    ap.add_argument('-o', '--output', required=True)
    a = ap.parse_args()

    addr = int(a.address, 16)
    if not 0 <= addr <= 0xFFFF:
        raise SystemExit('a load address is 16 bits')
    data = open(a.image, 'rb').read()
    with open(a.output, 'wb') as f:
        f.write(addr.to_bytes(2, 'little') + data)


if __name__ == '__main__':
    main()
