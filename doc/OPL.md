# The OPL

The MEGA65's FM chip as a third patch type beside voice and sample. **Nothing
here is built yet.** This is the design, the register reference, and the four
decisions the patch format needed, written down before the driver so that the
format decisions are made deliberately rather than around whatever the driver
happened to do first.

The prior art is in the tree and is worth reading before anything else:

| | |
|---|---|
| `_OLD/OPL/benito.s` | 926 lines of ca65. A working OPL driver that already loads a SCUMM-style instrument table, allocates channels, and handles rhythm mode. Most of what follows is derived from it |
| `_OLD/OPL/opl2test.s` | KickAssembler. A DRO replayer - it pushes a DOSBox OPL register capture at the chip. **Ancient, and does not work properly.** Take nothing from it that the ca65 driver does not also show |

Both predate the current engine and neither assembles against it.

## Where the chip is

    OPL2REG   $07FFDF40      register select
    OPL2VAL   $07FFDF50      data
    OPL2STT   $07FFDF60      status

Those are `$DF40`, `$DF50` and `$DF60` reached through the slow-device window.
The FM landed in the cartridge IO page by oversight rather than by design, but
it is **on every machine** - there is no expansion module to detect and no
graceful-degradation path to write.

**Xemu is not a target.** It supports neither the audio DMA interrupts nor the
network interface, so neither René nor Delia runs there at all. The old
driver's `DEF_BEN_USEXEMU` switch and its alternate `$0FE00000` register
window are dead weight and should not be carried across; nor should the
`$D067` bit 5 REALHW test the DRO player uses to choose between them.

## What an OPL2 patch is

Nine channels, two operators each. Per **operator**, five registers:

| register | contents |
|---|---|
| `$20` + op | AM (7) - VIB (6) - **EG-type** (5) - KSR (4) - MULT (3-0) |
| `$40` + op | KSL (7-6) - **TL** (5-0), total level |
| `$60` + op | **AR** (7-4) - **DR** (3-0) |
| `$80` + op | **SL** (7-4) - **RR** (3-0) |
| `$E0` + op | waveform (1-0) |

Per **channel**, one:

| register | contents |
|---|---|
| `$C0` + ch | output enables (7-4) - FB (3-1) - CNT (0) |

Operator offsets, which are not contiguous - `valBenOpOffsets` in the old
driver holds them as modulator/carrier pairs:

    channel   0   1   2   3   4   5   6   7   8
    op 1      0   1   2   8   9  10  16  17  18
    op 2      3   4   5  11  12  13  19  20  21

So eleven bytes describe a melodic patch completely. That is the same eleven
bytes as the AdLib SBI instrument, which is why converted banks are possible
at all.

`PLAN.md` used to say an FM patch is "a much larger and more structured thing
than an ADSR plus a wave table". It is right about structured and wrong about
larger - it is smaller than a SID voice patch. **The cost of the OPL is the
authoring page in InsDesigner and the driver, not the bytes.**

## The record

The old driver strides instruments by 16 from a base of `+$13`, and
`_setup_operator` reads the five operator registers straight out of the
instrument with `INZ` between each. Read back out of the offsets, the layout
is:

| offset | contents |
|---|---|
| +0 | **fixed note**, as a MIDI note. `$00` means play the key you were given, or on a PERKEY channel the drum map's note for it |
| +1 | **fine tune**, signed, in 256ths of a semitone |
| +2 | `$C0` - feedback and connection, **low nibble only** - see the driver rules |
| +3 to +7 | modulator: `$20 $40 $60 $80 $E0` |
| +8 to +12 | carrier: `$20 $40 $60 $80 $E0` |
| +$0D | **role** - `$00` melodic, `$01` BD, `$02` SD, `$03` TOM, `$04` TC, `$05` HH |
| +$0E | **transpose**, signed, in semitones |
| +$0F | reserved |

Sixteen bytes, so `BEN_OPCH_REF` is a type byte plus `meta[8]` plus these -
**25 bytes**, two more than `BEN_VPCH_REF`. One page, one record, no
multi-page anything.

A rhythm voice's single operator lives in the **carrier** slot, which is why
`_setup_rhythm` offsets by `+$08`; the bass drum is the exception and takes the
full pair through `_setup_channel`.

### What changed from the old driver's layout, and why

**Percussion pitch was a raw F-number and block pair at `+0`/`+1`. It is now a
MIDI note.** That was defensible while everyone assumed the AdLib rate. It is
not now: this core runs 20.8 cents off it, so a raw F-number lifted from any
AdLib bank is wrong by that much the moment it is written - and it would not
retune if `fs` were ever measured again or a core changed underneath. A MIDI
note goes through the same table as everything else and follows the chip.

It generalises for free, so it is not called "percussion pitch": `$00` means
play the key, anything else means always play that note, for **any** patch.
That is what DMX GENMIDI calls a fixed note and it is occasionally wanted on
melodic patches too.

**`+1` is a fine tune in 256ths of a semitone**, which is not an arbitrary
unit - it is the engine's own, shared by bend, vibrato and portamento. So it
adds straight into `valBenPBOf0` and needs no path of its own.

**`+$0E` is transpose in semitones.** AdLib instrument sets carry a
per-instrument note offset almost universally, and without one a good half of
any converted bank sits an octave out.

**The layout was derived by reading the old driver's offsets, not from a format
spec.** The operator blocks and the role byte are certain - `_setup_operator`
and `benitoPrepare` are unambiguous about them - and `+0`/`+1` were the least
certain part, which is now moot because they are being redefined anyway.

**Dual-voice instruments are declined.** DMX GENMIDI carries two 11-byte voices
per instrument with a detune between them, for chorusing. It doubles both the
record and the channel cost - two of nine channels for one note - and the same
effect belongs on CC 93 in a later device unit, where it can be applied to any
device rather than only this one. Until then it is an exercise for the
performer.

## The envelope, and where it differs from the SID

Still attack, decay, sustain, release. Three things invert, and all three
still assemble and still make a sound when they are wrong:

