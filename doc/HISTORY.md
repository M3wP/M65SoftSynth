# History

What was built, in the order it was built, and what it cost to learn.

This is the record `PLAN.md` used to carry. It was moved out because a plan
that also holds a changelog stops being readable as either - by the end it was
1,084 lines, of which the large majority described work already finished.

**This file is not the reference.** `STRUCTURE.md` describes the engine as it
is now, `DEVICEMAP.md` the channel map, `CLOCKS.md` the SID clock, and
`FORTESTERS.md` what a tester can drive. What is kept here is the part those
cannot carry: what went wrong, what turned out to be wrong *about* what went
wrong, and which decisions were measured rather than argued.

---

## Where it started - two divergent forks

René grew by accretion from several earlier programs and existed as two forks
in `_OLD/`, each holding one half of a working solution:

| | `_OLD/MIDI` | `_OLD/AnotherWorld` |
|---|---|---|
| CIA tempo timing | **correct** - converts µs/pulse to CPU cycles | broken - wrote µs straight to `$DC04-07` |
| Sample pitch | **broken** - rate hardcoded to `$000E58`, marked `FIXME` | correct, but via Amiga period tables |
| Sample source | chip RAM, direct DMA | attic RAM, streamed in `$1000` chunks by `sully`/`sandy` |

The generic MIDI fork became the trunk for its timing. Sample pitch was
implemented fresh from the MEGA65 rate formula rather than ported from the
Amiga-period path. The streaming engine stayed parked until the `sandy` branch
picked it up much later.

There was no build system at all, and nothing in the tree recorded how it had
ever been assembled - `rene.s` carried its own `.org $07FF` and a hand-rolled
BASIC stub, which is what identified it as a single flat translation unit.

## The restructure, and the check that validated it

`_OLD/MIDI/rene.s` was split into `src/` on the person-name module convention,
keeping the single-translation-unit `.include` model.

The whole restructure was validated by **one** check: the output assembled
byte-identical to a baseline build of the original before any behaviour
changed. That is worth remembering as a technique - it makes a large,
frightening move verifiable in a single diff.

## The correctness pass - five latent bugs

All five were present in the trunk and had been shipping.

- **`plyrIRQ` did not preserve `.Z`.** It pushed only A/X/Y, while `.Z` was a
  live loop index across `JSR` boundaries in `loadPatches`, `displayPString`,
  `initScreen` and throughout `benitoAcceptPBPage`. Any IRQ landing inside
  those corrupted the index. This was the most likely source of the residual
  flakiness that had been tolerated for a long time. The AnotherWorld fork had
  always done it correctly.
- **`benitoEvent` dispatch fell through.** After `JSR _benitoNoteOn`, control
  dropped into the `CMP #$B0` test comparing whatever `.A` happened to hold -
  and on the wave table path `.A` was a byte read straight from patch data,
  which can legitimately be `$B0` or `$C0`. Note data was spuriously invoking
  the controller and program-change handlers.
- **Note-off killed instead of releasing.** It wrote `$08` to the control
  register, setting TEST and hard-stopping the oscillator, so the release phase
  never ran at all.
- **Note-off ignored which key was sounding**, unconditionally clearing the
  voice's key. The real fix was polyphony, which came later.
- **Note-off had no DAC path**, so sample voices only ever stopped by running
  off the end of the sample.

## Sample pitch

The patch record already carried root key, native rate, depth and loop points;
`key` and `bdpth` had simply never been read. The rate formula is

    rate24 = srate * NF[n] / NF[k] * 2^24 / 40,500,000

which reuses the existing milliHz note table, so the semitone ratio needed no
new table of its own. Verified on hardware across two octaves, with an octave
up landing on exactly double rate.

## Controllers

Built out over several passes: velocity to sustain, expression, the sustain
pedal, the channel mode messages, pitch bend with RPN 0 bend range, mod wheel
vibrato, the per-chip filter, then much later the envelope controllers.

Two findings from that work are worth keeping.

**Chip-wide settings are per-chip, not global.** Filter cutoff, resonance,
routing, mode and master volume exist once per SID. The original code wrote
chip 0's registers no matter which channel the CC arrived on. The device map
made the chip lookup possible, and `_benitoFBase` now answers it from the
voice the *map* names rather than whichever voice a POLY channel happens to be
using - so filter and volume can never disagree about which chip they mean.

