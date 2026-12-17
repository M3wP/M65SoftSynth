;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;Mustafa
;===========================================================
;
;The DHCP client.  He answers when you ask him.  Three times.
;
;DISCOVER, OFFER, REQUEST, ACK, with retry backoff and option
;parsing for the mask and the router.  Written in house style
;rather than ported line for line from the donated dhcp.asm,
;which builds its own UDP headers privately; here that work is
;done once in nigel.s and this is only the protocol.
;
;A failure is NOT fatal.  If nothing answers, the compiled
;address in nigel.s stands and the screen says so.  A synth
;that will not start because a router is slow would be a much
;worse machine than one that comes up on a fixed address.
;
;===========================================================


;The two reserved ports.  Both fit in a byte, so the high half
;of each is always nought on the wire.
VAL_MUS_PORTS		=	67
VAL_MUS_PORTC		=	68

;BOOTP, from the start of the UDP payload
MUS_OP				=	0
MUS_HTYPE			=	1
MUS_HLEN			=	2
MUS_HOPS			=	3
MUS_XID				=	4
MUS_SECS			=	8
MUS_FLAGS			=	10
MUS_CIADDR			=	12
MUS_YIADDR			=	16
MUS_SIADDR			=	20
MUS_GIADDR			=	24
MUS_CHADDR			=	28
MUS_MAGIC			=	236
MUS_OPTS			=	240

MUS_OP_REQUEST		=	1
MUS_OP_REPLY		=	2

;Option codes
MUS_OPT_PAD			=	0
MUS_OPT_MASK		=	1
MUS_OPT_ROUTER		=	3
MUS_OPT_DNS			=	6
MUS_OPT_REQIP		=	50
MUS_OPT_LEASE		=	51
MUS_OPT_MSGTYPE		=	53
MUS_OPT_SRVID		=	54
MUS_OPT_PRL			=	55
MUS_OPT_END			=	255

;Message types
MUS_DISCOVER		=	1
MUS_OFFER			=	2
MUS_REQUEST			=	3
MUS_ACK				=	5
MUS_NAK				=	6

;States.  Anything at or above BOUND is finished with, one way
;or the other, and stops the poll doing any more work.
VAL_MUS_OFF			=	$00
VAL_MUS_DISC		=	$01
VAL_MUS_REQ			=	$02
VAL_MUS_BOUND		=	$03
VAL_MUS_FAIL		=	$04

;$D012 wraps every 256 raster lines, which is about sixty one
;times a second on either standard - 15600 lines per second on
;PAL, 15763 on NTSC.  Close enough that one tick is a sixtieth
;either side of the Atlantic, and it needs no frame rate and no
;timer of its own.
VAL_MUS_SECOND		=	61

;First retry after a second, doubling to about eight, which is
;the shape the donated client settled on.
VAL_MUS_BACK0		=	64
VAL_MUS_BACKMX		=	512
VAL_MUS_TRIES		=	6


ptrMusOpt			=	$A8


valMusState:
	.byte		VAL_MUS_OFF

;The transaction.  Held across retries of the SAME exchange, and
;changed only when discovery restarts, which is what lets a
;server tell our retry apart from a new client.
valMusXID:
	.byte		$00, $00, $00, $00

valMusSrvID:
	.byte		$00, $00, $00, $00
valMusOffer:
	.byte		$00, $00, $00, $00

;Countdown to the next retry, in $D012 wraps
valMusWait:
	.word		$0000
valMusBack:
	.word		$0000
valMusTries:
	.byte		$00
valMusLastR:
	.byte		$00

;Bumped on every fresh attempt and mixed into the transaction
;identifier, so a restart is visibly a new client rather than a
;retry of the exchange a server has just refused.
valMusSeq:
	.byte		$00

;Option scanning
valMusWant:
	.byte		$00
valMusLen:
	.byte		$00
valMusRem:
	.word		$0000
valMusTmp:
	.byte		$00


;-----------------------------------------------------------
mustafaStart:
;-----------------------------------------------------------
;	Begin, or begin again.

;	A fresh transaction identifier.  The top of the MAC makes it
;	unique to this machine, and the sequence number makes it
;	unique to this attempt - so a server can tell a restart from
;	a retry of the exchange it has just refused.
;
;	The sequence has to be mixed in as the bytes are copied.  It
;	used to be added afterwards, where the next copy simply
;	overwrote it and every attempt went out under the same
;	identifier.
		INC	valMusSeq

		LDX	#$03
@loop0:
		LDA	valNigMAC + 2, X
		EOR	valMusSeq
		STA	valMusXID, X
		DEX
		BPL	@loop0

		LDA	#VAL_MUS_DISC
		STA	valMusState

		LDA	#VAL_MUS_TRIES
		STA	valMusTries

		LDA	#<VAL_MUS_BACK0
		STA	valMusBack
		LDA	#>VAL_MUS_BACK0
		STA	valMusBack + 1

		LDA	$D012
		STA	valMusLastR

		JSR	_mustafaArm

		JMP	_mustafaSendD