- **Per operator, not per voice.** Two operators, two complete envelopes. The
  modulator's shapes the timbre over time; the carrier's shapes the loudness.
  That split is why FM sounds alive, and why one ADSR cannot stand in for it.
- **Rates, not times, and the polarity is backwards.** 0-15 where **15 is
  fastest**. The SID's nibbles are also 0-15 but higher is *longer*. Anything
  that reuses `valBenAtk0`, `valBenDcy0` or `valBenRel0` unchanged produces
  exactly inverted results.
- **Sustain level is attenuation.** `SL` 0 is loudest, 15 is -45dB. The SID's
  sustain is a level with `$F` loudest. Inverted again, and it shares a byte
  with `RR`.

Two things have no SID equivalent at all:

- **`EG-type`** (`$20` bit 5). 0 is percussive: the note keeps decaying to
  silence *while it is held*. 1 is sustaining: it holds at `SL`. Organ versus
  plucked string is this one bit, and there is no controller for it.
- **Key scaling.** `KSR` (`$20` bit 4) shortens envelopes higher up the
  keyboard; `KSL` (`$40` bits 7-6) quietens them. Both per operator. At zero,
  every instrument sounds wrong across the range in a way that reads as a
  broken driver rather than a flat patch.

  **`KSL` is not stored in order of magnitude.** One and two are swapped:

  | value | attenuation |
  |---|---|
  | 0 | none |
  | 1 | 3 dB per octave |
  | 2 | **1.5** dB per octave |
  | 3 | 6 dB per octave |

  Worth stating because anything that presents `KSL` as a slider, or sorts
  it, or interpolates it, is wrong by a factor of two in the middle of its
  travel and still produces a sound. InsDesigner's Scale trackbar carries
  the musical order and swaps on the way to the record; see `VAL_KSLSWAP`
  in `FrameInsDesignerFMVoc.pas`.

## Waveforms

Four fixed shapes per operator, two bits each: sine, half-sine, abs-sine,
quarter-sine. Chosen once in the patch.

This is **not** a wavetable. The `wsiz` and `wtbl` machinery on the SID side
does not transfer, because there is nothing to step.

**They do nothing until WSE is set** (`$01` bit 5). Unset, every operator is a
plain sine and the patch's waveform bytes are silently ignored. It is a
chip-global, and it lives in the `$50` record below.

### Eight waveforms means an OPL3 editor

OPL3 widened the field to three bits and added four more: double-frequency
half-sine, double-frequency abs-sine, **square**, and a logarithmic sawtooth.
A PC editor offering eight - square among them - is an OPL3 tool.

**This core is OPL2 only**, confirmed by M3wP: the OPL3 registers are tied to
`$F`/`$FF`, which is also why the `$C0` high nibble had nothing behind it.

**And the failure is silent.** A YM3812 ignores the upper bits, so a patch
authored with waveform 6 (square) arrives as `110`, truncates to `10`, and
plays as waveform 2, abs-sine. No error, nothing obviously wrong, just not the
instrument that was drawn. **That is InsDesigner's to warn about**, not the
driver's to mask - masking is the same silent substitution one layer down.

The format needs nothing: the record stores the **whole** `$E0` byte per
operator rather than a two-bit field, so a core that ever implements the wider
field makes existing patches start working with no format change.

## Rhythm mode

`$BD` bit 5. Chip-global. It consumes melodic channels 6, 7 and 8 to make five
percussion voices:

| role | `$BD` bit | lives on |
|---|---|---|
| 1 BD | `$10` | channel 6, **both** operators - the only 2-op percussion voice |
| 2 SD | `$08` | channel 7 carrier, op offset `$14` |
| 3 TOM | `$04` | channel 8 modulator, op offset `$12` |
| 4 TC | `$02` | channel 8 carrier, op offset `$15` |
| 5 HH | `$01` | channel 7 modulator, op offset `$11` |

Role 0 is melodic. Those numbers are the old driver's `valBenMDVDRtbl`,
`valBenRhythmChn` and `valBenRhythmOp`, and they are kept rather than
renumbered.

Key-on for a percussion voice is its `$BD` bit, **not** `$B0` bit 5 - which is
why `_setup_rhythm` masks the bass drum's `$B6` write with `#$DF` on the way
past.

### Six melodic voices AND five drums, from one MIDI channel

Rhythm mode is not either/or. Channels 0 to 5 stay fully melodic while the
five percussion voices play, so a piece gets **six FM parts and a kit at the
same time**.

And the whole kit can run from **one MIDI channel**, which is what a drum part
usually wants. One device map entry, class `$30`, with **PERKEY** set: the
drum map turns each key into a patch number, each of those patches carries its
role byte, and the driver sets that role's bit in `$BD`. Nothing else is
needed.

**Five-voice polyphony falls out for free.** Each drum is its own hardware with
its own key-on bit, so a kick, a snare and a hat sound together with no
allocation logic at all - the role byte *is* the allocation. Two simultaneous
kicks are not possible, but a second kick retriggering the first is what a drum
machine does anyway.

The voices are at **fixed channels and cannot be moved**. The map entry should
still name voice 6 rather than leaving the field meaningless, because that is
what makes a collision with a melodic entry visible - though a rhythm entry
consumes **6, 7 and 8**, and only InsDesigner can know that.

Two traps, both worth knowing before a kit is authored:

- **HH and SD share channel 7's F-number and block. TOM and TC share channel
  8's.** The hi-hat cannot be tuned independently of the snare. A five-entry
  PERKEY kit is really three pitches.
- **Rhythm mode is chip-global and steals three melodic channels from
  everything else in the file.** "This channel is OPL with PERKEY" is not a
  local statement. The synth validates nothing, so this is InsDesigner's to
  catch; see the OPL trap section in `DEVICEMAP.md`.

## Controllers

The numbers are ones the SID side already uses, carrying meanings appropriate
to this device - the pattern CC 7 set, where it is SID master volume on one
device and sample level on another. An OPL channel never reaches the SID
branch, so nothing collides.

