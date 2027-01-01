# Plan

**Actionable items only.** Anything finished, withdrawn or merely interesting
lives in `HISTORY.md`. If an entry here stops being something somebody could
pick up and do, it belongs there instead.

Reference docs: `STRUCTURE.md` (the engine as built), `DEVICEMAP.md` (the
channel map), `CLOCKS.md` (the SID clock), `DELIA.md` (the wire format),
`FORTESTERS.md` (what a tester can drive), `OPL.md` (the FM design),
`OPLDESIGNER.md` (the editor, and the deferred list its tail carries).

---

## Waiting on hardware

Cheap to clear and worth clearing first, because each one is a thing currently
believed rather than known.

**Cleared 2026-09-08: sample drums wobble.** `test/wobble1.mma` gave two
wobbles and one steady - the melodic control, then the PERKEY sample channel,
then the PERKEY SID channel refusing as it should. `test/olskool/` is
unblocked.

**Cleared 2026-09-08: the levels after the 4dB.** `bal1` came out right
without touching a coefficient - the three sources are about the same level
and nothing clipped in the pairs or the trio. Worth knowing that the
comparison is harder than it sounds: the three differ in harmonic content and
in POSITION, the SIDs being wired `R, R, L, L` while the DAC sits centred and
the OPL is mono. Only the SID's placement cannot be moved without the mixer
coefficients, so this is inherent to the fixture rather than a fault in it.

**Cleared 2026-09-08: expression and channel volume on the OPL.**
`test/_opl/cc1.mma` section 9 faded to nothing and came back, so FM expression
is bidirectional on a sounding note - the thing a SID cannot do. Section 10 had
two FM voices sounding and only one of them moved, so CC 7 is genuinely per
channel there rather than the chip-wide master the SID has.

**Cleared 2026-09-08: the DAC pan wiring.** `test/pancheck.mma` gave four sets
of beeps, every one left then right, so all four `valBenDSid0` entries are
correct and `L, L, R, R` is now heard rather than inferred. The sweep was
*"perfectly smooth - no lurching, no gap, not even a noticeable plateau"*,
which is the constant-power pan confirmed as well. `demo1`'s hats at CC 10 = 80
no longer need a special listen.

**Cleared 2026-09-08: the envelope fixtures.** `env1`, `svol1` and `denv1`
all played and all fine, so the fixtures are now verified as well as the
controllers they test.

**Not doing: the plain `.mid` load route.** M3wP's call - René is not to load a
MIDI file without its bank at this time. It was on this list only because it
had never been run.

| | what to listen for |
|---|---|
| `EDIT BEGIN` | never exercised on hardware, and it is the transaction InsDesigner will use most |

## The SID noise register, and `hrt` (fixed at init 2027-01-01)

**Noise was silent from power on**, until many notes had played. The core's
23-bit noise register starts at zero and feeds back zero; only TEST or a chip
reset puts a 1 in it, and the engine never set TEST. Both SID models in the
core (`sid_voice.vhdl` the 6581, `sid_voice_8580.v` the 8580) model the
real chip's lock-up: noise combined with another waveform writes zeros back
into it. M3wP never combines them.

**As built.** `_benitoInitSIDs` seeds every voice: TEST, then TEST off running
from 0 so oscillator bit 19 is 0, then TEST again, each held about 20us
(`_benitoSIDWait`). The 6581 model seeds when TEST is released; the 8580 only
on a rise of bit 19 while TEST is on, which is why it takes two. It cannot
zero a running register. Confirmed on hardware by M3wP.

**To come: `hrt` becomes the hard restart's TEST flag.** The voice patch's
reserved byte was always meant for this: TEST before the note, for a patch
that locks its voice mid song (noise combined with another waveform), or a
core or chip that needs a hard restart. At least two settings besides none:

| `hrt` | at note on |
|---|---|
| 0 | nothing, as now |
| 1 | **quick**: one TEST pulse, held two 1MHz cycles, then the note. Certain on the 6581 model, a coin toss on the 8580 |
| 2 | **certain**: the init sequence above, three waits, then the note. Seeds both models |

Readers and writers when it is done: `_benitoNoteOn`, `mkbank.py`
`voice_patch`, Roxy's SID editor, InsDesigner, and `STRUCTURE.md`.

## Drum maps per device, and a note per key (built 2027-01-01, for Roxy 0.6)

**As built.** As designed below, and `DEVICEMAP.md` has the format.

- `benitoDrumSet` stores a record's byte into the maps its index names.
  `loadDrumMap` in `felicity.s` and `_scottMap` in Delia both use it.
- `_benitoDrumGet` is the lookup, and it leaves the note in `valBenNote`.
- The voices keep the key: `valBenVNte0` (SID) and `valHrbNte0` (OPL) hold
  the note the pitch is built from.
- The DAC's `valBenDBas0` is the note, and `valBenDKey0` the key.
- **The OPL's fixed note no longer strands a voice.** It used to replace the
  key, so note off could never find it; now the voice keeps its key.
- **OPL rhythm roles use the map's note too**, not only melodic ones: their
  pitch is the fixed note or the key, and the map's note now stands in for
  the key.
- Rene and Delia build in every device and effect combination
  (`flagcheck.py`). Rene with all three devices grows to 31072 bytes.
- Tested in scratchpad `bartest/drumtest.py`, 24 checks on the real blob:
  the loads, PATCH, a bad size, and note on and off on all three devices.
  `patchtest.py` still passes.

Found on the way, not changed:

- **On a SID channel an empty key plays the default voice** (`@defpatch`),
  where `DEVICEMAP.md` said it is dropped.
- **A PERKEY OPL channel owns only voices 7 to 9.** A melodic patch in its
  map sounds only if the channel's voice is one of them.

Two gaps, both met as soon as a kit mixes devices. **One map** serves every
PERKEY channel, so key 36 is SID patch 5 on a SID channel and sample 5 on a
DAC channel: a kit of SID and sample drums has to keep each kind to its own
keys. And **a SID drum plays at its key's pitch**, with nothing in the patch
to change it (the pitch table, "Pitch offsets in the wave table" below, is
not built). M3wP will use SID and sample kits together, so both are fixed in
the engine, not worked around in Roxy.

**The record.** `$40` sub 1 as now, with the **index naming the device**: 0
for every device (what all existing files carry), 1 SID, 2 DAC, 3 OPL, the
`VAL_BEN_DEV_*` values. Its length is 128 (a patch per key, as now) or 256
(then a note per key). The index of a `$40` record is otherwise unused, so
the promise in `DELIA.md` to keep a patch record's index free for 0-127 is
not touched.

- Index 0 fills all three maps, and its notes are "the key". So every song
  and bank that exists plays as it does now.
- A later record for one device replaces only that device's map.

**A note per key.** `$FF` is "the key itself", as today; 0 is a real note.

| Device | The map's note |
|---|---|
| SID | the pitch played. The voice keeps the key in `valBenVKey0`, so note off still finds it |
| DAC | the pitch relative to the sample's root key, as a melodic note would play; `$FF` keeps the sample's own rate (ratio 1.0, `amy.s`) |
| OPL | every role plays it, unless the patch has a Fixed note, which still wins |

**The engine.** `valBenDrum0` becomes a patch map and a note map per device,
each map inside its device's `DEF_DEV_*`: 768 bytes with all three, against
128 now. `_benitoNotePatch` already branches by device at `@perkey`, so each
branch reads its own map. Anything that rebuilds a pitch from
`valBenVKey0` (bend, glide, the wheel) must read the played note instead.
Bend and the wheel are already off on a PERKEY SID channel; the rest is
checked when built.

**Readers and writers.** `felicity.s` (the load and PATCH),
`scott.s` (Delia: the size check and the index), the reset in
`benito.s`, `tools/mkbank.py` `drum_map`, InsDesigner's drums form, and
`DEVICEMAP.md` for the format. **InsDesigner is not done yet** (M3wP: later,
and it still works meanwhile): it writes the shared map, index 0, with no
notes.


## Order - A, C, B, then D

M3wP's shape, 2026-09-08. **The optimisation moves ahead of version 1**, which
is the change from every ordering before it.

| | | what is in it |
|---|---|---|
| **A** | Finish features for v1 | the pulse table |
| **C** | Optimise | **the build flags**, the loaders, file play |
| **B** | Tidy up for v1 | the documentation and comment sweep, and `FORIMPLEMENTERS.md` - then 1.0 is called |
| **D** | New features | mixer config, chorus config, pulse width on a controller, the pitch table, GoatTracker import |

**The build flags are in C, and that is the call worth recording.** They read
like a feature - device flags, effect flags, René's knobs - and they are not.
An embedder's complaint is size and CPU, and every flag exists to answer it, so
they belong beside the loaders rather than in D. They are also **required for
release**: an application embedding this has to be able to drop what it does not
use, and offering it as a later addition means shipping 1.0 as a fork magnet.

**B sits after C for a second reason worth writing down.** Optimising the
loaders rewrites the comments in `felicity`, `scott` and `sandy`, so a sweep run
before it would be tidying prose that is about to be replaced. The flags being
in C makes that sharper still - they put an `.if` around a great deal of
`benito.s`, and those are comments the sweep would otherwise write twice.

Nothing in the wire format changes for any of this.

## The late ticks - what it actually was

**Two separate costs, and the plan named the smaller one with confidence.**

### The one that was predicted: the card in the IRQ

`readVariLen`, `handleEvent`, `readTempo`, `readTimeSig` and
`handleMetaEvent` all read the track through `bigglesReadByte`, from inside
the tick. Real, and worth removing - but not what was making `robot` late.

Two things went wrong on the way to fixing it, both worth keeping:

- **`readSkipBytes` was the trap.** Eleven direct read sites were replaced in
  one edit with the count asserted, which felt thorough and was not:
  `handleMetaEvent` and `handleSysEvent` skip data they do not handle by
  calling `readSkipBytes`, which lives in `felicity` and reads the FILE. So an
  unhandled meta event - the key signature at the top of every one of these
  tracks - took its two data bytes from the card while the buffer cursor stood
  still, and everything after that was one event out of step. An asserted
  count over one file cannot see a reader called indirectly from another.
- **The reader has to be cheaper than what it replaced.** The first version
  counted a 32 bit remaining down on every byte where `bigglesReadByte`
  counted a 16 bit one. Buffering removes a RARE stall - a sector read every
  512 bytes - and that version added a small cost to EVERY byte, so it went
  late *earlier* than the card had. Correct and slower is the worst outcome
  available. End of track is a comparison against a precomputed end pointer
  now, second byte first, so the normal read is one compare and an INC.

The track sits in **chip RAM at `$00020000`**, not attic. Attic is slow RAM
and the tick reads the track a byte at a time, so which memory it lives in is
part of the deadline. Banks 2 to 5 have been free since the patch payloads
moved to attic; bank 1 was the obvious first thought and does not fit, because
sandy's rings hold `$10000` to `$17FFF` and the colour RAM mirror is at
`$1F800` - 30K against a track that can be fifty.

### The one that mattered: DMA inside the tick

**Found by ear before it was found in the code.** M3wP heard the open hat and
the crash stretching events, and the ring size says exactly why:

| sample | size | |
|---|---|---|
| ClsHat | 3,157 | resident - fits the `$2000` ring, costs nothing |
| **OpnHat** | 10,475 | streams - one chunk of DMA per hit |
| **Crash** | 17,489 | streams |
| VoxAhh | 63,109 | streams |

`sandyStart` primed half 0 inside the interrupt, and `sandyStart` is called
from the tick. Every hit of a sample larger than the ring therefore cost the
tick a quarter of a millisecond, and a hi-hat pattern does that several times
a bar. `sandy` already deferred half 1's fill to `sandyPoll` for exactly this
reason - the fix was to defer the whole start the same way.

`sandyStart` now stops the channel, snapshots the parameter block per channel
and raises `flgSndPend0`; `sandyPoll` does the fill and the hardware setup on
the main loop. The parameters have to be snapshot because the block belongs to
the caller and the next note on overwrites it, which is the same reason
`_sandyTakeParams` exists - the deferral just widens the window. `sandyStop`
clears the flag, or a note off arriving before the poll would be ignored and
the note would start anyway.

The trade, accepted deliberately: **the note begins one poll later.** Nothing
audible against a tick that misses its deadline, and the timing stays correct.

### What it measured

`robot`, 48,228 bytes of MTrk at 96 PPQN and 112bpm - 179 ticks a second.
Time to the first late tick, which `flgRenLate` makes sticky:

| | first late tick |
|---|---|
| before the sample envelope | 78.2s |
| track buffered into attic, first reader | 35.2s |
| track buffered, cheap reader | 78.2s |
| track in chip RAM | 82.5s |
| **deferred note-on DMA** | **none in 240s** |

The middle rows are the lesson: three changes that all sounded right moved the
number by seconds, and the fourth removed the problem.

### The residual

