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


## Candidates, and which one it turned out to be

With two unknowns and one measurement per standard the system was
underdetermined, and three stories fitted everything then known:

| | `Fsid` | `Fcia` | |
|---|---|---|---|
| **A** | 1,000,000 | 1,000,000 | an exact synthesised megahertz |
| **B** | 1,012,500 = 40.5MHz/40 | 987,805 = 40.5MHz/41 | product within 0.015% of 10¹² |
| **C** | ~1,022,727 | ~985,248 | the SID clock not tracking the video standard |

**All three were wrong.** The answer is a single clock per standard feeding both
the SIDs and the CIAs — 982,795 on PAL and 991,258 on NTSC — and neither is any
of the guesses above. See "The finding worth reporting".

That is the point of the exercise rather than an aside: no amount of reasoning
about plausible dividers got near it, and no ear-fitted constant could have
either.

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

Both standards, measured. Every figure below is from the audio DMA, which is
timed off the fixed 40.5MHz system clock and assumes nothing about the video.

| | PAL measured | real C64 PAL | | NTSC measured | real C64 NTSC | |
|---|---|---|---|---|---|---|
| phi2 | **982,795** | 985,248 | −0.25% | **991,258** | 1,022,727 | **−3.08%** |
| frame rate | 50.081Hz | 50.125Hz | −0.09% | 59.826Hz | 59.826Hz | 0.00% |
| ticks/frame | 19624 | 19656 | −0.16% | 16569 | 17095 | −3.08% |

**The two standards are not the same clock** — they differ by 0.86%, so it does
track the video standard. PAL is very nearly right. **NTSC is 3.08% slow.**

### And the factor names the cause

Divide the measured cycles per frame by the line count:

    PAL   19624 / 312 = 62.90 cycles per raster line   (a C64 PAL is 63)
    NTSC  16569 / 263 = 63.00 cycles per raster line   (a C64 NTSC is 65)

**NTSC is running a 63-cycle line.** The frame rate is exactly right, the line
count is exactly right, and the line is two cycles short — so phi2 comes out
short by the same ratio:

    63 / 65                       = 0.969231
    991258 / 1022727 (measured)   = 0.969230

That is not an approximation, it is the same number. On PAL, where 63 *is* the
correct line length, the error nearly vanishes.

**So: the NTSC core appears to use PAL's raster line length.** Anything relying
on NTSC phi2 — CIA timers, SID pitch, C64 NTSC software generally — runs 3.08%
slow. That is a single-cause, specific, reproducible claim, and it is the thing
worth taking to the MEGA65 team. None of the figures that started this
investigation could have isolated it.

The residual 0.16% on PAL is not explained. It is small, it is consistent across
runs, and it is a fifth of the NTSC error — worth mentioning and not worth
guessing about.

### What the report showed

```
                     PAL       NTSC
  CIA TICKS/FRAME 1  19624     16569
  CIA TICKS/FRAME 2  19624     16569     identical, both standards
  VAL-BEN-CIA...CS   982795    991258    the paste line, from the DMA
  VAL-BEN-SID...CS   982795    991258    Fsid = Fcia on both
  OSC 3 WRAPS        128       128       readback works on both
  FCIA FROM RASTER   981225    993146    assumes 50.000 / 59.940
  FCIA DMA AT 8X     982789    991259    6 and 1 apart - clocked, not gated
  FRAMES/SEC X1000   50081     59826     measured, not assumed
```

Every internal check passed on both standards: the two raster runs identical, the
two DMA runs at rates eight times apart agreeing to 0.0006%, oscillator 3 working,
and `Fsid` equal to `Fcia` — one clock feeds both the SIDs and the CIAs, on each
standard separately.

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

## The audio DMA is the reference, in the end

It was ruled out twice and reinstated, which is worth recording because both
objections were real and both turned out to be answerable.

1. **It is not unbound from the CPU.** It takes the bus to fetch, it blocks the
   CPU while it does, and it has its own yielding rules. If its rate accumulator
   advanced on fetches rather than on the clock, the play pointer would not be a
   timebase at all. Bandwidth was never the worry — 4,046 bytes a second against
   a 40.5MHz memory system is about 0.01% of cycles. *Gating* was.

   **Settled by measurement.** The same span at eight times the rate returned
   991259 against 991258 on NTSC, and 982789 against 982795 on PAL. The
   accumulator is clocked.

2. **The play pointer read `$05C295` when the channel had been pointed at
   `$030000`.** `$D72B` came back `$C2`, so both threshold waits fell through in
   four microseconds and the span measured 4 CIA ticks.

   **That was our bug, not the core's.** `$D721-$D723` is the *restart* address —
   where a looping channel goes back to — and the play offset is `$D72A-$D72C`,
   which must be written separately. `_benitoNoteOn` does exactly that; the
   harness did not, so the channel carried on from wherever the last sample had
   left it.

So the DMA carries the paste line, because it is timed off the fixed 40.5MHz
system clock and assumes nothing about the video. The raster remains as the
cross-check and as the only reference available on a core with no readable play
pointer — and it is what `CIA TICKS/FRAME` comes from, which is the one figure
that assumes nothing at all.

**If the two ever disagree, suspect the DMA**, because the raster has no bus in
its path. On NTSC they disagreed by exactly the frame-rate error, which is how
the frame rate came to be measured rather than assumed.

## Current values

