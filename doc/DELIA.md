# Delia — network MIDI for the MEGA65

René plays a MIDI file at you. Delia is the synth you can **play**: a PC or Mac
opens an AppleMIDI session over the LAN and drives Benito's twelve SID voices
and four audio-DMA channels live.

Same engine, same patch banks, same device map. What is gone is the song — no
MIDI file, no tempo map, no seeking. What is new is the network.

## AppleMIDI is UDP, all of it

Two consecutive ports: a **control** port for session management and
**control+1** for RTP-MIDI data and clock sync. Convention is 5004/5005. There
is no TCP anywhere in the protocol. Bonjour/mDNS is UDP too — multicast to
`224.0.0.251:5353`.

Delia is a **responder only**. It never invites. That is not a limitation:
rtpMIDI on Windows and Audio MIDI Setup on macOS both work by you adding a host
and pressing Connect, so the peer always initiates. It halves the protocol and
removes clock-sync initiation entirely.

## What came from where

Two trees were donated as starting points, in `_M65/AppleMIDI/`.

**`etherload.a65`** (Ophis) is the minimal idiom — poll `$D6E1` bit 5, match ARP
by hand, check EtherType and port by absolute address. Useful as a shape
reference. Its one approach we did *not* take: it `MAP`s the controller in at
`$6000`, which cannot work here, because Delia is one flat block from `$0801`
and `$6000` is code.

**`tcpipstack/`** (64tass, 11,015 lines, public domain) is where the real value
is — and one finding matters more than the rest:

> **The stack has no UDP API.** Its jump table is TCP, DNS and DHCP only. It
> *speaks* UDP, but only privately inside `dhcp.asm` and `dns.asm`, each with
> its own hand-rolled header builder. It gives us the foundations UDP needs —
> Ethernet, ARP, IPv4, checksums — but not UDP itself.

Neither tree can be assembled into this project as-is: we are ca65, one flat
translation unit at `$0801`; the stack is 64tass at `*=$2000`, designed to be
BLOADed into bank 4 as a BASIC library. It is a port either way. So we port the
~1,100 lines needed and skip the ~4,000 lines of TCP, DNS and ring buffer.

| taken | from | why |
|---|---|---|
| Controller bring-up, RX metadata layout, buffer rotate, TX | `eth.asm` | Where the controller's real behaviour is written down |
| ARP, IPv4 validate, checksum, ICMP | `arp/ipv4/checksum/icmp.asm` | Small and directly useful |
| DHCP client | `dhcp.asm` | Already debugged against real routers |
| *skipped* | `tcp*.asm`, `dns.asm`, `rbuf.asm`, `api.asm` | No TCP in AppleMIDI |

## Modules

```
delia.s     top level: screen, main loop, key handling
nigel.s     Ethernet, ARP, IPv4, ICMP, UDP        <- the ground it stands on
mustafa.s   DHCP                                   (M2)
foxxy.s     AppleMIDI session and RTP-MIDI         (M3, M4)
frau.s      Bonjour, so it can be found by name    (M5)
scott.s     the device over system exclusive       (M6)

austin.s    shared prologue: zero page, addresses, math macros
felicity.s  shared loader: patch bank, device map, file name, CIA timer
```

`austin.s` and `felicity.s` came out of `rene.s` so that both programs could
use them. That move was verified as a pure relocation: identical binary size,
and all 646 debug symbols present before and after.

## Milestones

| | what | the checkpoint |
|---|---|---|
| **M0** | Lift the shared prologue and loader out of `rene.s` | `rene.prg` identical in size; `bangkok` plays unchanged — **done** |
| **M1** | Link: Ethernet, ARP, IPv4, ICMP. Static address | **`ping` answers** — **done** |
| **M2** | DHCP | An address from the router, and ping still works |
| **M3** | UDP and the AppleMIDI session | rtpMIDI goes green **and stays green** — **done**, 2ms |
| **M4** | RTP-MIDI parsing into `benitoEvent` | Play the PC keyboard, hear the MEGA65 — **done** |
| **M5** | mDNS | DELIA appears in rtpMIDI's list on its own |
| **M6** | The device over SysEx | A patch edited in the designer plays without touching the SD card — **done** |

The staging is deliberate. Both rtpMIDI and Audio MIDI Setup let you add a host
by IP and port, so Bonjour is needed for *discovery*, not for the session. M3
and M4 can be proved by hand, which means that when mDNS goes in at M5, any
failure is unambiguously mDNS.

