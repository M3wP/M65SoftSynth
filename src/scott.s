;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Scott
;===========================================================
;
;The device - channel map, drum map and patch bank - arriving
;over MIDI system exclusive instead of off the SD card, so an
;edit in the designer reaches the synth over the session that
;is already up.
;
;The records are the SAME records felicity.s reads out of an
;.mma: type, index, page, a big endian size, then the bytes.
;benitoAcceptPBPage has never known where they came from - it
;takes a descriptor and a 32 bit pointer - so the whole of
;this module is transport, and none of it is engine.
;
;Nothing below looks at what a record MEANS until the moment
;it is handed over.  That is what leaves room for the OPL:
;a $30 record streams, chunks and checksums exactly like any
;other and is refused only at the point where the synth is
;asked to do something with it.
;
;===========================================================


;Manufacturer $7D is reserved for non-commercial, educational
;and private use, which is precisely this.  No registration,
;and $7E and $7F are the universal IDs so they are out.
VAL_SCO_MFR			=	$7D

;'D', for Delia
VAL_SCO_DEV			=	$44

VAL_SCO_VER			=	$01


SCO_CMD_IDENT		=	$01
SCO_CMD_BEGIN		=	$10
SCO_CMD_OPEN		=	$11
SCO_CMD_DATA		=	$12
SCO_CMD_CLOSE		=	$13
SCO_CMD_END			=	$14
SCO_CMD_EDIT		=	$15
SCO_CMD_ABORT		=	$16

SCO_RPY_IDENT		=	$41
SCO_RPY_ACK			=	$7E
SCO_RPY_NAK			=	$7F


SCO_NAK_SUM			=	$01
SCO_NAK_FRAME		=	$02
SCO_NAK_TYPE		=	$03
SCO_NAK_SIZE		=	$04
SCO_NAK_BUSY		=	$05
SCO_NAK_FULL		=	$06
SCO_NAK_ENGINE		=	$07
SCO_NAK_COUNT		=	$08
SCO_NAK_SHUT		=	$09


;Record types.  They mirror the device class nibble the map
;itself uses, which is how $30 came to be the OPL before a
;single line of OPL code exists.
SCO_TYP_VOICE		=	$10
SCO_TYP_SAMPLE		=	$20
SCO_TYP_OPL			=	$30
SCO_TYP_MAP			=	$40
SCO_TYP_SET			=	$50


;The far end of the patch bank.  Repeated EDIT BEGIN on one
;patch advances the cursor every time and never resets it, so
;without this the twentieth revision of a filter walks into
;whatever lives above.  A DEVICE BEGIN is what reclaims it.
;
;Eight megabytes: the payloads live in attic RAM, $08000000 to
;$087FFFFF.  See VAL_REN_PBNKSTRT.
;
;It was 256K of main memory, and briefly 192K when the rings
;were carved out of it before the payloads had actually left.
;The rings went to bank 1 instead, where they cost this
;nothing, and the payloads came here.
VAL_SCO_PBNKEND		=	$08800000


;Ticks - milliseconds - before an abandoned transaction is
;given up on.  A sender that dies half way through must not
;leave the synth mute for ever.
VAL_SCO_TMOUT		=	5000


;Where the right hand column starts.  The screen is full
;downwards; it is eighty across and the session block beside
;this one ends by column thirty one.
VAL_SCO_COL			=	40
VAL_SCO_VCOL		=	52


;A 32 bit pointer of our own.  $B8 to $C1 is unclaimed - see
;the equates in austin.s and benito.s.
ptrScoDat			=	$B8


;-----------------------------------------------------------
;State
;-----------------------------------------------------------

;The device holds a coherent configuration.  Set at boot,
;because the built-in defaults ARE coherent and Delia has to
;make a noise out of the box.
flgScoRdy:
	.byte		$01

;A transaction is open, which is to say the configuration is
;in pieces and nothing should be played against it.
flgScoTxn:
	.byte		$00

;The disk loader has the patch bank.  See _deliaLoadBank.
flgScoBusy:
	.byte		$00

;The last transaction was abandoned rather than finished.
flgScoTmo:
	.byte		$00

;A record is open and its bytes have somewhere to go.
;
;POSITIVE logic, and deliberately so.  This was once a flag
;saying a record had gone WRONG, which has to be set on every
;failing path - and the one that got missed left valScoBase at
;its initial zero, so the next REC DATA wrote a patch over the
;zero page and the stack and took the machine with it.
;
;Nothing writes unless something has said it may.
flgScoRec:
	.byte		$00

;A message is open.  Kept across a segment boundary, which is
;the whole point of it.
flgScoMsg:
	.byte		$00

;This message is not ours, or cannot be read, and is being
;stepped over to its terminator.
flgScoDead:
	.byte		$00


;The one byte delay.  Nothing in the stream says which byte is
;the checksum - it is simply the last one before the
;terminator - so a byte is held for one call before it is
;acted on, and the held one at the end is the checksum.
flgScoHeld:
	.byte		$00
valScoHold:
	.byte		$00

;Running sum of command through checksum.  Should reach zero
;mod 128.
valScoSum:
	.byte		$00

;Bytes arrived, and bytes taken - which lags by exactly one.
valScoRaw:
	.byte		$00
valScoPos:
	.byte		$00

valScoCmd:
	.byte		$00

;Short fixed payloads are collected here and acted on when the
;message closes.  Six is REC OPEN, the longest of them.
valScoArg:
	.res		6, $00

;The byte being TAKEN, and the byte that has just ARRIVED.
;They are one call apart and must not share a variable.
valScoByte:
	.byte		$00
valScoIn:
	.byte		$00


;The record in progress
valScoType:
	.byte		$00
valScoIdx:
	.byte		$00
valScoPage:
	.byte		$00
valScoSize:
	.word		$0000

;Where it starts in bank RAM
valScoBase:
	.dword		$00000000

;How far into it anything has been written.  A MARK and not a
;count, because a chunk can legitimately arrive twice - a
;retransmission after a NAK - and counting would then make the
;record longer than it is.
valScoHigh:
	.word		$0000


