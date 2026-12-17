;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;Foxxy
;===========================================================
;
;The AppleMIDI session.  Invitation, teardown, and the clock
;sync that keeps it alive.
;
;Two consecutive ports: 5004 carries session management, 5005
;carries RTP-MIDI and the clock.  Every session command is the
;signature $FFFF followed by two ASCII letters.
;
;Delia is a RESPONDER ONLY and never invites.  That is not a
;limitation - rtpMIDI on Windows and Audio MIDI Setup on macOS
;both work by adding a host and pressing Connect, so the peer
;always initiates.  It halves the protocol and removes clock
;sync initiation completely.
;
;THE CLOCK REPLY IS THE WHOLE GAME.  A session that handshakes
;and then drops after a few seconds is almost always an
;unanswered CK: the peer re-syncs every few seconds and times
;the session out when nothing comes back.  Everything else here
;is arranging to be able to answer it.
;
;===========================================================


;5004 and 5005.  The control port is even by convention and the
;data port is always the one above it.
VAL_FOX_CTRLP		=	5004
VAL_FOX_DATAP		=	5005

;Common header
FOX_SIG				=	0
FOX_CMD				=	2

;Invitation, acceptance, rejection and goodbye all share this
FOX_VER				=	4
FOX_TOKEN			=	8
FOX_SSRC			=	12
FOX_NAME			=	16

;Clock sync
FOX_CKSSRC			=	4
FOX_CKCNT			=	8
FOX_CKPAD			=	9
FOX_CKTS1			=	12
FOX_CKTS2			=	20
FOX_CKTS3			=	28
FOX_CKLEN			=	36

;Receiver feedback
FOX_RSSSRC			=	4
FOX_RSSEQ			=	8
FOX_RSLEN			=	12

;An RTP-MIDI data packet of our own.  Twelve bytes of RTP
;header, then a command section header - two bytes of it,
;because the long form is used whatever the length and that
;is one byte cheaper than having to think about which form
;applies.
FOX_RTPTIME			=	4
FOX_RTPSSRC			=	8
FOX_RTPCMD			=	12
FOX_RTPLIST			=	14

;Where we are.  The control port and the data port are invited
;separately and the session is only up once both have been.
VAL_FOX_IDLE		=	$00
VAL_FOX_CTRL		=	$01
VAL_FOX_UP			=	$02


;Walks the MIDI command list
ptrFoxMid			=	$AA


valFoxState:
	.byte		VAL_FOX_IDLE

;Ours, and theirs.  The synchronisation source is what every
;message is tagged with; it has to be stable for the life of
;the session and not zero.
valFoxSSRC:
	.byte		$00, $00, $00, $00
valFoxPeerS:
	.byte		$00, $00, $00, $00

;The ports the peer spoke from.  They are ephemeral and need not
;bear any relation to 5004 and 5005, so replies go back to
;wherever each half actually came from.
valFoxPeerCP:
	.byte		$00, $00
valFoxPeerDP:
	.byte		$00, $00

;Highest RTP sequence seen, for receiver feedback
valFoxSeq:
	.byte		$00, $00

cntFoxIN:
	.word		$0000
cntFoxCK:
	.word		$0000
cntFoxMIDI:
	.word		$0000

valFoxTmp:
	.byte		$00

;The MIDI list being walked, and how much of it is left
valFoxRem:
	.word		$0000

;Running status.  It carries from one command to the next
;WITHIN a list, and a data byte where a status byte was expected
;means the previous status still applies.
valFoxRun:
	.byte		$00

valFoxHdr:
	.byte		$00

;A still copy of the tick, taken with interrupts off
valFoxT32:
	.dword		$00000000

;Our own outgoing RTP sequence number, and how many MIDI bytes
;are waiting at ADDR_NIG_TXUPAY + FOX_RTPLIST
valFoxTSeq:
	.word		$0000
valFoxTXLen:
	.word		$0000


;The session name, sent when an invitation is accepted.
;
;It must match the name Frau answers to, or a browser lists one
;thing and the participant it connects to calls itself another.
;The four digits are patched in by frauInit, from the MAC, at
;the same moment as every other copy of them.
strFoxName:
	.byte		"DELIA-"
datFoxHex:
	.byte		"0000"
	.byte		$00
