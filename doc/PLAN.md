# Plan

**Actionable items only.** Anything finished, withdrawn or merely interesting
lives in `HISTORY.md`. If an entry here stops being something somebody could
pick up and do, it belongs there instead.

Reference docs: `STRUCTURE.md` (the engine as built), `DEVICEMAP.md` (the
channel map), `CLOCKS.md` (the SID clock), `DELIA.md` (the wire format),
`FORTESTERS.md` (what a tester can drive).

---

## Waiting on hardware

Cheap to clear and worth clearing first, because each one is a thing currently
believed rather than known.

| | what to listen for |
|---|---|
| `demo1`, after the wiring fix | the hats sit at CC 10 = 80. Before the fix they came out on the wrong side of centre on two of the four DAC channels |
| `test/pulse1`, `test/wave1` | never heard on hardware at all. The pulse table and the wave table Delay are both built and both unverified by ear |
| `test/env1`, `test/svol1` | the controllers themselves are verified; these fixtures are not |
| `EDIT BEGIN`, and the `.mid` load route | never exercised on hardware |

## 1. Portamento, both engines

The last row of the effects table, and the only one still open. There is no
portamento anywhere - for SID either, not just the sample channels.

Worth taking as one job, because both ends need the same three things: a target
pitch, a current pitch, and a step to walk one to the other. SID has the easier
end, since it already rewrites its frequency registers continuously for vibrato
and the wave tables. On the DAC side it is a **third source feeding
`_benitoDACRate`**, alongside bend and vibrato, and composes with them the same
way - they all reduce to a pitch offset in 256ths of a semitone applied before
the rate is rebuilt.

- **CC 5 is a STEP SIZE, not a time.** Tempo locked, tracker style: the glide
  lasts however long that takes at the current tempo.
- **CC 65** is the on/off switch.
- Neither is handled today.

That reading is **provisional** and to be revisited on beta feedback rather
than on argument. It is which counter a step hangs off, so it is not hard to
change.

Being tempo locked makes portamento the cheapest of the three effects: there is
no time to work out, no accumulator, no fixed clock and no division. It steps
once per table tick.

### What runs on what clock

| | clock | why |
|---|---|---|
| wave and pulse tables | tempo, 128th | timbre is part of the rhythm |
| **portamento** | **tempo, tracker style** | a glide per row is a real musical idiom, and consistent with the tables |
| pitch bend | fixed time, ~200Hz | a performance control off a wheel; stepping is audible |
| vibrato, CC 1 | fixed time, ~200Hz | `STRUCTURE.md` forbids tempo locking it |

The two fixed-time rows are settled and built. Portamento is the row still to
do, and its placement in this table is the decision above.

## 2. Rene should be configurable

If applications are to embed Rene, they need to trim what they do not use.
There are five build switches today - `DEF_RENE_USEMINI`, `DEF_RENE_IRQDBG`,
`DEF_DELIA_USEDHCP`, `DEF_NIG_FLIPSVC`, `DEF_SND_USEALARM` - and they exist
because somebody needed each one, not as a policy.

| knob | why an embedder wants it |
|---|---|
| `SIZ_SND_CHUNK` | `$1000` is the measured sweet spot up to ~11kHz, but a player that never exceeds that can take the 24K back |
| sample support at all | a game with no sample patches should not carry `sandy` or the rings |
| the display | Rene draws every pass; an embedded player wants none of it and the CPU back |
| the disk loader | a game that links its bank in does not need `bigglesworth`/`minime` |
| number of DAC channels | four rings is 32K; two is 16K |
| number of SID chips | not every machine or every score wants four |

The display knob is the least obvious and possibly the largest: unconditional
work on a path that runs constantly, where an embedded player wants the frame
back for the game.

None of it is hard - it is `.if` around things that are already separate
modules. The value is that it makes "use the engine in an application" a
supported thing rather than a fork.

## 3. Staging layout - alignment and loop expansion

Two changes that belong together: both decide where a sample sits in the
staging area, and **both are the loaders' job** - `felicity` for the disk route
and `scott` for SysEx - rather than `sandy`'s. `sandy` should be able to assume
it, not arrange it.

**Align each sample to a ring chunk boundary.** `SIZ_SND_CHUNK`, not a literal
`$1000`: the chunk size is one of the Rene knobs above, so writing the number
down here would hard-code a configuration into the loaders.

64K is a multiple of 4K, so an aligned chunk-sized read can never cross a bank
boundary - which removes the question of whether an F018 job carries into the
next bank or wraps inside the current one, rather than having to answer it.
Samples over 64KB cross bank boundaries constantly, so it stops being
theoretical. It does not cover the read after a loop rewind, which starts at
`lpsrc` and is unaligned.