`sandyPoll` runs under `SEI`, so a deferred transfer **delays** the interrupt
rather than lengthening it - and a delayed tick is a slightly stretched note,
which M3wP can occasionally hear. Not a late tick, and not the same failure.

Shortening it means either splitting the fill into smaller DMA jobs, or
narrowing the `SEI` to the parts that actually race the interrupt. Neither is
urgent; both are cheaper to judge once something else needs the main loop.

## What buffering the song also fixes

**René reads the MIDI track off the SD card from inside the IRQ.**
`readVariLen` calls `bigglesReadByte`, and it is called from the tick right
after `handleEvent`. Most of those reads come out of bigglesworth's buffer,
but every sector boundary is a real card read, and a card read landing inside
a dense burst of events is a tick that misses its deadline.

That is what the red border was. `flgRenLate` is sticky from the first late
tick, so one stall in a busy bar paints the border red for the rest of the
run.

**Measured, not argued.** Playing `robot` - 48,228 bytes of MTrk, 96 PPQN at
112bpm, so 179 ticks a second:

| build | first late tick |
|---|---|
| before the sample envelope | 78.2s |
| current | between 45 and 50s |

Both go late, which is what rules the envelope out as the *cause*. The gap
between them says the envelope narrowed an already thin margin, and that is
one run each on a timing-variable device - suggestive, not settled. Buffering
the song should make the question moot rather than answered.

**The restart is still doing it the slow way.** `flgRenRsrt` sends `main`
back through `resetSong` and `loadSong`, and `resetSong` closes the file - so
looping a song reopens it and reads the whole thing off the card again, now
including a second copy into chip RAM.

`rewindSong` exists and is one assignment, but a restart cannot just call it:
`readHeader` also seats the division and the tempo, and meta events will have
moved the tempo since. Doing this properly means saving that state at load and
restoring it alongside the cursor. Worth doing, not urgent, and it is a
different job from the one above.

**Delia is unaffected by the buffering** - it has no MIDI file, its events
arrive over the network. It DOES get the deferred note-on, because that is in
`sandy`, and it wants the same listening check: a note that starts one poll
late rather than immediately.

## Per-note clocks start when the voice sounds

**The rule, which is the part that outlives the fix:** anything clocked per
note - envelope, glide, and whatever comes after - starts from the moment the
VOICE sounds, not from the moment the EVENT is handled. Those were the same
instant until the note-on DMA moved out of the tick, and nothing in the code
said which one it had been relying on.

`VAL_BEN_ENVP_PEND` is what enforces it. `_benitoDACEnvOn` seats it instead of
ATK, and `_benitoDACEnvStep` - the DAC walk, which already visits every sample
voice on every tick - promotes it to ATK when `flgSndGate0` says the voice
started, then falls straight into the attack so the first step lands on the
very tick that saw it. Nothing steps while pending, and nothing needed a
callback from sandy back into benito.

**`_benitoDACEnvOn` clears the gate itself**, and that is the part that is easy
to get wrong. `sandyStart` does clear it, through `sandyStop`, but it is called
well after the envelope is seated. In Delia the modulation tick is an interrupt
and the note on is not, so a walk landing between the two would find the gate of
the note being REPLACED still up and promote a note that had not begun. Cleared
before the phase is seated, the worst an interrupt in the middle can see is the
old phase with the gate down, which is a state nothing acts on.

The phases were reordered while they were being touched - IDLE, HELD, ATK, REL,
PEND - so that "does this voice want a tick" is one compare rather than two, in
the step, in the level apply and in `_benitoEnvCheck`. The step's common case is
now cheaper than it was before the pending phase existed.

**A note off while pending needs nothing extra**, which was worth checking
rather than assuming. With no release the `@dstop` path calls `sandyStop` -
cancelling the deferred start - and writes IDLE. With a release it seats REL,
and REL stepping down from a gain of zero underflows on its first tick and
lands on `@fin`, which is the same `sandyStop` and the same IDLE one tick
later.

### Where portamento hooks

`@promote`, and nowhere else. That is the one place in the engine that knows a
particular voice has just begun making sound, and a glide wants exactly that
signal at exactly that moment.

### `test/denv1`

Built with it, because nothing tested the sample envelope at all - `env1` is a
SID fixture and the two envelopes share only their controller numbers.

    python tools/mkmidi.py denv1 --out test/denv1.mid
    python tools/mkbank.py drums --mid test/denv1.mid --out test/denv1.mma \
        --base none --chan 9=DAC:0,PKEY

Six parts on one DAC voice. Part 0 is the reference, 1 sweeps CC 73, 2 sweeps
CC 72, 3 retriggers a voice that is still gated, 4 fires the shortest notes a
MIDI file can express, and 5 is part 0 again - which is what says 3 and 4 left
nothing behind.

It went through two wrong shapes before it was any use, and both are worth
remembering because both looked like engine faults:

- **A 170ms kick against attacks of 51ms, 346ms and 2.7s.** Two of the four
  test points were over before the envelope had done anything, so three hits
  sounded nearly the same and the report was "it barely fades". The sample has
  to outlast the longest thing being measured; note 36 is the open kick, cut at
  1250ms.
- **An "ordinary hit" that was not.** Part 4 set CC 73 and never put it back,
  so the hit meant to prove the channel had recovered was itself running a
  346ms attack. It came out quiet, which is exactly the symptom that part
  exists to rule out. CC 121 lands before it now.

Both were found by ear, on hardware, by someone who could not tell where in
the file they were - which is why René now prints the beat, top right.

**What it is honest to expect.** Parts 3 and 4 are FAULT tests, not level
tests. The clock error this item fixes is under a millisecond in René, because
`sandyPoll` follows the tick closely, and the envelope starts from a gain of
zero whether or not it was promoted early - so nothing about it is audible.
Delia is the one that can stretch it, since `nigelPoll` runs first and network
traffic pushes the poll out; even there it is a few milliseconds against a
39ms attack. The reason to do it was never the envelope. It was that portamento
- a pitch that is supposed to be somewhere specific at a given moment - turns
the same few milliseconds into a wrong note.

## ~~One flag for the raster debug~~ - DONE

`DEF_SYN_RASTDBG` and `DEF_SYN_BEATS` in `austin.s`, both off. Two rather than
one, because they are different kinds of thing: the border says where the TIME
goes and is only ever useful to whoever is changing the engine, while the beat
counter is useful to whoever is listening. Both build both ways - a guard that
only compiles one way is a trap, so it was checked rather than assumed.

**Neither was ever expensive, and that is worth writing down so nobody switches
them off for the wrong reason.** A border write is four cycles. The beat print
is under a thousand cycles twice a second at 120bpm - five parts per million of
a 40MHz machine - and it runs in the main loop rather than the tick. They are
off because scaffolding does not ship, not because they cost anything. Turning
them off saved 131 bytes in René and 17 in Delia.

There WAS no console or serial output on the machine, and now there is - see
`DEF_SYN_TTY` below. Nothing writes `$FFD2`. The printing that scrolls past
while a fixture is built is `mkbank.py` and `mkmidi.py` on the host, which
never go near the MEGA65.

### The original note

**Small, and it has already leaked once.** The border scaffolding grew a piece
at a time and now spans two files and both programs:

| colour | where | what |
|---|---|---|
| black | `rene.s` | between IRQ entries |
| white | `rene.s` | the IRQ is working |
| light blue | `rene.s` | inside `handleEvent` |
| red | `rene.s` | sticky, from the first late tick |
| light green | `sandy.s` | a deferred transfer is running |

The green is the problem: `sandy` is **shared**, so Delia paints it too, and
nobody asked it to. It showed up the first time Delia was played after the
deferred note-on landed.

So one flag in `austin.s` - the ground both programs stand on, which is
exactly the scope - guarding every one of these. `DEF_RENE_IRQDBG` is the
precedent for the idea and the wrong scope for this: it is rene local, and
this crosses both programs.

Worth keeping the colours themselves. They earned their place this session:
the late tick was found by watching red, and the cost of the fix was
confirmed by watching green move out of the IRQ. It is only that they should
be switchable, and off by default in something a tester runs.

## The remaining controllers

Three, and the order matters because the second depends on the first.

### ~~Legato, CC 68~~ - DONE

Built on both devices, exactly as sketched, and it is written up in
`STRUCTURE.md` under "Legato changes the pitch, not the voice". `test/leg1`
gives each device four parts: a reference, an overlapping phrase, an arpeggio
and CC 121 putting it back.

**One thing came out of building it that was not in the sketch.** Legato playing
means notes OVERLAP, so a note off arrives for a key the voice has already left
behind - and a DAC note off stopped the voice whatever key it named, which would
have killed every legato phrase on its first release. It now matches on
`valBenDKey0`, but only on legato channels.

That leaves a real asymmetry worth someone's decision later: the SID side has
always matched on the key, non-legato DAC channels still do not, and the same
argument applies to them. It was left alone because changing it changes how
every existing file behaves, which is a different job from adding a controller.

### ~~Portamento, CC 5 and CC 65~~ - DONE

There is no portamento anywhere - for SID either, not just the sample
channels. Both ends need the same three things: a target pitch, a current
pitch, and a step to walk one to the other. SID has the easier end, since it
already rewrites its frequency registers continuously for vibrato and the wave
tables. On the DAC side it is a **third source feeding `_benitoDACRate`**,
alongside bend and vibrato, and composes with them the same way - they all
reduce to a pitch offset in 256ths of a semitone applied before the rate is
rebuilt.

**Built as a TIME, not the tempo locked step size sketched above**, and the
reason is the clock. That sketch was written while René stepped modulation once
per MIDI tick, so tempo locking was what came free. A fixed 250Hz clock in both
programs turned that around: a rate in real time is now the thing that costs
nothing, and a glide that changed length when the tempo changed would be the
surprise. CC 5 indexes the same geometric table the envelope uses - 4ms to two
seconds - for one semitone rather than the whole gain range. CC 65 is the
switch. Entry 0 crosses a semitone in one tick, so portamento on with a time of
zero is a jump, which is what CC 5 of zero has to mean.

The glide is per voice and runs from `old - new` toward **zero**, so the pitch
on the tick a legato note arrives is still exactly the note that was sounding.
Three bytes: a fraction below the 256th, then the signed 16-bit offset the pitch
routines already take. The fraction is not decoration - at 250Hz a two second
glide moves half a 256th a tick, and with nowhere to keep that half the slowest
four table entries would all round to one and collapse into each other.

Measured on hardware: CC 5 = 40 is 39ms a semitone, so an octave should take
468ms. `valBenVPrH0` read `F4 F7 F9 FC FE 00` over 460ms, and `0B ... 00` over
470ms coming back the other way.

**Legato was built first for the trigger rule**, and that paid off exactly as
expected: glide when the note continues, jump when it does not, with no new
decision to make.

### ~~Loop suppression~~ - DONE, and it moved to a pedal

**M3wP's call and the right one**: it went on **CC 67**, the soft pedal, with
CC 80 kept beside it. The argument was ergonomic and it beat the tidier one -
suppression is a decision made DURING a note, both hands are busy, and a foot is
the right limb. CC 67 is unimplemented here and never likely to be wanted, so
nothing was displaced.

The objection raised and answered: soft pedal down means *quieter* to every
pianist alive, while suppression can make a sample louder. It is the wrong name
for what it does on a cymbal - and nobody will reach for it there. On a
sustained wind or an organ, which is what it is for, letting the loop go IS how
the note closes out nicely, and the pedal reads correctly.

**Clearing `flgSndLoop0` was not enough on its own.** A looping sample's first
run is deliberately capped at the end of its LOOP rather than its data, so the
tail is never read - which is right for normal playback and exactly wrong here.
`valSndEnd0` keeps the sample end per channel now, and `sandySuppress` sets the
remaining count to `end - src`: finish the iteration you are in, then play on
through the tail.

Streaming and resident channels needed **opposite** treatment, which was the
trap. A streaming channel's `$D720` loop bit makes the RING wrap and is set
whether the sample loops or not, so touching it would stop the channel dead. A
resident one has its whole sample in the ring with the hardware looping it and
is never polled again, so `$D720` is the only place its loop exists.

Measured on hardware. The trumpet loops at 42092 for 1770 and is 63184 long, so
there are 19322 samples of tail - 438ms, plus 93ms of drain. The pedal pressed
two seconds into a sounding note cleared `flgSndLoop0` on the tick it arrived
and the voice stopped 550ms later against 531ms predicted, four seconds before
its own note off.

The trumpet has since been replaced by a generated saw, because its source does
not allow redistribution. The saw keeps the loop start and the 19322 samples of
tail, so these timings still hold.

### The original sketch, kept for the reasoning

Loop suppression, CC 80

From the ProTracker gap analysis: the one MOD effect worth having that we do
not, once arpeggio turns out to be legato.

`flgSndLoop0` is already per channel state, set from the parameter block at
`sandyStart`, so this is a channel override on the same `$FF` sentinel the
envelope controllers use. CC 80 is General Purpose 5 and free; the project
already established general purpose controllers for device specific things
when CC 16 became filter cutoff.

