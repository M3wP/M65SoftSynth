;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;Nigel
;===========================================================
;
;Ethernet, ARP, IPv4 and ICMP.  The ground the network side of
;the synth stands on.
;
;Ported in house style from the public domain MEGA65 BASIC
;Ethernet Library (tcpipstack, 64tass), which is where the
;controller's actual behaviour is written down - the receive
;metadata layout, the buffer rotate, the PHY settle time.  Its
;TCP, DNS and ring buffer are not here and never will be:
;AppleMIDI is UDP from end to end.
;
;THE FRAMES ARE DMA COPIED, NOT MAPPED.  etherload maps the
;controller in at $6000, which cannot work here - Delia is one
;flat block from $0801 and $6000 is code.  DMA touches no
;memory map at all, and bigglesworth.s already has the idiom.
;
;RECEIVE IS POLLED.  The controller can raise an IRQ on
;arrival and we deliberately do not use it.  The 45GS02 has
;one maskable line; the synth's 1kHz tick is already on it and
;does real work there - drain the MIDI ring, step the wave and
;pulse tables across twelve voices.  Packet handling next to
;that is long and ragged: a kilobyte and a half of DMA, a
;header checksum, a MIDI list to walk.  Sharing the line risks
;a MISSED TICK, and that tick is the clock AppleMIDI's session
;sync is built from - lose it and the session drifts and drops
;for reasons that look nothing like the cause.
;
;Against that there is nothing to win.  Interrupts buy latency
;when the main loop is busy; Delia's main loop does nothing
;else.  Worst case is one pass of it, microseconds, against a
;millisecond or so before a player could possibly notice.  So:
;poll, but drain a burst per pass so an arrival storm clears
;promptly instead of one frame per lap.  doc/DELIA.md has
;the long form.
;
;===========================================================


;-----------------------------------------------------------
;The controller, in the I/O page
;-----------------------------------------------------------
;$D6E0	bit 7 = clear to send.  Bits 1-0 hold it in reset, so
;	$00 asserts reset and $03 releases it.
;$D6E1	bit 5 = a received frame is waiting.  Bit 2 records
;	which buffer the controller last filled, and writing bit 1
;	to match it - see _nigelRotate - both acknowledges the
;	frame and makes that buffer VISIBLE to be read.
;$D6E5	bit 5 multicast, bit 4 broadcast, bit 0 no-promiscuous.
;$D6E9	our MAC address, six bytes, read only.
NIG_ETH_CTRL1		=	$D6E0
NIG_ETH_CTRL2		=	$D6E1
NIG_ETH_TXSZLO		=	$D6E2
NIG_ETH_TXSZHI		=	$D6E3
NIG_ETH_CMD			=	$D6E4
NIG_ETH_CTRL3		=	$D6E5
NIG_ETH_MAC			=	$D6E9


;-----------------------------------------------------------
;Frame buffers
;-----------------------------------------------------------
;These sit above the screen rather than inside the program, so
;three kilobytes of them cost nothing in the PRG.  $01 is $1D
;so the KERNAL is banked out and all of $E000-$FFFF is RAM to
;the CPU, while DMA reaches chip RAM regardless - both see the
;same bytes.
;
;1514 is a full frame: fourteen bytes of Ethernet header and
;the 1500 byte maximum payload.  Anything larger is dropped
;rather than truncated, because a truncated packet that still
;parses is worse than no packet at all.
VAL_NIG_FRMMAX		=	1514

ADDR_NIG_RXFRM		=	$EA00
ADDR_NIG_RXPAY		=	ADDR_NIG_RXFRM + 14

ADDR_NIG_TXFRM		=	$F200
ADDR_NIG_TXPAY		=	ADDR_NIG_TXFRM + 14

;UDP sits at a FIXED offset because Nigel refuses IP options -
;see _nigelIPCheck.  That is worth a great deal above here: the
;whole of DHCP can then address its packet absolutely, with
;sixteen bit offsets, instead of walking a pointer.  IP options
;are vanishingly rare and none of the three protocols Delia
;speaks would send them.
ADDR_NIG_RXUDP		=	ADDR_NIG_RXPAY + NIG_IP_HDRSZ
ADDR_NIG_RXUPAY		=	ADDR_NIG_RXUDP + NIG_UDP_HDRSZ

ADDR_NIG_TXUDP		=	ADDR_NIG_TXPAY + NIG_IP_HDRSZ
ADDR_NIG_TXUPAY		=	ADDR_NIG_TXUDP + NIG_UDP_HDRSZ

	.assert	ADDR_NIG_RXFRM + VAL_NIG_FRMMAX < ADDR_NIG_TXFRM, error, "Nigel RX buffer runs into TX"
	.assert	ADDR_NIG_TXFRM + VAL_NIG_FRMMAX < $FFFA, error, "Nigel TX buffer runs into the CPU vectors"
	.assert	ADDR_NIG_RXFRM >= ADDR_SCREEN + (80 * 25), error, "Nigel RX buffer runs into screen RAM"


;-----------------------------------------------------------
;Wire format offsets
;-----------------------------------------------------------
NIG_ETH_DST			=	0
NIG_ETH_SRC			=	6
NIG_ETH_TYPE		=	12
NIG_ETH_HDRSZ		=	14

;IPv4, from the start of the Ethernet payload
NIG_IP_VERIHL		=	0
NIG_IP_DSCP			=	1
NIG_IP_LEN			=	2
NIG_IP_ID			=	4
NIG_IP_FLGS			=	6
NIG_IP_TTL			=	8
NIG_IP_PROTO		=	9
NIG_IP_CHK			=	10
NIG_IP_SRC			=	12
NIG_IP_DST			=	16
NIG_IP_HDRSZ		=	20

