# René and Delia, for testers

A MIDI software synthesizer for the MEGA65, in two programs sharing one engine.
Both play on four SIDs and four sample channels.

**René** takes a Standard MIDI File with a patch bank stapled to the end and
plays it off the SD card. **Delia** is the same synth with the song taken out
and a network put in: your DAW opens a session over the LAN and plays it live,
and the instruments can go down the same wire.

If you have written SID music before, the useful thing to know up front is what
is *different*, not what is the same. This page is that.


## What is in the zip

| | |
|---|---|
| `rene65.prg` | the file player |
| `delia65.prg` | the network synth |
| `README.md` | what this is, and how to build it |
| `IPAD.md` | Delia from an iPad, with no computer - untested so far |
| `LICENSE` | the terms - the networking half is MIT and yours to take |
| `Rene and Delia.pdf` | the brochure |

**Both programs load from BASIC 65.** Put them on the SD card and `RUN` them
where the machine starts - there is no `GO64` step.


## What you are actually driving

Everything in the René column is measured from the code, not estimated. The
classic column is there for orientation and is the half most worth arguing with.

| | classic SID player (reference) | René |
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
3. Put the `.mma` on the SD card beside `rene65.prg` and run it.

`tools/mkbank.py` and `tools/mkmidi.py` do the same job from a command line if you
would rather script it. Everything in `test/` was built that way and the two
paths produce identical bytes.

If you hand `mkbank.py` a raw sample, **name the file after what it is**:

    Saw 44100 C4 8s [42092 2697].raw

That is 44100Hz, rooted at middle C, 8-bit signed, looping at sample 42092 for
2697 samples - and it means the command line does not have to be told any of it.
Everything after the name is optional.


## Delia, on the network

Same engine, no song. Run `delia65.prg`, plug the MEGA65 into your network, and it
comes up, takes an address and announces itself over Bonjour as **`DELIA-XXXX`**,
where the four digits come from the machine's own MAC. Two MEGA65s on one desk
get two different names without anybody configuring anything.

Then either:

- **Play it live.** Point **Audio MIDI Setup** (macOS), **rtpMIDI** (Windows)
  or **rtpmidid** (Linux) at the name in its directory, connect, and play. iOS
  has network MIDI built in. Nothing else to set up. For an iPad with no
  computer at all, banks included, see [IPAD.md](IPAD.md) - and if you try it,
  tell us, because nobody has yet.
- **Send it instruments.** `tools/mkbank.py sysex` turns an `.mma` into a `.syx`,
  and `tools/deliasend.py` finds Delia by name and sends it, straight over UDP:

        python tools/mkbank.py sysex --mma test/demo1.mma --syx test/demo1.syx
        python tools/deliasend.py test/demo1.syx

  `python tools/deliasend.py --list` shows what it can see. You should not need
  to type an address anywhere.

  **Or send the `.syx` from your DAW**, if it has a SysEx send - most do, for
  the hardware synths this was invented for. It is an ordinary SysEx dump and
  it goes down the session you already have open. `deliasend.py` exists because
  it shows the whole conversation, not because the DAW route does not work.
- **Or staple them to the song.** `--mid` writes a MIDI file that carries its own
  instruments, so playing it into the session loads the bank first. One file, no
  SD card, nothing on the far end to prepare.

Delia still reads `.mma` files off the card with **F1** if you would rather.

The screen tells you where it is: the address, the session state, and a `CK`
counter that climbs while the clock sync is being answered. If `CK` stops
climbing, the session is dead whatever the far end claims.

The full protocol - the device transaction, the record types, the reserved space
for OPL - is in [DELIA.md](DELIA.md).

### Plugged into a Windows PC (Internet Connection Sharing)

If the MEGA65's cable goes into a PC instead of a router, the PC has to hand out
the address, and on Windows that is **Internet Connection Sharing**. It is
fragile, and when it fails it fails quietly: Delia's `DHCP` line says
**`NO SERVER - FIXED ADDRESS`** and the synth comes up on its compiled address
instead.

That is not Delia. It asks six times over about 24 seconds and then gives up
gracefully. The usual cause is that ICS is not actually sharing any more, and
the giveaway is that everything still *looks* right: the PC's Ethernet adapter
keeps **192.168.137.1** after ICS stops, so `ipconfig` shows nothing wrong.

**Check whether anything is answering.** In a command prompt:

    netstat -ano -p udp | findstr ":67"

ICS working prints a line with `192.168.137.1:67`. Nothing printed means no
DHCP server, whatever the Services window says - the ICS service can be
*running* with no connection shared.

**Turn sharing back on.** `Win+R`, `ncpa.cpl`, then the adapter that reaches
the internet (usually WiFi) → **Properties** → **Sharing**. Tick **Allow other
network users to connect through this computer's Internet connection** and pick
the Ethernet adapter the MEGA65 is on. If it is already ticked, untick it, press
OK, and tick it again. Run the `netstat` line again, then restart Delia.

