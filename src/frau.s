;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;Frau
;===========================================================
;
;Bonjour.  Delia answers for itself on the network, so it can
;be picked from a list by name instead of by an address
;somebody had to read off the screen and type in.
;
;mDNS is DNS with the server taken away: the same message
;format, sent to 224.0.0.251 port 5353, and every host answers
;for its own names.  Nothing here resolves anything - Delia
;only ever ANSWERS, exactly as it only ever answers an
;AppleMIDI invitation, and that halves the protocol again.
;
;The four records a browser wants are laid out below as one
;fixed block of bytes.  Our names never change after boot, so
;there is nothing to build at run time: the four hex digits of
;the instance name are patched in once when the MAC is known,
;and the address is patched in whenever DHCP binds.
;
;===========================================================


VAL_FRAU_PORT		=	5353

;Announcements after the address is settled.  RFC 6762 asks
;for at least two, a second apart, so a browser that was
;listening before we existed still finds us.
VAL_FRAU_ANNC		=	3
VAL_FRAU_GAP		=	1000


;-----------------------------------------------------------
;The response
;-----------------------------------------------------------
;
;One message carrying all four records.  The PTR is the answer
;proper; the SRV, TXT and A ride along as additional records,
;which is what lets a browser show the name AND connect to it
;without a second round trip.
;
;The offsets in the comments are what the compression pointers
;point AT, so they are not decoration - a wrong one produces a
;name that reads as garbage at the far end.  Every $C0 below
;is a pointer into this same block.

datFrauRsp:
;	0	ID.  Zero: mDNS matches on content, not on an id.
	.byte		$00, $00
;	2	Response, authoritative
	.byte		$84, $00
;	4	No questions, one answer, no authority, three extra
	.byte		$00, $00
	.byte		$00, $01
	.byte		$00, $00
	.byte		$00, $03

;	12	_apple-midi._udp.local
datFrauSvc:
	.byte		$0B, "_apple-midi"
	.byte		$04, "_udp"
;	29	the label a target name points back at
datFrauLcl:
	.byte		$05, "local"
	.byte		$00

;	36	PTR, class IN.  No cache flush bit: a service PTR is
;		SHARED, because every synth on the LAN answers with
;		its own and none of them may evict the others.
	.byte		$00, $0C
	.byte		$00, $01
	.byte		$00, $00, $11, $94
	.byte		$00, $0D

;	46	DELIA-XXXX, then a pointer to the service at 12
datFrauInst:
	.byte		$0A, "DELIA-"
datFrauHex0:
	.byte		"0000"
	.byte		$C0, $0C

;	59	SRV for the instance at 46
	.byte		$C0, $2E
	.byte		$00, $21
;		Cache flush: this one IS unique to us
	.byte		$80, $01
	.byte		$00, $00, $00, $78
	.byte		$00, $13
;	71	priority, weight, port 5004
	.byte		$00, $00
	.byte		$00, $00
	.byte		>VAL_FOX_CTRLP, <VAL_FOX_CTRLP

;	77	DELIA-XXXX.local, sharing the label at 29
datFrauHost:
	.byte		$0A, "DELIA-"
datFrauHex1:
	.byte		"0000"
	.byte		$C0, $1D

;	90	TXT for the instance.  Empty, but it has to be here:
;		a browser that gets no TXT keeps asking for one.
	.byte		$C0, $2E
	.byte		$00, $10
	.byte		$80, $01
	.byte		$00, $00, $11, $94
	.byte		$00, $01
	.byte		$00

;	103	A for the host name at 77
	.byte		$C0, $4D
	.byte		$00, $01
	.byte		$80, $01
	.byte		$00, $00, $00, $78
	.byte		$00, $04
datFrauAddr:
	.byte		$00, $00, $00, $00

datFrauEnd:

VAL_FRAU_RSPL		=	datFrauEnd - datFrauRsp


;What a question has to say to get that back.  Held in wire
;form - length, label, length, label - because that is how it
;arrives and comparing it as it stands beats decoding it.
datFrauQSvc:
	.byte		$0B, "_APPLE-MIDI"
	.byte		$04, "_UDP"
	.byte		$05, "LOCAL"
	.byte		$00

datFrauQHost:
	.byte		$0A, "DELIA-"