;ARP, from the start of the Ethernet payload
NIG_ARP_HTYPE		=	0
NIG_ARP_PTYPE		=	2
NIG_ARP_HLEN		=	4
NIG_ARP_PLEN		=	5
NIG_ARP_OP			=	6
NIG_ARP_SHA			=	8
NIG_ARP_SPA			=	14
NIG_ARP_THA			=	18
NIG_ARP_TPA			=	24
NIG_ARP_SIZE		=	28

;UDP, from the start of the IP payload
NIG_UDP_SRCP		=	0
NIG_UDP_DSTP		=	2
NIG_UDP_LEN			=	4
NIG_UDP_CHK			=	6
NIG_UDP_HDRSZ		=	8

;ICMP, from the start of the IP payload
NIG_ICMP_TYPE		=	0
NIG_ICMP_CODE		=	1
NIG_ICMP_CHK		=	2

NIG_PROTO_ICMP		=	$01
NIG_PROTO_UDP		=	$11

;How many frames one call to nigelPoll may take before it hands
;the main loop back.  A burst clears promptly; a flood cannot
;monopolise us.  The same figure the tcpipstack settled on.
VAL_NIG_BURST		=	$08

;Serve $D6E0 bit 6 as a buffer flip request before looking for a
;frame, the way etherload does.  OFF: it is inferred from one
;example rather than documented, and if the bit means something
;else it discards buffers wholesale.  Turn it on only to test
;that specific idea, and watch FLIPS on screen while doing it.
	.define	DEF_NIG_FLIPSVC	0

;Minimum Ethernet frame before the FCS.  Anything shorter is
;padded, and the padding is link layer only - the IP length
;field is left alone.
VAL_NIG_FRMMIN		=	60


ptrNigChk			=	$A0
ptrNigCpy			=	$A2


;INW only reaches zero page on this CPU, and the counters are
;absolute, so they get the long form.
	.macro	__NIG_INC16 mem
	.local	@cont0
		INC	mem
		BNE	@cont0
		INC	mem + 1
	@cont0:
	.endmacro


;-----------------------------------------------------------
;State
;-----------------------------------------------------------
valNigMAC:
	.byte		$00, $00, $00, $00, $00, $00

;The address for milestone one, static on purpose.  DHCP is the
;next module along; hard coding it here first means that when
;nothing answers a ping, it is not because of DHCP.
;
;THIS IS THE WINDOWS ICS SUBNET.  Internet Connection Sharing
;puts the shared adapter on 192.168.137.1/24 and hands out
;192.168.137.x - it is its own little network, not the one the
;PC's wifi is on.  An address on any other subnet is not merely
;wrong, it is INVISIBLE: the PC decides the destination is not
;local, hands the packet to its default gateway, and nothing is
;ever sent down the cable to be answered.
;
;Check it with ipconfig on the Windows side and look at the
;adapter marked as shared.  If ICS has been told to use a
;different range, this is the one line to change.
valNigIP:
	.byte		192, 168, 137, 65
valNigMask:
	.byte		255, 255, 255, 0
valNigGate:
	.byte		192, 168, 137, 1

;The last EtherType seen, and the last metadata flags byte, both
;recorded BEFORE any filtering.  Between them they answer the
;only question that matters when nothing works: is anything
;arriving at all, and if so what.
valNigLastT:
	.byte		$00, $00
valNigLastM:
	.byte		$00

;Set once the controller has been brought up and the PHY given
;time to settle
flgNigUp:
	.byte		$00

;Receive metadata, the two bytes the NIC puts in front of every
;frame.  Byte 0 is the length low; byte 1 carries the length
;high nibble in bits 3-0 and then, upwards, multicast,
;broadcast, unicast-to-us and CRC error.
valNigMeta:
	.byte		$00, $00

valNigRXLen:
	.word		$0000
valNigRXPay:
	.word		$0000
valNigTXLen:
	.word		$0000

;Counters, all shown on screen.  They are the whole diagnostic
;surface at this stage - a stack that is receiving but not
;replying looks completely different from one that is deaf.
cntNigRX:
	.word		$0000
cntNigTX:
	.word		$0000
cntNigARP:
	.word		$0000
cntNigICMP:
	.word		$0000
cntNigDrop:
	.word		$0000

;Buffer flips served, and transmits that gave up waiting for
;clear to send.  Neither should climb in normal running, and
;both are silent failures if they do - which is exactly why
;they are counted rather than left to be guessed at.
cntNigFlip:
	.word		$0000
cntNigTXF:
	.word		$0000

valNigTmp0:
	.word		$0000

;Checksum working set
valNigChkS:
	.word		$0000
valNigChkW:
	.word		$0000
valNigChkL:
	.word		$0000
valNigChkR:
	.byte		$00, $00


;-----------------------------------------------------------
;DMA lists
;-----------------------------------------------------------
;The house idiom, as bigglesworth.s: a static F018A list with
;the fields that change patched in place, fired by writing the
;list address high byte to $D701 and the low byte to $D705.
;
;The controller's buffer is at $FFDE800 - megabyte $FF, bank
;$D, offset $E800.  The two metadata bytes come first, so the
;frame itself starts at $E802.
;
;COPIED, not mapped, and that is settled.  The buffer can be
;mapped at $D800 instead, which would let a frame be parsed in
;place - but the mapping takes all of $D800-$DFFF, so it takes
;the CIAs, and CIA#1 Timer A and B are the tick (felicity.s,
;$DC04 to $DC0F).  Toggling it around each frame is not just
;the toggle: the tick is an INTERRUPT and can land inside the
;window to find $DC00 gone.
;
;The copy it would save is small anyway - sizNigRX is patched
;with the real frame length, so an RTP-MIDI frame is about the
;60 byte minimum rather than 1514.

lstNigMeta:
	.byte		$0A					;F018A request format
	.byte		$80, $FF			;source megabyte $FF
	.byte		$81, $00			;destination megabyte $00
	.byte		$00					;no more options
	.byte		$00					;copy, last in chain
	.word		$0002				;two metadata bytes
	.word		$E800
	.byte		$0D
	.word		valNigMeta
	.byte		$00
	.word		$0000				;modulo, unused