;Where in the record this chunk goes.
;
;A byte OFFSET and not a chunk number.  The number form made
;the addressing free - base + number * 256 is one add into the
;high byte - but it also nailed the chunk to 256 bytes, and 256
;bytes packed comes to a 302 byte message, which is over the
;default output buffer of more than one sending tool.  An
;offset costs one more byte and one 16 bit add per MESSAGE, and
;buys a chunk size that can be anything at all.
valScoOff:
	.word		$0000
;Sixteen bits, because 256 is a legal count and 257 is not,
;and a byte cannot tell the two apart.
valScoCnt:
	.word		$0000
valScoPhase:
	.byte		$00
valScoMSB:
	.byte		$00


;Records accepted since the transaction opened, which is what
;DEVICE END checks its count against.
valScoRecs:
	.word		$0000

;Tick of the last message seen, for the timeout
valScoLast:
	.dword		$00000000


cntScoRec:
	.word		$0000
cntScoData:
	.word		$0000
cntScoNAK:
	.word		$0000
valScoNAK:
	.byte		$00

;The reply being built
valScoRCmd:
	.byte		$00
valScoRLen:
	.byte		$00
valScoRep:
	.res		6, $00


;Scratch
valScoTmp:
	.word		$0000
valScoRem:
	.word		$0000
valScoT32:
	.dword		$00000000

;What the screen was last told, so it is only redrawn when
;something has actually moved.
valScoShow:
	.res		5, $FF


;-----------------------------------------------------------
scottInit:
;-----------------------------------------------------------
		LDA	#$00
		STA	flgScoTxn
		STA	flgScoBusy
		STA	flgScoTmo
		STA	flgScoRec
		STA	flgScoMsg
		STA	flgScoDead
		STA	flgScoHeld
		STA	valScoRecs
		STA	valScoRecs + 1
		STA	cntScoRec
		STA	cntScoRec + 1
		STA	cntScoData
		STA	cntScoData + 1
		STA	cntScoNAK
		STA	cntScoNAK + 1
		STA	valScoNAK

		LDA	#$01
		STA	flgScoRdy

		RTS


;-----------------------------------------------------------
scottSysExOpen:
;-----------------------------------------------------------
;	An $F0 has been seen: a new message starts here.

		LDA	#$01
		STA	flgScoMsg

		LDA	#$00
		STA	flgScoDead
		STA	flgScoHeld
		STA	valScoSum
		STA	valScoRaw
		STA	valScoPos
		STA	valScoCmd

		RTS


;-----------------------------------------------------------
scottSysExCont:
;-----------------------------------------------------------
;	An $F7 has been seen where a status byte was expected,
;	which in RTP-MIDI means this packet carries the CONTINUATION
;	of a message that began in an earlier one.  Every scrap of
;	state stays exactly as it stands.
;
;	If no message is open then the first segment was lost, and
;	the bytes that follow are the middle of something we never
;	saw the start of.  They get stepped over rather than
;	guessed at - which is exactly the case the old parser fell
;	into and played as notes.

		LDA	flgScoMsg
		BNE	@out0

		LDA	#$01
		STA	flgScoDead

@out0:
		RTS


;-----------------------------------------------------------
scottSysExByte:
;-----------------------------------------------------------
;	.A	IN	One data byte of a system exclusive message

		STA	valScoIn

;	The sum runs from the command byte, so the manufacturer,
;	the device and the version are not in it.
		LDX	valScoRaw
		CPX	#$FF
		BEQ	@sat0
		INC	valScoRaw

@sat0:
		CPX	#$03
		BCC	@hold0

		CLC
		LDA	valScoIn
		ADC	valScoSum
		STA	valScoSum

@hold0:
		LDA	flgScoHeld
		BEQ	@first0

		LDA	valScoHold
		JSR	_scottTake

@first0:
		LDA	valScoIn
		STA	valScoHold

		LDA	#$01
		STA	flgScoHeld

		RTS


;-----------------------------------------------------------
scottSysExEnd:
;-----------------------------------------------------------
;	.A	IN	The byte that ended the segment
;
;	$F7 finishes the message.  $F0 finishes this SEGMENT and
;	says more is coming in a later packet, so nothing is reset.
;	$F4 cancels it outright.

		CMP	#$F0
		BEQ	@more0

;	$F7 is the only thing that completes a message.  $F4 cancels
;	it, and any other status byte here is a malformed stream -
;	both are dropped rather than finished, because finishing
;	would hand the record state machine a truncated record.
		CMP	#$F7
		BNE	@drop0

		JSR	_scottFinish

@drop0:
		LDA	#$00
		STA	flgScoMsg
		STA	flgScoHeld
		STA	flgScoDead

@more0:
		RTS


;-----------------------------------------------------------
_scottTake:
;-----------------------------------------------------------
;	.A	IN	One byte, at position valScoPos in the message
;
;	0 to 2 are the manufacturer, the device and the protocol
;	version; 3 is the command; 4 upwards are its payload.

		STA	valScoByte

		LDX	valScoPos
		CPX	#$FF
		BEQ	@sat0
		INC	valScoPos

@sat0:
		LDA	flgScoDead
		BNE	@out0

		CPX	#$00
		BEQ	@mfr0
		CPX	#$01
		BEQ	@dev0
		CPX	#$02
		BEQ	@ver0
		CPX	#$03
		BEQ	@cmd0

		JMP	_scottPay

@mfr0:
		LDA	valScoByte
		CMP	#VAL_SCO_MFR
		BEQ	@out0

;	Somebody else's system exclusive.  Not an error, just not
;	ours, so it goes by without a word.
		JMP	_scottDead

@dev0:
		LDA	valScoByte
		CMP	#VAL_SCO_DEV
		BEQ	@out0

		JMP	_scottDead

@ver0:
		LDA	valScoByte
		CMP	#VAL_SCO_VER
		BEQ	@out0