datFrauHex2:
	.byte		"0000"
	.byte		$05, "LOCAL"
	.byte		$00


;The multicast group, and the hardware address it maps to.
;IPv4 multicast puts the low 23 bits of the group into a MAC
;beginning 01:00:5E, so 224.0.0.251 is always 01:00:5E:00:00:FB
;and there is nothing to work out.
datFrauMIP:
	.byte		224, 0, 0, 251
datFrauMMAC:
	.byte		$01, $00, $5E, $00, $00, $FB


;-----------------------------------------------------------
;State
;-----------------------------------------------------------

;Announcements still owed, and when the next one is due
cntFrauAnnc:
	.byte		$00
valFrauNext:
	.dword		$00000000

;The address the response currently claims, so a change of it
;can be noticed without asking Mustafa anything.
valFrauIP:
	.byte		$00, $00, $00, $00

cntFrauQ:
	.word		$0000
cntFrauA:
	.word		$0000

;Walks the question
ptrFrauQ			=	$BC

valFrauTmp:
	.byte		$00
valFrauQT:
	.word		$0000

;The asker wants the answer to itself rather than to the group
flgFrauQU:
	.byte		$00


;-----------------------------------------------------------
frauInit:
;-----------------------------------------------------------
;	The name, from the MAC.  Two bytes of it as four hex
;	digits, which is unique on any desk anybody is likely to
;	have and short enough to read off a screen.
;
;	Must run after nigelInit, which is where the MAC is read.

		LDA	valNigMAC + 4
		LSR
		LSR
		LSR
		LSR
		JSR	_frauHexN
		STA	datFrauHex0
		STA	datFrauHex1
		STA	datFrauHex2

		LDA	valNigMAC + 4
		AND	#$0F
		JSR	_frauHexN
		STA	datFrauHex0 + 1
		STA	datFrauHex1 + 1
		STA	datFrauHex2 + 1

		LDA	valNigMAC + 5
		LSR
		LSR
		LSR
		LSR
		JSR	_frauHexN
		STA	datFrauHex0 + 2
		STA	datFrauHex1 + 2
		STA	datFrauHex2 + 2

		LDA	valNigMAC + 5
		AND	#$0F
		JSR	_frauHexN
		STA	datFrauHex0 + 3
		STA	datFrauHex1 + 3
		STA	datFrauHex2 + 3

;	And the other copies: the one the screen reads, and the
;	session name Foxxy sends when it accepts an invitation.
;	They are the same synth and must say the same thing.
		LDX	#$03
@name0:
		LDA	datFrauHex0, X
		STA	datFrauHex3, X
		STA	datFoxHex, X
		DEX
		BPL	@name0

		LDA	#$00
		STA	cntFrauAnnc
		STA	cntFrauQ
		STA	cntFrauQ + 1
		STA	cntFrauA
		STA	cntFrauA + 1

		RTS


;-----------------------------------------------------------
_frauHexN:
;-----------------------------------------------------------
;	.A	IN	Nibble
;	.A	OUT	ASCII, upper case
;
;	Upper case throughout.  DNS comparison is case insensitive
;	so it makes no difference on the wire, and it makes the
;	name on the screen and the name in the browser identical.

		CMP	#$0A
		BCC	@dig0

		CLC
		ADC	#$37
		RTS

@dig0:
		ORA	#$30
		RTS


;-----------------------------------------------------------
frauPoll:
;-----------------------------------------------------------
;	Called from the main loop.
;
;	Two jobs: notice that the address has changed, and pay out
;	the announcements that owes.

		LDX	#$03
@loop0:
		LDA	valNigIP, X
		CMP	valFrauIP, X
		BNE	@moved0
		DEX
		BPL	@loop0

		LDA	cntFrauAnnc
		BNE	@due0

		RTS

@moved0:
;	A new address means the A record is stale and every browser
;	that has us cached is wrong.  Say so, more than once,
;	because the first one may land while nothing is listening.
		LDX	#$03
@loop1:
		LDA	valNigIP, X
		STA	valFrauIP, X
		STA	datFrauAddr, X
		DEX
		BPL	@loop1

		LDA	#VAL_FRAU_ANNC
		STA	cntFrauAnnc

;	An announcement is nobody's answer, so it goes to the group
		LDA	#$00
		STA	flgFrauQU