| CC | on an OPL channel | why this number |
|---|---|---|
| 71 | **feedback**, `$C0` bits 3-1 | CC 71 is *Timbre / Harmonic Intensity*, and feedback is exactly that - how hard operator 1 drives itself, adding harmonics until it goes to noise. It is resonance's opposite number: the knob that adds edge |
| 74 | **modulator TL** | CC 74 is *Brightness*, and on an FM patch the modulator's level **is** brightness. The single most useful live control the chip has |
| 72 / 73 / 75 | release / attack / decay, **on the carrier** | The carrier's envelope is the loudness envelope, so it carries the same musical meaning it does on a SID voice. The modulator's envelope is timbral and stays patch data |
| 1 | vibrato depth - **the engine's, not the chip's** | See below |
| 11 | **expression**, summed into the carrier's TL | An attenuation, added to velocity's. Bidirectional on a sounding note, which the SID's cannot be |
| 7 | **channel volume**, summed into the carrier's TL | Genuinely per channel here, unlike the SID's master level. See below |

### The chip's LFO stays patch data

It is much less than the name suggests. **Neither LFO has a rate control at
all**: tremolo is fixed at 3.7Hz and vibrato at 6.1Hz. Each has a single depth
**bit** - 1.0dB or 4.8dB, 7 cents or 14 cents - and both bits are **chip
global**. Per operator there is only an on/off switch each (`$20` bits 7 and
6).

So a controller aimed at it would reach four discrete states, and moving the
depth for one channel would move it for **every channel on the chip** - the
same trap rhythm mode has.

**The engine's own vibrato is strictly better in every respect.** It is
continuous in depth and in rate, it runs at Delia's 250Hz modulation clock, and
it is genuinely per channel. The OPL inherits it the moment the interpolated
F-number lands, because it is the same `valBenPBOf0` that bend and portamento
already use. The cost is two register writes per voice per modulation tick -
about 45,000 cycles a second across nine voices, out of forty million.

So the chip's AM and VIB switches stay **patch data**: a character choice baked
into an instrument, like `EG-type`.

### Velocity, and the trap in it

Loudness is `TL` on the **carrier** - six bits, 0 loudest, 0.75dB a step.

**But which operator is a carrier depends on `CNT`.** With `CNT=0` (FM) only
operator 2 is heard, so operator 2 scales. With `CNT=1` (additive) **both** are
heard and **both** must scale. A driver that always scales operator 2 is
silently wrong on every additive patch, and scaling the modulator in FM mode
does not change loudness at all - it changes brightness. The bug is inaudible
in one direction and sounds like a filter sweep in the other.

Worth saying that modulator scaling **is** musically desirable - harder is
brighter, as on a real instrument - but it has to be a deliberate, separate
amount rather than a side effect of getting the algorithm wrong.

### Expression and channel volume

Both work. They were left out for a bad reason: the controller map above was
written **before velocity was built**, and velocity's whole job is turning a
0-127 value into an **attenuation in TL steps** and adding it to the carrier's
total level - which is exactly what expression and channel volume need. Nobody
revisited the map once that existed.

Total level is a log-domain attenuator, so attenuations **add**:

    att = velT[vel >> 2] + exprT[expr >> 2] + volT[vol >> 2]

clamped at 63. That is also what MIDI means by velocity x expression x volume -
a product in amplitude is a sum in decibels - so the arithmetic the spec asks
for is the cheapest arithmetic available.

One table, read three times - the curve wanted is the same one and only the
value driving it differs. `_herbieChanAtt` adds the two channel terms to
velocity's, `_herbieVApply` calls it past the guard that establishes the voice
has a channel at all, and both controllers push live through the same arm in
`_benitoCCChange` that CC 71 and CC 74 use, walking every sounding voice the
channel owns. `_herbieDrumPrg` calls it too, because a kit that ignores the
fader while the melodic channel beside it answers is the half-built version.

**The default had to move, and it is worth knowing why.** `valBenVol0` held 64
- the Amiga nominal full volume - because the DAC was the only thing reading it,
and 64 is a register habit rather than a MIDI number. Fed to the table it is 11
TL steps, so every FM note would have come up **8.25dB down before anyone asked
for it**. It is now `VAL_BEN_CHVOLDEF` = 100, which is what General MIDI says
CC 7 holds when nobody has sent one. That makes **the DAC about 4dB louder**;
the pan arithmetic tops out at 99 rather than 63, still inside the `$7F` the
hardware stops liking, but any level balance measured before this is stale.

**It would be better here than on the SID**, which is worth saying because the
SID's version is the one everybody will have met first. A SID's sustain is a
*ceiling the envelope can only fall to*, so expression can pull a sounding note
down and can never lift it back - `_benitoVExpr` carries an explicit refusal
rather than a plain write, because writing a higher sustain mid-note does
nothing on real hardware.

OPL total level is a direct attenuator on the operator's output, applied
continuously rather than at an envelope transition. So FM expression is
**bidirectional on a sounding note** - down and back up - which is what a
performer expects and what the SID cannot give them.

**The `CNT` rule applies to all three of them**, exactly as it does to velocity:
with `CNT=0` only operator 2 is heard and only it scales; with `CNT=1` both are
heard and both must. That is the reason the three are summed into one number
before anything is written: they reach one `_herbieAtten` call, so the rule is
applied once by construction rather than three times by discipline.

No overflow is possible. Three table entries cap at 63 each and `_herbieAtten`
adds at most another 63 on top of that, which is 252 - inside a byte - and it
then clamps, so anything past 63 is simply silence.

### MULT stays patch data

`MULT` (`$20` bits 3-0) is the modulator's frequency against the carrier's, and
**the ratio between the two is the identity of an FM patch** - 1:1 reedy, 2:1
hollow, 1:2 brassy, distant ratios like 1:15 metallic. It is the most important
timbral parameter after the envelopes.

It is still patch-only, because it is stepped and identity-defining. Sweeping
it does not modulate an instrument, it swaps it for a different one.