VAL_FOX_NAMEL		=	11


;-----------------------------------------------------------
foxxyInit:
;-----------------------------------------------------------
;	A synchronisation source of our own.
;
;	It only has to be stable and not zero.  Deriving it from the
;	MAC gives both for free, and makes it the same across a
;	restart - which is what a peer reconnecting wants to see.

		LDX	#$03
@loop0:
		LDA	valNigMAC + 2, X
		STA	valFoxSSRC, X
		DEX
		BPL	@loop0

;	Not zero, whatever the MAC happens to be
		LDA	valFoxSSRC + 3
		ORA	#$40
		STA	valFoxSSRC + 3

		LDA	#VAL_FOX_IDLE
		STA	valFoxState

		RTS


;-----------------------------------------------------------
foxxyReset:
;-----------------------------------------------------------
;	Back to listening, and nothing left sounding.
;
;	The silence matters.  A session that ends mid chord with the
;	gates still open leaves the synth droning with nothing on
;	the other end to turn it off.
;
;	Interrupts off across it.  This runs on the main loop and
;	benitoPulse is stepping the same twelve voices from the
;	tick; catching it half way would leave exactly the stuck
;	voice this is here to avoid.

		SEI

		LDA	#VAL_FOX_IDLE
		STA	valFoxState

		JSR	benitoStop

		CLI

		RTS


;-----------------------------------------------------------
_foxxySig:
;-----------------------------------------------------------
;	.C	OUT	Clear if this is a session command
;
;	Everything Foxxy answers begins $FF $FF.  An RTP-MIDI data
;	packet begins $80 something, so the two are told apart by
;	the first byte alone.

		LDA	valNigUPayL + 1
		BNE	@long0

		LDA	valNigUPayL
		CMP	#$04
		BCC	@no0

@long0:
		LDA	ADDR_NIG_RXUPAY + FOX_SIG
		CMP	#$FF
		LBNE	@no0

		LDA	ADDR_NIG_RXUPAY + FOX_SIG + 1
		CMP	#$FF
		LBNE	@no0

		CLC
		RTS

@no0:
		SEC
		RTS


;-----------------------------------------------------------
foxxyCtrl:
;-----------------------------------------------------------
;	A datagram on the control port.

		JSR	_foxxySig
		LBCS	@no0

		LDA	ADDR_NIG_RXUPAY + FOX_CMD
		CMP	#'I'
		BNE	@tstby0

		LDA	ADDR_NIG_RXUPAY + FOX_CMD + 1
		CMP	#'N'
		LBNE	@no0

;	Invitation on the control half.  Remember who, accept, and
;	wait for the data half to be invited too.
		JSR	_foxxyPeer

		LDA	valNigUSrcP
		STA	valFoxPeerCP
		LDA	valNigUSrcP + 1
		STA	valFoxPeerCP + 1

		LDA	#VAL_FOX_CTRL
		STA	valFoxState

		__NIG_INC16	cntFoxIN

		JMP	_foxxyOK

@tstby0:
		CMP	#'B'
		LBNE	@no0

		LDA	ADDR_NIG_RXUPAY + FOX_CMD + 1
		CMP	#'Y'
		LBNE	@no0

		JSR	_foxxyBY

		JMP	foxxyReset

@no0:
		RTS


;-----------------------------------------------------------
foxxyData:
;-----------------------------------------------------------
;	A datagram on the data port - session commands and clock
;	sync share it with the MIDI itself.

		JSR	_foxxySig
		BCS	@midi0

		LDA	ADDR_NIG_RXUPAY + FOX_CMD

		CMP	#'I'
		BEQ	@tstin0

		CMP	#'C'
		BEQ	@tstck0

		CMP	#'B'
		BEQ	@tstby0

		RTS

@tstin0:
		LDA	ADDR_NIG_RXUPAY + FOX_CMD + 1
		CMP	#'N'
		LBNE	@no0

;	The data half of the invitation.  Only entertain it if the
;	control half has already been accepted, or a stray packet
;	could bring up half a session.
		LDA	valFoxState
		CMP	#VAL_FOX_CTRL
		BCC	@no0

		JSR	_foxxyPeer

		LDA	valNigUSrcP
		STA	valFoxPeerDP
		LDA	valNigUSrcP + 1
		STA	valFoxPeerDP + 1

		LDA	#VAL_FOX_UP
		STA	valFoxState

		__NIG_INC16	cntFoxIN

		JMP	_foxxyOK