**Name it suppression, not "loop on/off", because it only goes one way.** It
cannot invent loop points a patch does not define, and calling it a toggle
would promise that it could.

**It is a release control, not just a one shot switch.** A sample can carry
data after its loop, and in normal looping playback that tail is **never
heard** - the loop runs until something stops it and playback never reaches
the end. Suppressing the loop is the only way to hear it, so one sample can
hold two endings and a controller chooses between them.

That is worth more than the tracker effect it came from, and it is what makes
the collision under **Bank layout** worth resolving rather than working
around.

#### How it reaches a running note

**Clearing `flgSndLoop0` is not enough, and on its own it does the opposite of
what is wanted.** `_sandyTakeParams` seeds `valSndRem0` with `lstrt + llen` -
the first run ends at the **loop end**, not at the end of the sample - and
`_sandyRewind` reseeds it from `valSndLpLen0` on every pass after that. So the
source runs out at the loop end every time round. With the flag set the refill
rewinds; with it clear the refill falls into `@silence0`, pads the half with
silence and arranges for the channel to stop. Clear the flag mid note and the
note does not release through its tail, it **stops early**.

Suppression is therefore two writes, not one:

- clear `flgSndLoop0, X`, and
- reseed `valSndRem0` to `end - src`, so the run carries on past the loop end
  to the end of the sample.

That wants one piece of per channel state sandy does not keep - the sample's
end address, four bytes times `VAL_SND_NUMCHAN`, sixteen in total.
`_sandyTakeParams` already holds `valSndPSrc` and `valSndPLen` and can work it
out there.

The rest is already safe. The flag is read at `@empty0`, inside a refill, so a
clear landing between refills is seen by the next one; and `flgSndPure` is
decided from the flag at the top of a half fill, so the `_sandyDouble`
replication path cannot be entered on a stale answer.

**It is heard late, and that is inherent.** Up to two halves of
`SIZ_SND_CHUNK` are already committed when the controller arrives, so the loop
keeps sounding for that long before the tail starts. At the rates these patches
use that is a few hundred milliseconds - fine for a release gesture, and the
reason this is not an effect to sequence tightly against a beat.

**The unrolled case needs no exception after all.** `end - src` reaches the
tail whether the loop was unrolled or not, because the tail sits after the last
copy and the alignment padding is outside `len`. The cost is playing out the
remaining copies first, and that is bounded by the one chunk the expanded
region fills - smaller than the buffering delay every suppression already
carries. One rule covering both is worth more than a rule with a case in it,
and the exception can be reinstated if the unroll turns out to disagree.

#### Where it meets the release envelope - this is the documentation

Note off already starts the DAC volume fade CC 72 sets, with `sandyStop` when
the gain reaches zero. That fade and this suppression are independent, and a
tester meets them together:

- **Release short, loop suppressed**: the fade is over before the tail is
  reached, so the tail is never heard. Not a bug, and it will be reported as
  one.
- **Release long enough to cover the buffering delay and the tail**: the tail
  sounds under the fade, which is the sound the feature exists for.

So the tail is an alternative release **only when CC 72 is long enough to let
it play**. The two controllers are one gesture in practice and want documenting
as one.

Worth keeping in mind while building it: CC 80 could also be read as a channel
**mode** consulted at note off - "this channel's notes release through their
tail" - which removes the timing race, since the suppression would then happen
exactly where the fade starts. It is not an alternative to the running note
behaviour and needs no extra machinery; it is the same two writes triggered
from note off as well as from the controller.

### Not doing: set sample position, ProTracker 9xx

Recorded because it looks like a gap and is not one.

It is not a technical problem. `sandyStart` sets a channel up while it is
disabled and says so - "the play pointer can be written without the read back
wait a running channel needs" - so an offset at note on is nearly free, and a
tracker only ever sets one at note on anyway.

**The need is gone.** `9xx` exists because a MOD had 31 samples and 64KB, so
slicing one long sample into many was how you got a kit at all. We have 127
patches and no practical length limit since attic streaming landed. The thing
it was a workaround for is not a constraint here.

There is a second reason not to reach for it even so. The application is beat
slicing, which needs a different offset before *every* note, so a controller
arriving after its note on plays the wrong slice - audibly wrong,
non-deterministically, and blamed on the synth. Compare the envelope
controllers, which degrade gracefully: a late one simply lands on the next
note.

### What runs on what clock

| | clock | why |
|---|---|---|
| wave and pulse tables | tempo, 128th | timbre is part of the rhythm |
| **portamento** | **tempo, tracker style** | a glide per row is a real musical idiom, and consistent with the tables |
| pitch bend | fixed time, ~200Hz | a performance control off a wheel; stepping is audible |
| vibrato, CC 1 | fixed time, ~200Hz | `STRUCTURE.md` forbids tempo locking it |

All four rows are built. Portamento's placement in this table was the decision,
and it went the other way in the end - see the section above for why the clock
change turned tempo locking from the free option into the surprising one.

## René should be configurable - C

If applications are to embed René, they need to trim what they do not use.
There are five build switches today - `DEF_RENE_USEMINI`, `DEF_RENE_IRQDBG`,
`DEF_DELIA_USEDHCP`, `DEF_NIG_FLIPSVC`, `DEF_SND_USEALARM` - and they exist
because somebody needed each one, not as a policy.

| knob | why an embedder wants it |
|---|---|
| `SIZ_SND_CHUNK` | `$400`, measured. The rings are 2K each now rather than 32K, so the footprint argument this row used to make is mostly already banked |
| sample support at all | a game with no sample patches should not carry `sandy` or the rings |
| the display | René draws every pass; an embedded player wants none of it and the CPU back |
| the disk loader | a game that links its bank in does not need `bigglesworth`/`minime` |
| number of DAC channels | four rings is 32K; two is 16K |
| number of SID chips | not every machine or every score wants four |

The display knob is the least obvious and possibly the largest: unconditional
work on a path that runs constantly, where an embedded player wants the frame
back for the game.

None of it is hard - it is `.if` around things that are already separate
modules. The value is that it makes "use the engine in an application" a
supported thing rather than a fork.

## GoatTracker compatibility, three separate things

Anyone arriving from GoatTracker brings expectations, and three of them are
unmet. They are different sizes and only one of them is a format change.

### Pitch offsets in the wave table

GoatTracker's wave table carries a pitch column beside the waveform, so an
instrument can arpeggiate or bend without anything outside the patch. Ours
carries the control register and a delay and nothing else.

**Probably a new table rather than a wider one.** The wave entry is two bytes
and both are spoken for, so adding a column means either a third byte per entry
- which changes every existing patch - or a separate table with its own record
type, stepping on the same clock. The second is how the pulse table already
works, and the pulse table is the precedent to follow rather than a coincidence.

**Both absolute and relative**, which is what GoatTracker offers and therefore
what anybody arriving from it will expect. That settles the question this entry
used to leave open - it is not a choice between an arpeggio and a bend, it is a
command byte with two modes, and the format has to carry the distinction from
the start rather than gain it later.

**The wave table cannot absorb it**, which is the other half of why it is a new
table. A wave entry's `Left` goes straight to the SID control register, so its
bits are the chip's and not ours to reallocate - freeing `TEST` behind a hard
reset feature would win one bit, in the wrong byte, at the cost of coupling the
table format to an unrelated feature.

### The pulse table has no bounce, and no coarse step

Two complaints, one cause. A sweep runs one way and stops, so a PWM that should
breathe in and out has to be written twice - and because the step is per pulse,
moving the width across the register takes something like **32 delay entries to
shift it by 16**. That is not a table anybody wants to author by hand.

`FORTESTERS.md` already documents both as known - "Sweeps do not bounce" and
the sweep-rate section - which means they have been described rather than fixed.

**There is room, and it needs no format change.** Read out of
`_benitoProcPPls`, the command byte decodes as:

| command | meaning | spare |
|---|---|---|
| `$00` | no-op | — |
| `$01`-`$0F` | delay, that many pulses | — |
| `$10`-`$1F` | SET, low nibble is the width's top four bits | none, the nibble is data |
| `$20`-`$2F` | SWEEP, `data` is the signed rate | **the low nibble is never read** |
| `$30`-`$FE` | reserved, advances like a no-op | **207 whole commands** |
| `$FF` | jump, `data` is the target | — |

So the sweep already carries **four unread bits**. Both writers - `mkbank.py`
and InsDesigner - emit `$20` flat, so every patch in existence has them at zero,
and any meaning given to them only has to make zero mean what it means today.
A bounce flag is one of those four bits and nothing else moves.

**A "continue" entry after the sweep would be the worse answer**, and it is
worth saying why: it costs a table entry per sweep in a table that is short, and
it breaks the property that one entry is one idea - a reader would have to look
at the *next* entry to know what this one does. The flag is free and local.

**What bounce actually needs deciding is the RANGE, not the bit.** The sweep
saturates at `$000` and `$FFF` today and the clamp code is already there, so
"negate the rate instead of clamping" is nearly free - but a full-register
bounce is a very wide PWM, and what a patch usually wants is to breathe inside a
narrower band. Somewhere to keep that band is the only part with a cost, and the
three remaining spare bits or one of the 207 free commands are both candidates.
Decide the range first; the encoding follows it.

#### The proposal

Three additions. Each is tied to one annoyance, each reads as today's behaviour
when its bits are zero, and zero is what every existing patch holds.

**`$2N` — SWEEP, with the low nibble as flags.** `$20` stays exactly what it is.

| bit | name | effect |
|---|---|---|
| 0 | `BOUNCE` | at a bound, **negate the rate** instead of clamping |
| 1 | `ONCE` | on reaching a bound, set the rate to zero and stop there |
| 2-3 | — | reserved, must be zero |

`BOUNCE` and `ONCE` together are a bad entry; take `BOUNCE` and ignore `ONCE`.
`ONCE` is worth its bit because "sweep up to here and hold" currently needs a
second entry to zero the rate, and that entry has to be timed by hand.

**`$30` — BOUNDS.** The data byte is two nibbles, `$LH`:

    low bound  = L << 8
    high bound = (H << 8) or $FF

Sixteen positions each, spanning the register, in one entry. It is **voice
state**, not part of the sweep, so one entry at the top of a table governs every
sweep below it. Default `L = 0, H = $F` — the whole register, which is the
saturation the code already does, so a table that never sets bounds is unchanged.

It must be **re-seeded at note on** along with the rest of the pulse state -
the block in `_benitoNoteOn` that already clears `valBenVPli0`, `valBenVPlc0`,
`valBenVPsw0` and seeds the width to `$800` - or one note's bounds leak into
the next note on that voice. `L > H` is a bad table:
take it as the full range rather than inventing a behaviour for it.

**`hrp` in the voice patch — how the width STARTS.** Low nibble:

| value | at note on |
|---|---|
| 0 | `$800`, a square — what happens today |
| 1 | **leave it alone**, so the width carries on from the last note |
| 2 | **random** |

**Random is the FULL register**, deliberately, and does not honour `BOUNDS`.
Bounds are set by a table command that has not run at note-on time, so honouring
them would mean moving the bounds into the patch as well - coupling two features
that are otherwise independent, to fix something a following `SET` or `SWEEP`
collects back within a tick or two. M3wP's call, and the reasoning is worth
keeping: *we can't do everything for the users*, and under ordinary use the
difference is not audible.

High nibble reserved. This is the one thing that **cannot** be a table command:
`_benitoNoteOn` seeds the width before the table runs, so an entry asking to
keep the current width would arrive after it had already been thrown away. It
has to be read at note on, which makes it a property of the patch.

And the patch has room already. `hrt` and `hrp` are declared in
`BEN_VPCH_CORE`, written as literal zeros by `mkbank.py`, and **read by nothing**
— only `atk` is referenced by name, with the ADSR taken as a run from there. Two
spare bytes per voice patch, in the format since it was designed, and `hrp` is
*hard restart pulse*.

**`hrt` stays reserved and is not to be reused** - except for the hard
restart's TEST flag it was kept for, now planned: see *The SID noise register,
and `hrt`*. M3wP's observation is that the
MEGA65's SIDs may not need a hard restart at all - they do not show the envelope
lock-ups the technique exists to work around - but the field stays put against
the possibility that some core or some chip does. A reserved byte costs nothing
until it is spent, and spending it is the step that cannot be taken back.

Restarting every note at the same width is the wrong default for a PWM patch and
always was: repeated notes come out identical, which is the machine-gun problem
under a different name. `1` gives an evolving pad for free, and `2` thickens a
repeated note without a table entry anywhere.

#### What it costs

Two new per-voice bytes for the bounds - 24 bytes of RAM across twelve voices -
and three small pieces of code: negate-or-zero at the two saturate paths, which
already exist and already compare against a limit; the limit becoming a variable
rather than `$000`/`$FFF`; and one more compare in the command dispatch for the
one new command. `hrp` costs a read at note on and a branch.