**Make it survive a reboot.** Out of the box, Windows 10 and 11 drop ICS on
restart. Once, from an **administrator** prompt:

    reg add "HKLM\Software\Microsoft\Windows\CurrentVersion\SharedAccess" /v EnableRebootPersistConnection /t REG_DWORD /d 1 /f
    sc.exe config SharedAccess start= auto

In PowerShell it has to be `sc.exe`: plain `sc` there is `Set-Content`, and it
fails with a confusing error about a positional parameter.

ICS also hands out a new address on every restart. That is harmless to Delia,
but see *rtpMIDI can list Delia twice* below.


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

### Channels are cheap; spend them on devices, not voices

Nothing ties a channel number to a device number. Four MIDI channels can drive
all twelve SID voices, with three-note polyphony each:

| MIDI channel | device | voice | | owns |
|---|---|---|---|---|
| 1 | SID 1 | 1 | POLY | voices 1, 2, 3 |
| 2 | SID 2 | 1 | POLY | voices 4, 5, 6 |
| 3 | SID 3 | 1 | POLY | voices 7, 8, 9 |
| 4 | SID 4 | 1 | POLY | voices 10, 11, 12 |

That leaves twelve channels for samples, or for a second instrument on the same
chip, or free.

**The default map hides this**, and it is the single most confusing thing in the
whole editor. It lays channels 1–12 out as the twelve voices in order, so
channel 2 owns SID 1's voice 2. Turn POLY on for channel 1 and *nothing happens*
— the spread stops at the first voice another channel already claims, and
channel 2 is claiming it. The flag looks broken. It is not: channel 2 has to be
repointed at another chip first.

InsDesigner says so now. A POLY channel that stopped short reads
`voices 1  - blocked by channel 2` in the Selects column, and the fix is always
to move the channel it names, never the one you are looking at.

The same freedom is what will let the OPL in without a format change — the
device map's class nibble already has a value for it, so an OPL channel is just
another entry in the same table rather than a new table or a reserved block of
channel numbers.


## Controllers that do something

| CC | |
|---|---|
| 1 | vibrato depth — and on a **sample** drum kit too, see below |
| 6 | data entry — RPN 0 only, pitch bend range |
| 7 | channel volume — per channel on samples and FM; on a SID it is the **chip's** master volume, see below |
| 10 | pan — **sample channels only**, SID panning is not built yet |
| 11 | expression — on an FM channel it goes back **up**, which a SID's cannot |
| 64 | sustain pedal — SID and FM. **Not** sample channels |
| 5 | portamento time — higher is slower, 0 is a jump |
| 65 | portamento on/off |
| 67 *or* 80 | loop suppression — see below. **Not** the soft pedal |
| 68 | legato — a note on for a channel that is already sounding changes its **pitch** instead of retriggering |
| 70 | filter mode and routing: 0 off, 1 low, 2 band, 4 high, 5 notch |
| 71 | filter resonance — **on an FM channel this is feedback**, see below |
| 72, 73 | release and attack — SID, sample **and** FM |
| 75 | decay — SID and FM. **Not** sample channels: a sample voice has no decay stage |
| 74 *or* 16 | filter cutoff, coarse — **on an FM channel this is brightness**, see below |
| 48 | filter cutoff, fine — the LSB partner of CC 16 |
| 120 | all sound off — takes notes the pedal is holding |
| 121 | reset all controllers |
| 123 | all notes off — leaves pedalled notes, as the spec says |

Pitch bend works. Velocity scales the patch's sustain *down*, so write a patch as
it should sound at full velocity.

**Loop suppression is on the soft pedal, and it is not a soft pedal.** A
looping sample sustains for ever and never reaches whatever the patch put after
its loop — the loop runs until something stops it, so playback never gets there.
Suppressing the loop is the only way to hear that tail, which means **one sample
can hold two endings and your foot chooses between them**.

It takes effect on a note that is *already sounding*, which is the whole reason
it is on a pedal rather than in the file: it is a decision made during the note.
On a sustained wind or an organ, letting the loop go is how the note closes out.

It only goes one way. A loop that has been left cannot be rejoined, so lifting
the pedal changes nothing that is already sounding — only what the next note
does. CC 121 lifts it.

Two numbers reach it, the same way CC 74 and CC 16 both reach the filter cutoff:
**CC 67** because that is where a performer's foot already is and this synth has
never implemented una corda, and **CC 80** because that is what a *file* should
send — a file claiming 67 is claiming something about soft pedalling it does not
mean.

**Portamento is triggered by legato**, which is the usual MIDI mono-mode rule:
the note glides when it *continues* a sounding one, and jumps when it does not.
So CC 65 on its own does nothing until the notes overlap. CC 5 is a time per
semitone, from 4ms at 0 to two seconds at 127, so an octave at CC 5 = 40 takes
about half a second whatever the tempo is.

