# InsDesigner learns the OPL

## Context

Delia and René play FM. The engine is done — controllers, velocity, POLY with
stealing, rhythm mode, demo2 — and the `$30` patch record is implemented on
both sides. What is missing is any way to **author** an FM patch. `mkoplkit.py`
builds kits from Python literals; InsDesigner, the tool a musician actually
uses, has never heard of the OPL and carries every `$30` record through
untouched as an unknown.

So the beta ships a headline feature nobody can write a patch for.

This plan replaces the previous one (DAC pan wiring, PERKEY modulation, OPL
expression). That work is real and stays wanted — it is preserved at the end of
this file — but it was correctly judged the lower priority: those are three
bugs and a missing controller, against a whole device that cannot be used at
all.

M3wP's own framing, which sets the shape of this plan: *"I'd do InsDesigner
myself but I don't know what fields to put on the frames because I still don't
know how the OPL works entirely."* So the deliverable is not only code. It is
**the field list, with its meanings, ranges and polarity traps**, written down
well enough that the UI work can be picked up by someone who has not read the
chip's datasheet.

**Today: stage 1 only** — data structures and the round trip, no UI. Stages 2
to 5 are specified here in enough detail to be picked up cold.

## What this file is

The approved plan for the work, kept here rather than in a session scratch
file so it is findable without going looking at the universe for it. The
record map and the field tables below are durable reference material - they
describe the format and the chip, not the schedule - and they stay useful long
after the staging at the end of this file is finished with.

## Naming

The new class is **`TFMVocPatch`**, and everything else is derived from it:
`TFMOper`, `TFMRole`, the bank field `FFMVocBank`, `FrameInsDesignerFMVoc.pas`
with `TInsDesignerFMVocFrame`, `CreateNewFMVocPatch`, `ActEditFMVocNew`.

Banks are all plain `TPatchBank` in this tool — there is no `TVoiceBank` or
`TSampleBank` type — so there is no `TFMVocBank` either; the name lives on the
field.

`FUnknown` in `DModInsDesignerMain.pas` is **existing** and is not touched. It
holds records this build does not understand, which today is where every `$30`
record ends up — that is precisely what stage 1 stops.

---

## What the tool looks like now

`tools/insdesigner/` is a Lazarus/FPC app, cleanly factored. Adding a device is
a known shape:

| piece | file | today |
|---|---|---|
| patch classes | `InsDesignerTypes.pas` | `TVoicePatch` ($10), `TSamplePatch` ($20), `TDeviceMap` ($40) |
| file I/O + routing | `InsDesignerRecords.pas` | `ApplyRecords` has cases for `$40`, `$10`, `$20`; `$30` falls through to `AUnknown` |
| banks, actions, frame dispatch | `DModInsDesignerMain.pas` | `FVoiceBank`, `FSampleBank`, `FDeviceMap`, `FUnknown` |
| tree | `FormInsDesignerMain.pas` | three roots — Voices (0), Samples (1), Devices (2) |
| editors | `Frame*.pas/.lfm` | Voice, Sample, Device; base class `TInsDesignerPatchFrame` |
| harness | `inscheck.lpr` | round-trips a file through the model and reports what was lost |

The comments already anticipate this. `DModInsDesignerMain.pas:70` calls
`FUnknown` *"a reserved $30 OPL patch"*; `InsDesignerRecords.pas:151` says
carrying unknown records is *"the whole reason an OPL bank will survive a trip
through here long before there is an OPL editor."* That foresight is what makes
stage 1 additive rather than invasive.

---

## The `$30` record — the authority

Payload is **exactly 24 bytes**, one page, no continuation. Verified in three
places that agree: `BEN_OPCH_CORE` at [src/benito.s:341](src/benito.s), the
builder `opl_core()` at [tools/mkbank.py:272](tools/mkbank.py), and
`doc/OPL.md:69`. [src/benito.s:2319](src/benito.s) does
`CMP #.sizeof(BEN_OPCH_CORE) / LBNE @fail` — a short or long record is
**dropped**, not tolerated.

| offset | name | meaning | range |
|---|---|---|---|
| +0..+7 | `meta` | 8 chars, space padded, latin-1 | — |
| +8 | `fixed` | fixed MIDI note; **`$00` = play the key received** | 0..127 |
| +9 | `fine` | fine tune, signed, 256ths of a semitone | −128..127 |
| +10 | `conn` | `$C0` **low nibble only**: bits 3-1 FB, bit 0 CNT | `and $0F` |
| +11..+15 | `mod` | modulator `$20 $40 $60 $80 $E0` | — |
| +16..+20 | `car` | carrier `$20 $40 $60 $80 $E0` | — |
| +21 | `role` | 0 melodic, 1 BD, 2 SD, 3 TOM, 4 TC, 5 HH | 0..5 |
| +22 | `trans` | transpose, signed semitones | −128..127 |
| +23 | `rsvd` | always `$00` | — |

Operator register bits — the same five bytes twice:

| reg | 7 | 6 | 5 | 4 | 3-0 |
|---|---|---|---|---|---|
| `$20` | AM | VIB | EG-type | KSR | MULT |
| `$40` | KSL (7-6) | | TL (5-0) | | |
| `$60` | AR (7-4) | | DR (3-0) | | |
| `$80` | SL (7-4) | | RR (3-0) | | |
| `$E0` | — reserved / OPL3 — | | | | WS (1-0) |

**Index is masked `#$1F` by the engine, so there are 32 OPL patches** — not the
64 voice patches or 128 the sample spinner allows. The index spinner's
`MaxValue` is 32.

### Five traps that will otherwise be authored wrong

These are the reason this section exists rather than a link to a datasheet.

1. **Envelope polarity is backwards from the SID.** AR/DR/RR are *rates*,
   0..15, and **15 is fastest**. The SID's nibbles are also 0..15 and higher is
   *longer*. Every field must say which it is on the frame itself.
2. **Sustain is an attenuation.** `SL` 0 is **loudest**, 15 is −45 dB. The
   SID's sustain is a level with `$F` loudest. Inverted, and it shares a byte
   with RR.
3. **Total level is an attenuation too.** `TL` 0 is loudest, 63 is silent,
   0.75 dB per step. Show the dB.
4. **`MULT` 0 means ×0.5, and 11/13/15 duplicate 10/12/14.** There is no ×11,
   ×13 or ×15. The combo must offer all sixteen so a round trip preserves which
   duplicate the file chose.
5. **EG-type clear means percussive** — the note keeps decaying to silence
   *while it is held*. A new patch with it clear fades out under a held key and
   reads as a broken tool rather than a flat patch.

Two further facts an author needs:

- **`fine` and `trans` are stored and never read by the driver.** They are in
  the format and no code path consumes them. Put them on the frame — the format
  is fixed and files carry them — but do not claim they do anything yet.
- **CC 71/72/73/74/75 do not reach a percussion voice.** `_herbieDrumPrg`
  writes no shadows and never calls `_herbieVApply`. **Drums get velocity and
  nothing else.**

### Percussion records

Structurally identical to melodic. Three differences in the values:

- `role` is 1..5.
- `fixed` is set, and **SD and HH want the same note**, as do **TOM and TC**.
  `valHrbRChn` at [src/herbie.s:336](src/herbie.s) is `$00, $06, $07, $08,
  $08, $07` by role, so SD and HH are both on OPL channel 7 and TOM and TC
  are both on channel 8. A five-entry kit is really three pitches.

  Not a rule the format enforces, and worth being exact about, because it
  decides what a tool may say. `herbieDrumOn` writes `$A0`/`$B0` on the
  borrowed channel before **every** hit, so a pair that disagree both play
  at their own pitch — what they cannot do is ring at once. Whichever was
  struck last re-pitches the other while it is still sounding. So it is a
  clash to report, never a file to refuse.
- For the four single-operator drums the **carrier half carries the sound and
  the modulator half is never written to the chip**. `mkoplkit.py` fills it with
  `MUTE = op(tl=63, ar=15, dr=15, rr=15)` = `$01 $3F $FF $0F $00`, deliberately:
  *"if one is ever loaded onto a melodic channel by mistake it is quiet, not
  loud."* InsDesigner writes the same filler.
- **BD is the exception** and takes the full operator pair — the only
  percussion voice that is really FM.

---

## Stage 1 — data structures and the round trip  *(today)*

No UI. Ends at a checkpoint that can be verified without a single control.

### 1.1 `InsDesignerTypes.pas` — the model

Fields, not packed bytes, following the unit's own rule at `TChannelEntry`:
*"the whole point of the tool is that nobody has to think in nibbles."*

```pascal
TFMRole = (morMelodic, morBD, morSD, morTOM, morTC, morHH);

TFMOper = record
    Mult: Byte;             // 0..15   $20 bits 3-0   0 means x0.5
    KSR,                    //         $20 bit 4
    Sustaining,             //         $20 bit 5      EG-type
    Vibrato,                //         $20 bit 6
    Tremolo: Boolean;       //         $20 bit 7      AM
    KSL: Byte;              // 0..3    $40 bits 7-6
    Level: Byte;            // 0..63   $40 bits 5-0   TL, 0 loudest
    Attack,                 // 0..15   $60 bits 7-4   15 fastest
    Decay,                  // 0..15   $60 bits 3-0
    Sustain,                // 0..15   $80 bits 7-4   attenuation, 0 loudest
    Release: Byte;          // 0..15   $80 bits 3-0
    Wave: Byte;             // 0..3    $E0 bits 1-0
    WaveSpare: Byte;        //         $E0 bits 7-2, carried unchanged
end;

TFMVocPatch = class(TPatch)
public
    FixedNote: Byte;        // +8,  0 = play the key received
    FineTune: ShortInt;     // +9
    Feedback: Byte;         // 0..7,  +10 bits 3-1
    Additive: Boolean;      //        +10 bit 0    CNT
    Role: TFMRole;          // +21
    Transpose: ShortInt;    // +22
    Reserved: Byte;         // +23, written back as it arrived
    Modulator,
    Carrier: TFMOper;

    constructor Create;
    procedure AddRecords(const AList: TInsRecordList); override;
    function  ReadRecord(const ARec: TInsRecord): Boolean; override;
end;
```

`WaveSpare` and `Reserved` exist for one reason and it should be commented as
such: `mkbank.py` never sets them, but `sbiimport.py` reads `$E0` raw and a
later version may use `+23`. Carrying them makes the round trip exact, which is
the same argument the unit already makes for `FUnknown`.

Two helper pairs beside the class, written together so the packing cannot
change in one direction only — the idiom `ChannelDevByte` / `ReadChannel`
already establishes:

```pascal
procedure WriteOper(var AData: TBytes; const AOffset: Integer;
        const AOp: TFMOper);
procedure ReadOper(var AOp: TFMOper; const AData: TBytes;
        const AOffset: Integer);
```

`AddRecords` emits **one** record, `TInsRecord.Create(REC_OPL, Index, 0, 24)`,
and should assert the length — the engine drops anything else silently, which
is the worst possible failure mode. `ReadRecord` takes page 0 only, raises
`EInsFormat` on `Length(ARec.Data) < 24` matching the wording of the existing
checks, and returns `False` for any other page so a future page is carried
rather than eaten.

**Defaults for a new patch** (`Create`). `mkoplkit.py`'s `op()` defaults are
`mult=1, tl=0, ar=15, dr=8, sl=0, rr=8, ws=0`, everything else clear, and
matching them keeps a hand-built patch comparable to a scripted one. Two
deliberate departures, both to stop a fresh patch reading as a broken tool:

- **`Sustaining` set on both operators.** Clear means percussive, and a held
  note that fades out is the first thing an author will try.
- **Modulator `Level` = 24** (about −18 dB) rather than 0. At `Level` 0 with
  `Additive` false the modulation index is at maximum and a new patch screams.

Both are judgement calls; they are cheap to change and worth saying out loud.

### 1.2 `InsDesignerRecords.pas` — routing

`REC_OPL = $30` is already declared at line 64 and keeps its name — it is the
record type on the wire, and the format calls it OPL. Add the case to
`ApplyRecords` and widen its signature with an `AFMVoc: TPatchBank`.

`EnsurePatch(ABank, AIndex, AVoice: Boolean)` cannot express three kinds.
Change the last parameter to `const AType: Byte` taking `REC_VOICE` /
`REC_SAMPLE` / `REC_OPL` — the caller is a `case r.RType` already, so it reads
straight through, and it avoids making `TPatch.Create` virtual just to get a
metaclass.

Also update the header comment at line 59, which currently says `$30` is
*reserved* and *"nothing here switches on a type"*. It will no longer be true.

### 1.3 `DModInsDesignerMain.pas` — the bank

`FFMVocBank`, created and freed alongside the others; added to `FreeBanks`,
`Modified`, `Rebuild`, `SaveDevice`'s dirty clear, and `BuildRecords`.

Order in `BuildRecords` is **map, voices, samples, OPL, unknown**. The existing
comment explains why the map must come first and that order is what makes the
tool's `.syx` byte-identical to `mkbank.py`'s — extend it to say where OPL
sits. `mkoplkit.py` emits pure-OPL banks, so the stage 1 comparison is
unambiguous either way; a **mixed** bank's ordering wants checking against
`mkbank.py` before it is relied on.

`CreateNewFMVocPatch`, `ActEditFMVocNew`, and its menu item. `OpenPatch` gains
an `APatch is TFMVocPatch` branch — in stage 1 it can fall through to `Exit`
(the node selects, no editor opens) rather than be left dangling.

### 1.4 `FormInsDesignerMain.pas` — the tree

A fourth root. Order the roots **Voices, Samples, FM, Devices**, so
`IDX_ROOT_DEVICES` becomes 3. The roots are built in `FormCreate` and not
carried in the `.lfm`, so this is a code-only change — and the constants are
named precisely because *"TopLvlItems[1] meaning 'the sample root' is exactly
the kind of positional assumption that put sample patches under a voice patch
the first time round."* Renumbering the named constant is what that comment is
for.