**A tester-facing document that drifts from the code is worse than none.**
`FORTESTERS.md` listed CC 7 as channel volume with no caveat while the code
handled it only in the DAC branch, so it did nothing whatever on a SID
channel. It reached a tester as a bug rather than as a known gap. See
"Controllers that do something" there - CC 10 had the caveat, CC 7 did not,
and that asymmetry was the whole fault.

## The timing bug that hid behind a passing test

The tick that processed events did not count down toward the next one, so
every event **group** cost an extra tick.

One group a beat is under a percent and invisible - which is exactly why it
survived a tempo test against a DAW over 17 bars. A 14-bit filter sweep sends
a group every three ticks, and `demo1`'s solo ran **36% slow**.

The lesson is about the test, not the bug: a timing check that only exercises
sparse events cannot see a per-group cost.

## Tempo precision at high PPQN

Two compounding truncations - `tempo / PPQN` in `reneCalcTimer`, and the
microseconds-to-CIA-ticks multiply in `reneSetTimer`. Both now round.

The error **grew** with PPQN, which is the opposite of what one expects, because
the dropped remainder is a larger share of a smaller µs-per-pulse:

| PPQN (120bpm) | truncated | rounded | drift over 3 min |
|---|---|---|---|
| 48 | -0.014% | +0.006% | 0.02s -> 0.01s |
| 480 | -0.122% | +0.074% | 0.22s -> 0.13s |
| 960 | -0.317% | +0.074% | 0.57s -> 0.13s |

Applying that exposed a genuine bug beside it: `reneSetTimer` kept only the
*fractional* part of its divide, which works on NTSC but left **PAL about 66x
too fast**. A 16.16 slice fixes PAL and leaves NTSC unchanged. The CIA wants
`1000000 / clock`, not `clock / 1000000` - see "The CIA is not clocked at the
SID rate" in `STRUCTURE.md` before touching it.

## A dead branch that came out right anyway

`_benitoInitSIDs` had a `DEZ`/`BMI` that should have fired the per-chip filter
and volume writes every third voice, and could never be taken because the `LDZ`
below it reseated the count on every pass.

It produced correct output regardless - the third voice of each chip is the one
whose base + 7 lands on `$D415` - at the cost of eight stray writes into voice
frequency and pulse width at init. `BMI` is now `BPL`. Worth remembering as a
case where the right answer was arriving for the wrong reason.

## IRQ headroom - a withdrawn worry

Recorded because the reasoning was wrong in an instructive way. The concern was
1MHz-era thinking. At ~40.5MHz a 960 PPQN tick (1920Hz at 120bpm) still leaves
about **21,000 CPU cycles per IRQ**, and 960 PPQN is confirmed working on
hardware. The display work in `plyrIRQ` is not a problem at any sane PPQN.

## Attic RAM and streaming

The audio DMA cannot reach attic RAM - the channel address registers are
24-bit - so streaming was never an option, it was the only way to have more
sample space at all. Both the per-sample cap and the total were lifted: `ssiz`
became a dword, consecutive page-1 records append, and both `mkbank.py` and
InsDesigner split at 32K.

**The chunk size was measured, not chosen.** `$400` halves were tried and work,
but above about 11kHz the extra DMA jobs cost more time than the memory is
worth. `$1000` is the sweet spot and stays the default.

The reason is the same one that made the loop-doubling fix worthwhile: with
these transfers **the cost is the job count, not the bytes**. The DMA
streamlines sequential fetches, so a larger job is disproportionately cheaper
than several small ones - halving the chunk does not halve the work, it roughly
doubles the setups.

## The `$D720` readback saga

The most expensive wrong fact in the project's history, and worth keeping in
full because of how ordinary the mistake was.

A commit removed the F5 MODE column's read of `$D720` bit 7 on the grounds that
"the register does not read back what is written - `_benitoInitDACs` writes
`$08` and it reads 4". That reasoning did not survive contact with the
hardware.

