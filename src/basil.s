;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

;===========================================================
;Basil
;===========================================================
;
;Screen output helpers.  Pascal-string display and unsigned
;16 bit decimal conversion direct to screen RAM.
;
;Expects ptrScreen/ptrTemp0 for displayPString and
;numConvHeapPtr/numConvVALUE for numConvPRTINT.
;
;===========================================================


;-----------------------------------------------------------
displayPString:
;-----------------------------------------------------------
		LDY	#$00
		LDZ	#$00

		LDA	(ptrTemp0), Y
		TAX
		BEQ	@exit

		INY

@loop0:
		LDA	(ptrTemp0), Y
		STA	(ptrScreen), Z

		INY
		INZ

		DEX
		BNE	@loop0

@exit:
		RTS


;-----------------------------------------------------------
numConvPRTINT:
;-----------------------------------------------------------
		PHA
		PHX
		PHY

		LDY	#$00

		LDX	#$4         		;OUTPUT UP TO 5 DIGITS

;de	I'm pretty sure we have a problem below and this will help fix it
;		STX	numConvLEAD0       	;INIT LEAD0 TO NON-NEG
		LDA	#%10000000
		STA	numConvLEAD0

;
@PRTI1:
		LDA	#'0'        		;INIT DIGIT COUNTER
		STA	numConvDIGIT
;
@PRTI2:
		SEC            	 		;BEGIN SUBTRACTION PROCESS
        LDA	numConvVALUE
        SBC	numConvT10L, X      	;SUBTRACT LOW ORDER BYTE
        PHA            		;AND SAVE.
        LDA	numConvVALUE + $1    	;GET H.O BYTE
        SBC	numConvT10H, X      	;AND SUBTRACT H.O TBL OF 10
        BCC	@PRTI3       		;IF LESS THAN, BRANCH
;
        STA	numConvVALUE + $1    	;IF NOT LESS THAN, SAVE IN
        PLA             		;VALUE.
        STA	numConvVALUE
        INC	numConvDIGIT       	;INCREMENT DIGIT COUNTER
        JMP	@PRTI2
;
;
@PRTI3:
		PLA             		;FIX THE STACK
        LDA	numConvDIGIT       	;GET CHARACTER TO OUTPUT

		CPX	#$0         		;LAST DIGIT TO OUTPUT?
        BEQ	@PRTI5       		;IF SO, OUTPUT REGARDLESS

		CMP	#'0'        		;A ZERO?

;de	#$31+ is not negative so this wouldn't work??
;       BEQ 	@PRTI4       		;IF SO, SEE IF A LEADING ZERO
;		STA 	numConvLEAD0       	;FORCE LEAD0 TO NEG.
;de 	We'll do this instead
		BNE	@PRTI5
@PRTI4:
		BIT	numConvLEAD0       	;SEE IF ZERO VALUES OUTPUT
;de	I need to this as well
;       BPL 	@PRTI6       		;YET.
;		BPL 	@space			;de I want spaces.
		BMI	@space

@PRTI5:
;		JSR 	numConvCOUT
;de	And this too (only l6bit here)
		CLC
		ROR	numConvLEAD0

		STA	(numConvHeapPtr), Y
		INY

		JMP	@PRTI6			;de This messes the routine but
						;I need spaces

@space:
		LDA	#' '
		STA	(numConvHeapPtr), Y
		INY

@PRTI6:
		DEX             		;THROUGH YET?
		BPL 	@PRTI1


		PLY
		PLX
		PLA

		RTS

;-----------------------------------------------------------
numConvPRT32:
;-----------------------------------------------------------
;	numConvVAL32 as ten decimal digits at (numConvHeapPtr), Y,
;	leading zeros blanked to spaces.  The value is CONSUMED.
;
;	numConvPRTINT beside this stays sixteen bit: the player's
;	counters are all under 65536 and there is no reason to make
;	them pay for a ten digit loop.  Clock frequencies are seven
;	digits, which is what this is for.

		PHA
		PHX
		PHY

		LDY	#$00
		LDX	#$09

		LDA	#%10000000
		STA	numConvLEAD0

@digit:
		LDA	#'0'
		STA	numConvDIGIT