lstNigRX:
	.byte		$0A
	.byte		$80, $FF
	.byte		$81, $00
	.byte		$00
	.byte		$00
sizNigRX:
	.word		$0000				;patched with the frame length
	.word		$E802				;past the metadata
	.byte		$0D
	.word		ADDR_NIG_RXFRM
	.byte		$00
	.word		$0000

lstNigTX:
	.byte		$0A
	.byte		$80, $00			;source megabyte $00
	.byte		$81, $FF			;destination megabyte $FF
	.byte		$00
	.byte		$00
sizNigTX:
	.word		$0000				;patched with the frame length
	.word		ADDR_NIG_TXFRM
	.byte		$00
	.word		$E800
	.byte		$0D
	.word		$0000


;-----------------------------------------------------------
nigelInit:
;-----------------------------------------------------------
;	Bring the controller up.  Takes about four and a half
;	seconds, nearly all of it waiting for the PHY, so the
;	caller is expected to have said something on screen first.

		LDA	#$00
		STA	flgNigUp

;	Our MAC.  The controller knows it; we only ever read it.
		LDX	#$05
@loop0:
		LDA	NIG_ETH_MAC, X
		STA	valNigMAC, X
		DEX
		BPL	@loop0

;	Receive filter: broadcast in, because ARP and DHCP need it,
;	multicast in, because mDNS does, promiscuous off.
;
;	Multicast means every multicast frame on the segment now
;	arrives here to be filtered in software.  That is the price
;	of being findable by name, and _nigelDispatch pays it with
;	one address compare before anything is copied further.
		LDA	NIG_ETH_CTRL3
		ORA	#%00110001
		STA	NIG_ETH_CTRL3

;	Reset, settle, release
		LDA	#$00
		STA	NIG_ETH_CTRL1

		JSR	_nigelWait100

		LDA	#$03
		STA	NIG_ETH_CTRL1

		JSR	_nigelWait100

;	Pulse the transmit state machine
		LDA	#$03
		STA	NIG_ETH_CTRL2
		LDA	#$00
		STA	NIG_ETH_CTRL2

;	Four seconds for the PHY to negotiate.  Shorter than this
;	and the first frames go into a link that is not up yet,
;	which looks exactly like a stack that cannot transmit.
		LDX	#40
@loop1:
		PHX
		JSR	_nigelWait100
		PLX
		DEX
		BNE	@loop1

;	Drop anything that arrived while we were waiting
		JSR	_nigelRotate

		LDA	#$01
		STA	flgNigUp

		RTS


;-----------------------------------------------------------
_nigelWait100:
;-----------------------------------------------------------
;	About a tenth of a second, counted in raster lines rather
;	than cycles so it does not care what speed the CPU is at.
;	Roughly 1600 lines either side of the Atlantic.

		LDX	#>1600
		LDY	#<1600

@loop0:
		LDA	$D012
		STA	valNigTmp0

@loop1:
		LDA	$D012
		CMP	valNigTmp0
		BEQ	@loop1

		DEY
		BNE	@loop0

		DEX
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_nigelRotate:
;-----------------------------------------------------------
;	Release the receive buffer so the controller can hand us the
;	next frame.
;
;	TWO writes, $01 then $03, because it is the 0 to 1 TRANSITION
;	on bit 1 that advances the buffer - not the level.
;
;	etherload instead writes a single byte whose bit 1 mirrors bit
;	2, the controller's record of which buffer it last filled.
;	That was tried here and it locks solid: with no advance, bit 2
;	never changes, so the same byte gets written again, so there
;	is still no edge.  Bit 5 stays set and the poll re-reads one
;	frame for ever - RX climbing at thousands a second with
;	nothing ever answered.
;
;	So this follows the tcpipstack, which is the reference that
;	demonstrably acknowledges frames on this machine.

		LDA	#$01
		STA	NIG_ETH_CTRL2
		LDA	#$03
		STA	NIG_ETH_CTRL2

		RTS


;-----------------------------------------------------------
_nigelFlip:
;-----------------------------------------------------------
;	While the controller is asking for a buffer flip, give it
;	one.
;
;	$D6E0 bit 6 is the request.  etherload spins on this before
;	it even looks for a frame, and without it the receiver wedges
;	- it stops having anywhere to put the next packet and simply
;	goes quiet, which from the far end is indistinguishable from
;	the link dying.
;
;	etherload spins for ever.  This does not: if the bit is stuck
;	we would hang the synth mid performance, which is a far worse
;	failure than a dropped frame.  The count is on screen so a
;	stuck bit shows up as a number climbing instead of silence.

		LDX	#$10

@loop0:
		LDA	NIG_ETH_CTRL1
		AND	#$40
		BEQ	@done0

		JSR	_nigelRotate

		__NIG_INC16	cntNigFlip

		DEX
		BNE	@loop0

@done0:
		RTS


;-----------------------------------------------------------
nigelPoll:
;-----------------------------------------------------------
;	Drain up to VAL_NIG_BURST frames and return.  Called from
;	the main loop, as often as it likes.

		LDA	flgNigUp
		BEQ	@done

		LDX	#VAL_NIG_BURST

@loop0:
		PHX
		JSR	_nigelRecv
		PLX

		BCS	@done

		DEX
		BNE	@loop0

@done:
		RTS


;-----------------------------------------------------------
_nigelRecv:
;-----------------------------------------------------------
;	One frame.
;
;	.C	OUT	Set if nothing was waiting

;	The flip service, if it is switched on.  It is off by default:
;	$D6E0 bit 6 being a flip request is read off etherload's
;	behaviour rather than any documentation, and a wrong guess
;	there throws away up to sixteen buffers per poll.
	.if	DEF_NIG_FLIPSVC
		JSR	_nigelFlip
	.endif

		LDA	NIG_ETH_CTRL2
		AND	#$20
		BNE	@got0

		SEC
		RTS