Nothing in the record layout changes, no existing patch reads differently, and
`$31`-`$3F`, `$40`-`$FE` stay reserved.

#### What is deliberately not in it

**A long delay command.** It was in an earlier draft of this on arithmetic that
was wrong: the complaint was read as a staircase of sixteen `SET`s at two delay
entries each, where it was a sweep of 16 per tick, which from `$800` to `$FFF`
is 128 ticks and about nine delay entries. Nine is still too many - but `BOUNCE`
and `BOUNDS` remove the reason for them entirely, since a breathing PWM becomes
`SET`, `BOUNDS`, `SWEEP` and runs for ever where today it is a delay chain that
eventually stops. A command earning its place only in the cases the other two
already cover is not earning its place.

**A rate multiplier.** The rate is already a signed byte applied per pulse, so
±127 crosses the whole register in thirty-two pulses - fast sweeps are not the
problem and a multiplier would be a bit spent on a complaint nobody made. The
two reserved flag bits are there if that turns out to be wrong.

**A bounds command that takes a full 12-bit pair.** It would need two data bytes
and the entry is two bytes total. Sixteen positions is the granularity the SET
command's own nibble already offers, so it is the granularity the table thinks
in.

### Importing GoatTracker instruments

M3wP's TODO, and unscoped: it is not clear yet whether a `.sng` can be read for
its instruments, whether the `.sfx`/`.ins` route carries enough, or whether
GoatTracker can export a patch at all. **Find out what the file actually holds
before designing anything** - `sbiimport.py` was easy only because an SBI's
eleven bytes happen to be our eleven, and there is no reason to expect that
twice.

The wave-table pitch column above is a prerequisite for any of it being faithful:
importing an instrument whose arpeggio silently vanishes is worse than not
importing it.

## A mixer section in the device settings

The mixer is the one part of the audio path with no controller and no chunk
behind it. `valMnchLLVol` and its three siblings in `munch.s` are the digi
sources, `valHrbMixer` in `herbie.s` is the OPL, `valMnchMsVol` is the master,
and every one of them is a constant that can only be changed by rebuilding.

It belongs in the **device config chunk**, alongside two things already
waiting there: `valBenDSid0`'s wiring table and `valBenDPan0`'s power-on pan
both carry a comment saying the chunk is meant to own them eventually. Those
three are the same kind of fact - how this particular machine's audio path is
put together - and they should arrive by the same route.

It is also **the only way to pan a SID**. The four chips are wired
`R, R, L, L` and there is no per-voice opposite-side volume to correct it
with, so their placement is a mixer question or it is nothing. `bal1` runs
into this every time: judging three sources against each other is harder when
one of them is hard right and cannot be moved.

## Chorus configuration - the dual voice

**Designed in [OPL.md](OPL.md)**, under "Dual voice, which is our chorus". Not
started, and it had no entry here at all until M3wP noticed the gap - the
design lives in the FM document because that is where it was worked out, but it
is not an FM feature.

A dual voiced channel claims **two voices on its own device** and detunes the
second, and the beating between them is the chorus. It goes in the **device
map** beside `POLY` and `PERKEY` rather than in the patch, so any patch becomes
dual without a second patch being authored, and the map names a second patch
index with `$FF` meaning the same patch again.

Three things make it cheap. The detune is an addend on `valBenPBOf0`, which is
the array bend, vibrato and portamento already arrive through, so there is no
new arithmetic. The motion that a delay line would give is instead the second
voice's vibrato run 180 degrees out of phase, which is one bit per voice. And
on the SID the second voice can sit on a **different chip**, so it is detuned
and stereo for nothing - the OPL is mono and gets detune only.

**The cost is polyphony and it is the real design work.** A dual voiced OPL
channel plays four notes rather than nine, or three under rhythm mode, so voice
stealing starts to matter in a way it does not today. Both halves have to be
stolen together: a half stolen dual voice is a detuned note playing alone,
which is worse than either outcome.

**CC 93 is where it is exposed**, in its own device unit rather than the FM
one, so it reaches every device.

Two things to settle with it rather than after it: the map bytes it needs come
out of the same spare space **bank select** wants, and note-on delay is
reserved in the map and off - it thickens an attack and smears the transient,
which on a percussive patch is the character.

## Pulse width on a controller - CC 12 and CC 44

**Not started.** M3wP's, 2026-09-08, and the reasoning is worth keeping because
the first two answers to it were both wrong.

**What it is for.** The pulse table is patch data - it says what the instrument
IS. A controller is performance data - what the player DOES. No table can
express "open the PWM across this phrase and close it again", because a table
has no idea a phrase is happening. That gap does not close with more table
features.

**What it is NOT for.** Sweeping across several notes, which was the first
answer and is already covered: `hrp` KEEP carries the width across a note on and
the table re-establishes the same rate, so a drift continues through a phrase.
`test/pulse2` part 5 is that.

### An offset, not an override

The second wrong answer was to have the controller take the width and suppress
the table. That owes a sentinel, a precedence rule, a story for CC 121, and an
answer for what a running sweep does underneath it.

An addend owes none of them, and it is the shape this engine already uses:
bend, vibrato and portamento all reduce to one signed offset that
`_benitoWrSIDFrq` and `_benitoDACRate` consume. Two consequences fall straight
out - **centre is zero**, so an untouched controller is bit for bit today's
behaviour and no existing patch changes; and the documented trap of a `SET`
being dragged off by a running sweep cannot arise, because the offset is not
competing with the table for the same variable.

The table keeps running inside its band untouched and the controller slides the
whole band. A patch bouncing in `B48` with the controller forward bounces in
`B8C` at the register.

### The numbers

**CC 12 with CC 44 as its LSB**, matching the CC 16 / CC 48 cutoff pair -
`12 + 32 = 44`. CC 70 is NOT available; it is filter mode and routing.

**Fourteen bits, and the reason is the register.** It is twelve bits wide, so a
14 bit pair shifted right twice lands on it exactly, at unit resolution across
the whole range. Seven bits would move the offset in steps of 32 while the
table's own sweep moves in steps of 1, and a coarse pulse width step is exactly
where a SID zippers.

Centre is **8192**, like pitch bend and unlike most controller pairs, because
the value is an offset and its neutral has to be mid scale. CC 121 restores
8192, not zero. Range is then +/- 2048 of the register, half of it either way.

### Where it goes

`_benitoPWWrite` is the only routine that touches `$D402`/`$D403`, so the addend
and its clamp go there and nowhere else. It takes a voice, so the channel comes
from `valBenVChn0, X` - which is what that reverse map is for. Two bytes a
channel for the pair, plus the LSB-remembering the cutoff already does for the
same reason: an MSB alone has to rebuild the whole value and an LSB refining one
has to know the MSB.

**One behaviour to document rather than prevent:** the clamp is at the register,
so pushing the controller hard flattens the top of a bounce against `$FFF` and
the motion audibly squashes. That is what an offset control does.

**And one thing it deliberately cannot do:** stop the table's motion. If a patch
wants "static here, shimmering there" that is a table entry's job. Override was
rejected for this and the trade is on purpose.

`mkmidi.py` already has `cc14` for the fixture.

## Version 1, then the documentation and comment sweep

**This is B, and it runs after C.** The pulse table, then the loaders, then
this - see **Order** at the top. It is the last thing before 1.0 is called and
it is not to be started early.

**This file is in scope.** M3wP could not find the outstanding work in it, and
the reason is that it keeps everything: reasoning, measurements and struck
through items sit beside the four or five things somebody could actually pick
up. The sweep empties it - the history summarised into
[HISTORY.md](HISTORY.md), and what is left here **actionable items only**, the
way its own opening line already claims.

The brief, verbatim:

> I want to reduce the amount of comment overhead and just get to the point.
> No lengthy discussion of historical details, just enough to know what, when,
> why, how and as matter of fact. No introverted conversations about decisions
> made just the choice and the reason, verbatim.

So the target is the choice and its reason - not the path taken to it, not what
was believed first, not what it replaced. History belongs in git and in
[HISTORY.md](HISTORY.md).

**Scope.** `STRUCTURE.md` is 84KB and the device split just moved a great deal
underneath it. Two stale sections turned up in one afternoon by reading rather
than by tooling - `herbie.s`'s header still describing the measurement rig it
stopped being, and the PAL/NTSC section carrying pre-measurement rates while
crediting the measurements for them. Both were found by eye, which is the
argument for doing this deliberately rather than opportunistically.

**Where to keep a sentence of history anyway.** Only where a reader would
otherwise undo the fix: `valBenDSid0`, wrong twice and inaudible at centre pan;
the two clocks that must never be folded into one; `_benitoBindVoices` letting
the last claimant win. One sentence each, not a paragraph.

**The headers written on 2026-09-08 are in scope and are the clearest example
of the problem** - `amy.s`, `robbie.s`, `benito.s` and `herbie.s` are all long
form, and the `;DEVSCAN:` notes are the shape to aim for instead.

## FORIMPLEMENTERS.md - the guide to embedding the engine

**Not started.** M3wP's, 2026-09-09. Pairs with `FORTESTERS.md`: that one is
for somebody driving the synth, this one is for somebody putting it in their
own program.

**It is B, and it cannot be written before C.** What an implementer is allowed
to configure *is* the build flags, so writing it first means writing it twice.

### `DEF_EFF_WAVTBL` needs a warning, not an entry - heard 2026-09-09

The name says "wave table" and an embedder reads that as "remove waveform
MOVEMENT for 213 bytes". It does not. **It removes the waveform entirely.**

`BEN_VPCH_CORE` has no waveform field - `atk`, `dcy`, `sus`, `rel`, `hrt`,
`hrp` and nothing else - so the ONLY source of a waveform byte is the wave
table. With the walker gone every SID voice takes `@skipwav` and plays
`VAL_BEN_DEFWAVFM + 1`, which is `$21`: a bare sawtooth with the gate on.

**Sync, ring modulation, pulse, triangle and noise are all bits of that same
byte, so all five go with it.** That is the part nobody would predict from the
flag's name.

`demo1` shows it twice over in one part. Its lead is a hard sync pair - channel
1 carries the melody as a *silent modulator*, channel 0 is the audible carrier
tuned a nineteenth above, and the timbre comes from the carrier's oscillator
being restarted. Drop the wave table and the carrier loses sync and plays a raw
sawtooth **a nineteenth above the tune**, while the modulator that was meant to
be silent becomes audible. M3wP's word for it was "terrible", and it is
correct.

So `FORIMPLEMENTERS.md` states it as a warning: this flag is for a build that
uses no SID timbres at all, not for one that wants static ones. **There is no
way to ask for a static non-sawtooth waveform today** - if that is ever wanted
it is a `wav` byte in `BEN_VPCH_CORE`, not a flag.

### Both listening tests passed - 2026-09-09

The effect flags went in on size evidence and a green matrix, neither of which
can tell a removed branch that EXITS from one that falls THROUGH. Both ran on
hardware, driven through the key buffer with nobody at the keyboard:

- **All thirteen off, all three devices in.** Dead flat, as intended - no
  wobble, no glide, no fade, and nothing moving inside a note. Timing and
  arrangement unchanged. The build also printed **no `CLOCK` lines at all**:
  `MODCLK` and `PULSECLK` both resolve to zero, so neither engine tick has
  anything left to do, which is exactly the signal george needs.
- **`DEF_EFF_DACENV=0` alone.** Drums "simpler, less character, no performance
  issues" - they cut cleanly rather than fading, with no click at the end of a
  hit and nothing disturbed on the SID side. The click is what would have meant
  the release path came out without the gate closing behind it.

### What it has to carry, and why each is a gap now

- **A memory map, for both programs.** [DELIA.md](DELIA.md) has the only one in
  the tree and it is Delia's; Rene has none. It has to cover the parts nothing
  currently writes down together: the pages below the program (`$0300`
  bigglesworth's file name, `$0400-$05FF` its sector buffer, `$0200-$02FF` and
  `$0600-$07FF` free), the program itself at `$0801-$CFFF`, and high memory
  above the screen.
- **What claims memory by EQUATE rather than by the linker**, which is the part
  that will bite somebody. `ADDR_NIG_RXFRM` and `ADDR_NIG_TXFRM` are `$EA00`
  and `$F200`, 1514 bytes each, and the linker knows nothing about either -
  they are legal only because `$01` is `$1D`. An implementer who puts their own
  data there gets no error, just a corrupted frame.
- **What is NOT Benito.** The ethernet buffers, bigglesworth's two pages and
  the screen belong to modules an implementer may or may not take. The engine's
  own footprint has to be separable from theirs or the flags are pointless.
- **Zero page.** Which locations the engine claims and which are free.
- **The entry points and the tick contract** - what to call, and that modulation
  wants a true 250Hz rather than a MIDI tick. Rene got that wrong for months.