The two readings came from different moments. The `4 0 0 4` was read *after*
notes had played, so after `sandyStart` and `sandyStop` had both written the
register - and **while a register-offset bug was still live** and scattering
control bytes into `$D722`-`$D726`. One anomaly, taken through a machine that
was corrupting those very registers, was generalised into a property of the
core, and from there into a commit message and two source comments.

Meanwhile the AnotherWorld fork's own meter had been reading `$D720,Y` at a
correct `ch*16` offset and branching on bits 6 and 7 for months, and telling
the truth.

Settled on hardware 2026-09-04, over the COM4 monitor:

- Cold boot, no note ever played: all four control registers read **`$0C`**
  where `_benitoInitDACs` wrote `$08`.
- While a song played: channels 2 and 3 read **`$C6`** - `$80` EN + `$40` LOOP
  + `$04` + `$02` 8BIT - with the play pointer advancing and wrapping, so the
  channel was genuinely running rather than holding a stale value.

So every field reads back: enable, loop, bit depth and STOP. The one real
oddity is **bit 2**, which reads set in every sample taken - after init,
stopped and playing - is never written, is not in `VAL_BEN_ADCTL_BITS`, and is
unused in the hardware documentation. Recorded as observed, not explained.

Two consequences: `sandy.s`'s disable read-modify-write is correct as written,
and the F5 MODE column's use of `flgSndWhole0` is now a free design choice
rather than something forced by hardware.

## The DAC channels were deaf, and then they were not

For a long time the sample channels followed almost nothing - no bend, no
vibrato. Both landed together, because both reduce to the same thing: a pitch
offset in 256ths of a semitone, applied before the rate is rebuilt.

`_benitoCalcSmpRate` works from the patch record, and by the time a bend
arrives the record may have moved. So the answer is kept rather than the
question: `_benitoDACKeep` remembers, at note on, the rate the note started on
and the note it started on.

Modelled before it was built - worst error **1.134 cents** across every sample
rate, base note and offset in range, with typical bends under 0.1 cents. The
residue is the 24-bit rate LSB, not the arithmetic.

**One bug from that work is worth keeping**, because review caught it and
hardware would not have, at least not quickly: `__BEN_LDNOTEFREQ` does
`ASL / TAX`, so it clobbers `.X` - which was the voice index for the whole
routine and built both the stored-rate index and the `$D724 + ch*16` offset.
Every bent note would have written its rate to whichever channel the *note
number* pointed at.

## Delia's vibrato was 66x too slow

`benitoSetLFORate` sizes the phase increment from the period `reneSetTimer` was
handed. René's pulse and René's timer are the same thing, so it was always
correct there. Delia hands it a millisecond but steps `benitoPulse` on a
countdown *inside* that tick, at the 128th note - an increment sized for a 1kHz
step, taken at 66Hz. 5.5Hz of vibrato came out near 0.37 and moved with tempo
regardless.

So the LFO no longer steps in `benitoPulse` at all. `benitoModulate` does, and
each program calls it from the clock it has.

What the compensation could never have fixed is **resolution**:

    125bpm   128th = 66 Hz   ->  12 steps per vibrato cycle
     60bpm   128th = 32 Hz   ->   6 steps per cycle

Six steps a cycle is a stepped warble, and it gets worse the slower the piece.
Tempo-locking the *rate* was a trap `STRUCTURE.md` had already caught;
tempo-locking the *resolution* is the same trap wearing a hat.

## The DAC channels are wired L, L, R, R

`valBenDSid0` records which side each audio DMA channel is wired to, and
measured on all four voices it is `L, L, R, R`. A wrong entry sends that
channel's left gain right and its right gain left, on that channel and no
other.

It survived on a symmetry worth noticing: a *correct* wiring table makes a
panned channel land in the same place regardless of wiring - which is the
property the design wanted - but centre pan makes an *incorrect* table
inaudible too, because the two gains are then within a step of each other. All
four channels power up at centre, so only something that actually pans shows
it.

**It was briefly changed to `L, R, L, R`, and how is the part worth keeping.**
The argument offered for the change was that the old table "mirrored the pan
on channels 1 and 2". That is not an observation. The two candidate tables
*differ in exactly entries 1 and 2*, so the sentence is true whichever of them
is wrong - it is a diff, written in the grammar of a measurement, and it read
convincingly enough to be acted on. The commit then attributed it to hardware,
which was an inference about where the information came from and was false.