Two oddities in the encoding, both easy to get wrong: **`0` means x0.5**, not
x0, and 11, 13 and 15 duplicate 10, 12 and 14 - there is no x11, x13 or x15.

**Ratio and waveform are not the same knob.** The waveform changes one
operator's own output shape before anything else happens; the ratio decides
where modulation puts new harmonics, since a carrier at C modulated at M
produces sidebands at C +/- nM. Ratio is *which* partials exist, modulator TL
is *how much* of them, waveform is *what shape* each operator contributes going
in. They compound rather than overlap, and that interaction is much of why
OPL2 sounds like itself rather than like clean two-operator sine FM.

### There is no panning

OPL2 is mono, `CHA`/`CHB` are OPL3, and this core ties those registers to
`$F`/`$FF`. **The mixer cannot pan it either.** Worth stating so nobody looks
for it - CC 10 does nothing on an OPL channel.

## The `$50` chip-global record

**Built on 2026-09-07.** `herbieSetGlob` takes one and `herbieGlobals`
applies it; `_scottSet` accepts it over SysEx and `loadDeviceMap` reads it
out of the file. It lives in the **M65D** chunk beside the channel map,
which is read before the bank, so the chip is configured before a single
instrument lands on it.

Four bytes, one used:

    +0  flags   bit 0   FORCE WSE OFF                  -> $01 bit 5
                bit 1   NOTE-SEL                       -> $08 bit 6
                bit 2   AM depth                       -> $BD bit 7
                bit 3   VIB depth                      -> $BD bit 6
    +1..+3      reserved

Bit 0 is an OVERRIDE, not the setting.  WSE is derived and normally on;
this only exists to turn it off deliberately, and zero - the value every
existing and absent record has - means "derive it", which is what a bank
that has never heard of this bit should get.

The same argument gives the record its default: **an all-zero record and
no record at all configure the chip identically**, and both give exactly
the three literal writes `herbieInit` used to make. So a file gains one
only when a setting is actually turned on, and a file that arrived with
one keeps it.

`$BD` is the awkward register. The same byte carries the two depths,
rhythm mode's enable and the five percussion triggers, so `herbieGlobals`
reads-modifies-writes `valHrbBD` rather than writing it whole - otherwise
applying a setting would silence a kit that was sounding. `herbieInit`
used to write `$BD` raw and leave the shadow holding whatever the last run
had put there; it clears the shadow first now, so the two agree from the
start.

**Rhythm mode and WSE are deliberately not in it. Both are DERIVED.** A
stored flag can disagree with the patches it is supposed to describe, and a
derived one cannot.

**Rhythm mode is derived from the DEVICE MAP, not from the patches.** This
paragraph used to say it was derived by OR-ing the role byte of every
instrument in the bank. That is not what the engine does and never was:
`_benitoBindVoices` sets `flgBenRhy` when **any channel in the map is OPL
with PERKEY**, and does not read a role byte at all. A bank full of role
1-5 patches sitting on a melodic channel leaves rhythm mode off.

The difference is not academic - it decides what a tool may display. An
indicator built from the roles would have told an author rhythm mode was on
while the machine had it off. InsDesigner's Chip Settings dialog reports the
map, and names the channel responsible.

WSE is derived by asking whether any operator anywhere has a non-sine
waveform. That derivation is still not built: `herbieGlobals` turns WSE on
unless bit 0 says otherwise, which is what `herbieInit` did literally
before. What InsDesigner shows instead is the **count of FM patches using a
non-sine wave**, which is the useful half - it says whether forcing select
off would change anything at all, where reporting WSE itself would only
restate the checkbox above it.

**Neither belongs in the patch record either, and for the same reason.** Each is
ONE BIT FOR THE WHOLE CHIP. Two patches that disagreed would be resolved by
whichever note sounded last, and the loser would change the timbre of every
other voice sounding at that moment - a chip-global masquerading as per-patch
state, which is the trap `DEVICEMAP.md` already records for rhythm mode.

WSE is not in SBI either, and that is the evidence rather than an accident: an
SBI carries the five registers per operator and `$C0`, all of them per-voice.
Register `$01` is not an instrument parameter, so no bank format carries it,
so every AdLib player that ever loaded one simply turned it on and left it.
452 of 2396 operators in a real collection use a non-sine waveform. Deriving it
reproduces what those players did without hard-coding what they assumed.

The one reason to force WSE OFF is emulating the original YM3526, which had no
waveform select at all. That is a deliberate choice about the whole chip, which
is exactly what this record is for - so it stays available as bit 0 rather than
being derived away entirely.

Three bytes are reserved because OPL3 wants somewhere to go and a format
change for one bit would be a poor trade.

## Note to F-number

`valBenNoteFreqs`, one octave, twelve entries:

    $200 $21E $23F $261 $285 $2AB $2D4 $300 $32E $35E $390 $3C7

Block comes from the octave, and the old driver subtracts `$1F` from the MIDI
note before dividing by twelve.

**The `$200` start is the good decision in this table and should be kept.** An
octave up is `$400`, exactly the top of the F-number range, so the table wraps
into the next block by doubling. Intervals are within a couple of cents
throughout.

### Bend, vibrato and portamento

What the table cannot do as indexed is bend, because a semitone is 30
F-number units at the bottom of it and 55 at the top. A fixed offset cannot be
scaled into it.

**Interpolate.** The engine's pitch offsets are already in 256ths of a
semitone and are already shared by bend, vibrato and portamento
(`valBenPBOf0`):

- the integer part of `note + offset` selects the table entry
- the fractional part interpolates linearly toward the next entry, using
  twice entry 0 as the entry above the top of the table
- if the result reaches `$400`, halve it and increment the block - which is
  not optional once the table is retuned; see below

One 16x8 multiply. Linear interpolation across a semitone is what every OPL
tracker does and the worst-case error is a fraction of a cent. Because it
consumes `valBenPBOf0`, **the OPL inherits all three controllers on the day
the driver lands**, with no new per-voice state.

### The octave, and where it came from