@tstck0:
		LDA	ADDR_NIG_RXUPAY + FOX_CMD + 1
		CMP	#'K'
		LBNE	@no0

;	A clock sync for a session we do not have.
;
;	This is what a restart looks like from the far end.  Delia
;	comes back up with no session but the SAME SSRC - foxxyInit
;	takes it from the MAC on purpose - so the peer's periodic
;	sync is addressed to a source that still exists and still
;	answers.  A peer whose sync is being answered has no reason
;	to ever drop the participant, so it sits there stale until
;	somebody clears it by hand.
;
;	So do not answer it.  Silence alone is enough: an unanswered
;	sync ends the session at the far end within about half a
;	minute, which is the same mechanism described at _foxxyCK.
;	The BY is what makes it immediate for a peer that honours
;	one, and costs a single packet if it does not.
;
;	The token that goes back is whatever sits at FOX_TOKEN in a
;	CK packet, which is zero.  The real token went away with the
;	session it belonged to; zero is the honest answer, and a peer
;	that insists on matching it still has the timeout.
		LDA	valFoxState
		CMP	#VAL_FOX_UP
		BEQ	@ck0

		JSR	_foxxyBY

		JMP	foxxyReset

@ck0:
		JMP	_foxxyCK

@tstby0:
		LDA	ADDR_NIG_RXUPAY + FOX_CMD + 1
		CMP	#'Y'
		LBNE	@no0

		JSR	_foxxyBY

		JMP	foxxyReset

@midi0:
;	Not a session command, so it is RTP-MIDI.
;
;	Only from a session that is actually up.  A peer that has not
;	noticed the restart may still be sending notes, and playing
;	them would make a stale session sound like a working one -
;	which is the most confusing way this could fail.
		LDA	valFoxState
		CMP	#VAL_FOX_UP
		BNE	@no0

		JMP	_foxxyMIDI

@no0:
		RTS


;-----------------------------------------------------------
_foxxyMIDI:
;-----------------------------------------------------------
;	An RTP-MIDI packet: a twelve byte RTP header, a command
;	section header, then the MIDI itself.
;
;	DELTA TIMES ARE PARSED AND THROWN AWAY.  Everything plays on
;	arrival.  That is not laziness - Delia is a live instrument
;	on a local network, where the delta times describe when the
;	sender meant each byte to happen relative to the packet's
;	own timestamp, and honouring them would mean buffering
;	deliberately and playing LATE.  Two milliseconds of round
;	trip is already below what a player can feel.
;
;	They still have to be parsed, though.  They are woven
;	between the commands and skipping them wrongly desynchronises
;	the whole list.

		LDA	valNigUPayL + 1
		BNE	@hdr0

		LDA	valNigUPayL
		CMP	#13
		LBCC	@no0

@hdr0:
;	Version two, no padding, no extension, no contributing
;	sources - which is everything AppleMIDI ever sends.
		LDA	ADDR_NIG_RXUPAY + 0
		CMP	#$80
		LBNE	@no0

;	Payload type 97.  The marker bit rides in the top of the
;	same byte and means nothing to us.
		LDA	ADDR_NIG_RXUPAY + 1
		AND	#$7F
		CMP	#97
		LBNE	@no0

;	The sequence number, for receiver feedback
		LDA	ADDR_NIG_RXUPAY + 2
		STA	valFoxSeq
		LDA	ADDR_NIG_RXUPAY + 3
		STA	valFoxSeq + 1

		__NIG_INC16	cntFoxMIDI

;	The command section header.  B says the length is twelve bits
;	rather than four, J says a recovery journal follows the list,
;	Z says the first command carries a delta time, and P says the
;	running status was inherited from an earlier packet.
		LDA	ADDR_NIG_RXUPAY + 12
		STA	valFoxHdr

		AND	#$0F
		STA	valFoxRem + 1
		LDA	#$00
		STA	valFoxRem

		LDA	#<(ADDR_NIG_RXUPAY + 13)
		STA	ptrFoxMid
		LDA	#>(ADDR_NIG_RXUPAY + 13)
		STA	ptrFoxMid + 1

		LDA	valFoxHdr
		AND	#$80
		BNE	@long0

