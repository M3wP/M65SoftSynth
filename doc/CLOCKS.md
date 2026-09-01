# The two clocks

The SID oscillator clock and the CIA tick rate are **two different things**. They
were one constant for a long time, and that cost months of chasing a tuning and
tempo error that could not be fixed because it could not be expressed.

Read this before touching `VAL_BEN_SID*CS` or `VAL_BEN_CIA*CS`.


## Why one constant could not work

Two places use a clock, and they use it in opposite senses:

| where | what it computes | correct only when |
|---|---|---|
| `_benitoCalcSIDFreq` | `Fn = Fout × 2²⁴ / C` | `C = Fsid` |
| `reneSetTimer` | `ticks = µs × Fcia / 10⁶` | `C = Fcia` |

The second one used to read `ticks = µs × 10⁶ / C` — the **reciprocal**. With one
constant `C` serving both, the pair is self-consistent only when

    Fsid × Fcia = 10¹²

and nothing whatsoever makes that true. It is not a law, it is a coincidence of
this board's divider choices, and it happens to hold to within a fraction of a
percent, which is exactly what made it so hard to see.

The practical consequence is what matters: **raising `C` flattens the pitch and
speeds up the tempo at the same time.** So a single knob appears to fix both
symptoms at once. It cannot tell you whether it fixed both or traded one against
the other, and afterwards there is no way to recover which.


## How that misled us

Calibrating by ear against a PC synth over a 1:26 file moved the PAL constant
from 985248 to 1019775, and NTSC hardware gave 1010963. PAL above NTSC looked
alarming enough to be raised as a possible fault in the MEGA65 core.

It was not evidence of one. Split each fitted constant into the pair it implies:

| | `Fsid` = C | `Fcia` = 10¹²/C |
|---|---|---|
| PAL, fitted 1019775 | 1,019,775 | 980,608 |
| NTSC, fitted 1010963 | 1,010,963 | 989,156 |

Those two columns are **not two measurements.** They are one number wearing two
hats, so a fitting error of *x*% necessarily shows as +*x*% in one column and
−*x*% in the other, whatever centre you compare against. Pick 40.5MHz/40 and
40.5MHz/41 as the centres and the residuals are +0.72/−0.73 and −0.15/+0.14; pick
1,000,000 for both and they are ±1.98 and ±1.10. Both fit equally well, because
the structure is an artefact of the arithmetic and not a property of the board.

So PAL was never "higher than NTSC". Two standards were fitted to one shared
value from opposite sides, by about ±0.7% — and 0.7% is 0.6s of drift across
1:26, or 12 cents of pitch. Both sit right at the edge of what an ear settles.

**The circularity had been written down as a finding.** STRUCTURE.md said "the
CIAs tick near 980kHz while the SIDs run at 1020000Hz. They are different rates."
But `10¹² / 1020000 = 980392.16`. That number was never measured. It is the
reciprocal restated — and the page then said *"Do not 'correct' the timer to
`clock / 1000000`"*, which is precisely the correction that was needed.


## Candidates

With two unknowns and one measurement per standard the system is
underdetermined, and at least three stories fit everything observed:

| | `Fsid` | `Fcia` | |
|---|---|---|---|
| **A** | 1,000,000 | 1,000,000 | an exact synthesised megahertz. Would make the old reciprocal form *exactly* right, which would explain why it always seemed to work |
| **B** | 1,012,500 = 40.5MHz/40 | 987,805 = 40.5MHz/41 | product is 1.00015×10¹², so the coincidence holds to 0.015% |
| **C** | ~1,022,727 | ~985,248 | the SID clock not tracking the video standard. This *would* be a core fault |

**A** and **B** mean there is nothing wrong with the hardware at all. Only **C**
is worth an engineer's time, and no ear-fitted number can distinguish them.


## Running the test

**Press HELP on the main screen, with nothing playing.** About 25 seconds. It
needs no file loaded and changes nothing — the player's timer is handed straight
back afterwards.

(`c` does the same thing, as a fallback in case HELP reports a different code on
some keyboard mapping. If HELP does nothing, try `c` and please say so.)

**It clears the screen and keeps it.** Eight lines of report do not fit politely
beside the player's display on 25 rows, so the test takes the screen and leaves
the result there to be read or photographed. Loading or playing something redraws
it.

Anyone with a MEGA65 can run it, and the results are worth collecting across
cores and board revisions. **Report all eight numbers**, plus which core and
which video standard.

```
CLOCK TEST - NTSC. REPORT ALL EIGHT NUMBERS.

  CIA TICKS/FRAME 1       16569
  CIA TICKS/FRAME 2       16569
  VAL-BEN-CIANTSCS       993146
  VAL-BEN-SIDNTSCS       993146
  OSC 3 WRAPS               128
  FCIA FROM DMA          ??????
  FCIA DMA AT 8X         ??????
  FRAMES/SEC X1000        ?????
```

### Reading it

**`CIA TICKS/FRAME 1` and `2`** are the measurement, run twice. **They should be
identical, or differ by one.** That is the whole claim that anything else on the
screen is worth reading — a diagnostic that does not repeat is measuring the
wrong thing, and the tool this replaced never did repeat.