## Bonjour, and being found by name

An address read off a screen and typed into a tool is not how anybody wants
to reach an instrument, and it stops being tolerable the moment there are two
of them. `frau.s` answers for Delia on the network so it can be picked from a
list.

mDNS is DNS with the server taken away: the same message format, sent to
`224.0.0.251:5353`, and every host answers for its own names. Delia only ever
**answers** — exactly as it only ever answers an AppleMIDI invitation — which
halves the protocol again.

### The name comes from the MAC

**`DELIA-xxxx`**, the last two bytes of the hardware address as four hex
digits. A chosen name reads better in a device list, but it collides the
moment two of these are on one desk, and mDNS conflict resolution would then
rename one of them to something arbitrary anyway. Taking the suffix from the
MAC means it is unique from the first packet and stable for the life of the
machine. It is on the screen, beside `NAME`, because it is the one thing
there somebody actually has to read.

**There are two names and they have to agree.** `strFoxName` in `foxxy.s` is
the AppleMIDI *session* name, sent when an invitation is accepted; the mDNS
instance name is what a browser lists. rtpMIDI shows the second while
browsing and the first once connected, so leaving them different meant
`DELIA-3F2A` in the directory and a plain `DELIA` in the participant list -
and with two synths on a desk, both participants would have been called
`DELIA`. `frauInit` patches the same four digits into both.

### The response is a fixed block of bytes

Our names never change after boot, so there is nothing to build at run time.
The four records a browser wants — PTR, SRV, TXT and A — are laid out once in
`datFrauRsp`, with the hex digits patched in when the MAC is known and the
address patched in whenever DHCP binds.

The PTR is the answer proper; SRV, TXT and A ride along as *additional*
records, which is what lets a browser show the name **and** connect to it
without a second round trip.

The compression pointers in that block are byte offsets into itself, so a
wrong one still assembles, still sends, and arrives as a name made of
whatever was at the address it pointed at. `tools/fraucheck.py` reads the
`.byte` directives straight out of `frau.s`, builds the bytes the assembler
will, and walks them as a DNS message — checking the source rather than a
copy of it, which is the only way a table like this can be checked without a
packet capture.

One detail that is easy to get backwards: **the PTR must NOT have the
cache-flush bit** and the other three must. A service PTR is *shared* —
every synth on the LAN answers with its own and none of them may evict the
others — while the SRV, TXT and A are unique to us.

### Unicast answers, and why they matter on Windows

A querier can set the top bit of a question's class to ask for the answer
back to itself rather than to the group. RFC 6762 calls it QU, and it exists
to spare the LAN traffic.

Here it earns its place for a much more practical reason. A browser that
wants a *multicast* answer has to join the group and bind port 5353 — and on
Windows that port usually already belongs to Bonjour, installed alongside
iTunes or rtpMIDI. A browser asking for a unicast answer needs an ephemeral
port and one datagram. rtpMIDI's own discovery asks the ordinary way and
still gets an ordinary multicast answer, so supporting both costs nothing.

### What it cost Nigel

Three things, all of them narrow:

- The receive filter gains multicast (`$D6E5` bit 5), so **every** multicast
  frame on the segment now arrives to be filtered in software. That is the
  price of being findable, and `_nigelDispatch` pays it with one address
  compare before anything is copied further.
- Both the link and IP layers accepted our address and broadcast and nothing
  else. Each gains one more case: `01:00:5E:00:00:FB` and `224.0.0.251`.
  IPv4 multicast puts the low 23 bits of the group into a MAC beginning
  `01:00:5E`, so that address has exactly one hardware address and it can be
  compared rather than worked out.
- The transmit path nailed the time to live at 64. mDNS is specified at 255
  and a receiver is entitled to check, because anything less can only have
  arrived through a router and this protocol never leaves the link. `valNigTTL`
  now carries it, and Frau is the only thing that changes it.

### Finding it

    python tools/deliasend.py --list
    python tools/deliasend.py --name DELIA-3F2A test/robot.syx
    python tools/deliasend.py test/pulse1.syx

With no address and no `--name`, a synth that answers on its own is used.
Several answering is an error that lists them rather than a guess. The
remembered address stays on underneath as the fallback for a network where
multicast is blocked, which happens more often than it should — some wireless
access points drop it as a matter of course.

