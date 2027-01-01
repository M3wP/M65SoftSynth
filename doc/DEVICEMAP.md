# The M65D device map chunk

Design, not yet built. Records what was decided and why, so the shape does not
have to be re-argued.

Today the mapping from MIDI channel to hardware is hardcoded: channels 0-11 are
the twelve SID voices in order, 12-15 are the four audio DMA channels. The M65D
chunk makes that configurable, and adds per-key patch selection for drums.


## The two values

**`device`** - which chip.

**`voicing`** - which voices of that device the channel may use. Not "device
type", which reads like it distinguishes a SID from a DAC; that is what
`device` already says.

Plus a third thing, **`keymap`**, which decides whether one patch covers the
whole keyboard or each key selects its own.


## keymap and voicing are orthogonal

This is the decision the whole design turns on.

`keymap` says **which patch a key selects**. `voicing` says **how many voices
the channel may use**. Neither needs the other, and coupling them would be a
mistake:

| | |
|---|---|
| MONO + SINGLE | an ordinary melodic channel - what everything does today |
| MONO + PERKEY | one drum channel, tracker style. Each hit picks its own patch from the key and cuts the last one |
| POLY + SINGLE | a melodic channel that can play chords |
| POLY + PERKEY | drums that ring together |

The practical consequence: **PERKEY needs no voice allocator.** Drums on both
the SIDs and the DAC channels are available without building POLY at all, and
without a program change before every eighth note. POLY is the expensive half
and came later - it is built now, and PERKEY still does not depend on it.


## Encoding

Two bytes per channel, 32 bytes for the map. Deliberately not packed into one -
the code to unpack it would cost more than the 16 bytes saved.

```
byte 0   device
         $00        none - the channel is ignored entirely
         $10-$13    SID 0 to 3
         $20        DAC
         $30        OPL
         high nibble = device class, low nibble = instance

byte 1   voicing and flags
         bit 7      POLY - the voice field is the FIRST voice
         bit 6      PERKEY - the key selects the patch
         bit 5      WIDE - POLY may cross SID chips
         bit 4      reserved
         bits 3-0   voice number
```

The class/instance split in byte 0 leaves room for a second OPL, or whatever
comes after it, without disturbing anything.

Four bits of voice covers the OPL's nine melodic channels with room spare.


## POLY: where the voices come from

Built and verified on hardware by `drums2`: three-note chords on a POLY
sawtooth channel holding SID chip 0, a monophonic triangle bass on chip 2, and
the drums1 kit unchanged underneath. Chip 0 is a right side pair and chip 2 a
left, so the two SID parts land on opposite speakers and it is audible which
voice took which note.

That test never steals - three simultaneous notes against three voices - so
what it proves is the spread itself (channel 0 given only voice 0 by the map
and ending up with three), allocation across a chord, note off finding the
right voice out of three rather than testing one, and release handing the
voice back in time for the next chord.

`wide1` is the crowding test. Channel 0 is POLY WIDE from voice 0 with channel
1 parked on voice 5 as a blocker, so it spreads across the chip 0/1 boundary
and stops at five voices. A cluster builds to those five against a repeating
pedal note, and the sixth arrival steals. Verified on hardware: the chord
never reaches six notes, and nothing is left ringing - the note off for the
stolen note finds no voice holding its key and is correctly dropped.

It is an honest test but a hard one to HEAR, because the note round robin
picks to steal is mid-cluster. A test meant to be judged by ear wants the
oldest note to be the lowest and the most distinct - a held drone under the
cluster, so its disappearance is unmistakable rather than something you have
to listen for.

There is **no voice count in the map**, and adding one was the wrong answer:
four spare bits cannot express "up to twelve", and a count that disagreed with
the rest of the map would need validating somewhere.

Instead a POLY channel **spreads**. `_benitoBindVoices` runs twice over the
map:

1. every channel claims the one voice it names, in channel order, last claim
   winning;
2. every POLY channel then takes the voices after its own, up to the end of
   its own SID chip, stopping early at the first one another channel already
   holds.

So the voice field is the channel's *first* voice, not an ignored field, and
the count is whatever is left lying next to it. A POLY channel on voice 0 of a
chip nothing else touches has three voices. Map another channel onto voice 2
and it has two. That is the entire mechanism, and it is expressed in the map
the user was already writing.