- **The clock contract** - the four constants are a fallback and `quincyAutoCal`
  overwrites two of them at startup. An implementer who skips the calibration
  gets tuning that is right on one core and half a semitone out on another.
- **The build flags themselves**, and the dependency graph the `austin.s`
  resolution pass encodes.

## Split benito by device, then flag the engine - C

`benito.s` is the whole engine in one file and it no longer has to be.
`herbie.s` already proved the pattern from the other end - the OPL came out
clean because it was written outside from the start. The goal is that a game
embedding this can say **DAC only**, or **SID and OPL but no portamento**, and
get a binary that carries only what it asked for.

### Order, and why this one

Each step leaves a working build, and the flags are far easier to place once
each device's code is contiguous.

1. ~~**Move the three routines that are already in the wrong file.**~~
   **Done.** `_herbieNextVoice` and `_herbieAllocVoice` went across
   untouched; `_benitoSilenceOPL` went with them as `_herbieSilenceChan`,
   beside the `herbieSilence` it is the per-channel sibling of.
2. ~~**`amy.s` - the DAC.**~~ **Done.** `_benitoCalcSmpCtrl`, `_benitoCalcSmpRate`,
   `_benitoDACKeep`, `_benitoDACSwing`, `_benitoDACRate`, `_benitoInitDACs`,
   `_benitoDACGain`, `_benitoSetDACLvl`, the four `_benitoDACEnv*`,
   `_benitoDPrtStep`, all the `valBenD*` arrays and `recBenSPc0`/`idxBenSPc0`.
   Fewer tendrils than the SID set, so it is the one to cut first.
3. ~~**`robbie.s` - the SID.**~~ **Done.** The OPL patch records went
   across to `herbie.s` in the same pass - they had been sitting between
   the SID's voice patches and the glide table for no reason but the order
   they were written in.
   **`robbie.s` - the SID, as cut:** The `_benitoWrSID*` trio, `_benitoGetSIDBase`,
   `_benitoSVol`, the six filter routines, `_benitoInitSIDs`,
   `_benitoCalcBFrq`, `_benitoCalcSIDFreq`, `_benitoVExpr`,
   `_benitoScaleSus`, the wave and pulse table walkers, `_benitoVPrtStep`,
   `_benitoAllocVoice`, `_benitoNextVoice`, and the `valBenV*` state.
4. **Device flags** - `DEF_DEV_SID`, `DEF_DEV_DAC`, `DEF_DEV_OPL`, named for
   the `VAL_BEN_DEV_*` constants `devscan.py` already keys on.
5. **Effect flags**, `DEF_EFF_*`, last.

### What the measurement says, 2026-09-09

**The modules, measured with exported markers and the `.lbl` rather than
estimated** - an exported label costs no bytes, so it does not perturb what it
measures:

| | bytes | of Rene |
|---|---|---|
| `amy.s` | 2,833 | 10% |
| `robbie.s` | 4,279 | 14% |
| `herbie.s` | 5,623 | 19% |
| **all three** | **12,735** | **43%** |

**There is no BSS.** `m65.cfg` declares only `ZEROPAGE` and `CODE`, and nothing
in the tree declares a segment, so every state array is initialised data inside
the program image. Two consequences, and the first retires a worry this entry
used to carry:

- **Code and state come out together, automatically.** A device flag wraps the
  whole `.include` and that is the entire module - routines, voice state, patch
  records. There is no separate RAM question and there are **no `.if`s inside
  the device modules at all**.
- The saving is therefore known in advance: it is the row in the table.

**The work is fifteen routines, not ninety-seven references.** The core names
97 symbols across the three modules - DAC 20, SID 49, OPL 28 - but they
cluster:

| | |
|---|---|
| touch exactly one device | 7 routines, one `.if` around each, free |
| touch **more than one** | **15 routines** - this is step 4 |

The fifteen: `benitoInit`, `benitoModulate`, `benitoStop`,
`benitoAcceptPBPage`, `_benitoInitPB`, `_benitoNoteOn`, `_benitoNoteOff`,
`_benitoNotePatch`, `_benitoPrgChange`, `_benitoCCChange`, `_benitoPedalUp`,
`_benitoChanSilence`, `_benitoBindVoices`, `_benitoPBUpdate`, and
`_deliaChanRefresh`.

### Do all three devices in ONE pass, not one device at a time

**This corrects the order suggested earlier.** Every device flag has to edit
the same fifteen routines, so taking one device end to end visits all fifteen
three times over. The DAC looked like the easy start on reference count and is
the opposite on entanglement: **no routine touches only the DAC**, so every one
of its twenty references is inside a routine shared with another device.

So: pick `_benitoNoteOn`, do all three devices in it, get M3wP's eye on the
idiom, then sweep the other fourteen with it settled.

### Three layers of device flag, and what each is actually worth

**Per chip and per channel at the bottom**: `DEF_DEV_SID0` to `SID3`,
`DEF_DEV_DAC0` to `DAC3`, `DEF_DEV_OPL`.

**Pairs above them, and the pairing looks wrong on purpose.** The four SIDs are
wired `R, R, L, L` and the four DAC channels `L, L, R, R`, so adjacent chips
are the SAME side and a pair of them is mono. The stereo pairs are therefore
**A = 0 and 2, B = 1 and 3** for both devices. `DEF_DEV_SIDPAIRA` forces `SID0`
and `SID2` on.

**A whole-device flag above that**, which is the one that saves bytes.

**`sandy.s` belongs to `DEF_DEV_DAC` and is not under it yet.** M3wP's,
2026-09-09. The sample streamer is `.include`d unconditionally by both
programs, so every SID-only and OPL-only build carries the whole of it for
nothing - roughly **2,600 bytes**, which very nearly doubles what dropping the
DAC is worth. That figure is a label span rather than the exported-marker
measurement, and wants confirming the proper way: the same method read
`herbie.s` at 2,935 where markers said 5,623.

Six entry points reach sandy from outside it, and most are already covered:
`sandyStart` and `sandyStop` are amy's and benito's DAC arms, and
`sandySuppress` sits behind `DEF_EFF_LOOPSUP`, which already requires the DAC.
The three that are not are **`sandyInit`, `sandyIRQ` and `sandyPoll`**, in
`rene.s`, `delia.s` and `quincy.s`.

**Only the whole-device flag is a size win, and the layers below it are not.**
Worth stating so nobody is disappointed:

| | what it is for |
|---|---|
| `DEF_DEV_SID` off | **size**, the whole of `robbie.s` - 4,279 bytes |
| `SID0`-`SID3` | **correctness on a smaller machine** - do not allocate a voice that makes no sound, do not write to a chip that is not there |

Most per-chip code is a loop bound rather than instructions, so dropping a chip
changes a constant and not much else.

**AND A FLAG MUST NEVER RENUMBER VOICES.** `DEVICEMAP.md` puts the voice number
in the wire format - byte 1, bits 3-0, and WIDE lets a spread reach voice 11 -
so an existing `.mma` names SID voice 7 absolutely. Renumbering on a build
option would make that bank play somewhere else. **The per-voice state arrays
stay twelve wide in every configuration**; a sparse set of chips could not
compact them anyway, since pair A is 0 and 2.

### The build says what it contains - M3wP's, and it replaces size checking

An expected-bytes table goes stale the first time anyone adds a routine, and a
check that cries wolf is a check nobody reads. So the build reports its own
feature list instead, and there is nothing to maintain:

    FEATURES LIST:
      DEVICE SID 0, 2
      DEVICE DAC 0, 1, 2, 3
      EFFECT pitch control
    END FEATURES

**And a missing dependency fails in the same vocabulary**, which is the half
that earns it - the error names the line to add rather than the symbol that did
not link:

    Error: User error: REQUIRES FEATURE: EFFECT pitch control

Both are plain ca65 and both are tested: `.out` prints during assembly, and
`.error` fails the build with a non-zero exit.

**Flags are overridable from the command line**, so neither the harness nor an
embedder ever edits our source. Declared guarded:

        .ifndef DEF_DEV_SID
    DEF_DEV_SID = 1
        .endif

then `ca65 -D DEF_DEV_SID=0` wins. Tested by md5 on two object files. The
existing flags use `.define`, which **cannot** be overridden this way, so
converting them is part of step 4.

What is left for a script is only *did every combination build*, and
`devscan.py --strict` staying green.

## The base page - done, and what it turned up

The engine's zero page is relocatable. `VAL_SYN_ZPBASE` plus offsets,
`DEF_SYN_ZPPAGE` picking the page at run time with `TAB`, and the whole map
documented in one block in `austin.s`. Proved on hardware at page `$02`:
boots, goes fast, loads and plays `demo1`.

**Two pages up, not one.** `$01` is the CPU stack, so `$02` is the first legal
page and page 1 must never be handed to the engine. `austin.s` asserts that
`VAL_SYN_ZPBASE` stays inside its page and does **not** yet assert that the
PAGE is not `$01`. That is a two line hole left open on 2026-09-09 and should
be closed before `BEN_CONFIG` starts taking the page from an embedder.

**`$0000` and `$0001` are the CPU port, not zero page.** They are intercepted
by the processor itself, so with `B` at `$02` a plain `STA $00` computes
`$0200` and the fast-mode enable and the BASIC/KERNAL bank-out silently never
happen. Three of the four sites ran AFTER the `TAB`. All are `a:` forced
absolute now. **This is the one thing here the byte-identical check could not
have caught** - it assembles perfectly either way and fails as a machine that
never goes fast.

**The hypervisor restores `B` across `$D640`.** Not deducible from the source;
answered by `demo1` loading, which goes through bigglesworth's traps.

**The Matrix Mode monitor reads PHYSICAL addresses and does not apply the base
page.** With `B` moved, real page zero reads as abandoned and every live value
is at `$02xx`. Worth knowing before it costs somebody an afternoon of reading
zeros and concluding the engine is dead. The harness follows: keys go to
`$029F` and `valSynStat` is at `$029E`.

## BASIC 65 - DONE 2026-09-09, and the bug it exposed

M3wP's, 2026-09-09, and it is recorded as a position rather than a task
because there is no version of it that works today.

Embedding benito in a BASIC 65 program is wanted and is not close. Two
separate obstacles, and the second is the hard one:

- **Placement.** The buffers and the base page have nowhere sensible to go
  under BASIC, which has its own ideas about all of it.
- **The interrupt, which is the real blocker.** The ROM holds the CPU vectors.
  The C64 method of hooking `$0314` is not officially supported and we are
  asked not to use it; turning the ROM into RAM and overwriting is liked even
  less; and the prescribed method does not suit either, because **BASIC 65
  wants full control in reality** and would not tolerate the CIA being taken
  away from it. It appears to prevent the CIA being reprogrammed at all, and
  it must have a raster interrupt of its own.

The engine cannot live without generating its own interrupts - the audio DMA
alarms arrive at any time and have to be serviced - so "run on the raster
BASIC already has" is not a fallback, it is a different engine.

So: **listed as not supported, under investigation.** It goes in
`FORIMPLEMENTERS.md` in those words, with the reasons, so nobody spends a
weekend discovering the same three dead ends.

## george - DONE, and it LOADS the engine

**Built and heard, 2026-09-09.** `rene` plays a file and `delia` takes a
network; george does neither. It is the smallest program that embeds the engine
and makes a sound - and since tony, it does not contain the engine at all.

`make blob` produces **`obj/benito.bin`** - the engine with no program around
it, linked at `$2000` with a sixteen slot jump table at its first byte.
`make george` produces **`obj/george.prg`**, **2,090 bytes with no engine in
it**, and **`obj/george.mdt`**, the blob wrapped in an MDTF. george calls
`tonyLoad` before it touches anything else; the engine arrives at run time,
and then `INIT` and an A minor scale through `EVENT` with no bank, no song and
no file. Neither is part of `make all`; rene and delia are the products.

That is the point of it. **An embedder ships a small program and places the
engine where their own map has room**, which is not something a linked-in blob
can demonstrate.

`src/benito.inc` is the published contract. An embedder includes that, places
the blob, and needs no symbol table.

### What is real and what is stubbed

`INIT`, `SHUTDOWN`, `POLL`, `EVENT`, `TICK` and `CAPS` work. **`PLAY`,
`STOP`, `LOADBANK`, `LOADFILE` and `SETTEMPO` answer carry set** - they want
felicity's song reader and scott's bank path, neither of which is in the blob.
The slots are reserved and the contract is fixed; the machinery is not. Carry
is the answer everywhere so a caller tests rather than guesses.

A note on for a channel with no patch takes the engine's DEFAULT patch, which
is why `EVENT` alone makes sound and why the sound effect case needs nothing
else.

### Sizes, for anyone budgeting

| | bytes |
|---|---|
| blob, everything in | 20,862 |
| blob, no DAC | 14,522 |
| blob, `DEF_SYN_CLOCK=2` | +1,900 |
| george.prg, engine LOADED | 2,090 |
| george.mdt | 20,927 |
| tony, in george | 1,502 |
| tony, `DEF_TNY_SEGM=0` | 1,170 |