**A bank does not have to know the target's chunk size.** Align and expand to
the LARGEST chunk any configuration uses, and every smaller one is satisfied
for free - alignment to 4K is alignment to 1K, and a loop expanded to fill 4K
more than fills 1K. So this stays a property of the file rather than becoming a
compatibility matrix.

**Expand a short loop up to at least a chunk.** Not small SAMPLES - one under a
ring is already resident, copied once, played by the hardware and optimal as it
stands. It is short LOOPS on long samples that cost: a sustained instrument
with a brief sustain loop streams, and every refill runs the doubling path at
about nine jobs. Store the loop repeated until it reaches a chunk and multiply
`llen` to match, and each refill becomes one. The audio is identical - a loop
is a loop however many copies are kept.

`_sandyDouble` stays either way. It is what covers a loop the loader did not
expand - a bank built by an older tool, or one whose loop has data after it -
and it was model-checked byte for byte against the ideal stream for lengths 1
to 599. Expansion makes it rare, not unnecessary.

## 4. The load routines

**Bound on buffer size, and do small loop unrolling.** Both currently absent.

## 5. Block the disk loader's writes into attic

`felicity` reads a byte from the card and writes it through a 32-bit indirect,
one at a time, and attic is slower than main memory. 317KB of that is the
longest load this has ever done.

Buffering and DMAing the block - the way `sandy` already moves 4K at a time -
is the fix **if it proves slow enough to matter**. Measure before writing it.

## 6. `sandyShow` is dead code

The routine survives; nothing calls it. Remove it, or make it a proper panel.

If it becomes a panel, CTL can return as a column - `$D720` reads back after
all, so the reason it was dropped was false. RAT keeps its place on its own
merits rather than because CTL was useless.

## 7. Delia - a live channel page, F5

Channel patch, trigger and expression levels, on a second page.

The point of it is that it answers the same question as InsDesigner's
`BlockedBy` diagnostic from the opposite end: the editor says what the map
*should* do, and this would say what it is actually doing with real data
arriving. Between them, a map that behaves unexpectedly stops being a mystery.

The MODE column is a free choice - `flgSndWhole0` answers "is a whole resident
sample in this ring", `$D720` bit 7 answers "is the DMA enabled right now", and
both work. Which is wanted depends on what the panel is for.

## 8. Delia - headless mode, F7

Turn the status display off. **Only the DRAWING goes:** the millisecond tick
has to keep running whatever happens, because the AppleMIDI session clock is
derived from it and a peer notices drift long before an ear would. So it is
`_deliaRefresh` that gets gated, not the IRQ.

Most rows already guard on change - `valDelShown`, `valDelSess` and the rest -
so the saving is mostly `_deliaEthRegs`, which reads the controller
unconditionally every pass.

## 9. OPL2 support

The MEGA65's FM chip, as a third patch type beside voice and sample.

**The blocker is authoring the patch data**, not the format. An FM patch is a
much larger and more structured thing than an ADSR plus a wave table.

The format is already ready for it: `benitoAcceptPBPage` dispatches on the
descriptor's **type** byte (`$10` voice, `$20` sample), and every patch carries
a **page** number, so an FM type at `$30` spread over several pages fits
without a format change. The device map's class nibble already has a value for
it, so an OPL channel is just another entry in the same table.

## Unconfirmed: the InsDesigner drum map

Entries were being lost from a large drum map. Three causes of silent
duplicate collapse were found and fixed (`df872de`), but M3wP could not tell
afterwards whether the original symptom was one of them - the map reloaded
correctly, so there was nothing left to reproduce against.

**Two things make the next occurrence conclusive rather than another
hypothesis:**

- **The duplicate warning.** `SaveMap` now raises a dialog naming how many
  rows it dropped. If entries vanish and no warning appeared, the loss is not
  in `SaveMap` and the search moves to `LoadMap`.
- **The order the grid opens in.** `Drums` is kept sorted by note on every
  path that writes it, so a freshly opened dialog is always in note order.
  Rows in entry order are normal only *during* an edit, where appended rows go
  on the end. Out of order **before touching anything** means the grid is not
  what `LoadMap` just wrote - which is a different fault from any of the
  three fixed, and the one the original report may actually have been.

Keep a copy of the `.syx` before and after the next big drum map edit. It
decodes to the exact entry list, so it settles saved-versus-displayed without
depending on what anyone remembers seeing.

## Loose ends

- **Written permission from the tcpipstack author.** Emailed, no reply yet.
  `LICENSE` currently states it as settled, which it is not.
- **InsDesigner is the primary authoring tool, not the command line.** The
  `mkbank.py` CLI exists for scripted fixtures and for tests; a bank being
  written for a piece is authored in the GUI, because the wave and pulse table
  shapes are the thing being judged and they are only visible there. Weigh
  InsDesigner bugs accordingly - they sit on the critical path, and the drum
  map fault above is the kind that costs real work.
