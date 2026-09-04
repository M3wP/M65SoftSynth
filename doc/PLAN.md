> **Status at 2026-09-01.**
>
> Steps 1-3 DONE and verified on hardware. The restructure into `src/` was
> checked byte-identical against a baseline build of `_OLD/MIDI/rene.s` before
> any behaviour changed.
>
> Verified on hardware: sample pitch across two octaves, 16 bit rate doubling,
> the `$D720` control byte, looping, tempo against a DAW over 17 bars, DAC
> volume and constant-power pan, pitch bend over a 7 semitone range, and mod
> wheel vibrato at both 96 and 480 PPQN. Test files are in `test/` as `.mma`
> (the `.mid` with the `M65B` patch chunk appended - the `.mid` alone will not
> play). `doc/mmadump.py` prints any of their event streams.
>
> Step 4 PART DONE and verified on hardware: CC 7 volume and CC 10 pan on the
> DAC channels, pitch bend with RPN 0 bend range, and CC 1 mod wheel vibrato -
> see STRUCTURE.md "Pitch bend and vibrato". Velocity to sustain is in and verified
> (vel1, vel2). Expression is in and verified (expr1 to expr3:
> the downward sweep follows, the upward sweep is correctly ignored, and a
> fresh note picks up the standing fader position). Note velocity changed how
> every earlier test sounds, because they all play at velocity 100. Channel mode
> messages are in and verified by alloff1, 120, 121 and 123 alike. The sustain
> pedal is in and verified (sus1).
>
> The per-chip filter is IN, not yet heard on hardware. A channel sets the
> filter of whichever chip its own voices are on, so the chip lookup the device
> map made possible is finally used and the old "channel 0 only, chip 0 only"
> special case is gone:
>
> | CC | | |
> |---|---|---|
> | 74 | cutoff MSB | also CC 16, whose defined LSB partner is 48 |
> | 48 | cutoff LSB | the fine half, MSB first per the spec |
> | 71 | resonance | four bits is all the chip has |
> | 70 | mode and routing | 0 off, 1 LP, 2 BP, 4 HP, 5 notch - the value's low three bits ARE $D418 bits 4-6 |
>
> The cutoff is eleven bits, three in $D415 and eight in $D416, so a lone CC 74
> reaches 128 of the 2048 steps and the pair reaches all of them. $D417 and
> $D418 each hold two unrelated things and are write only, so both are shadowed
> per chip. CC 70 routes THIS CHANNEL'S voices by walking _benitoNextVoice,
> which is the polyphony iterator doing a second job. sync2 is the test, and
> its resonance is a --res flag rather than pinned at the top: the MEGA65's
> filters are not the chip's and are widely disliked, so the demo should not
> open at maximum resonance.
>
> Ring modulation and hard sync need NO synth code - the wave table byte goes
> straight to the control register, so $15 is a ringing triangle and $23 a
> synced sawtooth. What was missing was only a way to drive the modulator
> voice, which is two channels on adjacent voices of one chip with the
> modulator on $E0, the inaudible command: control register zero, oscillator
> still running. ring1 and sync1 are both VERIFIED on hardware.
>
> Pitch
> bend on the four sample channels is deliberately left out for now - it needs
> the whole rate calculation redone rather than a register rewritten.
>
> The IRQ screen output is scaffolding and is now off behind DEF_RENE_IRQDBG.
> The border is not: black between entries, white while the handler works, and
> RED from the first time an entry ran long enough that the next tick was
> already waiting. Sticky, because one late tick is too quick to see. When it
> is late the missed tick is taken inside the same entry rather than lost -
> reading $DC0D is what clears the CIA flag, so noticing a late tick and
> leaving it would DROP it, and a player that drops ticks drops notes.
>
> TIMING BUG, fixed 2026-09-01: the tick that processed events did not count
> down toward the next one, so every event GROUP cost an extra tick. One group
> a beat is under a percent and invisible, which is why it survived the tempo
> test against a DAW over 17 bars. A 14 bit filter sweep sends a group every
> three ticks, and demo1's solo ran 36% slow.
>
> InsDesigner moved to `tools/insdesigner/` and gained patch editing and wave
> table editing. Tested and working.
>
> The M65D device map chunk is BUILT AND VERIFIED, both passes - the
> channel/voice split with all routing through _benitoChanDev, and the chunk
> parse with the drum map and PERKEY. Verified by drums1: kick and snare on
> channel 9, hats on channel 10, both PERKEY on their own DAC voice. See
> doc/DEVICEMAP.md.
>
> POLY is BUILT AND VERIFIED. A POLY channel spreads over the
> voices next to the one it is mapped to, up to the end of its own SID chip -
> WIDE lifts that limit - and `_benitoAllocVoice` picks one round robin at note
> on, stealing the oldest sounding voice when they are all busy. Note off,
> expression, the pedal, the channel mode messages and pitch bend all walk the
> channel's voices through `_benitoNextVoice` now, so a MONO channel takes the
> same path with one voice in it. `drums2` is the test: a POLY sawtooth
> accompaniment, a MONO triangle bass on another chip, and the drums1 kit
> unchanged - heard on hardware and correct. See doc/DEVICEMAP.md "POLY:
> where the voices come from".
>
> `_benitoInitSIDs` had a dead branch: the DEZ/BMI that should have fired the
> per-chip filter and volume writes every third voice could never be taken,
> because the LDZ below it reseated the count on every pass. It came out right
> anyway - the third voice of each chip is the one whose base + 7 lands on
> $D415 - at the cost of eight stray writes into voice frequency and pulse
> width at init. BMI is now BPL.
>
> `doc/mkbank.py` grew a `devmap` mode, `--chan`/`--base`/`--drum` for building
> a channel map from the command line, and `--voice` for plain SID patches, so
> a test .mma can be built without the InsDesigner.
> The headline of that design: keymap and voicing are orthogonal, so PERKEY
> drums need no voice allocator, and the real cost is separating channel state
> from voice state - which is the same work polyphony needs.
>
> The wave table Delay command is FIXED and its encoding settled - `$01`-`$0F` is
> a hold of exactly that many pulses, and `$00` is a no-op rather than the end of
> the table, which is what the code always did. Tables reach 255 entries now; the
> old 127 cap was `ASL / TAZ` overflowing an eight bit `.Z`, not the size fields.
>
> The PULSE TABLE is built - set, sweep, delay and jump, on the same 1/128 tick.
> With it the pulse width reaches `$D402`/`$D403` for the first time, so the PULSE
> waveform is usable at all: it was silent before, which is why neither tool
> offered it. See STRUCTURE.md "Pulse tables". `test/pulse1` and `test/wave1` are
> the tests, both UNHEARD on hardware so far.
>
> InsDesigner writes the M65D chunk now, so a device map no longer needs
> `doc/mkbank.py` - which is what was holding up an alpha. Still cannot save or
> reload a bank. The SID stereo question is answered - they are wired R,R,L,L and
> panning them needs the mixer, which is a later job.
>
> Build: `make` -> `obj/rene.prg`, `make tool` -> InsDesigner. Read
> `STRUCTURE.md` first - it carries the hardware facts that were expensive to
> learn, several of which are counter-intuitive.

