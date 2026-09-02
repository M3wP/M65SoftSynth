# Rene, for testers

A MIDI software synthesizer for the MEGA65. You give it a Standard MIDI File
with a patch bank stapled to the end; it plays it on four SIDs and four sample
channels.

If you have written SID music before, the useful thing to know up front is what
is *different*, not what is the same. This page is that.


## What you are actually driving

Everything in the Rene column is measured from the code, not estimated. The
classic column is there for orientation and is the half most worth arguing with.

| | classic SID player (reference) | Rene |
|---|---|---|
| SID voices | 3 | **12** — four chips at `$D400/$D420/$D440/$D460` |
| Sample channels | none | **4** — audio DMA, 8 bit signed |
| Stereo | mono | chips wired **R, R, L, L** |
| Polyphony | 3, hand-allocated in the player | up to 12, allocated at note on with stealing |
| Filters | 1, shared by 3 voices | **4**, one per chip, three voices each |
| Filter cutoff | 11 bits, set from the tune's own code | 11 bits, driven by a 14 bit MIDI CC pair |
| Wave table | 255 entries typical | **255 entries** |
| Pulse table | 255 entries typical | **255 entries** |
| Table step rate | 50 Hz, the PAL raster | **66 Hz** — a 1/128 note, 15ms at 125bpm |
| Note range | tracker-dependent | MIDI 0–106, C-1 to A#7 |
| Source format | a tracker module | Standard MIDI File plus a patch bank |
| Player size | — | about 13.8K |

The step rate is the one people get wrong, so: **it follows tempo, and it is
completely independent of PPQN.** The divisor is `PPQN / 32`, so lowering PPQN
toward tracker values lowers the divisor by exactly as much as it lowers the
pulse rate and nothing moves. Pick PPQN for your DAW's convenience — 96, 192,
480 and 960 are all exact — and forget it. If you want faster tables, raise the
tempo.


## The workflow

1. Write the part in a DAW. Export **format 0** with a tempo map.
2. Build the patches and the channel map in **InsDesigner**, then
   *File → Attach to MID*. That writes `yourfile.mma` — the MIDI file with an
   `M65D` device map chunk and an `M65B` patch bank appended.
3. Put the `.mma` on the SD card beside `rene.prg` and run it.

`tools/mkbank.py` and `tools/mkmidi.py` do the same job from a command line if you
would rather script it. Everything in `test/` was built that way and the two
paths produce identical bytes.


## Channels are not fixed to voices

This is the part with no equivalent in a tracker, and it is where the power is.

A **device map** says what each of the sixteen MIDI channels drives — which SID,
which voice, and three flags:

| flag | meaning |
|---|---|
| **POLY** | the voice named is the channel's *first*; it spreads over the voices after it, up to the end of that SID chip |
| **WIDE** | let the spread cross chips, all the way to voice 11 |
| **PERKEY** | the key selects the patch, not the program change — a drum channel |

There is no voice *count* anywhere. A POLY channel's polyphony is however many
free voices happen to sit next to it, which you set by what else you map. Put
nothing else on chip 0 and channel 0 has three voices; park another channel on
voice 2 and it has two. The Channels grid in InsDesigner shows you what each
channel actually ended up owning, before the file goes near the machine.

WIDE is off by default on purpose: the chips are wired **R, R, L, L**, so a
chord that spilled from chip 1 to chip 2 would jump from the right speaker to the
left in the middle of itself.


## Controllers that do something

| CC | |
|---|---|
| 1 | vibrato depth |
| 6 | data entry — RPN 0 only, pitch bend range |
| 7 | channel volume |
| 10 | pan — **sample channels only**, SID panning is not built yet |
| 11 | expression |
| 64 | sustain pedal |
| 70 | filter mode and routing: 0 off, 1 low, 2 band, 4 high, 5 notch |
| 71 | filter resonance |
| 74 *or* 16 | filter cutoff, coarse |
| 48 | filter cutoff, fine — the LSB partner of CC 16 |
| 120 | all sound off — takes notes the pedal is holding |
| 121 | reset all controllers |
| 123 | all notes off — leaves pedalled notes, as the spec says |