;	Addressed to us and unreadable.  That IS worth saying: a
;	version skew answered with silence looks like a dead synth.
		LDA	#SCO_NAK_FRAME
		JSR	_scottNAK

		JMP	_scottDead

@cmd0:
		LDA	valScoByte
		STA	valScoCmd

;	The packing runs per message, so it starts here rather than
;	per record.
		LDA	#$00
		STA	valScoPhase
		STA	valScoCnt
		STA	valScoCnt + 1
		STA	valScoOff
		STA	valScoOff + 1

@out0:
		RTS


;-----------------------------------------------------------
_scottDead:
;-----------------------------------------------------------
		LDA	#$01
		STA	flgScoDead

		RTS


;-----------------------------------------------------------
_scottPay:
;-----------------------------------------------------------
;	.X	IN	Position in the message, 4 upwards
;	valScoByte	IN

		TXA
		SEC
		SBC	#$04
		TAX

		LDA	valScoCmd
		CMP	#SCO_CMD_DATA
		BEQ	_scottData

;	Everything else has a short fixed payload, collected here
;	and acted on when the message closes.
		CPX	#$06
		BCS	@out0

		LDA	valScoByte
		STA	valScoArg, X

@out0:
		RTS


;-----------------------------------------------------------
_scottData:
;-----------------------------------------------------------
;	.X	IN	Payload index: 0 to 2 the byte offset, then the
;			packed bytes
;	valScoByte	IN

		CPX	#$03
		BCC	@off0

		LDA	flgScoRec
		BEQ	@out0

		LDA	valScoPhase
		BNE	@dat0

;	Phase zero of each group of eight is the byte carrying the
;	other seven's top bits.
		LDA	valScoByte
		STA	valScoMSB

		INC	valScoPhase

		RTS

@dat0:
;	Bit (phase - 1) of the held byte is bit 7 of this one.
		LDX	valScoPhase
		DEX
		LDA	valScoMSB

@shift0:
		CPX	#$00
		BEQ	@have0
		LSR
		DEX
		JMP	@shift0

@have0:
;	The wanted bit into carry.  LDA does not disturb it.
		LSR

		LDA	valScoByte
		BCC	@store0
		ORA	#$80

@store0:
;	More than 256 decoded bytes in one chunk.  Nothing we send
;	does that; a sender that did would wrap Z and quietly
;	rewrite the start of the chunk, so the record is refused.
;
;	Asked BEFORE the store, because afterwards a full chunk and
;	an over-long one look identical.
		LDX	valScoCnt + 1
		BNE	@long0

;	Z is the offset within the chunk, straight off the decoded
;	count.  That is the whole reason a chunk is 256 bytes: no
;	pointer arithmetic per byte, and none per chunk beyond one
;	add into the second byte of the base.
		LDZ	valScoCnt
		NOP
		STA	(ptrScoDat), Z

		__NIG_INC16	valScoCnt

		JMP	@phase0

@long0:
		LDA	#$00
		STA	flgScoRec

		LDA	#SCO_NAK_SIZE
		JMP	_scottNAK

@phase0:
		INC	valScoPhase
		LDA	valScoPhase
		CMP	#$08
		BNE	@out0

		LDA	#$00
		STA	valScoPhase

@out0:
		RTS

@off0:
;	Three seven bit bytes, most significant first.  Every byte
;	in a system exclusive has bit 7 clear, so a sixteen bit
;	number arrives split at seven rather than at eight.
		CPX	#$00
		BNE	@off1

		LDA	valScoByte
		STA	valScoOff
		LDA	#$00
		STA	valScoOff + 1

		RTS

@off1:
		JSR	_scottShlOff

		LDA	valScoByte
		ORA	valScoOff
		STA	valScoOff

		CPX	#$02
		BNE	@out1

;	The third byte completes it, so the address is worked out
;	once here rather than on every byte.
;
;	No open record means no address to write to at all.
;	valScoBase is only ever set by a REC OPEN that SUCCEEDED.
		LDA	flgScoRec
		BEQ	@out1

		CLC
		LDA	valScoBase
		ADC	valScoOff
		STA	ptrScoDat
		LDA	valScoBase + 1
		ADC	valScoOff + 1
		STA	ptrScoDat + 1
		LDA	valScoBase + 2
		ADC	#$00
		STA	ptrScoDat + 2
		LDA	valScoBase + 3
		ADC	#$00
		STA	ptrScoDat + 3

@out1:
		RTS


;-----------------------------------------------------------
_scottShlOff:
;-----------------------------------------------------------
;	Seven left, on .Y so the caller keeps its payload index
;	in .X.

		LDY	#$07
@loop0:
		ASL	valScoOff
		ROL	valScoOff + 1
		DEY
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_scottFinish:
;-----------------------------------------------------------
;	The whole message has arrived.  The held byte is its
;	checksum: summed on the way in, and deliberately never
;	taken.

		LDA	flgScoDead
		LBNE	@out0

;	Manufacturer, device, version, command and a checksum is
;	five bytes, and anything shorter cannot be one of ours.
		LDA	valScoRaw
		CMP	#$05
		LBCC	@out0

;	Anything this well formed proves the far end is alive, which
;	is the only question the timeout asks.  Stamping only on a
;	GOOD checksum would time out a sender that is sitting there
;	retransmitting a chunk that keeps failing - exactly when it
;	most needs the time.
		JSR	_scottStamp

		LDA	valScoSum
		AND	#$7F
		BEQ	@good0

;	A corrupted REC DATA has already written its bytes, which is
;	fine, because it has NOT been counted: this NAK returns before
;	the accounting below, so valScoHigh never covers the chunk and
;	REC CLOSE refuses the record on its SIZE.
;
;	That is the better of the two ways round.  A retransmitted copy
;	lands at the same offset, overwrites the garbage and advances
;	the mark, so an ACK driven sender can still complete the
;	record; and a chunk that never comes back is caught as plainly
;	missing rather than as a sum that happens not to add up.
;
;	Verified on hardware with test/corrupt1.syx, which reports
;	checksum, then size, then record count at DEVICE END.
		LDA	#SCO_NAK_SUM
		JSR	_scottNAK

		JMP	@out0