# Rene — restructure, correctness pass, and sample pitch

## Context

Rene is a MEGA65 software synthesizer that plays a format-0 Standard MIDI File with an
extra `M65B` chunk appended carrying a patch bank (built by the InsDesigner tool). It
drives a **12-voice SID bank** (4 × SID at `$D400/$D420/$D440/$D460`, three voices each,
MIDI channels 0–11) plus **4 audio-DMA sample channels** (MIDI channels 12–15). Timing
comes from CIA#1 Timer B, retuned on every tempo meta-event.

The code grew by accretion from several earlier programs, currently lives in `_OLD/` as
two divergent forks, has no build system, and carries duplicated dead files. The two forks
each hold one half of a working solution:

| | `_OLD/MIDI` (generic) | `_OLD/AnotherWorld` |
|---|---|---|
| CIA tempo timing | **correct** — converts µs/pulse to CPU cycles | broken — writes µs straight to `$DC04-07` |
| Sample pitch | **broken** — rate hardcoded to `$000E58`, marked `FIXME` | correct, but via Amiga period tables |
| Sample source | chip RAM `$00020000`, 3-byte pointers, direct DMA | attic RAM `$08000000`, streamed in `$1000` chunks by `sully`/`sandy` via audio-DMA IRQs |

**Decisions taken:** the generic MIDI fork becomes the trunk; its CIA timing is the good
one and is kept. Sample pitch is implemented fresh from the MEGA65 rate formula rather
than ported from the Amiga-period path. The `sully`/`sandy` attic-RAM streaming engine
stays parked in `_OLD/` for a later milestone — samples remain chip-RAM-resident and
capped at 64K each for now.

**Scope of this pass: steps 1 and 2 only** — restructure into `src/`, then the correctness
fixes. Step 3 (sample pitch) and step 4 (controllers) are specified below for the next
pass and are not implemented now; step 3 in particular wants your other project's notes to
confirm the rate constant first.

**Outcome of this pass:** a clean `src/` tree that assembles to a byte-identical binary,
with the latent correctness bugs fixed on top of it.

---

## BLOCKER — build command needed

Sources are **ca65** syntax (`.setcpu "4510"`, `.struct`/`.tag`/`.endstruct`, `.feature
leading_dot_in_identifiers`, `.repeat`, `.loword`). Only `64tass` is on PATH
(`/c/TOOLS/64tass`), which will not assemble this. Nothing in the tree records how it was
built — no makefile, no `.cfg`, no script, no batch file.

`rene.s` carries its own `.org $07FF` and hand-rolled BASIC stub with
`.assert * = $080D`, so it is almost certainly assembled as a **single flat translation
unit** (all modules pulled in by `.include`) to a raw binary — not linked from objects.

**Paste your assembler invocation and the path to `cl65`/`ca65` before step 1.** Everything
else in this plan is independent of it.

---

## Step 1 — Restructure into `src/`

`src/`, `obj/` and `doc/` already exist and are empty. Keep the single-translation-unit
`.include` model; keep the person-name module convention.

Move and split:

| New file | From | Contents |
|---|---|---|
| `src/rene.s` | `_OLD/MIDI/rene.s` | BASIC stub, `init`, `main` key loop, SMF/`M65B` chunk parsing, `plyrIRQ`, `reneCalcTimer`/`reneSetTimer` |
| `src/benito.s` | `_OLD/MIDI/benito.s` | synth engine, unchanged in scope |
| `src/bigglesworth.s` | `_OLD/MIDI/bigglesworth.s` | SD-card DOS |
| `src/minime.s` | `_OLD/MIDI/minime.s` | D81 DOS (`DEF_RENE_USEMINI` path) |
| `src/<name>.s` (new) | tail of `_OLD/MIDI/rene.s`, lines ~2058–2384 | `setCoefficient`, the `setXxxVolume` mixer routines, `initAudio`, `initM65IOFast`, `initState`, `initScreen` |
| `src/<name>.s` (new) | `_OLD/MIDI/rene.s:1931-2054` | `displayPString`, `numConvPRTINT` + `numConvT10L/H` tables |

Pick the two new module names in your existing convention — I'll use placeholders and you
rename.

**Delete, do not move:** `_OLD/MIDI/__init.s` and `_OLD/MIDI/initaudio.s`. Both are
byte-identical dead copies of the mixer/`initAudio` code now inlined at the bottom of
`rene.s`; they are `.include`d by nothing. `majere.s` and `senora.s` are standalone test
harnesses (CIA timing tester, sample-player tester) — leave them in `_OLD/`.

Leave `_OLD/` in place untouched as the reference for the parked streaming engine.

## Step 2 — Correctness fixes

These are independent of each other; each is small and locally verifiable.