Pitch bend works. Velocity scales the patch's sustain *down*, so write a patch as
it should sound at full velocity.

**The filter is chip state, not channel state.** One cutoff, one resonance and
one mode for all three voices of a SID. Two channels sharing a chip share its
filter and the last write wins — that is the hardware showing through rather
than being hidden. CC 70 routes only the voices of the channel that sent it.


## Ring modulation and hard sync

Both work, and neither needed any synth code — a wave table entry goes straight
to the SID control register, so you write the bits yourself.

The SID rings and syncs voice *n* against voice *n−1*, so the two parts must be
on **adjacent voices of one chip, in that order**. Put the modulator on a channel
of its own with the wave table entry `OFF`, which sets the control register to
zero but leaves the oscillator running.

- **Ring mod** affects only the carrier's **triangle**. The modulator's waveform
  is irrelevant. `$15` is a ringing triangle.
- **Hard sync**: the **modulator** sets the pitch you hear, the carrier sets the
  timbre. That is backwards from ring mod and catches everyone once. `$23` is a
  synced sawtooth.


## Where it still falls short

Said plainly, because you will find these anyway:

- **No SID panning.** Voices are where the wiring puts them. Panning needs the
  mixer coefficients and is a later job. CC 10 works on sample channels only.
- **No portamento.**
- **No pitch bend on sample channels** — the rate calculation would have to be
  redone with a stored base rate.
- **Table stepping follows tempo.** Deliberate, and the same as a tracker's, but
  it means a tempo change moves your modulation with it. Vibrato does *not* —
  that has a speed in Hz and is independent.
- **InsDesigner cannot save or load a bank.** A bank exists until you close the
  app, and *Attach to MID* is the only output. This is the biggest gap.
- **Samples live in chip RAM, 64K each.** Attic-RAM streaming is designed but not
  built.
- **No OPL2.** Allowed for in the device map, not implemented.
- **Nothing is validated.** An impossible map is simply allowed to misbehave —
  the tool is where mistakes get explained, not the player.


## Things that will bite you

- **A wave table entry is a raw SID control byte, so it must carry GATE.**
  Leaving bit 0 clear is the classic way to get a silent voice. `$11` is triangle
  plus gate, `$21` sawtooth plus gate.
- **A patch with no wave table plays `$21`, sawtooth, with ADSR 8/8/8/8** — which
  are also InsDesigner's defaults. So a default saw patch is *acoustically
  identical to no patch at all* and cannot tell you whether patch loading worked.
  Test with a triangle.
- **A wave table is a loop, not a timeline.** Three entries and a jump run for as
  long as the note is held. You do not need 255 of anything.
- **A sample's declared rate matters.** A 44100 file declared as 22050 plays an
  octave low at half speed.
- **The border flashes red** if the player misses a tick. If you see red, the
  file is asking for more than the IRQ can do in the time.


## The tests

`test/` carries a worked example of each feature, `.mid` beside `.mma`:

| | |
|---|---|
| `simple1`–`5` | notes, patches, samples |
| `vel1`, `vel2`, `vol1`, `sus1` | velocity, volume, sustain pedal |
| `drums1`, `drums2` | PERKEY drum maps; drums2 adds POLY chords and a bass |
| `wide1` | crowding — five voices and a sixth note that steals |
| `bend1`, `bend2`, `mod1`, `mod2` | pitch bend, bend range, vibrato |
| `expr1`–`3` | expression |
| `pan1`, `panvol1`, `alloff1` | pan, volume, the channel mode messages |
| `ring1`, `sync1`, `sync2` | ring mod, hard sync, sync with filter sweeps |
| `wave1` | the wave table Delay command at four speeds |
| `pulse1` | the pulse table — square, narrow, PWM sweep, one-way drift |
| `demo1` | all of it at once, sixteen bars |

Start with `demo1`, then `pulse1` and `wave1` if you want to hear what the tables
do on their own.
