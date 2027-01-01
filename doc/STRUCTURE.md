# René and Delia - source structure

Two programs, one engine.

**René** plays a MIDI file off the SD card. **Delia** is the same synth with the
song taken out and a network put in: a PC opens an AppleMIDI session over the LAN
and plays it live. Everything from `benito.s` down is shared, and neither program
owns it.

This document covers the engine and the player. The network - Ethernet, DHCP, the
AppleMIDI session, the device over SysEx, and Bonjour - is
[DELIA.md](DELIA.md), and is not repeated here.

## Building

    make            # -> obj/rene.prg and obj/delia.prg
    make rene
    make delia
    make clean

Toolchain is **cc65** at `C:/cc65/bin` (`ca65` + `cl65`). `rene.s` and `delia.s`
each carry their own `.org $07FF` and hand-rolled BASIC stub, so each assembles as a
single flat translation unit and links with `-t none` to a raw `.prg`. Every other
module is pulled in by `.include`, which is why the Makefile lists them all as
prerequisites of the one object file. `ca65` runs with `src` as the working
directory so the includes resolve.

Both programs run from `$0801` upward in one block, so nothing may `MAP` a bank
into the middle of it - which is why the ethernet buffers are DMAed to and from
`$FFDE800` rather than mapped, and why they live above the screen at `$EA00` and
`$F200` rather than inside the PRG.

## Modules

**Shared** - included by both programs:

| File | Role |
|---|---|
| `austin.s` | Prologue: zero page equates, addresses, the 32-bit math macros |
| `benito.s` | The engine core: patch bank, MIDI event handling, the channel map, pitch and the modulation tick. Device code lives in `robbie.s`, `amy.s` and `herbie.s` |
| `robbie.s` | The SID device: twelve voices across four chips, the filters, and the wave and pulse tables |
| `amy.s` | The audio DMA device: four sample voices, their rates, levels and envelopes |
| `felicity.s` | Patch bank and device map loading, the file name prompt, the CIA timer |
| `basil.s` | Screen output - `displayPString`, `numConvPRTINT` |
| `quincy.s` | Clock calibration at boot - see [CLOCKS.md](CLOCKS.md) |
| `herbie.s` | The OPL2 device - nine melodic voices, thirty-two patches, rhythm mode's five drums, the chip globals, and the interpolated bend. `DEF_SYN_OPLTEST` adds rene's O / P / W / , / . keys, which measured the chip's sample rate. See [OPL.md](OPL.md) |
| `munch.s` | MEGA65 machine setup and audio mixer - `initM65IOFast`, `initState`, `initScreen`, `setCoefficient`, `initAudio` |
| `bigglesworth.s` | SD card DOS replacement (default) |
| `minime.s` | D81 DOS replacement, selected by `DEF_RENE_USEMINI 1` |

**René only:**

| File | Role |
|---|---|
| `rene.s` | BASIC stub, `init`, `main` key loop, SMF parsing, `plyrIRQ`, tempo |

**Delia only** - all documented in [DELIA.md](DELIA.md):

| File | Role |
|---|---|
| `delia.s` | BASIC stub, `init`, `main` loop, the millisecond tick, the MIDI queue |
| `nigel.s` | Ethernet, ARP, IPv4, ICMP, UDP |
| `mustafa.s` | DHCP |
| `foxxy.s` | The AppleMIDI session and RTP-MIDI |
| `frau.s` | Bonjour, so it can be found by name rather than by address |
| `scott.s` | The device - map and patch bank - over MIDI system exclusive |

The names are in one convention, and most of them are throwaways from it -
but **the three device modules are not, and are not to be renamed.** Each is
named for the hardware it stands in for:

| module | for |
|---|---|
| `amy.s` | **Amy**, an early Amiga codename. The sample path is Amiga heritage throughout - `VAL_BEN_CHVOLDEF` was 64 because that is the Amiga's nominal full volume, `valBenDPan0` documents Amiga style L, R, R, L hard panning as the thing the opposite-side volume was always used to fake, and `VAL_BEN_DEFSKEY` is 60 to suit the material |
| `robbie.s` | **Rob Hubbard**, or **Bob Yannes** who designed the chip - the SID module is the one carrying the wave and pulse tables, which is the tracker end of this engine |
| `herbie.s` | **Herbie Hancock**, for the Yamaha FM chip |

`dacIntrf`, `sidIntrf`, `udp`, `sdCard` and the rest of that family are
exactly what these are not. The character is deliberate and it is worth more
than the two seconds a functional name would save a stranger.

`austin.s` and `felicity.s` came out of `rene.s` so that both programs could use
them, and `basil.s` and `munch.s` came out of its tail during the earlier
restructure. Both moves were verified as pure relocations - the second by a
byte-identical `.prg`, the first by identical size and all 646 debug symbols
present before and after.

`_OLD/MIDI/__init.s` and `_OLD/MIDI/initaudio.s` are dead duplicates of the
`munch.s` code and are `.include`d by nothing. They were deliberately not carried
into `src/`.

## Tools

`tools/` holds the Python beside the InsDesigner. Everything there is
dependency-free and runs on any Python 3.

| | |
|---|---|
| `patchfile.py` | **Every** source edit goes through this. It enforces the line ending rules and refuses a pattern that does not match exactly once |
| `mkbank.py` | Builds `M65B`/`M65D` chunks, and `sysex` turns them into a `.syx` or a `.mid` that loads its own instruments |
| `mkmidi.py` | Test MIDI files without going near a DAW |
| `mmadump.py` | Prints the event stream of a `.mma` |
| `deliasend.py` | Finds Delia on the network and sends it a device, straight over UDP with no MIDI stack |
| `patchcheck.py`, `bendcheck.py` | Model the engine's arithmetic against `benito.s` itself |
| `mkoplkit.py` | Builds an OPL test bank: the five rhythm-mode drum patches, authored here because no imported collection has any, plus melodic patches picked one per FM ratio so a test bank is not six of the same thing |
| `sbiimport.py` | Reads AdLib SBI instruments into M65B OPL records. De-interleaves the operator bytes, translates the percussion numbering, and refuses extended fields that do not look like extended fields. `--report` describes a collection without writing anything |
| `oplcheck.py` | The same for the OPL: reads the F-number table out of `herbie.s`, models `_herbieFreq`, and walks every note against every bend offset. `--rate` regenerates the table for a newly measured sample rate |
| `devscan.py` | Every place the engine branches on which device a channel drives, classified. Built for the build flag work: a chain that reaches a device **by elimination** is one whose fall-through device cannot be flagged out without editing the site, and `--strict` fails unless each of those carries a `;DEVSCAN:` note saying what a flag must do there |
| `scottcheck.py` | 25 checks on the SysEx protocol, including a transcription of `scott.s` run against the real streams |
| `fraucheck.py` | Reads the `.byte` table out of `frau.s` and walks it as a DNS message |

The last two exist because neither table can be checked any other way without a
MEGA65 and a packet capture, and both are the kind of thing where a single wrong
offset still assembles and still sends.

## What René is for, and why it is not Delia

René began as a game-music player. Its ancestor is the AnotherWorld branch,
where the Amiga game's simple non-standard MOD routines were extracted and
converted to MIDI, and the intent has always been **a MEGA65 SMF player that
other applications embed**.

That sets its requirements, and they are not Delia's:

- **PPQN will be low.** 24 or 48, to keep CPU down. At 24 PPQN and 120bpm
  `benitoPulse` runs at 48Hz - coarser than the 96Hz quoted elsewhere here.
- **Sample rates will be low.** 11kHz is the expectation.
- **Cheap beats smooth.** Grit is where game music goes anyway. Do not add
  per-tick work to René to make something prettier.

This is why the LFO decoupling left René exactly as it was while Delia moved to
a fixed 250Hz modulation clock. That is not a compromise in René, it is the
requirement.

**It also reframes what `sandy` is for.** Large samples are the visible half.
The other half is the **chip memory footprint**: streaming from attic means a
game embedding this engine does not surrender 256K of main memory to its music.
That is what makes the engine viable inside an application rather than only as
a program in its own right.

The obvious follow-up would be to shrink the rings, and **that is now the
default**. `SIZ_SND_CHUNK` is `$400`, so a ring is 2K and all four hold `$2000`
of bank 1 rather than `$8000` - **24K of chip RAM handed back**.

That is the point of it, and not a side effect of the timing work that found
it. The paragraph above argues that streaming from attic is what makes this
engine embeddable in a game rather than only a program in its own right; 32K of
bank 1 held permanently for ring buffers was the part of that argument still
unpaid, and too much to ask of a commercial title. The timing work happened to
establish that the memory was never buying anything.

This paragraph used to say the opposite, under the heading *"already measured,
and the answer is no"*: that `$1000` was the sweet spot because *"the cost is
the job count, not the bytes - the DMA streamlines sequential fetches, so
halving the chunk does not halve the work, it roughly doubles the setups."*

**`quincyDMABench` refutes every clause of that**, on the machine, 2026-09-07:

| | CIA counts | |
|---|---|---|
| ATTIC 256 SEQ | 114 | |
| ATTIC 1024 SEQ | 435 | |
| ATTIC 2048 SEQ | 862 | |
| ATTIC 4096 SEQ | 1713 | |
| ATTIC 4096 COLD | 1713 | every rep 64K further on |
| CHIP 4096 SEQ | 214 | same job out of bank 1 |
| FILL 4096 | 110 | no source fetch at all |

**0.417 counts a byte, with an intercept of seven.** The cost is the bytes, not
the job count. SEQ and COLD are the same number, so nothing is streamlined about
a sequential fetch at this size - and the poll serves one channel a pass anyway,
so consecutive jobs land in four different samples and no job has a run in front
of it. Halving the chunk halves the work near enough exactly, because the setup
it doubles is seven counts against four hundred.

The three rows agree with each other, which is what says they are real: FILL is
1.03 clocks a byte, CHIP is 2.05 - one read and one write - and ATTIC is 17.1, so
an **attic read is about 16 clocks a byte against chip's one**, and attic is 8x
chip end to end.