@got0:
;	Make the buffer that was just filled VISIBLE, before reading a
;	single byte of it.  The rotate is a buffer SELECT as much as an
;	acknowledge - etherload says so in as many words, "make last
;	used RX buffer visible", and reads the frame only afterwards.
;
;	This used to come after the copy, on the reasoning that
;	releasing the controller early was free.  It is the exact
;	opposite: copying first reads the buffer BEHIND the one that
;	has just arrived, so every reply waits for the next frame to
;	shove it out, and the link goes silent the moment the wire
;	does.
		JSR	_nigelRotate

;	The metadata is only two bytes but it decides whether the
;	frame is worth copying at all, so it comes down on its own
;	first.  A CRC error or a runt costs us two bytes of DMA
;	instead of fifteen hundred.
		LDA	#>lstNigMeta
		STA	$D701
		LDA	#<lstNigMeta
		STA	$D705

;	Length is the low byte plus the low nibble of the flags
		LDA	valNigMeta
		STA	valNigRXLen
		LDA	valNigMeta + 1
		AND	#$0F
		STA	valNigRXLen + 1

;	Bad CRC
		LDA	valNigMeta + 1
		AND	#$80
		LBNE	@drop0

;	Nothing there
		LDA	valNigRXLen
		ORA	valNigRXLen + 1
		LBEQ	@drop0

;	The length includes the four byte frame check sequence,
;	which the controller has already verified and which we have
;	no further use for.
		SEC
		LDA	valNigRXLen
		SBC	#$04
		STA	valNigRXLen
		LDA	valNigRXLen + 1
		SBC	#$00
		STA	valNigRXLen + 1

		LBCC	@drop0

;	Shorter than an Ethernet header cannot be a frame
		LDA	valNigRXLen + 1
		BNE	@size0

		LDA	valNigRXLen
		CMP	#NIG_ETH_HDRSZ
		LBCC	@drop0

@size0:
;	Longer than the buffer is dropped, not truncated
		LDA	valNigRXLen + 1
		CMP	#>VAL_NIG_FRMMAX
		BCC	@copy0
		LBNE	@drop0

		LDA	valNigRXLen
		CMP	#<VAL_NIG_FRMMAX
		BEQ	@copy0
		LBCS	@drop0

@copy0:
		LDA	valNigRXLen
		STA	sizNigRX
		LDA	valNigRXLen + 1
		STA	sizNigRX + 1

		LDA	#>lstNigRX
		STA	$D701
		LDA	#<lstNigRX
		STA	$D705

		SEC
		LDA	valNigRXLen
		SBC	#NIG_ETH_HDRSZ
		STA	valNigRXPay
		LDA	valNigRXLen + 1
		SBC	#$00
		STA	valNigRXPay + 1

		__NIG_INC16	cntNigRX

;	Record what arrived before anything gets a chance to reject
;	it.  A frame that is dropped by the MAC check or the
;	EtherType still proves the link, the filter and both DMA
;	directions are working, and that is most of the diagnosis.
		LDA	valNigMeta + 1
		STA	valNigLastM
		LDA	ADDR_NIG_RXFRM + NIG_ETH_TYPE
		STA	valNigLastT
		LDA	ADDR_NIG_RXFRM + NIG_ETH_TYPE + 1
		STA	valNigLastT + 1

		JSR	_nigelDispatch

		CLC
		RTS

@drop0:
;	Already rotated on the way in, so there is nothing left to
;	release here - only a frame we are not going to look at.
		__NIG_INC16	cntNigDrop

		CLC
		RTS


;-----------------------------------------------------------
_nigelDispatch:
;-----------------------------------------------------------
;	Destination MAC, then EtherType.
;
;	The controller is already filtering with NOPROM set, but the
;	tcpipstack's note is worth heeding: check the address
;	ourselves rather than trust the metadata flags.

		LDX	#$05
@loop0:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_DST, X
		CMP	valNigMAC, X
		BNE	@bcast0
		DEX
		BPL	@loop0

		JMP	@type0

@bcast0:
;	Not ours.  Broadcast, or the mDNS group, and nothing else.
		LDX	#$05
@loop1:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_DST, X
		CMP	#$FF
		BNE	@mcast0
		DEX
		BPL	@loop1

		JMP	@type0

@mcast0:
;	01:00:5E:00:00:FB.  IPv4 multicast puts the low twenty
;	three bits of the group into a MAC beginning 01:00:5E, so
;	224.0.0.251 has exactly one hardware address and it can be
;	compared rather than worked out.
		LDX	#$05
@loop2:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_DST, X
		CMP	datFrauMMAC, X
		BNE	@no0
		DEX
		BPL	@loop2

@type0:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_TYPE
		CMP	#$08
		BNE	@no0

		LDA	ADDR_NIG_RXFRM + NIG_ETH_TYPE + 1

		CMP	#$06
		BNE	@tstip0

		JMP	_nigelARP

@tstip0:
		CMP	#$00
		BNE	@no0

		JMP	_nigelIPv4

@no0:
		RTS


;-----------------------------------------------------------
_nigelARP:
;-----------------------------------------------------------
;	Answer a who-has for our address.  We never ask one: Delia
;	only ever replies to a peer that has already reached us, so
;	the peer's hardware address is always sitting in the frame
;	we are answering.  That removes the request path, the cache
;	and its ageing entirely.

		LDA	valNigRXPay + 1
		BNE	@len0

		LDA	valNigRXPay
		CMP	#NIG_ARP_SIZE
		LBCC	@no0