@good0:
		LDA	valScoCmd

		CMP	#SCO_CMD_BEGIN
		BEQ	@begin0
		CMP	#SCO_CMD_EDIT
		BEQ	@edit0
		CMP	#SCO_CMD_OPEN
		BEQ	@open0
		CMP	#SCO_CMD_DATA
		BEQ	@data0
		CMP	#SCO_CMD_CLOSE
		BEQ	@close0
		CMP	#SCO_CMD_END
		BEQ	@end0
		CMP	#SCO_CMD_ABORT
		BEQ	@abort0
		CMP	#SCO_CMD_IDENT
		BEQ	@ident0

		LDA	#SCO_NAK_FRAME
		JMP	_scottNAK

@begin0:
		LDA	#$01
		JMP	_scottBegin

@edit0:
		LDA	#$00
		JMP	_scottBegin

@open0:
		JMP	_scottOpen

@data0:
		JMP	_scottDataEnd

@close0:
		JMP	_scottClose

@end0:
		JMP	_scottEnd

@abort0:
		JSR	_scottUndo
		JMP	_scottACK

@ident0:
		JMP	_scottIdent

@out0:
		RTS


;-----------------------------------------------------------
_scottBegin:
;-----------------------------------------------------------
;	.A	IN	Non-zero to replace the whole device, zero to add
;			to what is already there
;
;	EDIT BEGIN is the one the designer will use most: tweaking
;	a filter and hearing it should not wipe the channel map and
;	every other patch on the way.

		PHA

		LDA	flgScoBusy
		BEQ	@ok0

		PLA

		LDA	#SCO_NAK_BUSY
		JMP	_scottNAK

@ok0:
;	Silence first.  The patches are about to be replaced under
;	whatever is sounding, and a note whose patch changes half
;	way through is not a sound anybody asked for.
		SEI
		JSR	benitoStop
		CLI

		LDA	#$00
		STA	flgScoRdy
		STA	flgScoTmo
		STA	flgScoRec
		STA	valScoRecs
		STA	valScoRecs + 1

		LDA	#$01
		STA	flgScoTxn

		PLA
		BEQ	@keep0

		JSR	resetPatches

@keep0:
		JMP	_scottACK


;-----------------------------------------------------------
_scottOpen:
;-----------------------------------------------------------
;	valScoArg	IN	type, index, page, size as three 7 bit
;					bytes most significant first

;	Nothing is writable until the whole of this routine has
;	agreed to it, so every refusal below simply returns and the
;	record that follows lands nowhere.
		LDA	#$00
		STA	flgScoRec

		LDA	flgScoTxn
		BNE	@ok0

		LDA	#SCO_NAK_SHUT
		JMP	_scottNAK

@ok0:
		LDA	#$00
		STA	valScoHigh
		STA	valScoHigh + 1

		LDA	valScoArg
		STA	valScoType
		LDA	valScoArg + 1
		STA	valScoIdx
		LDA	valScoArg + 2
		STA	valScoPage

		LDA	#$00
		STA	valScoSize + 1
		LDA	valScoArg + 3
		STA	valScoSize

		JSR	_scottShl7
		LDA	valScoArg + 4
		ORA	valScoSize
		STA	valScoSize

		JSR	_scottShl7
		LDA	valScoArg + 5
		ORA	valScoSize
		STA	valScoSize

;	REC OPEN carries the whole descriptor and not a byte of the
;	body has arrived, so this is where the record's address gets
;	decided.  A sample's first data record starts on a ring
;	chunk boundary; benito decides which record that is.
;
;	Asked before valScoBase is taken and before the bounds
;	checks below, so the base, the checks and the bytes all
;	agree on where the record really sits.
		LDA	valScoType
		STA	valRenPBB0 + BEN_PBHD_DESC::type
		LDA	valScoIdx
		STA	valRenPBB0 + BEN_PBHD_DESC::index
		LDA	valScoPage
		STA	valRenPBB0 + BEN_PBHD_DESC::page

		LDA	#<valRenPBB0
		STA	ptrBenitoPBDes16
		LDA	#>valRenPBB0
		STA	ptrBenitoPBDes16 + 1

		__REN_MOV_MEM32_MEM32	ptrBenitoPBDat32, ptrPatchData
		JSR	benitoAlignPBPage
		__REN_MOV_MEM32_MEM32	ptrPatchData, ptrBenitoPBDat32

		__REN_MOV_MEM32_MEM32	valScoBase, ptrPatchData

;	BOTH ends of the bank, not just the far one.  A cursor below
;	the floor means something upstream is wrong, and the answer
;	to that is a refusal - never a write, which at zero is the
;	zero page and the stack.
		LDA	valScoBase + 3
		CMP	#(VAL_REN_PBNKSTRT >> 24) & $FF
		BCC	@floor0
		BNE	@above0
		LDA	valScoBase + 2
		CMP	#(VAL_REN_PBNKSTRT >> 16) & $FF
		BCC	@floor0

@above0:
;	Would the record walk off the end of the bank?  Checked
;	once, here, rather than on every byte written.
		CLC
		LDA	valScoBase
		ADC	valScoSize
		STA	valScoT32
		LDA	valScoBase + 1
		ADC	valScoSize + 1
		STA	valScoT32 + 1
		LDA	valScoBase + 2
		ADC	#$00
		STA	valScoT32 + 2
		LDA	valScoBase + 3
		ADC	#$00
		STA	valScoT32 + 3

		LDA	valScoT32 + 3
		CMP	#(VAL_SCO_PBNKEND >> 24) & $FF
		BCC	@fits0
		BNE	@full0
		LDA	valScoT32 + 2
		CMP	#(VAL_SCO_PBNKEND >> 16) & $FF
		BCC	@fits0
		BNE	@full0
		LDA	valScoT32 + 1
		CMP	#(VAL_SCO_PBNKEND >> 8) & $FF
		BCC	@fits0
		BNE	@full0
		LDA	valScoT32
		CMP	#VAL_SCO_PBNKEND & $FF
		BCC	@fits0