george was 27,007 with the blob linked in.

### `DEF_SYN_CLOCK` - the note table is TUNING

`benitoInit`'s first act is `_benitoCalcSIDFreq`, which builds the whole SID
frequency table from `valBenSIDCS`. PAL constants on an NTSC machine put every
note **two thirds of a semitone sharp**, which is what M3wP heard as "pitchy".

| | |
|---|---|
| 0 | ASSUME the compiled fallback, which is PAL |
| 1 | PROBE `$D06F` bit 7. Exact for either standard as shipped. **The blob's default** |
| 2 | MEASURE with `quincyAutoCal`. Two seconds, ~1,900 bytes, and the only one that survives a core whose dividers are not stock |

austin defaults to 2, which is what rene and delia already do.

**The engine never touches a screen** - an embedder's could be anywhere or
absent - so in mode 2 it reports on the BORDER instead: fades up the C64 grey
ladder, a colour per measurement pass, then GREEN for measured or RED for the
fallback, then fades back. `$D020` is one fixed register on every machine,
which is the whole difference. Between passes only: `_quincyMeasDMA` is
counting cycles and a border write costs cycles.

### The deployment M3wP is actually building for - 2026-09-09

Two layouts, and the engine has to serve both. **This is the only place they
are written down.**

**Nominal**, with room for four or five screen layers and character tiles:

    $010000  tiles
    $012000  benito, MAPped back to $002000 on call
    $019000  screen
    $01E000  audio rings, $0400 per channel
    $00F000  the shim, in bank 0 and never mapped out
             colour RAM shifted 2K to make room
    zppage   $02

**Constrained**, if costs have to come down:

    $00D000  audio rings BEHIND I/O, $0200 per channel
             high code, then the shim, all in bank 0
    benito   much smaller - OPL for drums, SID for music,
             samples for SFX only

Bank 0 is then I/O and core code. `fnmpage` and `bufpage` go unused in both -
M3wP has their own loader.

**As built the shim went higher than $00F000** - `$FC00`, hard against the
CPU vectors at $FFFA - because it is 956 bytes and that is the least useful
kilobyte in bank 0. It gives $F000-$FBFF back. `ld65 -D __SHIM__=` moves it
if a layout wants it elsewhere; `PHY_BASE` has to agree.

**As built the rings are still at $010000**, sandy's compiled default, which
is the 8K immediately below the engine rather than the $01E000 above. george
passes `ringbase` zero. Nothing collides, but the layout above wants the
`ringbase` field it already honours.

### A banked engine cannot own the interrupt vector

The vector would point inside the blob, and the moment the shim maps the blob
out that address holds whatever replaced it. The CIA fires and the CPU
executes somebody else's bytes. **It does not fail cleanly.**

So `BEN_CFG_NOIRQ` tells `INIT` to leave `$FFFE` alone, and the shim calls
`BEN_TICK` from its own handler. `TICK` does everything the interrupt does,
acknowledgement included - it reads `$DC0D` itself, because the engine
programs CIA#1 and a shim that had to know which timer fired would break the
day the engine changed timers.

**Do not do both.** `NOIRQ` plus letting `INIT` take the vector ticks twice and
doubles every tempo.

**The alternative was costed and lost.** A resident `sandyIRQ`, so audio DMA
alarms need no mapping, against mapping for everything: 512 byte halves at
11kHz alarm about every 11.6ms across four channels, each costing roughly
220us of refill, against a MAP round trip of some 22 cycles or 0.55us. A
quarter of one percent - and the faster split would also have put engine code
in the shim. **Just MAP.**

### phyllis - the shim. DONE 2026-09-09

**Built and heard.** The engine runs from `$012000`, mapped over `$2000` for
the length of each call. `src/phyllis.s`, **956 bytes**, resident at `$FC00` -
the top of bank 0, under the CPU vectors at `$FFFA`, which is the cfg's
ceiling so an overrun is a link error rather than a corrupted vector.

`src/phyllis.inc` is the contract. The table mirrors benito's slot for slot,
so **an embedder changes `BEN_` to `PHY_` and nothing else**.

Each slot saves A/X/Y/Z - `MAP` takes its arguments in them - maps, restores
the caller's arguments, `JSR`s the engine, `PHP`s the answer, unmaps, `PLP`s.
So `BCS` on a `PHY_` call still means what it meant.

**The MAP encoding**, from the manual and confirmed on hardware:

    MAPLO = X:A     X = $s o1,  A = $o2 o3,  offset = o1o2o3 << 8
    MAPHI = Z:Y     same again for $8000-$E000

`$s` is the selection nibble, bit 0 being the block at `$0000`. Offset is a
multiple of `$100` and tops out at `$FFF00` - **twenty bits, so MAP reaches
the first megabyte and no further.** Attic cannot be mapped at all, which is
why the song is copied rather than pointed at.

Benito at `$012000` over `$2000` is offset `$010000` and blocks 1, 2 and 3:
`A = $00, X = $E1`. Read back off the machine at `$FC35`.

### The rule the shim exists to enforce

**ANYTHING THE ENGINE READS MUST BE OUTSIDE THE WINDOW.** That range is the
engine while a call runs; the caller's own bytes there are not visible to it.
The window was `$2000-$7FFF`, three blocks, until the drum maps per device
(8bcc03b) took the blob past 24K; phyllis now maps a fourth, `$8000-$9FFF`,
through MAPHI when the engine needs it and the caller's MAPHI maps nothing.
The caller's IRQ handler is under the same rule, as phyllis chains to it
during a call.

Phyllis handles the two cases it can see. The `BEN_CONFIG` is **copied** at
INIT, so an embedder's record may live anywhere. `PHY_CAPS` hands back a
pointer to a **copy** of the capability block - the engine's own pointer would
address the caller's memory by the time they read it, which is a hole in the
contract and not just an inconvenience.

### MAP is a CPU thing, and two other addressing modes are not

This is the part that bites and does not look like a shim fault.

**DMA does not follow the MAP.** `_sandyRunDMA`'s job list lives inside the
engine, and `$D705` fetches it from a **flat** address - `$0002xxx`, whatever
the caller happens to have there. **`$D706` (ETRIGMAPD) is the same trigger
with the list read through the current CPU map**, and is what the engine uses
now. M3wP's, 2026-09-09. It would have broken every DAC voice the moment a
sample played. Rene confirmed unaffected.

**32 bit indirect addressing is flat too.** `NOP` `LDA (ptr), Z` takes a 28
bit address and no map is applied. Any pointer the engine builds from one of
its own link time labels is wrong the moment it is banked. Nothing does that
today - `ptrBenitoPBDat32` and friends all point at caller supplied memory -
but it is the same trap as the DMA one and worth checking before anything new
takes an address of itself.

### The interrupt, and why a flag alone is not enough

Interrupts **run** during a call. A depth count means only the outermost maps
or unmaps, so `PHY_INIT` does not hold them off for the two seconds a clock
measurement takes.

Only the **map-and-count** needs IRQs off, and it genuinely does. `INC` is
atomic - the 6502 cannot take an interrupt mid instruction - but the window
between mapping and counting is not. Set the flag first and an interrupt in
between ticks an engine that is not mapped yet; set it after and an interrupt
in between maps a second time and then unmaps, taking the engine away from the
call still running inside it. Same crash, just rarer.

The interrupt shares nothing else: it only ever calls `TICK`, which takes no
arguments and answers in a carry it discards, so it needs neither the target
patch nor the register scratch.

**Not from an NMI handler.** NMI cannot be masked, so it can land in that
window.

### Phyllis has to be TOLD the caller's map

The MAP registers are write only to the CPU, so the shim cannot restore
"whatever was there" - four bytes in `PHY_CONFIG`, and they are what every
call returns to.

**The hypervisor can read them back**, with trap `$74`:

        LDY  #page
        LDA  #$74
        STA  $D640
        CLV

which writes six bytes of MAP state to `page:00` through `page:05`. Hideously
slow, so nowhere near a per-call option - but INIT happens once, and **that is
where this should end up**, so an embedder does not have to know its own map
and cannot get it wrong. Not built: the order of those six bytes is
unconfirmed, and guessing it would put the caller back somewhere else.

### What it cost, all silent, all worth knowing

- **The slot stub tested `flgPhyUp` with `LDX`.** `EVENT` passes arguments in
  A, X **and** Y, so every note on reached the engine with X = `$FF`: queued,
  drained, dropped. **This was the silence**, and it survived a rebuild at
  `$002000` - which is what proved it was the shim and not the banking.
- **The bootstrap map used the block COUNT as the selection nibble.** 3 is
  `%0011`, which maps everything except the address the engine is called at.
  `tabPhyBlkSel` already held the right mask five lines further down.
- **`.org` does not move the segment.** A four byte table above it landed at
  `PHY_BASE` and pushed the jump table up. `.assert * = PHY_BASE + $30`
  **cannot see this** - it measures from the org. The check that works is the
  first three bytes of the linked binary being a `JMP`.
- **The vector was taken before the engine's INIT ran.** George holds `SEI`
  throughout so it could not bite there, but an embedder can.

### How it was cornered, because the method transfers

The monitor said the shim was healthy - map `$E1`, `flgPhyUp $FF`, three
segments from `BEN_CAP_END`, vector chained to george's handler, `recPhyCaps`
reading back `08 07 1F 0F 07 0F 7E 71`. George's own loop was advancing. The
event queue's head and tail were **equal and moving**, so events were arriving
and being drained - and `valBenVKey0` was `$FF` across all twelve voices,
always.

Events in, nothing out, everything in between healthy. That is what said the
fault was in the DATA rather than the plumbing.

### The old plan for this section, kept because it still holds

Its handler is george's plus two lines:

        [map benito in]
        JSR  BEN_TICK
        [map benito out]

It sizes the mapping from **`BEN_CAP_END`** at startup rather than from
whatever it was built against - three segments at the moment - so a reflagged
blob needs no phyllis rebuild. It maps the maximum to bootstrap, asks `CAPS`,
then narrows, because it cannot ask how big the engine is without the engine
being there. A two segment blob leaves `$6000` to the caller.

**A BASIC 65 program at `$2001` is NOT a collision**, which is M3wP's
correction to a worry I raised. The trampoline being resident is what dissolves
it: george at `$2001` calls phyllis at `$FC00`, phyllis maps benito over
`$2000-$7FFF`, and the CPU does not care that the floor changed because it is
executing up at `$FC00`. `JSR $2000`, unmap, `RTS` back into george, which is
back in place by then. The stack is at `$0100`, below the window.

That is still the route to a BASIC 65 build, and nothing in the shim stands in
its way.

**The far-call is a separate thing.** A `JSRFAR`-alike is useful to a game
developer whether or not they use benito, which is the sign it wants to be its
own tool rather than a feature of ours. phyllis may use it; benito needn't know
it exists.

### tony - the loader. DONE 2026-09-09

`src/tony.s`, from M3wP's MDTF 0.03A, relicensed. A file of sized, self
describing blocks; each says where it belongs in the 28 bit address space.
Nothing is written to its destination directly - a kilobyte at a time goes into
a **staging buffer the CPU can reach** and is then DMAd out, which is what lets
a `$0801` program place an engine at `$012000` without a single MAP.

    every block   magic[4] size:u32 version:u16 intent[16] local:u16   28 bytes
    MDTF header   + format:u8 addrLoadBuffer:u32                       33
    BLKM          + addrDestination:u32, then the data                 32
    SEGM          sparse 1K segments, for tiles - `DEF_TNY_SEGM`

`size` counts from `version` onward, payload included: the block's length less
the 8 bytes of magic and size themselves.

**It does not ask the file system where the end is, and that is the whole
design.** The original looped on `miniEOF`. Bigglesworth has no EOF call - it
is hypervisor traps and there is not one among them - so an EOF driven loader
works on the minime half of the project and nowhere else. Every block already
carries its size and the header's covers the whole file, so the FORMAT knows.
Counting down costs a four byte subtract per block and works over either
loader unchanged.

That also retires a listed limitation: an unrecognised block used to end the
load, and is now skipped by its own size. A file written for a later tony
still loads whatever this one understands.

Two other changes from the original. The per byte `STA $D020` is gone - it was
in the `.else` arm rather than under `DEF_DEBUGOUTPUT`, so every byte read
flickered the border. And the loader choice is wrapped once in `tonyReadByte` /
`tonyOpen` / `tonyClose` rather than `.if`d at each of six read sites.

**minime gained `miniEOF`** to go with it, from M3wP's newer copy. The routine
cannot arrive alone: the EOF predicate had to move off the sticky
`datCurrLen = $FF`, which only gets stamped by a read that has already run off
the end, onto a stateless *no next sector and this one consumed* - and
`STX offsCurrIdx` in `@eof` is what keeps that comparison true once the flag is
stamped. Miss that one line and `miniReadByte` reads past the end of the file.
Callers cannot tell the difference; rene, delia and felicity are unchanged.