**Why it matters more than a constant.** An F018 job takes the bus and stops the
CPU while it runs, so a refill holds the tick off for its whole duration whatever
the I flag says. The `SEI` in `sandyPoll` is for the shared state, not for the
transfer. Size is the only lever, and the total is fixed regardless: at 44.1kHz
one streaming channel is `44100 * 0.417` = 18,390 counts a second, 1.84% of the
machine, four channels 7.4%, whatever the chunk is. Shrinking it does not reduce
the work, it chops it into pieces small enough to fit between ticks.

Measured end to end on `children`, worst interrupts-off window against a 4726
count tick:

| chunk | `valBenTPolW` | `valBenTGap` - period | margin |
|---|---|---|---|
| `$1000` | 1771 | 1762 | 1033 |
| `$400` | **477** | **478** | **2358** |

Those middle two columns are the point. The interrupts-off window **is** the tick
delay - measured to within one count at `$400`, and within nine at `$1000`. That
is causation rather than correlation, and it is the same identity at both sizes.

`$400` is the knee. A chunk is 15% of the tick budget where `$1000` was 58%; the
setup waste is 1.6%; the alarm fires 172 times a second across four channels at
44.1kHz, about 0.13% of the CPU. Halving again halves something already small and
doubles both of those.

It also caps the **resident** load, which was the worse number and nobody had
noticed. `_sandyLoadWhole` is one unsplittable DMA of up to a whole ring: at
`$1000` that was 3420 counts, over the red threshold on its own, on the first
strike of any 8K sample. It is 860 now.

Two hard constraints on any value put here. `_sandyArm` writes `$D714` as a
**page count**, so it must be a whole number of pages; and `VAL_BEN_CHKMSK1`
masks with its high byte, so it must be a power of two of at least `$100`.

## Architecture

René plays a **format-0 Standard MIDI File** with an extra `M65B` chunk appended
carrying a patch bank built by the InsDesigner tool (`_OLD/MIDI/tools`). Delia takes
the same bank, either off the card or over the wire, and plays whatever arrives from
the network instead of a song.

MIDI channels map onto hardware **1:1, with no voice allocation**:

| MIDI channel | Hardware |
|---|---|
| 0, 1, 2 | SID 0 at `$D400`, voices 1-3 |
| 3, 4, 5 | SID 1 at `$D420` |
| 6, 7, 8 | SID 2 at `$D440` |
| 9, 10, 11 | SID 3 at `$D460` |
| 12 - 15 | Audio DMA sample channels `$D720/$D730/$D740/$D750` |

One voice per channel means the synth is monophonic per channel. Chip-wide SID
settings (filter, master volume, `$D415-$D418`) exist once per SID and so belong to
channels 0, 3, 6 and 9 - the first voice of each chip.

Samples are **streamed from attic RAM** by `sandy.s`. See "Sample streaming" below
for how, and why the audio DMA never sees a sample address at all.

    $08000000 - $087FFFFF   sample payloads, 8M
    $00010000 - $00011FFF   four streaming rings, bank 1
    $00020000 - $0005FFFF   patch descriptors

## Channel state

`BEN_SCHN_DATA::gate` holds a **shadow of the SID voice control register**. SID
registers are write only, so note off cannot read the control register back to
clear GATE - it takes the current waveform from this shadow instead. Anything that
writes offset 4 of a SID voice must keep the shadow in step: `_benitoNoteOn`
(`@updatesid`), `benitoPulse` (wavetable step) and `_benitoInitSIDs`.

## Sample streaming

The audio DMA's address registers are 24 bit and attic RAM starts at `$08000000`,
so the hardware cannot see the sample data. `sandy.s` copies it down into somewhere
the DMA can see, continuously.

Each channel owns a **ring** of two `$400` chunks in bank 1. The channel is set to
loop over the whole ring for ever and never stops of its own accord; the sample is
fed through it underneath the player, one half refilled while the other plays. That
is why the 16 bit end address at `$D727/$D728` stopped being a limit on the sample -
it now describes the ring, which is 2K, and the sample can be as long as attic
allows.

All four rings sit inside **one 64K bank** deliberately: a channel's start and end
must share one, because the end register is 16 bit and start is 24.

**The alarm says when.** `$D714 + channel` interrupts when the player crosses a half
boundary. The value is an offset back from the END of the buffer counted in
**pages**, which is why one pair of values (`$00` and `$10`) suits all four channels
wherever their rings sit - being relative is the whole trick. There is only one
alarm per channel, so it alternates between the two boundaries.

The interrupt acknowledges `$D713`, notes which half the player moved into, re-arms,
and sets a flag. **`sandyPoll` does the copy on the main loop and reads no hardware
at all** - a 4K DMA has no business under Delia's millisecond tick, which is what
the AppleMIDI session clock is built from.

An underrun is the flag still being set when the next alarm arrives: a whole half
went by unrefilled and the player read bytes nobody wrote. Known as a fact rather
than inferred from a threshold.

### Loops live in the data

The ring is a sliding window over a stream that is already logically infinite -
attack, loop, loop, loop. `_sandyFill` rewinds the SOURCE when it runs out and keeps
copying, so no pointer is ever moved to handle a loop and loop position and boundary
alignment stop mattering.

A short loop is filled by **doubling the ring onto itself** rather than copying the
loop repeatedly: 16, 32, 64 and on to a chunk. Seven DMA jobs for a sixteen byte
loop instead of 64, and it improves as the loop shortens. Only valid when the half
begins on a loop boundary, because only then is everything in it whole iterations -
**a loop length that does not divide the chunk never qualifies again after the
first half**, and neither does a sample with a lead-in before its loop point.

### The end of a one-shot

When the data runs out the rest of the half is padded with silence and a **drain**
is armed: the half the player is in now, so the channel stops when it comes back
round to it, by which time the tail and the silence have both been through. Armed
once, not on every subsequent fill - re-arming it each time compares an old drain
against a new half, never matches, and leaves the channel circling the ring playing
silence for ever.

Cost is the padding in the final partial chunk only: 704 bytes on a 200,000 byte
sample.

## Sample playback rate

The audio DMA advances its sample pointer by `rate / 2^24` every 40.5MHz clock, so

    rate = freq * 2^24 / 40500000

`_benitoCalcSmpRate` in `benito.s` computes this per note-on. A sample plays at its
own `srate` when the note equals the patch's root `key`, and scales by the ratio of
the two note frequencies otherwise:

    rate = srate * K * NF[note] / NF[key]

`NF[]` is the existing `valBenNFL0`/`valBenNFH0` milliHz note table already used by
`_benitoCalcSIDFreq`, so no new table was needed. `K = 2^24/40500000` is held as the
0.32 constant `VAL_BEN_M65RATEK = round(2^56/40500000) = 1779199853`.

Unlike the SID note table this is **independent of PAL/NTSC** - the audio DMA is
clocked from the fixed 40.5MHz system clock, not the CPU/CIA rate.

Three math-unit passes, using the fact that writing the operands starts a multiply
and a divide at once (`__BEN_MATH_*` macros):

1. `srate * K` -> read the 16.16 window `$D77A-$D77D`
2. `NF[note] / NF[key]` -> read the 16.16 window `$D76A-$D76D` of the 32.32 quotient
3. product of the two -> `rate * 2^32`, read bytes 4-6 at `$D77C-$D77E`

The result is rounded rather than truncated (`$D77B` bit 7), which halves the worst
case pitch error - a rate LSB is worth the most cents when the rate is small.

`tools/patchcheck.py` models this byte for byte and checks it
against the ideal. Measured error: **within 0.05 cents at unison**, worst
**1.05 cents** over root keys 36-84 at +/-2 octaves, and no saturation at any
sensible rate. The residual is the 24-bit rate register's own resolution, not the
fixed-point pipeline.

### Root key

`InsDesigner` defaults a sample patch's `Key` to 0 and offers no default in the UI,
so existing banks may carry an unset root. `_benitoCalcSmpRate` reads 0 as "not set"
and substitutes `VAL_BEN_DEFSKEY` (60, middle C) - C -1 at 8.176Hz is not a credible
root, and taking it literally would upshift every note by five octaves. Out of range
keys get the same treatment.

### Sample format and looping

The audio DMA control byte at `$D720 + channel * $10`:

| bit | name | meaning |
|---|---|---|
| 7 | CH0EN | channel enable |
| 6 | CH0LOOP | loop from end back to start |
| 5 | CH0SGN | **set means UNsigned** sample data |
| 4 | CH0SINE | test tone, ignores sample data |
| 3 | CH0STP | stop flag |
| 1-0 | CH0SBITS | `10` = 8 bit, `11` = 16 bit |

`_benitoCalcSmpCtrl` builds this from the patch's `bdpth` byte, which InsDesigner
writes as bit 7 = signed plus the `TSampleDepth` ordinal in the low bits. The 8 and
16 bit ordinals (2 and 3) line up with CH0SBITS exactly, so the low two bits pass
straight through. Note that CH0SGN and the patch flag have **opposite senses** - a
signed patch leaves the bit clear.

`msd4bLo` and `msd4bHi` are **not supported**. A patch carrying one is rejected and
the note is dropped with the channel left untouched, rather than played as noise.
InsDesigner still offers both in `ComboBox5` (`FrameInsDesignerSample.pas:150`) and
should be changed to stop producing them.

Looping is driven by the patch's `LoopLen`: non-zero means loop.

**A sample smaller than the ring** is copied into it once and the hardware plays it
directly, which is the arrangement this document used to describe for every sample:

    play  = ring base                 (note begins at the top)
    start = ring base + LoopStart     (where it returns to at the end)
    end   = start + LoopLen

and a one-shot as `play = start = ring base`, `end = ring base + ssiz`. Copied once
per patch, not once per note - a drum kit costs four copies at the top of a song and
nothing after.

**A larger sample streams**, and then start and end bracket the whole ring rather
than anything about the sample. The loop is handled in the DATA, by where the refill
goes back to, and the hardware never learns where it is. See below.

Note off writes the control register without its enable bit, an immediate stop.