## The device over system exclusive

Pressing F1 and typing a file name is fine for a fixed setup and useless for
authoring. `scott.s` carries the **whole device** — channel map, drum map and
patch bank — over MIDI system exclusive, so an edit in the designer reaches
the synth over the session that is already up.

### It is the same record, all the way down

`type, index, page, size(BE16)` then the bytes. That is what `rec()` writes
into an `.mma`, what `felicity.s` reads off the card, and what travels here.
`benitoAcceptPBPage` has never known where a record came from — it takes a
descriptor and a 32-bit pointer — so the whole of `scott.s` is transport and
none of it is engine.

`ptrPatchData` only advances when a record is **accepted**, which is what lets
a sample stream straight into staging with no buffer at all: a refused record
costs nothing but the bytes it overwrote. Staging is attic RAM from
`$08000000`, and both loaders already wrote through 32-bit indirects, so
moving it there changed only the starting value.

### The size field is 16 bit, so big samples arrive in pieces

`size(BE16)` caps one record at 65,535 bytes on the card and on the wire
alike. A larger sample is split across **consecutive page 1 records for the
same index**, and `benitoAcceptPBPage` adds them up rather than letting each
replace the last: the first sets `psmp`, the rest only grow `ssiz`, which is
correct because the loader wrote the bytes contiguously. A page 0 record
resets the tracker, so reloading a bank starts the length afresh instead of
doubling it.

`mkbank.py` and InsDesigner both split at 32K. Nothing else needs to know —
`scott.s` is type- and page-agnostic and carries the pieces without being
told what they are.

Two silent failures were removed when this went in, both the same shape.
`rec()` used to shift an oversized length into sixteen bits, which does not
fail: it writes a record whose length is the low half of the truth and whose
tail is read as the next record's header. And InsDesigner's file loader
refused anything over 65,535 bytes by doing **nothing at all** — file chosen,
no change, no message. Both now say so.

### The messages

    F0 7D 44 01 <cmd> <payload…> <sum> F7

`$7D` is the non-commercial manufacturer ID — no registration, and `$7E`/`$7F`
are the universal IDs so they are out. `$44` is `'D'`. `<sum>` is negated so
that command through checksum comes to zero mod 128, which means the receiver
can add bytes as they pass and check for zero at the end, holding no extra
state — and that matters when they arrive one at a time across several packets.

| cmd | | |
|---|---|---|
| `$10` | DEVICE BEGIN | opens a transaction, replaces everything |
| `$15` | EDIT BEGIN | opens a transaction, keeps everything |
| `$11` | REC OPEN | `type, index, page` and a 16-bit size in three 7-bit bytes |
| `$12` | REC DATA | chunk number, then 7-in-8 packed bytes |
| `$13` | REC CLOSE | the record's 16-bit sum |
| `$14` | DEVICE END | the record count — commits |
| `$16` | DEVICE ABORT | give up, restore the defaults, go ready |

Back the other way: `$7E` ACK and `$7F` NAK, both echoing the command and the
chunk. NAK reasons are `$01` checksum, `$02` framing or version, `$03` unknown
or reserved type, `$04` size, `$05` busy, `$06` bank full, `$07` the engine
refused it, `$08` the count at END, `$09` no transaction open.

### 256 bytes a chunk, and why exactly that

Seven data bytes become eight MIDI bytes, the first carrying their seven top
bits — the MIDI Sample Dump Standard idiom, 14% overhead against 100% for
nibbles. A 256-byte chunk packs to 293 and the whole message to 301, which
sits inside one RTP-MIDI packet from even a cautious sender. **In normal use
one message is one packet and the segmentation machinery never runs.**

256 rather than a multiple of seven because the receiver's addressing then
costs nothing: `base + index * 256` is one add into the second byte, and the
offset within the chunk is `Z` straight off the decoded count. The price is a
part-filled packing group at the end of each chunk, and the last group of a
record is part-filled anyway, so that path has to exist regardless.

Chunks are addressed rather than streamed, so a retransmission is idempotent
and out-of-order arrival is harmless. `demo1` is 208 chunks — 108, 39 and 48
for the three samples and 13 for everything else.

### The transaction, and the ready flag

`resetPatches` clears the bank *and* the channel map, so from the first record
to the last the synth has no patches and a default map, with notes still
arriving on the session throughout. That window needs a name.