**This table is stock AdLib and was never retuned for this machine.** The
canonical octave is

    $157 $16B $181 $198 $1B0 $1CA $1E5 $202 $220 $241 $263 $287

and its index 7 - G - is `$202` against this table's `$200`. It is the same
table entered at G rather than at C, which is precisely what an offset of
`-$1F` wants: `31 mod 12` is 7. Whatever the offset is doing, it is the
original driver's own convention and not an adjustment for the MEGA65's bus or
port arrangement.

It is an octave low all the same, and the fix falls out of the requirement
below rather than out of a hardware test.

### The requirement: A=440 at note 69

The OPL has to agree with the SID and the DAC, because this engine plays them
in the same bar. So MIDI note 69 is 440Hz, equal temperament, and both open
questions become arithmetic.

**The note offset is 19, not 31.** MIDI 19 is G0 - table entry 0, block 0 - and
note 69 then falls on index 2 at block 4. The old `-$1F` put it at block 3,
which is the missing octave. `SBC #$1F` becomes `SBC #$13`.

**And the 16 cents is two errors stacked**, only the smaller of them this
driver's:

- **About 10 cents is stock AdLib, a software bug from 1987.** The canonical
  table was generated assuming a sample rate of 50,000Hz where the chip runs
  3.579545MHz / 72 = **49,715.9Hz**. `1200 * log2(49716/50000)` is **-9.9
  cents**, and the table shows its working: entry 0 is `$157` = 343, and
  `16.3516 * 2^20 / 50000` = 342.9. Every AdLib card ever made was that flat.
- **About 7 cents is local.** Re-entering the table at G rounded `$202` down to
  `$200`, which is -6.8 on its own.

The 9.9 is authentic and somebody covering a SCUMM score might want it. The 6.8
is a slip. Neither survives the argument above: against a SID voice a uniform
16 cents is beating, not character. If an authentic detune is ever wanted it
belongs in a patch's transpose byte, where it can be switched off.

**Measured, and anchored on the reading rather than derived back through the
rate**, so that A is exactly what the ear chose and the rest sit in true ratio
to it:

    valHrbFreq:
        .word   $20B, $22A, $24B, $26E      ; G  G# A  A#
        .word   $293, $2BA, $2E4, $310      ; B  C  C# D
        .word   $33E, $370, $3A4, $3DB      ; D# E  F  F#

A is `$24B` = 587. Worst entry is +1.00 cents. The top entry 987 still clears
the ten bit field and the doubling wrap is intact at 2 x 523 = 1046. Usable
range is MIDI 19 to 114 - 24.5Hz to 5.92kHz at block 7 - and the clamp below
the bottom stays as it is.

### `fs` is 49,124Hz, and the AdLib assumption was 20.8 cents out

**Measured on hardware 2026-09-05** and confirmed in tune cold on the table
above.

49,715.9Hz is 3.579545MHz / 72 - the NTSC colourburst crystal an **AdLib card**
used - and nothing ever established that this core clocks its OPL from anything
like it. It does not. M3wP raised that as a risk and it was not a caution but a
correction: **had the assumed table shipped, every FM note would have sounded a
fifth of a semitone flat** against the SIDs and the samples, which is well past
where an ear starts objecting.

    440 * 65536 / 587 = 49,124Hz        (fclk / 72 would be 3.537MHz)

**The octave is settled too, by observation rather than by arithmetic.** MIDI 69
sounded as A4 - not A3, not A5 - so the offset of 19 is right and the old
driver's 31 was an octave down, exactly as anchoring A=440 predicted.

**The error bar is +/- 1.5 cents.** One F-number step is 2.98 cents at A, and
587 is already the largest F-number this note can have - block 3 would double
it past the ten bit field - so that is the chip's floor rather than a choice.
It is comparable to the table's own worst entry, so there is little left to
win; if better is ever wanted it has to come from **counting** beats against
the DAC sine rather than from nulling them.

#### Read the core, first

Free, exact, no hardware run, and it answers more than it is asked. The MEGA65
core is open and M3wP has it - they patched the `$C0` decode in it themselves.
Whatever clocks the OPL is written down in there, and the same look settles
whether the timers exist, which the next section turns on.

A measurement can only say what the number is. The source says that *and* why,
which is what stops it moving under a future core.

#### Then have quincy time it

**`quincy.s` is already the right instrument and it already exists.** Its
reference is the audio DMA, off the fixed 40.5MHz system clock, reproducible to
one part in a million - 991258 against 991259 on two runs. It measures the CIA
tick and the SID oscillator separately against it, so an OPL measurement is the
same shape as `_quincyMeasSID` counting OSC3 half cycles, not a new idea.

On a real part **timer 1 ticks at exactly `fs/4`**, which gives the sample rate
without needing the divider chain, the crystal, or what the VHDL author
intended. Time a long span *defined by the OPL* rather than counting inside a
span defined by us:

    $04 <- $60          mask both timers
    $02 <- $00          timer 1 preset 0, so a period is 256 ticks
    $04 <- $80          reset the flags
    $04 <- $21          start timer 1, timer 2 masked

    then N times: poll status bit 6, and clear with $04 <- $80
    with the audio DMA timing the whole run

    fs = N * 256 * 4 / seconds

A period is about 20.6ms at the AdLib rate, so polling is unhurried and 64
periods is about 1.3 seconds. The DMA resolves that far finer than the fraction
of a cent this needs.

**Built, and the answer is no.** `_quincyMeasOPL` is in `quincy.s` behind
`DEF_SYN_OPLCAL`, and it was run on hardware on **2026-09-05**:

    OPL SAMPLE RATE
    OPL TIMER PERIODS      0

**There are no OPL timers on this core.** The measurement did exactly what it
was designed to do - it ran, it failed, and the failure is the answer, reported
the way `strQncNoOs` already reports a SID with no oscillator readback.

It stays in the tree. The cost is 478 bytes with the flag on and nothing with
it off, and a core that implements the timers finds the measurement already
written. It would settle the write-timing question at the same time, off the
same status polling.