@len0:
;	Ethernet over IPv4, six byte hardware, four byte protocol
		LDA	ADDR_NIG_RXPAY + NIG_ARP_HTYPE
		LBNE	@no0
		LDA	ADDR_NIG_RXPAY + NIG_ARP_HTYPE + 1
		CMP	#$01
		LBNE	@no0

		LDA	ADDR_NIG_RXPAY + NIG_ARP_PTYPE
		CMP	#$08
		LBNE	@no0
		LDA	ADDR_NIG_RXPAY + NIG_ARP_PTYPE + 1
		LBNE	@no0

		LDA	ADDR_NIG_RXPAY + NIG_ARP_HLEN
		CMP	#$06
		LBNE	@no0
		LDA	ADDR_NIG_RXPAY + NIG_ARP_PLEN
		CMP	#$04
		LBNE	@no0

;	Request, not a reply
		LDA	ADDR_NIG_RXPAY + NIG_ARP_OP
		LBNE	@no0
		LDA	ADDR_NIG_RXPAY + NIG_ARP_OP + 1
		CMP	#$01
		LBNE	@no0

;	Asking for us?
		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXPAY + NIG_ARP_TPA, X
		CMP	valNigIP, X
		BNE	@no0
		DEX
		BPL	@loop0

;	Ethernet header - back to whoever asked, from us
		LDX	#$05
@loop1:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_SRC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_DST, X
		LDA	valNigMAC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_SRC, X
		DEX
		BPL	@loop1

		LDA	#$08
		STA	ADDR_NIG_TXFRM + NIG_ETH_TYPE
		LDA	#$06
		STA	ADDR_NIG_TXFRM + NIG_ETH_TYPE + 1

;	Fixed part of the payload comes straight back
		LDX	#$05
@loop2:
		LDA	ADDR_NIG_RXPAY, X
		STA	ADDR_NIG_TXPAY, X
		DEX
		BPL	@loop2

;	Reply
		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_ARP_OP
		LDA	#$02
		STA	ADDR_NIG_TXPAY + NIG_ARP_OP + 1

;	Sender is now us; target is the asker
		LDX	#$05
@loop3:
		LDA	valNigMAC, X
		STA	ADDR_NIG_TXPAY + NIG_ARP_SHA, X
		LDA	ADDR_NIG_RXPAY + NIG_ARP_SHA, X
		STA	ADDR_NIG_TXPAY + NIG_ARP_THA, X
		DEX
		BPL	@loop3

		LDX	#$03
@loop4:
		LDA	valNigIP, X
		STA	ADDR_NIG_TXPAY + NIG_ARP_SPA, X
		LDA	ADDR_NIG_RXPAY + NIG_ARP_SPA, X
		STA	ADDR_NIG_TXPAY + NIG_ARP_TPA, X
		DEX
		BPL	@loop4

		LDA	#<(NIG_ETH_HDRSZ + NIG_ARP_SIZE)
		STA	valNigTXLen
		LDA	#>(NIG_ETH_HDRSZ + NIG_ARP_SIZE)
		STA	valNigTXLen + 1

		__NIG_INC16	cntNigARP

		JMP	_nigelSend

@no0:
		RTS


;-----------------------------------------------------------
_nigelIPv4:
;-----------------------------------------------------------
;	Validate, then hand on by protocol.

		JSR	_nigelIPCheck
		BCS	@no0

;	For us?  Broadcasts are accepted too - DHCP replies arrive
;	that way, and this is where they will come in.
		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXPAY + NIG_IP_DST, X
		CMP	valNigIP, X
		BNE	@bcast0
		DEX
		BPL	@loop0

		JMP	@proto0

@bcast0:
		LDX	#$03
@loop1:
		LDA	ADDR_NIG_RXPAY + NIG_IP_DST, X
		CMP	#$FF
		BNE	@mcast0
		DEX
		BPL	@loop1

		JMP	@proto0

@mcast0:
;	224.0.0.251.  The hardware filter above will have let other
;	groups through as well, and this is where they stop.
		LDX	#$03
@loop2:
		LDA	ADDR_NIG_RXPAY + NIG_IP_DST, X
		CMP	datFrauMIP, X
		BNE	@no0
		DEX
		BPL	@loop2

@proto0:
		LDA	ADDR_NIG_RXPAY + NIG_IP_PROTO

		CMP	#NIG_PROTO_ICMP
		BNE	@tstudp0

		JMP	_nigelICMP

@tstudp0:
		CMP	#NIG_PROTO_UDP
		BNE	@no0

;	UDP arrives with the session module.  Until then it is
;	counted rather than silently ignored, so "the packets are
;	reaching us" and "the packets are being understood" stay
;	separate questions on screen.
		JMP	nigelUDP

@no0:
		RTS


;-----------------------------------------------------------
_nigelIPCheck:
;-----------------------------------------------------------
;	.C	OUT	Set if the packet should be dropped

;	Must hold a minimum header
		LDA	valNigRXPay + 1
		BNE	@ver0

		LDA	valNigRXPay
		CMP	#NIG_IP_HDRSZ
		BCC	@bad0

@ver0:
;	Version 4
		LDA	ADDR_NIG_RXPAY + NIG_IP_VERIHL
		AND	#$F0
		CMP	#$40
		BNE	@bad0

;	Header length, in 32 bit words, at least five of them
		LDA	ADDR_NIG_RXPAY + NIG_IP_VERIHL
		AND	#$0F
		CMP	#$05
		BCC	@bad0

		ASL
		ASL
		STA	valNigIHL

;	Twenty bytes and no options.  Everything above assumes the
;	transport header sits at a fixed offset, which is what lets
;	DHCP address its packet absolutely instead of walking a
;	pointer.  Options are vanishingly rare and none of the three
;	protocols Delia speaks would send them, so refusing them is
;	honest where guessing at the offsets would not be.
		CMP	#NIG_IP_HDRSZ
		BNE	@bad0

;	No fragments.  Reassembly is not something this needs and
;	accepting a fragment we cannot reassemble would be worse
;	than refusing it.  The don't-fragment bit is fine.
		LDA	ADDR_NIG_RXPAY + NIG_IP_FLGS
		AND	#$BF
		ORA	ADDR_NIG_RXPAY + NIG_IP_FLGS + 1
		BNE	@bad0