`flgScoRdy` gates `deliaMIDIPut`: while it is clear, notes are dropped rather
than played against half an instrument. It is **set at boot**, because the
built-in defaults are a coherent configuration and Delia has to make a noise
out of the box; cleared by BEGIN; set again by a DEVICE END whose count agrees.

Three consequences worth stating:

- **DEVICE END carries the record count, and that is the `.mid` route's only
  integrity check.** A file played from a DAW gets no ACKs, so per-record
  checksums catch a record that arrived corrupted and nothing but counting
  catches one that never arrived at all.
- **An abandoned transaction must not wedge the synth mute.** Five seconds
  without a message and Delia aborts it itself, back to the defaults and
  ready. A synth silent because a cable was pulled mid-upload is a worse
  failure than one that forgot its instruments.
- **`EDIT BEGIN` is the one the designer will use most.** The same transaction
  with the reset left out, and a count of one.

### Room for the OPL

The type byte is the extension point, and the numbers mirror the device class
nibble the map itself uses — `$10` SID, `$20` DAC, **`$30` OPL**, `$40` map,
`$50` chip-global settings.

`$30` and `$50` are reserved, and reserved here means **received in full,
chunked, and verified against their own checksum**, then refused at REC CLOSE
with `$03`. The only thing missing is a driver to hand them to. When the OPL
lands it is one `JSR` in that dispatch and nothing in the protocol, the tool
or the file format changes.

`$50` exists because of the OPL trap in `DEVICEMAP.md`: OPL2 rhythm mode is
chip-global and steals three melodic channels from everything else. That is a
device-level setting with nowhere to live in a per-patch or per-channel
record, and it is precisely what would otherwise have forced a protocol change
on the day the OPL arrived.

The wire allows `index` 0-127, though `benitoAcceptPBPage` masks it to 31
today, so widening the engine later needs nothing from the protocol.

### Room for bank select

**The bank number is `page` bits 6-7.** Four banks, `page` itself 0-63, and
today's records use pages 0, 1 and 2 with those bits clear - so every existing
file is bank 0 already and nothing has to be rewritten.

It is not in `index`, and the reason is worth keeping because it is the whole
argument. The question is not which field is tidiest, it is **what today's
reader does when handed a file it predates**:

| field | how it is read now | an old reader given a banked record |
|---|---|---|
| `index` | `AND #$1F`, in three places | **silently loads bank 3's patch 5 as patch 5** - a wrong instrument, no complaint |
| `page` | exact compare, else `@fail` | **rejects the record** |
| `type` | `CMP #$10` / `CMP #$20` exact | rejects - but its low nibble mirrors the device map's *instance* nibble and should not be spent |

`index` is the one field whose failure is silent, which makes it the one field
the bank must not live in. `page` refuses the record instead, and a loud
refusal is the right behaviour for a reader meeting a format it does not know.

Using `page` also keeps the promise made two paragraphs up: `index` stays free
to widen to 0-127.

**The drum map question answers itself with the same field.** The map for bank
N is `type $40`, `page 1`, bank N - the same page number in a different bank.
`PLAN.md` proposed pages 1 to 4, which works, but would make the drum map the
one thing in the format addressed differently from everything else and would
need its own paragraph in every document from now on. One field answers both
questions and needs none.

**Driving it:** CC 0 latches the bank and **the next program change applies
it**, which is what the spec says and what hardware does. So a kit change is a
bank select followed by a program change, exactly how a drum machine is
addressed. On a PERKEY channel the program number itself is still ignored - the
key selects the patch - so the program change is purely the trigger that
commits the latched bank. CC 32 is accepted and ignored.

Bit 5 of `page` is left alone, so eight banks are available later without a
format change if four ever proves mean.

**None of this is built.** It is decided, so that the OPL record and anything
else claiming bytes is designed around it rather than into it.

### The `$F7` bug this fixed on the way

RTP-MIDI splits a long system exclusive across packets, and says so with the
terminator: `$F7` ends the message, `$F0` ends the *segment* with more to
come, `$F4` cancels. A continuation segment then **starts** with `$F7`.

Delia's parser knew only `$F7`-as-terminator. A `$F7` arriving where a status
byte was expected matched none of the system common compares, fell through,
cleared running status and had the rest of the packet walked as though it were
a MIDI list — playing whatever the patch data happened to spell. Nothing had
ever sent us system exclusive, so it never bit. The first bank upload would
have been the first time anybody heard it.