;	The clock starts here, so the first announcement is a
;	second away rather than immediate.  That is deliberate: an
;	address that has just changed is worth letting settle
;	before telling the network about it.
		SEI
		__REN_MOV_MEM32_MEM32	valFrauNext, cntDelTick
		CLI

@due0:
;	Is the next one owed yet?
		SEI
		__REN_MOV_MEM32_MEM32	valFrauTmp32, cntDelTick
		CLI

		SEC
		LDA	valFrauTmp32
		SBC	valFrauNext
		STA	valFrauTmp32
		LDA	valFrauTmp32 + 1
		SBC	valFrauNext + 1
		STA	valFrauTmp32 + 1
		LDA	valFrauTmp32 + 2
		SBC	valFrauNext + 2
		STA	valFrauTmp32 + 2
		LDA	valFrauTmp32 + 3
		SBC	valFrauNext + 3
		STA	valFrauTmp32 + 3

;	A borrow means the tick has not caught up yet
		BCC	@out0

		LDA	valFrauTmp32 + 2
		ORA	valFrauTmp32 + 3
		BNE	@send0

		LDA	valFrauTmp32 + 1
		CMP	#>VAL_FRAU_GAP
		BCC	@out0
		BNE	@send0
		LDA	valFrauTmp32
		CMP	#<VAL_FRAU_GAP
		BCC	@out0

@send0:
		DEC	cntFrauAnnc

		SEI
		__REN_MOV_MEM32_MEM32	valFrauNext, cntDelTick
		CLI

		JMP	_frauSend

@out0:
		RTS


valFrauTmp32:
	.dword		$00000000


;-----------------------------------------------------------
frauUDP:
;-----------------------------------------------------------
;	A datagram on 5353.
;
;	Only questions are of any interest.  Everything else on
;	that port is other hosts answering for themselves, and
;	Delia has nothing to look up.

		__NIG_INC16	cntFrauQ

;	A response, not a question - somebody else's business
		LDA	ADDR_NIG_RXUPAY + 2
		AND	#$80
		BNE	@out0

;	At least one question, and no answers we would have to
;	consider known
		LDA	ADDR_NIG_RXUPAY + 4
		BNE	@out0
		LDA	ADDR_NIG_RXUPAY + 5
		BEQ	@out0

		STA	valFrauTmp

;	Questions start straight after the twelve byte header
		LDA	#<(ADDR_NIG_RXUPAY + 12)
		STA	ptrFrauQ
		LDA	#>(ADDR_NIG_RXUPAY + 12)
		STA	ptrFrauQ + 1

@loop0:
		JSR	_frauQuestion
		BCC	@hit0

		DEC	valFrauTmp
		BNE	@loop0

@out0:
		RTS

@hit0:
;	One answer covers every question a browser can ask us, so
;	the first match is enough and the rest of them can go.
		__NIG_INC16	cntFrauA

		JMP	_frauSend


;-----------------------------------------------------------
_frauQuestion:
;-----------------------------------------------------------
;	ptrFrauQ	IN	the question
;				OUT	the one after it
;	.C			OUT	clear if it is one of ours
;
;	The name is compared where it lies, in wire form, rather
;	than decoded first.  A question is normally uncompressed -
;	there is nothing before it to point at - so a pointer here
;	means something unusual and the question is skipped rather
;	than guessed at.

		LDA	#<datFrauQSvc
		STA	ptrTemp0
		LDA	#>datFrauQSvc
		STA	ptrTemp0 + 1

		JSR	_frauName
		BCC	@type0

		LDA	#<datFrauQHost
		STA	ptrTemp0
		LDA	#>datFrauQHost
		STA	ptrTemp0 + 1

		JSR	_frauName
		BCS	@skip0

@type0:
;	It is one of ours.  PTR, SRV, TXT, A or ANY all get the
;	same answer, because the answer carries all of them.
		LDY	#$00
		LDA	(ptrFrauQ), Y
		BNE	@no0

;	The top bit of the class is the unicast-response request.
;	Answering it directly is what lets a browser get by with an
;	ephemeral port instead of joining the group and binding
;	5353, which on Windows usually already belongs to Bonjour.
		LDY	#$02
		LDA	(ptrFrauQ), Y
		AND	#$80
		STA	flgFrauQU

		LDY	#$01
		LDA	(ptrFrauQ), Y
		STA	valFrauQT

		CMP	#$0C
		BEQ	@yes0
		CMP	#$21
		BEQ	@yes0
		CMP	#$10
		BEQ	@yes0
		CMP	#$01
		BEQ	@yes0
		CMP	#$FF
		BEQ	@yes0