It also means **there is no readable state on this chip at all**, which is what
sends `fs` to the ear.

#### If the timers really are absent, beat it against a SID

The oldest method and a good one. Sound an OPL A and a SID A together and count
the beats: two notes a small interval apart beat at their difference in Hertz,
so the count *is* the measurement.

**A cent at A440 is 0.254Hz.** Counting beats over ten seconds to within one
beat puts `fs` inside half a cent - better than the table's own worst entry.
Then

    fs = 49715.9 * (440 +/- beats_per_second) / 440

with the sign taken from which way the pitch moves when the F-number is nudged
up by one.

This is **a sustained pair of notes for ten seconds**, not a sweep - it is what
tuning has always been, and it is the only part of any of this that needs a
person.

##### But not against the SID, on this core

The same calibration run that found no OPL timers also printed **`SID CLOCK: NO
OSC 3 READBACK ON THIS CORE`**. `Fsid` is a compiled constant here, not a
measurement, so beating the OPL against a SID would be setting one unknown
against another and calling the difference an answer.

**Use the DAC.** Its rate derives from the audio DMA, which is timed off the
fixed 40.5MHz system clock - the one reference on this machine quincy pins to a
part in a million, and the reason `_quincyMeasDMA` is the authority rather than
the raster. See `CLOCKS.md`.

And the reference tone now exists, built for this:
**`test/Sine 22050 A4 16s [0 2205].raw`**. The numbers happen to be kind:

    22050 / 440 = 2205 / 44, exactly

so 2205 samples holding exactly 44 cycles sound at **440.000000Hz** with no
residual whatsoever. It is generated as `sin(2 pi C i / N)` and so is seamless
by construction - the step from the last sample back to the first is the same
3278 as every other step across the zero crossing. 4410 bytes.

**Its root key is MIDI 69**, which is the anchor the entire table is built on,
and that removes the last error source too: at A4 the rate ratio is exactly 1
and at A3 exactly one half, so neither test point carries any quantisation from
`_benitoDACRate` either. Both ends of the comparison are exact, and the only
uncertainty left is the ear - which is the whole point of choosing the notes
that ear hears best.

`test/Sine 22050 C4 x4.raw` stays. It is the older one, 337 samples over four
cycles at +0.63 cents from C4, and it has a job of its own now: beating a SID
against it says how far this core's compiled `Fsid` actually is, which nothing
else can say while OSC 3 will not read back.

**The OPL half of this test does not exist yet.** It needs a driver that can
sound one note - the table, the note-to-F-number conversion and a key-on. That
is the smallest useful piece of the driver and it is the piece worth writing
first, because until `fs` is known every other number here is provisional.

**Two instruments on this core now refuse to read back** - oscillator 3 and the
OPL timers. Readback is where this core is thin, and any future plan that leans
on one should assume it may not be there and say what it will do instead.

##### Use two notes, A3 and A4

M3wP hears A3 more clearly than A4, which decides it on its own - a
measurement that cannot be made accurately is not a measurement. But the pair
earns its place beyond that, because of where the two notes land.

**A3 is MIDI 57 and A4 is MIDI 69. With the offset at 19 both are table entry
2, `$244`, one block apart** - block 3 and block 4. Same F-number, adjacent
blocks. So the pair separates two faults that a single note cannot:

- **A wrong clock** is multiplicative. It gives the *same* cents error at both,
  and because beating scales with frequency the beat rate **doubles** from A3
  to A4.
- **Wrong block arithmetic** breaks the octave itself. A3 and A4 are then not
  1:2 apart at all, and the two beat rates do not stand in that ratio.

Neither note alone distinguishes them, and the block shift is otherwise
untested by anything here.

A4 keeps its own use. A cent is 0.254Hz there against 0.127Hz at A3, so it
gives twice the beats per cent and refines the number once A3 has said roughly
where it is. Sound each against its own SID note, one pair at a time.

Nothing about the design moves whatever the number turns out to be. The table's
shape is equal temperament either way; only the twelve constants scale, and a
factor near a power of two is absorbed by the block. What *would* move is the
note offset, so establish `fs` **before** `SBC #$13` is written down anywhere
but here.

**This costs the wrap its tidiness, and the interpolation has to notice.** The
old table's one elegant property was that 2 x `$200` is exactly `$400`, so
running off the top of the octave needed no thought. Entry 0 is now `$205`, so
the entry above `$3CF` is `$40A` - which does not fit the ten bit field. The
bend path needs an explicit normalise: **if the interpolated F-number reaches
`$400`, halve it and step the block.** The seam stays exact, because halving
1034 gives 517 back.

### The top of the range aliases, and that is the chip

Confirmed by ear on hardware: from about **block 6** upward the tone grows
increasingly inharmonic, and worse the higher it goes.

That is not a driver fault. The OPL2 produces its output at about 49kHz, so
Nyquist is around 24.5kHz, and every distortion product above that **folds
back down** to a frequency bearing no harmonic relation to the note. The
output format is logarithmic and coarse, so there is always something up there
to fold, and more of the series lands above the fold as the note rises - which
is exactly the "stranger the higher you go" that was heard.

**So the useful musical range is roughly blocks 1 to 5.** Real AdLib music sat
in the middle of the range and this is why.

**And `MULT` moves that ceiling down.** An operator at `MULT` 4 runs at four
times the note, so it begins folding about two octaves lower than a `MULT` 1
patch does. That is a real authoring constraint rather than a curiosity:
high-`MULT` patches are bright and characterful in the bass and turn to noise
in the treble, and InsDesigner should say so.

The one thing at the top that *is* ours: above MIDI 114 the block clamps at 7
and the note stops rising rather than wrapping. It stalls, it does not break.

**`tools/oplcheck.py` checks all of this**, beside `patchcheck.py` and
`bendcheck.py` and for the same reason: a single wrong table entry still
assembles and still sounds. It reads the table out of `herbie.s` rather than
re-deriving it, models `_herbieFreq` instruction for instruction across the
keyboard, and walks every note against every bend offset. `--rate` regenerates
the table for a different measured rate, so a re-measurement is one command.