@full0:
		LDA	#SCO_NAK_FULL
		JMP	_scottNAK

@floor0:
;	Below the patch bank entirely.  Nothing legitimate does
;	this; it means the cursor was never set, which used to be
;	survivable only by luck.
		LDA	#SCO_NAK_FULL
		JMP	_scottNAK

@fits0:
;	Only now.
		LDA	#$01
		STA	flgScoRec

		JMP	_scottACK


;-----------------------------------------------------------
_scottShl7:
;-----------------------------------------------------------
		LDX	#$07
@loop0:
		ASL	valScoSize
		ROL	valScoSize + 1
		DEX
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_scottDataEnd:
;-----------------------------------------------------------
;	One chunk has landed.  The high water mark moves here, once
;	a chunk, rather than once a byte.

		__NIG_INC16	cntScoData

;	A chunk of a record that was refused at REC OPEN is ACKed
;	rather than NAKed.  The sender has already been told about
;	the record; NAKing every chunk of it would only make an
;	ACK-driven sender retransmit them all, for ever, into a
;	record that is never going to be taken.
		LDA	flgScoRec
		BEQ	@ack0

;	end = offset + bytes decoded.  Past 64K is no record we can
;	hold, so it is refused rather than wrapped.
		CLC
		LDA	valScoOff
		ADC	valScoCnt
		STA	valScoTmp
		LDA	valScoOff + 1
		ADC	valScoCnt + 1
		STA	valScoTmp + 1
		BCS	@bad0

		LDA	valScoHigh + 1
		CMP	valScoTmp + 1
		BCC	@mark0
		BNE	@ack0
		LDA	valScoHigh
		CMP	valScoTmp
		BCS	@ack0

@mark0:
		LDA	valScoTmp
		STA	valScoHigh
		LDA	valScoTmp + 1
		STA	valScoHigh + 1

@ack0:
		JMP	_scottACK

@bad0:
		LDA	#$00
		STA	flgScoRec

		LDA	#SCO_NAK_SIZE
		JMP	_scottNAK


;-----------------------------------------------------------
_scottClose:
;-----------------------------------------------------------
;	valScoArg	IN	the record's 16 bit sum, three 7 bit bytes

		LDA	flgScoTxn
		BNE	@ok0

		LDA	#SCO_NAK_SHUT
		JMP	_scottNAK

@ok0:
;	Already refused at REC OPEN, and already told about.  It
;	must simply not be counted.
		LDA	flgScoRec
		LBEQ	@quiet0

;	Whatever happens from here the record is closed, so nothing
;	that arrives afterwards has anywhere to go either.
		LDA	#$00
		STA	flgScoRec

;	Every byte the record declared has to actually be there.
;	This is what catches a chunk that never arrived on the .mid
;	route, where there is nobody listening to a NAK.
		LDA	valScoHigh
		CMP	valScoSize
		BNE	@size0
		LDA	valScoHigh + 1
		CMP	valScoSize + 1
		BEQ	@sum0

@size0:
		LDA	#SCO_NAK_SIZE
		JMP	_scottNAK

@sum0:
;	The sum is taken from MEMORY rather than from the bytes as
;	they went past.  That checks what the synth will actually
;	read, and it stays right when a chunk arrives twice.
		JSR	_scottSum

		LDA	#$00
		STA	valScoTmp + 1
		LDA	valScoArg
		STA	valScoTmp

		LDX	#$07
@shl0:
		ASL	valScoTmp
		ROL	valScoTmp + 1
		DEX
		BNE	@shl0

		LDA	valScoArg + 1
		ORA	valScoTmp
		STA	valScoTmp

		LDX	#$07
@shl1:
		ASL	valScoTmp
		ROL	valScoTmp + 1
		DEX
		BNE	@shl1

		LDA	valScoArg + 2
		ORA	valScoTmp
		STA	valScoTmp

		LDA	valScoTmp
		CMP	valScoRem
		BNE	@nosum0
		LDA	valScoTmp + 1
		CMP	valScoRem + 1
		BEQ	@type0

@nosum0:
		LDA	#SCO_NAK_SUM
		JMP	_scottNAK

@type0:
		LDA	valScoType

		CMP	#SCO_TYP_VOICE
		BEQ	@patch0
		CMP	#SCO_TYP_SAMPLE
		BEQ	@patch0
		CMP	#SCO_TYP_MAP
		BEQ	@map0
		CMP	#SCO_TYP_OPL
		BEQ	@patch0
		CMP	#SCO_TYP_SET
		BEQ	@set0

		LDA	#SCO_NAK_TYPE
		JMP	_scottNAK

;	There is no reserved branch here any more.
;
;	$30 went first and cost what its note said it would: one
;	branch target, with _scottAccept needing no change at all
;	because it was already generic over the record type.
;
;	$50 followed it.  Its note said that accepting a record
;	the engine ignores would report READY for a device that is
;	not configured, and that a reserved record not counting
;	towards DEVICE END was the honest answer while nothing read
;	one.  herbieSetGlob reads one now, so it is no longer
;	ignored and it counts.
;
;	An unknown type still lands on the NAK above.

@patch0:
		JMP	_scottAccept

@map0:
		JMP	_scottMap

@set0:
		JMP	_scottSet

@quiet0:
		RTS


;-----------------------------------------------------------
_scottAccept:
;-----------------------------------------------------------
;	A voice or sample record, handed to the engine exactly as
;	loadPatches hands one it read off the card.

		LDA	valScoType
		STA	valRenPBB0 + BEN_PBHD_DESC::type
		LDA	valScoIdx
		STA	valRenPBB0 + BEN_PBHD_DESC::index
		LDA	valScoPage
		STA	valRenPBB0 + BEN_PBHD_DESC::page