;-----------------------------------------------------------
_mustafaArm:
;-----------------------------------------------------------
;	Reload the countdown from the current backoff.

		LDA	valMusBack
		STA	valMusWait
		LDA	valMusBack + 1
		STA	valMusWait + 1

		RTS


;-----------------------------------------------------------
mustafaPoll:
;-----------------------------------------------------------
;	Called from the main loop as often as it likes.

		LDA	valMusState
		BEQ	@done0

		CMP	#VAL_MUS_BOUND
		BCS	@done0

		JSR	_mustafaTick

		LDA	valMusWait
		ORA	valMusWait + 1
		BNE	@done0

;	Nothing came back in time
		DEC	valMusTries
		BEQ	@fail0

;	Back off, to a ceiling.  A server that is merely slow gets
;	more time; one that is absent stops being shouted at.
		ASL	valMusBack
		ROL	valMusBack + 1

		LDA	valMusBack + 1
		CMP	#>VAL_MUS_BACKMX
		BCC	@arm0

		LDA	#<VAL_MUS_BACKMX
		STA	valMusBack
		LDA	#>VAL_MUS_BACKMX
		STA	valMusBack + 1

@arm0:
		JSR	_mustafaArm

		LDA	valMusState
		CMP	#VAL_MUS_DISC
		BNE	@again0

		JMP	_mustafaSendD

@again0:
		JMP	_mustafaSendR

@fail0:
;	Give up and leave the compiled address standing.  Saying so
;	matters more than it looks: an address that came from a
;	server and one that came from the source read identically on
;	screen, and they fail in completely different ways.
		LDA	#VAL_MUS_FAIL
		STA	valMusState

@done0:
		RTS


;-----------------------------------------------------------
_mustafaTick:
;-----------------------------------------------------------
;	One tick per wrap of the raster low byte.
;
;	No frame rate is assumed and no timer is borrowed - the
;	player's CIA is not Delia's to take, and this has to run
;	while the synth is doing everything else.

		LDA	$D012
		CMP	valMusLastR
		STA	valMusLastR

;	New value is not lower, so no wrap
		BCS	@done0

		LDA	valMusWait
		ORA	valMusWait + 1
		BEQ	@done0

		LDA	valMusWait
		BNE	@dec0

		DEC	valMusWait + 1

@dec0:
		DEC	valMusWait

@done0:
		RTS


;-----------------------------------------------------------
_mustafaFixed:
;-----------------------------------------------------------
;	The BOOTP fixed part, common to everything we send.

;	Zero the whole first page.  That covers the 236 byte fixed
;	section and the cookie, and costs less than being careful
;	about which fields matter.
		LDA	#$00
		LDX	#$00
@loop0:
		STA	ADDR_NIG_TXUPAY, X
		INX
		BNE	@loop0

		LDA	#MUS_OP_REQUEST
		STA	ADDR_NIG_TXUPAY + MUS_OP
		LDA	#$01
		STA	ADDR_NIG_TXUPAY + MUS_HTYPE
		LDA	#$06
		STA	ADDR_NIG_TXUPAY + MUS_HLEN

		LDX	#$03
@loop1:
		LDA	valMusXID, X
		STA	ADDR_NIG_TXUPAY + MUS_XID, X
		DEX
		BPL	@loop1

;	Ask for the reply to be BROADCAST.  We have no address yet,
;	so a unicast reply addressed to the one being offered would
;	be dropped by our own filter before it ever got here.
		LDA	#$80
		STA	ADDR_NIG_TXUPAY + MUS_FLAGS
		LDA	#$00
		STA	ADDR_NIG_TXUPAY + MUS_FLAGS + 1

		LDX	#$05
@loop2:
		LDA	valNigMAC, X
		STA	ADDR_NIG_TXUPAY + MUS_CHADDR, X
		DEX
		BPL	@loop2

		LDA	#$63
		STA	ADDR_NIG_TXUPAY + MUS_MAGIC
		LDA	#$82
		STA	ADDR_NIG_TXUPAY + MUS_MAGIC + 1
		LDA	#$53
		STA	ADDR_NIG_TXUPAY + MUS_MAGIC + 2
		LDA	#$63
		STA	ADDR_NIG_TXUPAY + MUS_MAGIC + 3

		RTS


;-----------------------------------------------------------
_mustafaPRL:
;-----------------------------------------------------------
;	The parameter request list, written at .X bytes into the
;	option area.  Mask and router are what Delia actually needs;
;	the DNS server is asked for because it costs one byte and
;	saves a second exchange if a name ever has to be looked up.

		LDA	#MUS_OPT_PRL
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#$03
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#MUS_OPT_MASK
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#MUS_OPT_ROUTER
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#MUS_OPT_DNS
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

		LDA	#MUS_OPT_END
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