@no0:
		JSR	_frauStep

		SEC
		RTS

@yes0:
		JSR	_frauStep

		CLC
		RTS

@skip0:
;	Not ours, or unparseable.  Step over the name that is
;	there so the next question can still be read.
		JSR	_frauSkip
		JSR	_frauStep

		SEC
		RTS


;-----------------------------------------------------------
_frauStep:
;-----------------------------------------------------------
;	Past the type and class, to the next question.

		CLC
		LDA	ptrFrauQ
		ADC	#$04
		STA	ptrFrauQ
		LDA	ptrFrauQ + 1
		ADC	#$00
		STA	ptrFrauQ + 1

		RTS


;-----------------------------------------------------------
_frauName:
;-----------------------------------------------------------
;	ptrFrauQ	IN	a name in the packet
;	ptrTemp0	IN	the template to match it against
;	.C			OUT	clear on a match, and ptrFrauQ then
;					points at the type
;
;	Case insensitive, because DNS is: a browser is entitled to
;	ask for _APPLE-MIDI in any case it likes and every one of
;	them means the same name.

		LDY	#$00

@label0:
;	The length byte, and the ONLY byte that can be a
;	compression pointer - the top two bits are what say so.
;	Testing the characters for it as well was the bug that made
;	every name fail: 'A' is $41 and has bit 6 set, so the first
;	letter of the first label always looked like a pointer.
;
;	A pointer here is legal, vanishingly rare in a question,
;	and not worth the code to follow.
		LDA	(ptrFrauQ), Y
		AND	#$C0
		BNE	@no0

		LDA	(ptrFrauQ), Y
		STA	valFrauTmp

		LDA	(ptrTemp0), Y
		CMP	valFrauTmp
		BNE	@no0

;	A zero length in both is the end of both names
		LDA	valFrauTmp
		BEQ	@yes0

		TAX

		INY
		BEQ	@no0

@char0:
;	Case insensitive, because DNS is: a browser may ask for
;	_APPLE-MIDI in any case it likes and they all mean the same
;	name.  Only letters fold - a length byte can hold any value
;	and folding one would make two different names equal.
		LDA	(ptrFrauQ), Y
		JSR	_frauUpper
		STA	valFrauTmp

		LDA	(ptrTemp0), Y
		JSR	_frauUpper

		CMP	valFrauTmp
		BNE	@no0

		INY
		BEQ	@no0

		DEX
		BNE	@char0

		JMP	@label0

@yes0:
;	Step over the name, terminator included
		INY

		CLC
		TYA
		ADC	ptrFrauQ
		STA	ptrFrauQ
		LDA	ptrFrauQ + 1
		ADC	#$00
		STA	ptrFrauQ + 1

		CLC
		RTS

@no0:
		SEC
		RTS


;-----------------------------------------------------------
_frauUpper:
;-----------------------------------------------------------
;	.A	IN/OUT	one byte of a name, folded to upper case
;
;	Only letters move.  A length byte can hold any value and
;	folding one would make two different names compare equal.

		CMP	#'a'
		BCC	@out0
		CMP	#'z' + 1
		BCS	@out0

		SEC
		SBC	#$20

@out0:
		RTS


;-----------------------------------------------------------
_frauSkip:
;-----------------------------------------------------------
;	Step ptrFrauQ over whatever name is there.

		LDY	#$00

@loop0:
		LDA	(ptrFrauQ), Y
		BEQ	@done0

		AND	#$C0
		BNE	@ptr0

		SEC
		TYA
		ADC	(ptrFrauQ), Y
		TAY
		BCS	@done0

		JMP	@loop0

@ptr0:
;	A pointer is two bytes and ends the name
		INY

@done0:
		INY

		CLC
		TYA
		ADC	ptrFrauQ
		STA	ptrFrauQ
		LDA	ptrFrauQ + 1
		ADC	#$00
		STA	ptrFrauQ + 1

		RTS


