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


## Measuring it properly

`quincyCalibrate` — press **`c`** on the main screen with nothing playing. About
28 seconds. It prints the constants to paste, not raw frequencies.

It reports **three** numbers for the CIA, and the reason is the audio DMA.

### The audio DMA is a suspect reference

It is clocked from the fixed 40.5MHz system clock and is independent of PAL and
NTSC, so its play pointer at `$D72A-$D72C` looks like a stopwatch. But the audio
DMA is **not unbound from the CPU**: it takes the bus to fetch, it blocks the CPU
while it does, and it has its own yielding rules. Whether the pointer advances on
the clock or only when a fetch actually lands is an implementation question, and
if it is the latter the pointer is not a timebase at all.

Bandwidth is not the worry — the slow run fetches about 4,046 bytes a second
against a 40.5MHz memory system, roughly 0.01% of cycles. **Gating** is the
worry.

So the DMA measurement runs **twice, at rates eight times apart** (1676 and
13400). Eight times the fetches is eight times the chance to be delayed:

- **The two agree** → the rate accumulator is clocked, the pointer is a
  stopwatch, and the DMA figure stands.
- **They disagree** → it is gated, and the entire DMA reference is thrown out.

### The reference with no bus in it

The third number is **CIA ticks per video frame**, taken off the raster's bit 8,
which rises exactly once per frame on both standards. Nothing in that path is
arbitrated against memory — video timing is pinned by what a display will accept.

It is reported *per frame* rather than as a frequency so that it assumes nothing
about the frame rate. And it separates every candidate on its own:

| `Fcia` | ticks/frame at PAL 50Hz | at NTSC 59.94Hz |
|---|---|---|
| 985,248 (C64 PAL) | 19705 | 16437 |
| 987,805 (40.5MHz/41) | 19756 | 16480 |
| 1,000,000 | 20000 | 16683 |
| 1,012,500 (40.5MHz/40) | 20250 | 16892 |
| 1,022,727 (C64 NTSC) | 20455 | 17063 |

Fifty ticks apart at the closest, against a measurement good to a tick or two.

### The SID side

Oscillator 3 readback at `$D41B`: a sawtooth on voice 3 with the **gate shut**,
so nothing is audible while the oscillator free-runs, and the accumulator's wraps
are counted against the CIA. If the core does not implement the readback the wait
times out and the harness says so rather than printing a number that means
nothing.

The fallback if it does not is beat counting — a DAC tone at exactly 440Hz
against a SID note computed for 440Hz, counting beats over a timed window. One
beat in ten seconds is 0.023%.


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