;	Short form - the length was the low four bits all along
		LDA	valFoxRem + 1
		STA	valFoxRem
		LDA	#$00
		STA	valFoxRem + 1

		JMP	@start0

@long0:
;	Long form - those four bits were the high half, and the byte
;	after them is the low
		LDA	ADDR_NIG_RXUPAY + 13
		STA	valFoxRem

		INW	ptrFoxMid

@start0:
;	Running status does not survive a packet boundary here.  The
;	phantom bit says the sender is relying on it having done so,
;	and rather than guess at a status we never saw, the list is
;	walked until a real one turns up.
		LDA	#$00
		STA	valFoxRun

;	The journal, if there is one, sits AFTER the list - so
;	walking exactly the list length steps over it for free.

		LDA	valFoxHdr
		AND	#$20
		LBEQ	@loop0

		JSR	_foxxyDelta

@loop0:
		JSR	_foxxyPeek
		LBCS	@no0

		LBMI	@status0

;	A data byte where a status could have been: running status
		LDA	valFoxRun
		LBEQ	@no0

		JMP	@args0

@status0:
		CMP	#$F0
		LBCS	@sys0

		JSR	_foxxyGet
		STA	valFoxRun

@args0:
;	Program change and channel pressure carry one data byte;
;	everything else in the channel range carries two.  Getting
;	this wrong does not merely lose a message, it slides the
;	whole rest of the list along by a byte.
		LDA	valFoxRun
		AND	#$F0
		CMP	#$C0
		LBEQ	@one0
		CMP	#$D0
		LBEQ	@one0

		JSR	_foxxyGet
		LBCS	@no0
		STA	valDelPutD1

		JSR	_foxxyGet
		LBCS	@no0
		STA	valDelPutD2

		JMP	@queue0

@one0:
		JSR	_foxxyGet
		LBCS	@no0
		STA	valDelPutD1

		LDA	#$00
		STA	valDelPutD2

@queue0:
		LDA	valFoxRun
		STA	valDelPutS

		JSR	deliaMIDIPut

@next0:
;	Every command after the first is preceded by a delta time
		LDA	valFoxRem
		ORA	valFoxRem + 1
		LBEQ	@no0

		JSR	_foxxyDelta

		JMP	@loop0

@sys0:
;	System messages.  None of them reach Benito, but all of them
;	have to be stepped over by exactly the right amount.
		CMP	#$F8
		LBCS	@rt0

;	System common clears running status
		JSR	_foxxyGet

		CMP	#$F0
		LBEQ	@sysex0

		CMP	#$F7
		LBEQ	@syscont0

		CMP	#$F2
		LBEQ	@two0

		CMP	#$F1
		LBEQ	@skip1

		CMP	#$F3
		LBEQ	@skip1

		LDA	#$00
		STA	valFoxRun
		JMP	@next0

@skip1:
		JSR	_foxxyGet
		LDA	#$00
		STA	valFoxRun
		JMP	@next0

@two0:
		JSR	_foxxyGet
		JSR	_foxxyGet
		LDA	#$00
		STA	valFoxRun
		JMP	@next0

@sysex0:
;	System exclusive.  Delia's device - channel map, drum map
;	and patch bank - arrives this way, so the bytes are fed to
;	Scott rather than thrown away.
		LDA	#$00
		STA	valFoxRun

		JSR	scottSysExOpen

		JMP	@sxloop0

@syscont0:
;	An $F7 where a status byte was expected.
;
;	RTP-MIDI splits a long message across packets, and the way
;	it says so is the terminator: $F7 ends the message, $F0 says
;	this SEGMENT ends and more is coming, $F4 cancels it.  A
;	continuation segment then STARTS with $F7, which is what
;	this is.
;
;	This used to match none of the compares above, fall through,
;	and have the rest of the packet walked as though it were a
;	MIDI list - playing whatever the patch data happened to
;	spell.  Nothing had ever sent us system exclusive, so it
;	never bit; the first bank upload would have been the first
;	time anybody heard it.
		LDA	#$00
		STA	valFoxRun

		JSR	scottSysExCont