### `tools/mkmdtf.py` - and why the Pascal linker could not be kept

`mdtflinkcli` takes each block's destination from the **first four bytes of the
input file**, so a block always lands where it was linked. `benito.bin` is
linked at `$2000` and has to be placed elsewhere, and there is no way to say
that. Here the destination is an argument.

`--list` re-reads a file running **tony's own countdown arithmetic**, so a size
mismatch fails on the desk instead of as a machine that loads nothing and
reports success.

One limit worth knowing: tony walks a block payload with a 16 bit counter, so
`$FFFF` is the ceiling. demo1.mma is 59,687 - 91% of it - and austin's own note
says a track can be fifty K.

### Where the song lives - changed back 2026-09-09

The buffered MIDI track is in **attic, 4MB in**, and the reason is M3wP's:
**chip RAM is not the engine's to spend.** Banks 2 to 5 are where an embedder
puts tiles and screen layers.

Attic is slow RAM and the tick reads the track a byte at a time, so this IS the
deadline and a dense track may not make it - which is why both bounds are
guarded rather than constants. 4MB in, not at the bottom, because the patch
bank starts at the bottom.

**Rene declines it** and keeps `$00020000`. It owns the machine, has no tiles
or screen layers to protect, and the track read is the tightest thing in its
tick. Its binary is byte identical, md5 checked against a build from HEAD.

george uses the same two halves the other way round: tony puts the raw MMA at
`$8400000` and benito buffers it back down to `$8000000`, because george has no
patch bank to protect.

### What the loader still has to solve

`stagebase` is **copied and ignored** - `VAL_REN_PBNKSTRT = $08000000` is
hardcoded, and it does not bite only because `LOADBANK` and `LOADFILE` answer
carry set. The moment a bank loader arrives in the blob that is the next
`ringbase`-shaped gap. `benito.inc` says stored-not-used so nobody builds a
layout around it meanwhile.

### Why george earns its place

It is the smallest program that embeds the engine, and:


- it is what the flag combinations are actually built against, without dragging
  in the MIDI file reader or the network stack
- it is the worked example `FORIMPLEMENTERS.md` needs, and an example that
  compiles cannot go stale the way prose does
- it is where an embedder starts, instead of reading six thousand lines of
  `rene.s`

A proper Austin Powers throwaway, and unlike amy, robbie and herbie the name
carries nothing but the convention - which is right for what it is.

### The contract, settled 2026-09-09 - AS BUILT, with two changes

Two things moved once it met hardware, both recorded above: the struct gained
a **`flags`** byte at the end, and **`BEN_CFG_NOIRQ`** lets an embedder keep
the vector and call `BEN_TICK` themselves - which a banked engine has no
choice about. `zppage` also joined the struct, since the engine's zero page
has to be somewhere the embedder is not.

The default is still exactly what this section describes.

**`INIT` takes the vector**, not the first `PLAY`. M3wP's call, and it follows
from the tick: the engine has to be ticking before anything sounds, so an
embedder can fire an effect with no song loaded at all. Taking it at `PLAY`
would mean the queue only drains once music starts, which is the very fault
below.

**`INIT` takes a pointer to `BEN_CONFIG`** in a zero page pair, and the fields
are copied out - the caller does not have to keep the struct alive, and nothing
would tell them if they did.

    BEN_CONFIG                      as built
        size      .byte     ; sizeof, this byte included
        zppage    .byte     ; the engine's base page.  NOT $01
        bufpage   .byte     ; sector buffer, page aligned, 512 bytes
        fnmpage   .byte     ; filename buffer, one page
        ringbase  .dword    ; sample rings, 28 bit
        stagebase .dword    ; patch staging, attic
        flags     .byte     ; BEN_CFG_NOIRQ

HONOURED: `zppage` and `ringbase`, both with their wrong cases refused.
STORED AND NOT YET USED: `bufpage`, `fnmpage`, `stagebase` - their consumers
are the loaders, and `LOADBANK` and `LOADFILE` answer carry set.

`size` is read first and nothing beyond it is touched, so the struct grows the
way the reserved jump slots do: a game built against version 1 keeps working
against version 3.

There is **no `irqrate`**. The engine programs its own CIA timer, because it
has to - `DEF_SND_USEALARM` is on, the audio DMA alarm shares the interrupt
line, and an unacknowledged one does not go unnoticed, it re-enters for ever.
The engine saves the vector it found and chains to it, so an embedder installs
theirs BEFORE calling `INIT` and keeps their raster untouched.

**`SHUTDOWN` restores it** - and only if `INIT` took it, so an embedder who
kept their own gets it left alone. Without the restore, a game that stops the
music and returns to a menu leaves a handler pointing into an engine nobody is
talking to, and it fails long after the code that caused it. The silencing
happens either way, because the engine is sounding either way.

### The engine tick must not be gated by playback - found 2026-09-09

M3wP spotted it the moment the event queue landed: **it only drains while a
song is playing.**

In Rene the CIA timer runs from startup, so the interrupt is always there - but
`benitoDrainEvents`, `benitoPulse` and `benitoModulate` all sit after `@skip0`,
and a stopped player takes `LBPL @finish` and never reaches it. Queue an event
with the music stopped and it sits there for ever; and even if it fired, a
sample note would never envelope or release, because `benitoModulate` is behind
the same gate.

**Not a fault in Rene** - it plays a file and has nothing to sound while
stopped, which is why nobody noticed. It is a fault in the CONTRACT george
publishes, where a game with the music stopped still fires effects.

So in george: **the engine tick runs whenever the interrupt fires**, and only
the song's own event dispatch is gated by playback. The drain, the pulse and
the modulation walk are the engine's, not the player's - which is the same
division the jump table already makes by having no TICK entry at all.

### The resolution pass, and why it is not optional

Each `DEF_EFF_*` is a raw request; a block below them in `austin.s` ORs in what
each requires, and every `.if` in the code tests the **resolved** symbol.
Without it a dependency is a link error found one at a time by whoever picked
the unlucky combination.

**Pitch is the layer under three of them.** Portamento, vibrato and bend all
reduce to one offset in 256ths of a semitone and are consumed by
`_benitoWrSIDFrq`, `_benitoDACRate` and `_herbieVPitch` - one per device. So
`DEF_EFF_PITCH` is a real layer, and each device's consumer belongs to that
device's flag as well as to pitch.

A device flag that is off must also force off any effect that exists only for
it. That is the same pass, in the other direction.

### How steps 1 to 3 were checked

**The assembled size did not move by a byte.** Both programs came out at
exactly 29,448 and 38,049 through all three steps, with the exported symbol
set unchanged at 41 - so nothing was dropped, nothing was duplicated, and
every routine still assembles to the length it did. That is the whole reason
**nothing was renamed**: fourteen DAC routines and twenty labels are reached
from `benito.s`, `delia.s`, the tools and the docs, and a rename would have
made the size check meaningless at exactly the moment it was worth the most.
The sweep to `_amy*` and `_robbie*` names is mechanical and can happen on its
own.

`benito.s` went from 9,413 lines to 6,239. `amy.s` is 1,377, `robbie.s`
1,741, and `herbie.s` grew to 2,372.

### What the move actually turned up

Three things, none of them the ones expected:

**`bendcheck.py` broke, and the way it broke matters.** Its `grab(label,
nxt)` took a table as everything between one label and the *name of whatever
happened to follow it*. Both anchors moved to other files, and `str.split`
does not complain when its separator is absent - it returns the whole
remainder - so the fraction table came back with 653 entries instead of 256
and asserted, while the note table came back correct purely by luck, because
`.hiword(` appears nowhere else in the file. `grab` now stops at the next
label and ignores its second argument; `oplcheck.py` had the identical
routine and survived by chance, so it was fixed too.

**Two comments were attached to the wrong declaration**, and only moving the
code showed it. The CC 7 / CC 10 comment describing `valBenVol0` and
`valBenPan0` sat three declarations early, above `valBenDVel0`. And the
envelope step comment sat above the *portamento* step comment, both of them
above `valBenPSt0`, leaving `valBenESt0` - the table the first one actually
describes - with nothing above it at all. Both now sit where they belong.

**Several labels are named for one device and read by three.** This is the
list step 4 has to work from, because each one is a flag that cannot simply
follow its name:

| label | name says | actually read by |
|---|---|---|
| `valBenAtk0`, `valBenDcy0`, `valBenRel0` | the SID's four bit fields | SID, DAC and OPL |
| `valBenNFL0`, `valBenNFH0` | the SID note table | the DAC too, via `__BEN_LDNOTEFREQ`. `_benitoCalcSIDFreq` only *reads* it to build `valBenSFq0` |
| `valBenVol0` | a DAC level | the OPL reads it as an attenuation |
| `valBenVCur0` | the SID allocator cursor | `_herbieAllocVoice` shares it |
| `valBenDrum0`, `valBenDMBuf0` | a DAC array, by the D | core: the drum map and the channel map staging |
| `valBenSIDCS` | the SID clock | quincy's calibration display |

The DAC constants at the top of `benito.s` also stayed put - they are
interleaved with the SID and pitch ones, and they assemble to nothing, so
they cost a DAC-less build nothing either. Moving them would only have made
the size check noisier.

### What cannot move, and is where the work actually is

`_benitoNoteOn`, `_benitoNoteOff` and `_benitoCCChange` each branch three ways
on device. They stay in the core, and **every device flag has to cut a branch
out of each of them**. That is the bulk of the define work and the part most
likely to fail quietly: a removed branch that falls through instead of exiting
does not fail to build, it plays the wrong thing.

`valBenSinT0` is shared - the DAC pan reads it in `_benitoSetDACLvl` and the
LFO reads it in `_benitoStepLFO`. It is a maths table, not device state, and
stays in the core.

### The effect layers, and the dependency between them

The tiers first proposed were **common / basic / additional / advanced**. The
reservation on record is that those are names invented before the thing they
describe: put portamento in "additional" and the first game that wants
portamento without DAC envelopes finds the boundary cuts the wrong way. The
recommendation is a flag per **effect** first, and the tiers derived later from
what combinations are actually asked for and what each costs in bytes - naming
is packaging, and packaging is the last thing worth fixing.

**Effects do depend on each other, and pitch is the real one.** Portamento
(`_benitoPrtStep`, `_benitoVPrtStep`, `_benitoDPrtStep`), vibrato
(`_benitoApplyVib`, `_benitoDACSwing`) and pitch bend (`_benitoPBUpdate`) all
converge on one offset in 256ths of a semitone and on the same three routines
that consume it - `_benitoWrSIDFrq`, `_benitoDACRate`, `_herbieVPitch`. So the
layer underneath all three is not a tier, it is **pitch**. Name the layers
after what they are and most of the graph writes itself.

**Resolve the flags once, at the top of `austin.s`.** Each `DEF_EFF_*` is a
raw request; a block below them ORs in what each one requires, so
`DEF_EFF_PORTA` forces `DEF_EFF_PITCH` on. Every `.if` in the code then tests
a **resolved** symbol and no individual site has to know the graph. Without
that pass, a dependency is a link error found one at a time by whoever picked
the unlucky combination.

### Runtime, not just build time

A game should be able to **ask** what the engine it linked supports rather than
having to remember what it asked for. That wants a capability word the flags
write, exposed the way the meters are - designed alongside the flags rather
than bolted on after, because the flags are what fill it in.

## Bank layout - alignment and the loop unroll, in the loader

Two changes that belong together: both decide where a sample sits in the
staging area, and **both are the loaders' job** - `felicity` for the disk route
and `scott` for SysEx - rather than `sandy`'s. `sandy` should be able to assume
it, not arrange it.

**Align each sample to a ring chunk boundary.** `SIZ_SND_CHUNK`, not a literal
`$1000`: the chunk size is one of the René knobs above, so writing the number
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

### Expansion, the tail, and where the unrolling happens

Expansion repeats the loop body and multiplies `llen` to match. That is
inaudible *while looping*, which is the argument the optimisation rests on -
a loop is a loop however many copies are kept. Suppress the loop and playback
runs straight through, so an expanded sample reaches its tail after **N**
passes where an unexpanded one takes one.

**Two decisions settle almost all of that:**

- **The tail goes after the LAST unroll copy.** Playing through then reaches
  it naturally, with no second loop length field, no source cursor jump and no
  discontiguous read. The copies are identical, so N passes before the tail is
  a longer sustain and not a wrong one.
- **The control applies to a RUNNING note.** It has to. Applied at note on
  the note never sustains at all - it plays once through the tail and stops,
  which is a one shot and not a release. The gesture is "let this note go" and
  by definition it arrives while the note is sounding. See **Loop suppression**
  above for the two writes that takes, and for why the unrolled case needs no
  exception.

### The unroll is the LOADER's job, not the file's