**`LoopStart` and `LoopLen` are counted in SAMPLES. `ssiz` is counted in BYTES.**
They are not the same unit and nothing enforces the distinction - InsDesigner takes
whatever numbers it is given. `_benitoNoteOn` doubles the loop fields for a 16 bit
patch when handing them to `sandy`, which is the same doubling
`_benitoCalcSmpRate` applies to the rate and for the same reason.

Nothing did this before the streaming work, here or on the old direct path, which
added `LoopStart` straight onto a byte address - so **16 bit looping patches looped
over half their intended region** and nobody noticed, because every test until then
was 8 bit material where a sample and a byte are the same thing.

### 16 bit samples and the rate

The audio DMA steps the play pointer in **bytes, not samples** - the end address at
`$D727/$D728` is a byte address and the play pointer at `$D72A-$D72C` is compared
against it. Two bytes per sample therefore needs **twice the rate**, and
`_benitoCalcSmpRate` doubles it for a 16 bit patch after rounding and before the
saturation check. Confirmed against a separate WAV player program.

The rate is not the only thing depth affects, despite what this section used to
say. `ssiz` is a byte count and depth-independent, but `LoopStart` and `LoopLen`
are SAMPLE counts and are doubled for 16 bit data before use - see "Sample format
and looping" above.

Counting the loop in samples is also what keeps a 16 bit loop safe under streaming.
A whole number of samples is a whole number of frames, so a refill that rewinds to
the loop point can never shift the byte alignment. An odd BYTE length would put the
frames out of step after one iteration and turn the sample to noise.

## Testing

`tools/patchcheck.py` models the pitch and control-byte arithmetic byte for
byte, parsing `VAL_BEN_M65RATEK`, `VAL_BEN_DEFSKEY`, `VAL_BEN_MAXMIDIN`,
the `$D720` bit constants and the whole note table straight out of `benito.s` so it
cannot drift from the source. It reports worst-case cents error and cross-checks the
control byte against the known good AnotherWorld values.

`simple1.mma` is the hardware regression test and **passes**. One patch - a sine at
C 4, 16 bit, 22050Hz, looping over its whole duration - played on MIDI channel 12
(13 counting from one). It walks C 4 up to C 5 and back, then C 4 down to C 3 and
back. That covers, in one pass: the rate maths across two octaves in both
directions, 16 bit rate doubling, the control byte, and continuous looping. It lives in `test/`, along with
`Sine 22050 C4.raw` and the Cakewalk project it was built from.

Note that `test/simple1.mid` holds only `MThd` and `MTrk` - it is the sequencer
export, before the `M65B` patch chunk is appended.

The sine is a single cycle of 83 samples. A single-cycle loop takes its pitch from
the loop length, and 22050/83 = 265.66Hz against C 4 at 261.626Hz, so the whole test
sounds **+26.5 cents sharp**. That does not affect what the test checks - every note
shifts by the same amount, so intervals and octaves are still exact - but it is the
sample, not the synth, and it makes this a poor absolute pitch reference. 

`Sine 22050 C4 x4.raw` is the replacement: 337 samples over exactly 4 cycles, same
26214 amplitude, seamless at the loop join. It sounds at 261.721Hz, **+0.63 cents**,
which is close enough to compare against a SID voice. Its patch needs `LoopLen` of
**674** bytes - carrying the old 166 over would loop a quarter of the sample.

## PAL / NTSC clocks

`$D06F` bit 7 selects the standard. **There are four constants, not two**, and
[CLOCKS.md](CLOCKS.md) is the authority - this is the summary.

| | SID | CIA |
|---|---|---|
| PAL | `VAL_BEN_SIDPALCS` 982,795 | `VAL_BEN_CIAPALCS` 982,795 |
| NTSC | `VAL_BEN_SIDNTSCS` 1,020,785 | `VAL_BEN_CIANTSCS` 1,020,785 |

**They must never be folded back into one number.** The SID clock is wanted as a
frequency by `_benitoCalcSIDFreq` and the CIA clock as a frequency by
`reneSetTimer`; a single constant served both only because one use multiplied by
it and the other took its reciprocal, which is self-consistent only when
`Fsid * Fcia = 10^12`. Nothing makes that true, and it hid a 3.5% error for
months. That each pair happens to be **equal** is a measured fact about this
hardware - one clock feeds both - and not a licence to merge them.

**All four are measured, and the compiled values are only the fallback.**
`quincyAutoCal` measures the clock at startup and overwrites the two runtime
values, so the figures above are what runs when the measurement cannot be made -
an emulator with no readable audio DMA pointer, say. Press **HELP** on the main
screen for the test itself.

**And they are per core.** NTSC measured 991,258 on an older core - 3.08% low,
the 63-cycle raster line - and 1,020,785 on a newer one where that is fixed.
Three per cent is half a semitone of tuning and three seconds a minute of drift,
so after a core update press HELP and re-read them rather than assuming. PAL came
back identical to the byte on both cores, which is what you would expect of a
fault that only ever lived in the NTSC raster line.

The audio DMA needs none of them - it is clocked from the fixed 40.5MHz system
clock, which is why it is the reference the whole measurement rests on.

**Do not copy 1022730 back** from the AnotherWorld fork when the streaming engine
is folded in. It is the C64-derived figure and it was never measured here.

## Voice patches and wave tables

A wave table entry is two bytes. `_benitoProcPWav` reads the **first** byte only,
except for a jump, and writes it **raw to the SID voice control register**:

| value | meaning |
|---|---|
| `$00` | no-op - advance one entry, changing nothing |
| `$01`-`$0F` | delay - hold this entry for exactly that many pulses |
| `$10`-`$DF` | waveform, written straight to the control register |
| `$E0`-`$EF` | silence (writes `$00`) |
| `$F0`-`$FE` | waveform, as `$10`-`$DF` |
| `$FF` | jump; the second byte is the target index |

**The table ends when the index runs past `wsiz`, not on `$00`.** This page
said otherwise for a long time and the code never agreed with it: `$00` falls
into `@donewav` and advances like any other command. A no-op is the more useful
meaning and the existing behaviour was already it.

A table is at most **510 bytes, so 255 entries** - the ceiling on both sides,
since `wsiz` and the index that walks it are both bytes. The jump target is also a
byte, so every entry is reachable.

It was 127 for a while, and the reason was not the size fields at all: the walk
did `ASL / TAZ` to turn an entry number into a byte offset, and **`.Z` is eight
bits**, so `n * 2` wrapped past entry 128. `_benitoTblSeek` puts the doubled index
into the pointer instead and leaves `.Z` doing what it should, which is picking
the two bytes of one entry. `@valdata` now accepts a length high byte of 1, and
`@acceptdata` halves the length as a sixteen bit shift.

Note that most patches want nothing like 255, because a patch is a *loop*, not a
timeline: three entries and a jump run for as long as the note is held.

Because the byte is the raw register value it **must carry bit 0, GATE**, or the note
never gates and the voice stays silent. InsDesigner's wave-entry editor exposes the
eight control bits as checkboxes - Gate, Sync, Ring, Test, Noise, Pulse, Saw,
Triangle - and Gate is easy to leave unticked. `$21` is Saw + Gate, `$11` is
Triangle + Gate.

**The trap:** when a patch has no wave table the fallback is `VAL_BEN_DEFWAVFM + 1`
= `$21`, Saw + Gate, with ADSR 8/8/8/8. Those are also InsDesigner's defaults, so a
saw patch left at the default envelope is *acoustically identical to no patch at
all* - it cannot tell you whether patch loading works. Test with something that
differs from the fallback; `simple4` uses Triangle for exactly this reason.

`simple4.mma` confirms the chain works: `$C0 ch0 -> program 2` selects voice patch 2
(`$11`, Gate + Triangle) and `$C0 ch12 -> program 0` selects sample patch 0, and both
sound correctly. Voice and sample patches are indexed separately -
`_benitoPrgChange` masks `#$3F` into `idxBenVPc0` for channels 0-11 and `#$1F` into
`idxBenSPc0` for 12-15 - so program 0 means different things on the two sides.

### The delay command, and how it was broken

`_benitoProcPWav` used to `SEC / SBC #$10` before comparing - a leftover from an
encoding where the delay band started at `$10` rather than `$01`. Below `$10` that
wraps, so Delay 1 compared against 241 and Delay 15 against 255: every delay was
241-255 pulses, about nine seconds at 100bpm, which reads as a frozen table rather
than a slow one.

Fixed by dropping the subtraction and counting up *before* the compare, so **Delay
n costs exactly n pulses**. Testing first would have spent one pulse arriving at
the entry and n more waiting on it.

### How fast the tables actually step

One step per **1/128 note**, which is `valBenPP128` pulses. That is tempo-locked
on purpose - tracker-style patch stepping is part of the rhythm - and it is
**independent of PPQN**, because `valBenPP128` is `PPQN / 32` and the pulse rate
scales with PPQN by exactly the same factor:

| PPQN | `valBenPP128` | step rate at 125bpm |
|---|---|---|
| 96 | 3 | 66 Hz |
| 192 | 6 | 66 Hz |
| 480 | 15 | 66 Hz |
| 960 | 30 | 66 Hz |

**Lowering PPQN toward tracker values does not speed the tables up.** It is the
single most natural wrong guess about this, and it is wrong in both directions:
the divisor falls by exactly as much as the pulse rate does, and below 32 PPQN
the truncation starts making it *inaccurate* rather than faster.

It was 1/64 first, which is 33 Hz at 125bpm - below the 50 Hz a C64 raster player
runs at, and this is meant to beat its heritage rather than trail it. Two `LSR`s
instead of one gives 66 Hz. **1/256 is where it stops being worth it**: the
divisor would be `PPQN / 64`, and 96 PPQN - the commonest there is - truncates to
1 and runs 50% fast. `PPQN / 32` is exact at 96, 192, 480 and 960.

**`valBenPP128` has a floor of 1.** The divide truncates, so a low enough PPQN
produced zero - and zero is not "every pulse", it is a countdown reload that
decrements to `$FFFF` and stops the tables for 65535 pulses. The failure was
silent: notes played, patches simply never modulated. `valRen32PQ` is clamped the
same way, since it comes from the time signature meta event and is a divisor.