;	Big endian, as it is on the card
		LDA	valScoSize + 1
		STA	valRenPBB0 + BEN_PBHD_DESC::sizeBE
		LDA	valScoSize
		STA	valRenPBB0 + BEN_PBHD_DESC::sizeBE + 1

		LDA	#<valRenPBB0
		STA	ptrBenitoPBDes16
		LDA	#>valRenPBB0
		STA	ptrBenitoPBDes16 + 1

		__REN_MOV_MEM32_MEM32	ptrBenitoPBDat32, valScoBase

;	Short, and it rewrites the very tables the tick reads.
		SEI
		JSR	benitoAcceptPBPage
		CLI

		BCC	@took0

		LDA	#SCO_NAK_ENGINE
		JMP	_scottNAK

@took0:
;	Only now does the cursor move.  A refused record costs
;	nothing but the bytes it overwrote.
		__REN_MOV_MEM32_MEM32	ptrPatchData, ptrBenitoPBDat32

		JMP	_scottKept


;-----------------------------------------------------------
_scottMap:
;-----------------------------------------------------------
;	benitoAcceptPBPage does not handle device maps, so this
;	follows loadDeviceMap instead: page 0 is the channel map,
;	page 1 the drum map.
;
;	The cursor does NOT move.  A map is not in the patch bank,
;	so the next record is welcome to the same bytes.

		__REN_MOV_MEM32_MEM32	ptrScoDat, valScoBase

		LDA	valScoPage
		BEQ	@chan0

		CMP	#$01
		BEQ	@drum0

		LDA	#SCO_NAK_TYPE
		JMP	_scottNAK

@chan0:
		LDA	valScoSize + 1
		BNE	@size0
		LDA	valScoSize
		CMP	#(16 * 2)
		BNE	@size0

		LDX	#$00
		LDZ	#$00
@loop0:
		NOP
		LDA	(ptrScoDat), Z
		STA	valBenDMBuf0, X
		INZ
		INX
		CPX	#(16 * 2)
		BNE	@loop0

		SEI
		JSR	benitoSetChanMap
		CLI

		JMP	_scottKept

;	128 bytes, or 256 with a note per key; the index names the
;	device, 0 every one.  As felicity's loadDeviceMap.
@drum0:
		LDA	valScoIdx
		STA	valBenDrmIx
		LDA	valScoSize
		LDX	valScoSize + 1
		BEQ	@drm128

		DEX
		BNE	@size0
		TAX
		BNE	@size0
		BEQ	@drm1

@drm128:
		CMP	#128
		BNE	@size0

		LDA	#$FF
		LDY	#$80
@drm0:
		JSR	benitoDrumSet
		INY
		BNE	@drm0

@drm1:
		LDY	#$00
		LDZ	#$00
@loop1:
		NOP
		LDA	(ptrScoDat), Z
		JSR	benitoDrumSet
		INZ
		INY
		CPY	valScoSize
		BNE	@loop1

		JMP	_scottKept

@size0:
		LDA	#SCO_NAK_SIZE
		JMP	_scottNAK


;-----------------------------------------------------------
_scottSet:
;-----------------------------------------------------------
;	The $50 chip global record.  Four bytes, one of them used.
;
;	Follows _scottMap and not _scottAccept: it is not a patch
;	and does not go in the bank, so the cursor does not move
;	and the next record is welcome to the same bytes.
;
;	One page only.  A settings record has nothing to continue
;	into, and taking a second page quietly would let a
;	malformed stream configure the chip twice.

		LDA	valScoPage
		BNE	@page0

	.if	DEF_DEV_OPL
		LDA	valScoSize + 1
		BNE	@size0
		LDA	valScoSize
		CMP	#VAL_HRB_GLBLEN
		BNE	@size0

		__REN_MOV_MEM32_MEM32	ptrScoDat, valScoBase

		LDZ	#$00
		NOP
		LDA	(ptrScoDat), Z

		SEI
		JSR	herbieSetGlob
		CLI
	.endif

		JMP	_scottKept

@page0:
		LDA	#SCO_NAK_TYPE
		JMP	_scottNAK

@size0:
		LDA	#SCO_NAK_SIZE
		JMP	_scottNAK


;-----------------------------------------------------------
_scottKept:
;-----------------------------------------------------------
		__NIG_INC16	valScoRecs
		__NIG_INC16	cntScoRec

		JMP	_scottACK


;-----------------------------------------------------------
_scottSum:
;-----------------------------------------------------------
;	valScoRem	OUT	16 bit sum of the record in bank RAM

		__REN_MOV_MEM32_MEM32	ptrScoDat, valScoBase

		LDA	#$00
		STA	valScoRem
		STA	valScoRem + 1

		LDA	valScoSize
		STA	valScoT32
		LDA	valScoSize + 1
		STA	valScoT32 + 1

		LDZ	#$00
@loop0:
		LDA	valScoT32
		ORA	valScoT32 + 1
		BEQ	@done0

		NOP
		LDA	(ptrScoDat), Z

		CLC
		ADC	valScoRem
		STA	valScoRem
		LDA	valScoRem + 1
		ADC	#$00
		STA	valScoRem + 1

		SEC
		LDA	valScoT32
		SBC	#$01
		STA	valScoT32
		LDA	valScoT32 + 1
		SBC	#$00
		STA	valScoT32 + 1

		INZ
		BNE	@loop0

;	Z has wrapped, so step the pointer on a page
		CLC
		LDA	ptrScoDat + 1
		ADC	#$01
		STA	ptrScoDat + 1
		LDA	ptrScoDat + 2
		ADC	#$00
		STA	ptrScoDat + 2
		LDA	ptrScoDat + 3
		ADC	#$00
		STA	ptrScoDat + 3

		JMP	@loop0

@done0:
		RTS


;-----------------------------------------------------------
_scottEnd:
;-----------------------------------------------------------
;	valScoArg	IN	the record count, high seven bits then low
;
;	The count is what the .mid route has instead of ACKs.  Per
;	record checksums catch a record that arrived corrupted;
;	nothing but counting catches one that never arrived at all.

		LDA	flgScoTxn
		BNE	@ok0

		LDA	#SCO_NAK_SHUT
		JMP	_scottNAK

