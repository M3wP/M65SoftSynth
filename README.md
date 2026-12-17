# René and Delia

<p align="center"><img src="doc/logo/Ecclestial%20SS%20m65%2080.png"
alt="Ecclestial Software Solutions" width="480"></p>

A software synthesizer for the MEGA65. **Twenty-five voices across three
separate pieces of hardware, playing at once** — twelve SID voices on four
chips, four sample channels on the audio DMA, and nine FM voices on the OPL2
that has been sitting in the machine's I/O space all along. None of them are
borrowed from each other.

**V0.02.64B** — beta, and tested on real hardware.

| | |
|---|---|
| **René** | plays a MIDI file from the SD card |
| **Delia** | listens on the network, over AppleMIDI / RTP-MIDI |
| **Benito** | the engine behind both — and it comes out |
| **InsDesigner** | builds the instruments, the channel map and the bank |

An instrument built for one plays on the other. **InsDesigner is a Lazarus /
Free Pascal project and builds on Windows, macOS and Linux** — it is where
patches are designed and stapled to a MIDI file.

**[The brochure](doc/Rene%20and%20Delia.pdf)** is the tour.
**[FORTESTERS.md](doc/FORTESTERS.md)** is how to run it.

---

## Delia, on the network

Delia announces herself over Bonjour/mDNS as `DELIA-XXXX`, so she turns up by
name with nothing configured. Open a session and play:

**Audio MIDI Setup** (macOS · *Window ▸ Show MIDI Studio ▸ MIDI Network
Setup*) · **rtpMIDI** (Windows) · **rtpmidid** (Linux) · built in on iOS.

Instruments travel as ordinary MIDI SysEx. `tools/deliasend.py` sends them
straight to Delia over UDP and prints the whole conversation, so a refusal
arrives with its reason attached — or send the `.syx` from your DAW's own
SysEx function, or staple the bank to the song so playing it loads the
instruments first. [FORTESTERS.md](doc/FORTESTERS.md) has all three.

---

## Putting the engine in your own program

`benito.bin` is the engine with no program around it: a jump table at its
first byte, sixteen slots. Include `src/benito.inc` for the addresses and you
never link against a symbol table.

It is built for `$2000` and **loaded wherever you have room** — `phyllis`, a
956-byte resident shim, maps it over that window for the length of a call and
takes it away again. Change `BEN_` to `PHY_` and nothing else.

Three device flags and thirteen effect flags decide what is in it:
**20,862 bytes** with everything on, **6,499** for FM voices and nothing else.
A flag that cannot work fails the build by name.

`make george` builds the worked example — a whole program that loads the
engine and plays, and contains no engine at all. The brochure's *Under the
hood* pages have the numbers; `src/phyllis.inc` has the contract.

---

## Building

Needs [cc65](https://cc65.github.io/) with 45GS02 support,
[exomizer](https://bitbucket.org/magli143/exomizer/wiki/Home), and Python 3.

    make            rene.prg and delia.prg
    make release    packs both so BASIC 65 can RUN them
    make blob       the engine on its own
    make shim       the shim that banks it
    make george     the worked example
    make distro     the testers' zip
    make brochure   the press PDF
    make tool       InsDesigner (or open it in the Lazarus IDE)

**`rene65.prg` and `delia65.prg` are what ship** — put them on the card and
`RUN` them, no `GO64`. The unpacked builds exist so `etherload` and the serial
monitor have something that does not decrunch itself first.

`CC65BIN` and `EXOMIZER` in the Makefile point at the two tools. Every source
edit goes through `tools/patchfile.py`, because this tree mixes line endings
deliberately.

---

## Licensing, in two parts

**The networking is free for anyone to use in anything. The synth is free
for anything that does not make money.** [LICENSE](LICENSE) has the detail.

**MIT** — the Ethernet stack, DHCP, AppleMIDI, mDNS, the SD card and D81
readers, the loader and the shim for calling a banked engine, and the test
files. Take them. If you are writing anything for the MEGA65 that needs a
network or needs to read a file off the card, this is yours with no obligation
beyond keeping the notice. Nobody on this platform should have to write an
Ethernet stack again.

**Free for non-commercial use** under PolyForm Noncommercial 1.0.0, with a
commercial licence for anything that earns money — the engine, the device
modules, the players and the editor. The music you make with them is yours,
but making music to sell counts as commercial use of the software.

**Daniel England (M3wP)**, Ecclestial Solutions. The globe in the logo is
NASA's Blue Marble 2002, by Robert Simmon and Reto Stöckli.

---

## Where things are

    src/            one flat assembly tree, two programs
    doc/            the documents below, and the brochure
    tools/          Python tools, and InsDesigner in Free Pascal
    test/           instruments, banks and MIDI built by the tools

Modules are named after people, and not arbitrarily — `amy`, `robbie` and
`herbie` are the sample, SID and FM interfaces.

| | |
|---|---|
| [FORTESTERS.md](doc/FORTESTERS.md) | how to run it |
| [STRUCTURE.md](doc/STRUCTURE.md) | what each module is |
| [DELIA.md](doc/DELIA.md) | the network protocol |
| [DEVICEMAP.md](doc/DEVICEMAP.md) | how channels map to voices |
| [OPL.md](doc/OPL.md) · [OPLDESIGNER.md](doc/OPLDESIGNER.md) | the FM device, and its editor |
| [CLOCKS.md](doc/CLOCKS.md) | tempo and modulation timing |
| [HISTORY.md](doc/HISTORY.md) · [PLAN.md](doc/PLAN.md) | what changed, and what is next |

**Next version:** a pitch column in the wave table, chorus, and mixer
controls. Running *underneath* BASIC 65 is not a target — it means taking the
timers from the operating system, and those are not ours to take.