**WIDE** lifts the chip limit and lets the spread run to voice 11. Without it
POLY stops at the chip, and that is the right default: the four SIDs are wired
**R, R, L, L**, so a chord that spilled from chip 1 to chip 2 would jump from
the right speaker to the left in the middle of itself. WIDE says the twelve
voices are a single instrument and you know what you are asking for.

DAC channels never spread. Sample voices hold one sound each - a kick, a
snare, a pad - and reallocating one out from under a sound halfway through
would only ever be a surprise.

### POLY on the OPL

The OPL spreads, like a SID and unlike the DAC - it is a melodic synth and its
channels are interchangeable.

**The existing mechanism is the whole answer and needs nothing added.** An
entry on voice 0 with POLY, and another on voice 3 with POLY, gives the first
MIDI channel three voices and the second the remaining six - because the second
entry's claim is what stops the first one's spread. The map already expresses
it.

So there are **no fixed slices**, and offering them would take something away
rather than add it: the boundary being the next entry means two voices here and
seven there is expressible just by choosing where the entries start.

**WIDE is meaningless on the OPL.** On SID the spread stops at the chip because
the four are wired R, R, L, L, so a chord crossing from chip 1 to chip 2 would
jump speaker in the middle of itself - WIDE is how you say you meant that. The
OPL **cannot be panned at all**, not by the chip and not by the mixer, so there
is no hazard to protect against and nothing for the flag to lift. POLY runs to
voice 8.

**Rhythm mode is the one real boundary, and it belongs in the bind.** A rhythm
entry claims voices **6, 7 and 8** in pass 1, not just the one it names. Then a
melodic POLY channel starting at 0 stops at 6 of its own accord, through the
same machinery that already works - rather than through a rule about rhythm
that the allocator would have to learn. One special case in
`_benitoBindVoices`, and nothing else changes.

That also makes the collision visible where it should be: two entries both
wanting voice 7 is a thing InsDesigner can see and explain, which is exactly
what the OPL trap below asks for.

### Allocation, and stealing

`_benitoAllocVoice` picks the voice at note on. MONO hands back the mapped
voice and nothing else happens, which is why every test built before polyphony
still behaves identically.

POLY walks the channel's own voices **round robin** from wherever the last
note left the cursor, and takes the first idle one - no key sounding and
nothing the sustain pedal is holding. A voice still running its release counts
as idle: the note is over and its tail is worth less than the note asking for
a voice.

Round robin rather than lowest-first is what makes the walk approximate
oldest-first, since the longest-idle voice is the one furthest from the
cursor. When every voice is busy the note **steals** the voice the cursor
lands on, which is the oldest still sounding. The stolen note's own note off
then finds no voice holding its key and is dropped, which is exactly right.

### What became polyphonic for free

Everything that used to reach for "the channel's voice" now walks
`_benitoNextVoice` instead:

| | |
|---|---|
| note off | finds the voice sounding that key, rather than testing the one |
| CC 11 expression | pulls every sounding voice down |
| CC 64 pedal up | releases every voice it was holding |
| CC 120/123 | silences all of them |
| pitch bend | re-seats all of them |

A MONO channel owns exactly one voice, so the same loop serves both and no
handler has to ask which it is dealing with. Vibrato and the wave tables
needed no change at all - `benitoPulse` already walks voices and looks up the
owning channel.

One deliberate behaviour change came with it: **All Sound Off now takes notes
the pedal is holding, and All Notes Off still leaves them.** That is what the
spec says, and the old code could not tell the difference because it only ever
looked at one voice.


## The default map

A file with no M65D chunk must sound exactly as it does today, so the table
powers up as the current hardcoded arrangement:

| channels | device | voicing |
|---|---|---|
| 0, 1, 2 | SID 0 | mono voices 0, 1, 2 |
| 3, 4, 5 | SID 1 | mono voices 0, 1, 2 |
| 6, 7, 8 | SID 2 | mono voices 0, 1, 2 |
| 9, 10, 11 | SID 3 | mono voices 0, 1, 2 |
| 12-15 | DAC | mono channels 0, 1, 2, 3 |

All SINGLE. Note that mono on voice 0 encodes as `$00`, so the common case is a
zero byte.


## The drum maps

**One map per device**, SID, DAC and OPL, each active for every PERKEY channel
on that device. So key 36 can be a SID kick on a SID channel and a sampled
kick on a DAC channel, and a kit can mix the two.

Each map is 256 bytes:

- **A patch per key**, 128 bytes, one per MIDI note, each a patch number in
  that device's table. `$FF` means **no patch here**: the note is ignored
  rather than played wrong. On a SID channel it is not ignored yet: an empty
  key plays the default voice. Most of a real drum map is empty.
- **A note per key**, 128 bytes, the pitch the key plays. `$FF` means the key
  itself; 0 is a real note. The voice still keeps the key, so note off finds
  it whatever the note.

| Device | The map's note |
|---|---|
| SID | the pitch played |
| DAC | the pitch from the sample's root key, as a melodic note plays. `$FF` plays the sample at its own rate |
| OPL | the pitch, unless the patch has a fixed note, which wins. For every role, rhythm too |

By convention drums belong on MIDI channel 9, but nothing enforces that; the
channel is PERKEY because the map says so, not because of its number.

A PERKEY OPL channel owns the rhythm voices 7 to 9, so a melodic patch in its
map sounds only if the channel's voice is one of those.

### Program change

PERKEY channels **ignore program change**. There is nothing sensible for it to
select. If more than one map ever exists, this is where the map would be chosen.


## Chunk layout

Its own chunk, `M65D`, not a record type inside `M65B`. The loader already walks
chunks generically so it is nearly free, device config is not a patch, and the
routing can then be replaced without touching the bank.

Records use the same five byte header as `M65B` - type, index, subtype, length
high, length low:

| type | sub | length | contents |
|---|---|---|---|
| $40 | 0 | 32 | the channel map, 16 entries of 2 bytes |
| $40 | 1 | 128 or 256 | a drum map: the patches, then the notes if 256 |

A drum map's **index** names its device: 1 SID, 2 DAC, 3 OPL, or 0 for
every one. Every file before the maps per device has one record, index 0,
128 bytes, so it fills all three maps with the notes "the key" and plays as
it always did. A later record for one device replaces that device's map
whole; 128 bytes sets its notes to "the key".

The length field is **16 bit**, which binds every record type. A sample larger
than 65,535 bytes arrives as several consecutive page 1 records that the
engine adds together — see "The size field is 16 bit" in `DELIA.md`. Nothing
in the map is anywhere near that, but the limit is a property of the frame and
not of any one type, so it is worth knowing here too.


## Built and verified

Both passes are done and heard on hardware. `drums1` is the test: 16 bars at
100bpm with kick and snare on channel 9 and hats on channel 10, both PERKEY on
their own DAC voice, sharing one drum map of note 36/38/42 to patch 0/1/2.

Note what that test proves beyond PERKEY itself - two independent PERKEY
channels sharing one drum map, a chunk-supplied channel map overriding the
defaults, and the kick being cut by each snare, which is the mono channel
behaving exactly as a tracker would.

`tools/mkbank.py` writes both chunks, and **a sample's filename is where its
own facts live**:

    Saw 44100 C4 8s [42092 2697].raw

Name, rate, root key, 8-bit signed, and a loop at sample 42092 for 2697 samples.
The rate and format half of that convention is old; the root key and the loop
were added when a fixture needed a sustained instrument and there was no way to
ask for one. Every part after the name is optional and the older names still
parse.

This is what `--rate` used to be for, and getting `--rate` wrong is how the
first `drums1` build went wrong - a 44100 file declared as 22050 plays an octave
low at half speed. A file that names its own rate is no longer guessed at, and
three samples at three different rates in one bank stop being something a single
global flag cannot say. `--rate`, `--key`, `--loop` and `--name` remain as
overrides, and every value actually used is printed.

A name that does **not** follow the convention has nothing inferred from it -
`kick14.raw` says nothing about itself, and guessing would be worse than the
flags.

POLY is built on top of this - see "POLY: where the voices come from" above.
The channel/voice split is what made it small: the allocator is one routine
and an iterator, and the handlers that had to become polyphonic did so by
looping over something that already existed.


## Pass 1 is done

The channel/voice split and the routing table are built - see STRUCTURE.md
"Channels and voices are different things". `valBenChDev0` and `valBenChVce0`
carry the old hardcoded mapping as data, and `_benitoChanDev` is the only code
that reads them. Cost was 251 bytes.

What remains is the chunk itself: parse `M65D` into those two tables plus the
drum map, and the PERKEY lookup at note on.


## What this actually costs