Two things it settled.

**The `$400` normalise is not dead code.** It fires 286 times across a +/- 2
semitone sweep. That was the worry worth checking - it only triggers near the
top of an octave under a deep bend, which is exactly the kind of path that
tests clean and fails in a piece of music.

**Rounding the interpolation instead of truncating is not worth it.** It buys
0.16 cents - 2.98 becomes 2.82 - because the error is dominated by the chip's
own F-number spacing, 3.31 cents per step at the bottom of the table, plus the
table's residual. The truncating form above stands and the assembly needs no
extra `ADC`. Recorded because the next person to read that line will have the
same idea.

## Driver rules carried over from the old code

- **`$C0` to `$C8`: store FB and CNT only, and OR `$F0` in the driver.**
  The core ignores the high nibble, so the patch byte cannot carry anything
  useful there and no hand-authored patch should have to think about it.

  This is why the old code contradicts itself and why both halves work:
  `benitoInit` writes `$C0` <- `$F0` while `_setup_channel` writes the patch's
  byte **raw** straight over it, and the nibble never reaches anything either
  way. It was a **core bug** - the VHDL decoded those bits with OPL3 semantics
  and nothing behind them to implement, and the chip would go dead. M3wP fixed
  the core to ignore them.

  Write `$F0` anyway. It is ignored on a fixed core, it is the workaround on an
  unfixed one - `opl2test.s`'s init is commented "W/A: Init OPL2 CHA/CHB
  defaults", which is exactly that - and on a real OPL3 it is all four output
  enables on, which is the right default. It cannot be wrong in any of the
  three cases, so it is not worth making conditional.

  **What this does raise is a core version question**, and it is not about the
  chip: whether that fix is in the core the testers actually run. If it is not,
  a stock machine meets the dead-chip bug rather than a wrong note. Worth
  knowing before any of this ships, and worth a line in `FORTESTERS.md` when it
  does.
- **Note off matches on the key, not merely on the channel.**
  `_benitoNoteOff` scans `valBenChnAlloc` for the MIDI channel and then
  compares `valBenChnNote` before releasing. That is the rule the SID side has
  always used, and it is worth knowing that the OPL prior art agrees with it -
  the DAC side is the odd one out, which is the open question in `PLAN.md`.
- **`$B0` holds key-on, block and F-number high in one byte**, so every pitch
  change rewrites the gate. The old driver keeps `valBenChnB0Reg` per channel
  for this. It is the same shadow idiom, for the same reason, as
  `BEN_SCHN_DATA::gate` on the SID side.
- **The mixer has to be told.** `munch.s` programs the digi sources and the
  masters, and nothing for the FM, so whatever coefficient the FM source holds
  is at its power-on default. If a driver ever lands and produces no sound at
  all, this is the first place to look, not the driver.

  The only numbers on hand are `opl2test.s`'s - `$1C`/`$1D` speaker left,
  `$3C`/`$3D` speaker right, `$DC`/`$DD` and `$FC`/`$FD` headphones, at `$A0`
  - and given the source they are a starting point, not a fact. They are at
  least the right shape: `munch.s` uses the same `$D6F4`/`$D6F5` port pair and
  the same index layout, with `$1E`/`$1F` the left master and `$10`-`$13` the
  digi sources.

## Write timing

Every register write is address, then data, on two separate ports. The
question is whether anything has to happen between them.

**The working driver says no.** `_wait_OPL` and `_wait_short_OPL` in
`_OLD/OPL/benito.s` are stubs - `PHX`, `PLX`, `RTS`, with the delay loops
commented out - and `__BEN_WRITE_OPL_REG_IMM`'s call to `_wait_OPL` is
commented out too. `_write_OPL` still calls both, so the structure survives at
the cost of two `JSR`s, but nothing actually waits. Somebody took the delays
out and the driver went on working.

The `$98` iterations, and the comment that `$80` sometimes does not work and
even `$90` sometimes fails, are from `opl2test.s` - which is ancient and does
not work properly. They are not evidence about this chip.

So **assume no delay**. A patch load is eleven back-to-back writes and a
note-on costs roughly what a SID note-on costs. The 1kHz tick budget is not a
design constraint for the OPL, and the caching that would otherwise be needed
is not needed either.

A real YM3812 does need the delay - the datasheet asks for about 3.3us after
an address write and 23us after a data write - so this is a property of the
core rather than of the part it implements. Worth remembering if the core ever
changes underneath.

### Confirming it, if there is anything to confirm it with

**There is no ready bit to poll.** A YM3812's status register carries an IRQ
bit and two timer flags and nothing else - there was never a busy flag. So this
can be measured but never handshaken.

The timers are the only readable thing the chip has, and they exercise a full
address-then-data write:

    $04 <- $60          mask both timers
    $04 <- $80          reset the flags
    read status         expect $00
    $02 <- $FF          timer 1, a single 80us tick
    $04 <- $21          start timer 1, timer 2 masked
    wait ~100us
    read status         expect $C0
    $04 <- $60, $80     clear

Run it with no delay at all; a pass confirms what the stubs already imply.

**But the timers are reported unimplemented in this core**, in which case there
is nothing readable on this chip at all and this test cannot run. That is the
same question quincy is being asked below, so ask it once and both sections get
their answer.

If it cannot run, the evidence stands on the stubs - weaker than a measurement,
but not nothing, since somebody removed those delays from a driver that went on
working. What is left after that is audible and coarse: a patch load and a held
note either sound like the patch or do not. Worth remembering as a suspect if
notes ever come out intermittently wrong, because a dropped register write is
exactly that shape.

If a delay ever does turn out to be needed, two mitigations, both cheap and
both hanging off per-channel arrays that already exist: cache the last patch
per channel so an unchanged program change writes nothing, and keep
pitch-only updates to their two writes.

## What a real collection actually uses