;	The header checksum, over the header the packet claims
		LDA	#<ADDR_NIG_RXPAY
		STA	ptrNigChk
		LDA	#>ADDR_NIG_RXPAY
		STA	ptrNigChk + 1

		LDA	valNigIHL
		STA	valNigChkL
		LDA	#$00
		STA	valNigChkL + 1

		JSR	_nigelChecksum

;	A correct header sums to $FFFF before complementing, so the
;	complement of a good one is zero.
		LDA	valNigChkR
		ORA	valNigChkR + 1
		BNE	@bad0

		CLC
		RTS

@bad0:
		SEC
		RTS


valNigIHL:
	.byte		$00


;-----------------------------------------------------------
_nigelICMP:
;-----------------------------------------------------------
;	Answer a ping.
;
;	Not needed for a note to sound, and worth every byte: one
;	command from the PC proves the receive filter, both DMA
;	directions, the checksum, ARP and IPv4 in a single stroke.

;	Echo request only
		LDA	ADDR_NIG_RXPAY + NIG_IP_HDRSZ + NIG_ICMP_TYPE
		CMP	#$08
		BNE	@no0

		LDA	ADDR_NIG_RXPAY + NIG_IP_HDRSZ + NIG_ICMP_CODE
		BNE	@no0

;	Only the simple case: a twenty byte header with no options.
;	Anything else is rare enough that refusing it is better than
;	guessing at the offsets.
		LDA	valNigIHL
		CMP	#NIG_IP_HDRSZ
		BNE	@no0

;	The whole frame comes across, then the few fields that
;	differ are overwritten.  The payload of an echo has to come
;	back byte for byte, so copying it is the work either way.
		LDA	valNigRXLen
		STA	valNigTXLen
		LDA	valNigRXLen + 1
		STA	valNigTXLen + 1

		JSR	_nigelCopyRXTX

;	Back to the sender, from us
		LDX	#$05
@loop0:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_SRC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_DST, X
		LDA	valNigMAC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_SRC, X
		DEX
		BPL	@loop0

		LDX	#$03
@loop1:
		LDA	ADDR_NIG_RXPAY + NIG_IP_SRC, X
		STA	ADDR_NIG_TXPAY + NIG_IP_DST, X
		LDA	valNigIP, X
		STA	ADDR_NIG_TXPAY + NIG_IP_SRC, X
		DEX
		BPL	@loop1

;	A reply starts its own life
		LDA	#$40
		STA	ADDR_NIG_TXPAY + NIG_IP_TTL

;	Echo reply
		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_HDRSZ + NIG_ICMP_TYPE

;	Both checksums have to be redone.  The ICMP one could be
;	adjusted in place - only the type byte moved, so the
;	complement shifts by a known amount - but recomputing it is
;	a handful of microseconds on a ping and leaves nothing to
;	reason about.
		JSR	_nigelICMPSum
		JSR	_nigelIPSum

		__NIG_INC16	cntNigICMP

		JMP	_nigelSend

@no0:
		RTS


;-----------------------------------------------------------
_nigelICMPSum:
;-----------------------------------------------------------
;	Over the whole ICMP message, which is the IP total length
;	less the header.

		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_HDRSZ + NIG_ICMP_CHK
		STA	ADDR_NIG_TXPAY + NIG_IP_HDRSZ + NIG_ICMP_CHK + 1

;	IP total length is big endian on the wire
		SEC
		LDA	ADDR_NIG_TXPAY + NIG_IP_LEN + 1
		SBC	#NIG_IP_HDRSZ
		STA	valNigChkL
		LDA	ADDR_NIG_TXPAY + NIG_IP_LEN
		SBC	#$00
		STA	valNigChkL + 1

		LDA	#<(ADDR_NIG_TXPAY + NIG_IP_HDRSZ)
		STA	ptrNigChk
		LDA	#>(ADDR_NIG_TXPAY + NIG_IP_HDRSZ)
		STA	ptrNigChk + 1

		JSR	_nigelChecksum

		LDA	valNigChkR
		STA	ADDR_NIG_TXPAY + NIG_IP_HDRSZ + NIG_ICMP_CHK
		LDA	valNigChkR + 1
		STA	ADDR_NIG_TXPAY + NIG_IP_HDRSZ + NIG_ICMP_CHK + 1

		RTS


;-----------------------------------------------------------
_nigelIPSum:
;-----------------------------------------------------------
;	Over the twenty byte header in the transmit buffer.

		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_CHK
		STA	ADDR_NIG_TXPAY + NIG_IP_CHK + 1

		LDA	#<ADDR_NIG_TXPAY
		STA	ptrNigChk
		LDA	#>ADDR_NIG_TXPAY
		STA	ptrNigChk + 1

		LDA	#NIG_IP_HDRSZ
		STA	valNigChkL
		LDA	#$00
		STA	valNigChkL + 1

		JSR	_nigelChecksum

		LDA	valNigChkR
		STA	ADDR_NIG_TXPAY + NIG_IP_CHK
		LDA	valNigChkR + 1
		STA	ADDR_NIG_TXPAY + NIG_IP_CHK + 1

		RTS


;-----------------------------------------------------------
_nigelChecksum:
;-----------------------------------------------------------
;	The Internet checksum: the one's complement of the one's
;	complement sum of the range as sixteen bit big endian
;	words, with an odd trailing byte padded by zero.
;
;	ptrNigChk	IN	start
;	valNigChkL	IN	length, consumed
;	valNigChkR	OUT	two bytes, in the order they go on the wire

		LDA	#$00
		STA	valNigChkS
		STA	valNigChkS + 1

@loop0:
		LDA	valNigChkL
		ORA	valNigChkL + 1
		BEQ	@done0