## Pulse tables

The same shape as a wave table - two byte entries, `psiz` and `ptbl` beside `wsiz`
and `wtbl` in `BEN_VPCH_REF`, subtype `$02` in the bank - stepped by
`_benitoProcPPls` on the same 1/128 tick.

| value | meaning |
|---|---|
| `$00` | no-op - advance, changing nothing |
| `$01`-`$0F` | delay - hold this entry for that many pulses |
| `$10`-`$1F` | **set**: width := `((cmd & $0F) << 8) | data`, twelve bits |
| `$20`-`$2F` | **sweep**: width += `data` every pulse, `data` **signed**. Low nibble is flags: bit 0 `BOUNCE`, bit 1 `ONCE` |
| `$30` | **bounds**: `data` is `$LH`, the sixteenths the sweep may travel between |
| `$FF` | jump; the second byte is the target index |

Everything else is reserved and advances like a no-op, `$31`-`$3F` included.

**The sweep is applied before the table steps**, so a `set` landing on this pulse
is not immediately dragged off the value it just asked for. A sweep keeps running
through the delays after it - that is what makes a slow drift three entries rather
than sixty - and through the end of the table, since it is voice state and not a
table position.

### Bounds

`low = L << 8`, `high = (H << 8) | $FF`. The asymmetry is the point: the two
nibbles tile the register with no gap and no overlap, so "past the bound" is a
compare of the width's **high byte alone** against `L` or `H` - the same single
byte test the fixed `$000`/`$FFF` saturation already made, with the constant
replaced by a variable.

`$0F` is the whole register, which is that old saturation exactly, so a table
that never sets bounds is unchanged. `L > H` is a bad entry and is taken as the
full range rather than given a behaviour of its own.

Bounds are **voice state**, re-seeded at note on with the rest of the pulse
state. `$30` does not move the width: a width already outside the new band is
left where it is and meets the bound in whichever direction it is travelling,
which is what makes `bounds` before or after a `set` both mean something.

At the bound the width is written to the bound **exactly** - overshoot is
clamped first - and then one of three things happens to the rate: nothing, so
it parks as it always did; negated, for `BOUNCE`; or zeroed, for `ONCE`. Both
flags together is a bad entry and takes the bounce.

### How a note starts its width

`hrp`'s low nibble, read at note on: `0` a square, `1` leave the width alone,
`2` random across the whole register. It cannot be a table command because
`_benitoNoteOn` seats the width **before** the table runs, so an entry asking to
keep the current width would arrive after it had been thrown away.

`1` is what makes a sweep span several notes - the width carries and the table
re-establishes the same rate. `2` does not honour `BOUNDS`, deliberately: the
bounds come from a table entry that has not run at note-on time, and honouring
them would mean moving the band into the patch as well.

`hrt` beside it stays **reserved and is not to be reused.** The MEGA65's SIDs
may not need a hard restart at all, but the field costs nothing until it is
spent and spending it cannot be taken back. It is planned as the hard
restart's TEST flag, quick or certain: see `PLAN.md`, *The SID noise register,
and `hrt`*.

`_benitoPRand` is the random source: an eight bit Galois LFSR with a fixed seed,
so a piece plays the same way twice.

### The width had never been written at all

`$D402`/`$D403` were never touched. The ghost carried a `width` field, `$003F` was
stored into it at note on, and every read of it was commented out - so the SID kept
whatever `_benitoInitSIDs` left, which is zero, and **PULSE was silent**. That is
why `PULSE` was missing from the waveform lists in both `mkbank.py` and
InsDesigner.

A patch with no pulse table now seats **`$800`**, a square, and `_benitoPWWrite`
puts it on the chip. `PULSE` is a real waveform from here.

`test/pulse1` is the test: a plain square, a static narrow `$100`, a PWM sweep up
and back about once every two seconds, and a one way drift that ends pinned wide
open - the saturation being the point of the last one.

`test/pulse2` covers the bounds: a control sweep with no band, the same sweep
bounded, a three entry bounce that runs for ever, a plain/`ONCE` pair that must
end at **different** widths once the band widens under them, and eight short
notes each under `KEEP` and `RANDOM`.

## InsDesigner

The patch bank editor, now at `tools/insdesigner/` rather than buried in `_OLD/`.
Lazarus 4.4 at `G:\Lazarus`, needs `virtualtreeview_package`.

    make tool          # -> tools/insdesigner/InsDesigner.exe
    make clean-tool

The archived copy under `_OLD/MIDI/tools/src` is left as it was.

### Changes made

**Any patch can be edited, not just the last one.** Tree nodes now carry their
patch in `TTreeNode.Data`, and `TreeView1SelectionChanged` hands it to the new
`TInsDesignerMainDMod.OpenPatch`, which releases the current frame and builds the
right one for the patch type. Creating a patch no longer builds its own frame - it
adds the node and selects it, so new and existing patches take exactly the same
path.

**New patches went under the wrong tree root.** `TreeView1.Items[]` is a flat index
over *every* node, not just the roots. `Items[0]` is always the Voice root, but
`Items[1]` is the second node in flat order - which becomes the first voice patch as
soon as one exists, so sample patches were being parented under a voice patch. All
six root references now use `Items.TopLvlItems[]`.

**Wave table entries can be edited and deleted.** `TInsDesignerWaveForm` gained
`LoadEntry`/`SaveEntry`, so the dialog can be populated from an existing entry and
read back; add, edit and delete all share them. Double-click a row to edit, and the
left-hand speed button (`SpeedButton1`, previously unwired) deletes. `Initialise`
now sets `RootNodeCount`, without which a reopened patch showed an empty table.

**Hex entry was broken.** The inline parser mapped `'A'` to 0 instead of 10, so any
Right byte containing a hex letter was wrong. Replaced with `HexByte`.

**New entries default to `$21`**, Saw + Gate - matching the synth's own fallback,
since leaving GATE clear is the classic way to end up with a silent voice.

**Deleting an entry now moves the jump targets with it.** They are absolute
indices, so deleting an entry a jump landed above used to retarget it one entry
late - in a looping patch, the loop drifted every time you edited. A jump that
pointed *at* the deleted entry is left alone and so points at whatever moved up
into the slot.

**The Delay combo reads `(no change)`, `1` to `15`** rather than `0` to `F`. The
value was always `ItemIndex`, so only the labels were wrong - but a count
displayed as a hex digit invited Delay `A` meaning ten and looking like a letter.

### Still open

- Deleting a wave entry does not adjust `$FF` jump targets, which are absolute
  indices into the table.
- Banks still cannot be saved or reloaded - a bank exists only until the app closes,
  and `Attach to MID` is the only output.
- `TPatch.Dirty` is never set, so the ` *` marker in the tree never appears.
- Wave table entries are edited by double-clicking a row. An explicit edit
  button beside the add and delete ones would be clearer, but it needs a glyph
  adding to `ImgLstItems` first - the existing two use index 0 for add and 1 for
  remove. There is room for a third button around Left=194 on the wave table
  side of `FrameInsDesignerVoice`.

## Pitch bend and vibrato

Both run off one idea: a pitch offset in **256ths of a semitone**, signed, which
everything contributes to and one routine turns into hardware. Bend, vibrato
and - if it is ever wanted - portamento are then the same machinery with
different sources.

### No divide anywhere

Worth being explicit, because it looks like it should need one. A pitch offset
is *multiplicative* - `d` semitones scales the frequency by `2^(d/12)` - so the
whole path is multiplies, and the math unit's multiply is always ready.

Better still, the expensive part is already done. `_benitoCalcSIDFreq` runs once
at init and fills `valBenSFq0` with the SID register for every note, so **whole
semitones of bend cost nothing but an index**. Only the fraction between two
semitones needs arithmetic:

    bfrq = valBenSFq0[key + s] * (1 + valBenFrT0[f])

where `s` is the offset's high byte and `f` its low byte. Shifting the offset
arithmetically floors it, which is exactly what leaves `f` positive on a
downward bend.

`valBenFrL0`/`valBenFrH0` hold `round((2^(f/3072) - 1) * 65536)` - the amount
*above* 1.0, so it fits in 16 bits and the multiply yields the delta rather than
the whole ratio, saving an add of the base back in.

A consequence worth knowing: a bend of exactly N semitones lands on precisely
the register a plain note-on N semitones up would use. Verified over the whole
table.

### Where the work happens

The pulse loop is the thing to keep cheap, so nothing that can be hoisted out of
it stays in it.

| When | What | Cost |
|---|---|---|
| Bend event, or RPN 0 changing the range | `_benitoPBUpdate` derives the offset and re-seats `bfrq` | 2 multiplies, event rate |
| Note on | `_benitoCalcBFrq` seats `bfrq` through the standing bend | 1 multiply |
| CC 1 | `mfac = depth * 30` and `mdep = depth * 260`, both by shifts | no multiply |
| Every modulation tick | `_benitoStepLFO`, once for the whole synth | table lookup |
| Every modulation tick, per SID voice | `_benitoApplyVib` | 2 multiplies, **only if `mfac` is non-zero** |
| Every modulation tick, per sample voice | `_benitoDACRate` | 1 divide, 2-3 multiplies, only if the voice is sounding |

"Every pulse" was right until the LFO was given a clock of its own. The whole
walk now sits behind `flgBenMod`, so a synth with no wheel touched anywhere
pays one load and one branch a tick rather than one per voice.

So a voice the mod wheel has not touched costs one load and a branch per pulse.
A bend that is standing still costs nothing at all per pulse - it was folded
into `bfrq` when the event arrived. That is why `bfrq` exists as its own field
rather than being read back: the SID is write only, and the vibrato has to swing
around something that survives the swing.

### Bend range comes from RPN 0

CC 101 / CC 100 select the RPN, CC 6 carries the value. Default is +/- 2
semitones, clamped to VAL_BEN_PBRNGMAX. The cents in CC 38 are ignored - whole
semitones is what sequencers actually send. Both RPN bytes start at 127 (RPN
Null) so a stray data entry does nothing.

