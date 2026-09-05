"""SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
Copyright (c) 2026 M3wP

All rights reserved pending commercial terms.  See LICENSE.
"""
"""Build an OPL test bank: a rhythm mode kit, and melodic patches beside it.

WHY THIS EXISTS.  Surveying 1198 imported SBI instruments found every one
of them melodic - no percussion role appears anywhere in a real collection,
because the SBI extended fields are unused in practice.  So rhythm mode is
the one part of the OPL design that no amount of importing can exercise.
These five have to be authored.

They are OURS, which is the other half of it: nothing imported ships, so
the drums that eventually do ship have to start here anyway.

    python tools/mkoplkit.py -o test/oplkit.m65b
    python tools/mkoplkit.py -o bank.m65b --sbi test/_sbi --melodic 6

WHAT RHYTHM MODE ACTUALLY GIVES YOU.  Six melodic channels AND five
percussion voices at once, all five drivable from one MIDI channel through
PERKEY - each drum is its own hardware with its own key-on bit, so a kick,
a snare and a hat sound together with no allocation at all.  See
doc/OPL.md.

AND WHAT IT COSTS.  Only the bass drum is a full two operator voice, on
channel 6.  The other four are SINGLE operators borrowed from channels 7
and 8, and they share those channels' pitch in pairs: SD with HH, TOM with
TC.  So this kit sets each pair to the SAME fixed note.  That is not a
compromise being hidden - it is the hardware, and setting them equal makes
it explicit rather than letting whichever drum sounded last quietly retune
the other.

THESE VALUES ARE A STARTING POINT AND ARE MEANT TO BE TUNED BY EAR.  FM
percussion is not something anybody gets right from arithmetic; what
matters here is that the five voices exist, are distinguishable, and
exercise every path the driver has.  The registers are laid out one per
line with what each field does, so they can be pushed around without
decoding a hex constant first.
"""
import os
import sys
import argparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mkbank import (chunk, opl_patch, OPL_ROLES,          # noqa: E402
                    OPL_BD, OPL_SD, OPL_TOM, OPL_TC, OPL_HH)


def op(mult=1, ksr=0, eg=0, vib=0, am=0,
       tl=0, ksl=0, ar=15, dr=8, sl=0, rr=8, ws=0):
    """One operator's five registers, written as what they mean.

    eg=0 is PERCUSSIVE: the envelope keeps falling past the sustain level
    instead of holding there, which is what every one of these wants - a
    drum that sustained while the key was held would be a drone.
    """
    return [(am << 7) | (vib << 6) | (eg << 5) | (ksr << 4) | (mult & 0x0F),
            (ksl << 6) | (tl & 0x3F),
            ((ar & 0x0F) << 4) | (dr & 0x0F),
            ((sl & 0x0F) << 4) | (rr & 0x0F),
            ws & 0x03]


#   Silent operator, for the four voices that only have one.  A single
#   operator voice takes the CARRIER slot - _setup_rhythm offsets by +8 -
#   so the modulator half of its record is never written to the chip.
#   Filling it with attenuation rather than zeroes means that if one is
#   ever loaded onto a melodic channel by mistake it is quiet, not loud.
MUTE = op(tl=63, ar=15, dr=15, rr=15)


#   Two pitches, not four.  SD and HH are both on channel 7 and TOM and
#   TC are both on channel 8, so each pair shares one F-number and the
#   second to sound would otherwise retune the first.
NOTE_SD = 60
NOTE_TOM = 48