Root caption **"FM"**, matching the `FMVoc` names. `DEV_OPL`, `mdcOPL` and
`REC_OPL` keep theirs — those name the wire format and the hardware, where OPL
is the correct word.

`AddFMVocPatch` needs an `ImageIndex`. M3wP has an icon image prepared and it
is not yet in the repo — until it is, reuse the voice icon (2) and leave a
note.

### 1.5 `inscheck.lpr` — the harness

Add the third bank to `CheckFile` and to the report line. This is the point of
stage 1: **right now an FM bank passes `inscheck` trivially**, because every
`$30` record lands in `unk` and is written back verbatim. The moment
`TFMVocPatch` exists the same test becomes a real test of the encoder and the
decoder against each other.

### Stage 1 verification

```
python tools/mkoplkit.py            ->  an OPL bank .syx
```

1. **`inscheck`** over it: *"round trip through the model, nothing lost"* must
   pass, and the report must now say **N FM patches, 0 carried through**. A
   non-zero carried count means a record was not claimed.
2. **Byte compare.** Open the bank in InsDesigner, Save As, and `fc /b` the two
   files. They must be identical.
3. **Negative check.** Truncate one `$30` record's declared length to 23 and
   confirm InsDesigner raises rather than accepting it — the engine drops such
   a record silently, so the tool has to be the one that notices.