Supporting this rather than hardcoding a wider range is what makes the DAW's
bend display match what is heard; a SID-style +/- 7 is then just something the
file asks for.

    offset = (raw - 8192) * range / 32

which at full deflection with range 2 gives 512 - exactly two semitones, and the
32 is a shift. The upward half reaches 511 rather than 512 because 14 bit bend
is asymmetric about 8192; that is standard and correct.

### Vibrato

Full mod wheel is 50 cents either way. Over a span that small
`2^(c/1200)` sits within a cent of `1 + c * ln2 / 1200`, so the vibrato is
linear and needs no table:

    delta = bfrq * |lfo| * mfac / 2^24
    mfac  = depth * 30

30 being `round(2^32 * 0.028876 / 127^2 / 256)`. The math unit is unsigned, so
the LFO's sign is carried separately in `valBenLFOS0` and decides add or
subtract.

One LFO for the whole synth, not one per voice. It is cheaper - the quadrant
folding is paid once a pulse instead of once a voice - and voices wobbling
together is the more usual sound anyway. It reuses `valBenSinT0`, the quarter
sine the pan already needed: bit 8 of the phase index picks the half and so the
sign, bit 7 picks the quarter within it, and the second quarter of each half is
the first one read backwards.

### The LFO must not be tempo locked

This is the trap. The wave table steps on `valBenPP64` and **should** stay tied
to the beat - tracker-style patch stepping is musically part of the rhythm.
Vibrato is the opposite: it has a speed in Hz, and a fixed step per pulse would
make it twenty times faster at 960 PPQN than at 48, and faster again with tempo.

So `benitoSetLFORate` rebuilds the phase increment from the microseconds per
pulse, and `reneSetTimer` calls it wherever it sets the CIA:

    inc = us_per_pulse * 5.5 * 65536 / 1000000

Measured out of the model: 5.499 Hz at 48 PPQN, 5.499 at 96, 5.477 at 960, and
5.478 at 200bpm/960 - flat across both, which is the point.

**That holds for René only, and the reason is worth stating.** It works
because René's pulse and René's timer are the same thing: `reneSetTimer` is
handed the pulse period, so the increment is sized for the rate the LFO is
actually stepped at.

Delia's are two different numbers. `reneSetTimer` gets `VAL_DEL_TICKUS`, a
millisecond, because its CIA runs a millisecond tick - but `benitoPulse` runs
off a countdown *inside* that tick, at the 128th note. An increment sized for
a 1kHz step, taken at 66Hz: 5.5Hz of vibrato came out near 0.37, and moved
with the tempo regardless.

So the LFO no longer steps in `benitoPulse` at all. `benitoModulate` does it,
and each program calls that from the clock it has:

| | clock | increment |
|---|---|---|
| René | `plyrIRQ`, right after `benitoPulse` | `benitoSetLFORate`, from the pulse period |
| Delia | the millisecond tick, on a divider, `VAL_DEL_MODHZ` = 250 | `benitoSetLFOStep`, a constant |

Delia's is set **after** `_deliaStartIRQ` calls `reneSetTimer`, which ends by
calling `benitoSetLFORate` and would otherwise have the last word.

### Verified on hardware

- `bend1` / `bend2` - a C4 on channel 0 swept the full wheel against fixed C3
  reference notes on channel 12. `bend2` sets range 7 through RPN 0, so the
  sweep runs F3 to just under G4. The DAW sends the RPN pair, CC 6 and CC 38
  but no RPN Null afterwards, which leaves RPN 0 selected for the rest of the
  file - harmless here, a hazard only if something later sends CC 6 on that
  channel.
- `mod1` - one C4 held eight seconds with CC 1 swept 0 to 127 to 0 across 199
  events, at 96 PPQN. Peak swing is 98 cents peak to peak, about 44 cycles
  over the note.
- `mod2` - the same at **480 PPQN**, which is the axis a tempo locked LFO fails
  hardest on. Indistinguishable by ear from `mod1`, as the model predicted:
  5.499 Hz against 5.491 Hz.

The rate droops very slightly at high PPQN because the phase increment
truncates to a whole 16 bit number - 187 rather than 187.7 at 960 PPQN, so
0.4% flat. Known and inaudible.

### Accuracy

`tools/bendcheck.py` models the integer arithmetic byte for
byte against the ideal, reading the tables straight out of `benito.s` the way
`patchcheck.py` does.

- Fraction table: worst 0.013 cents from `2^(f/3072)`; the step itself is 0.39
  cents.
- The bend arithmetic in isolation: within **0.94 LSB** of exactly scaling the
  base entry, across every key and every offset.
- End to end it reaches 2 LSB, the second one being the note table's own
  truncation in `_benitoCalcSIDFreq` - pre-existing, not added here.
- In cents that is dominated by wherever the bend *lands*, not where it starts,
  because the SID register is coarse low down: one LSB is 0.40 cents at C-4 but
  3.2 cents at C-1 and 6.5 cents an octave below that. A wide downward bend into
  the bottom octave is therefore steppy by nature.
- CC 1 at 127 gives 49.2 cents of the intended 50. CC 1 at 1 moves nothing at
  C-4, because 0.39 cents is below one register LSB there.

### Bend and vibrato on the sample channels

`_benitoCalcSmpRate` works from the patch record, and by the time a bend
arrives the record is no longer in hand - a program change may have moved it
somewhere else entirely. So the answer is kept rather than the question:
`_benitoDACKeep` remembers, at note on, the rate the note actually started on
and the note it started on. Then

    rate = rate0 * NF[base + s] / NF[base] * (1 + Fr[frac])

which is `_benitoCalcBFrq`'s own formula in the same 256ths of a semitone.
`rate0` is what `bfrq` is for a SID voice: something that survives the swing.
The whole semitones come out of the milliHz note table, so no `2^(n/12)` table
was needed and there is no limit on the bend range.

A wheel at centre costs a load and a branch. `$FF` in `valBenDBas0` means the
voice is idle, so a bend arriving between notes writes nothing.

Vibrato adds to the same offset before the rate is built, which is why a bend
and a vibrato compose without either knowing about the other - and why
portamento will be a third source and nothing else. Full wheel is 128 of those
256ths, half a semitone, the same 50 cents the SID gets: modelled at exactly
50.00 against the SID's 49.22.

The depth is kept twice, because the two devices want it in different units. A
SID is handed a frequency, so `mfac` is a frequency ratio with 24 fractional
bits; a sample's rate is rebuilt from a note, so `mdep` is `depth * 260` and
the apply shifts fifteen. Both are `(d << n)` sums, so CC 1 still does no
multiply, and both are zero together, so `flgBenMod` covers the pair.

One hazard recorded rather than fixed: at 250Hz across four voices this writes
`$D724-$D726` a thousand times a second while the audio DMA is reading them. A
torn 24-bit write puts a new low byte under old high bytes for a few cycles.
Vibrato moves the low byte far more often than the high ones, so the exposure
is small - but if a sample channel ever ticks under vibrato, suspect this
first.

### Not done

Portamento, on either device.

## Velocity and sustain

SID sustain is a **ceiling**, not a level: once the note is gated the envelope
can fall to it but can never rise above it, and raising the register mid-note
does nothing. Everything about how velocity and expression are handled follows
from that.

So velocity scales the patch's own sustain **down** rather than replacing it:

    sus = patch_sus * (vel + 1) / 128

The `+ 1` is what makes velocity 127 hand back the patch value exactly; a plain
`/ 127` would round it down a step. Verified over every patch value and every
velocity: full velocity is always exact, the result never rounds up, and it is
monotonic in velocity.

Replacing the patch value outright was the other option and was not taken. It
would make sustain the one part of a patch InsDesigner could not actually set,
and a full velocity note would always be sustain 15 - no decay at all - which
is not what most patches want.

**This changes how the existing tests sound.** They all play at velocity 100,
so a patch sustain of 8 now seats at 6, and 15 seats at 11. That is correct
behaviour, not a regression, but it is why simple2 onwards will not sound
identical to the recordings taken before it.

**`vel1` and `vel2` are weak tests and want rebuilding with longer notes.**
Their notes are one beat, and with attack 8 and decay 8 that leaves only about a
tenth of a second actually sitting at the sustain level - which is the only part
velocity moves. Two beat notes would make the difference plain. Velocity does
not change how loud a note *starts*, and cannot: sustain is a ceiling the
envelope falls to, never a level it is set at.

The seated value is kept per channel in `BEN_SCHN_DATA::vsus`, because
expression has to have something to drop *from* - it can only pull the sustain
below where velocity put it, for the same reason velocity only pulls it below
the patch.

### Expression, CC 11

The same scaling again, applied to what velocity seated:

    sounding = vsus * (expr + 1) / 128

Expression is channel state and persists across notes, so it is applied at note
on too - a note arriving while the fader is down starts down. It always scales
`vsus` and never the previous result, so repeated messages do not compound.

**It can pull a sounding note down but never lift it back.** That is the
hardware, not a policy: the SID envelope generator only ever falls toward the
sustain level, so writing a higher sustain part way through a note does nothing
audible. Rather than write it and let the register disagree with what is
sounding, a rise is refused outright and the shadow left alone:

| CC 11 | target | what happens | sounding |
|---|---|---|---|
| 64 | 7 | applied | 7 |
| 96 | 11 | refused | 7 |
| 32 | 3 | applied | 3 |
| 127 | 15 | refused | 3 |

A note off and a fresh note on re-seat from velocity, so the ratchet only ever
lasts for the note it started in.

`BEN_SCHN_DATA::csr` holds the sustain/release byte as last written. SID
registers are write only, so it is the only way to know what is standing there
- both to refuse the rise and to keep the release nibble when rewriting.

Verified at full expression being an exact no-op at every velocity and patch
value, and never rounding up, and on hardware by `expr1` to `expr3`.