;	First byte of the word is the high half
		LDY	#$00
		LDA	(ptrNigChk), Y
		STA	valNigChkW + 1

		JSR	_nigelChkStep

		LDA	#$00
		STA	valNigChkW

		LDA	valNigChkL
		ORA	valNigChkL + 1
		BEQ	@add0

		LDY	#$00
		LDA	(ptrNigChk), Y
		STA	valNigChkW

		JSR	_nigelChkStep

@add0:
		CLC
		LDA	valNigChkS
		ADC	valNigChkW
		STA	valNigChkS
		LDA	valNigChkS + 1
		ADC	valNigChkW + 1
		STA	valNigChkS + 1

		BCC	@loop0

;	Carry wraps around to the bottom, which is what makes it
;	one's complement rather than two's
		INC	valNigChkS
		BNE	@loop0
		INC	valNigChkS + 1
		BNE	@loop0
		INC	valNigChkS

		JMP	@loop0

@done0:
		LDA	valNigChkS + 1
		EOR	#$FF
		STA	valNigChkR
		LDA	valNigChkS
		EOR	#$FF
		STA	valNigChkR + 1

		RTS


;-----------------------------------------------------------
_nigelChkStep:
;-----------------------------------------------------------
;	One byte forward, one byte fewer.

		INW	ptrNigChk

		LDA	valNigChkL
		BNE	@cont0

		DEC	valNigChkL + 1

@cont0:
		DEC	valNigChkL

		RTS


;-----------------------------------------------------------
_nigelCopyRXTX:
;-----------------------------------------------------------
;	valNigTXLen bytes of the received frame into the transmit
;	frame.  Both are fixed addresses in low memory, so this is
;	a plain loop rather than another DMA list - a ping is not
;	worth the descriptor.

		LDA	#<ADDR_NIG_RXFRM
		STA	ptrNigCpy
		LDA	#>ADDR_NIG_RXFRM
		STA	ptrNigCpy + 1

		LDA	#<ADDR_NIG_TXFRM
		STA	ptrNigChk
		LDA	#>ADDR_NIG_TXFRM
		STA	ptrNigChk + 1

		LDA	valNigTXLen
		STA	valNigChkL
		LDA	valNigTXLen + 1
		STA	valNigChkL + 1

@loop0:
		LDA	valNigChkL
		ORA	valNigChkL + 1
		BEQ	@done0

		LDY	#$00
		LDA	(ptrNigCpy), Y
		STA	(ptrNigChk), Y

		INW	ptrNigCpy
		INW	ptrNigChk

		LDA	valNigChkL
		BNE	@cont0

		DEC	valNigChkL + 1

@cont0:
		DEC	valNigChkL

		JMP	@loop0

@done0:
		RTS


;-----------------------------------------------------------
_nigelSend:
;-----------------------------------------------------------
;	valNigTXLen bytes out of the transmit frame.

;	Short frames are padded to the Ethernet minimum.  This is
;	link layer padding only - the IP length field still says
;	what the packet really is, and the receiver trims by that.
		LDA	valNigTXLen + 1
		BNE	@len0

		LDA	valNigTXLen
		CMP	#VAL_NIG_FRMMIN
		BCS	@len0

		TAX
		LDA	#$00
@loop0:
		STA	ADDR_NIG_TXFRM, X
		INX
		CPX	#VAL_NIG_FRMMIN
		BNE	@loop0

		LDA	#VAL_NIG_FRMMIN
		STA	valNigTXLen
		LDA	#$00
		STA	valNigTXLen + 1

@len0:
		LDA	valNigTXLen
		STA	NIG_ETH_TXSZLO
		STA	sizNigTX
		LDA	valNigTXLen + 1
		STA	NIG_ETH_TXSZHI
		STA	sizNigTX + 1

		LDA	#>lstNigTX
		STA	$D701
		LDA	#<lstNigTX
		STA	$D705

;	Make sure we are not still held in reset
		LDA	#$03
		STA	NIG_ETH_CTRL1

;	Wait for clear to send, but not for ever.  A cable that is
;	out must not wedge the synth.
		LDX	#$00
		LDY	#$00
@loop1:
		LDA	NIG_ETH_CTRL1
		AND	#$80
		BNE	@go0

		DEY
		BNE	@loop1
		DEX
		BNE	@loop1

		__NIG_INC16	cntNigTXF

		SEC
		RTS

@go0:
		LDA	#$01
		STA	NIG_ETH_CMD

		__NIG_INC16	cntNigTX

		CLC
		RTS

;-----------------------------------------------------------
nigelUDP:
;-----------------------------------------------------------
;	Unpack the header, remember who sent it, and hand it up.
;
;	Everything that answers a datagram - DHCP now, the AppleMIDI
;	session next - replies to whoever sent it, so the peer's
;	address AND hardware address are latched here.  That is what
;	lets Delia be a pure responder with no ARP request path and
;	no cache at all.

;	Must hold a UDP header
		LDA	valNigRXPay + 1
		BNE	@len0

		LDA	valNigRXPay
		CMP	#(NIG_IP_HDRSZ + NIG_UDP_HDRSZ)
		BCC	@no0

@len0:
;	The length the datagram claims, less its own header
		SEC
		LDA	ADDR_NIG_RXUDP + NIG_UDP_LEN + 1
		SBC	#NIG_UDP_HDRSZ
		STA	valNigUPayL
		LDA	ADDR_NIG_RXUDP + NIG_UDP_LEN
		SBC	#$00
		STA	valNigUPayL + 1

;	A length under eight borrows, and would otherwise become
;	sixty odd thousand bytes of payload that is not there
		BCC	@no0

		LDA	ADDR_NIG_RXUDP + NIG_UDP_SRCP
		STA	valNigUSrcP
		LDA	ADDR_NIG_RXUDP + NIG_UDP_SRCP + 1
		STA	valNigUSrcP + 1

		LDA	ADDR_NIG_RXUDP + NIG_UDP_DSTP
		STA	valNigUDstP
		LDA	ADDR_NIG_RXUDP + NIG_UDP_DSTP + 1
		STA	valNigUDstP + 1

		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXPAY + NIG_IP_SRC, X
		STA	valNigPeerIP, X
		DEX
		BPL	@loop0

		LDX	#$05