**Legato is also the arpeggio.** Turn CC 68 on and send note ons faster than the
notes are long, and the voice never re-gates - it just steps through the pitches.
That is a tracker arpeggio, driven from the file instead of an effect column, and
it is why there is no arpeggio feature to look for.

It only does anything when notes **overlap**, because "already sounding" is what
it tests. Two notes end to end retrigger exactly as they always did. On a PERKEY
drum channel it changes nothing audible at all: there the key picks the *patch*
and every sample plays at its own rate.

One thing to know, because it is a real behaviour change on a legato channel: a
note off is honoured only if it is for the key the voice is actually sounding.
Legato playing means overlap, so without that the phrase would die on the first
release. Channels that never send CC 68 are untouched.

**The filter is chip state, not channel state.** One cutoff, one resonance and
one mode for all three voices of a SID. Two channels sharing a chip share its
filter and the last write wins — that is the hardware showing through rather
than being hidden. CC 70 routes only the voices of the channel that sent it.

**So is master volume.** CC 7 on a SID channel sets the low nibble of `$D418`,
which is one level for the whole chip. Move it on one channel and the other two
voices of that SID move with it, and CC 7 of 0 silences all three. Same trade as
the filter. On a sample channel CC 7 is genuinely per channel and unchanged.

Before this it did nothing at all on a SID channel, and the row above said
otherwise — that was the doc's fault, not yours.

**The envelope controllers set, they do not scale.** CC 72, 73 and 75 replace
the patch's release, attack and decay outright, unlike expression which scales.
Until a channel is sent one the patch's own value stands, so an untouched bank
sounds exactly as it always did. CC 121 puts them back to the patch.

On a **SID** channel they take effect on the **next note** - one already
sounding keeps the envelope it started with.

On a **sample** channel they are live, because a sample voice had no envelope
at all before this: full level from the first byte, and a note off that stopped
the channel dead mid-waveform. Now CC 73 fades it in and CC 72 fades it out.

**More is longer.** 0 is instant - which is also what a channel that has never
been told behaves like, so nothing you already have changes - and 127 is about
two seconds. The scale is geometric, so the low half of the fader is where the
short, useful values live.

**What it is for is anything you would otherwise draw by hand.** A fade, a
swell, breathiness on the front of a note, a roll that blends instead of
machine-gunning. All of those were previously a CC 11 or velocity automation
lane whose timing had to be matched to the note by hand - and rematched every
time the note moved. A release is one number and stays right.

Drum rolls are the clearest case: identical hits at identical level read as a
machine gun, and giving them a fade blends them.

Two things to know while you are listening:

- **The sample's own recorded decay multiplies with this one.** So the same CC
  value will not feel the same on a crash as on a kick, and that is the sample
  talking, not the control.
- **A release keeps the voice alive.** It carries on streaming, and carries on
  following the pitch bend, all the way down - it only really stops when the
  fade reaches zero. CC 120 All Sound Off still stops it dead; CC 123 All Notes
  Off now runs the fade.

`env1` walks all three, one per part, with the value always set *before* the
note it belongs to. Its part 4 is the one worth listening to: a long note is
started with a fast attack and then has CC 73 and CC 75 slammed to 127 in the
middle of it. **Nothing should happen.** The note straight after it is slow,
which is the same controllers taking effect the only place they are meant to.

`svol1` puts channels 0 and 1 on two voices of the *same* SID and channel 2 on
a different chip. Sweeping CC 7 on channel 0 moves channel 1 with it and leaves
channel 2 alone — that is the chip-state behaviour above, shown rather than
described. Its part 0 is also the regression test for the original fault: before
this, CC 7 on a SID channel did nothing whatever.


### Sample drum kits follow the mod wheel

A PERKEY channel is a drum kit, and drum kits are excluded from the wheel and
the bend everywhere in the engine — except on a **sample** channel, where they
are not, because a wobble on a held hit is the tracker gesture the whole idiom
was built on. A SID or FM kit still refuses: vibrato on synthesised percussion
is a mistake nobody asked for.

It rides on the drum's own playback rate, so a kit key swings by the same cents
a melodic note would. `test/wobble1` is the fixture, and its third part is a SID
kit refusing as it should.

## The FM chip

**This is new in this drop and it is the thing most worth breaking.**

The MEGA65 has an OPL2 — the AdLib chip — sitting in its IO space. It was
something of an oversight that it is there at all, and until now nothing has
ever driven it. It is **nine voices**, entirely separate from the twelve SID
voices and the four sample channels, so a file can use all three at once.

Point a channel at it in the device map with class `$30`. Everything you
already know still works: POLY and voice spreading, pitch bend, the mod wheel,
portamento, legato, the sustain pedal, velocity.

Four things are different. The first three are the chip showing through rather
than a shortcut; the last is something the SID cannot do at all:

- **It cannot be panned.** OPL2 is mono, and the mixer cannot pan it either.
  CC 10 does nothing on an FM channel.
- **CC 71 is feedback and CC 74 is brightness.** Those are the same numbers the
  SID uses for resonance and cutoff, carrying the meaning appropriate to this
  device — the same way CC 7 is already master volume on a SID and channel level
  on a sample. A channel reaches one branch or the other and never both, so
  nothing collides.
- **CC 72, 73 and 75 shape the CARRIER's envelope** and take effect from the
  **next** note on, exactly as they do on a SID.
- **CC 11 and CC 7 work, and expression goes back UP.** On a SID, expression
  can pull a sounding note down and never lift it back — that is the sustain
  register, not a shortcut. An FM note's level is an attenuator applied
  continuously, so a fader pulled down and pushed up again is heard both ways.
  CC 7 is per channel here too, unlike the SID's, where it is the whole chip.
  `test/_opl/cc1` sections 9 and 10 are these two; the *return* is the half
  that proves anything, since a fade alone is what a SID does.

### Drums

Set **PERKEY** on an FM channel and it becomes a five-piece kit: bass drum,
snare, tom, cymbal and hi-hat. The drum map turns each key into a patch and each
patch says which drum it is.

All five sound together with no voice stealing at all — each is its own piece of
hardware with its own trigger — so a kick, a snare and a hat on the same beat is
free.

**It costs three of the nine melodic voices**, chip-wide, not just on that
channel. Six FM parts and a kit at once is the trade, and `demo2.mma` is exactly
that.

Two traps in the hardware that no amount of software can hide:

- **Snare and hi-hat share one pitch. Tom and cymbal share another.** A five
  piece kit is really three pitches. What you *can* do is change a drum's
  **multiplier**, which is per-drum where the pitch is per-pair — that is how the
  crash in `demo2` sits far above the tom it shares a channel with.
- **Two kicks cannot sound at once.** A second kick retriggers the first, which
  is what a drum machine does anyway.

### Authoring an FM patch

InsDesigner has an **FM voice** page. If you have used the SID voice page,
most of it will look familiar and two things will not.

**The one idea to hold.** An FM patch is two oscillators, called **operators**.
The **carrier** is the one you hear. The **modulator** does not make a sound of
its own — it bends the carrier's pitch thousands of times a second, and *that*
is what produces the timbre. Turn the modulator up and the sound gets brighter
and harsher; turn it down and it approaches a sine.

That is the whole trick, and it explains the field that catches everyone:

| field | what it really is |
|---|---|
| **CNT** | Which of the two ways the operators are wired. `0` is **FM** — the modulator bends the carrier, and only the carrier is heard. `1` is **additive** — both operators are heard side by side, and it stops being FM at all |
| **MULT** | The modulator's frequency *against* the carrier's, and **the ratio between them is the identity of the patch**. 1:1 reedy, 2:1 hollow, 1:2 brassy, far-apart ratios like 1:15 metallic. Two oddities: `0` means **×0.5**, not ×0, and 11, 13 and 15 are duplicates — there is no ×11, ×13 or ×15 |
| **TL** | Total level, an **attenuation**: 0 is loudest, 63 is silent. On the carrier it is loudness. On the modulator it is *brightness*, which is why CC 74 drives it |
| **FB** | Feedback — how hard the modulator drives *itself*. Adds harmonics, then buzz, then noise. CC 71 |
| **WS** | Waveform. Four of them: sine, half-sine, abs-sine, quarter-sine. Not the SID's shapes and not a substitute for them. **See the WSE trap below** |

**The WSE trap.** The waveform field does nothing at all unless **waveform
select** is enabled, and that is a *chip global* rather than part of the patch.
With it off, every operator is a plain sine and your waveform bytes are ignored
silently — four different patches, four sines, and nothing to tell you why. It
is **on by default** and only a bank that deliberately turns it off will bite
you, but it is the first thing to check if a waveform change does nothing.

A second silent one, worth knowing if you import from a PC editor: **this core
is OPL2**, which has four waveforms. An editor offering eight — square among
them — is an OPL3 tool, and a patch drawn with waveform 6 arrives here as
waveform 2. No error, just not the instrument that was drawn.

**AR, DR, SL and RR** are an ADSR and behave like one, with the same caution the
SID page carries: they are **rates**, so a bigger number is a *faster* envelope
and a shorter sound. The brackets on the page say `min` and `max` rather than
milliseconds on purpose — the envelope generator has never been timed on this
machine, and a number in milliseconds would be a guess wearing a unit.

The **carrier's** envelope is the loudness envelope and is what CC 72, 73 and 75
reach. The **modulator's** is timbral — it makes a sound that is bright at the
front and mellows, which is most of what makes FM brass sound like brass — and
it stays patch data with no controller on it.