@sub:
;	Trial subtraction of the power of ten in .X, kept only when it
;	does not borrow
		SEC
		LDA	numConvVAL32
		SBC	numConvP10A, X
		STA	numConvTmp32
		LDA	numConvVAL32 + 1
		SBC	numConvP10B, X
		STA	numConvTmp32 + 1
		LDA	numConvVAL32 + 2
		SBC	numConvP10C, X
		STA	numConvTmp32 + 2
		LDA	numConvVAL32 + 3
		SBC	numConvP10D, X
		STA	numConvTmp32 + 3
		BCC	@done

		LDA	numConvTmp32
		STA	numConvVAL32
		LDA	numConvTmp32 + 1
		STA	numConvVAL32 + 1
		LDA	numConvTmp32 + 2
		STA	numConvVAL32 + 2
		LDA	numConvTmp32 + 3
		STA	numConvVAL32 + 3

		INC	numConvDIGIT
		JMP	@sub

@done:
		LDA	numConvDIGIT

;	The units digit always prints, even as a zero
		CPX	#$00
		BEQ	@put

		CMP	#'0'
		BNE	@put

		BIT	numConvLEAD0
		BMI	@space

@put:
;	Shifting a zero into bit 7 is what ends the leading run
		CLC
		ROR	numConvLEAD0

		STA	(numConvHeapPtr), Y
		INY

		JMP	@next

@space:
		LDA	#' '
		STA	(numConvHeapPtr), Y
		INY

@next:
		DEX
		BPL	@digit

		PLY
		PLX
		PLA

		RTS


numConvP10A:
	.byte		<1, <10, <100, <1000, <10000
	.byte		<100000, <1000000, <10000000, <100000000, <1000000000

numConvP10B:
	.byte		>1, >10, >100, >1000, >10000
	.byte		>100000, >1000000, >10000000, >100000000, >1000000000

numConvP10C:
	.byte		^1, ^10, ^100, ^1000, ^10000
	.byte		^100000, ^1000000, ^10000000, ^100000000, ^1000000000

numConvP10D:
	.byte		<(1 >> 24), <(10 >> 24), <(100 >> 24), <(1000 >> 24)
	.byte		<(10000 >> 24), <(100000 >> 24), <(1000000 >> 24)
	.byte		<(10000000 >> 24), <(100000000 >> 24), <(1000000000 >> 24)


numConvVAL32:
	.dword		$00000000

numConvTmp32:
	.dword		$00000000


numConvT10L:
	.byte 		<1
	.byte 		<10
	.byte		<100
	.byte		<1000
	.byte		<10000

numConvT10H:
	.byte		>1
	.byte		>10
	.byte		>100
	.byte		>1000
	.byte		>10000


;The version, and the ONLY place it appears in either program.
;Bump it here and nowhere else.
;
;It lives in basil because basil is where displayPString is and
;because both programs include it.  Delia used to carry its own
;copy and Rene carried none at all - and a second copy is how
;this number drifts, which it has already done once: Delia and
;InsDesigner reached 0.01.92B and 0.00.76B by each being bumped
;whenever its own half moved.
;
;LIT_INS_VERSION in InsDesignerTypes.pas is the one copy that
;cannot be shared, being another language and a separate build.
;It tracks this by hand.
strSynVersion:
	.defPStr	"V0.02.64B BETA"


	.if	DEF_SYN_TTY
;-----------------------------------------------------------
ttyMsg:
;	.X		IN	Addr lo of a zero terminated string
;	.Y		IN	Addr hi
;-----------------------------------------------------------
;	Self modifying rather than a zero page pointer, so this
;	can be called from anywhere in init without caring which
;	page zero locations are already in use or which base page
;	is current.

		STX	@ld0 + 1
		STY	@ld0 + 2

		LDX	#$00

@loop0:
@ld0:
		LDA	$FFFF, X
		BEQ	@done0

		STA	$D643
;	The trap needs the instruction slot after it.  CLV rather
;	than NOP, because NOP is the 45GS02's 32 bit prefix.
		CLV

		INX
		BNE	@loop0

@done0:
		RTS
	.endif