Not bytes. At 12243 bytes the program uses a tiny fraction of a 384K machine,
and the tables are 32 and 128 bytes.

The cost is that **channel state and voice state have to come apart.**

`BEN_SCHN_DATA` is currently indexed by MIDI channel *and* is the voice record.
Those are two different things that coincide only because the mapping is 1:1
today. Once a channel can point anywhere:

- **Channel state** - bend, expression, mod depth, pedal, program, keymap.
  Sixteen of these. Some already exist as their own arrays - `valBenExpr0`,
  `valBenPedal0`, `valBenPBOf0`, `valBenPBRg0` - so this is half done.
- **Voice state** - key, gate shadow, `bfrq`, `csr`, `hold`, wave table
  position. Twelve SID plus four DAC, plus nine more if the OPL arrives.

Every `CMP #$0C / BCS` in the controller handlers is that fusion showing. There
are about eight of them.

**That split is exactly what polyphony needs too** - POLY voicing *is* voice
allocation. Doing it for the device map means the allocation pool nearly falls
out of it. Doing the device map without it means the same surgery twice.

Rough sizes:

| | |
|---|---|
| Chunk parse and tables | 150-250 bytes |
| Routing the handlers through the table | 100-200 bytes |
| Per-key patch lookup | 128 data, ~40 code |
| An OPL2 driver | 800-1500 plus tables |

The OPL is what costs, and it costs that whether or not this chunk exists.


## The OPL trap

Recorded now because it is far easier to design for than to discover.

OPL2 rhythm mode is a **chip-global** setting, not per-channel, and it consumes
melodic channels 6, 7 and 8 to make its five percussion voices. So "this channel
is OPL with PERKEY" is not a local statement - it takes three melodic channels
away from every other OPL channel in the file.

Since the synth validates nothing, this is InsDesigner's to catch - it is
exactly the kind of mistake a tool can explain and a loader cannot. The OPL is
not being built yet, only allowed for, but the encoding above must not make the
situation impossible to express later.


## Sample fields carry two different units

`ssiz` is a **byte** count. `LoopStart` and `LoopLen` are **sample** counts.

They are doubled for 16-bit data where the record is read, the same doubling
the playback rate needs and for the same reason — the audio DMA steps in
bytes. Counting the loop in samples is also what keeps a 16-bit loop safe
under streaming: a whole number of samples is a whole number of frames, so a
refill that rewinds to the loop point cannot shift the byte alignment.

**Nothing enforces this.** InsDesigner takes whatever numbers it is given, and
until the streaming work nothing applied the doubling at all — on any path —
so 16-bit looping patches looped over half their intended region. Every test
until then was 8-bit material, where a sample and a byte are the same thing
and the bug is invisible.

`ssiz` and `psmp` are filled in by the LOADER and never written by a tool,
which is why widening them cost the format nothing.


## Bad data is the tool's problem, not the synth's

Decided: the synth does **no validation**. An invalid map - two channels
claiming the same voice, OPL rhythm colliding with melodic OPL channels - is
simply allowed to misbehave. Let the user make bad decisions.

Validation belongs in InsDesigner, which is where the mistake is actually made
and where it can be explained. The synth stays small and the loader stays
straight.

This holds only while the patch bank arrives as a file. A file is validated once,
at authoring time, by a tool that can refuse to write it. Real-time upload has
no such moment, and that is when some defensive handling has to appear - see
below.


## Editing it: a third tree root

InsDesigner grows a **"Devices"** category alongside the voice and sample patch
roots.

Note that this is only safe because of the `Items.TopLvlItems[]` fix. The six
root references used to be flat `Items[0]` / `Items[1]` lookups, which happen to
work with exactly two roots and break confusingly with three.


## Real-time upload, later

Eventually the maps and patches want to arrive over the wire rather than
appended to a file, for a live MIDI input device. The intent is a custom
DLS-like protocol carried over SysEx.

**The device ID question is already answered.** MIDI reserves manufacturer ID
`$7D` for non-commercial, educational and private use, which is precisely this
case:

    F0 7D <sub-id> <payload> F7

No registration needed. It must not be used in a commercial product, and `$7E`
and `$7F` are the Universal non-real-time and real-time IDs, so those are out.

This is the point at which "let the user make bad decisions" stops being enough.
A file gets validated once by a tool that can refuse to write it; a stream has
no such moment. Some logical handling of problematic data will be needed then -
but not before, and it is not worth building now.
