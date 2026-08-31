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
and can come later.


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
         bit 7      POLY - the voice field below is ignored
         bit 6      PERKEY - the key selects the patch
         bits 5-4   reserved
         bits 3-0   voice number, when not POLY
```

The class/instance split in byte 0 leaves room for a second OPL, or whatever
comes after it, without disturbing anything.

Four bits of voice covers the OPL's nine melodic channels with room spare.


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


## The drum map

**One map, active for every PERKEY channel.** No indexing, no per-channel maps.
If a file ever genuinely needs two, that is when to add a map index - not
before.

128 bytes, one per MIDI note, each holding a patch number. `$FF` means **no
patch here** - the note is ignored rather than played wrong. Most of a real
drum map is empty.

By convention it belongs on MIDI channel 9, but nothing enforces that; the
channel is PERKEY because the map says so, not because of its number.

### Which patch space

A map entry is a patch *number*. Which table it indexes is decided by the
channel's `device`: voice patches for a SID, sample patches for a DAC.

So one map serves both, and entry 5 means voice patch 5 on a SID channel and
sample patch 5 on a DAC channel. In practice that never collides, because a SID
drum channel and a DAC drum channel play different notes - kick and snare on 36
and 38, hats on 42 and 46. It only bites if the same note is deliberately played
on both.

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
| $40 | 1 | 128 | the drum map |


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

That wants either validation at load or an explicit statement in the config.
The OPL is not being built yet, only allowed for, but the encoding above must
not make this impossible to express later.


## Still to decide

- Whether an invalid map - two channels claiming the same voice, or OPL rhythm
  colliding with melodic OPL channels - is rejected at load, silently fixed, or
  simply allowed to misbehave.
- Whether InsDesigner edits the M65D chunk, or a separate tool does.
