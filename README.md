# René and Delia

A software synthesizer for the MEGA65. **Twenty-five voices across three
separate pieces of hardware, playing at once** — twelve SID voices on four
chips, four sample channels on the audio DMA, and nine FM voices on the OPL2
that has been sitting in the machine's I/O space all along. None of them are
borrowed from each other.

**V0.02.64B** — beta. It runs on real hardware and is tested there.

Two programs, one engine:

| | |
|---|---|
| **René** | plays a MIDI file from the SD card |
| **Delia** | listens on the network, over AppleMIDI / RTP-MIDI |
| **Benito** | the engine behind both — and it comes out, see below |

An instrument built for one plays on the other.

Start with **[the brochure](_press/Rene%20and%20Delia.pdf)** if you want to
know what it does, and **[doc/FORTESTERS.md](doc/FORTESTERS.md)** if you want
to run it.

---

## Putting the engine in your own program

`benito.bin` is the engine with no program around it: a jump table at its
first byte, sixteen slots, three bytes each. You include one file for the
addresses — `src/benito.inc` — and never link against a symbol table. Swap the
engine underneath and nothing in your code changes.

    make blob                 obj/benito.bin      the engine
    make shim                 obj/phyllis.bin     maps it into a bank
    make george               a worked example that loads both

The engine is built for `$2000` and **loaded wherever you have room**.
`phyllis` — 956 bytes, resident at the top of bank zero — maps it over that
window for the length of a call and takes it away again, so the address space
is yours the rest of the time. Its table mirrors the engine's slot for slot:
change `BEN_` to `PHY_` and nothing else. `src/phyllis.inc` is that contract.

`tony` loads it. An MDTF file is a stream of sized, self-describing blocks,
each saying where in the 28-bit address space it belongs; `tools/mkmdtf.py`
builds one and reads it back.

**george is 2,101 bytes and contains no engine at all.** That is the point of
it.

### What it costs

Three device flags and thirteen effect flags. A flag that cannot work fails
the build by name rather than quietly doing nothing.

| build | bytes |
|---|---|
| everything | 20,862 |
| no FM | 17,277 |
| no samples | 14,522 |
| samples only | 11,295 |
| SID only | 10,935 |
| all devices, notes on and off only | 15,633 |
| SID only, notes on and off only | 7,426 |
| FM only, notes on and off only | 6,499 |

Measured, not estimated. The all-flags-on build is checked byte-identical on
every change, which is what catches a guard that removes something it should
not.

---

## Building

Needs [cc65](https://cc65.github.io/) with 45GS02 support, and Python 3 for
the tools.

    make            rene and delia
    make distro     the testers' zip
    make brochure   doc/brochure.html to the press PDF
    make tool       InsDesigner, the instrument editor (Free Pascal)

`CC65BIN` in the Makefile points at the assembler.

Every source edit goes through `tools/patchfile.py`, which is there because
this tree mixes line endings deliberately and hand-editing broke that
repeatedly.

---

## Licensing, in two parts

**The networking is free for anyone to use in anything. The synth is not,
yet.** [LICENSE](LICENSE) has the detail; the short version:

**MIT** — `nigel.s` (Ethernet, ARP, IPv4, ICMP, UDP), `mustafa.s` (DHCP),
`foxxy.s` (AppleMIDI and RTP-MIDI), `frau.s` (mDNS), `bigglesworth.s` and
`minime.s` (SD card and D81), `austin.s`, and the Python tools around them.

Take them. If you are writing anything for the MEGA65 that needs a network or
needs to read a file off the card, this is yours to use, sell, embed and
modify with no obligation beyond keeping the notice. Nobody on this platform
should have to write an Ethernet stack or a DOS replacement again.

**Dual licensed, commercial terms pending** — the synth itself: the engine,
the device modules, the players and the editor.

`nigel.s` and `mustafa.s` are ports of xlar54's MEGA65 BASIC Ethernet Library,
public domain by its author's confirmation. LICENSE carries that record,
because the upstream files do not.

---

## Where things are

    src/            one flat assembly tree, two programs
    doc/            the documents below, and the brochure source
    tools/          Python tools, and InsDesigner in Free Pascal
    test/           instruments, banks and MIDI built by the tools
    _press/         the brochure, rendered

Modules are named after people, and the names are not arbitrary — `amy`,
`robbie` and `herbie` are the sample, SID and FM interfaces respectively, and
renaming them to something functional would lose the joke and the history
both.

| | |
|---|---|
| [FORTESTERS.md](doc/FORTESTERS.md) | how to run it |
| [STRUCTURE.md](doc/STRUCTURE.md) | what each module is |
| [DELIA.md](doc/DELIA.md) | the network side |
| [DEVICEMAP.md](doc/DEVICEMAP.md) | how channels map to voices |
| [OPL.md](doc/OPL.md) | the FM device |
| [OPLDESIGNER.md](doc/OPLDESIGNER.md) | the instrument editor |
| [CLOCKS.md](doc/CLOCKS.md) | tempo and modulation timing |
| [HISTORY.md](doc/HISTORY.md) | what changed and when |
| [PLAN.md](doc/PLAN.md) | what is being worked on, and why |

---

## Not in this version

A pitch column in the wave table, chorus, and mixer controls — all designed,
all slated for the next one.

Running underneath BASIC 65 is **not a target**. It means taking the timers
from the operating system, and those are not ours to take.