One thing that is easy to get backwards: the **latch is unconditional**, only
the hardware write is refused. `valBenExpr0` is stored on every CC 11 before
the comparison, so the ratchet dies with the note but the fader position
survives it - a note started after an ignored upward sweep comes in at the new
high value, not at the ratcheted-down one.

### The DAC channels behave differently, and correctly

Everything above is a SID limitation. On the four sample channels expression
**lifts as well as pulls**, which is what the MIDI specification asks for.

A sample channel's level is not a register that decays toward a floor, it is a
multiply:

    level = volume * velocity * expression, then split by pan

recomputed by `_benitoSetDACLvl` whenever any of the three moves. There is
nothing to ratchet and nothing to refuse.

So a tester riding CC 11 hears one thing on channels 1-12 and another on
13-16, and will reasonably report it as a bug. It is not, and the direction
matters: **the DAC channels are the conformant ones and the SID is the
exception.** Copying the ratchet across for consistency would mean breaking
the spec on hardware that has no reason to break it.

Velocity divides the same way and for the same reason. The SID seats it into
the sustain at note on and cannot revisit it; the DAC simply keeps it per
voice in `valBenDVel0` and folds it into every level it computes.

## The envelope controllers, CC 72, 73 and 75

Attack, decay and release, per MIDI channel, on the SID voices only - a sample
voice has no envelope to shape, since its note off stops it outright.

They **set** rather than scale, which is the opposite of expression and was a
deliberate choice: a value the channel was told is the value it gets. That
leaves the question of what a channel never told should do, and the answer is a
`$FF` sentinel in `valBenAtk0`, `valBenDcy0` and `valBenRel0`. Any other default
would override every existing patch's envelope from its first note; `$FF` means
the patch's own value stands, so an untouched bank sounds exactly as it did.

The controller is scaled to the SID's four bits where it arrives - `>> 3`, so
127 gives 15 - which leaves note on a compare and a store per field.

Effect is at the **next note on**. Rewriting `$D405` under a sounding voice is
possible and was left out on purpose: the SID uses attack and decay only while
it is in those phases, so a live rewrite is audible for a few milliseconds at
the start of a note and silent for the rest of it. That is a per-voice shadow
and a walk bought for very little.

The override sits immediately before velocity seats the sustain, and that
placement is what makes release free. The ghost's `rel` is read twice and both
times after it: once into `$D406`, and once into `valBenVCsr0` by the pack that
exists so expression can rewrite the sustain nibble later without the ghost.
Overriding before both means a new release reaches the chip *and* survives any
later CC 11.

`_benitoRstCtl` puts all three back to `$FF`, so CC 121 returns the patch's own
envelope.

### On the sample voices

**Verified on hardware, 2026-09-04.**

A sample voice had no envelope whatever: full level from the first byte, and a
note off that called `sandyStop` mid-waveform. CC 73 and CC 72 now give it a
rise and a fade. CC 75 does not apply - there is no decay stage to shape, only
an attack and a release.

The value is larger than the feature looks. Every shape these give was
previously drawn by hand in a CC 11 or velocity lane, with its timing matched
to the note and rematched whenever the note moved. Two controllers replace
that: fades, swells, breath on the front of a note, and rolls that blend
rather than machine-gun.

**The channel state is shared with the SID and that is the point.** The CC
handlers store `value >> 3`, so `valBenAtk0` holds 0 to 15 - which is both the
SID's four-bit register field *and* a direct index into the sample voice's
sixteen-entry step table. One stored byte, two devices, and the controllers
moved out of the SID-only dispatch chain into the device-independent group at
the top of `_benitoCCChange` because only the *application* differs.

The step table is geometric, modelled at `VAL_SYN_MODHZ` - 250Hz, and
**both programs really do run at it now**, which they did not when the table
was written:

| value | | value | | value | | value | |
|---|---|---|---|---|---|---|---|
| 0 | 4ms | 4 | 26ms | 8 | 126ms | 12 | 613ms |
| 1 | 8ms | 5 | 39ms | 9 | 188ms | 13 | 909ms |
| 2 | 12ms | 6 | 57ms | 10 | 279ms | 14 | 1355ms |
| 3 | 18ms | 7 | 85ms | 11 | 413ms | 15 | 2001ms |

Entry 0 crosses the whole range in a single tick, which is why **a channel told
zero behaves exactly as one never told at all** - and that equivalence is what
lets this ship without changing how any existing bank sounds.

### The clock under it

A table in milliseconds needs a clock in milliseconds, and René did not have
one. `benitoModulate` was called once per **MIDI tick**, and the tick follows
the tempo and the PPQN: 192Hz at 120bpm and 96 PPQN, 960Hz at 480. So every
envelope time in René was multiplied by 250/tickrate, and the table meant one
thing in Delia and something else next door.

Measured on hardware, reading `valBenDEnvH0` over the monitor while a fixture
played:

| CC 73 | table | René before | René now |
|---|---|---|---|
| 80 | 279ms | 346ms | 287ms |
| 127 | 2001ms | 2.73s | 1.99s |

Both errors are 250/192 = 1.30, which is what says the mechanism was understood
rather than guessed at.

The vibrato had the same problem and was solved the other way about:
`benitoSetLFORate` rescaled the LFO's **increment** to whatever rate the tick
happened to be. That works while the clock has one consumer. It does not scale
to two, and the envelope proved it - so the clock is fixed instead of each
consumer being bent to fit it.

René accumulates. `valRenModInc` is how much of a modulation step one tick is
worth, 16.16, computed in `reneCalcTimer` from the microseconds per pulse it
already has; each tick adds it to `valRenModAcc` and runs the whole steps it has
earned. Above 250Hz of ticks most run none, below it some run two, and the
long-run rate is 250Hz whatever the tempo does. Capped at `VAL_SYN_MODMAX`
steps, for the same reason `cntRenCatch` exists: an interrupt with no ceiling on
its work is a late tick waiting to happen. Only a file under about 16 PPQN can
reach it.

Delia was already right - it divides its 1ms interrupt down - and is unchanged
apart from taking the constant from the shared header. `benitoSetLFORate` is
now called by nothing; it is kept because a build that wanted modulation on the
tick would need exactly that arithmetic and there is no other record of it.

**The cost, which is the part that needed designing.** `_benitoSetDACLvl` runs
volume, velocity, expression and a constant-power pan split - four multiplies
and two table lookups - and it was only ever paid on an event. An envelope
makes the level time-driven, and running that chain for four voices at 250Hz is
a thousand full recomputes a second.

So the chain's answer is **cached**. `valBenDLvO0`/`valBenDLvX0` hold the
pan-split pair, recomputed only when something that feeds it moves, and the
tick applies just the envelope gain - two multiplies instead of the whole
chain. A voice that is idle or held skips even those, so it writes the pair
straight through and loses nothing to a gain of 127/128.

`benitoModulate` had to be resplit for the same reason. Its DAC walk was gated
behind `flgBenMod`, which was right while the rate was the only thing a tick
moved; an envelope would simply never have stepped. The wheel now gates the SID
walk only, and the sample walk runs on `flgBenEnv ORA flgBenMod` - with the
rate calculation still behind the wheel alone, so an envelope moves the level
without dragging the whole pitch rebuild in behind it.

**A release keeps the voice alive.** Note off sets the phase and returns; the
voice carries on streaming and carries on following the bend, and
`_benitoDACEnvStep` is what finally calls `sandyStop` when the gain reaches
zero. `valBenDKey0` is cleared immediately - the note is over as far as MIDI is
concerned, and a second note off must not restart the fade - while
`valBenDBas0` stays until the fade finishes, because the voice is still
sounding and still has a pitch to follow.

**And a note does not start its envelope until it starts making sound.** Once
`sandyStart` stopped starting the voice - it raises `flgSndPend0` and
`sandyPoll` begins the sample on the next pass of the main loop - an envelope
seated at note on was already stepping before there was anything to apply it
to. `VAL_BEN_ENVP_PEND` is seated instead, and `_benitoDACEnvStep` promotes it
to ATK when `flgSndGate0` says the voice has begun, then falls into the attack
so the first step lands on that same tick. Pending scales the level like the
moving phases do, at a gain of zero, which is what holds the note at silence
until it starts.

The phase constants are ordered IDLE, HELD, ATK, REL, PEND on purpose: the two
that cost nothing sit below the three that want a tick, so every "is this voice
interesting" test is one compare. The step is cheaper now than it was before
pending existed.

The gate is cleared by `_benitoDACEnvOn` rather than left to `sandyStart`.
`sandyStart` does clear it, through `sandyStop`, but it runs well after the
envelope is seated - and in Delia the modulation tick is an interrupt while the
note on is not, so a walk landing in between would find the gate of the note
being replaced still up and promote a note that had not begun.

`_benitoChanSilence` was corrected at the same time. Its DAC branch wrote `$00`
to `$D720` directly, leaving the ring loaded and the alarm armed - exactly what
note off stopped doing when `sandyStop` arrived, simply missed at the time. It
now goes through `sandy` like everything else, and All Sound Off and All Notes
Off stop meaning the same thing on a sample channel: 120 stops dead, 123 runs
the release.

## Legato changes the pitch, not the voice

CC 68 is the Legato Footswitch and the spec has it for exactly this, so there is
no RPN to invent and no general purpose number to borrow. `flgBenLeg0` is one
byte a channel, off by default, latched on 64 and up like the sustain pedal
beside it.

A note on for a channel that is **already sounding** takes a short path:

- **SID** - the first voice of that channel whose `valBenVKey0` is not `$FF`
  takes the new key, `_benitoCalcBFrq` rebuilds its base frequency and
  `_benitoWrSIDFrq` writes it. The gate is never touched, so the envelope, the
  wave table and the pulse sweep all carry on from where they stand. Tested
  **before** `_benitoAllocVoice` runs, or a POLY channel would hand out a second
  voice for a note meant to stay on the first.
- **DAC** - `_benitoDACKeep` takes the new base note and rate, `_benitoDACRate`
  rebuilds the pitch, and that is all. No `sandyStart`, so the ring keeps
  streaming and the play position survives. Nearly free, because that machinery
  went in with the sample envelope.