KIT = [
    #   BASS DRUM.  The only two operator percussion voice, on channel 6,
    #   and therefore the only one that is really FM.  The modulator adds
    #   the click and the carrier the body; feedback sharpens the click
    #   further.  CNT 0 is FM - additive here would just be two sines.
    ('BD', OPL_BD, 36,
     op(mult=1, tl=42, ar=15, dr=8, rr=4),          # modulator: the click
     op(mult=1, tl=0, ar=15, dr=6, rr=6),           # carrier: the body
     0x08),                                          # FB 4, CNT 0 (FM)

    #   SNARE, channel 7's carrier.  In rhythm mode the chip drives this
    #   from its noise generator rather than a clean phase, so the
    #   envelope is most of what shapes it - a fast fall with a little
    #   body left behind it.
    ('SD', OPL_SD, NOTE_SD,
     MUTE,
     op(mult=1, tl=0, ar=15, dr=10, rr=8),
     0x00),

    #   HI HAT, channel 7's modulator.  Noise again, and the shortest
    #   envelope in the kit - a hat that outlasts the snare sounds wrong
    #   even when both are individually fine.
    ('HH', OPL_HH, NOTE_SD,
     MUTE,
     op(mult=2, tl=4, ar=15, dr=13, rr=13),
     0x00),

    #   TOM, channel 8's modulator.  The one TONAL voice of the four -
    #   the chip gives it an ordinary phase generator, not noise - so a
    #   plain sine and a slower decay make it read as a pitch rather than
    #   a hit.
    ('TOM', OPL_TOM, NOTE_TOM,
     MUTE,
     op(mult=1, tl=0, ar=15, dr=5, rr=5),
     0x00),

    #   TOP CYMBAL, channel 8's carrier.  Noise, and the longest tail in
    #   the kit.  A high multiplier pushes it further from anything
    #   harmonic, which is what makes it read as metal rather than as a
    #   long snare.
    ('TC', OPL_TC, NOTE_TOM,
     MUTE,
     op(mult=8, tl=2, ar=15, dr=3, rr=3),
     0x00),
]


def melodic(path, count):
    """A few imported instruments to fill the six melodic channels.

    Imported material never ships - see LICENSE - so this is for local
    testing and the bank it writes is as untracked as its input.
    """
    from sbiimport import gather, load
    out, seen = [], set()
    for p in gather([path]):
        try:
            pa = load(p)
        except (ValueError, IndexError):
            continue
        #   Spread across ratios rather than taking the first N
        #   alphabetically, which would be six basses.
        if pa.ratio in seen:
            continue
        seen.add(pa.ratio)
        out.append(pa)
        if len(out) >= count:
            break
    return out


def main():
    ap = argparse.ArgumentParser(
        description='Build an OPL test bank with a rhythm mode kit.')
    ap.add_argument('-o', '--out', required=True)
    ap.add_argument('--sbi', help='a collection to take melodic patches from')
    ap.add_argument('--melodic', type=int, default=0,
                    help='how many melodic patches to add')
    a = ap.parse_args()

    body = b''
    idx = 0

    print('rhythm kit -')
    for name, role, note, mod, car, c0 in KIT:
        body += opl_patch(idx, name, mod, car, c0, role=role, fixed=note)
        print('  %2d  %-4s %-8s fixed note %3d  $C0 $%02X'
              % (idx, OPL_ROLES[role], name, note, c0))
        idx += 1

    if a.melodic:
        if not a.sbi:
            ap.error('--melodic needs --sbi')
        got = melodic(a.sbi, a.melodic)
        print()
        print('melodic, one per ratio so they are not six of the same thing -')
        for pa in got:
            body += opl_patch(idx, pa.name, pa.mod, pa.car, pa.c0,
                              transpose=pa.transpose)
            print('  %2d  %-16s ratio %2d:%-2d  %s'
                  % (idx, pa.name[:16], pa.ratio[0], pa.ratio[1],
                     'additive' if pa.additive else 'FM'))
            idx += 1

    open(a.out, 'wb').write(chunk(b'M65B', body))
    print()
    print('wrote %s, %d patches, %d bytes' % (a.out, idx, len(body)))
    print()
    print('SD and HH share channel 7\'s pitch, TOM and TC share channel 8\'s -')
    print('so each pair is set to the same fixed note (%d and %d) rather than'
          % (NOTE_SD, NOTE_TOM))
    print('letting whichever sounded last retune the other.')


if __name__ == '__main__':
    main()
