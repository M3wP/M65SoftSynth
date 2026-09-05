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
network interface, so neither Rene nor Delia runs there at all. The old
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
| +0, +1 | F-number low, then block and F-number high - **a percussion voice's fixed pitch** |
| +2 | `$C0` - feedback and connection, **low nibble only** - see the driver rules |
| +3 to +7 | modulator: `$20 $40 $60 $80 $E0` |
| +8 to +12 | carrier: `$20 $40 $60 $80 $E0` |
| +$0D | **role** - see rhythm mode below |

Fourteen bytes of the sixteen. A rhythm voice's single operator lives in the
**carrier** slot, which is why `_setup_rhythm` offsets by `+$08`; the bass
drum is the exception and takes the full pair through `_setup_channel`.

That makes the new record:

    .struct BEN_OPCH_REF
        type    .byte
        core    .tag    BEN_OPCH_CORE   ; meta[8] + the 14 above + transpose
    .endstruct

Twenty-three bytes, exactly the size of `BEN_VPCH_REF`. One page, one record,
no multi-page anything.

**The transpose byte is not optional.** AdLib instrument sets carry a
per-instrument note offset almost universally, and without one a good half of
any converted bank sits an octave out. One byte, reserved now, whether or not
the first driver reads it.

**The layout above was derived by reading offsets, not from a format spec.**
`+0` and `+1` as percussion pitch is the least certain part of it and wants
confirming against a real SCUMM resource before anything writes files in this
shape.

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

## Waveforms

Four fixed shapes per operator, two bits each: sine, half-sine, abs-sine,
quarter-sine. Chosen once in the patch.

This is **not** a wavetable. The `wsiz` and `wtbl` machinery on the SID side
does not transfer, because there is nothing to step.

**They do nothing until WSE is set** (`$01` bit 5). Unset, every operator is a
plain sine and the patch's waveform bytes are silently ignored. It is a
chip-global, and it lives in the `$50` record below.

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

Two traps, both worth knowing before a kit is authored:

- **HH and SD share channel 7's F-number and block. TOM and TC share channel
  8's.** The hi-hat cannot be tuned independently of the snare. A five-entry
  PERKEY kit is really three pitches.
- **Rhythm mode is chip-global and steals three melodic channels from
  everything else in the file.** "This channel is OPL with PERKEY" is not a
  local statement. The synth validates nothing, so this is InsDesigner's to
  catch; see the OPL trap section in `DEVICEMAP.md`.

## The `$50` chip-global record

Four bytes, one used:

    +0  flags   bit 0   WSE, waveform select enable    -> $01 bit 5
                bit 1   NOTE-SEL                       -> $08 bit 6
                bit 2   AM depth                       -> $BD bit 7
                bit 3   VIB depth                      -> $BD bit 6
    +1..+3      reserved

**Rhythm mode is deliberately not in it.** It is *derived*: OR the role byte
of every instrument in the bank, and if any of them is percussion, turn rhythm
on. `benitoPrepare` in the old driver already does exactly this, and the
instinct is right - a stored flag can disagree with the patches it is supposed
to describe, and a derived one cannot.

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

## Still to decide

- **Bank select.** `PLAN.md` flags the record-byte and drum-map-page questions
  as wanting an answer before 1.00.00. Answer them **with** this record, not
  after it - both want spare bytes in the same places.
- **Voice allocation.** Nine melodic channels, or six under rhythm mode, is a
  bigger pool than either existing device has. The channel/voice state split
  described in `DEVICEMAP.md` is a prerequisite, not a nicety.
- **`EG-type` and the key scaling fields have no controller.** They are patch
  data only for now. Whether they should be reachable live is a real question
  and it is not answered here.