**The note off had to change with it, and that is the part worth stating.**
Legato playing means notes OVERLAP. So the off for a key the voice has already
left behind arrives while a later note is sounding, and if it stopped the voice
the phrase would die on its first release. On a legato channel a DAC note off is
honoured only when its key matches `valBenDKey0`. The SID side has always
matched on the key - its note off searches for the voice sounding it - so only
the sample side needed the change.

Non-legato channels keep the old behaviour, where any note off stops the sample
voice. The same argument applies to them, and the asymmetry with the SID is
real, but changing it changes how every existing file behaves and that was not
this job.

**This is the arpeggio feature.** Note ons faster than the notes are long, on a
legato channel, never re-gate - they step the pitch. That is a tracker arpeggio
driven from the file rather than an effect column, and it is why there is no
arpeggio feature and no plan to build one.

It is also what defines portamento's trigger rule before portamento exists:
glide when the note is legato, jump when it is not. Built the other way round,
that rule would have been a guess.

## Volume on a SID is chip state

CC 7 did nothing at all on a SID channel until now. It was handled only in the
DAC branch of `_benitoCCChange`, while the tester documentation listed it with
no caveat - so it reached a tester as a bug rather than as a known gap.

It now writes the low nibble of `$D418` through the `valBenFMod0` shadow, the
same shadow `_benitoFMode` already preserves the other half of, and which
`_benitoInitSIDs` seeds to `$0F`. That makes it **master volume for the whole
chip**: three voices share one level, two channels on the same SID move each
other, and CC 7 of 0 silences all three.

That is the same trade the filter makes, and it was chosen rather than
overlooked. The alternative - folding volume into the sustain beside velocity
and expression - would have been properly per channel but would have inherited
the sustain ratchet, so a fader pushed up would do nothing until the next note.
A volume control that only goes down is worse than one that occasionally takes
a neighbour with it.

On the four sample channels CC 7 is unchanged and genuinely per channel, and on
an FM channel it is per channel too - the OPL has a total level per operator, so
nothing has to be shared. Only the SID pays the master-volume trade.

On the OPL, CC 7 and CC 11 are two more **attenuations summed into the carrier's
total level** beside velocity, through one table read three times. Total level is
a log-domain attenuator, so attenuations add - and a product in amplitude is a sum
in decibels, which is exactly what MIDI means by velocity x expression x volume.
Summing before the write is also what applies the `CNT` rule once rather than
three times: see `OPL.md`.

FM expression is **bidirectional on a sounding note**, which the SID's cannot be.
`_herbieVApply` rebuilds every register from the patch shadow, so a fader pulled
down and pushed back up is heard both ways.

## Channel mode messages

Per channel, as the MIDI spec has them - a sequencer emits them on every
channel it used.

| CC | | what René does |
|---|---|---|
| 120 | All Sound Off | stops the oscillator dead through the SID TEST bit |
| 121 | Reset All Controllers | resets the controllers, leaves notes sounding |
| 122 | Local Control | ignored |
| 123-127 | All Notes Off | clears GATE, so the release phase runs |

124 to 127 are the omni/mono/poly switches; the spec says they imply All Notes
Off too, so they land in the same place.

The difference between 120 and 123 is the audible one. **123 releases** - the
note fades out over its release time, which is what a sequencer stopping
mid-phrase should sound like. **120 stops dead** - TEST holds the oscillator
and the envelope where they stand, and a later note on writes a fresh control
byte which lifts it again. On the four sample channels there is no release
phase, so both come to the same thing.

Neither matches against the sounding key the way a note off does. Not having to
know what is sounding is the whole point of them.

**120 and 123 verified** on hardware by `alloff1` - a long note cut by 123, a
second long note cut by 120, and a third note afterwards. The two cuts sound
audibly different, which is the discriminating result, and the third note
proves the voice recovers from TEST.

**121 verified too**, in the same file. It is the odd one out - it changes no
note, so the only way to hear it is to move a controller first and listen for
the snap back. `alloff1` sets the mod wheel to 127 before the note on so the
note starts wobbling, bends to full deflection, pulls expression to 64, then
sends the 121: the vibrato stops and the pitch lands dead still on the unbent
note.

Expression is the part that looks wrong and is not. At velocity 100 a patch
sustain of 15 seats at 11, and expression 64 pulls that to 5 - where it stays
through the reset, because the SID envelope cannot climb back to a higher
sustain. Only the bend and the vibrato come back.

René ignores the data byte on all of these. `alloff1` sends 123 with values 125,
0 and 2, and all three act. That is the usual lenient reading; the spec asks for
zero but nothing sensible refuses on it.

Most sequencers do not expose 120/121/123 as named controllers; they sit behind
a panic button, so a test file wants them entered as raw CC numbers.

CC 121 leaves channel volume and pan alone - the spec excludes them, and on the
DAC channels they are the only thing holding the mix together. It does re-centre
the bend and zero the mod wheel, in that order, so the note lands on its unbent
pitch rather than wherever the last vibrato swing left it. Expression going back
to 127 does **not** lift a sounding note; that is the ratchet working, not an
oversight.

## The sustain pedal

CC 64, 64 and up meaning down. `valBenPedal0` holds it per channel.

**It works on SID and FM channels and does nothing on a sample channel.** No
DAC note off consults `valBenPedal0`, so a sample note releases the moment its
note off arrives whatever the pedal is doing - and `_benitoPedalUp` therefore
has nothing to release for one either. That is a gap rather than a fault: it
would want its own held state per sample voice, and the DAC's release is
already an envelope rather than a gate. It is listed in `FORTESTERS.md`
alongside the other per-device controller limits.

A note off arriving while the pedal is down clears the key as usual - the note
is logically over and a new one may take the voice - but does **not** clear
GATE. `BEN_SCHN_DATA::hold` is then the only record that the voice is still
sounding, since the key has gone. Lifting the pedal clears GATE and the release
finally runs.

The OPL follows that rule word for word, with `valHrbHld0` for `hold` and
`herbieVoiceOff` for the release - dropping KEY-ON is the only stop the chip
has, so its release always runs.

`_benitoPedalUp` does that for both, and Reset All Controllers calls it too, as
the spec asks.

**The pedal cannot hold two notes on one channel.** A note on clears `hold` and
takes the voice, so playing into a held note replaces it rather than adding to
it. That is the channel being monophonic, not the pedal being wrong, and it is
the single clearest argument for the voice allocation pool in the Later
section - a sustain pedal is exactly the thing that makes the limitation
obvious.

Lifting a pedal that is holding nothing does nothing, and so does lifting one
while the key is still down; only a note off that the pedal actually caught
leaves anything to release.

Verified on hardware by `sus1`, in three parts:

- Note on, pedal down, note off, a **1.5 second gap**, pedal up. The gap is the
  point - without it a held note cannot be told from a slow release.
- Pedal down and up again while the key is still down, so nothing was ever
  caught and the lift does nothing. The note off that follows releases
  normally, which also covers a plain note off after a pedal cycle.
- A note off and the next note on landing on the **same tick** with the pedal
  down: the first note is caught and then immediately replaced. Correct, but it
  sounds like ordinary monophonic behaviour, so it confirms nothing breaks
  rather than proving anything on its own - no stuck voice, no lost note off,
  and a normal release afterwards.

## Channels and voices are different things

They used to be the same thing, because the mapping was 1:1 and hardcoded:
`BEN_SCHN_DATA` was indexed by MIDI channel *and* was the voice record. That
fusion is what `CMP #$0C` was, in a dozen places.

Now:

- **`BEN_SVCE_DATA`** and **`BEN_DVCE_DATA`** hold what is *sounding* - key,
  gate shadow, `bfrq`, `csr`, `hold`, wave table position. Twelve and four of
  them.
- **Per channel arrays** hold what a channel is *asking for* - bend, expression,
  mod depth, pedal, patch, volume, pan. Sixteen entries each.

Per field arrays rather than records, on **both** sides: `LDA valBenVKey0, X`
with the voice already in `.X` beats setting up a pointer for indirect
addressing, and it means there is no table of record addresses to carry either.
`idxBenSVc0` and `idxBenDVc0` are gone entirely.

Sixteen bit fields are split low and high - `valBenVBfqL0` / `valBenVBfqH0` -
the way `valBenNFL0` and `valBenNFH0` already were, so one `.X` serves
everything and nothing has to be doubled.

The conversion saved 285 bytes and made several routines markedly shorter.
`_benitoProcPWav` is the clearest case: "step the wave table index and clear its
counter" went from nine instructions through a pointer to `INC valBenVWti0, X`
and two more.

The voice index needs somewhere stable across `_benitoProcPWav`, which uses the
`valBenTmp` slots as scratch - hence `valBenCurVc`, named rather than being
another anonymous temp. Parking it in `valBenTmp0` was a real bug caught in
review during the conversion.

### The map, and the reverse

`valBenChDev0` and `valBenChVce0` say which device each channel drives and which
of its voices. **`_benitoChanDev` is the only code that knows this** - everything
else asks it. The M65D chunk replaces the table contents and nothing else has to
change.

`_benitoBindVoices` fills in the reverse - each voice's `chan` - because
`benitoPulse` walks *voices* and has to find the channel state for whatever it
is playing. A voice no channel claims is left at `$FF` and never sounds.

The runtime carries a device class and a **flat** voice index 0-11, because
`valBenSBA0` is already flat across all four chips. The chunk's chip-plus-voice
encoding folds into that when it loads.

### Why bother, when the mapping has not changed

Because POLY *is* voice allocation. One channel driving several voices is
impossible while the channel and the voice are the same record. Doing this split
now means the allocation pool nearly falls out of it later, instead of the same
surgery happening twice.

It also means a program change part way through a note still changes the sound,
exactly as it always did - the wave table reads the patch from the channel every
pulse rather than from a copy taken at note on.

### Bad maps stop at the accessor

`_benitoChanDev` bounds checks the voice index against its device's voice count
and reports "drives nothing" if it is out of range.

The synth validates nothing else about a map, deliberately, but that stops short
of writing outside the arrays: the voice index reaches array indexing in a dozen
routines, so a map pointing off the end has to fail in the one place they all go
through.