The measurement that settled it panned **all four** voices: 1 and 2 arrived on
the wrong side, 0 and 3 on the right one. `test/pan1.mma` could never have
shown this - it drives MIDI channels 12 and 13, which are voices 0 and 1, and
the tables under discussion differ on 1 and 2. `tools/mkpancheck.py` walks all
four and exists for this reason.

The same result proves `$D729 + channel * 16` is genuinely **side dependent**
rather than a fixed bus. A fixed bus would make the correct table all zeroes,
and channel 3 would have been mirrored too. It was not.

**Heard on 2026-09-08**, on `tools/mkpancheck.py`'s fixture and against the
corrected table: four sets of beeps, every one left then right. So all four
entries are right, and each one reported on itself rather than on an average.
The sweep was *"perfectly smooth - no lurching, no gap, not even a noticeable
plateau"*, which confirms the other claim in that routine - the pan is
**constant power** through `valBenSinT0`, about 3dB down at centre, not the
linear 6dB crossfade its header described for far too long.

The four SIDs are wired `R, R, L, L`, which was established separately and was
already correct in the documentation.

## Sample drums wobble

One guard inside `@modwhl` read "drums do not wobble" and blocked CC 1 on any
PERKEY channel. That is a fair rule for a SID or an FM kit - those are
synthesised percussion and a vibrato on them is a mistake nobody asked for. It
is the wrong rule for a **sample** kit, which is where the tracker idiom lives
and where a wobble on a held hit is one of its oldest gestures.

The guard now bypasses on `VAL_BEN_DEV_DAC` and nothing else changed, because
nothing else needed to. Every piece was already built for it:

- `_benitoDACKeep` stores `valBenDBas0` and `valBenDRat0` on **every** note on,
  kit or not - an idle voice is still the only thing that reads `$FF` there.
- `_benitoDACRate` applies a **ratio**, `NF[base + s] / NF[base]`, rather than
  rebuilding a pitch. Equal temperament makes that ratio the same wherever in
  the table it is taken, so a drum key at 36 swings by exactly the cents a
  melodic note would - riding on the PERKEY note's own ratio of 1.0, which is
  simply what gets scaled.
- the walk in `benitoModulate` gates on `flgBenMod` and the channel's own depth,
  and never looked at PKEY at all.

So the whole change is a compare and a branch. The reason it sat unbuilt is that
the guard stated a rule about *drums* when what it had was a rule about two of
the three devices that can play them.

**Heard on 2026-09-08**, after two rounds lost to the fixture rather than the
code. `test/wobble1.mma` gives three held notes: a melodic sample channel as a
positive control, the same patch at the same pitch with PERKEY set, and a
PERKEY SID channel as the negative one. Two wobbles and one steady.

The second round is the one worth keeping. The PERKEY part played its note and
would not wobble, which reads exactly like the guard still blocking - and the
cause was that the fixture pointed channel 9 at DAC voice 1, which channel 13
already held in the default map. `_benitoBindVoices` lets the last claimant
win, so `valBenDChn0[1]` came out 13 and `_benitoDACRate` read channel 13's mod
depth, which is zero. The note still sounded because note on travels the other
way, channel to voice, through `valBenChVce0`; only the **reverse** binding was
stolen, and that is what every per-tick walk uses. A voice that plays and
ignores its own channel's controllers is, by ear, a controller that does not
work. `devmap_chunk` now warns at build time when two channels claim one device
and voice, and it found a second instance in `mkbalance` immediately.

## Expression and channel volume on the OPL

CC 11 and CC 7 did nothing on an FM channel. Both were designed in `OPL.md` and
left unbuilt, and the design was right: total level is a log-domain attenuator,
so attenuations **add**, and a product in amplitude is a sum in decibels - which
is exactly what MIDI means by velocity x expression x volume. The arithmetic the
spec asks for is the cheapest arithmetic available.

    att = velT[vel >> 2] + velT[expr >> 2] + velT[vol >> 2]

One table read three times, in `_herbieChanAtt`, and all three reach a single
`_herbieAtten` call - so the `CNT` rule, that only what is *heard* gets scaled,
is applied once by construction rather than three times by discipline.