#### The Invert button, which you will need

Almost every other OPL editor in the world shows **AR, DR, SL, RR and TL**
counted the other way round, so that a bigger number reads as slower and
louder. This tool shows **the register the chip is actually given**, which is
the right call for authoring and is also why a patch copied off somebody else's
screen arrives inside out.

So: type it in exactly as the other editor showed it, press **Invert**, and it
is right. `15 - x` and `63 - x` are their own inverses, so the button undoes
itself and pressing it by mistake costs one more press. `MULT`, `KSL`, `WS` and
feedback are deliberately untouched — nothing shows those backwards.

#### KSL is in ascending order here, and the chip does not store it that way

Not an inversion — a different **order**, and it is the one field where this
tool disagrees with almost every other editor about which number means what.

The raw field has **one and two swapped** against magnitude:

| raw value in the chip | attenuation | where our Scale slider puts it |
|---|---|---|
| 0 | none | 0 |
| **1** | **3 dB per octave** | **2** |
| **2** | **1.5 dB per octave** | **1** |
| 3 | 6 dB per octave | 3 |

Zero and three sit still. Only the middle two move, and they move by a factor
of two.

**Our Scale slider travels 0, 1.5, 3, 6** — dragging right is always more
attenuation. A slider whose travel is not monotonic is lying about being a
slider, and anything that presents `KSL` as a slider, or sorts it, or
interpolates it, is wrong in the middle of its travel *and still produces a
sound*, which is why nobody catches it.

**The record always holds the raw chip value.** The swap happens at the
trackbar and nowhere else, so a patch means the same thing in any editor and a
`.syx` handed to another tool needs no conversion. What differs is only what
the number on screen is called.

So when you copy a patch off somebody else's screen: their `KSL 1` is our
Scale at **3 dB/oct**, and their `KSL 2` is our **1.5**. Read the dB figure
rather than the index and the confusion disappears.

#### If you would rather start from something that works

    python tools/mkoplkit.py -o test/_opl/kit.m65b --mid test/_opl/kit.mma

writes a bank of six — the five-piece kit, and `REED`, the one melodic patch we
authored — plus a file that plays it. Open the `.mma` in InsDesigner and edit
from there. Starting from a patch that already sounds is a much shorter road
than starting from silence, and `REED` is the patch the level balance between
the three devices was measured against.

#### Importing an SBI

**Import SBI...** on the FM voice page reads one AdLib `.sbi` instrument into
the patch you are editing. The eleven bytes an SBI carries are exactly the
eleven this record holds, so nothing is approximated — though the registers
arrive interleaved and get unpacked on the way in.

It tells you when a file asks for something this chip cannot do, rather than
importing it quietly: an OPL3 waveform that will truncate, OPL3 output enables
in `$C0`, a name too long for the eight characters our meta holds. The last
five bytes of an SBI are frequently unset or junk, so a transpose is believed
only within ±36 semitones and a percussion byte only when it names a real
drum — a transpose of −93 from a byte that was never a transpose would put an
instrument three octaves out and look like our bug.

**What comes in is yours to work with and not ours to ship.** This project
distributes no patch it did not build, and no `.sbi` at all — the beta carries
no borrowed bank, `mkdistro` excludes the extension, and `test/_sbi/` is kept
out of git entirely. The importer says so every time it succeeds, which is not
nagging: a rule stated once in a document is a rule nobody sees at the moment
it matters.

`tools/sbiimport.py` does the same reading from the command line, and
`--report` over a directory says what a whole collection contains before you
open any of it.

#### Authoring a drum

Set the **role** to BD, SD, TOM, TC or HH and the patch becomes a percussion
voice. Four of the five are **one operator**, living in the carrier slot, so the
modulator column greys out — the bytes are still in the record and still
written, which is why it greys rather than disappears. The bass drum is the
exception and takes the full pair, which is where its click comes from.

A drum hears **velocity, expression and channel volume** and nothing else.
Feedback, brightness and the envelope controllers do not reach it.

Watch the hint under the role. It tells you the pair-sharing trap — and if two
patches in your bank actually disagree about their pitch, it names the clash
instead of the general warning.

#### Getting it onto the machine

Same as everything else: save the `.mma` and load it in René, or send the bank
to Delia as SysEx. Nothing about FM is special here.

**Tuning is measured, not assumed.** A=440 at note 69, on this core's actual
OPL clock, which is not the AdLib rate — the note table was built from a
measurement rather than the constant everybody quotes. If a patch of yours
beats against a SID or a sample playing the same note, that is worth telling
us, because it is a tuning result and not a preference.

### What to try to break

- Nine notes at once, then a tenth.
- A bend, the mod wheel and a glide on the same held note.
- Drums and melodic parts together, hard, for a long time.
- Anything that makes the border go **red**.

## The border, and the beat counter

