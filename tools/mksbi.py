"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
"""Write SBI instruments to test the importer with.

Ours, not borrowed - the point is to exercise the reader, and for that
a file whose every byte is known beats a real instrument whose bytes
are somebody else's.  They go in test/_sbi/, which .gitignore keeps out
of the repo entirely.

Three of them, because the interesting paths are the ones that REFUSE:

  plain     a melodic patch, nothing odd.  Should import silently.
  warny     a name too long for our meta, OPL3 bits in both waveform
            bytes, an OPL3 output nibble in $C0, and a transpose byte
            of -93 that was never a transpose.  Should import and say
            four things.
  snare     percussion byte 7, which is our SD, with a fixed note.
            Should come in as a drum with the role already set.

The GENERATOR is what lives in the repo, not the files it writes.
mkdistro excludes the .sbi extension outright, and the value of that
guard is that it needs no judgement at distribution time - "except
the ones we made ourselves" puts the judgement straight back in, and
judgement at distribution time is the thing that goes wrong.  Anyone
who wants these runs the script.
"""

import os
import struct

OUT = 'test/_sbi'

SIG = b'SBI\x1a'


def sbi(name, mod, car, c0, perc=0, trans=0, pnote=0):
    """52 bytes.  The eleven registers are INTERLEAVED - modulator,
    carrier, modulator, carrier - which is the whole reason the reader
    has a de-interleave in it."""
    raw = bytearray(52)
    raw[0:4] = SIG
    nm = name.encode('latin-1')[:31]
    raw[4:4 + len(nm)] = nm

    for i in range(5):
        raw[36 + i * 2] = mod[i]
        raw[37 + i * 2] = car[i]

    raw[46] = c0
    raw[47] = perc
    raw[48] = trans & 0xFF
    raw[49] = pnote
    return bytes(raw)


#   $20, $40, $60, $80, $E0 for each operator.
#   mult 1, level, attack/decay, sustain/release, waveform.
PLAIN_MOD = [0x21, 0x18, 0xF4, 0x26, 0x00]
PLAIN_CAR = [0x21, 0x00, 0xF4, 0x26, 0x00]

FILES = [
    ('plain.sbi', sbi('Reedy', PLAIN_MOD, PLAIN_CAR, 0x04)),

    #   Every warning at once.
    ('warny.sbi', sbi('A Very Long Instrument Name',
                      PLAIN_MOD[:4] + [0x06],      # OPL3 waveform 6
                      PLAIN_CAR[:4] + [0x05],      # OPL3 waveform 5
                      0xF4,                        # OPL3 output enables
                      perc=200,                    # not a percussion voice
                      trans=-93)),                 # not a transpose

    ('snare.sbi', sbi('Snap', PLAIN_MOD, PLAIN_CAR, 0x00,
                      perc=7, trans=0, pnote=60)),
]

os.makedirs(OUT, exist_ok=True)
for name, data in FILES:
    p = os.path.join(OUT, name)
    open(p, 'wb').write(data)
    print('wrote %s, %d bytes' % (p, len(data)))