@sxloop0:
		JSR	_foxxyGet
		LBCS	@no0

		CMP	#$80
		BCS	@sxstat0

		JSR	scottSysExByte

		JMP	@sxloop0

@sxstat0:
;	Real time messages may appear ANYWHERE, inside a system
;	exclusive included, and do not interrupt it.
		CMP	#$F8
		BCS	@sxloop0

		JSR	scottSysExEnd

		JMP	@next0

@rt0:
;	Real time messages are a single byte and may appear ANYWHERE,
;	even between the data bytes of another message.  They do not
;	disturb running status.
;
;	The timing clock is the one that matters: it is where Delia
;	gets its tempo, and so the rate the wave and pulse tables
;	step at.  Everything else here is still stepped over and
;	dropped.
		JSR	_foxxyGet

		JSR	deliaMIDIClock

		JMP	@next0

@no0:
		RTS


;-----------------------------------------------------------
_foxxyDelta:
;-----------------------------------------------------------
;	Step over one variable length quantity - seven bits a byte,
;	the top bit saying another follows.

@loop0:
		JSR	_foxxyGet
		BCS	@done0

		BMI	@loop0

@done0:
		RTS


;-----------------------------------------------------------
_foxxyGet:
;-----------------------------------------------------------
;	.A	OUT	The next byte of the list
;	.C	OUT	Set if there was none

		LDA	valFoxRem
		ORA	valFoxRem + 1
		BEQ	@empty0

		LDY	#$00
		LDA	(ptrFoxMid), Y
		PHA

		INW	ptrFoxMid

		LDA	valFoxRem
		BNE	@dec0

		DEC	valFoxRem + 1

@dec0:
		DEC	valFoxRem

		PLA

		CLC
		RTS

@empty0:
		SEC
		RTS


;-----------------------------------------------------------
_foxxyPeek:
;-----------------------------------------------------------
;	The same, without consuming it.

		LDA	valFoxRem
		ORA	valFoxRem + 1
		BEQ	@empty0

		LDY	#$00
		LDA	(ptrFoxMid), Y

		CLC
		RTS

@empty0:
		SEC
		RTS


;-----------------------------------------------------------
_foxxyPeer:
;-----------------------------------------------------------
;	Latch the far end from the invitation in hand.

		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXUPAY + FOX_SSRC, X
		STA	valFoxPeerS, X
		DEX
		BPL	@loop0

		RTS


;-----------------------------------------------------------
_foxxyOK:
;-----------------------------------------------------------
;	Accept the invitation in hand.
;
;	The initiator's token is echoed back untouched - it is how
;	the peer matches our answer to the invitation it sent, and
;	it is opaque to us.

		LDA	#$FF
		STA	ADDR_NIG_TXUPAY + FOX_SIG
		STA	ADDR_NIG_TXUPAY + FOX_SIG + 1

		LDA	#'O'
		STA	ADDR_NIG_TXUPAY + FOX_CMD
		LDA	#'K'
		STA	ADDR_NIG_TXUPAY + FOX_CMD + 1

		JSR	_foxxyVerTok

		LDX	#$00
@loop0:
		LDA	strFoxName, X
		STA	ADDR_NIG_TXUPAY + FOX_NAME, X
		INX
		CPX	#VAL_FOX_NAMEL
		BNE	@loop0

		LDA	#<(FOX_NAME + VAL_FOX_NAMEL)
		STA	valNigUTXL
		LDA	#>(FOX_NAME + VAL_FOX_NAMEL)
		STA	valNigUTXL + 1

		JMP	_foxxySend


;-----------------------------------------------------------
_foxxyBY:
;-----------------------------------------------------------
;	Acknowledge the end of the session.

		LDA	#$FF
		STA	ADDR_NIG_TXUPAY + FOX_SIG
		STA	ADDR_NIG_TXUPAY + FOX_SIG + 1

		LDA	#'B'
		STA	ADDR_NIG_TXUPAY + FOX_CMD
		LDA	#'Y'
		STA	ADDR_NIG_TXUPAY + FOX_CMD + 1

		JSR	_foxxyVerTok

		LDA	#<FOX_NAME
		STA	valNigUTXL
		LDA	#>FOX_NAME
		STA	valNigUTXL + 1

		JMP	_foxxySend