**Settled: the loader does it.** The alternative - baking the expansion into
the bank - was considered and rejected, and the reason is worth keeping
because the counter-argument sounds good until you price it.

A file carrying the expansion carries **N redundant copies of every loop**,
plus literal zero padding for the alignment. Over SysEx that is transmission
time for bytes holding no information, and the whole point of the format is to
describe a sound. The file says what the sample IS - one loop body, true
lengths, a tail. The loader lays it out for the hardware it is actually
running on.

The case for the file was determinism: expand on target and N follows that
build's `SIZ_SND_CHUNK`, so the same `.mma` reaches its tail after a different
number of loop passes on a differently configured build. That is real but it
is small - N identical passes is a longer sustain before the same release, not
a different sound - and it does not justify inflating every bank on the wire
to avoid it.

### Where it hooks - and the alignment half is built

**The loaders write the payload BEFORE they hand the record over.** felicity
reads the five byte descriptor into `valRenPBB0`, streams the bytes to
`ptrPatchData` and only then calls `benitoAcceptPBPage`; scott takes
`valScoBase` from `ptrPatchData` at REC OPEN and the body arrives after that.
So benito cannot bump the cursor when it sees a record - the bytes are already
down, and moving them would mean copying them again.

It has to be **asked first**, which is what `benitoAlignPBPage` is for. It
reads the descriptor, answers "put them here instead", and writes no state, so
asking twice - or aligning a record that is then refused - gives the same
answer both times. A loader that never asks behaves exactly as it did.

It moves a record only when the type is `$20`, the page is `$01` and the
masked index differs from `valBenLastSmp` - deliberately the same test
`benitoAcceptPBPage` makes, so a record this calls new is exactly a record
that seats `psmp`. **Continuations must not move**: their bytes sit straight
after the ones before, and a gap there gets played.

`SIZ_SND_CHUNK` moved from sandy to austin, beside the staging base it is an
alignment within, because benito is included first.

**The unroll is still to do, and it hooks differently.** It needs a sample's
completed `ssiz`, which is not known until the next record arrives - so its
trigger is a page 1 record whose index differs from the one being written, or
the end of the transaction, and it fires **per sample rather than at DEVICE
END** so the allocation stays forward-only with nothing ever relocated. The
copy itself is attic to attic DMA: loop body forward until it fills a chunk,
tail after the last copy, `llen` multiplied to match.

The test wants writing before the code: a sample with a short loop **and** a
tail, with the unroll on and off, played looped, played suppressed from the
start, and played suppressed **while sounding**. Looped must be identical with
and without the unroll; both suppressed cases must reach the tail and stop
rather than running on, and the mid note one must not cut off short - that is
the failure `valSndRem0` causes if it is left alone.

## The load routines

**Bound on buffer size, and do small loop unrolling.** Both currently absent.

## Block the disk loader's writes into attic

`felicity` reads a byte from the card and writes it through a 32-bit indirect,
one at a time, and attic is slower than main memory. 317KB of that is the
longest load this has ever done.

Buffering and DMAing the block - the way `sandy` already moves 4K at a time -
is the fix **if it proves slow enough to matter**. Measure before writing it.

## `sandyShow` - decide it in the sweep

The routine survives and nothing calls it. **Left standing deliberately**: it
is one of several pieces of debug scaffolding, and what to keep is one decision
about all of them rather than a separate call on each. It belongs to B.

If it becomes a panel, CTL can return as a column - `$D720` reads back after
all, so the reason it was dropped was false. RAT keeps its place on its own
merits rather than because CTL was useless.

## Delia panels - the EXPR column is all that is left

~~The live channel page, F5, and headless mode, F7.~~ **Both built.**

**What EXPR shows is not what it was for.** It wants to be the channel's
current overall level - velocity, CC 7 and CC 11 combined - so that the column
MOVES while a part is played and the page says at a glance which channels are
sounding. It shows a controller value instead, which is static between
messages.

That is a live figure the engine does not currently keep: the three are
combined per NOTE, at the point a voice is written, and never per channel. So
it is either a small computation in the refresh, or the number is kept as
channel state when the controllers land.

## After 1.00.00

Not work to pick up before the first release, and recorded here so the format
decisions they imply are made with them in mind rather than around them.

### Bank select, up to four banks

CC 0 and CC 32 ahead of a program change, the standard pair. Four banks, which
at 127 patches each is more than enough patches - the reason for four is **one
drum map per bank**, so a piece can carry several kits and switch between them
rather than fitting one map to everything.

It raised two format questions, and **both are now answered** - see "Room for
bank select" in [DELIA.md](DELIA.md).

**The bank is `page` bits 6-7**, for both patches and drum maps. Not `index`,
and the reason is the one that matters: `index` is masked `AND #$1F` in three
places, so an old reader hands back bank 3's patch 5 as patch 5 without
complaint, while `page` is compared exactly and refuses the record. The bank
must not live in the field whose failure is silent.

The drum map for bank N is then `type $40`, `page 1`, bank N - the same page
number in a different bank, rather than pages 1 to 4. One field, both
questions, no special case.

Still not built. Decided so that the OPL record and anything else claiming
bytes is designed around it rather than into it.

### ~~OPL2 support~~ - BUILT

`herbie.s` is the device: nine melodic voices, thirty two patches, rhythm
mode's five drums, the chip globals, expression and channel volume. The `$30`
and `$50` records are in the format and InsDesigner authors both.

**What is left is Stage 5 of [OPLDESIGNER.md](OPLDESIGNER.md)** - the FM tree
icon, the `LIT_INS_VERSION` bump, InsDesigner into `mkdistro.py`'s `MAKE_TOOLS`
and `TOOLS.md`, an FM section in `FORTESTERS.md`, and the brochure. Plus the
UHD icon rebuild.

## Known issue: the InsDesigner drum map

**Not actionable until it recurs**, and here so that it is recognised rather
than rediscovered.

Entries were being lost from a large drum map. Three causes of silent
duplicate collapse were found and fixed (`df872de`), but it could not be told
afterwards whether the original symptom was one of them - the map reloaded
correctly, so there was nothing left to reproduce against. There may still be
an inconsistency to report.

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

### Commercial builds need a registered manufacturer ID

Waits on the first commercial interest - a licensee, or selling Delia or René
ourselves.

**`$7D` is the non-commercial ID**, correct for everything free and wrong in
anything sold. A product needs an ID registered to whoever sells it: $240 from
the MIDI Association, one time and permanent ("SysEx ID Only" on
https://midi.org/membership, after a free individual membership). Older pages,
the Association's own About page among them, still say annual; the membership
page is the current one.

- **We pay it** when we sell anything ourselves.
- **A licensee pays for their own.** The commercial agreement should require
  replacing `$7D` with an ID registered to them before they distribute.

**The work: the frame has to take a three byte ID.** IDs issued now are
`00 xx xx`, and everything that reads `F0 7D 44 01 ...` assumes one byte:

| Where | What |
|---|---|
| `src/scott.s` | `VAL_SCO_MFR`, and the parser that matches it |
| `tools/insdesigner/InsDesignerRecords.pas` | `SYX_MFR` |
| `tools/mkbank.py` | `SYX_MFR` |
| `tools/scottcheck.py` | `VAL_SCO_MFR` |
| `tools/deliasend.py` | a literal `0x7D` in a compare - give it a constant |

Make the ID a build setting, one or three bytes, so the free build stays `$7D`
and a commercial build is the same source with a different value.

### Reserved channels for sound effects

Waits on the first game that needs it.

A game loads one bank, plays its songs against it, and sends sound effects
with EVENT on channels the songs leave alone. EVENT is queued and drained in
the song's tick, so the two never collide. **The loop point is the gap.**
`geraldRestart` calls `_geraldClear`, which calls `benitoStop`. That silences
all sixteen channels and resets their controllers (bend, RPN, expression,
pedal, modulation, LFO). An effect sounding at the loop is cut off, and one
that set a controller loses it. PLAY, STOP and LOADBANK do the same.

**The proposal: a 16 bit mask of reserved channels**, set through BEN_CONFIG
or passed to PLAY. The loop, STOP and PLAY silence and reset only the channels
it leaves out. A song that plays on a reserved channel gets the collisions
back, and that is the author's to avoid. LOADBANK probably still clears
everything, because it replaces the patches the effects use.

## Loose ends

- **InsDesigner is the primary authoring tool, not the command line.** The
  `mkbank.py` CLI exists for scripted fixtures and for tests; a bank being
  written for a piece is authored in the GUI, because the wave and pulse table
  shapes are the thing being judged and they are only visible there. Weigh
  InsDesigner bugs accordingly - they sit on the critical path, and the drum
  map fault above is the kind that costs real work.


## Running from BASIC 65 - DONE 2026-09-09

`make release` packs both programs with exomizer so BASIC 65 can `RUN` them
with no `GO64` first. The binaries are the same ones; only the wrapper
differs.

    exomizer sfx 0x080d -n -t 65 -Di_ram_enter=$85 -Di_ram_exit=0 -o out in

`0x080d` is `bootstrap:`, which both programs already `.assert` sits there.
M3wP's command line.

| | |
|---|---|
| rene | 29,844 -> **14,622** |
| delia | 38,444 -> **19,652** |

**The C64 mode builds stopped shipping.** They are the same code without the
packing and exist so `etherload` and the serial monitor have something that
does not decrunch itself first. A tester offered four files picks the wrong
two.

### The entry block

M3wP's, and it goes after `CLD`/`SEI` and before `initM65IOFast` - which is
the first thing that starts asserting what the machine looks like:

    the CPU port, $00 then $01 = $37
    MAP $00/$0F/$00/$0F, then MAP all zero, then EOM
    $D02F = $00

A C64 mode boot leaves all of it already true, so it costs nothing there.
BASIC 65 does not, and every later init assumed otherwise. `$00` and `$01` are
written **`a:` forced absolute**, as everywhere else in this tree: they are the
CPU port rather than page zero, and zero page addressing would follow the base
page the same routine sets a few lines later.

### The bug it exposed, and why it hid for months

**`quincyAutoCal` ended with `CLI`, before the interrupt vectors were
installed.** M3wP's find.

After a `GO64` that is survivable: `$FFFE` still holds the KERNAL's handler,
which does something harmless. Arriving from BASIC 65 it is not, and the
machine walks into the KERNAL's BRK path and never comes out.

It is `PHP` at the top and `PLP` at the bottom now, restoring whatever the
caller had. One of each, one `RTS`, no path escapes it.

**This is the shape worth remembering.** The code was always wrong; it was
never yet fatal. A latent bug survives exactly as long as no entry path
exercises it, and "how did we get away with this" is answered by "nothing had
arrived from anywhere new". Everything else that assumes a `GO64` boot state
is in the same position until something proves otherwise.

### `DEF_SYN_TTY` - the machine can talk now

`$D643` is a hypervisor trap that takes a character in `.A` and puts it on the
debug TTY - **the same COM4 the monitor uses** - so a program reports its own
progress without anything stopping the machine or timing a breakpoint against
a four second boot. That race is what made this bug expensive; reading a log
found it in one run.

Off by default and emitting nothing when it is: the default builds are byte
for byte what they were. On, it costs 347 bytes in Rene.

`__TTY_S "text"` is one line where the report is made. The macro is in
**austin.s** because macros must be defined before use and austin is included
first; the routine is in **basil.s** because austin comes before `.org` and
would put code at the wrong address. The message sits after the branch that
skips it, so there is no string table to keep in step with the calls.

Three scripts in `tools/hw` now:

| | |
|---|---|
| `mon.ps1` | read only, and **still refuses** `t b w s f g` |
| `tty.ps1` | listens on COM4 and sends nothing |
| `dbg.ps1` | `-Stop -Step -Break -Go` |

`dbg.ps1` is deliberately separate. `mon.ps1` being incapable of changing the
machine is worth more than the convenience of one script - and `dbg.ps1`'s own
header warns that leaving the CPU stopped leaves the machine stopped, which
was done twice while finding this.

**A bare CR single steps** while stopped. `t0` then `t1` is not a step - it
resumes and re-halts, and the CPU covers thousands of instructions in between.
Breakpoints are unreliable on the instruction after a branch.

## MAP is a CPU thing - the list, so far

Collected because each one costs a session to rediscover, and none of them
look like what they are:

- **DMA does not follow the MAP.** A job list inside the engine needs
  **`$D706`** (ETRIGMAPD), not `$D705` - the latter fetches the list from a
  flat address, `$0002xxx`, whatever the caller happens to have there. M3wP's.
- **32 bit indirect addressing is flat.** `NOP` `LDA (ptr), Z` takes a 28 bit
  address and no map is applied.
- **The monitor reads PHYSICAL addresses** and applies neither the map nor the
  base page.
- **The MAP registers are write only** to the CPU. Hypervisor trap `$74` reads
  them back, hideously slowly.
- **MAP offsets are twenty bits**, so it reaches the first megabyte only.
  Attic cannot be mapped at all.