@ok0:
		LDA	#$00
		STA	flgScoTxn

		LDA	#$00
		STA	valScoTmp + 1
		LDA	valScoArg
		STA	valScoTmp

		LDX	#$07
@shl0:
		ASL	valScoTmp
		ROL	valScoTmp + 1
		DEX
		BNE	@shl0

		LDA	valScoArg + 1
		ORA	valScoTmp
		STA	valScoTmp

		LDA	valScoTmp
		CMP	valScoRecs
		BNE	@short0
		LDA	valScoTmp + 1
		CMP	valScoRecs + 1
		BNE	@short0

		LDA	#$01
		STA	flgScoRdy

		JMP	_scottACK

@short0:
;	An incomplete device is not a device.  It stays NOT READY
;	with the numbers on screen rather than quietly missing an
;	instrument.
		LDA	#SCO_NAK_COUNT
		JMP	_scottNAK


;-----------------------------------------------------------
_scottIdent:
;-----------------------------------------------------------
		JMP	_scottACK


;-----------------------------------------------------------
scottPoll:
;-----------------------------------------------------------
;	Called from the main loop.  The only thing it does is give
;	up on a transaction nobody is feeding any more.

		LDA	flgScoTxn
		BEQ	@out0

		SEI
		__REN_MOV_MEM32_MEM32	valScoT32, cntDelTick
		CLI

		SEC
		LDA	valScoT32
		SBC	valScoLast
		STA	valScoT32
		LDA	valScoT32 + 1
		SBC	valScoLast + 1
		STA	valScoT32 + 1
		LDA	valScoT32 + 2
		SBC	valScoLast + 2
		STA	valScoT32 + 2
		LDA	valScoT32 + 3
		SBC	valScoLast + 3
		STA	valScoT32 + 3

		LDA	valScoT32 + 2
		ORA	valScoT32 + 3
		BNE	@fire0

		LDA	valScoT32 + 1
		CMP	#>VAL_SCO_TMOUT
		BCC	@out0
		BNE	@fire0

		LDA	valScoT32
		CMP	#<VAL_SCO_TMOUT
		BCC	@out0

@fire0:
;	Back to the defaults and READY, not stuck mute.  A synth
;	that stays silent because a cable was pulled during an
;	upload is a worse failure than one that forgets its
;	instruments.
		JSR	_scottUndo

		LDA	#$01
		STA	flgScoTmo

@out0:
		RTS


;-----------------------------------------------------------
scottBusyOn:
;-----------------------------------------------------------
;	The disk loader is taking the patch bank.  Anything in
;	flight is abandoned first - resetPatches is about to run
;	either way, and letting it cut a transaction in half would
;	leave the synth holding half of each.

		JSR	_scottUndo

		LDA	#$01
		STA	flgScoBusy

		RTS


;-----------------------------------------------------------
scottBusyOff:
;-----------------------------------------------------------
		LDA	#$00
		STA	flgScoBusy

		LDA	#$01
		STA	flgScoRdy

		RTS


;-----------------------------------------------------------
_scottUndo:
;-----------------------------------------------------------
;	Give up on whatever is open and go back to a configuration
;	that is at least coherent.

		LDA	flgScoTxn
		BEQ	@out0

		SEI
		JSR	benitoStop
		CLI

		JSR	resetPatches

		LDA	#$00
		STA	flgScoTxn
		STA	flgScoRec

		LDA	#$01
		STA	flgScoRdy

@out0:
		RTS


;-----------------------------------------------------------
_scottStamp:
;-----------------------------------------------------------
;	When the last message arrived, for the timeout.

		SEI
		__REN_MOV_MEM32_MEM32	valScoLast, cntDelTick
		CLI

		RTS


;-----------------------------------------------------------
_scottACK:
;-----------------------------------------------------------
;	An ACK is advisory.  A sender that ignores it still works,
;	which is exactly what makes a bank playable out of a .mid
;	file where nothing can listen for one.  A sender that waits
;	for it gets flow control and retransmission for free.

		LDA	#SCO_RPY_ACK
		STA	valScoRCmd

		JSR	_scottEcho

		LDA	#$04
		STA	valScoRLen

		JMP	_scottSend


;-----------------------------------------------------------
_scottNAK:
;-----------------------------------------------------------
;	.A	IN	Reason

		STA	valScoNAK

		__NIG_INC16	cntScoNAK

		LDA	#SCO_RPY_NAK
		STA	valScoRCmd

		JSR	_scottEcho

		LDA	valScoNAK
		AND	#$7F
		STA	valScoRep + 4

		LDA	#$05
		STA	valScoRLen

		JMP	_scottSend


;-----------------------------------------------------------
_scottEcho:
;-----------------------------------------------------------
;	Which command, and where in the record, so a sender can
;	match the answer to the question.  The offset is only
;	meaningful for a REC DATA and reads zero for everything
;	else.

		LDA	valScoCmd
		AND	#$7F
		STA	valScoRep

;	offset >> 14
		LDA	valScoOff + 1
		LSR
		LSR
		LSR
		LSR
		LSR
		LSR
		STA	valScoRep + 1

;	offset >> 7
		LDA	valScoOff
		ROL
		LDA	valScoOff + 1
		ROL
		AND	#$7F
		STA	valScoRep + 2

		LDA	valScoOff
		AND	#$7F
		STA	valScoRep + 3

		RTS


;-----------------------------------------------------------
_scottSend:
;-----------------------------------------------------------
;	valScoRCmd	IN	reply command
;	valScoRLen	IN	payload bytes at valScoRep
;
;	F0 7D 44 01 <cmd> <payload> <sum> F7, built straight into
;	the transmit frame.  The received packet is still being
;	walked in the OTHER buffer, so nothing here disturbs it.

		LDA	valFoxState
		CMP	#VAL_FOX_UP
		BNE	@out0

		LDA	#$F0
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST
		LDA	#VAL_SCO_MFR
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 1
		LDA	#VAL_SCO_DEV
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 2
		LDA	#VAL_SCO_VER
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 3

		LDA	valScoRCmd
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 4
		STA	valScoTmp

		LDX	#$00