Surveyed with `sbiimport.py --report` over 1198 SBI instruments. The point
of importing was that data somebody else made, to a spec we did not write,
finds assumptions that data made to fit never would. Mostly it **confirms**
the design - which is worth recording just as firmly, because the
alternative is re-arguing the same points later with nothing but reasoning.

**Nothing truncates.** Not one operator in 2396 carries an OPL3 waveform bit,
so the entire collection is playable on this chip with no silent
substitution. That was the open risk under "eight waveforms means an OPL3
editor", and for real-world SBI data it appears not to bite.

| | count | why it matters |
|---|---|---|
| additive (`CNT` 1) | **169** of 1198 | The velocity trap has teeth: 14% of a working collection would be silently wrong if the driver always scaled operator 2 |
| operators using `KSR` | **838** of 2396 | Key scaling was called "not optional" on reasoning alone. 35% is the reasoning being right |
| operators using `KSL` | **956** of 2396 | Likewise, 40% |
| operators using `AM` | **500** | Keeping the chip's LFO switches as patch data is correct - they are instrument identity, used by a fifth of everything |
| operators using `VIB` | **613** | And the `$50` record's depth bits are load-bearing rather than ballast |
| `MULT` 0 on **both** operators | **140** | Basses, sounding an octave down. `MULT` 0 is x0.5, not x1 - a driver that got that wrong would put a tenth of the collection an octave out |
| feedback values used | **all 8**, evenly | CC 71 has material to be judged against |

The commonest ratios are 1:1 (253), then 0:0, 0:1, 1:2 and 2:1 - so the
simple harmonic ratios dominate, as expected, and the interesting ones are a
long tail.

**One real gap: every one of the 1198 is melodic.** The extended fields carry
no percussion role anywhere in the collection, so **rhythm mode cannot be
tested from imported data** - the roles have to be assigned by hand, or a kit
authored from scratch. Worth knowing before the rhythm path is built and
somebody goes looking for a drum bank to try it on.

## Dual voice, which is our chorus

**Designed, not built.** Recorded here because POLY and voice claiming are the
next piece of work and they are what has to leave room for it.

DMX's GENMIDI format carries *two* 16-byte voices per instrument plus a signed
fine tune that applies to voice 2 only. With the double-voice flag set the
driver allocates two OPL channels for one note and detunes the second. The
beating between them is the chorus. That is the whole trick, and it costs
exactly double the polyphony.

We take the mechanism and move where it is declared.

### It lives in the map, not in the patch

DMX bakes it into the instrument. We put it on the **channel**, beside `POLY`
and `PERKEY`, for three reasons:

- The `$30` record is 24 bytes and a second voice doubles it.
- The device map already carries per-channel flags, and "dual, detune N" is
  channel state in exactly the way `POLY` is.
- It composes. Any patch becomes dual without a second patch being authored,
  and the same patch can be single on one channel and dual on another.

What DMX gets from baking it in is that its two voices can be **different
patches**, which is much of its character - a bright voice against a dull one
is not the same thing as one voice against itself. So the map names a second
patch index, with `$FF` meaning *the same patch again*. Cheap, and it covers
both.

### The same mechanism on the SID, and a second chip for width

A dual voice claims two voices **on its own device**: two OPL channels, or two
SID voices. It is not one device chorusing another.

That matters because chorus works by beating between **near-identical
partials**. A SID pulse wave against an OPL FM patch shares almost no spectrum,
so detuning one against the other gives two instruments in near-unison - a
layer, which may be musically excellent but is a different feature and must not
be called chorus.

On the SID there is a bonus the OPL cannot have: **put the second voice on a
different chip**. The MEGA65's four SIDs are already panned, so a dual voice
spread across two of them is detuned *and* stereo, for no extra cost at all.
The OPL is mono and cannot be panned even in the mixer, so its dual voice is
detune only.

### Depth is detune; motion is counterphase

The detune is an addend on `valBenPBOf0`, in 256ths of a semitone, which is the
same array bend, vibrato and portamento already arrive through. There is no new
arithmetic anywhere.

**There is no delay line and there cannot be one.** A real chorus modulates a
delay, and we have neither the memory for one nor any way to delay an FM
oscillator. What a delay is actually wanted for is *motion* - two statically
detuned voices sit still and sound like one slightly sour voice.

So motion comes from running the second voice's vibrato **180 degrees out of
phase** with the first. The LFO sign is already a byte, so this is one bit per
voice, and detune plus counterphase moves the way a chorus moves.

A few milliseconds of **note-on delay** is also cheap and does thicken an
attack, but it smears the transient - which on a percussive FM patch is the
character. **Space is reserved for it in the map and it is off.**

### The polyphony arithmetic, which is the real cost

Nine melodic voices. A dual-voiced channel plays **four** notes. With rhythm
mode holding channels 6, 7 and 8, six melodic voices means **three**.

Voice stealing starts to matter in a way it does not today, and both halves of
a dual note have to be stolen together - a half-stolen dual voice is a detuned
note playing alone, which is worse than either outcome.

## Still to decide

- **Bank select.** `PLAN.md` flags the record-byte and drum-map-page questions
  as wanting an answer before 1.00.00. Answer them **with** this record, not
  after it - both want spare bytes in the same places.
- **Voice allocation is not a blocker.** Nine melodic channels, or six under
  rhythm mode, is a bigger pool than either existing device has - but the
  channel/voice split it needs is **already built** (`_benitoBindVoices`,
  `valBenChDev0`, `valBenChVce0`; 251 bytes). What remains is parsing `M65D`
  into those tables and the PERKEY lookup at note on. POLY itself needs nothing
  new - see "POLY on the OPL" in `DEVICEMAP.md`.
- **`EG-type` and the key scaling fields have no controller.** They are patch
  data only, along with `MULT`, the waveforms, and the chip's own AM and VIB
  switches. That is a deliberate line: patch data is what an instrument *is*,
  controllers are what a performer *does* to it.
- **Chorus, on CC 93, in a later device unit.** It is what replaces DMX's
  dual-voice instruments, and putting it in its own unit means it applies to
  every device rather than only this one.
