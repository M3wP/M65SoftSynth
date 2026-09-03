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

## Milestone — attic-RAM sample streaming

Sample space is the hard ceiling on this synth, and there are **two** limits
behind it that are easy to mistake for one:

- **64KB per sample.** The audio DMA's end address at `$D727/$D728` is
  **16 bits**, compared against the low half of the play pointer at
  `$D72A/$D72B`, so a channel's start and end must share one 64K bank. `ssiz`
  in `BEN_SPCH_REF` is a `.word` for the same reason.
- **256KB for everything.** Patch payloads land in main RAM between
  `VAL_REN_PBNKSTRT` (`$00020000`) and `VAL_SCO_PBNKEND` (`$00060000`) - and
  `$00060000` is the top of the machine's 384KB, so there is nothing above it
  to take.

`test/demo1.mma` spends 49,982 bytes on three drum samples; one kick is 27,600.
A usable kit does not fit and a multisampled instrument is not close.

The 8MB of attic RAM at `$08000000` is the answer, but **the audio DMA cannot
reach it** - the channel address registers are 24 bit. So the data has to be
copied, in `$1000` chunks, into a double buffer the DMA can see, refilling each
half while the other plays. That engine exists and works in the AnotherWorld
fork (`_OLD/AnotherWorld/sandy.s`), written for a 4-channel MOD player and
entangled with `sully.s`, so this is an extraction rather than a copy.

**Streaming replaces direct playback rather than sitting beside it.** One path,
not two.

Three things follow that are worth writing down before the work starts:

- **The size cap moves rather than lifting.** Once every sample streams, the DMA
  only ever points at a chunk buffer, so the 16-bit end register stops bounding
  the sample and starts bounding the buffer. The sample's real extent then needs
  somewhere 32-bit wide to live, which is what the new page is for.
- **A new page 2 on the `$20` record** carries a `flags` byte, a `.dword` attic
  base and a `.dword` true length, superseding `psmp` and `ssiz`. Page 0 and
  page 1 do not move, so every existing `.mma` and `.syx` still loads - and note
  **page 1 is already the audio payload**, handled at `@valsdat` in
  `benitoAcceptPBPage`, which is why the new one is 2.
- **A sample over 64KB arrives as consecutive page-1 records**, because the
  record frame's size field is BE16 on disk and on the wire alike. Today a
  second page-1 record for an index overwrites the first; it has to **append**.
  That change is what actually lifts the cap.

### The IRQ cost, which is the real risk

The fork does the 4KB refill **inside** the interrupt. Delia must not: the
millisecond tick is what the AppleMIDI session clock is built from, and
`deliaIRQ` is deliberately short.

So the interrupt only reads `$D713`, acks, and sets a per-channel "needs refill"
flag - a dozen instructions - and `sandyPoll` does the copy on the main loop
beside `nigelPoll` and `scottPoll`. The deadline is generous: worst case is
16-bit at 32kHz, 64KB/s, so a `$1000` chunk lasts **64ms**, and the main loop
turns over far faster than that even mid-transaction.

What that leaves, stated rather than hidden: the ADMA interrupt shares the CPU
line with the CIA, so the CIA's own interrupt stays *latched* while ADMA is
serviced. A tick is therefore **delayed, not lost** - the count does not drift,
only the timestamp jitters, and drift is what a peer notices. That is the thing
to measure at the far end rather than assume.

**Underruns are the number that matters** and must be counted and shown, not
inferred from how it sounds.

### Order, and where it happens

Rene first, then Delia. Rene has ~21,000 cycles of IRQ headroom and no session
clock to keep, so the streamer can be brought up somewhere a stall is audible
without being destabilising. `rene.s` already carries the hook comment for it:
*"Something more useful belongs here once the DACs are on ring buffers and their
own IRQs"*.

Buffers go at `$00050000`-`$00057FFF`, all inside one 64K bank because of the
16-bit end register, and `VAL_SCO_PBNKEND` drops to `$00050000`. The bank loses
64K and does not care - with payloads gone to attic it holds descriptors only.

It touches the bank format, both loaders, benito's note-on, both IRQ paths and
both tools, so it lives on branch **`sandy`** until it plays.

The per-channel buffer detail - control register, which half is playing, play
pointer against end, refills, underruns - is the whole debugging surface for the
port, and folds into the F5 channel page below rather than needing its own.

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