### Verified

The mapping did not change, so the test is that nothing changed audibly.
`simple3`, `simple4`, `simple5`, `bend2`, `mod1`, `vol1` and `pan1` all came
back correct, and the whole set again after the per field array conversion.

Those were chosen because the failure modes here are gross rather than subtle,
which matters when the reference is memory:

| broken | sounds like | caught by |
|---|---|---|
| patch pointer lost | every SID note falls to the default patch - plain pulse | simple3, simple4 |
| voice index wrong | notes on the wrong voice, chords colliding | simple5 |
| back-pointer wrong | no vibrato at all, or no bend | mod1, bend2 |
| volume and pan move wrong | DAC levels wrong or everything centred | pan1, vol1 |

One real bug was caught in review rather than on hardware: `_benitoChanSilence`
indexed `valBenMFac0` with the raw channel instead of doubling it for a word
array, which would have corrupted a neighbouring channel's mod depth on an all
notes off. Worth remembering as the class of mistake this refactor invites -
every new array access wants checking for byte against word indexing.

## Tempo timing

`reneCalcTimer` turns the tempo meta-event into microseconds per pulse
(`valRenMSPP` = tempo / PPQN), then `reneSetTimer` turns that into a CIA count.
The CIA counts **cycles, not microseconds**, so

    ticks = microseconds * clock / 1000000

Both steps round rather than truncate. The dropped remainder is a larger share of a
smaller us-per-pulse, so truncation drifts *more* at high PPQN - the opposite of what
finer resolution suggests - and 960 PPQN is a common DAW default.

The factor is taken as a **16.16 slice** of the divider's 32.32 quotient (`$D76A`
through `$D76D`), not the fraction alone, because it is above 1 on NTSC (1.02) and
below it on PAL (0.985). The product is then `ticks * 2^16`, so bytes 2-5 of the
multiplier output are read back and bit 7 of `$D779` decides the rounding.

Measured against the ideal: within 0.05% at 120bpm on both PAL and NTSC, worst case
0.33% across 40-240bpm at every PPQN, the residual being the 1us quantisation of
`valRenMSPP` itself.

### The CIA is not clocked at the SID rate

They are two different rates, and as of 2026-09-01 they are **two different
constants** - `VAL_BEN_SID*CS` and `VAL_BEN_CIA*CS`. See **doc/CLOCKS.md**, which
is now the authority on this and carries the whole story.

This section used to say something else, and it was wrong in a way worth
recording. It claimed the CIA "wants the reciprocal", that the CIAs tick near
980kHz while the SIDs run at 1020000Hz, and that the timer must **not** be
corrected to `clock / 1000000`.

The 980kHz was never measured. `10^12 / 1020000 = 980392.16` - it is the
reciprocal of the SID figure restated, and the circularity got written down as
evidence. One constant used multiplied in one place and reciprocally in the other
is self consistent only when `Fsid x Fcia = 10^12`, which is a coincidence of this
board's dividers rather than a rule. It holds closely enough that the arrangement
appeared to work while making every calibration ambiguous: raising the constant
flattens pitch and speeds tempo together, so one knob seems to fix both symptoms
and can never say which it actually fixed.

`reneSetTimer` now multiplies by `Fcia / 1000000`, which is the only thing
ticks-per-microsecond can dimensionally be. The earlier attempt at that
correction ran 3.9% slow because it kept using the SID figure as the CIA clock -
the sense was right and the constant was wrong.

Press **`c`** on the main screen, with nothing playing, to measure both against
the audio DMA and the video raster - see CLOCKS.md "Measuring it properly", and
note why there are two references rather than one.

### Fixed 2026-08-31

The **PAL** path was broken: the code kept only the *fractional* part of the divide.
On NTSC `1000000 / 1020000` is 0.980392, below 1, so the fraction was the whole value
and the answer was right. On PAL `1000000 / 985248` is 1.014973 and the fraction
alone is 0.014973 - PAL was roughly **66x too fast** and cannot ever have worked.
Taking a 16.16 slice instead handles both. NTSC behaviour is unchanged to within
0.0015%.

Rounding was added at the same time, in both `reneCalcTimer` and `reneSetTimer`.

### Measured

`simple2` (96 PPQN, 120bpm, 4/4) held sync against the DAW over its full ~17 bars,
34 seconds. Two things follow. The reciprocal factor is confirmed to roughly +/-0.4%
- a 1/16 beat slip over that span would be about 0.37% - putting the CIA tick rate
near 977-984kHz, comfortably clear of both 1000000 and the SID's 1020000. And the
drift is not merely small but *not accumulating*, which rules out missed events or
IRQ overrun as well as a wrong constant.

Still unmeasured: PAL, which has no hardware here to test on, and a long run at 960
PPQN where the rounding matters most.

## DAC channel level and pan

Each audio DMA channel has two volume registers: its **own side** at
`$D729 + channel * 16`, and the **opposite side** at `$D71C + channel`.

    CC 7   sets the channel volume   (BEN_DCHN_DATA::vol)
    CC 10  sets the pan              (BEN_DCHN_DATA::pan, 64 = centre)

`_benitoSetDACLvl` recomputes both registers from those two values on a note
on, on either CC, and at init:

    gain = (vol * valBenSinT0[amount]) >> 7

`valBenSinT0` is a quarter sine, so the pan is **constant power** - a sweep holds
level within 0.05dB instead of dipping 3dB across centre. Because
`cos(x) = sin(127 - x)` one 128 byte table serves both sides, and it sits in front
of the multiply that was already there, so the cost is the table plus two indexed
loads and no extra arithmetic. The lookup goes through `.Y`; `.X` holds the channel
throughout and is needed for `valBenDSid0` and `$D71C`.

The `>> 7` divides by 128 where 127 is meant, worth about 0.8% - well inside a
single register step. Both inputs are masked to 7 bits, so a malformed CC cannot
push a register into the range where the hardware misbehaves.

Only the MSB controllers are handled. MIDI does define CC 42 as the pan LSB and
CC 39 as the volume LSB, but nothing sends them and the extra resolution has
nowhere to go.

### Levels and the L, L, R, R wiring

The DAC channels are wired **L, L, R, R**, measured on all four voices. The
Amiga convention would be **L, R, R, L**, and the opposite-side volume register
is how that gets corrected.

`valBenDSid0` records the wiring and `valBenDPan0` the power-on pan. Because the
code decides which register is "own" from the wiring table, **a panned channel
lands in the same place regardless of how it is wired** - pan 0 is hard left on
every channel. The wiring only shows through when nothing sets a pan.

**That table has been wrong twice**, and the way it survives is worth keeping.
A wrong entry swaps that channel's two sides - a hard left arriving hard right
- and affects nothing else, because everything downstream trusts the table.

It survives because the sentence above is a double-edged one: a correct wiring
table makes pan land correctly regardless of wiring, and centre pan makes an
*incorrect* one inaudible too. All four channels power up at centre, where the
two gains are within a step of each other. Only something that actually pans
shows it - `demo1` puts the hats at CC 10 = 80.

And because a channel reports only on **its own** entry, a fixture has to drive
all four or it is not a wiring test. `test/pan1.mma` drives MIDI channels 12 and
13 - voices 0 and 1 - and cannot separate `L, L, R, R` from `L, R, L, R` at all,
since those differ on voices 1 and 2. **`tools/mkpancheck.py`** walks each voice
alone, hard left then hard right, at a different pitch each so a silent voice
cannot pass as a quiet one, and finishes with a slow sweep for the question in
the next paragraph. See `HISTORY.md` for how the table came to be wrong the
second time; the short version is that a difference between two candidate
tables got written down as though it were a measurement.

**The pan is constant power**, not a linear crossfade: `valBenSinT0` gives the
two sides as sin and cos of the position, so centre sits about 3dB below a hard
pan rather than 6dB, and a sweep crosses the middle without dipping. The table
sits in front of a multiply that was already there, so it costs nothing.

The power-on default is centre on all four, which is the General MIDI default and
makes the wiring invisible. Setting `valBenDPan0` to `$00, $7F, $7F, $00` gives
Amiga style hard panning instead. Note this **changes previous behaviour**: DAC
channels used to sit hard on their wired side at volume 64.

**Register range.** The volume registers take up to `$FF`, but anything much above
`$7F` misbehaves on the MEGA65, and `$40` is the Amiga nominal maximum. The
arithmetic tops out at 126 with volume at 127, and at 99 with the default volume
of 100.

**That default was 64 until the OPL started reading the same array.** 64 is the
Amiga nominal full volume - a register habit, from when the DAC was the only
thing reading `valBenVol0`. On the OPL the value becomes an *attenuation*, where
64 is 11 TL steps and would have put every FM note 8.25dB down before anyone
asked for it. So `VAL_BEN_CHVOLDEF` is 100, which is what General MIDI says CC 7
holds when nobody has sent one, and the array holds what MIDI means rather than
what one device's register wanted. **The DAC is about 4dB louder for it** - still
inside the headroom the old number was protecting, but any level balance measured
before this is stale.

### SID output assignment - resolved

The four SIDs are wired **R, R, L, L**, which is why MIDI channel 0 comes out
on the right. Nothing is broken; the assignment is simply not the L, R, L, R
that was assumed, and not the Amiga-like arrangement anyone would expect. It is
also not the DAC's `L, L, R, R` - the two devices were wired independently and
there is no reason for them to agree.

Unlike the DAC channels, there is no per-channel "other side" volume to correct
it with - `$D71C` has no SID equivalent. **Panning the SIDs means going through
the mixer coefficients**, which is a bigger job and is deliberately left for
later.

The MEGA65 mixer sums nine sources at 16 bit, and its clipping had to be
reworked into saturation during development. Treat it as territory to enter
deliberately rather than in passing.

This is also why `_benitoCCChange` still only touches the first chip's filter.
The per-chip lookup is worth writing when the device config chunk arrives, since
that chunk is what makes the channel-to-chip mapping configurable - building it
twice would be waste.