;-----------------------------------------------------------
_frauSend:
;-----------------------------------------------------------
;	The whole response, to the group.
;
;	Always multicast, never unicast back to the asker.  The
;	unicast-response bit exists to spare the LAN traffic, and
;	answering the group instead means every browser that was
;	listening gets it - which is the behaviour we want when
;	there may be several people looking for the same synth.

		LDX	#(VAL_FRAU_RSPL - 1)
@loop0:
		LDA	datFrauRsp, X
		STA	ADDR_NIG_TXUPAY, X
		DEX
		BPL	@loop0

		LDA	flgFrauQU
		BNE	@uni0

		LDX	#$05
@loop1:
		LDA	datFrauMMAC, X
		STA	valNigTDMAC, X
		DEX
		BPL	@loop1

		LDX	#$03
@loop2:
		LDA	datFrauMIP, X
		STA	valNigTDIP, X
		DEX
		BPL	@loop2

		LDA	#>VAL_FRAU_PORT
		STA	valNigTDP
		LDA	#<VAL_FRAU_PORT
		STA	valNigTDP + 1

		JMP	@src0

@uni0:
;	Straight back to whoever asked, on the port they asked
;	from.  Nigel latched both when the datagram arrived, so
;	there is nothing to look up.
		LDX	#$05
@loop3:
		LDA	valNigPeerMAC, X
		STA	valNigTDMAC, X
		DEX
		BPL	@loop3

		LDX	#$03
@loop4:
		LDA	valNigPeerIP, X
		STA	valNigTDIP, X
		DEX
		BPL	@loop4

		LDA	valNigUSrcP
		STA	valNigTDP
		LDA	valNigUSrcP + 1
		STA	valNigTDP + 1

@src0:
		LDX	#$03
@loop5:
		LDA	valNigIP, X
		STA	valNigTSIP, X
		DEX
		BPL	@loop5

;	Always FROM 5353, whichever way it is going: that is what
;	marks it as an mDNS answer rather than an ordinary reply.
		LDA	#>VAL_FRAU_PORT
		STA	valNigTSP
		LDA	#<VAL_FRAU_PORT
		STA	valNigTSP + 1

		LDA	#VAL_FRAU_RSPL
		STA	valNigUTXL
		LDA	#$00
		STA	valNigUTXL + 1

;	mDNS is specified with a time to live of 255, and a
;	receiver is entitled to check it: anything less can only
;	have been forwarded by a router, and this protocol never
;	leaves the link.
		LDA	#$FF
		STA	valNigTTL

		JSR	nigelUDPSend

		LDA	#$40
		STA	valNigTTL

		RTS


strFrauLbl:
	.defPStr	"NAME"

strFrauMDNS:
	.defPStr	"MDNS Q/A"

;What the screen was last told
valFrauShow:
	.byte		$FF, $FF


;-----------------------------------------------------------
frauBanner:
;-----------------------------------------------------------
		LDA	#$14
		LDX	#<strFrauMDNS
		LDY	#>strFrauMDNS
		JSR	_scottSayAt

		LDA	#$FF
		STA	valFrauShow
		STA	valFrauShow + 1

		RTS


;-----------------------------------------------------------
frauShow:
;-----------------------------------------------------------
;	Questions seen, and answers sent.
;
;	Q climbing with A at zero says the packets arrive and none
;	of them is a question we recognise.  Both at zero says
;	nothing is arriving at all, which is a different fault in a
;	different place.

		LDA	cntFrauQ
		CMP	valFrauShow
		BNE	@draw0
		LDA	cntFrauA
		CMP	valFrauShow + 1
		BEQ	@out0

@draw0:
		LDA	cntFrauQ
		STA	valFrauShow
		LDA	cntFrauA
		STA	valFrauShow + 1

		LDA	#$14
		JSR	_scottValCol

		LDA	cntFrauQ
		STA	numConvVALUE
		LDA	cntFrauQ + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$14
		JSR	_scottValCol
		JSR	_deliaBump7

		LDA	cntFrauA
		STA	numConvVALUE
		LDA	cntFrauA + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

@out0:
		RTS

;The instance name for the screen.  It is the one thing on
;that display somebody actually has to read - it is what they
;will be looking for in the list on the PC.
strFrauName:
	.byte		10
	.byte		"DELIA-"
datFrauHex3:
	.byte		"0000"
	.byte		$00