Both are ON in this drop, on purpose. Normally they are not — the border is
scaffolding for whoever is changing the engine. But nothing has ever run three
sound devices into this mixer at once, so what it costs is a real question and
you can see the answer.

**Top right there are three numbers.** Left to right:

| | |
|---|---|
| **peak** | the longest the engine has spent in one interrupt, in microseconds |
| **late** | how many times it has run past a whole tick — this is what turns the border red |
| **beat** | where the music is |

**These three are the bug report.** "It went red" says something happened; *"peak
980, late 3, at beat 412"* says what, how badly, and where to look. If you report
one thing from this drop, report those.

Peak only ever goes **up** — it is the worst since the program started, so you
cannot miss it by looking away, and restarting the program is how to clear it.

On **Delia** a tick is a flat millisecond, so the peak reads straight off as a
percentage: 500 is half the budget gone. On **René** the tick is set from the
tempo and changes with it, so the peak is still meaningful as a cost but there is
no single number to compare it against — which is why **late** is the one to
watch there.

For scale: `demo2` — four melodic parts, a five piece kit, nine FM voices —
peaks around **340** with **late 0**.

**The border says where the time is going:**

| colour | |
|---|---|
| black | between interrupts — this is the headroom, and wide black is good |
| white | the engine's tick |
| light blue | processing MIDI messages |
| cyan | SID |
| green | sample voices |
| light green | a sample being moved into its buffer |
| yellow | FM |
| **red** | **the engine ran LATE** |

**Red is the one that matters.** It is sticky — once it goes red it stays red —
so it cannot be missed and does not need catching in the moment. If you see it,
the beat counter says when, and that pair is the most useful bug report this
drop can get.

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


## The wave and pulse tables

Both tables step at a **128th note**, one entry per step. René takes that from
the file's tempo and division; Delia takes it from the DAW's MIDI timing clock.
At 125bpm it is 15ms — about 66 steps a second, against the 50 a C64 raster
player gets.

**An entry costs a step whether you meant it to or not.** There is no "stay
here" — the only way to hold is a `Delay`, and `Delay n` costs exactly *n*
steps. So two commands written next to each other happen 15ms apart, which for
most purposes is the same instant.

### Delia needs the DAW's clock

René reads the tempo out of the file. Delia has no file, so it takes it from
**MIDI timing clock** — and if your DAW is not sending any, Delia falls back to
125bpm and the tables run at whatever a 128th note is at *that* tempo rather than
at yours. The symptom is unmistakable once you know it: a passage at half speed
has twice as many table steps per beat instead of the same number.

Row `$0F` on Delia's screen says which is happening:

    TEMPO   125 DEFAULT - NO CLOCK
    TEMPO   120 FROM MIDI CLOCK

Only `$F8` CLOCK is needed. `$FA` START, `$FB` CONTINUE and `$FC` STOP are
optional — they discard a half-measured window so a transport jump cannot be
timed as if it were a tempo — and most DAWs send all four from one checkbox
anyway. Song Position Pointer is ignored; there is no song here to seek.

**Clock only flows while the transport is rolling.** That sounds like a problem
for live playing and mostly is not: Delia keeps the last tempo it measured, for
as long as it is running. Roll the transport for one beat at the tempo you
intend to play at, stop it, and the tables are right for the rest of the
session. Notes are never gated on the clock — with no clock at all Delia still
plays, it just steps its tables at 125.

It locks within a **sixteenth note** — 125ms at 120bpm — and refines to within a
tenth of a percent over the following quarter note. Before that first lock the
tables run at the default, so a note struck in the first fraction of a second
after the transport rolls can audibly change rate underneath itself. Give it a
beat if that matters to you.


### A pulse sweep outlives its table

This is the one that surprises people, and it is worth understanding before you
build anything.

`SWEEP` does not move the width once. It sets a **rate on the voice**, and that
rate is applied at the top of every pulse from then on — including after the
table has run off its end. So this is a complete, working patch:

    0: SWEEP +4

One entry. The table is exhausted after the first step and the width keeps
drifting until it saturates or the note ends. You do not need a `Delay` for a
plain sweep, and you do not need fifty entries each nudging the width along.

Delays are for timing **what comes after** a sweep, not for the sweep itself.

`SWEEP 0` is the only thing that stops one. It reads like "do nothing" in the
editor and it is not — it is the brake. A `Set width` under a running sweep will
be dragged straight off the value it just asked for.

### Bounds, and bouncing between them

A plain sweep runs one way and **parks** at the end of its band. A width that
wrapped would jump from one extreme to the other and click, so it never wraps.

**`BOUNDS` sets the band.** Its argument is two hex digits naming
**sixteenths** of the register — `B48` is `$400` to `$8FF`, `B0F` is the whole
thing:

| | band | what it is |
|---|---|---|
| `B0F` | `$000`–`$FFF` | everything. The default, and what a table without a `BOUNDS` gets |
| `B48` | `$400`–`$8FF` | breathes either side of square |
| `B8B` | `$800`–`$BFF` | square and thinner only, never fatter |
| `B77` | `$700`–`$7FF` | one sixteenth — a shimmer just under square |

It is **voice state, not part of a sweep**, so one entry at the top of a table
governs every sweep below it. It does not move the width: a width already
outside the new band stays where it is and meets the bound in whichever
direction it happens to be travelling.

**`SWEEP` takes a flag for what happens at the bound.** In InsDesigner and in
`mkbank` these are the `B` and `O` suffixes — `W16B`, `W16O`:

| | at the bound |
|---|---|
| plain | parks there. The rate keeps running, so widening the band later sets it off again |
| **B**, bounce | turns round and heads back |
| **O**, once | the rate is zeroed. It stops there for good, whatever the band does afterwards |

So the whole ten-entry back-and-forth that this section used to describe is now
**three entries and no jump**:

    0: BOUNDS $48
    1: SET $400
    2: SWEEP +16 BOUNCE

The table runs out after entry 2 and the sweep outlives it, breathing between
`$400` and `$8FF` for as long as the note is held.

Two things worth knowing:

- **`B` beats `O`.** Both flags on one entry is a bad entry; the engine takes
  the bounce and ignores the once. `mkbank` refuses it outright.
- **The bounds are exact.** A rate that overshoots is clamped to the bound
  before it turns, so the band is the band whatever the rate is — you do not
  have to make the rate divide the range.
- **The ends of the register are not musical.** `$000` is silence and `$FFF` is
  a spike one 4096th of a cycle wide, which reads as a note petering out into
  static rather than as a wide pulse. That is the SID and not a fault, but it
  means a band ending at `$F` throws away the last thing you can hear. `B0C`
  is about as open as stays useful.

### How a note starts its width

By default every note starts at `$800`, a square. For a PWM patch that is the
wrong default and always was: repeated notes come out identical, which is the
machine-gun problem under another name. The voice patch's **hard restart pulse**
field chooses:

| | at note on |
|---|---|
| `SQUARE` | `$800`. What happens today, and what every existing patch does |
| `KEEP` | leave the width alone, so it carries on from the last note |
| `RANDOM` | somewhere random in the whole register |

`KEEP` is the one to reach for. It gives an evolving pad for nothing, and it is
also how a sweep spans **several notes** — the width carries across the note on
and the table re-establishes the same rate, so the drift continues through a
phrase instead of restarting on every key.

`RANDOM` is the **full register** and deliberately does **not** honour
`BOUNDS` — the bounds come from a table entry that has not run yet at note-on
time. A following `SET` or `SWEEP` collects the width back within a tick or
two, so in practice the difference is not audible; it is only worth knowing if
you are watching the first pulse of a note.

### `Delay` and `Jump`, which have not changed

- **`Delay` maxes at 15 steps** — 225ms at 125bpm — so long holds mean chaining
  several. This is the coarsest part of the whole system.
- **`Jump` costs a step.** It sets the index and writes; it does not execute the
  target entry on the same pulse.

### Picking a sweep rate

Steps to cross the full 0–4095 range, and the time at 125bpm:

| sweep | steps | time |
|---|---|---|
| ±1 | 4096 | 61 s |
| ±4 | 1024 | 15 s |
| ±16 | 256 | 3.8 s |
| ±64 | 64 | 0.96 s |
| ±127 | 32 | 0.48 s |

±127 crosses the range in about half a second. Anything under ±4 is slower than
most notes last, which is fine if what you want is drift rather than a sweep.

Those are full-range figures. Inside a band the sweep is that much quicker —
`B48` is a third of the register, so ±16 crosses it in about 1.3s and back
again in the same, which is a comfortable breathing rate.

The value is **signed**, and InsDesigner takes it that way — type `-6` and it
stores `$FA`. The list shows `Sweep -6` and `Sweep +6` so you can read a table
back at a glance.


## Where it still falls short

Said plainly, because you will find these anyway:

- **No SID panning.** Voices are where the wiring puts them. Panning needs the
  mixer coefficients and is a later job. CC 10 works on sample channels only.
- **Table stepping follows tempo.** Deliberate, and the same as a tracker's, but
  it means a tempo change moves your modulation with it. Vibrato does *not* —
  that has a speed in Hz and is independent.
- **No pulse width controller.** The pulse table is the only way to move a
  width, and it is patch data — so a width the *player* drives through a phrase
  is not expressible. `KEEP` covers a drift across several notes; it does not
  cover a hand on a wheel.