**2a. `plyrIRQ` must preserve Z.** [`_OLD/MIDI/rene.s:1438`](_OLD/MIDI/rene.s#L1438) pushes
only A/X/Y. But `Z` is used as a live loop index across `JSR` boundaries in `loadPatches`
(`rene.s:804`), `displayPString` (`rene.s:1934`) and `initScreen` (`rene.s:2397,2428`), and
throughout `benitoAcceptPBPage`. Any IRQ landing inside those corrupts the index. The
AnotherWorld fork already does this correctly — use `PHX/PHY/PHZ` … `PLZ/PLY/PLX` as it
does at `_OLD/AnotherWorld/rene.s`. **This is the most likely source of the residual
flakiness.**

**2b. `benitoEvent` dispatch falls through.**
[`_OLD/MIDI/benito.s:497-536`](_OLD/MIDI/benito.s#L497): after `JSR _benitoNoteOn` control
drops into `@tstcntrlr: CMP #$B0` comparing whatever `A` happens to hold. On the wavetable
path `_benitoNoteOn` returns with `A` = a byte read straight from the patch wavetable
(`@wavmask`, `benito.s:1326`), which can legitimately be `$B0` or `$C0` — spuriously
invoking `_benitoCCChange` or `_benitoPrgChange` on note data. Restructure as a proper
dispatch: each handler `RTS`es, no fall-through. Present in both forks.

**2c. Note-off should release, not kill.**
[`_benitoNoteOff`](_OLD/MIDI/benito.s#L1714) writes `$08` to the voice control register —
that sets TEST, hard-stopping the oscillator, so the release phase never runs. Read the
current control register, clear bit 0 (GATE), write back. Keep the voice's waveform bits.

**2d. Note-off must match the sounding key.** `_benitoNoteOff` ignores `valBenBuf0 + 1`
entirely and unconditionally clears `BEN_SCHN_DATA::key`. Compare against the stored key
first and ignore non-matching note-offs. (Real fix is polyphony — out of scope here, see
Later.)

**2e. Note-off and stop must handle DMA channels.** In the MIDI fork `_benitoNoteOff` has
no channel ≥ 12 path at all, so sample voices only ever stop by running off the end of the
sample, and `benitoStop` ([`benito.s:489`](_OLD/MIDI/benito.s#L489)) only resets SIDs. The
AnotherWorld fork's `_benitoNoteOff` has the DAC branch to adapt — but strip its
`sully`/`sandy` chunk-bookkeeping (`valSndChanDPll0`, `valSndIrqBits0`, `$D713`), which
does not apply to direct chip-RAM playback. Here it reduces to clearing `$D720, X`.

## Step 3 — Sample pitch

Replace the hardcoded rate at
[`_OLD/MIDI/benito.s:1376-1462`](_OLD/MIDI/benito.s#L1376) (`; FIXME: This is wrong`,
then `LDA #$58 / STA $D724,X` … i.e. a fixed `$000E58`).

The patch already carries everything needed — `InsDesignerTypes.pas:125-139` writes
`Key` (root MIDI note), `Rate` (native Hz, big-endian word), `Depth`+signed flag,
`LoopStart`, `LoopLen` — and `BEN_SPCH_CORE` mirrors it. Today `key` and `bdpth` are
**never read**.

**Formula.** The MEGA65 audio-DMA rate register (`$D724-$D726`, 24-bit) relates to output
frequency as `rate = freq_Hz × 2²⁴ / 40,500,000`. This is recoverable from your
AnotherWorld constants as a cross-check: `peppitoChanCalcFreq` computes
`(107413 × (895343 / period)) >> 16`, and `107413/65536 ÷ (3546895/895343)` = `0.4137`
against `2²⁴/40.5e6` = `0.4143` — agreeing to the truncation error. **Confirm against your
other project's notes before committing to the constant.**

For a note `n` played from a sample rooted at key `k`:

```
rate24 = srate × (2^((n-k)/12)) × 2²⁴ / 40,500,000
```

**Implementation — reuse `valBenNFL0`/`valBenNFH0`.** `benito.s:184-400` already holds a
107-entry table of note frequencies in milliHz (C-1 … A#7), used by `_benitoCalcSIDFreq`.
That gives the semitone ratio directly with no new table:

```
rate24 = srate × NF[n] / NF[k] × 2²⁴ / 40,500,000
```

Add `_benitoCalcSampleRate` next to `_benitoCalcSIDFreq`, staged through the math unit
(`$D770-$D777` in, `$D768-$D76F` divide out, `$D778-$D77F` multiply out — note both units
fire on the same input write, which existing code already exploits):

1. `NF[n] ÷ NF[k]` → take a 16.16 slice of the 32.32 quotient.
2. multiply by `srate`.
3. multiply by `K = 2²⁴/40.5e6` as a 0.32 fixed-point constant.

Use the **`BIT $D70F / BMI` busy-wait** already in the MIDI fork's macros, not the
AnotherWorld `LDA $D020/STA $D020` delay padding.

Guard rails: clamp `n` and `k` to the table's 0–`VAL_BEN_MAXMIDIN` (106) range — `k` comes
from patch data and is currently unvalidated; saturate `rate24` at `$FFFFFF`.

**Also derive the control byte from the patch** instead of hardcoding `$83`
([`benito.s:1500`](_OLD/MIDI/benito.s#L1500)). `bdpth` holds `Ord(Depth)`
(`msd4bLo/msd4bHi/msd8b/msd16b`) with bit 7 = signed. Known-good values observed:
AnotherWorld uses `$82` for 8-bit signed no-loop and `$C2` looping
(`_OLD/AnotherWorld/sandy.s:1795-1815`); MIDI currently uses `$83`. **The exact `$D720`
bit layout needs checking against the MEGA65 reference manual** — do not infer it from
these two samples alone. Wire `LoopStart`/`LoopLen` to the loop-enable bit at the same
time.

## Step 4 — Controller design (implement next milestone)

Recorded now because it constrains how `_benitoCCChange` is rebuilt in step 2b. Today it
handles exactly one controller — CC#74, channel 0 only, hardcoded to `$D415/$D416`
([`benito.s:1092-1120`](_OLD/MIDI/benito.s#L1092)).

- **Chip-wide SID settings are per-chip, not global.** Filter cutoff/resonance/routing/mode
  and master volume (`$D415-$D418`) exist once per SID. Accept them **only on the first
  voice channel of each chip — MIDI channels 0, 3, 6, 9** — and address
  `chipbase = $D400 + (chan/3) × $20`. The current code writes SID #0's registers no matter
  which channel the CC arrived on.
- **Velocity → sustain.** Note-on velocity sets the SID sustain level
  (`BEN_SIDC_GHOST::sus`, 4 bits) rather than being discarded as it is today.
- **Expression (CC#11) → sustain, downward only.** Per SID voice channel, scales the
  velocity-derived sustain down; raising above the seated value is a no-op, since SID
  sustain is a ceiling and cannot be raised mid-note.
- **Audio-DMA pan uses `$D71C + channel`**, the per-channel opposite-side volume — not the
  mixer coefficients. `sandy.s:2443` (`STA $D71C, Y` beside `STA $D729, X`) is the working
  reference, and [`benito.s:1517`](_OLD/MIDI/benito.s#L1517) has a commented-out stub of
  exactly this. **You are supplying the register details.**
- Also in scope: pitch bend `$E0` (SID frequency offset / DMA rate scale), CC#1 modulation
  → vibrato, CC#7 volume, CC#64 sustain pedal, and the CC#120/121/123 channel-mode
  messages most sequencers emit.

## Verification

1. **Build** — the tree assembles to a byte-comparable `.prg` before any behaviour change.
   After step 1 alone the output should be *identical* to a build of `_OLD/MIDI/rene.s`;
   diff the binaries. That single check validates the whole restructure.
2. **Step 2 in isolation** — run an existing `.mid` + `M65B` file and confirm the timing
   behaviour you already have is unchanged, and that long/held notes now decay through
   release instead of cutting (2c).
3. **Step 3 pitch** — build a patch bank with one sample at a known root key, play a
   chromatic run across two octaves. Each semitone must be a semitone; an octave up must
   read as exactly double rate. Cross-check the computed `$D724-$D726` against
   `srate × 2^((n-k)/12) × 2²⁴/40.5e6` by hand for two or three notes.
4. **Regression against AnotherWorld** — its sample pitch is known good. Feeding an
   equivalent patch through the new formula should land on the same rate values its
   Amiga-period path produces, within truncation error.
5. `majere.s` (CIA timing harness) and `senora.s` (sample-player harness) in `_OLD/` are
   available as isolated test rigs if timing or DMA behaviour needs cornering.

## Milestone — sample streaming, and attic RAM

**Done.** The streaming engine and attic RAM both, on branch `sandy`.

    per sample    65,535 bytes  ->  bounded only by attic
    in total         256 KB     ->  8 MB

Verified on 8-bit 22kHz drum material, and on a 317,176 byte 44.1kHz 16-bit
sample - larger than the whole former staging area - as a one-shot and with
a loop, over both the `.mma` and `.syx` routes, in both programs.

### What was wrong, and what turned out to be wrong about it

Two limits, easy to mistake for one, and only one of them has moved:

- **64KB per sample.** The audio DMA's end address at `$D727/$D728` is
  **16 bits**. **Lifted** - `sandy` runs each channel as a fixed hardware
  loop over an 8K ring and feeds the sample through it, so that register now
  bounds the *ring* and not the sample. But see the record-size cap below,
  which now binds instead.
- **256KB for everything.** Payloads live between `VAL_REN_PBNKSTRT` and
  `VAL_SCO_PBNKEND` in main memory. **Not lifted.** This is what attic was
  for.

### The engine, as built

`src/sandy.s`, extracted from the AnotherWorld fork rather than transliterated
- the hardware protocol came over, the Amiga MOD player it was welded to did
not.

- **A ring per channel**, two `$1000` halves, at `$00010000`-`$00017FFF` in
  bank 1. Not carved out of the patch bank: doing that cost 64KB of bank
  before the payloads had left it, and a 219KB kit that had loaded for weeks
  started answering "bank full".
- **Refills on the main loop**, not in the interrupt. The alarm - `$D714 +
  channel`, an offset back from the buffer end counted in **pages**, which is
  why one pair of values suits all four channels - only sets a flag. The play
  pointer is the source of truth, so a wrong or absent alarm costs cycles and
  never audio.
- **Loops live in the DATA, not the hardware.** The ring is a sliding window
  over a stream that is already logically infinite, so no pointer fix-ups are
  needed for loop position or boundary alignment. This is the biggest
  departure from the fork and it holds up on real material.
- **Short loops fill by doubling** the ring onto itself - 9 jobs for a 16
  byte loop instead of 256, and better as the loop shortens.
- **A sample that fits in the ring is copied once** and replayed from there,
  so a drum kit costs four copies at the top of a song and none after.
- **One half is primed in the interrupt, the other on the main loop**, which
  halves the DMA done with the tick held off.

Measured: DMA moves ~64KB in a quarter of an NTSC frame, so a 4K chunk is
about **260us**. A chunk lasts **186ms** at 22kHz. Roughly three orders of
magnitude of margin.

### Attic RAM - done

`VAL_REN_PBNKSTRT` is `$08000000` and `VAL_SCO_PBNKEND` is `$08800000`.
Payloads live in attic RAM; main memory holds descriptors only; the rings
stay in bank 1. 256K became 8M.

It failed once and was reverted, and how it failed is worth keeping.

Every SID patch went silent while samples carried on. The theory was that a
CPU 32-bit indirect cannot read attic back the way a DMA can - voice patches
are copied out by the CPU, samples are fetched by the DMA, and only the CPU
path broke. It fitted every observation and was **wrong**.

A voice patch keeps **live pointers** into the staging area for its wave and
pulse tables, `wtbl` and `ptbl`, and both were three bytes with the fourth
forced to zero:

    LDA #$00
    STA ptrBenitoB32 + 3

Harmless while every table lived below `$01000000`; fatal the moment one did
not. A table at `$08xxxxxx` was read back from `$00xxxxxx`. The same shape
as `psmp`, missed because `psmp` was the only one looked for.

**The audit that found it was two greps** - every dereference of the payload
pointer checked for its `NOP` prefix, then every 32-bit pointer checked for a
forced-zero top byte - and it should have come before moving 256K of
payloads and listening to what stopped.

Verified on a 317,176 byte 44.1kHz 16-bit sample, 55,032 bytes larger than
the whole former staging area, over both the `.mma` and `.syx` routes.

### The per-sample cap that now binds

A record's size field is **BE16** on disk and on the wire, and `ssiz` is a
word, so **one sample cannot exceed 65,535 bytes** however much attic there
is. A genuinely large sample needs consecutive page-1 records for the same
index to **append** rather than overwrite - the first sets `psmp`, each
advances the cursor, and the length accumulates into a 32-bit field.

Attic lifts the total. The append rule lifts the individual. A massive
sample needs both, and neither is done.

### Things established along the way, worth not rediscovering

- **`$D720` DOES read back what is written to it.** Measured on hardware
  2026-09-04 - see the settled question below. The entry that stood here
  said the opposite, on one reading taken through a machine that was
  corrupting those very registers.
- **The `$C000` ceiling was never told to the linker.** Plain `cl65 -t none`
  caps `MAIN` at `__STACKSTART__` less `__STACKSIZE__` - `$6800`, 26,624
  bytes - and Delia was at 25,860 of it. Neither program has a cc65 runtime,
  so `__STACKSTART__` now says `$C000` and `MAIN` is `$A800`.
- **`lstrt` and `llen` are counted in SAMPLES**, not bytes, and are doubled
  for 16-bit data where the record is read. Nothing did this before, on any
  path, so 16-bit looping patches looped over half their region. `ssiz`
  stays in bytes. Nothing enforces the distinction and InsDesigner does no
  checking.
- **16-bit sample patches are entirely untested.** Every test has been 8-bit
  material, where a sample and a byte are the same thing.

### The screen

`F5` the channel page, `F7` the status page, either key again for neither -
which is the headless mode. Only the drawing stops; the tick keeps running,
because the session clock is built on it.

The channel page carries device, voice, expression and a gate block per
channel, and the four rings with mode, half, fills and underruns. It is rate
limited to 10Hz: sixty four decimal conversions a pass on the loop that also
feeds the rings would have manufactured the underruns it reports.

The gate is built from the voices, because `valBenVChn0` says which channel
owns a voice and nothing says which voices a channel owns - a POLY channel
has several and the note may be on any of them.

### Staging layout - alignment and loop expansion

Two changes that belong together: both decide where a sample sits in the
staging area, and **both are the loaders' job** - `felicity` for the disk
route and `scott` for SysEx - rather than `sandy`'s. `sandy` should be able
to assume it, not arrange it.

**Align each sample to a ring chunk boundary.** `SIZ_SND_CHUNK`, not a
literal `$1000`: the chunk size is one of the Rene knobs, so writing the
number down here would hard-code a configuration into the loaders.

64K is a multiple of 4K, so an aligned chunk-sized read can never cross a
bank boundary - which removes the question of whether an F018 job carries
into the next bank or wraps inside the current one, rather than having to
answer it. Samples over 64KB cross bank boundaries constantly, so it stops
being theoretical. It does not cover the read after a loop rewind, which
starts at `lpsrc` and is unaligned.

**A bank does not have to know the target's chunk size.** Align and expand
to the LARGEST chunk any configuration uses, and every smaller one is
satisfied for free - alignment to 4K is alignment to 1K, and a loop expanded
to fill 4K more than fills 1K. So this stays a property of the file rather
than becoming a compatibility matrix.

**Expand a short loop up to at least a chunk.** Not small SAMPLES - one
under a ring is already resident, copied once, played by the hardware and
optimal as it stands. It is short LOOPS on long samples that cost: a
sustained instrument with a brief sustain loop streams, and every refill
runs the doubling path at about nine jobs. Store the loop repeated until it
reaches a chunk and multiply `llen` to match, and each refill becomes one.
The audio is identical - a loop is a loop however many copies are kept.

`_sandyDouble` stays either way. It is what covers a loop the loader did not
expand - a bank built by an older tool, or one whose loop has data after it -
and it was model-checked byte for byte against the ideal stream for lengths
1 to 599. Expansion makes it rare, not unnecessary.

Straightforward only when the loop runs to the end of the sample, the Amiga
convention. A loop with data after it would have to be inserted rather than
appended.

The cost of both is padding, which is nothing once payloads are in attic.

### Still to do

1. ~~Attic.~~ **Done**, above.
2. ~~The append rule and a 32-bit length, for samples over 64KB.~~ **Done** -
   `ssiz` is a dword, consecutive page 1 records add up, and `mkbank.py` and
   InsDesigner both split.
3. Alignment and loop expansion, above.
4. **Block the disk loader's writes into attic.** `felicity` reads a byte
   from the card and writes it through a 32-bit indirect, one at a time, and
   attic is slower than main memory. 317KB of that is the longest load this
   has ever done. Buffering and DMAing the block - the way `sandy` already
   moves 4K at a time - is the fix if it proves slow enough to matter.
5. `sandyShow` is now dead code - the routine survives, nothing calls it.
   Remove it or make it a proper panel.

### Settled: `$D720` reads back

**Measured 2026-09-04.** `rene.prg` loaded with `etherload -r -4`, then read
over the COM4 monitor at a cold boot with no note ever played. Native IO
base is `$0FFD3000`, so `$D720` is `m 0ffd3720`:

    :0FFD3710:03800000000000000000FFFF2B2B2B2B
    :0FFD3720:0C000003583400F0FF2B00C003B3C33D
    :0FFD3730:0C0020013D480000402B842F015EC638
    :0FFD3740:0C004001AE230000602B7948019A865A
    :0FFD3750:0C006001AE230000802B3D68016CF33B

`$D711` is `$80`, and `$D71C`-`$D71F` are all `$2B`, so `_benitoInitDACs`
had run. All four control registers read **`$0C`** where it wrote `$08`.

So bit 3 is there. Bit 2 is also set and we never wrote it, which is the
grain of truth the old claim was built on - the readback is not *only* the
control byte, but it is not fiction either.

The addresses and play pointers in those dumps are **stale from the last
warm boot**, not evidence of anything: three reads 600ms apart were
byte-identical, so nothing was running.

**EN and LOOP measured too, later the same day, while a song played:**

    :0FFD3740:C6004001AE230000602C0A4701AA7292
    :0FFD3750:C6006001AE230000800C717C01AAC9E1

`$C6` is `$80` EN + `$40` LOOP + the bit 2 below + `$02` 8BIT. So every
field of the register reads back - enable, loop, bit depth, and the `$08`
STOP seen at boot. The fork's meter branching on bits 6 and 7 was doing
exactly what it appeared to.

The channel was genuinely running rather than holding a stale value: the
play pointer at `$D74A` read `$014C88`, `$014B05`, `$014B3C` across three
reads, moving and wrapping inside its `$014000`-`$016000` region.

The control byte alternated `$06`, `$C6`, `$06` across those same reads.
With LOOP set a sample would run until something stopped it, so that is
almost certainly per-note gating with the reads landing between hits -
**inference, not measurement**. Three samples 500ms apart cannot separate
that from anything else, and guessing past the evidence is what produced
the original wrong claim.

**The one real oddity is bit 2.** `$04` reads set in every sample taken -
after init, stopped, and playing - and is never written by us. It is not
in `VAL_BEN_ADCTL_BITS` (`$03`), and the author reports it is unused in the
hardware documentation. Recorded as observed, not explained.

The history that produced the wrong claim, kept because it explains the
comments still being cleaned up:

`0b89ed1` removed the F5 MODE column's read of `$D720` bit 7, on the
grounds that "the register does not read back what is written -
`_benitoInitDACs` writes `$08` and it reads 4". That reasoning does not
stand up. The two readings are from different moments: the `4 0 0 4` came
from the CTL column *after* notes had played, so after `sandyStart` and
`sandyStop` had both written the register, and **while the register-offset
bug was still live** and scattering control bytes into `$D722`-`$D726`. One
anomaly, taken through a machine that was corrupting those very registers,
was generalised into a property of the core.

The evidence the other way is much stronger. The fork's own meter,
[_OLD/AnotherWorld/rene.s:2659-2675](_OLD/AnotherWorld/rene.s#L2659-L2675),
reads `$D720,Y` at a correct `ch*16` offset and branches on bit 6 then bit 7
to choose between `!`, `.`, `'` and `-`. That cannot have been useful unless
EN and LOOP read back, and the author reports it was.

What follows from the measurement:

- The false comments in [sandy.s:1878](src/sandy.s#L1878) and the one
  `0b89ed1` left in `delia.s` are **fixed** - they asserted a hardware
  property that is not true and would have cost somebody an hour.
- [sandy.s:567](src/sandy.s#L567)'s read-modify-write is **correct as
  written**. It masks with `VAL_BEN_ADCTL_BITS` (`$03`), so the bit 2 that
  reads set is discarded anyway, and preserving the bit depth works.
- The F5 MODE column is **left on `flgSndWhole0`**, but that is now a free
  choice rather than a forced one. `0b89ed1` removed the hardware read on a
  premise that is false, so bit 7 is available again whenever the column
  wants it. `flgSndWhole0` answers a slightly different question - "is a
  whole resident sample in this ring" rather than "is the DMA enabled right
  now" - so which is wanted depends on what the panel is for, not on
  whether the hardware cooperates.
- **CTL could return to `sandyShow`** for the same reason. RAT keeps the
  column on its own merits, not because CTL was useless.

The question is closed. Nothing here is still waiting on hardware.

### Open question: the STOP flag

Related, and the author has already tried it: setting `VAL_BEN_ADCTL_STOP`
and then changing the address before clearing it again does **not** appear
to stall the channel. The suspicion is that it is only consulted when the
next sample is fetched, which would make it useless as a fence.

Not urgent - testing came back clear and nothing currently needs it. Worth
retrying only if the torn rate write ever ticks audibly, and even then STOP
is the wrong tool: halting a channel to write `$D724-$D726` puts a gap in
the audio, which is worse than a torn low byte. The cheap fix there is to
skip the write when the rate has not changed.

Retest it after the readback question is settled, because a
read-modify-write on a register that does not read back would explain the
result without the core being at fault at all.
6. ~~Exercise a 16-bit patch, looping and not.~~ **Done** - one-shot and
   looping, both at 44.1kHz, loop offset and length landing where asked.
   That was the last path the samples-versus-bytes doubling had never run on.
7. ~~`doc/STRUCTURE.md`, `doc/DEVICEMAP.md` and `doc/DELIA.md`.~~ **Done** -
   the ring and the alarm, the memory map, the units, and the
   record-splitting rule with the two silent failures it removed.

## Milestone — the DAC channels are deaf to almost everything

The sample channels play the right sample at the right pitch and stop when
told. Nearly every expressive control does nothing to them, and the reason is
the same one in every case, so it is worth stating once:

**`$D724-$D726` — the DAC playback rate — is written in exactly ONE place,
`_benitoNoteOn`, and never touched again for the life of the note.** Anything
that wants to bend, vibrato or glide a sample has nowhere to put the answer.

Established by reading the code, not by guessing. **The DAC column is now
history** - every row of it except portamento has since been closed, and the
rows are left standing because they are what justified the work:

| control | SID | DAC | why |
|---|---|---|---|
| note-on velocity | seats the sustain | **nothing** | `_benitoSetDACLvl` reads `valBenVol0` and `valBenPan0` only |
| expression, CC 11 | pulls the sustain down | **nothing** | `valBenExpr0` is read once, in the SID note-on path |
| volume CC 7, pan CC 10 | — | works | the two things `_benitoSetDACLvl` does read |
| pitch bend | works | **nothing** | `_benitoPBUpdate` computes an offset nothing applies to the rate |
| modulation, CC 1 | LFO to pitch | **nothing** | same: no live rate |
| portamento | absent | absent | nothing anywhere; not a DAC-specific gap |

Closed since: velocity and expression in `b91b19f`, bend in `ac4ae75`,
modulation in `3a6553e`. Portamento is the row that is still true.

### What runs on what clock

Settled, and provisional - to be revisited on beta feedback rather than on
argument.

| | clock | why |
|---|---|---|
| wave and pulse tables | tempo, 128th | timbre is part of the rhythm. Already so, already documented |
| **portamento** | **tempo, tracker style** | a glide per row is a real musical idiom, and the author wants it consistent with the tables for now |
| pitch bend | **fixed time, ~200Hz** | a performance control off a wheel; stepping is audible |
| vibrato, CC 1 | **fixed time, ~200Hz** | STRUCTURE.md already forbids tempo locking it |

The vibrato row is not a new decision - "The LFO must not be tempo locked"
has been in `STRUCTURE.md` since the wave table went in, and
`benitoSetLFORate` rebuilds the phase increment from microseconds per pulse
so the RATE holds at 5.5Hz whatever the tempo.

That last part was true of Rene and **not** of Delia, which is the fault
found and fixed below: the compensation was being computed for the
millisecond tick and applied at the 128th note. So the rate did not hold at
5.5Hz there, it sat near 0.37 and moved with the tempo anyway.

What that compensation cannot fix is **resolution**, and that is the part
worth writing down because it is easy to miss:

    125bpm   128th = 66 Hz   ->  12 steps per vibrato cycle
     60bpm   128th = 32 Hz   ->   6 steps per cycle

Six steps a cycle is not vibrato, it is a stepped warble, and it gets worse
the slower the piece. Tempo locking the rate was the trap the document
already caught; tempo locking the resolution is the same trap wearing a hat.
Pitch bend is harsher still - 32Hz is 30ms a step, so a fast wheel move
becomes a staircase.

**Portamento being tempo locked makes it the cheapest of the three.** There
is no time to work out at all: CC 5 stops being a duration and becomes a step
size, applied once per table tick, and the glide simply takes as long as it
takes at the current tempo. That is what a tracker does and it needs no
accumulator, no fixed clock and no division.

### What that implies about the shape of the work

Velocity and expression are the cheap half. They are level, `_benitoSetDACLvl`
already computes a level from two inputs, and it becomes four. The only real
decision is how velocity and expression combine with CC 7 - multiplicative is
the conventional answer and the sin/cos pan maths is already there to borrow
from.

Pitch bend, modulation and portamento are the other half, and they are all one
problem wearing three hats: **a DAC channel needs its rate recomputed while it
sounds.** `_benitoCalcSmpRate` already does the arithmetic from a note number,
and it is three math-unit passes - too much to run per tick on four channels
without measuring first. The likely shape is a per-channel current-rate value
updated when something moves it, rather than recomputed from scratch.

**No new clock is needed in either program.** `benitoPulse` is where SID
modulation already runs and both programs already call it:

    Rene    PPQN tick      96 Hz at 48 PPQN ... 1920 Hz at 960 PPQN
    Delia   128th note     66 Hz at 125bpm  ...   32 Hz at 60bpm

Rene's worst case is about seventeen steps per vibrato cycle, which is
ample, and it is the clock SID vibrato has always used. An earlier draft of
this section called for a microsecond accumulator in Rene; that was wrong and
backwards - **Delia** has the coarse clock, not Rene.

Which is worth stating plainly: **SID vibrato in Delia already runs at
32-66Hz.** If that resolution is too coarse it is a fault that exists today,
affecting the SID, and it wants fixing for both engines together rather than
routing the DAC around it. Put DAC modulation where SID modulation is and the
two stay consistent by construction.

Accuracy of the update instant does not matter. `benitoSetLFORate` already
compensates the phase increment for tempo, so the RATE is right whatever the
tick; jitter in when a step lands is inaudible. Dropping steps would matter,
mistiming them does not. A third clock off CIA2 buys nothing and is one more
thing to keep in step when the tempo moves.

**Do not recompute the rate from scratch.** `_benitoCalcSmpRate` is three
math-unit passes, and 200Hz across four channels is 800 of them a second. Keep
the base rate per channel from note-on and apply bend as a single multiply -
one pass - so the note-number arithmetic only runs when a note does.

Where the update runs wants deciding deliberately, not by default. The
millisecond tick is what the AppleMIDI session clock is built from, and
`sandy` has already been moved out of it once for exactly this reason.

### Portamento, both engines

Not a DAC gap - there is no portamento anywhere, for SID either. Worth taking
together, because both need the same thing: a target pitch, a current pitch,
and a step to walk one to the other. SID has the easier end, since it already
rewrites its frequency registers continuously for vibrato and the wave table.

**Tempo locked, tracker style**, per the table above. So CC 5 is read as a
STEP SIZE rather than a time, and the glide lasts however long that takes at
the current tempo - which is the tracker behaviour and is deliberate. CC 65
is the on/off switch. Neither is handled today.

Both of those readings are provisional. The whole clock table is to be
revisited once there is beta feedback to revisit it with, and none of it is
hard to change: it is which counter a step hangs off.

### What Rene is actually for

Rene began as a game-music player. Its ancestor is the AnotherWorld branch,
where the Amiga game's simple non-standard MOD routines were extracted and
converted to MIDI, and the intent has always been a MEGA65 SMF player that
other applications embed.

That sets its requirements, and they are not Delia's:

- **PPQN will be low.** 24 or 48, to keep CPU down. At 24 PPQN and 120bpm
  `benitoPulse` runs at 48Hz - coarser than the 96Hz quoted elsewhere here.
- **Sample rates will be low.** 11kHz is the expectation.
- **Cheap beats smooth.** Grit is where game music goes anyway. Do not add
  per-tick work to Rene to make something prettier.

So the LFO decoupling below leaves Rene exactly as it is, deliberately, and
that is not a compromise - it is the requirement.

**And it reframes what `sandy` was for.** Large samples are the visible half.
The other half is the **chip memory footprint**: streaming from attic means a
game embedding this engine does not surrender 256K of main memory to its
music. That is what makes the engine viable in an application rather than as
a program in its own right.

The obvious follow-up from that would be to shrink the rings, since a chunk
lasts **372ms** at 11kHz 8-bit against the 46ms it buys at 44.1kHz 16-bit -
eight times more headroom than anyone needs, holding 32K of bank 1.

**Already measured, and the answer is no.** `$400` halves were tried and work,
but above about 11kHz the extra DMA jobs cost more time than the memory is
worth. **`$1000` is the sweet spot** and stays the default.

The reason is the same one that made the loop-doubling fix worthwhile: with
these transfers **the cost is the job count, not the bytes**. The DMA
streamlines sequential fetches, so a larger job is disproportionately cheaper
than several small ones, and halving the chunk does not halve the work - it
roughly doubles the setups.

Making `SIZ_SND_CHUNK` a build constant is still worth doing for an embedding
application that knows it will never exceed 11kHz and wants the 24K back. It
is a knob, not a default.

### Rene should be configurable

If applications are to embed it, they need to trim what they do not use.
There are five build switches today - `DEF_RENE_USEMINI`, `DEF_RENE_IRQDBG`,
`DEF_DELIA_USEDHCP`, `DEF_NIG_FLIPSVC`, `DEF_SND_USEALARM` - and they exist
because somebody needed each one, not as a policy.

Worth turning into one: a game embedding this wants to pay for what it plays
and nothing else.

Candidates, from what the code actually separates cleanly:

| knob | why an embedder wants it |
|---|---|
| `SIZ_SND_CHUNK` | 4K is the sweet spot up to ~11kHz, but a player that never exceeds that can take the 24K back |
| sample support at all | a game with no sample patches should not carry `sandy` or the rings |
| the display | Rene draws every pass; an embedded player wants none of it and the CPU back |
| the disk loader | a game that links its bank in does not need `bigglesworth`/`minime` |
| number of DAC channels | four rings is 32K; two is 16K |
| number of SID chips | not every machine or every score wants four |

The display one is the least obvious and possibly the largest: it is
unconditional work on a path that runs constantly, where an embedded player
wants the frame back for the game.

None of this is urgent and none of it is hard - it is `.if` around things
that are already separate modules. The value is that it makes "use the engine
in an application" a supported thing rather than a fork.

### Decouple the LFO from the pulse - Delia's vibrato is chunky

**Done.** The fix is as described below. What it turned up on the way is
worth keeping, because "chunky" was diagnosed by ear and the ear was
reporting a symptom of something larger.

Delia's vibrato was not merely coarse, it was **about sixty six times too
slow**. `benitoSetLFORate` sizes the phase increment from `valRenMSPP`, the
period `reneSetTimer` was just handed - and Delia hands it
`VAL_DEL_TICKUS`, a millisecond, because its CIA runs a millisecond tick.
But `benitoPulse` runs off a countdown *inside* that tick, at the 128th
note. An increment sized for a 1kHz step, taken at 66Hz. 5.5Hz of vibrato
came out as a 0.37Hz drift that also changed speed with the tempo.

Rene never had the fault, because there the pulse **is** the timer and the
two numbers agree. Which is exactly why the fix is to let each program
clock it from what it actually has.

Vibrato in Delia stepped at the 128th note, which is 66Hz at 125bpm and 32Hz
at 60. Six to twelve steps per vibrato cycle is a warble rather than
vibrato, and it is audible today on the SID - this is not a DAC problem and
not a new one.

**The code is already arranged for the fix.** `benitoPulse` calls
`_benitoStepLFO` and then `_benitoApplyVib`, and its own comment says
"Vibrato runs every pulse, not on the wave table's 64th note". The LFO was
never entangled with the tables; it simply inherits whatever rate
`benitoPulse` happens to be called at.

So: **take the LFO out of `benitoPulse` and let each program call it from a
clock that suits it.**

    Rene    from plyrIRQ, beside benitoPulse      unchanged, 96-1920 Hz
    Delia   from the millisecond tick, divided    250 Hz

Delia gets **simpler**, not more complex. `benitoSetLFORate` exists to
compensate the phase increment for a clock that moves with tempo. On a fixed
millisecond tick there is nothing to compensate and the increment is a
constant:

    inc = 5.5 * 65536 / 250 = 1442

set once at init and never revisited. A tempo dependency removed rather than
added.

Rate is a constant so it can be tried at 1ms if 4ms still sounds chunky -
four times the cost of something currently near free. Gate the apply loop on
"is any channel actually modulating", because the common case is none and
then it is a handful of compares.

*As built:* `benitoModulate` is the entry point, `VAL_DEL_MODHZ` is the
rate and `benitoSetLFOStep` sets the constant increment - **after**
`_deliaStartIRQ` calls `reneSetTimer`, which ends by calling
`benitoSetLFORate` and would otherwise have the last word. `flgBenMod` is
the gate, recomputed by `_benitoModCheck` only where a depth is written.

One trap in it: the divider must be reached on **every** tick. Put after
`JSR benitoPulse` it sits inside the branch that only runs when the 128th
note fires, so it would count pulses rather than milliseconds - 16Hz, still
tempo dependent, which is the whole fault being removed. `@mod0` is the
label the pulse countdown skips to.

**This makes Delia's vibrato smoother than Rene's** at low PPQN rather than
merely equal, which inverts today's situation. That is the right way round:
Delia is the product and Rene is the tool that demonstrates the engine, so
Rene wants to be adequate and Delia wants to be good. Rene's clock genuinely
has to follow the file it is playing; Delia's does not.

### A live DAC rate: the design

Read out of what is already there, so most of it is reuse.

`_benitoCalcSmpRate` is three math-unit passes:

    R0    = srate * K                 depends only on the PATCH
    ratio = NF[note] / NF[key]        depends on the note
    rate  = R0 * ratio

Pass 1 never changes while a note sounds, so **store the note-on rate per
voice** and a live update becomes a scaling of it rather than a recompute.

The SID bend path already carries the other half. `valBenFrL0`/`valBenFrH0`
is a table of the amount **above 1.0** for each 256th of a semitone - which
is dimensionless, so it applies to a sample rate exactly as it applies to a
SID frequency register. `valBenPBOf0` is already a signed offset in 256ths,
high byte whole semitones and low byte the fraction, and
`_benitoPBUpdate` already maintains it per channel.

That leaves the ratio for a whole number of semitones - and **no new table
is needed for it**, which is the one thing this section had wrong.
`valBenNFL0`/`valBenNFH0` is already a 32-bit milliHz frequency for every
one of the 128 notes, and a ratio of two of them is dimensionless. So the
whole semitones come out of the table the SID already uses, taken against
**the note the sample was started on** rather than against a root key that
may since have moved:

    rate = rate0 * NF[base + whole] / NF[base] * (1 + Fr[frac])

which is `_benitoCalcBFrq`'s own formula. One divide and two multiplies,
no new table, no bend range limit, and nothing that can divide by zero.

New state, per DAC voice: the note-on rate (24 bits used) and the note it
was computed for, `$FF` meaning idle. Everything else exists.

**Done, and modelled before building.** Worst case over every sample rate,
base note and offset in range is 1.13 cents, at 8kHz bent two octaves down
where the rate register is down to 840; a normal bend is under a tenth of a
cent. The residue is the 24-bit rate LSB, not the arithmetic.

The model also caught the bug that mattered: `__BEN_LDNOTEFREQ` takes its
note in `.A` and indexes with `.X`, so it eats the voice - and the voice is
what the `$D724 + ch*16` offset is built from. Every bent note would have
written its rate to whichever channel the note number pointed at.

**Vibrato is done too**, and it is three instructions of its own plus a
scaling, because a swing is an offset in the same 256ths and simply adds to
the bend. Full wheel is 128 of them, half a semitone, the same 50 cents the
SID gets - modelled at exactly 50.00 against the SID's 49.22, which is the
same by ear. The depth is kept as `depth * 260` and the apply shifts
fifteen, because `127 * 520` does not fit in sixteen bits; 260 is
`(d << 8) + (d << 2)`, so the controller handler still does no multiply.

One thing to watch on hardware rather than reason about: at 250Hz across
four voices this writes `$D724-$D726` a thousand times a second, and the
audio DMA is reading them the whole time. A torn 24-bit write puts a new
low byte under old high bytes for a few cycles. Vibrato moves the low byte
far more often than the high ones, so the exposure is small, but if a
sample channel ever ticks under vibrato this is the first thing to suspect.

The same routine serves all three effects. Bend moves `valBenPBOf0`,
vibrato adds the LFO's swing to it, and portamento walks a current pitch
toward a target - all of them end as an offset in 256ths of a semitone
handed to one place.

### Order

1. ~~Velocity and expression into `_benitoSetDACLvl`.~~ **Done** - level is
   volume, velocity and expression multiplied, then split by pan. Verified
   in every combination, up and down.
2. ~~A live per-channel rate for the DAC, and pitch bend onto it.~~ **Done**
   - `_benitoDACRate`, fed by `_benitoDACKeep` at note on. A note started
   with the wheel already off centre now arrives bent, which is what the SID
   has always done. Awaiting hardware.
3. ~~Modulation onto the same rate.~~ **Done** - `_benitoDACSwing` adds to
   the same offset, so a bend and a vibrato compose without either knowing
   about the other. Awaiting hardware.
4. Portamento, SID and DAC together. It arrives as the same offset in the
   same units, so on the DAC side it is a third source feeding
   `_benitoDACRate` and nothing else. CC 5 is read as a step size, CC 65 is
   the switch, and it is tempo locked in tracker style - the author's
   decision, provisional pending beta feedback.

Drums follow none of the three, on either device. The `PERKEY` test was
already in both controller handlers and covers both devices, so nothing had
to be added for it: bending a channel where the note picks the patch would
bend the choice of drum rather than a pitch.


## Roadmap

Direction set by the author, recorded so it is not lost:

- **A "device control" chunk.** A third chunk alongside `MThd`/`MTrk`/`M65B`
  describing how SIDs, their voices, and the DAC channels map onto MIDI channels.
  That is what makes polyphony configurable - all of a SID's voices answering
  channel 0, or spread across 0-2, as the file asks. Needs device modes defined
  first.
- **OPL2 support.** The MEGA65's FM chip, as a third patch type beside voice and
  sample. The blocker is authoring the patch data - an FM patch is a much larger
  and more structured thing than an ADSR plus a wave table.

Two notes from the code that bear on those:

- `benitoAcceptPBPage` already dispatches on the descriptor's **type** byte (`$10`
  voice, `$20` sample), and every patch carries a **page** number, so an FM type at
  `$30` spread over several pages fits the existing bank format without changing it.
- The step 4 rule "chip-wide SID settings belong to channels 0, 3, 6 and 9" is only
  true while the mapping is fixed. If it is going to become configurable, that
  wants writing as a lookup from the start rather than `chan / 3`, or it will need
  rewriting when the device chunk lands.

## Later (explicitly out of scope here)

### Delia — headless mode, F7

Turn the status display off. Only the DRAWING goes: the millisecond tick has to
keep running whatever happens, because the AppleMIDI session clock is derived
from it and a peer notices drift long before an ear would. So it is
`_deliaRefresh` that gets gated, not the IRQ.

Most rows already guard on change - `valDelShown`, `valDelSess` and the rest -
so the saving is mostly `_deliaEthRegs`, which reads the controller
unconditionally every pass.

### Delia — a live channel page, F5

Channel patch, trigger and expression levels, on a second page.

The point of it is that it answers the same question as InsDesigner's
`BlockedBy` diagnostic from the opposite end: the editor says what the map
*should* do, and this would say what it is actually doing with real data
arriving. Between them a map that behaves unexpectedly stops being a mystery.

### MIDI clock cost, noted rather than actioned

24 clocks a quarter note is 48 a second at 120bpm, each likely its own
datagram - about 57 bytes on the wire once Ethernet, IP, UDP and the RTP header
are counted, so under 3KB/s. Trivial as bandwidth; the cost is 48 extra trips
through `nigelPoll`.

Delia's own per-clock work is an `INC`, a compare and a branch, with the
arithmetic running once a quarter note, so the synth side is nearly free. How
often the clock arrives is the DAW's decision and dropping any of it would
defeat the purpose, so there is nothing to do here - it is written down so the
next person who notices the packet rate knows it was noticed.

- **Polyphony.** MIDI channels map 1:1 onto SID voices, so the synth is monophonic per
  channel and a note-off cuts whatever is sounding. A voice-allocation pool is the single
  largest musical improvement available, and step 2d is a stopgap until it exists.
- **Attic-RAM sample streaming.** Promoted out of this list - see the milestone
  above. It is not an option and never was: the audio DMA cannot reach attic RAM,
  so streaming is the only way to have more sample space at all.
- ~~**IRQ headroom.**~~ Withdrawn - this was 1MHz-era thinking. At ~40.5MHz a
  960 PPQN tick (1920 Hz at 120bpm) still leaves **~21,000 CPU cycles per IRQ**, and
  960 PPQN is confirmed working on hardware. The display work in `plyrIRQ` is not a
  problem at any sane PPQN.
- ~~**Tempo precision at high PPQN.**~~ DONE. There were *two* compounding
  truncations - `tempo / PPQN` in `reneCalcTimer`, and the microseconds-to-CIA-ticks
  multiply in `reneSetTimer` - and both now round instead. The error grew with PPQN,
  the opposite of what one expects, because the dropped remainder is a larger share
  of a smaller us-per-pulse:

      PPQN (120bpm)   truncated   rounded    drift over 3 min
               48      -0.014%    +0.006%    0.02s -> 0.01s
              480      -0.122%    +0.074%    0.22s -> 0.13s
              960      -0.317%    +0.074%    0.57s -> 0.13s

  Applying that also exposed a genuine bug beside it: `reneSetTimer` kept only the
  *fractional* part of its divide, which works on NTSC but left **PAL ~66x too
  fast**. A 16.16 slice fixes PAL and leaves NTSC unchanged. Note the CIA wants
  `1000000 / clock`, not `clock / 1000000` - see "The CIA is not clocked at the SID
  rate" in STRUCTURE.md before touching it. `valBenPP32`/`valBenPP64` still truncate, but they set wavetable step rate
  rather than tempo, so that was left alone.
- Wavetable/pulse-table stepping is tied to `valBenPP128` (1/128th note), so patch
  modulation speed follows tempo. **That is deliberate and settled** - tracker-style
  patch stepping is part of the rhythm, and STRUCTURE.md "The LFO must not be tempo
  locked" says so explicitly. It is independent of PPQN either way, and
  `valBenPP128` has a floor of 1 because zero is a countdown reload that stops the
  tables dead. It was 1/64 - 33 Hz at 125bpm, BELOW a C64 raster player's 50 - and
  is now 66 Hz, which is the point: this should beat its heritage, not trail it.