### Making it

    python tools/mkbank.py sysex --mma test/demo1.mma \
        --syx test/demo1.syx --mid test/demo1bank.mid --verify

`--syx` is the raw stream, for a live sender or the designer. `--mid` is a
format-0 file that loads its own instruments, with `--spacing` defaulting to
one tick — five milliseconds at 96 PPQN and 125bpm — because a DAW blasting
208 packets back to back can outrun the controller's receive buffers and there
are no ACKs on that route to hold it back. `--edit` opens with EDIT BEGIN
instead. `--verify` decodes the tool's own output back to records and checks
it against the source byte for byte.

`--song` puts the `.mma`'s own MIDI track after the dump, so **one file loads
its instruments and then plays them** - no `.mma` and no SD card at either
end. `--gap` is the pause between the two halves, a beat by default, because
DEVICE END has to have landed before the first note arrives.

If it has not - a sender running ahead of the network, say - `flgScoRdy` drops
that note rather than playing it against half an instrument. So the failure
mode is losing a note or two off the front, not a noise.

The tool walks records by their **length** and never switches on type, so the
day the designer starts writing `$30` records it carries them untouched.

### Sending it, and pacing

**The sender has to be paced.** The controller has very few receive buffers
and `nigelPoll` drains at most eight frames a lap, so a host that empties a
whole dump onto the wire as fast as it can will have most of it dropped. This
is not a thing the receiver can fix from its end.

A DAW that offers to send its SysEx banks at load time does exactly that -
it ignores the tick spacing in the file entirely and dumps the lot. That
makes `--spacing` useless on that route, and it is why the live route wants a
tool that can pace.

**MIDI-OX is the right tool for the live route.** `View -> SysEx`, then
`Command Window -> Load File` for the `.syx`, then `Send SysEx`. In
`SysEx -> Configure`, set **Delay After F7** to 20-30ms; 242 messages then
take five to eight seconds, comfortably inside the five second transaction
timeout, and nothing is dropped.

It also earns its place as a diagnostic: MIDI-OX's display shows what comes
*back*, so the ACK and NAK replies can be read directly, reason byte and all,
instead of being inferred from two numbers on the MEGA65's screen.

### The lost BEGIN, and why it used to be fatal

`flgScoBad` was the only thing gating the write in `_scottData`, and it was
negative logic - set when something had gone wrong. The "no transaction open"
path in `_scottOpen` NAKs and returns **before** setting it, and before
setting `valScoBase`, which at boot is `$00000000`.

So a dropped DEVICE BEGIN did this: `REC OPEN` NAKed `$09` and marked nothing;
the `REC DATA` that followed computed `$00000000 + index * 256` and wrote a
patch over the zero page and then the stack. The machine died and the session
went with it, and the frozen screen read `NAK 1  LAST 09`.

The lesson is about the direction of the flag. A flag meaning *something went
wrong* has to be set on every failing path, and eventually one is missed. A
flag meaning *this record is open and writable* is clear unless something
deliberately set it, and every path that fails simply leaves it alone. It is
now `flgScoRec`, positive, set only by a `REC OPEN` that agreed to everything
- including that the cursor is inside **both** ends of the patch bank.

## Receive is polled, not interrupt driven

The controller can raise a CPU interrupt on packet arrival. Delia does not use
it, and this is a decision rather than an oversight.

The 45GS02 has one maskable IRQ line. The synth's tick is already on it at 1kHz
doing real work — drain the MIDI ring, step the wave and pulse tables across
twelve voices. Packet handling next to that is long and ragged: up to 1.5KB of
DMA, a header checksum, a MIDI list to walk, several of those back to back in a
broadcast burst. Sharing the line risks a **missed tick** — and that tick is the
clock AppleMIDI's `CK` timestamps are built from. Lose it and the session
drifts and drops for reasons that look nothing like the cause.

Against that there is nothing to win. Interrupts buy latency when the main loop
is busy; Delia's main loop does nothing else. Worst case is one pass of it —
microseconds, against a 1–3ms perceptual floor. There is no accuracy argument
either: notes play on arrival, so no arrival timestamp is ever used.

What we take instead is a **burst limit** — `nigelPoll` drains up to 8 frames
per call, so a burst clears promptly without a flood monopolising the loop.

`nigelPoll` assumes nothing about its caller, so moving it onto an interrupt
later is a one-line change of call site — a decision to make with a
measurement, not a guess.

