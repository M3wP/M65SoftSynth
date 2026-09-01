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
cores and board revisions. **Report all seven numbers**, plus which core and
which video standard.

```
CLOCK TEST - NTSC. REPORT ALL SEVEN NUMBERS.
  CIA TICKS/FRAME 1       16569
  CIA TICKS/FRAME 2       16569
  VAL-BEN-CIANTSCS       993146
  VAL-BEN-SIDNTSCS       ??????
  OSC 3 WRAPS               128
  DMA PTR READS         ??????
  DMA PTR MOVED         ??????
```

### Reading it

**`CIA TICKS/FRAME 1` and `2`** are the measurement, run twice. **They should be
identical, or differ by one.** That is the whole claim that anything else on the
screen is worth reading — a diagnostic that does not repeat is measuring the
wrong thing, and the tool this replaced never did repeat.

This number assumes nothing at all, which is why it is reported. Everything below
it is derived.

**`VAL-BEN-CIA…CS`** is ticks/frame times the frame rate, and is the line to
paste into `src/benito.s`. The label names the constant outright so there is
nothing to work out.

**`VAL-BEN-SID…CS`** likewise, and **`OSC 3 WRAPS`** says whether to believe it:

| wraps | |
|---|---|
| **128** | the readback works and the SID figure is real |
| **0** | this core has no oscillator 3 readback. The SID line is meaningless — use the beat method below |

**`DMA PTR READS` and `DMA PTR MOVED`** are not a measurement, they are a
question about the core. `MOVED` is how far `$D72A-$D72C` advanced over ten
frames with a channel running at about 4,046 bytes a second, so **roughly 675**
is a working pointer and **0** is a pointer that does not read back.

On the NTSC hardware this was developed against, `READS` came back high enough
that a wait for it fell through instantly — which is why the raster is the
reference and the DMA is only probed. If someone's core reports a sensible
`MOVED`, that is worth knowing.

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

**The measured NTSC figure was 16569**, which is none of them. At 59.94Hz that is
`Fcia` ≈ 993,146.

## The one assumption left

Converting ticks/frame to hertz needs the **frame rate**, and that is the only
thing in here not measured. The constants assume the display standards, 50.000
and 59.940.

If a core runs C64 raster timing instead — 50.125 and 59.826 — then `Fcia` reads
**high by 0.25% on PAL and 0.19% on NTSC**. Nobody needs to re-run anything to
correct for that: ticks/frame is on the screen and `Fcia` is a plain multiply
away from it.

That is why ticks/frame is reported first and the derived figure second.

## Why the audio DMA is not the reference

It looked like the obvious one — clocked from the fixed 40.5MHz system clock,
independent of PAL and NTSC — and it was, for two commits. Two objections killed
it, in order of severity:

1. **It is not unbound from the CPU.** It takes the bus to fetch, it blocks the
   CPU while it does, and it has its own yielding rules. If its rate accumulator
   advances on fetches rather than on the clock, the play pointer is not a
   timebase. Bandwidth was never the worry — 4,046 bytes a second against a
   40.5MHz memory system is about 0.01% of cycles. *Gating* was.
2. **`$D72A-$D72C` does not read back as a play pointer.** On hardware `$D72B`
   came back high enough that both threshold waits fell through in four
   microseconds. The span measured 4 CIA ticks, `Fcia` computed to zero, and the
   SID figure was zero only because it is derived from `Fcia`.

The second one is decisive and cost a run to find, which is why the probe now
prints what the pointer reads instead of quietly depending on it.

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