;	Payload is the fixed part plus however many option bytes
		TXA
		CLC
		ADC	#<MUS_OPTS
		STA	valNigUTXL
		LDA	#>MUS_OPTS
		ADC	#$00
		STA	valNigUTXL + 1

		RTS


;-----------------------------------------------------------
_mustafaSendD:
;-----------------------------------------------------------
;	DISCOVER - is there anybody there.

		JSR	_mustafaFixed

		LDX	#$00

		LDA	#MUS_OPT_MSGTYPE
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#$01
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#MUS_DISCOVER
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

		JSR	_mustafaPRL

		JMP	_mustafaSend


;-----------------------------------------------------------
_mustafaSendR:
;-----------------------------------------------------------
;	REQUEST - that one, from that server.
;
;	Still broadcast, and still from 0.0.0.0.  The address in the
;	offer is not ours until it has been acknowledged, and other
;	servers that also offered need to see this to withdraw
;	theirs.

		JSR	_mustafaFixed

		LDX	#$00

		LDA	#MUS_OPT_MSGTYPE
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#$01
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#MUS_REQUEST
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

		LDA	#MUS_OPT_REQIP
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#$04
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

		LDY	#$00
@loop0:
		LDA	valMusOffer, Y
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		INY
		CPY	#$04
		BNE	@loop0

		LDA	#MUS_OPT_SRVID
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		LDA	#$04
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX

		LDY	#$00
@loop1:
		LDA	valMusSrvID, Y
		STA	ADDR_NIG_TXUPAY + MUS_OPTS, X
		INX
		INY
		CPY	#$04
		BNE	@loop1

		JSR	_mustafaPRL

		JMP	_mustafaSend


;-----------------------------------------------------------
_mustafaSend:
;-----------------------------------------------------------
;	Broadcast, from nowhere, to the server port.

		LDA	#$FF
		LDX	#$05
@loop0:
		STA	valNigTDMAC, X
		DEX
		BPL	@loop0

		LDX	#$03
@loop1:
		STA	valNigTDIP, X
		DEX
		BPL	@loop1

		LDA	#$00
		LDX	#$03
@loop2:
		STA	valNigTSIP, X
		DEX
		BPL	@loop2

		LDA	#$00
		STA	valNigTSP
		STA	valNigTDP
		LDA	#VAL_MUS_PORTC
		STA	valNigTSP + 1
		LDA	#VAL_MUS_PORTS
		STA	valNigTDP + 1

		JMP	nigelUDPSend


;-----------------------------------------------------------
mustafaUDP:
;-----------------------------------------------------------
;	A datagram arrived on the client port.

		LDA	valMusState
		BEQ	@no0

		CMP	#VAL_MUS_BOUND
		BCS	@no0

;	Long enough to hold the fixed part and a cookie
		LDA	valNigUPayL + 1
		BNE	@op0

		LDA	valNigUPayL
		CMP	#<(MUS_OPTS)
		BCC	@no0

@op0:
		LDA	ADDR_NIG_RXUPAY + MUS_OP
		CMP	#MUS_OP_REPLY
		BNE	@no0

;	Ours?  Without this every client on the segment answers
;	every other client's offer.
		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXUPAY + MUS_XID, X
		CMP	valMusXID, X
		BNE	@no0
		DEX
		BPL	@loop0

		LDA	ADDR_NIG_RXUPAY + MUS_MAGIC
		CMP	#$63
		BNE	@no0
		LDA	ADDR_NIG_RXUPAY + MUS_MAGIC + 1
		CMP	#$82
		BNE	@no0
		LDA	ADDR_NIG_RXUPAY + MUS_MAGIC + 2
		CMP	#$53
		BNE	@no0
		LDA	ADDR_NIG_RXUPAY + MUS_MAGIC + 3
		CMP	#$63
		BNE	@no0

		LDA	#MUS_OPT_MSGTYPE
		JSR	_mustafaFind
		BCS	@no0

		LDY	#$02
		LDA	(ptrMusOpt), Y

		CMP	#MUS_OFFER
		BEQ	@offer0

		CMP	#MUS_ACK
		BEQ	@ack0

		CMP	#MUS_NAK
		BEQ	@nak0

@no0:
		RTS

@offer0:
;	Only while we are actually waiting for one
		LDA	valMusState
		CMP	#VAL_MUS_DISC
		BNE	@no0

		LDX	#$03
@loop1:
		LDA	ADDR_NIG_RXUPAY + MUS_YIADDR, X
		STA	valMusOffer, X
		DEX
		BPL	@loop1

		LDA	#MUS_OPT_SRVID
		JSR	_mustafaFind
		BCS	@no0

		LDY	#$02
		LDX	#$00