**Unverified**: `$FFDFE05` as `ETH_IRQ_ENABLE` is not in any documentation to
hand, and `etherload.a65:89` also pokes `$D6E1` under the comment *"not
generating IRQs (we will poll it)"*, so IRQ gating may sit in more than one
register. That needs pinning down before anything relies on it.

## Memory

```
$0200 - $02FF   free
$0300 - $03FF   bigglesworth file name
$0400 - $05FF   bigglesworth sector buffer
$0600 - $07FF   free
$0801 - $CFFF   program, 51199 bytes
$E000 - $E7CF   screen, 80 x 25
$EA00 - $EFE9   Nigel RX frame, 1514 bytes
$F200 - $F7E9   Nigel TX frame, 1514 bytes
$FFFA           CPU vectors
```

**`$0200-$02FF` and `$0600-$07FF` are free** — 768 bytes below the program,
once BASIC and the KERNAL are banked out. They are the obvious home for a
buffer that would otherwise be `.res`'d into the PRG, and mDNS will want
scratch space for name encoding.

The sector buffer is one that took that offer. It was at `$C000`, which was
safe only while the linker stopped there — `src/m65.cfg` puts the ceiling at
the I/O page now, so the program grows through `$C000` and a sector read would
have overwritten it.

The frame buffers sit above the screen rather than inside the program, so three
kilobytes of them cost nothing in the PRG. `$01` is `$1D`, so the KERNAL is
banked out and all of `$E000-$FFFF` is RAM to the CPU, while DMA reaches chip
RAM regardless — both see the same bytes. `nigel.s` asserts at build time that
the two buffers clear the screen, each other, and the vectors.

Frames are **DMA copied**, not mapped, using the static-list idiom already in
`bigglesworth.s:127`. The controller's buffer is at `$FFDE800` — megabyte `$FF`,
bank `$D`, offset `$E800` — with two metadata bytes in front of every received
frame, so the frame itself starts at `$E802`.

Receive metadata, byte 1: bits 3-0 are the length's high nibble, then bit 4
multicast, bit 5 broadcast, bit 6 unicast-to-us, bit 7 CRC error. Bad frames
and runts are rejected on those two bytes alone, before any copy.

### Releasing the receive buffer

This cost three hardware runs, so the evidence is written down and not just the
conclusion.

| | rotate value | order | result |
|---|---|---|---|
| A | `$01` then `$03` | after the read | ARP resolved, 3 pings answered, **rising latency**, then dead |
| B | mirrored bit 2 | after the read | RX climbing continuously, ARP never answered |
| C | mirrored bit 2 | before the read | same as B |
| **D** | `$01` then `$03` | **before** the read | **works** — what Nigel does |

**The value must be two writes.** `$01` then `$03` produces a 0 to 1
*transition* on bit 1, and it is the transition that advances the buffer, not
the level. etherload instead writes a single byte whose bit 1 mirrors bit 2 —
the controller's record of which buffer it last filled — and that locks solid
here: with no advance, bit 2 never changes, so the same byte is written again,
so there is still no edge. Bit 5 stays set and the poll re-reads one frame for
ever. The signature is unmistakable: **RX climbing at thousands a second with
nothing ever answered.**

**The order must be rotate-then-read.** etherload's comment is the clue —
*"make last used RX buffer visible"*, and it reads the frame only afterwards.
Reading first, on the reasoning that releasing the controller early is free, is
exactly backwards: it reads the buffer **behind** the one that just arrived.
The symptom there is equally distinctive — a few packets answered with rising
latency, then silence for good, because each reply waits for the *next* frame
to shove it out, so round-trip time tracks whatever unrelated chatter is on the
wire, and when the wire goes quiet so does the reply. Run A gave 423ms, 484ms,
3491ms, timeout, dead.

**Do not mix the two references.** etherload and the tcpipstack disagree on
both points, and each is internally consistent. Taking the value from one and
the order from the other — B and C — gives a receiver that fails both ways at
once.

**`$D6E0` bit 6 as a flip request is switched off** (`DEF_NIG_FLIPSVC`). It is
inferred from etherload's behaviour rather than from documentation, and a wrong
guess discards up to sixteen buffers per poll. `FLIPS` stays on screen so the
idea can be tested on its own if it is ever needed.

## UDP, and DHCP