`VAL_BEN_SIDPALCS`, `VAL_BEN_SIDNTSCS`, `VAL_BEN_CIAPALCS`, `VAL_BEN_CIANTSCS`
in `src/benito.s`. **All four are measured.**

| | SID | CIA |
|---|---|---|
| PAL | 982,795 | 982,795 |
| NTSC | 1,020,785 | 1,020,785 |

Equal within each standard because `Fsid` and `Fcia` measured equal — one clock
feeds both — but they are still **four constants and must stay that way**. That
they happen to match is a fact about this hardware, not a licence to merge them.

The NTSC pair is the **newer core's** figure. The older core measured 991,258,
and everything below this point was written against it — see [the core version
matters](#the-core-version-matters-and-it-is-already-fixed), which is where that
3.08% went. Swap back to that core and these two go back with it.

What they replaced, and what that cost:

| | old | measured | error |
|---|---|---|---|
| PAL SID | 1,019,775 | 982,795 | 64 cents flat |
| PAL CIA | 980,608 | 982,795 | 0.22% fast |
| NTSC SID | 1,010,963 | 991,258 | 34 cents flat |
| NTSC CIA | 989,156 | 991,258 | 0.21% fast |

Both standards show the same signature: the tempo close, the tuning well out. One
knob was being turned until the drift sounded right, and the pitch was silently
absorbing the rest — which is exactly what a single constant used two ways
forces, and exactly what splitting them was for.

## The core version matters, and it is already fixed

Everything above was measured on one core. A **newer core** was then tried, and
NTSC came back different:

| NTSC | older core | newer core | real C64 NTSC |
|---|---|---|---|
| phi2 | 991,258 (−3.08%) | **1,020,785 (−0.19%)** | 1,022,727 |

**The short raster line is fixed in the newer core.** The 63-cycle line that made
NTSC phi2 exactly 63/65 of the C64 rate is gone, and NTSC now lands within 0.19%
— the same order as PAL.

So the finding is real but **historical**, and that changes what is worth saying
to anyone: not "NTSC is broken" but "NTSC phi2 was 3.08% low on core *X* and is
correct on core *Y*". If it is worth reporting at all it is as a confirmation,
with the 63/65 factor as the diagnosis of what the old behaviour was.

**The practical consequence is bigger than the historical one: these constants
are per core.** Changing core changes the clock by up to 3%, which is half a
semitone of tuning and three seconds a minute of drift. Press HELP after a core
update and re-read them.

### Two things broke on the newer core

**The raster reference failed.** Two runs returned 17226 and then **23** — twenty
three CIA ticks across four hundred frames, which is every frame wait falling
through in microseconds. `$D011` bit 7 is not behaving as raster bit 8 on that
core.

The failure itself was fair enough. What was not is that it went on to produce an
`Fcia` of 1387 and a frame rate of 44,381,956, both of which *look* like numbers.
The harness now requires the two raster runs to agree within two ticks and a
frame to be at least 256 ticks long; failing that, everything derived from the
raster reads **0**, and the DMA — which needs none of it — carries on unaffected.

**And the SID readback disagrees.** Oscillator 3 reported `Fsid` = 1,244,377
against a CIA of 1,020,785 — a ratio of **1.219**, three and a half semitones,
where every other measurement gave exactly 1.000000.

That is not a small discrepancy and it is not settled. Either the SID really does
run a fifth faster than the CIA on that core, or `$D41B` behaves differently on it
and the reading is worthless. `VAL_BEN_SIDNTSCS` is set equal to the CIA figure,
which is the hypothesis that held everywhere else — and it is self-testing,
because if it is wrong the notes are three and a half semitones out and nobody
could possibly miss it.

## What to report to the MEGA65 team

Only if it is still useful, and as history rather than a bug report:

**On the older core, NTSC phi2 was 3.08% low, and the factor was 63/65.**

    measured NTSC phi2   991,258
    real C64 NTSC        1,022,727
    ratio                0.969230
    63 / 65              0.969231

The NTSC frame rate was exactly right at 59.826Hz and the line count exactly
right at 263, but the raster line was **63 cycles instead of 65** — PAL's line
length. PAL, where 63 is correct, came out within 0.25%. **A newer core measures
1,020,785, so this is already fixed.**

How it was measured, in case it is questioned:

- Two independent references — the video raster and the audio DMA play pointer —
  the latter timed off the fixed 40.5MHz system clock and assuming nothing about
  the video.
- Each repeated, and repeating exactly: 16569 twice on NTSC, 19624 twice on PAL.
- The DMA run repeated at eight times the rate to rule out bus-contention
  gating: 1 apart in a million on NTSC, 6 on PAL, 17 on the newer core.
- The frame rate derived rather than assumed, landing on 59.826Hz — the C64 NTSC
  rate on the nose, which also corroborates the 40.5MHz figure the DMA rests on.

**The figures that started this should be disregarded.** PAL 1019775 and NTSC
1010963 came from a formula that forces `Fsid × Fcia = 10¹²`, so they could not
distinguish a hardware fault from the arithmetic that produced them.

Two things remain unexplained and are recorded rather than guessed at: a
consistent **0.16% on PAL**, and the newer core's **1.219 SID-to-CIA ratio**.

## The one rule

**Never fold these back into one constant.** If a future change makes them look
equal, that is a coincidence of the dividers, not a reason to merge them. The
merge is what hid a 3.5% error in plain sight, and it is what made every
calibration ambiguous for as long as it lasted.