@loop2:
		LDA	(ptrMusOpt), Y
		STA	valMusSrvID, X
		INY
		INX
		CPX	#$04
		BNE	@loop2

		LDA	#VAL_MUS_REQ
		STA	valMusState

;	A fresh set of retries for the second half of the exchange
		LDA	#VAL_MUS_TRIES
		STA	valMusTries
		LDA	#<VAL_MUS_BACK0
		STA	valMusBack
		LDA	#>VAL_MUS_BACK0
		STA	valMusBack + 1

		JSR	_mustafaArm

		JMP	_mustafaSendR

@nak0:
;	Refused.  Start over with a new transaction rather than
;	arguing about the one it just rejected.
		JMP	mustafaStart

@ack0:
		LDA	valMusState
		CMP	#VAL_MUS_REQ
		BNE	@no0

		LDX	#$03
@loop3:
		LDA	ADDR_NIG_RXUPAY + MUS_YIADDR, X
		STA	valNigIP, X
		DEX
		BPL	@loop3

;	Mask and router if they were sent.  Neither is fatal to
;	Delia - a responder never routes and never needs to decide
;	whether an address is local - so a server that omits them
;	still leaves a working synth.
		LDA	#MUS_OPT_MASK
		JSR	_mustafaFind
		BCS	@gate0

		LDY	#$02
		LDX	#$00
@loop4:
		LDA	(ptrMusOpt), Y
		STA	valNigMask, X
		INY
		INX
		CPX	#$04
		BNE	@loop4

@gate0:
		LDA	#MUS_OPT_ROUTER
		JSR	_mustafaFind
		BCS	@done0

		LDY	#$02
		LDX	#$00
@loop5:
		LDA	(ptrMusOpt), Y
		STA	valNigGate, X
		INY
		INX
		CPX	#$04
		BNE	@loop5

@done0:
		LDA	#VAL_MUS_BOUND
		STA	valMusState

		RTS


;-----------------------------------------------------------
_mustafaFind:
;-----------------------------------------------------------
;	.A	IN	Option code wanted
;	.C	OUT	Set if it is not there
;
;	On success ptrMusOpt points at the option's CODE byte, so
;	the length is at offset 1 and the data starts at offset 2.

		STA	valMusWant

		LDA	#<(ADDR_NIG_RXUPAY + MUS_OPTS)
		STA	ptrMusOpt
		LDA	#>(ADDR_NIG_RXUPAY + MUS_OPTS)
		STA	ptrMusOpt + 1

;	How much of the payload is option space
		SEC
		LDA	valNigUPayL
		SBC	#<MUS_OPTS
		STA	valMusRem
		LDA	valNigUPayL + 1
		SBC	#>MUS_OPTS
		STA	valMusRem + 1

		BCC	@none0

@loop0:
		LDA	valMusRem
		ORA	valMusRem + 1
		BEQ	@none0

		LDY	#$00
		LDA	(ptrMusOpt), Y

		CMP	#MUS_OPT_END
		BEQ	@none0

		CMP	#MUS_OPT_PAD
		BNE	@sized0

;	Padding is a lone byte with no length after it
		LDA	#$01
		JSR	_mustafaAdv
		JMP	@loop0

@sized0:
;	Need the length byte as well as the code
		LDA	valMusRem + 1
		BNE	@have0

		LDA	valMusRem
		CMP	#$02
		BCC	@none0

@have0:
		LDY	#$01
		LDA	(ptrMusOpt), Y
		STA	valMusLen

		LDY	#$00
		LDA	(ptrMusOpt), Y
		CMP	valMusWant
		BEQ	@found0

		CLC
		LDA	valMusLen
		ADC	#$02
		JSR	_mustafaAdv

		JMP	@loop0

@found0:
		CLC
		RTS

@none0:
		SEC
		RTS


;-----------------------------------------------------------
_mustafaAdv:
;-----------------------------------------------------------
;	.A	IN	Bytes to step over
;
;	Walks the option pointer forward and the remaining count
;	down together, so a malformed packet runs out of space
;	rather than running off the end of the buffer.

		PHA

		CLC
		ADC	ptrMusOpt
		STA	ptrMusOpt
		LDA	ptrMusOpt + 1
		ADC	#$00
		STA	ptrMusOpt + 1

		PLA

		STA	valMusTmp

		SEC
		LDA	valMusRem
		SBC	valMusTmp
		STA	valMusRem
		LDA	valMusRem + 1
		SBC	#$00
		STA	valMusRem + 1

;	Underflow means the option ran past the end of the payload.
;	Zero the remainder so the scan stops on the next pass.
		BCS	@done0

		LDA	#$00
		STA	valMusRem
		STA	valMusRem + 1

@done0:
		RTS