The donated stack builds UDP headers privately inside `dhcp.asm` and
`dns.asm`. Delia needs UDP three times over — DHCP, AppleMIDI, mDNS — so it is
written once, in `nigel.s`, as `nigelUDP` on the way in and `nigelUDPSend` on
the way out.

**Nigel refuses IP options.** `_nigelIPCheck` requires a 20-byte header, which
puts the transport header at a fixed address. That is worth a great deal
further up: DHCP can address its whole packet absolutely, with 16-bit offsets,
instead of walking a pointer through 300 bytes. Options are vanishingly rare
and none of the three protocols Delia speaks would ever send them, so refusing
them is honest where guessing at the offsets would not be.

**The UDP checksum is sent as zero**, which IPv4 permits and the donated DHCP
already relies on. That removes the pseudo-header from the send path entirely.
The IP header still gets a real checksum, which is the part routers inspect.

**Nigel knows no port numbers.** It unpacks the header, latches who sent it —
address *and* hardware address — and calls `deliaUDPRecv`, which routes by
port. That is the seam 5004, 5005 and 5353 will join. Latching the peer's MAC
is what lets Delia be a pure responder with no ARP request path and no cache at
all: the peer is always the one being answered.

`mustafa.s` is the DHCP client — DISCOVER, OFFER, REQUEST, ACK, with retry
backoff and option parsing for the mask and router. Written in house style
rather than ported line-for-line, since the protocol is the only part that was
missing.

Three things worth knowing about it:

- **Failure is not fatal.** If nothing answers within six attempts, the
  compiled address in `nigel.s` stands and the screen says `NO SERVER - FIXED
  ADDRESS`. A synth that will not start because a router is slow would be a
  worse machine than one that comes up on a fixed address. That the screen
  distinguishes the two matters — an address from a server and an address from
  the source read identically on the line above, and they fail in completely
  different ways.
- **Replies are asked for as broadcast** (the BOOTP flag `$8000`). We have no
  address yet, so a unicast reply addressed to the one being offered would be
  dropped by our own filter before it arrived.
- **The tick comes from `$D012` wrapping**, about 61 times a second on either
  standard — 15,600 raster lines per second on PAL, 15,763 on NTSC. No frame
  rate is assumed and no timer is borrowed. The player's CIA is not Delia's to
  take, and this has to keep running while the synth is doing everything else.

## The session, and the two clocks

`foxxy.s` answers invitations on 5004 and 5005 — they are invited separately,
so the session is only up once both have been — and answers the clock sync on
the data port.

**The clock reply is the whole game.** A session that handshakes and then drops
after half a minute is almost always an unanswered `CK`: the peer re-syncs
every few seconds and times the session out when nothing comes back.

AppleMIDI counts in units of 100µs. Delia's tick is a millisecond, so the
timestamp is the tick count times ten — exact, nothing rounded. Both clocks
come off **one** CIA timer:

- **session clock** = tick × 10, in 100µs units
- **musical pulse** = every 15 ticks, which is a 128th note at 125bpm exactly

The limitation of deriving one from the other: at other tempi the table step
quantises to whole milliseconds — 120bpm wants 15.625ms and gets 15 or 16,
about 4% out. That affects only the **rate of the wave and pulse tables and the
LFO**, never note timing, because notes play on arrival and their timing is the
sender's. And there is no tempo at all until MIDI clock is followed.

If both ever need to be exact, the clean answer is a free-running counter on
**CIA#2**, leaving CIA#1 free to be reprogrammed per tempo as René does. CIA#2's
interrupt is wired to NMI, which cannot be masked at the CPU — but it need never
be enabled: **a CIA timer counts whether or not its interrupt is armed**, and
the mask at `$DD0D` is separate from the counting. `quincy.s` already does
exactly this with CIA#1 during calibration, and `_deliaSafeIRQ` already leaves
CIA#2 silent. Nothing but `_foxxyStamp` reads the tick, so that change stays
local.

## The tick owns the synth, and borrows the math unit

Notes arrive on the main loop and the synth is stepped from the tick, so a
parsed message cannot be handed straight to `benitoEvent` — it would land in
the middle of `benitoPulse` walking the same twelve voices. Wrapping the call
in `SEI` would work and would stall the tick for the length of a note-on; a
**32-entry queue** removes the race instead of narrowing it, and lets a chord
spread over several ticks rather than being done inside one. `cntDelMLost`
counts anything dropped, and should never move.