This number assumes nothing at all. Everything else is derived from it.

**`VAL-BEN-CIA…CS`** is ticks/frame times the frame rate, and is the line to
paste into `src/benito.s`. The label names the constant outright so there is
nothing to work out.

**`VAL-BEN-SID…CS`** likewise, and **`OSC 3 WRAPS`** says whether to believe it:

| wraps | |
|---|---|
| **128** | the readback works and the SID figure is real |
| **0** | this core has no oscillator 3 readback. The SID line is meaningless — use the beat method below |

**`FCIA FROM DMA`** is the same quantity measured a completely different way —
timed against the audio DMA's play pointer, which runs off the fixed 40.5MHz
system clock and therefore assumes **no frame rate at all**. It should agree with
`VAL-BEN-CIA…CS`. A **0** means this core does not expose a usable play pointer,
and the raster figure stands alone.

**`FCIA DMA AT 8X`** is that same measurement over the same 32768 bytes at eight
times the rate — one second instead of eight, and eight times the fetches. It
answers the one remaining doubt about the DMA: it takes the bus, blocks the CPU
and has its own yielding rules, so its pointer is only a timebase if the rate
accumulator is **clocked** rather than advanced when a fetch lands.

| | |
|---|---|
| **matches `FCIA FROM DMA`** | the accumulator is clocked; the pointer is a genuine stopwatch |
| **differs** | it is gated on bus access, and the DMA figure should be discarded in favour of the raster |

**`FRAMES/SEC X1000`** is the payoff: the DMA's `Fcia` divided by the raster's
ticks/frame. That is the video frame rate **measured**, not assumed.

| | |
|---|---|
| **50000** or **59940** | the display standards hold, and the constants above can be pasted as they are |
| **50125** or **59826** | this core runs C64 raster timing; scale the `Fcia` line by this over the standard |
| anything else | interesting, and worth reporting on its own |
| **0** | the DMA pointer was unavailable, so this could not be worked out |

### What the numbers mean

| `Fcia` | ticks/frame at PAL 50Hz | at NTSC 59.94Hz |
|---|---|---|
| 985,248 (C64 PAL) | 19705 | 16437 |
| 987,805 (40.5MHz/41) | 19756 | 16480 |
| 1,000,000 | 20000 | 16683 |
| 1,012,500 (40.5MHz/40) | 20250 | 16892 |
| 1,022,727 (C64 NTSC) | 20455 | 17063 |

Fifty ticks apart at the closest, against a measurement good to a tick or two —
so ticks/frame alone picks between the candidates.

## What NTSC hardware actually said

```
  CIA TICKS/FRAME 1       16569
  CIA TICKS/FRAME 2       16569
  VAL-BEN-CIANTSCS       993146      (raster, assuming 59.94Hz)
  VAL-BEN-SIDNTSCS       993146
  OSC 3 WRAPS               128
  FCIA FROM DMA          991258
  FCIA DMA AT 8X         991259
  FRAMES/SEC X1000        59826
```

The report has since been rearranged so that the paste line carries the DMA
figure and the raster figure is labelled as the cross-check it is. On that run
the two top lines still showed 993146, which was the one number on screen known
to be wrong.

**It repeats exactly.** 16569 twice.

**The oscillator 3 readback works** — 128 wraps — so the SID figure is a real
measurement and not a fallback.

**The two clocks are the same.** `Fsid / Fcia` came out 1.000000, which the 16.16
arithmetic resolves to 0.0015%. The SIDs and the CIAs on this board run off one
rate.

**The audio DMA is not gated.** The two DMA runs returned **991258 and 991259**
at rates eight times apart — one apart in a million, 0.0001%. Its rate
accumulator is clocked, so the play pointer is a genuine stopwatch and the figure
owes nothing to the video timing. That retires the original objection to using
it, and it is why the DMA is now the reference and the raster the cross-check.

**And the frame rate measured 59826**, which is 59.826Hz — the C64 NTSC rate
exactly. That also corroborates the DMA itself: if the 40.5MHz system clock
assumption were off by any amount, this figure would be off by the same amount
and would not have landed on a real number.

### And the two references disagreed by exactly the frame rate

The DMA said 991258. The raster said 993146 — but only because it was told to
assume 59.94Hz. The ratio is **1.001905**, and 59.94 / 59.826 is **1.001906**.

So the frame rate is not 59.94. It is the **C64 NTSC rate, 59.826Hz**, and the
DMA figure is the right one because it never assumed anything:

    991258 / 16569 = 59.8261 Hz

**`VAL_BEN_CIANTSCS` and `VAL_BEN_SIDNTSCS` are 991258.**

## The finding worth reporting

16569 cycles per frame factorises exactly one way:

    16569 = 63 x 263

Sixty-three cycles per raster line, and 263 lines. **A real NTSC C64 is 65 x 263
= 17095 cycles a frame at 1,022,727Hz.** Sixty-three is the *PAL* line length.

This core appears to use PAL's 63 cycles per line on both standards. Holding the
correct NTSC frame rate with a short line forces the master clock down:

| | cycles/line | lines | cycles/frame | frame rate | phi2 |
|---|---|---|---|---|---|
| real C64 NTSC | 65 | 263 | 17095 | 59.826Hz | 1,022,727 |
| **this core, NTSC** | **63** | **263** | **16569** | **59.826Hz** | **991,258** |

**NTSC phi2 is 3.08% low.** That is not a rounding error and it is not something
an ear-fitted constant could ever have isolated — it took two independent
references and a frame rate that had stopped being an assumption.

### The PAL prediction

If the core really does use 63 cycles a line on both standards, then PAL should
report:

    63 x 312 = 19656 ticks/frame
    19656 x 50.125Hz = 985,257 Hz

and 985,248 is the **correct** C64 PAL rate. So **PAL would be right and only
NTSC wrong** — which is exactly the shape you would expect if one line-length
constant were being used for both.

That is a prediction, not a result. Running the test on a PAL core settles it,
and it is the single most useful thing anyone can contribute to this question.

## The frame rate, and how it stopped being an assumption

Converting ticks/frame to hertz needs the **frame rate**, and for a while that
was the only thing in here not measured — the constants simply assumed the
display standards, 50.000 and 59.940.

It does not have to be assumed, because there is a second timebase on the board
that owes nothing to the video: the audio DMA runs off the fixed 40.5MHz system
clock. Time the same CIA against the DMA's play pointer and `Fcia` comes out with
no frame rate in it at all; divide that by the raster's ticks/frame and the frame
rate falls out as a **measurement**.

That is what `FCIA FROM DMA` and `FRAMES/SEC X1000` are.

If the DMA pointer is unavailable on some core both read 0, and the raster figure
stands on the assumed rate — with ticks/frame printed beside it, so correcting it
later is a multiply rather than a re-run.

## Why the audio DMA is not the reference

It looked like the obvious one — clocked from the fixed 40.5MHz system clock,
independent of PAL and NTSC — and it was, for two commits. Two objections killed
it, in order of severity:

1. **It is not unbound from the CPU.** It takes the bus to fetch, it blocks the
   CPU while it does, and it has its own yielding rules. If its rate accumulator
   advances on fetches rather than on the clock, the play pointer is not a
   timebase. Bandwidth was never the worry — 4,046 bytes a second against a
   40.5MHz memory system is about 0.01% of cycles. *Gating* was.
2. **The play pointer read `$05C295` when the channel had been pointed at
   `$030000`.** `$D72B` came back as `$C2`, so both threshold waits fell through
   in four microseconds, the span measured 4 CIA ticks, `Fcia` computed to zero,
   and the SID figure was zero only because it is derived from `Fcia`.

The second was **our own bug, not the core's**. `$D721-$D723` is the *restart*
address — where a looping channel goes back to — and the play offset is
`$D72A-$D72C`, which has to be written separately. `_benitoNoteOn` does exactly
that; the harness did not, so the channel carried on from wherever the last
sample had left it.

With the play offset set, the pointer advances as it should and the DMA is back
as the second reference. The first objection stands as a caution rather than a
disqualification: if the DMA figure and the raster figure ever disagree, the DMA
is the one to suspect, because the raster has no bus in its path.

The raster has neither problem: no bus arbitration anywhere in the path, and
`$D011` bit 7 rises exactly once a frame on both standards.

### If oscillator 3 readback is missing

Fall back to beat counting — a DAC tone at exactly 440Hz against a SID note
computed for 440Hz through the assumed `Fsid`, counting beats over a timed
window. One beat in ten seconds is 0.023%. Not automated yet.


## Current values, and what they are

`VAL_BEN_SIDPALCS`, `VAL_BEN_SIDNTSCS`, `VAL_BEN_CIAPALCS`, `VAL_BEN_CIANTSCS`
in `src/benito.s`.

They are seeded to reproduce **exactly** what the single constant did, so the
calibration behind 1019775 and 1010963 is not thrown away: the SID values are
those fitted constants, and the CIA values are 10¹² over them, which is what the
reciprocal formula was really using. The 16.16 timer factor comes out bit
identical on both standards — 64265 and 64825 — so splitting them changed no
behaviour at all.

**They are a starting point, not a measurement.** Run the harness and replace
them.


## Before reporting anything to the MEGA65 team

The figures that prompted the concern should be withdrawn. They were produced by
a formula that *forces* `Fsid × Fcia = 10¹²`, so they cannot distinguish a
hardware fault from the arithmetic that made them.

After the harness runs, the report either becomes a sharp question with a
measurement behind it — "the SID and CIA dividers look like /40 and /41 off
40.5MHz and neither tracks the video standard, is that intended?" — or it
disappears.

Note also that if the two DMA runs disagree with each other, that is itself worth
reporting, and has nothing to do with clocks: it would mean audio DMA timing
depends on bus contention.


## The one rule

**Never fold these back into one constant.** If a future change makes them look
equal, that is a coincidence of the dividers, not a reason to merge them. The
merge is what hid a 3.5% error in plain sight, and it is what made every
calibration ambiguous for as long as it lasted.