@loop0:
		CPX	valScoRLen
		BEQ	@sum0

		LDA	valScoRep, X
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 5, X

		CLC
		ADC	valScoTmp
		STA	valScoTmp

		INX
		JMP	@loop0

@sum0:
;	Negated, so that command through checksum comes to zero mod
;	128 at the far end exactly as it does at this one.
		LDA	valScoTmp
		EOR	#$FF
		CLC
		ADC	#$01
		AND	#$7F
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 5, X

		INX
		LDA	#$F7
		STA	ADDR_NIG_TXUPAY + FOX_RTPLIST + 5, X

;	$F0, manufacturer, device, version, command, the payload,
;	the checksum and the $F7
		INX
		TXA
		CLC
		ADC	#$05
		STA	valFoxTXLen
		LDA	#$00
		STA	valFoxTXLen + 1

		JMP	_foxxySendMIDI

@out0:
		RTS


;-----------------------------------------------------------
scottShow:
;-----------------------------------------------------------
;	The right hand column, beside the session block.  The screen
;	is full downwards and eighty across, and the block to the
;	left of this one ends by column thirty one.

		LDA	flgScoRdy
		CMP	valScoShow
		BNE	@draw0
		LDA	flgScoTxn
		CMP	valScoShow + 1
		BNE	@draw0
		LDA	valScoRecs
		CMP	valScoShow + 2
		BNE	@draw0
		LDA	cntScoData
		CMP	valScoShow + 3
		BNE	@draw0
		LDA	cntScoNAK
		CMP	valScoShow + 4
		LBEQ	@out0

@draw0:
		JSR	frauShow

		LDA	flgScoRdy
		STA	valScoShow
		LDA	flgScoTxn
		STA	valScoShow + 1
		LDA	valScoRecs
		STA	valScoShow + 2
		LDA	cntScoData
		STA	valScoShow + 3
		LDA	cntScoNAK
		STA	valScoShow + 4

;	The state in words, because this is the row that says
;	whether the synth will make a sound at all.
		LDA	#$10
		LDX	#<strScoBlank
		LDY	#>strScoBlank
		JSR	_scottValAt

		LDA	flgScoTxn
		BNE	@load0

		LDA	flgScoRdy
		BNE	@rdy0

		LDA	flgScoTmo
		BNE	@tmo0

		LDX	#<strScoNRdy
		LDY	#>strScoNRdy
		JMP	@state0

@load0:
		LDX	#<strScoLoad
		LDY	#>strScoLoad
		JMP	@state0

@rdy0:
		LDX	#<strScoRdy
		LDY	#>strScoRdy
		JMP	@state0

@tmo0:
		LDX	#<strScoTmo
		LDY	#>strScoTmo

@state0:
		LDA	#$10
		JSR	_scottValAt

		LDA	#$11
		JSR	_scottValCol

		LDA	valScoRecs
		STA	numConvVALUE
		LDA	valScoRecs + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$11
		JSR	_scottValCol
		JSR	_deliaBump7

		LDA	cntScoData
		STA	numConvVALUE
		LDA	cntScoData + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$12
		JSR	_scottValCol

		LDA	cntScoNAK
		STA	numConvVALUE
		LDA	cntScoNAK + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$12
		JSR	_scottValCol
		JSR	_deliaBump7

		LDA	valScoNAK
		JSR	_deliaHex2

@out0:
		RTS


;-----------------------------------------------------------
scottBanner:
;-----------------------------------------------------------
		LDA	#$10
		LDX	#<strScoDev
		LDY	#>strScoDev
		JSR	_scottSayAt

		LDA	#$11
		LDX	#<strScoRecs
		LDY	#>strScoRecs
		JSR	_scottSayAt

		LDA	#$12
		LDX	#<strScoNAKs
		LDY	#>strScoNAKs
		JSR	_scottSayAt

;	The name Frau answers to.  It is the one thing on this
;	screen somebody actually has to read: it is what they will
;	be looking for in the list on the PC.  Written once, here,
;	because it never changes after boot.
		LDA	#$13
		LDX	#<strFrauLbl
		LDY	#>strFrauLbl
		JSR	_scottSayAt

		LDA	#$13
		LDX	#<strFrauName
		LDY	#>strFrauName
		JSR	_scottValAt

		JSR	frauBanner

;	Nothing has been drawn beside them yet, so make sure the
;	next scottShow does not decide there is nothing to say.
		LDA	#$FF
		LDX	#$04
@loop0:
		STA	valScoShow, X
		DEX
		BPL	@loop0

		RTS


;-----------------------------------------------------------
_scottSayAt:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X/.Y	IN	Pascal string

		STX	ptrTemp0
		STY	ptrTemp0 + 1

		JSR	_scottCol

		JMP	_deliaSay


;-----------------------------------------------------------
_scottValAt:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X/.Y	IN	Pascal string

		STX	ptrTemp0
		STY	ptrTemp0 + 1

		JSR	_scottValCol

		JMP	_deliaSay


;-----------------------------------------------------------
_scottCol:
;-----------------------------------------------------------
		JSR	_deliaRow

		LDA	#VAL_SCO_COL

;	falls into _scottBump


;-----------------------------------------------------------
_scottBump:
;-----------------------------------------------------------
;	.A	IN	Columns to move along

		CLC
		ADC	numConvHeapPtr
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		RTS


;-----------------------------------------------------------
_scottValCol:
;-----------------------------------------------------------
		JSR	_deliaRow

		LDA	#VAL_SCO_VCOL

		JMP	_scottBump


strScoDev:
	.defPStr	"DEVICE"
strScoRecs:
	.defPStr	"REC/CHUNK"
strScoNAKs:
	.defPStr	"NAK/LAST"

strScoRdy:
	.defPStr	"READY"
strScoNRdy:
	.defPStr	"NOT READY"
strScoLoad:
	.defPStr	"LOADING"
strScoTmo:
	.defPStr	"TIMEOUT"
strScoBlank:
	.defPStr	"         "