**`deliaIRQ` saves and restores the math unit.** `$D770-$D777` are read on the
way in and written back on the way out, with a wait for the unit to settle
before returning. Writing `$D770` restarts it, so borrowing it without putting
it back does not perturb an interrupted calculation — it replaces it. Guarding
at each call site works too, but puts the obligation on every future piece of
main-loop code that wants to multiply; this way the tick is invisible.

What still needs `SEI` on the main loop is reading `cntDelTick` itself — it is
four bytes and the tick increments it, so a live read can catch a carry half
made. That is a different invariant and it stays.

## Testing

Load `obj/delia.prg` and `RUN`. Startup takes about six seconds — two for
Quincy's clock calibration, four waiting for the PHY to negotiate. Both say so
on screen while they happen.

Then, from the Windows host:

```
ping 192.168.137.65
```

From M2 the address on screen is whatever ICS handed out, so ping *that*
instead. The `DHCP` line says where it came from: `BOUND` means a server
answered, `NO SERVER - FIXED ADDRESS` means the compiled one below is in use.

### The address has to be on the ICS subnet

The MEGA65 here is connected through **Windows Internet Connection Sharing**,
which is its own little network: the shared adapter sits at **192.168.137.1**
with a /24 mask, and ICS hands out 192.168.137.x by its own DHCP server. It is
not the subnet the PC's wifi is on.

An address outside that range is not merely wrong, it is **invisible**. The PC
decides the destination is not local, hands the packet to its default gateway,
and nothing is ever sent down the cable to be answered — no ARP, no ICMP,
nothing to see at either end. The first attempt at this milestone used
192.168.1.65 and failed exactly that way.

Confirm the range with `ipconfig` on the Windows side, looking at the adapter
marked as shared. If ICS has been told to use something else, `valNigIP` in
`nigel.s` is the one line to change.

When the `DHCP` line says `NO SERVER` on ICS, the usual cause is ICS itself
having stopped sharing; the check and the fix are in
[FORTESTERS.md](FORTESTERS.md), *Plugged into a Windows PC*.

This also explains why the tcpipstack worked here before: ICS runs a DHCP
server, so the stack was handed a correct address automatically. M1 is the only
step that skips DHCP, which is precisely why it is the one that had to be told.

### Reading the screen

- **MAC** — a real address, not zeros. This alone proves the controller answered.
- **RX FRAMES** — climbing steadily is right. Climbing at thousands a second
  means the rotate is not acknowledging; see the table above.
- **ARP** — 1 or more once the PC tries to reach us. RX climbing with ARP at
  zero means frames arrive but are not understood.
- **ICMP** — one per ping.
- **DROPPED** — some is normal (CRC errors, oversize).
- **UDP** — zero until M3. It is counted rather than ignored so that "packets
  are reaching us" and "packets are being understood" stay separate readings.
- **FLIPS/TXF** — buffer flips served (zero while `DEF_NIG_FLIPSVC` is off) and
  transmits that gave up waiting for clear-to-send. TXF should stay at zero.
- **ETH D6E1/5** — the two controller registers raw. `$D6E1` bit 5 means a frame
  is waiting; `$D6E5` should read back the filter we set.
- **LAST FRAME** — EtherType then the receive metadata flags, both recorded
  before any filtering. `0806` is ARP, `0800` is IPv4.

`ping -t` for a minute is the real test. A stack that answers once and then goes
quiet is failing to release the receive buffer.

### Reading the session rows

```
SESSION      UP
CK/IN/MIDI   47     2     31
UPTIME/LOST  128    0
```

- **`CK`** climbing steadily is the clock sync being answered — the thing that
  keeps the session alive.
- **`IN`** should reach 2. Control and data ports are invited separately.
- **`MIDI`** counts RTP-MIDI packets that parsed.
- **`UPTIME`** is whole seconds straight off the tick. It is the one number
  that says whether the millisecond really is a millisecond — everything the
  session is timed by hangs off it. Check it against a watch. It also
  exercises the math unit from the main loop while notes fire in the tick, so
  a broken save/restore in `deliaIRQ` would show up here as nonsense.
- **`LOST`** is MIDI messages dropped because the queue was full. Should stay
  at zero.

`HELP` still runs Quincy's clock test, exactly as in René. It takes the screen
to print its report and holds it until a key is pressed, then redraws.
