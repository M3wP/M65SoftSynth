"""SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
Copyright (c) 2026 Daniel England (M3wP)

Free for non-commercial use under PolyForm Noncommercial 1.0.0.
Commercial use needs a licence from the copyright holder.  See LICENSE.
"""
import re, math
src = open('src/benito.s','rb').read().decode('latin-1')
seg = src.split('valBenNFL0:')[1].split('\r\n\r\n')[0]
NF  = [int(m) for m in re.findall(r'\.loword\((\d+)\)', seg)]
K32 = int(re.search(r'VAL_BEN_M65RATEK\s*=\s*(\d+)', src).group(1))
DEF = int(re.search(r'VAL_BEN_DEFSKEY\s*=\s*(\d+)', src).group(1))
MAXN= int(re.search(r'VAL_BEN_MAXMIDIN\s*=\s*(\d+)', src).group(1))
K   = 2.0**24/40500000.0
ideal = lambda n,k,sr: sr*K*2.0**((n-k)/12.0)
cents = lambda a,b: 1200.0*math.log(a/b,2) if a>0 and b>0 else float('nan')

def calc(n,k,sr):
    if n > MAXN: n = DEF
    if k == 0 or k > MAXN: k = DEF
    R0    = (sr*K32 >> 16) & 0xFFFFFFFF
    ratio = (((NF[n]<<32)//NF[k]) >> 16) & 0xFFFFFFFF
    p2    = R0*ratio
    if (p2 >> 56) & 0xFF: return 0xFFFFFF
    r = (p2 >> 32) & 0xFFFFFF
    if (p2 >> 24) & 0x80:
        r += 1
        if r > 0xFFFFFF: r = 0xFFFFFF
    return r

print("K32=%d  DEFSKEY=%d  MAXMIDIN=%d  notes=%d\n" % (K32,DEF,MAXN,len(NF)))

print("chromatic run, 22050Hz sample rooted at key 60 (spot-check vs your converter):")
for n in range(57,70):
    r=calc(n,60,22050)
    print("   note %3d  rate %6d ($%06X)  %9.2f Hz  err %+7.4f cents"
          % (n,r,r,r*40500000.0/2**24,cents(r,ideal(n,60,22050))))

print("\nsemitone steps should each be x1.059463:")
p=None
for n in range(57,70):
    r=calc(n,60,22050)
    if p: print("   %3d->%3d  x%.6f  (%+.4f cents off equal temperament)"
                % (n-1,n,r/p,cents(r/p,2**(1/12.0))))
    p=r

w_all=(0,None); w_real=(0,None)
for sr in (8000,11025,16000,22050,32000,44100,48000):
    for k in range(1,MAXN+1):
        for n in range(MAXN+1):
            r=calc(n,k,sr)
            if r==0: continue
            e=abs(cents(r,ideal(n,k,sr)))
            if e>w_all[0]: w_all=(e,(n,k,sr,r))
            if 36<=k<=84 and abs(n-k)<=24 and e>w_real[0]: w_real=(e,(n,k,sr,r))
print("\nworst over entire space : %8.3f cents  (note=%d key=%d srate=%d rate=%d)"%(w_all[0],*w_all[1]))
print("worst realistic (k36-84,")
print("  +/-2 octaves)         : %8.4f cents  (note=%d key=%d srate=%d rate=%d)"%(w_real[0],*w_real[1]))
print("\nunset root key (Key=0) is read as %d, so a note-60 hit plays at unison: rate %d"
      % (DEF, calc(60,0,22050)))
print("saturation cases at 8k/22k/44.1k over all keys/notes: %d"
      % sum(1 for sr in (8000,22050,44100) for k in range(1,MAXN+1)
            for n in range(MAXN+1) if calc(n,k,sr)==0xFFFFFF))

# ---------------------------------------------------------------
# Control byte ($D720 + channel * $10), modelling _benitoCalcSmpCtrl
# ---------------------------------------------------------------
K = {m.group(1): int(m.group(2), 16) for m in
     re.finditer(r'(VAL_BEN_(?:ADCTL|SDPTH)_\w+)\s*=\s*\$([0-9A-Fa-f]+)', src)}

def ctrl(bdpth, llen):
    """None = patch rejected (carry set)."""
    if (bdpth & K['VAL_BEN_ADCTL_BITS']) < K['VAL_BEN_ADCTL_8BIT']:
        return None
    c = (bdpth & K['VAL_BEN_ADCTL_BITS']) | K['VAL_BEN_ADCTL_EN']
    if not (bdpth & K['VAL_BEN_SDPTH_SGN']):
        c |= K['VAL_BEN_ADCTL_USGN']
    if llen:
        c |= K['VAL_BEN_ADCTL_LOOP']
    return c

DEPTH = {0: 'msd4bLo', 1: 'msd4bHi', 2: 'msd8b', 3: 'msd16b'}
print("")
print("=== control byte ===")
print("  bdpth  depth    signed  loop -> $D720")
for signed in (True, False):
    for ordv in (0, 1, 2, 3):
        for llen in (0, 512):
            b = ordv | (0x80 if signed else 0)
            c = ctrl(b, llen)
            print("   $%02X   %-8s %-6s  %-4s   %s" % (
                b, DEPTH[ordv], 'yes' if signed else 'no',
                'yes' if llen else 'no',
                ('$%02X' % c) if c is not None else 'REJECTED'))

print("")
print("=== cross-check against the known good AnotherWorld values ===")
ok = True
for name, got, want in [
        ("8-bit signed, no loop  (sandy.s @loopoff)", ctrl(0x82, 0),   0x82),
        ("8-bit signed, looping  (sandy.s @loopon)",  ctrl(0x82, 512), 0xC2)]:
    good = (got == want)
    ok &= good
    print("  %-44s got $%02X want $%02X  %s"
          % (name, got, want, "OK" if good else "MISMATCH"))
print("  %s" % ("all match" if ok else "*** MISMATCH ***"))
print("")
print("  the old hardcoded $83 = EN + bits 11 = 16 bit, for 8 bit")
print("  signed sample data, which should have been $82")

# ---------------------------------------------------------------
# Expected hardware state for a 16-bit looping patch
#
# The audio DMA steps the play pointer in BYTES, so a 16 bit
# sample needs twice the rate.  Confirmed against a separate WAV
# player; _benitoCalcSmpRate does this unconditionally.
# ---------------------------------------------------------------
def rate16(note, key, sr, bits16):
    r = calc(note, key, sr)
    return min(r * 2, 0xFFFFFF) if bits16 else r

SR, KEY, BD = 22050, 60, 0x83          # 16 bit, signed, looping patch
print("")
print("=== 16 bit signed, %dHz, looping, root key %d ===" % (SR, KEY))
print("  bdpth  $%02X   ->  $D720 = $%02X  (EN + LOOP + 16 bit, signed)"
      % (BD, ctrl(BD, 512)))
print("")
print("  note    $D724-$D726     should sound at")
for n in (48, 55, 60, 62, 64, 67, 72):
    r = rate16(n, KEY, SR, True)
    print("   %3d   %6d ($%06X)   %9.1f Hz"
          % (n, r, r, SR * 2.0 ** ((n - KEY) / 12.0)))
print("")
print("  An 8 bit patch at the same rate uses half these values.")
print("  ssiz, LoopStart and LoopLen are byte quantities compared")
print("  against a byte pointer, so they are unaffected by depth.")