;-----------------------------------------------------------
_foxxyVerTok:
;-----------------------------------------------------------
;	Protocol version two, the peer's token echoed, our source.

		LDA	#$00
		STA	ADDR_NIG_TXUPAY + FOX_VER
		STA	ADDR_NIG_TXUPAY + FOX_VER + 1
		STA	ADDR_NIG_TXUPAY + FOX_VER + 2
		LDA	#$02
		STA	ADDR_NIG_TXUPAY + FOX_VER + 3

		LDX	#$03
@loop0:
		LDA	ADDR_NIG_RXUPAY + FOX_TOKEN, X
		STA	ADDR_NIG_TXUPAY + FOX_TOKEN, X
		LDA	valFoxSSRC, X
		STA	ADDR_NIG_TXUPAY + FOX_SSRC, X
		DEX
		BPL	@loop0

		RTS


;-----------------------------------------------------------
_foxxyCK:
;-----------------------------------------------------------
;	Answer a clock sync.
;
;	The peer sends count zero carrying its own timestamp; we
;	send count one back with that timestamp untouched and ours
;	written into the second slot.  It then sends count two, from
;	which it works out the offset and the round trip.  Nothing
;	is required of us for count two, so it is ignored.
;
;	If this stops being answered the session dies within about
;	half a minute, for reasons that look nothing like a clock.

		LDA	valNigUPayL + 1
		BNE	@len0

		LDA	valNigUPayL
		CMP	#FOX_CKLEN
		BCC	@no0

@len0:
		LDA	ADDR_NIG_RXUPAY + FOX_CKCNT
		LBNE	@no0

		LDA	#$FF
		STA	ADDR_NIG_TXUPAY + FOX_SIG
		STA	ADDR_NIG_TXUPAY + FOX_SIG + 1

		LDA	#'C'
		STA	ADDR_NIG_TXUPAY + FOX_CMD
		LDA	#'K'
		STA	ADDR_NIG_TXUPAY + FOX_CMD + 1

		LDX	#$03
@loop0:
		LDA	valFoxSSRC, X
		STA	ADDR_NIG_TXUPAY + FOX_CKSSRC, X
		DEX
		BPL	@loop0

		LDA	#$01
		STA	ADDR_NIG_TXUPAY + FOX_CKCNT

		LDA	#$00
		STA	ADDR_NIG_TXUPAY + FOX_CKPAD
		STA	ADDR_NIG_TXUPAY + FOX_CKPAD + 1
		STA	ADDR_NIG_TXUPAY + FOX_CKPAD + 2

;	Their timestamp comes back exactly as it went out.  It is
;	their clock, not ours, and altering it would corrupt the
;	round trip they are trying to measure.
		LDX	#$07
@loop1:
		LDA	ADDR_NIG_RXUPAY + FOX_CKTS1, X
		STA	ADDR_NIG_TXUPAY + FOX_CKTS1, X
		LDA	#$00
		STA	ADDR_NIG_TXUPAY + FOX_CKTS3, X
		DEX
		BPL	@loop1

		JSR	_foxxyStamp

		LDA	#<FOX_CKLEN
		STA	valNigUTXL
		LDA	#>FOX_CKLEN
		STA	valNigUTXL + 1

		__NIG_INC16	cntFoxCK

		JMP	_foxxySend

@no0:
		RTS


;-----------------------------------------------------------
_foxxyStamp:
;-----------------------------------------------------------
;	Our clock, into the second timestamp slot.
;
;	AppleMIDI counts in units of a ten thousandth of a second.
;	Delia's tick is a millisecond, measured against the clock
;	Quincy calibrated at boot, so the timestamp is simply the
;	tick count times ten - exact, not approximated.
;
;	The field is sixty four bits big endian and the math unit
;	produces sixty four bits little endian, so it goes in
;	backwards.

;	A still copy first.  The count is four bytes and the tick is
;	incrementing it, so reading it live could catch a carry half
;	made - a timestamp wrong by a large round number, rarely
;	enough to be baffling.
;
;	Only the copy needs the guard.  The multiply does not:
;	deliaIRQ saves the math unit on the way in and restores it on
;	the way out, so the tick is invisible to arithmetic here.
		SEI
		__REN_MOV_MEM32_MEM32	valFoxT32, cntDelTick
		CLI

		__BEN_MATH_MEM32_IMM32	valFoxT32, 10

		LDX	#$07
		LDY	#$00