**The one thing the design had not seen was the default.** `valBenVol0` held 64,
the Amiga nominal full volume, and that number was correct for as long as the
DAC was the only thing reading it - it is a register habit, not a MIDI value.
Fed to the table it is 11 TL steps, so every FM note would have come up **8.25dB
down before anyone asked for it**, and the fault would have presented as "the OPL
is quiet" rather than as anything to do with CC 7.

`VAL_BEN_CHVOLDEF` is 100 now, which is what General MIDI says CC 7 holds when
nobody has sent one. The array holds what MIDI means, and the DAC's register
convention stops being everybody's default. **The DAC is about 4dB louder for
it** - the pan arithmetic tops out at 99 rather than 63, still inside the `$7F`
the hardware stops liking, but any level balance measured before this is stale.

FM expression is also **bidirectional on a sounding note**, which the SID's
cannot be: a SID sustain is a ceiling the envelope can only fall to, so
`_benitoVExpr` carries an explicit refusal. `_herbieVApply` rebuilds every
register from the patch shadow each time, so a fader pulled down and pushed back
up is heard both ways.

## Things established along the way

- **The `$C000` ceiling was never told to the linker.** Plain `cl65 -t none`
  caps `MAIN` at `__STACKSTART__` less `__STACKSIZE__` - `$6800`, 26,624 bytes -
  and Delia was at 25,860 of it. Neither program has a cc65 runtime, so
  `__STACKSTART__` was set to `$C000`, making `MAIN` `$A800`.
  **Superseded 2026-09-08:** `src/m65.cfg` owns the configuration now and the
  ceiling is the I/O page at `$D000`, so `MAIN` is `$0801` to `$CFFF` - 51,199
  bytes. `$C000` was never the limit, only the value the `-D` happened to
  carry. `bigglesworth`'s sector buffer moved off `$C000` in the same change.
- **`lstrt` and `llen` are counted in SAMPLES**, not bytes, and are doubled for
  16-bit data where the record is read. Nothing did this before, on any path,
  so 16-bit looping patches looped over half their region.
- **Ring modulation and hard sync needed no synth code at all** - a wave table
  byte goes straight to the SID control register, so `$15` is a ringing
  triangle and `$23` a synced sawtooth. What was missing was only a way to
  drive the modulator voice: two channels on adjacent voices of one chip, with
  the modulator on `$E0`, the inaudible command.
- **The wave table Delay is counted in PULSES**, one per 128th note. `$01`-`$0F`
  holds that many; `$00` is a no-op rather than a terminator. Tables reach 255
  entries - the old 127 cap was `ASL / TAZ` overflowing an eight-bit `.Z`, not
  the size fields. InsDesigner labelled this field "64ths" until 2026-09-04.
- **The PULSE waveform was silent** before the pulse table existed, because the
  width never reached `$D402`/`$D403`. That is why neither tool offered it.
- **The MEGA65's filters are not the chip's** and are widely disliked, which is
  why `sync2`'s resonance is a flag rather than pinned at maximum.

## MIDI clock cost, noted rather than actioned

24 clocks a quarter note is 48 a second at 120bpm, each likely its own
datagram - about 57 bytes on the wire once Ethernet, IP, UDP and the RTP header
are counted, so under 3KB/s. Trivial as bandwidth; the cost is 48 extra trips
through `nigelPoll`.

Delia's own per-clock work is an `INC`, a compare and a branch, with the
arithmetic running once a quarter note, so the synth side is nearly free. How
often the clock arrives is the DAW's decision and dropping any of it would
defeat the purpose. Written down so the next person who notices the packet rate
knows it was noticed.

## The STOP flag

Setting `VAL_BEN_ADCTL_STOP` and then changing the address before clearing it
does **not** appear to stall the channel. The suspicion is that it is only
consulted when the next sample is fetched, which would make it useless as a
fence.

Nothing currently needs it. Worth retrying only if the torn rate write ever
ticks audibly - and even then STOP is the wrong tool, since halting a channel
to rewrite `$D724`-`$D726` puts a gap in the audio, which is worse than a torn
low byte. The cheap fix there is to skip the write when the rate has not
changed.