4. Open a **SID/DAC** bank (`test/pulse1.mma`, demo1's) and confirm nothing
   changed: same record count, same byte-identical save.

Stage 1 is done when a bank can be opened, carried and re-saved without a byte
moving. Nothing plays differently yet, and that is expected.

### Stage 1 — done, 2026-09-07, and what it found

Both binaries build clean under Lazarus at `g:\lazarus` (`lazbuild` for the
GUI, `fpc -Mdelphi -Sh -Fu. -FUlib/x86_64-win64 inscheck.lpr` for the
harness). Verified:

- `inscheck` on an FM bank reports **N FM, 0 carried through**, where before
  it reported 0 FM and N carried through.
- The **record streams are byte-identical in order** — source `.mma` against
  the round-tripped `.syx`, decoded with `mkbank.decode_messages`, which
  re-implements the receiver rather than reusing the builders. Checked on a
  fresh `mkoplkit` bank (6 patches) and on `demo2` (a kit plus melodic FM).
  This is a stronger test than `inscheck`'s own verdict, which is `SameSet`
  and therefore order-insensitive.

**The negative check was already in the repo.** `test/opl1.mma` carries a
25-byte `$30` on purpose — `opl_fixture()` in `tools/scottcheck.py` builds it
alongside a valid one and a big reserved `$50`, to assert that a record of
the wrong size is refused. The first cut of `ReadRecord` tested
`< VAL_FMV_CORELEN`, accepted the record, read 24 bytes and wrote 24 back —
**silently altering the file**, which is the one thing this tool promises not
to do. It is `<>` now, and that fixture is its test:

```
  FAIL  EInsFormat: FM patch 7 core is 25 bytes and must be 24 -
        the engine drops any other size
```

Returning `False` instead — carrying it through as an unknown — looks
tempting and is worse. `ApplyRecords` calls `EnsurePatch` **before**
`ReadRecord`, so the bank has already grown by then; the malformed record
would be carried through verbatim *and* a default patch written at the same
index, and the file would come back with two `$30/6/0` records in it.

**Left for a later stage: `BuildRecords` claims a byte-identity it does not
have.** Its comment says the record order *"is what makes this tool's .syx
byte-identical to the one mkbank.py builds from the same .mma, which is how
the two implementations check each other."* The **content** matches on every
bank tested; the **order** does not, on two of them, and neither involves the
OPL:

| bank | content | order |
|---|---|---|
| `demo2`, `drums1`, a fresh `mkoplkit` bank | identical | identical |
| `pulse1` | identical | differs — `mkbank` writes every patch's pages 0 and 1, *then* all the page 2 pulse tables; `AddRecords` writes each patch's 0, 1, 2 together |
| `demo1` | identical | differs — the source interleaves samples and voices |
| `pan1` | one record extra | it has no `M65D` chunk at all, and `TDeviceMap.AddRecords` always writes one. Documented, and `inscheck` already prints it as a note |

This predates the OPL work — `pulse1` and `pan1` contain no `$30` records —
but the comment is load-bearing and currently wrong, so it wants either the
ordering fixed or the claim corrected.

---

## Stage 2 — the FM patch frame  *(done, 2026-09-07)*

`FrameInsDesignerFMVoc.pas` / `.lfm`, class `TInsDesignerFMVocFrame`, descending
from `TInsDesignerPatchFrame` like the other three. `FChanging` guards
`Initialise`; every handler sets `Dirty` and calls `UpdatePatchNode`.

**Two columns on one page**, 614x474 to match the other frames. Both operators
visible at once, because FM editing is entirely about the relationship between
them, and 474 because the frame is `alClient` on a resizable panel — anything
positioned lower would be clipped until the window was dragged bigger.

```
 Meta: [BRASS   ]                          Index: [ 1]

 +- Patch ------------------------------------------------+
 | Role:            Fixed note:  Fine:      Connection:   |
 | [Melodic     v]  [ 36] (C 2)  [  0] (0c) (o) FM serial |
 |                                                        |
 | Two operators    Transpose:   Feedback:  ( ) Additive  |
 | modulator into   [  0] semis  [2 v]                    |
 | carrier                                                |
 +--------------------------------------------------------+

 +- Modulator - operator 1 -+ +- Carrier - operator 2 ---+
 | Mult [x1   v] Wave [Sine]| | Mult [x1   v] Wave [Sine]|
 | Level [24] (-18.00 dB)   | | Level [ 0]  (-0.00 dB)   |
 | Scale [==|-----] (0 dB/o)| | Scale [==|-----] (0 dB/o)|
 | Attack  [F v] (15 min)   | | Attack  [F v] (15 min)   |
 | Decay   [8 v] (8)        | | Decay   [8 v] (8)        |
 | Sustain [0 v] (-0 dB)    | | Sustain [0 v] (-0 dB)    |
 | Release [8 v] (8)        | | Release [8 v] (8)        |
 | [x] Sustaining [ ] KSR   | | [x] Sustaining [ ] KSR   |
 | [ ] AM         [ ] Vib   | | [ ] AM        [ ] Vib    |
 +--------------------------+ +--------------------------+
```

### The controls, and what each writes

**Header** — `EditMeta` (`MaxLength` 8) and `SpinIndex`, `MinValue` 1,
**`MaxValue` 32**, shown from one and stored from zero.

| control | kind | writes | notes |
|---|---|---|---|
| Role | dropdown list | `Role` | Melodic / Bass drum / Snare / Tom / Cymbal / Hi-hat. **Six**, not three |
| Fixed note | spin 0..127 | `FixedNote` | bracket shows the note name via `NoteName()`, or `(the key)` at 0 |
| Transpose | spin −64..63 | `Transpose` | *stored, not yet read by the engine* |
| Fine | spin −128..127 | `FineTune` | 256ths of a semitone; bracket shows cents |
| Feedback | dropdown list 0..7 | `Feedback` | |
| Connection | **radio pair** | `Additive` | FM (serial) / Additive. Radios because it is one either-or with a real conceptual difference |

**Per operator, twice.** Each control carries a `Tag` — 0 modulator, 1 carrier —
and **one set of handlers serves both columns**, with parallel arrays indexed by
that same number. Nothing is written out twice, so the two columns cannot drift.

| control | kind | writes | bracket |
|---|---|---|---|
| Mult | dropdown list | `Mult` | all sixteen entries, `x0.5` … `x15 dup`. The duplicates are shown because the record stores the raw nibble and a patch that chose 11 must leave having chosen 11 |
| Wave | dropdown list | `Wave` | Sine / Half sine / Abs sine / Quarter sine |
| Level | spin 0..63 | `Level` | `(-18.00 dB)` — 0.75 dB a step, exact |
| Scale | **trackbar** 0..3 | `KSL` | `(1.5 dB/oct)` from a lookup — see the warning below |
| Attack, Decay, Release | dropdown list, **hex, descending** | `Attack`/`Decay`/`Release` | `F`…`0`, value = `15 - ItemIndex`. Bracket is `(15 min)`, `(0 max)`, or the decimal |
| Sustain | dropdown list, hex, descending | `Sustain` | `(-45 dB)` — 3 dB a step, exact, because it is an attenuation and not a rate |
| Sustaining, KSR, AM, Vib | checkboxes | the four `$20` flags | |

**There is no operator-count control, deliberately.** The count is not a free
choice: melodic and BD take the pair, the other four percussion voices are one
operator living in the carrier slot, and the record has no way to say anything
else. So it is *stated* under the role and the modulator column is **disabled**
— disabled and not hidden, because the bytes are still in the record and still
written back out, and a control that vanishes suggests the data went with it.

**The rate brackets say `min` and `max`, not milliseconds.** There is no
envelope timing table in this project — `quincy` measures `fs`, the OPL's sample
rate, by timing OPL timer 1 at `fs/4`, and says nothing about the envelope
generator. `min` and `max` refer to the resulting **time**: 15 is the fastest
rate and therefore the shortest envelope. `RateText()` is the one function that
changes when the envelope is timed on the machine.

**KSL is not stored in order of magnitude, and the trackbar swaps for it.**
The raw field is 0 = none, **1 = 3 dB**, **2 = 1.5 dB**, 3 = 6 dB — one and two
reversed. M3wP confirmed this from the chip documentation on 2026-09-07. A
slider whose travel went 0, 3, 1.5, 6 would be lying about what a slider is, so
the **position carries the musical order** and `VAL_KSLSWAP` converts on the way
to and from the record. That table is its own inverse — swapping 1 and 2 read
either way round gives the other direction — so one array serves both ways.

This was got wrong first time round in a way worth recording. The array had the
raw field in magnitude order **and cited `doc/OPL.md` as the source**. The
document gave no dB values anywhere; it says only that `KSL` "quietens them".
The ordering was invented when this plan was written and then attributed to the
document, which is the same failure as the DAC pan note — a guess wearing a
citation. `doc/OPL.md` now carries the real table.

### Role-dependent behaviour

Changing to a single-operator role fills the modulator with `mkoplkit.py`'s
`MUTE` (`tl=63, ar=15, dr=15, rr=15`, `mult=1`) rather than leaving whatever was
there. The bytes go out either way, so they may as well be the harmless ones —
if such a patch is later loaded onto a melodic channel by mistake it is quiet,
not loud.

The hint under the role carries the thing that ruins a kit quietly: **SD and HH
share channel 7's F-number, TOM and TC share channel 8's**, so each pair cannot
be tuned apart. For a melodic patch it says which way the operators are wired
instead, and follows the connection radios.

**And whether this bank's pair actually disagree** *(added 2026-09-07)*. The
standing sentence says they share; it cannot say whether these two records
do, which is the only part that is a bug. `PairPatch` scans the FM bank for
the partner role, and when one is found holding a different `FixedNote` the
live line takes the standing one's place:

```
clash with the hi-hat: D 4
```

with the why in the role dropdown's tooltip. No new controls and no new
layout — a clash between two records outranks a sentence that has been read
a hundred times, and it only appears when it is true.

Three things worth knowing about it:

- **Bank-wide, and it has to be.** The frame does not know which patches the
  drum map points at, and a kit is normally authored before the map that uses
  it exists. A bank with two snares could name a pair that never sound
  together; the ordinary kit has one of each, and silence would be worse.
- **`VAL_ROLECHAN` is `valHrbRChn` copied**, so the channel number in the
  tooltip comes from the engine's own table rather than arithmetic on the
  role.
- **`NoteText`** now answers both this and `ShowFixed`, so `FixedNote` 0 reads
  *the key* in one place rather than two — and a pair where one follows the
  key and the other is pinned reads as the clash it is.

`test/demo2.mma` is silent under it: SD and HH are both `C 4`, TOM and TC
both `C 3`. Moving the hi-hat up a tone in a scratch copy raises the clash on
both patches, each naming the other.

**A percussion voice hears velocity, expression and channel volume** — and
nothing else. `_herbieDrumPrg` builds its attenuation from all three through
`_herbieChanAtt`, the same call `_herbieVApply` makes, because a kit that
ignored the fader while the melodic channel beside it answered would be the
half-built version. What it still does not do is write shadows or call
`_herbieVApply`, so CC 71, 72, 73, 74 and 75 do not touch it. There is no room
on the frame for that sentence, so it is the role dropdown's tooltip.

*(Expression and channel volume arrived 2026-09-08. The tooltip said velocity
alone until then, and was right when it was written — worth noting because a
hint that has gone stale is read as current for a long time.)*

### Wiring in

`OpenPatch` gains an `APatch is TFMVocPatch` branch **before** the `TDeviceMap`
one; the unit is added to `InsDesigner.lpr`'s `uses` and as `Unit14` in
`InsDesigner.lpi`. `PFMOper` joins `PWaveEntry` and `PPulseEntry` in the types
unit, so one handler can point at whichever operator its `Tag` names.

Builds clean under `lazbuild`; `inscheck` on `demo2` still reports 8 FM, 0
carried through, with the record stream byte-identical in order.

### The Invert button *(added 2026-09-07)*

Under the connection radios. Most other OPL editors show **AR, DR, SL, RR
and TL** counted the other way round, so that a bigger number reads as a
slower envelope and a louder operator. This tool shows the register the
chip is actually given — which is the right call and is also why a patch
copied off one of those screens arrives inside out.

So: type it in as the other editor showed it, press **Invert**, and it is
right. `15 - x` and `63 - x` are their own inverses, so the button undoes
itself and pressing it by mistake costs one more press.

Two things it deliberately does not do:

- **`MULT`, `KSL`, `WS` and feedback are untouched.** Nothing shows those
  backwards. `KSL` especially — it is not a magnitude at all, see
  `VAL_KSLSWAP`.
- **The modulator is skipped on a single-operator role.** That half holds
  `MUTE`, and `MUTE` inverted is a loud, slow operator sitting exactly
  where a deliberate silence was — which would then sound in the one case
  `MUTE` exists to cover. Skipping it is also what keeps the button its
  own inverse.


## Stage 3 — the channel map and the drum map learn the OPL  *(done, 2026-09-07)*

Without this an FM patch cannot be routed to anything and nothing plays.

**`FrameInsDesignerDevice.pas`:**

- `LIT_DEVNAMES` gains `'OPL'` — currently `('-', 'SID 1'..'SID 4', 'DAC')`,
  array `[0..5]`, so it becomes `[0..6]` with OPL at 6.
- `MapToGrid` / `GridToMap`: the `mdcOPL` case in both. They are a matched
  pair and must be changed together.
- `TOplOwners = array[0..8] of Integer` beside `TSidOwners` and `TDacOwners`,
  and the owner display in `RefreshOwners` — **nine** melodic channels.
- POLY spreads on the OPL like a SID. **WIDE is meaningless** (one chip) and
  **CC 10 does nothing** (OPL2 is mono and the mixer cannot pan it either) —
  both worth a cell hint.
- **The OPL trap**, already specified at `doc/DEVICEMAP.md:356` and explicitly
  assigned to this tool: an OPL channel with **PERKEY** turns on rhythm mode,
  which is **chip-global** and takes channels 6, 7 and 8 away from every other
  OPL channel in the file. Warn when a PERKEY OPL entry coexists with a melodic
  OPL entry landing on 6, 7 or 8. The synth validates nothing by design —
  *"Validation belongs in InsDesigner, which is where the mistake is actually
  made and where it can be explained."*

**`FormInsDesignerDrums.pas`:** `DrumBank` picks the bank by device and knows
only DAC and SID. It needs an OPL case and an `FOpl` flag from
`PerKeyOn(mdcOPL)`. `TakeKeyFromPatch` reads `TSamplePatch.Key`; the FM
equivalent is `TFMVocPatch.FixedNote`.

### Stage 3 — done, and what it found

M3wP did the device and voice mapping, `Bind`, `MapToGrid` / `GridToMap`
and `RefreshOwners`. The rest landed on 2026-09-07.

**The finding: a PERKEY OPL channel ignores its own mapped voice.**
`_benitoBindVoices` at `@opl` claims voices **6, 7 and 8** for it in the
FIRST pass and never reads `valBenChVce0` at all. That reservation is what
stops a POLY channel spreading into the kit, and the tool's `Bind` did not
have it — so a drum kit showed as owning one voice and a POLY channel
showed as reaching straight through it. Both rows were wrong.

`test/demo2.mma` is the case, and it is a real song:

```
ch  2  OPL voice 3  POLY   ->  voices 3,4,5,6
ch 10  OPL voice 7  PKEY   ->  voices 7,8,9      rhythm mode ON
```

Channel 2's row now reads `voices 3,4,5,6  - blocked by channel 10's
rhythm mode`.

**`BlockedByOpl`** is its own function rather than a flag on `BlockedBy`,
because the two spreads differ in what the limit *is*: a SID channel stops
at the end of its own chip (the filter and master volume are shared per
chip, and WIDE is what lifts that), while the OPL is one chip of nine and
simply runs to the last voice. Mirrors the second OPL pass of
`_benitoBindVoices`.

**The rhythm warning fires whatever else the row says**, and that is the
point of it. Both ways round are wrong and only one of them looks it:

| kit's channel | melodic row reads | why it is wrong |
|---|---|---|
| lower | `NOTHING - the map has it taken` | true, and does not say who |
| higher | `voice 7` | it won a binding it cannot use |

In the second case the melodic channel really does win pass one — last
write wins, in the tool and in the engine both — and the voice still will
not sound, because `herbieRhythm` has dropped KEY-ON on it and the
percussion writes go to the same registers. The plausible-looking row is
the dangerous one.

**WIDE and CC 10** are split by how often they are true. WIDE is only
wrong when it is set, so it earns cell text; CC 10 is true of every OPL
row always and would be the same sentence written out sixteen times, so it
is the device cell's hint. Both say the same thing underneath: there is
one OPL.

**In the drum map**, `TakeKeyFromPatch` now decides by the patch's **class**
rather than by which flag is set — `DrumBank` has already chosen one bank,
so asking what came out of it is shorter and stays right on a map with two
kinds of kit on it. And **`FixedNote` 0 is refused as a key**: on an FM
patch zero means *play the key you were given*, so it names no key, and
copying it would drag the row onto note 0 and look like the tool had lost
the entry. A sample's `Key` of 0 is a real key and is still taken.

`DrumBank`'s order is DAC, then OPL, then SID. Only one bank can fill the
pick list, and the order is how much each can tell us: a sample knows the
key it was sampled at, an FM patch knows the key it is pinned to, and a
voice patch knows no key at all. DAC ahead of OPL is not a judgement, only
the order it was already in.

**One ending put right.** `FrameInsDesignerFMVoc.lfm` was created LF in
stage 2 while every other `.lfm` in the tool — and its own `.pas` — is
CRLF. Normalised through `patchfile.normalise`.

Builds clean under `lazbuild`. `inscheck` unchanged: `demo2` 8 FM / 0
carried, `drums1` and `pulse1` clean, and `opl1`'s deliberate 25-byte
record still rejected.

The SD/HH and TOM/TC shared-note check landed the same day, on the FM frame
where it belongs — see the end of stage 2.

---

## Stage 4 — the `$50` chip-global record  *(done, 2026-09-07)*

Designed at `doc/OPL.md:361`, **built nowhere**: `mkbank.py:851` has
`TYPE_RESERVED = (0x50,)` and emits none. Four bytes, one used:

```
+0  bit 0  FORCE WSE OFF   -> $01 bit 5        (an override, not the setting)
    bit 1  NOTE-SEL        -> $08 bit 6
    bit 2  AM depth        -> $BD bit 7
    bit 3  VIB depth       -> $BD bit 6
+1..+3     reserved (OPL3)
```

A small modal reached from the Device frame beside the Drums button. Four
checkboxes, plus two **read-only derived** indicators — a stored flag can
disagree with the patches it describes and a derived one cannot:

- **Rhythm mode.** Derive it the way the engine actually does, which is **not
  what `doc/OPL.md` says**. The doc says OR the role byte of every patch;
  `flgBenRhy` ([src/benito.s:1011](src/benito.s)) is set in `_benitoBindVoices`
  when **any channel in the map is OPL with PERKEY**. A bank full of role 1-5
  patches on a non-PERKEY channel never turns rhythm mode on. **Follow the
  implementation and correct the doc** — the divergence is the finding here.
- **WSE.** Designed as derived (any operator anywhere with a non-sine
  waveform); today `herbie.s:542` simply forces it on at init. So the indicator
  should say *forced on* until the derivation is built, and bit 0 of this record
  is the only thing that can turn it off.

Needs `$50` handling through the same path as stage 1: a `TChipGlobals`
carrier, a case in `ApplyRecords`, and a place in `BuildRecords`. `mkbank.py`
must stop listing `$50` as reserved once InsDesigner writes one, or a bank
built by the tool will not survive `mkbank`'s own checks.

### Stage 4 — done, and the finding that reordered it

**The engine had to go first, and the plan had it the other way round.**
`$50` was not ignored by the synth, it was *refused*. `scott.s` said so in
as many words:

> `$50` stays. Its contents are designed — see doc/OPL.md — but nothing
> reads them yet, and accepting a record the engine ignores would report
> READY for a device that is not configured. A reserved record does not
> count towards DEVICE END, so a stream carrying one leaves the synth NOT
> READY.

So had InsDesigner started writing one, **every bank it saved would have
stopped playing on Delia** — NAK'd, DEVICE END short of its count, NOT
READY. Rene would merely have skipped it. That is a worse failure than the
dead controls the tool-only version was expected to produce, and it is the
reason the whole stage was rescoped before a line was written.

All four bits were hard-coded in `herbieInit`: `$01 = $20` WSE on,
`$08 = $00` no split, `$BD = $00` rhythm off and both depths shallow.

**What was built**

| where | what |
|---|---|
| `src/herbie.s` | `valHrbGlob`, `herbieSetGlob` (store and apply), `herbieGlobals` (apply), and `herbieInit` rewritten to go through them |
| `src/scott.s` | `_scottSet` — `$50` off the reserved branch and onto an accept path, so it counts towards DEVICE END |
| `src/felicity.s` | the M65D walk reads one, and `resetPatches` clears it between songs |
| `tools/mkbank.py` | `globals_record`, `--chip`, and `TYPE_RESERVED` now empty |
| InsDesigner | the fields on `TDeviceMap`, `REC_SET` routing, and the Chip Settings dialog |

Rene grew 114 bytes and Delia 172, against 6,459 still free under the
ceiling.

**`$BD` is the awkward register** and shaped most of the design. One byte
carries the two depths, rhythm mode's enable and the five percussion
triggers, so `herbieGlobals` read-modify-writes `valHrbBD` rather than
writing it whole — otherwise applying a setting would silence a kit that
was sounding. `herbieInit` used to write `$BD` raw and leave the shadow
holding whatever the last run had put there; it clears the shadow first
now, so the two agree from the start.

**A second bug, found on the way and older than this stage.** `benitoInit`
runs **once**, at startup; loading a song is `resetPatches` +
`loadDeviceMap` + `loadPatches`. `_benitoBindVoices` calls `herbieRhythm`
when the new map wants rhythm mode and does **nothing** when it does not —
there is no off path — and `herbieSilence` deliberately leaves the enable
alone while clearing the triggers. So a drum song followed by one without
drums left **OPL voices 6, 7 and 8 stolen by a kit that was no longer in
the file**. Cleared in `resetPatches`, beside the channel map reset whose
comment already made the argument.

It went into `resetPatches` first, because `_benitoBindVoices` — where the
symmetry says it belongs — ran *before* `herbieInit` inside `benitoInit`, so
a chip write from there would have gone through `ptrSynOPL32` before it was
set. **The boot path was then reordered** at M3wP's request: `herbieInit`
now runs first, nothing in it needs the binding, and the SID and DAC inits
that do are still below both. The off path moved into `_benitoBindVoices`
where it belongs, which also gets it for a map arriving live over SysEx —
`resetPatches` only ever covered a song change.

### Two more, found by testing that reorder

**Rene did not reset the controllers between songs.** `resetSong` called
`benitoStop` only when `flgRenPlay` was set. That reads as an optimisation
— why stop something that is not playing — and is not one, because
`benitoStop` does far more than stop sound: `_benitoInitCtrl` inside it
resets pitch bend and its range, the RPN state, expression, the pedal, the
modulation depth and the LFO across all sixteen channels.

And `flgRenPlay` is cleared **at the end of a track** without `benitoStop`
being called — `handleEvent` does it directly, unlike the failure path
beside it, which stops properly. So the ordinary case of playing one song to
its end and loading another skipped the controller reset altogether, and the
new song began with the old one's expression and bend standing. Stopping
manually first hid it, which is why the symptom was intermittent.
`benitoStop` is unconditional now, and Rene got five bytes *smaller*.

Still open, deliberately: nothing silences the voices at end of track
either, so a song ending mid-note leaves it ringing until the next load.
That may well be wanted — a final chord ringing out — and changing it would
change how every song ends.

**Delia's channel display had no OPL.** Two halves, and only one was
obvious. The DEV column had no `strDelDevOPL`, so an FM channel read `---`,
which is what an *unmapped* channel reads — worse than blank, because it
says something false. And the ON column never lit at all: the gate is
gathered from the SID voices and the DAC voices and there was no third pass,
so an FM channel looked silent however hard it was playing.

The OPL has no gate flag, so the new pass tests the KEY against `$FF`,
exactly as the SID pass tests `valBenVKey0` — `herbieVoiceOff` writes `$FF`
into `valHrbKey0` and that is the only "nothing is sounding here" this
device has. The five drums need their own pass: a percussion voice is its
own hardware with its own key, and its channel is reached through the
melodic channel its role borrows (`valHrbRChn`).

Not changed: the VCE column shows the *mapped* voice, which for a PERKEY
OPL channel is not the voice it holds — the kit takes 7, 8 and 9 whatever
the map says. InsDesigner's owner column is the place that knows this.

**The doc was wrong about rhythm mode**, as the plan suspected. `doc/OPL.md`
said to derive it by OR-ing the role byte of every instrument in the bank.
The engine has never done that: `flgBenRhy` is set when any channel in the
**map** is OPL with PERKEY. An indicator built from the document would have
told an author rhythm mode was on while the machine had it off. Corrected
in `doc/OPL.md`; the dialog reports the map and names the channel.

**The second indicator is not WSE.** Reporting whether waveform select is
on would restate the checkbox above it, since bit 0 is now the only thing
that decides it. The dialog shows the **count of FM patches using a
non-sine wave** instead — the useful half, because it says whether forcing
select off would change anything at all.

**No record appears from nowhere.** An all-zero `$50` and no `$50` configure
the chip identically, so one is written only when a setting is actually on
or when the file arrived with one — `HasChip` remembers the second case.
Pressing OK on four empty boxes leaves the file byte-identical.

**Verified.** `inscheck` round-trips a `demo2` with a `$50` spliced in at
11 records, 0 carried through — so the model claims it rather than passing
it along as unknown — and the same file without one still reports 10 and
grows nothing. A five-byte `$50` raises `chip settings record is 5 bytes
and must be 4`, mirroring the NAK. `mkbank`'s record is checked byte by
byte against what `_scottSet` and the M65D walk expect, and round-tripped
through `decode_messages`.

---

## The shell  *(2026-09-08)*

### Import SBI

On the FM voice page, right of the row; Index moved left to make room and the
button lines up with `Invert` one group below it. It reads exactly what
`tools/sbiimport.py` reads, including the parts that refuse — the last five
bytes of an SBI are frequently junk, so a transpose is believed only within ±36
semitones and a percussion byte only when it names a real drum. The eleven
registers arrive **interleaved**, so `ReadSBIOper` de-interleaves and hands five
consecutive bytes to the existing `ReadOper` — one definition of what a `$20`
byte means rather than two.

OPL3 bits are reported rather than dropped in silence, and it states the licence
rule on every success: this project distributes no patch it did not build, and
the import is for working with your own collections. A rule stated once in a
document is a rule nobody sees at the moment it matters.

### Leaving without being asked

**`ActFileExit` asked and the window's X did not.** There was no `OnCloseQuery`
anywhere, so the one way out that people actually use was the one way out that
never checked. `TInsDesignerMainForm.FormCloseQuery` calls `ConfirmDiscard` now,
and `ActFileExit` closes the form rather than calling `Application.Terminate` —
Terminate skips `CloseQuery`, so asking in both places would have asked twice.
The question lives in exactly one place however somebody leaves.

**And it was the wrong question.** *"Discard those changes?"* with Yes and No
offers to throw the work away or to stay put, and never offers the thing
somebody standing in that dialog almost always wants. It is Yes / No / Cancel
over *"Save it before continuing?"* now, and `SaveNow` returns whether the work
actually got saved — a cancelled Save As means the caller must not proceed,
because discarding after being asked to keep is the one outcome nobody chose.

`ConfirmDiscard` moved from private to public for the form to reach it.

### Configuration, not Device

New, Open, Save and Save As now say **Configuration**, and so do the two file
dialogs. "Device" is the word the *format* uses — an `M65D` chunk, a device
map — while what is open is the whole thing: that map and the three banks under
it. The title bar and the tree have always implied as much.

The About box still says "instrument and device designer", which is describing
what the program is for, and the device map is genuinely one of the things it
edits.

## Stage 5 — finishing

- The FM tree icon, from M3wP's prepared image, into `res/` and `ImgLstItems`.
- **Drop the Data column from the patch table lists.** M3wP's, 2026-09-09: it
  shows nothing the Command column does not already say, and the Command
  column's values are wide — `Sweep +16, bounce` and `Bounds $400-$8FF` are
  wider still now. The width is worth more than the duplicate.
- `LIT_INS_VERSION` — one bump, at the end, covering whatever landed.
- `tools/mkdistro.py`: InsDesigner in `MAKE_TOOLS` and described in the
  generated `TOOLS.md`. **Check `EXCLUDE` still holds** — it gained `_opl` after
  a real copyright-guard hole, and no third-party patch may ship.
- `doc/FORTESTERS.md`: how to author an FM patch.
- The capability brochure and its PDF.

---

## House rules (carry these across a compact)

- The Pascal here is **not** patched through `tools/patchfile.py` — that rule
  covers `.s` and the Python tools. Pascal sources are edited directly, but
  **keep the file's own conventions**: 4-space indent, `begin` indented with its
  block, a blank-line-separated comment above each routine explaining *why*, and
  British spelling (`Initialise`).
- `.lfm` files are Lazarus-generated. Hand-editing one is normal here; keep the
  `object Name: TClass[n]` index suffixes contiguous or the IDE renumbers them
  on the next open.
- If a Python tool is touched (`mkbank.py`, `mkoplkit.py`, `mkdistro.py`), that
  **does** go through `tools/patchfile.py`, with the patch script written by the
  **Write tool and never a bash heredoc** — quoted heredocs eat backslashes and
  bash eats backticks. This has bitten twice.
- `.s`, `Makefile` and `doc/STRUCTURE.md` are **CRLF**; other `doc/*.md` and
  `tools/*.py` are **LF**.
- Building InsDesigner needs Lazarus. If it is not on the path, stage 1 can
  still be written and reviewed but not compiled — say so plainly rather than
  reporting it as done.
- The MEGA65 size ceiling - 51,199 bytes, `$0801` to `$CFFF`, see
  `src/m65.cfg` - is **not** in play: nothing in this plan
  touches `delia.prg` or `rene.prg`.

---

## Deferred — the previous plan, preserved

Approved and then correctly deprioritised. Enough here to resume without
re-deriving anything.

1. ~~**DAC pan wiring is wrong in the shipped beta.**~~ **Fixed 2026-09-08.**
   `valBenDSid0` is `.byte $00, $00, $01, $01` (L, L, R, R). Measured by M3wP on
   2026-09-07 across **all four** voices: 1 and 2 mirrored, 0 and 3 correct.
   Note the table had been changed the WRONG way in `208cef8` between that
   measurement and this fix, so the diff is `L, R, L, R` back to `L, L, R, R`
   rather than the one described here. Five places recorded the wrong
   conclusion and were corrected with it — `src/benito.s:1484-1496`, `src/benito.s:1500-1511`,
   `doc/HISTORY.md:252-265`, `doc/STRUCTURE.md:1412-1436`, and
   `_benitoSetDACLvl`'s stale header claiming a linear 6 dB crossfade when the
   code is constant-power ~3 dB via `valBenSinT0`. Wants a new
   `tools/mkpancheck.py` covering all four voices — `test/pan1.mma` covers two
   and cannot distinguish the candidate wirings. The SIDs are `R, R, L, L` and
   are **correct**; do not touch them. Full anatomy of how it was got wrong is
   in the memory note `dac-channels-are-wired-llrr`.
2. ~~**Modulation on PERKEY DAC channels.**~~ **Built 2026-09-08.** The guard
   inside `@modwhl` now bypasses on `VAL_BEN_DEV_DAC` and still blocks SID and
   OPL drums, which share pitch registers with their pair. Nothing else needed
   changing: `_benitoDACKeep` stores a base note and base rate on every note on,
   kit or not; `_benitoDACRate` applies a *ratio* rather than rebuilding a pitch,
   so equal temperament makes a drum key at 36 swing by exactly the cents a
   melodic note would, riding on the PERKEY note's own ratio of 1.0; and the walk
   in `benitoModulate` gates on `flgBenMod` and never looked at PKEY at all.
   Pitch bend comes with it deliberately: `_benitoPBUpdate` stores
   `valBenPBOf0` *before* its own PERKEY test, so a standing bend goes live the
   moment the wheel makes the walk run. `test/olskool/` is waiting on this.
3. ~~**OPL expression (CC 11) and channel volume (CC 7).**~~ **Built 2026-09-08.**
   Three addends summed in `_herbieChanAtt` and taken through one `_herbieAtten`
   call, so the CNT rule is applied once by construction. `_herbieDrumPrg` calls
   it too. One thing the design had not seen: `valBenVol0` defaulted to 64, the
   Amiga nominal full volume, which as an attenuation is 11 TL steps - every FM
   note would have come up 8.25dB down untouched. `VAL_BEN_CHVOLDEF` is now 100,
   the General MIDI default, which makes **the DAC about 4dB louder** and any
   level balance measured before it stale.
4. ~~**`scratchpad/opl90_time32.py`** - written, unapplied.~~ **Fixed
   2026-09-07**, though not the way that script proposed. Three designs in
   an afternoon, and the middle one is the one worth writing down.

   **The original bug.** `late` read CIA#1 Timer A alone. The tick is a
   two-timer arrangement - `felicity.s:942-958` puts the low word of the
   period in Timer A and the high word in Timer B, `$DC0F = %01010011` sets
   Timer B to count Timer A underflows, and `delia.s:1648` takes the tick
   from `AND #$02`, which is Timer B. So Timer A free-runs and underflows
   many times between one interrupt and the next, and a borrow on it said
   only "Timer A's low word wrapped while we were in here" - a fact about
   where in its countdown the entry started.

   **The wrong fix, and why it looked right.** Reading all thirty-two bits
   of B:A and subtracting. It builds, it is tidy, and it is wrong: **the
   pair is a DIVIDER, not a 32-bit counter.** Timer A is in continuous mode
   and reloads from its own latch at every underflow, so B:A read as one
   number decrements by one within a Timer A run and then jumps *down* by
   `65536 - latch` at each reload. Subtracting two such readings overstates
   the elapsed by that much per reload - a huge number, needing no borrow,
   landing straight on the peg.

   M3wP saw it within minutes on hardware: **peak leaping from ~4700 to
   65535 with nothing counted late and no red border.** It fires whenever an
   entry happens to straddle a Timer A reload, which at a ~59 ms Timer A
   period and a ~4700 count entry is a few percent of ticks - often enough
   to peg within seconds, rarely enough to look random. Neither the
   assembler, the byte-level verification of the emitted code, nor reasoning
   about the borrow would ever have caught it. Only the machine did.

   **The second wrong fix, which lasted twenty minutes.** M3wP's design:
   measure on **CIA#2**, which neither program uses. Right instinct, built
   with one timer — `$FFFF`, continuous, 66 ms of range, "which no healthy
   entry is anywhere near". Then: *red at beat 825, peak unchanged, nothing
   counted late.* Sixteen bits was not a comfortable margin, it was **half
   of what one tick needs** at low PPQN, so the counter wrapped during
   exactly the entries worth measuring.

   **The third, which lasted an afternoon and was the real one.** CIA#2's
   own pair, **chained, both latches `$FFFF`** — still a divider, but one
   whose reload jump is `65536 - 65535 = 1`, so the composite counts down by
   one per cycle and is genuinely linear. 71 minutes of range. The same
   32-bit read that was wrong on CIA#1 is right here because here we choose
   the latches; CIA#1's Timer A latch is the tempo.

   That still pegged, and **the log is what found it**. Sixteen bytes an
   entry into bank 5, frozen on the first entry whose elapsed would not fit
   in sixteen bits, so the ring kept the fault instead of scrolling it away:

   ```
   T0 = FF053400   Now = FF0534FA   Per = 5316   Dt = FFFFFF06
   ```

   `Now` is 250 counts **higher** than `T0`, so the subtraction went
   negative — high word set, which pegs the peak, and larger than the
   period, which counts a false late. **One cause, both symptoms.** The high
   half is `FF05` in both readings, so Timer B never moved and Timer A never
   wrapped: it was a **torn read**. Timer A's low byte was taken as `$00`
   while A was really `$3500`, A decremented past the boundary, and the high
   byte read `$34` — recording `$3400`, 256 low. Real elapsed: about six
   counts.

   The retry loop guarded the A-into-B boundary — there is a comment about
   that hazard — and then read A's own two bytes low-then-high without
   checking them. Fixed by reading **high, low, high again** on both timers.
   At 40 MHz the window is ~0.1 µs against a 1 µs tick, so it fires about
   one entry in 200: the fast CPU did not cause it, it **hid** it. At 1 MHz
   the same code would tear forty times more often and have been obvious.

   ### And then the fault that was real all along

   With the instrument finally honest, beat 825 still went red — **with the
   peak unchanged and nothing counted late, and all three of those correct.**
   They were answering different questions. So a fourth number went in:
   `valBenTGap`, the gap between one tick's *arrival* and the next.

   | | |
   |---|---|
   | `valBenTPk` | how long the handler took |
   | `valBenTGap` | how long the tick took to arrive |
   | `valBenTPolW` | how long `sandyPoll` held interrupts off |
   | `cntBenLate` | whether the handler outran a tick |

   Measured: gap 8040 against a period of 4726, so the tick arrived **3314
   counts late** while the handler stayed a constant 1688. The border trips
   when the delay exceeds `period - handler`, about 3040. Nothing was slow;
   the interrupt never got to run.

   `sandyPoll` runs from the main loop with interrupts off — it must, because
   a note-on inside the IRQ calls `sandyStart` and the two share a DMA list,
   two zero-page pointers and the scratch — and it served **all four
   channels in one window**. M3wP's fix: one channel a pass, taken in turn.
   The main loop spins, so a channel waits at most three more passes.

   Result, and the numbers prove the causation rather than suggesting it:

   ```
   worst sandyPoll pass   1771
   worst tick lateness    6488 - 4726 = 1762
   ```

   The same number within jitter — the interrupts-off window **is** the tick
   delay. Red gone, with `2804 - 1762 = 1042` counts of margin. The peak
   also steadied, at 1922, because it had never been only the handler's own
   cost: a late tick made rene's catch-up process another tick's events
   inside the same entry, so the peak was measuring the consequence of the
   stall as well as its cause.

   **Still open.** The margin is real but not generous. The next lever is a
   loop length that does not divide the chunk: `_sandyDouble` needs the half
   to begin exactly on a loop boundary, and a loop that does not divide never
   returns to one, so every refill walks the linear path.

   ### What this entry is really about

   Four timing designs, three wrong, and **not one of the failures was
   findable from the source.** The assembler was happy every time, the
   emitted bytes were verified every time, the reasoning was plausible every
   time. Each was caught in minutes on the machine, from a symptom.

   Two of the four designs were M3wP's, as was the fix. And **two of my
   wrong turns came from reading a comment as a current finding**: the CIA
   divider analysis, correct in itself, was attributed to a symptom it did
   not cause; and `sandyPoll`'s "wants a staging buffer" note sent me
   building a diagnosis for a problem `_sandyDouble` had already solved.
   Both comments have been corrected. **A stale comment is worse than no
   comment, because it reads like a finding.**

   The measurement that mattered took one run once it existed. Everything
   before it was argument.

   **Q opcodes.** ca65 rejects `.setcpu "45GS02"` outright and the sources
   ask for `"4510"`, so `LDQ` and friends parse as labels. It does know
   `NEG` and emits `$42`, so `__SYN_LDQ`, `__SYN_STQ` and `__SYN_SBCQ` in
   `austin.s` write the prefix as itself rather than as `.byte`. Verified
   against the assembler's output: `NEG NEG LDA $1234` is `42 42 AD 34 12`.
   **Every one of them clobbers all four registers**, because Q *is*
   `.A:.X:.Y:.Z` - `benitoTimeIn` is one of the few places where all four
   are provably dead, and `__REN_MOV_MEM32_MEM32` is deliberately left as
   four `LDA`/`STA` pairs because its call sites need `.X` and `.Y`.

`test/olskool/` is untracked, is M3wP's own material, and contains a 254 KB
`.syx`. Decide tracked / ignored / shipped before the next distro.