@loop1:
		LDA	ADDR_NIG_RXFRM + NIG_ETH_SRC, X
		STA	valNigPeerMAC, X
		DEX
		BPL	@loop1

		__NIG_INC16	cntNigUDP

;	Up to whoever owns the ports.  Delia provides this.
		JMP	deliaUDPRecv

@no0:
		RTS


;-----------------------------------------------------------
nigelUDPSend:
;-----------------------------------------------------------
;	Send the payload already sitting at ADDR_NIG_TXUPAY.
;
;	valNigTDMAC	IN	destination hardware address
;	valNigTDIP	IN	destination address
;	valNigTSIP	IN	source address - not always ours, DHCP
;				has to ask from 0.0.0.0
;	valNigTSP	IN	source port, as it goes on the wire
;	valNigTDP	IN	destination port
;	valNigUTXL	IN	payload length

		LDX	#$05
@loop0:
		LDA	valNigTDMAC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_DST, X
		LDA	valNigMAC, X
		STA	ADDR_NIG_TXFRM + NIG_ETH_SRC, X
		DEX
		BPL	@loop0

		LDA	#$08
		STA	ADDR_NIG_TXFRM + NIG_ETH_TYPE
		LDA	#$00
		STA	ADDR_NIG_TXFRM + NIG_ETH_TYPE + 1

;	IPv4, twenty byte header, no options
		LDA	#$45
		STA	ADDR_NIG_TXPAY + NIG_IP_VERIHL
		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_DSCP

;	Total length is header plus header plus payload, big endian
		CLC
		LDA	valNigUTXL
		ADC	#(NIG_IP_HDRSZ + NIG_UDP_HDRSZ)
		STA	ADDR_NIG_TXPAY + NIG_IP_LEN + 1
		LDA	valNigUTXL + 1
		ADC	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_LEN

;	A fresh identification per datagram.  Nothing here fragments,
;	so it only has to differ.
		__NIG_INC16	valNigIPID
		LDA	valNigIPID + 1
		STA	ADDR_NIG_TXPAY + NIG_IP_ID
		LDA	valNigIPID
		STA	ADDR_NIG_TXPAY + NIG_IP_ID + 1

;	Do not fragment, no offset
		LDA	#$40
		STA	ADDR_NIG_TXPAY + NIG_IP_FLGS
		LDA	#$00
		STA	ADDR_NIG_TXPAY + NIG_IP_FLGS + 1

		LDA	valNigTTL
		STA	ADDR_NIG_TXPAY + NIG_IP_TTL
		LDA	#NIG_PROTO_UDP
		STA	ADDR_NIG_TXPAY + NIG_IP_PROTO

		LDX	#$03
@loop1:
		LDA	valNigTSIP, X
		STA	ADDR_NIG_TXPAY + NIG_IP_SRC, X
		LDA	valNigTDIP, X
		STA	ADDR_NIG_TXPAY + NIG_IP_DST, X
		DEX
		BPL	@loop1

		LDA	valNigTSP
		STA	ADDR_NIG_TXUDP + NIG_UDP_SRCP
		LDA	valNigTSP + 1
		STA	ADDR_NIG_TXUDP + NIG_UDP_SRCP + 1

		LDA	valNigTDP
		STA	ADDR_NIG_TXUDP + NIG_UDP_DSTP
		LDA	valNigTDP + 1
		STA	ADDR_NIG_TXUDP + NIG_UDP_DSTP + 1

		CLC
		LDA	valNigUTXL
		ADC	#NIG_UDP_HDRSZ
		STA	ADDR_NIG_TXUDP + NIG_UDP_LEN + 1
		LDA	valNigUTXL + 1
		ADC	#$00
		STA	ADDR_NIG_TXUDP + NIG_UDP_LEN

;	IPv4 permits a zero UDP checksum, and the donated DHCP relies
;	on exactly that.  Taking it removes the pseudo header from
;	the send path entirely - the IP header still gets a real one,
;	which is the part routers actually inspect.
		LDA	#$00
		STA	ADDR_NIG_TXUDP + NIG_UDP_CHK
		STA	ADDR_NIG_TXUDP + NIG_UDP_CHK + 1

		JSR	_nigelIPSum

		CLC
		LDA	valNigUTXL
		ADC	#(NIG_ETH_HDRSZ + NIG_IP_HDRSZ + NIG_UDP_HDRSZ)
		STA	valNigTXLen
		LDA	valNigUTXL + 1
		ADC	#$00
		STA	valNigTXLen + 1

		JMP	_nigelSend


cntNigUDP:
	.word		$0000

;What the last datagram said, for whoever handles it
valNigUSrcP:
	.byte		$00, $00
valNigUDstP:
	.byte		$00, $00
valNigUPayL:
	.word		$0000

;And who sent it.  A responder never needs to look an address
;up: the peer is always the one it is answering.
valNigPeerIP:
	.byte		$00, $00, $00, $00
valNigPeerMAC:
	.byte		$00, $00, $00, $00, $00, $00

;Set up by the caller of nigelUDPSend
valNigTDMAC:
	.byte		$00, $00, $00, $00, $00, $00
valNigTDIP:
	.byte		$00, $00, $00, $00
valNigTSIP:
	.byte		$00, $00, $00, $00
valNigTSP:
	.byte		$00, $00
valNigTDP:
	.byte		$00, $00
valNigUTXL:
	.word		$0000

;The time to live a datagram goes out with.  Sixty four for
;everything ordinary; mDNS insists on 255, and a receiver is
;entitled to check, because anything less can only have come
;through a router and that protocol never leaves the link.
valNigTTL:
	.byte		$40

valNigIPID:
	.word		$0000