@loop0:
		LDA	$D778, X
		STA	ADDR_NIG_TXUPAY + FOX_CKTS2, Y
		INY
		DEX
		BPL	@loop0

		RTS


;-----------------------------------------------------------
_foxxySendMIDI:
;-----------------------------------------------------------
;	valFoxTXLen	IN	MIDI bytes already sitting at
;					ADDR_NIG_TXUPAY + FOX_RTPLIST
;
;	Delia has only ever ANSWERED on this port - clock syncs and
;	invitations, which are session commands rather than MIDI.
;	A reply to a bank upload is the first thing it has ever had
;	to say in RTP-MIDI itself.

		LDA	#$80
		STA	ADDR_NIG_TXUPAY

;	Payload type 97.  No marker bit: this is not the start of a
;	stream, it is a reply in a conversation already running.
		LDA	#97
		STA	ADDR_NIG_TXUPAY + 1

		__NIG_INC16	valFoxTSeq

		LDA	valFoxTSeq + 1
		STA	ADDR_NIG_TXUPAY + 2
		LDA	valFoxTSeq
		STA	ADDR_NIG_TXUPAY + 3

		JSR	_foxxyStamp32

		LDX	#$00
@loop0:
		LDA	valFoxSSRC, X
		STA	ADDR_NIG_TXUPAY + FOX_RTPSSRC, X
		INX
		CPX	#$04
		BNE	@loop0

;	Long form length always.  B set, no journal, no delta on the
;	first command, no phantom running status.
		LDA	valFoxTXLen + 1
		AND	#$0F
		ORA	#$80
		STA	ADDR_NIG_TXUPAY + FOX_RTPCMD
		LDA	valFoxTXLen
		STA	ADDR_NIG_TXUPAY + FOX_RTPCMD + 1

		CLC
		LDA	valFoxTXLen
		ADC	#FOX_RTPLIST
		STA	valNigUTXL
		LDA	valFoxTXLen + 1
		ADC	#$00
		STA	valNigUTXL + 1

;	falls into _foxxySend


;-----------------------------------------------------------
_foxxySend:
;-----------------------------------------------------------
;	Back to whoever sent it, from the port they addressed.
;
;	This is what makes a responder simple: the peer's hardware
;	address, address and port are all in the datagram being
;	answered, so nothing has to be looked up or remembered
;	between packets.

		LDX	#$05
@loop0:
		LDA	valNigPeerMAC, X
		STA	valNigTDMAC, X
		DEX
		BPL	@loop0

		LDX	#$03
@loop1:
		LDA	valNigPeerIP, X
		STA	valNigTDIP, X
		LDA	valNigIP, X
		STA	valNigTSIP, X
		DEX
		BPL	@loop1

		LDA	valNigUDstP
		STA	valNigTSP
		LDA	valNigUDstP + 1
		STA	valNigTSP + 1

		LDA	valNigUSrcP
		STA	valNigTDP
		LDA	valNigUSrcP + 1
		STA	valNigTDP + 1

		JMP	nigelUDPSend


;-----------------------------------------------------------
_foxxyStamp32:
;-----------------------------------------------------------
;	The RTP timestamp - the tick count times ten, which is the
;	hundred microsecond units AppleMIDI counts in.  Thirty two
;	bits here, where a clock sync carries sixty four.
;
;	Only the COPY needs interrupts off: deliaIRQ saves the math
;	unit on the way in and restores it on the way out, so the
;	tick is invisible to the multiply.

		SEI
		__REN_MOV_MEM32_MEM32	valFoxT32, cntDelTick
		CLI

		__BEN_MATH_MEM32_IMM32	valFoxT32, 10

		LDA	$D77B
		STA	ADDR_NIG_TXUPAY + FOX_RTPTIME
		LDA	$D77A
		STA	ADDR_NIG_TXUPAY + FOX_RTPTIME + 1
		LDA	$D779
		STA	ADDR_NIG_TXUPAY + FOX_RTPTIME + 2
		LDA	$D778
		STA	ADDR_NIG_TXUPAY + FOX_RTPTIME + 3

		RTS