- **The player validates nothing.** InsDesigner explains a blocked channel and
  warns when a drum map drops duplicates, but neither end *refuses* an
  impossible map — it is simply allowed to misbehave. The tool is where
  mistakes get explained.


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
- **rtpMIDI can list Delia twice, and it is not Delia's fault.** If Delia's
  address changes - which it will, on Windows ICS, every single restart - rtpMIDI
  shows it as a connected participant *and* as a fresh directory entry, both
  named `DELIA-XXXX`. There is only ever one synth announcing one service;
  `python tools/deliasend.py --list` confirms it. The inference, which we have
  not verified against rtpMIDI's source, is that it identifies a participant by
  address rather than by the Bonjour name, so a machine that moves looks like a
  second machine. That it lets you add a participant by typing an IP and a port
  fits that reading. Untested on macOS, where the implementation is Apple's own
  and Bonjour-native throughout, so it may well not happen there at all.
  **Workarounds:** build with `DEF_DELIA_USEDHCP 0` in `src/delia.s` so the
  address stops wandering, or delete the stale participant and reconnect from
  the directory entry. Do not connect to the second entry while the first is
  live - Delia tracks one peer, so you would simply move the session.
- **On ICS, a phone or tablet cannot see Delia at all.** It is on your WiFi;
  Delia is on the PC's private 192.168.137.x network behind it. Bonjour does
  not cross from one to the other, and ICS lets connections out but not in, so
  the app never lists `DELIA-XXXX` and cannot reach it by address either.
  **Workaround, confirmed with TouchDAW on Android:** connect the app to the
  PC's rtpMIDI session instead, and let the PC carry it on to Delia - TouchDAW
  does this from one of its MIDI ports set to the PC's session. **Do not bridge
  the PC's network adapters** to get round it: that breaks ICS and takes the
  PC's internet with it. With the MEGA65 plugged into the router, phone and
  Delia share a network and should connect directly - not yet tried.


## The tests

`test/` carries a worked example of each feature, `.mid` beside `.mma`:

| | |
|---|---|
| `simple1`–`5` | notes, patches, samples |
| `vel1`, `vel2`, `vol1`, `sus1` | velocity, volume, sustain pedal |
| `drums1`, `drums2` | PERKEY drum maps; drums2 adds POLY chords and a bass |
| `dmap1` | a drum map per device with a note per key: a SID tambourine over sampled drums, key 54 a different drum on each (`tools/mkdmap.py` says what each part must sound like) |
| `wide1` | crowding — five voices and a sixth note that steals |
| `bend1`, `bend2`, `mod1`, `mod2` | pitch bend, bend range, vibrato |
| `expr1`–`3` | expression |
| `env1` | CC 72, 73, 75 — and that they do **not** follow a sounding note |
| `svol1` | CC 7 on a SID — master volume, and that it is chip state |
| `pan1`, `panvol1`, `alloff1` | pan, volume, the channel mode messages |
| `pancheck` | the DAC wiring, **all four voices**. Each alone at its own pitch, hard left then hard right, then a slow sweep. Every voice must go LEFT then RIGHT; one that goes the other way round has its own wiring entry wrong and says nothing about the other three. The sweep should cross the middle without dipping |
| `wobble1` | the mod wheel on a drum channel. Three held notes: a melodic sample channel, the same patch with PERKEY set, then a PERKEY **SID** channel. The first two must wobble in their middle second and the third must not |
| `ring1`, `sync1`, `sync2` | ring mod, hard sync, sync with filter sweeps |
| `wave1` | the wave table Delay command at four speeds |
| `pulse1` | the pulse table — square, narrow, PWM sweep, one-way drift |
| `pulse2` | bounds, bounce, once, and the note-on width. Parts 3 and 4 are a **pair** — plain and once are identical until the band widens under them, so they must end at different widths. Parts 5 and 6 are eight short notes each: 5 drifts, 6 scatters. No part parks at `$000` or `$FFF`, on purpose — see below |
| `demo1` | all of it at once, sixteen bars |
| `demo2` | **the FM chip** - bass, chords and lead against a drum kit, ten bars, one OPL |

Two of those are worth a word on how to read them, because both replaced a
fixture that could not tell a pass from a failure.

`pancheck` covers **all four** sample voices because a voice only reports on its
own wiring. The test it replaced drove two of them, which cannot distinguish the
two candidate wirings at all — and read as a pass for months.

`wobble1`'s first part is a **control**: that path has always worked, so if it
does not wobble the fixture is at fault and the other two parts mean nothing.
The third part is the other control — a build that had simply deleted the guard
rather than narrowing it would pass part two just as well, and would have given
every SID and FM kit a vibrato nobody asked for.

**A part that makes no sound has told you nothing.** Silence and a blocked
controller report identically, so for any of these say whether you heard the
note at all, separately from whether it did the thing.

**Start with `demo2`.** It is the new thing in this drop and the one most worth
breaking: four parts and a five piece kit out of one chip, with each part
arriving on its own so you can hear it arrive. Two bars of drums, then the bass
and chords, then the lead.

Then `demo1` for everything the SID side does, and `pulse1` and `wave1` if you
want to hear what the tables do on their own.
