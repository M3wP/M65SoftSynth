;Audio DMA rate factor.  The audio DMA advances the sample
;pointer by rate / 2^24 every 40.5MHz clock, so
;
;	rate = freq * 2^24 / 40500000
;
;VAL_BEN_M65RATEK is that factor as 0.32 fixed point:
;
;	floor(2^56 / 40500000) = 1779199853
;
;Unlike the SID note table this does not depend on PAL/NTSC.
;The audio DMA is clocked from the fixed 40.5MHz system clock,
;not from the CPU/CIA rate.
VAL_BEN_M65RATEK	=	1779199853

;Root key assumed when a sample patch leaves Key unset.
;InsDesigner defaults Key to zero and C -1 (8.176Hz) is not a
;credible root, so zero is read as "not set".  60 is C 4 in
;the note table below, which suits the Amiga heritage of most
;of the sample material.
VAL_BEN_DEFSKEY		=	60


;Audio DMA channel control, $D720 + (channel * $10)
VAL_BEN_ADCTL_EN	=	$80		;Channel enable
VAL_BEN_ADCTL_LOOP	=	$40		;Loop from end back to start
VAL_BEN_ADCTL_USGN	=	$20		;Sample data is UNsigned
VAL_BEN_ADCTL_SINE	=	$10		;Test tone, ignores sample data
VAL_BEN_ADCTL_STOP	=	$08		;Stop flag
VAL_BEN_ADCTL_BITS	=	$03		;Sample bits field
VAL_BEN_ADCTL_8BIT	=	$02		;  10 = 8 bit
VAL_BEN_ADCTL_16BIT	=	$03		;  11 = 16 bit

;The sample patch depth byte as InsDesigner writes it:
;	bit 7		set when the sample data is signed
;	bits 1-0	TSampleDepth ordinal
;
;The 8 and 16 bit ordinals (2 and 3) line up with the sample
;bits field exactly, so the low two bits pass straight through.
;The 4 bit ordinals (0 and 1) are not supported - they make no
;sense for this synth and such a patch is dropped rather than
;played as noise.
VAL_BEN_SDPTH_SGN	=	$80

;DAC channel level.  64 is the Amiga nominal full volume.  The registers
;take up to $FF but anything much above $7F misbehaves on the MEGA65, so
;the pan maths below is arranged never to exceed 126.
VAL_BEN_DACVOLDEF	=	64
VAL_BEN_DACPANCTR	=	64

VAL_BEN_DEFWAVFM	=	$20


VAL_BEN_MAXMIDIN	=	106
VAL_BEN_SIZSFQGN	=	$01000000
;The MEGA65 "1MHz" clock, which tunes both the SID oscillators
;and the CIAs.  These are MEGA65 values, NOT the C64 ones - the
;NTSC rate in particular differs.  See doc/STRUCTURE.md.
VAL_BEN_CNTPALCS	=	985248
VAL_BEN_CNTNTSCS	=	1020000

VAL_BEN_DEFPPQNT	=	48


ptrBenitoA32	=	$80
ptrBenitoB32	=	$84


ptrBenitoPBDat32=	$90
ptrBenitoPBDes16=	$94


	.struct	BEN_PBHD_DESC
		type	.byte
		index	.byte
		page	.byte
		sizeBE	.word
	.endstruct

	.struct	BEN_VPCH_CORE
		meta	.res	8
		atk		.byte
		dcy		.byte
		sus		.byte
		rel		.byte
		hrt		.byte
		hrp		.byte
	.endstruct				;14

	.struct BEN_VPCH_REF
		type	.byte
		core	.tag	BEN_VPCH_CORE
		wsiz	.byte
		wtbl	.res	3
		psiz	.byte
		ptbl	.res	3
	.endstruct				;23


	.struct	BEN_SPCH_CORE
		meta	.res	8
		key		.byte
		srate	.word
		bdpth	.byte
		lstrt	.word
		llen	.word
	.endstruct

	.struct	BEN_SPCH_REF
		type	.byte
		core	.tag	BEN_SPCH_CORE
		ssiz	.word
		psmp	.res	3
	.endstruct


	.struct	BEN_SCHN_DATA
		key		.byte
		curp	.word
		gate	.byte
		vpptr	.word
		wvti	.byte
		wvtc	.byte
		plti	.byte
		pltc	.byte
	.endstruct				;8


	.struct	BEN_DCHN_DATA
		key		.byte
		idx		.byte
		spptr	.word
		vol		.byte
		pan		.byte
	.endstruct

	.struct	BEN_SIDC_GHOST
		key		.byte
		freq	.word
		base	.word
		atk		.byte
		dcy		.byte
		sus		.byte
		rel		.byte
		wav		.byte
		wmsk	.byte
		width	.word
	.endstruct


	.macro	__BEN_DIV_IMM32_IMM32 imm0, imm1
	.local  @wait
		LDA	#<(.loword(imm0))
		STA	$D770
		LDA	#>(.loword(imm0))
		STA	$D771
		LDA	#<(.hiword(imm0))
		STA	$D772
		LDA	#>(.hiword(imm0))
		STA	$D773

		LDA	#<(.loword(imm1))
		STA	$D774
		LDA	#>(.loword(imm1))
		STA	$D775
		LDA	#<(.hiword(imm1))
		STA	$D776
		LDA	#>(.hiword(imm1))
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D768/C
	.endmacro


	.macro	__BEN_DIV_MEM32_IMM32 mem, imm
	.local  @wait
		LDA	mem
		STA	$D770
		LDA	mem + 1
		STA	$D771
		LDA	mem + 2
		STA	$D772
		LDA	mem + 3
		STA	$D773

		LDA	#<(.loword(imm))
		STA	$D774
		LDA	#>(.loword(imm))
		STA	$D775
		LDA	#<(.hiword(imm))
		STA	$D776
		LDA	#>(.hiword(imm))
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D768/C
	.endmacro


;The math unit starts a multiply AND a divide when its operands
;are written, so these just load the operands.  Read the 64 bit
;product from $D778-$D77F, or the 32.32 quotient from
;$D768-$D76F (fraction first, then the whole part).

	.macro	__BEN_MATH_MEM32_IMM32 mem, imm
	.local  @wait
		LDA	mem
		STA	$D770
		LDA	mem + 1
		STA	$D771
		LDA	mem + 2
		STA	$D772
		LDA	mem + 3
		STA	$D773

		LDA	#<(.loword(imm))
		STA	$D774
		LDA	#>(.loword(imm))
		STA	$D775
		LDA	#<(.hiword(imm))
		STA	$D776
		LDA	#>(.hiword(imm))
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait
	.endmacro


	.macro	__BEN_MATH_MEM32_MEM32 mem0, mem1
	.local  @wait
		LDA	mem0
		STA	$D770
		LDA	mem0 + 1
		STA	$D771
		LDA	mem0 + 2
		STA	$D772
		LDA	mem0 + 3
		STA	$D773

		LDA	mem1
		STA	$D774
		LDA	mem1 + 1
		STA	$D775
		LDA	mem1 + 2
		STA	$D776
		LDA	mem1 + 3
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait
	.endmacro


;Load the 32 bit milliHz frequency of the note in .A into dest.
	.macro	__BEN_LDNOTEFREQ dest
		ASL
		TAX
		LDA	valBenNFL0, X
		STA	dest
		LDA	valBenNFL0 + 1, X
		STA	dest + 1
		LDA	valBenNFH0, X
		STA	dest + 2
		LDA	valBenNFH0 + 1, X
		STA	dest + 3
	.endmacro


;Pulses per "quarter note"
valBenPPQN:
	.word		VAL_BEN_DEFPPQNT

;Pulses per "32nd note"
valBenPP32:
	.word		VAL_BEN_DEFPPQNT / 8
valBenPP64:
	.word		VAL_BEN_DEFPPQNT / 16

valBenTmp0:
	.dword		$00000000
valBenTmp1:
	.dword		$00000000
valBenTmp2:
	.dword		$00000000
valBenTmp3:
	.dword		$00000000

;Audio DMA control byte built for the note being started
valBenSmpCtl:
	.byte		$00

valBenLen0:
	.byte		$00
valBenBuf0:
	.repeat	128
	.byte		$00
	.endrepeat

valBenEvB0:
	.byte		$02, $02, $02, $02, $01, $01, $02, $FF

valBenSyB0:
	.byte		$FF, $01, $02, $01, $00, $00, $00, $00
	.byte		$00, $00, $00, $00, $00, $00, $00, $FF

valBenNFL0:
	.word		.loword(8176)		; C -1
	.word		.loword(8662)
	.word		.loword(9177)
	.word		.loword(9723)
	.word		.loword(10301)
	.word		.loword(10913)
	.word		.loword(11562)
	.word		.loword(12250)
	.word		.loword(12978)
	.word		.loword(13750)
	.word		.loword(14568)
	.word		.loword(15434)
	.word		.loword(16352)
	.word		.loword(17324)
	.word		.loword(18354)
	.word		.loword(19445)
	.word		.loword(20602)
	.word		.loword(21827)
	.word		.loword(23125)
	.word		.loword(24500)
	.word		.loword(25957)
	.word		.loword(27500)
	.word		.loword(29135)
	.word		.loword(30868)
	.word		.loword(32703)
	.word		.loword(34648)
	.word		.loword(36708)
	.word		.loword(38891)
	.word		.loword(41203)
	.word		.loword(43654)
	.word		.loword(46249)
	.word		.loword(48999)
	.word		.loword(51913)
	.word		.loword(55000)
	.word		.loword(58270)
	.word		.loword(61735)
	.word		.loword(65406)
	.word		.loword(69296)
	.word		.loword(73416)
	.word		.loword(77782)
	.word		.loword(82407)
	.word		.loword(87307)
	.word		.loword(92499)
	.word		.loword(97999)
	.word		.loword(103826)
	.word		.loword(110000)
	.word		.loword(116541)
	.word		.loword(123471)
	.word		.loword(130813)
	.word		.loword(138591)
	.word		.loword(146832)
	.word		.loword(155563)
	.word		.loword(164814)
	.word		.loword(174614)
	.word		.loword(184997)
	.word		.loword(195998)
	.word		.loword(207652)
	.word		.loword(220000)
	.word		.loword(233082)
	.word		.loword(246942)
	.word		.loword(261626)
	.word		.loword(277183)
	.word		.loword(293665)
	.word		.loword(311127)
	.word		.loword(329628)
	.word		.loword(349228)
	.word		.loword(369994)
	.word		.loword(391995)
	.word		.loword(415305)
	.word		.loword(440000)
	.word		.loword(466164)
	.word		.loword(493883)
	.word		.loword(523251)
	.word		.loword(554365)
	.word		.loword(587330)
	.word		.loword(622254)
	.word		.loword(659255)
	.word		.loword(698456)
	.word		.loword(739989)
	.word		.loword(783991)
	.word		.loword(830609)
	.word		.loword(880000)
	.word		.loword(932328)
	.word		.loword(987767)
	.word		.loword(1046502)
	.word		.loword(1108731)
	.word		.loword(1174659)
	.word		.loword(1244508)
	.word		.loword(1318510)
	.word		.loword(1396913)
	.word		.loword(1479978)
	.word		.loword(1567982)
	.word		.loword(1661219)
	.word		.loword(1760000)
	.word		.loword(1864655)
	.word		.loword(1975533)
	.word		.loword(2093005)
	.word		.loword(2217461)
	.word		.loword(2349318)
	.word		.loword(2489016)
	.word		.loword(2637020)
	.word		.loword(2793826)
	.word		.loword(2959955)
	.word		.loword(3135963)
	.word		.loword(3322438)
	.word		.loword(3520000)
	.word		.loword(3729310)		;A# 7

valBenNFH0:
	.word		.hiword(8176)
	.word		.hiword(8662)
	.word		.hiword(9177)
	.word		.hiword(9723)
	.word		.hiword(10301)
	.word		.hiword(10913)
	.word		.hiword(11562)
	.word		.hiword(12250)
	.word		.hiword(12978)
	.word		.hiword(13750)
	.word		.hiword(14568)
	.word		.hiword(15434)
	.word		.hiword(16352)
	.word		.hiword(17324)
	.word		.hiword(18354)
	.word		.hiword(19445)
	.word		.hiword(20602)
	.word		.hiword(21827)
	.word		.hiword(23125)
	.word		.hiword(24500)
	.word		.hiword(25957)
	.word		.hiword(27500)
	.word		.hiword(29135)
	.word		.hiword(30868)
	.word		.hiword(32703)
	.word		.hiword(34648)
	.word		.hiword(36708)
	.word		.hiword(38891)
	.word		.hiword(41203)
	.word		.hiword(43654)
	.word		.hiword(46249)
	.word		.hiword(48999)
	.word		.hiword(51913)
	.word		.hiword(55000)
	.word		.hiword(58270)
	.word		.hiword(61735)
	.word		.hiword(65406)
	.word		.hiword(69296)
	.word		.hiword(73416)
	.word		.hiword(77782)
	.word		.hiword(82407)
	.word		.hiword(87307)
	.word		.hiword(92499)
	.word		.hiword(97999)
	.word		.hiword(103826)
	.word		.hiword(110000)
	.word		.hiword(116541)
	.word		.hiword(123471)
	.word		.hiword(130813)
	.word		.hiword(138591)
	.word		.hiword(146832)
	.word		.hiword(155563)
	.word		.hiword(164814)
	.word		.hiword(174614)
	.word		.hiword(184997)
	.word		.hiword(195998)
	.word		.hiword(207652)
	.word		.hiword(220000)
	.word		.hiword(233082)
	.word		.hiword(246942)
	.word		.hiword(261626)
	.word		.hiword(277183)
	.word		.hiword(293665)
	.word		.hiword(311127)
	.word		.hiword(329628)
	.word		.hiword(349228)
	.word		.hiword(369994)
	.word		.hiword(391995)
	.word		.hiword(415305)
	.word		.hiword(440000)
	.word		.hiword(466164)
	.word		.hiword(493883)
	.word		.hiword(523251)
	.word		.hiword(554365)
	.word		.hiword(587330)
	.word		.hiword(622254)
	.word		.hiword(659255)
	.word		.hiword(698456)
	.word		.hiword(739989)
	.word		.hiword(783991)
	.word		.hiword(830609)
	.word		.hiword(880000)
	.word		.hiword(932328)
	.word		.hiword(987767)
	.word		.hiword(1046502)
	.word		.hiword(1108731)
	.word		.hiword(1174659)
	.word		.hiword(1244508)
	.word		.hiword(1318510)
	.word		.hiword(1396913)
	.word		.hiword(1479978)
	.word		.hiword(1567982)
	.word		.hiword(1661219)
	.word		.hiword(1760000)
	.word		.hiword(1864655)
	.word		.hiword(1975533)
	.word		.hiword(2093005)
	.word		.hiword(2217461)
	.word		.hiword(2349318)
	.word		.hiword(2489016)
	.word		.hiword(2637020)
	.word		.hiword(2793826)
	.word		.hiword(2959955)
	.word		.hiword(3135963)
	.word		.hiword(3322438)
	.word		.hiword(3520000)
	.word		.hiword(3729310)


valBenSBA0:
	.word		$D400
	.word		$D407
	.word		$D40E
	.word		$D420
	.word		$D427
	.word		$D42E
	.word		$D440
	.word		$D447
	.word		$D44E
	.word		$D460
	.word		$D467
	.word		$D46E


valBenSFq0:
	.repeat	(VAL_BEN_MAXMIDIN + 1)
	.word		$0000
	.endrepeat

recBenVPc0:
	.repeat	64 * .sizeof(BEN_VPCH_REF)
	.byte		$00
	.endrepeat

idxBenVPc0:
	.repeat	64, I
	.word		recBenVPc0 + ( .sizeof(BEN_VPCH_REF) * I )
	.endrepeat

recBenSCh0:
	.repeat	12 * .sizeof(BEN_SCHN_DATA)
	.byte		$00
	.endrepeat

idxBenSCh0:
	.repeat	12, I
	.word		recBenSCh0 + ( .sizeof(BEN_SCHN_DATA) * I )
	.endrepeat


recBenSPc0:
	.repeat	32 * .sizeof(BEN_SPCH_REF)
	.byte		$00
	.endrepeat

idxBenSPc0:
	.repeat	32, I
	.word		recBenSPc0 + ( .sizeof(BEN_SPCH_REF) * I )
	.endrepeat


;Which output each DAC channel is wired to, 0 = left, 1 = right.
;
;The hardware is L, L, R, R.  The Amiga convention would be L, R, R, L,
;and the "other side" volume at $D71C is how that gets corrected.  Keep
;this a table rather than arithmetic - the device config chunk is meant
;to set it.
valBenDSid0:
	.byte	$00, $00, $01, $01

;Pan each DAC channel powers up with, 0 left, 64 centre, 127 right.
;
;Centre is the General MIDI default and makes the L, L, R, R wiring
;invisible.  For Amiga style hard panning - L, R, R, L, which is what
;the "other side" volume was always used to fake - make this
;
;	.byte	$00, $7F, $7F, $00
;
;The device config chunk is meant to own this eventually.
valBenDPan0:
	.byte	$40, $40, $40, $40

;Quarter sine, 0 to 127 in, 0 to 127 out:
;
;	valBenSinT0[i] = round(127 * sin(i * pi / 254))
;
;This makes the pan constant power instead of a linear crossfade, so a
;sweep no longer dips about 3dB as it crosses centre.  Because
;cos(x) = sin(127 - x) the one table does both sides, and it sits in
;front of the multiply that was already there - no extra arithmetic.
valBenSinT0:
	.byte	  0,   2,   3,   5,   6,   8,   9,  11
	.byte	 13,  14,  16,  17,  19,  20,  22,  23
	.byte	 25,  27,  28,  30,  31,  33,  34,  36
	.byte	 37,  39,  40,  42,  43,  45,  46,  48
	.byte	 49,  50,  52,  53,  55,  56,  58,  59
	.byte	 60,  62,  63,  64,  66,  67,  68,  70
	.byte	 71,  72,  74,  75,  76,  77,  79,  80
	.byte	 81,  82,  83,  85,  86,  87,  88,  89
	.byte	 90,  91,  93,  94,  95,  96,  97,  98
	.byte	 99, 100, 101, 102, 103, 103, 104, 105
	.byte	106, 107, 108, 109, 109, 110, 111, 112
	.byte	113, 113, 114, 115, 115, 116, 117, 117
	.byte	118, 118, 119, 119, 120, 120, 121, 121
	.byte	122, 122, 123, 123, 124, 124, 124, 125
	.byte	125, 125, 125, 126, 126, 126, 126, 126
	.byte	127, 127, 127, 127, 127, 127, 127, 127

recBenDCh0:
	.repeat	4 * .sizeof(BEN_DCHN_DATA)
	.byte		$00
	.endrepeat

idxBenDCh0:
	.repeat	4, I
	.word		recBenDCh0 + ( .sizeof(BEN_DCHN_DATA) * I )
	.endrepeat


recBenSIDG:
	.tag	BEN_SIDC_GHOST


valBenDbg0:
	.byte	$00


;-----------------------------------------------------------
benitoInit:
;-----------------------------------------------------------
		JSR	_benitoCalcSIDFreq

		JSR	_benitoInitSIDs

		JSR	_benitoInitDACs

		JSR	_benitoInitPB

		RTS


;-----------------------------------------------------------
benitoStop:
;-----------------------------------------------------------
		JSR	_benitoInitSIDs

;	Silence the four audio DMA channels as well
		LDA	#$00
		STA	$D720
		STA	$D730
		STA	$D740
		STA	$D750

		RTS


;-----------------------------------------------------------
benitoEvent:
;-----------------------------------------------------------
;@halt:
;		INC	$D020
;		JMP	@halt

		LDA	valBenBuf0
		AND	#$F0

		CMP	#$80
		BNE	@tstnoteon

@noteoff:
		JSR	_benitoNoteOff
		RTS

@tstnoteon:
		CMP	#$90
		BNE	@tstcntrlr

		LDA	valBenBuf0 + 2
		BEQ	@noteoff

		JSR	_benitoNoteOn
		RTS

@tstcntrlr:
		CMP	#$B0
		BNE	@tstprogram

		JSR	_benitoCCChange
		RTS

@tstprogram:
		CMP	#$C0
		BNE	@exit

		JSR	_benitoPrgChange

@exit:
		RTS


;-----------------------------------------------------------
benitoPulse:
;-----------------------------------------------------------
		LDX	#$00
@loop0:
		TXA
		ASL
		TAY

		LDA	idxBenSCh0, Y
		STA	ptrBenitoA32
		LDA	idxBenSCh0 + 1, Y
		STA	ptrBenitoA32 + 1

		LDY #BEN_SCHN_DATA::key
		LDA	(ptrBenitoA32), Y

		CMP	#$FF
		LBEQ	@next0

		PHX

		LDY #BEN_SCHN_DATA::curp
		SEC
		LDA	(ptrBenitoA32), Y
		SBC	#$01
		STA	(ptrBenitoA32), Y
		STA	valBenTmp0
		INY
		LDA	(ptrBenitoA32), Y
		SBC	#$00
		STA	(ptrBenitoA32), Y

		ORA	valBenTmp0

		BNE	@skip0

		LDY #BEN_SCHN_DATA::curp
		LDA	valBenPP64
		STA	(ptrBenitoA32), Y
		INY
		LDA	valBenPP64 + 1
		STA	(ptrBenitoA32), Y

		LDA	#$FF
		LDX	#.sizeof(BEN_SIDC_GHOST) - 1
@loop1:
		STA	recBenSIDG, X
		DEX
		BPL	@loop1

		LDA	#$00
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		PLX
		PHX

		TXA
		JSR	_benitoGetSIDBase

		LDY #BEN_SCHN_DATA::vpptr
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 2
		INY
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 3

		LDY	#BEN_VPCH_REF::type
		LDA	(ptrBenitoA32 + 2), Y
		CMP	#$10
		BNE	@skip0

		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@readwav

		JMP	@skip0

@readwav:
		JSR	_benitoProcPWav

		LDA	recBenSIDG + BEN_SIDC_GHOST::wmsk
		BEQ	@skip0

;	Keep the shadow in step with the wavetable
		LDY	#BEN_SCHN_DATA::gate
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	(ptrBenitoA32), Y

		LDA	recBenSIDG + BEN_SIDC_GHOST::base
		STA	ptrBenitoA32
		LDA	recBenSIDG + BEN_SIDC_GHOST::base + 1
		STA	ptrBenitoA32 + 1

		LDY	#$04
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	(ptrBenitoA32), Y

		STA	valBenDbg0

@skip0:
		PLX

@next0:
		INX
		CPX	#$0C
		LBNE	@loop0

		RTS


;-----------------------------------------------------------
benitoClearPB:
;-----------------------------------------------------------
		JSR	_benitoInitPB

		RTS

;-----------------------------------------------------------
benitoAcceptPBPage:
;-----------------------------------------------------------
		LDY	#$00
		LDA	(ptrBenitoPBDes16), Y
		CMP	#$10
		LBEQ	@tstcore

		CMP	#$20
		BEQ	@tstsamp

@fail:
		SEC
		RTS

@tstsamp:
		TAZ

		INY
		LDA	(ptrBenitoPBDes16), Y
		AND	#$1F

		ASL
		TAX
		LDA	idxBenSPc0, X
		STA	ptrBenitoA32
		LDA	idxBenSPc0 + 1, X
		STA	ptrBenitoA32 + 1

		INY
		LDA	(ptrBenitoPBDes16), Y
		LBEQ	@valscore

		CMP	#$01
		BEQ	@valsdat

		JMP	@fail


@valsdat:
		LDZ	#BEN_SPCH_REF::ssiz + 1
		LDY	#BEN_PBHD_DESC::sizeBE
		LDA	(ptrBenitoPBDes16), Y
		STA	(ptrBenitoA32), Z
		INY
		DEZ
		LDA	(ptrBenitoPBDes16), Y
		STA	(ptrBenitoA32), Z

		LDZ	#BEN_SPCH_REF::psmp

		LDA	ptrBenitoPBDat32
		STA	ptrBenitoB32
		STA	(ptrBenitoA32), Z
		INZ
		LDA	ptrBenitoPBDat32 + 1
		STA	ptrBenitoB32 + 1
		STA	(ptrBenitoA32), Z
		INZ
		LDA	ptrBenitoPBDat32 + 2
		STA	ptrBenitoB32 + 2
		STA	(ptrBenitoA32), Z

		LDA	#$00
		STA	ptrBenitoB32 + 3

		LDY	#BEN_PBHD_DESC::sizeBE + 1

		CLC
		LDA	(ptrBenitoPBDes16), Y
		STA	valBenTmp0
		ADC	ptrBenitoPBDat32
		STA	ptrBenitoPBDat32
		DEY
		LDA	(ptrBenitoPBDes16), Y
		STA	valBenTmp0 + 1
		ADC	ptrBenitoPBDat32 + 1
		STA	ptrBenitoPBDat32 + 1
		LDA	#$00
		ADC	ptrBenitoPBDat32 + 2
		STA	ptrBenitoPBDat32 + 2
		LDA	#$00
		ADC	ptrBenitoPBDat32 + 3
		STA	ptrBenitoPBDat32 + 3


;		LDZ	#$00
;@loop4:
;		NOP
;		LDA	(ptrBenitoB32), Z
;		STA	valBenTmp0 + 2
;		INZ
;		NOP
;		LDA	(ptrBenitoB32), Z
;		STA	valBenTmp0 + 3
;
;		DEZ
;		LDA	valBenTmp0 + 3
;		NOP
;		STA	(ptrBenitoB32), Z
;		INZ
;		LDA	valBenTmp0 + 2
;		NOP
;		STA	(ptrBenitoB32), Z
;		INZ
;
;		BEQ	@nextpg4
;
;@next4:
;		SEC
;		LDA	valBenTmp0
;		SBC	#$01
;		STA	valBenTmp0
;		LDA	valBenTmp0 + 1
;		SBC	#$00
;		STA	valBenTmp0 + 1
;
;		ORA	 valBenTmp0
;		BNE	@loop4

		JMP	@accept

;@nextpg4:
;		CLC
;		LDA	ptrBenitoB32
;		ADC	#$00
;		STA	ptrBenitoB32
;		LDA	ptrBenitoB32 + 1
;		ADC	#$01
;		STA	ptrBenitoB32 + 1
;		LDA	ptrBenitoB32 + 2
;		ADC	#$00
;		STA	ptrBenitoB32 + 2
;		LDA	ptrBenitoB32 + 3
;		ADC	#$00
;		STA	ptrBenitoB32 + 3
;
;		JMP	@next4

@valscore:
		INY
		LDA	(ptrBenitoPBDes16), Y
		CMP	#>.sizeof(BEN_SPCH_CORE)
		LBNE	@fail

		INY
		LDA	(ptrBenitoPBDes16), Y
		CMP	#<.sizeof(BEN_SPCH_CORE)
		LBNE	@fail

		LDY	#BEN_SPCH_REF::type
		TZA
		STA	(ptrBenitoA32), Y

;		LDY	#BEN_SPCH_REF::core
;		INY

;		meta	.res	8
;		key		.byte
;		srate	.word
;		bdpth	.byte
;		lstrt	.word
;		llen	.word

		LDX	#08
		LDZ	#$00
@loop2:
		INY

		NOP
		LDA	(ptrBenitoPBDat32), Z
		INZ

		STA	(ptrBenitoA32), Y

		DEX
		BPL	@loop2

;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020

		INY
		INZ
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		DEZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		INZ
		INZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		INZ
		INZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		DEZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		INZ
		INZ
		INZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

		DEZ
		INY
		NOP
		LDA	(ptrBenitoPBDat32), Z
		STA	(ptrBenitoA32), Y

;		ssiz	.word
;		psmp	.res	3

		LDX	#04
		LDA	#$00
@loop3:
		INY
		STA	(ptrBenitoA32), Y

		DEX
		BPL	@loop3


		JMP	@accept


@tstcore:
		TAZ

		INY
		LDA	(ptrBenitoPBDes16), Y
		AND	#$3F

		ASL
		TAX
		LDA	idxBenVPc0, X
		STA	ptrBenitoA32
		LDA	idxBenVPc0 + 1, X
		STA	ptrBenitoA32 + 1

		INY
		LDA	(ptrBenitoPBDes16), Y
		BEQ	@valcore

		CMP	#$01
		BEQ	@valwav

		CMP	#$02
		BEQ	@valpls

		JMP	@fail

@valwav:
		LDZ	#BEN_VPCH_REF::wsiz
		JMP	@valdata

@valpls:
		LDZ	#BEN_VPCH_REF::psiz

@valdata:
		LDY	#BEN_PBHD_DESC::sizeBE
		LDA	(ptrBenitoPBDes16), Y
		LBNE	@fail

		INY
		LDA	(ptrBenitoPBDes16), Y
		AND	#$01
		LBNE	@fail

		JMP	@acceptdata

@valcore:
		INY
		LDA	(ptrBenitoPBDes16), Y
		CMP	#>.sizeof(BEN_VPCH_CORE)
		LBNE	@fail

		INY
		LDA	(ptrBenitoPBDes16), Y
		CMP	#<.sizeof(BEN_VPCH_CORE)
		LBNE	@fail


		LDY	#$00
		TZA
		STA	(ptrBenitoA32), Y

		LDX	#.sizeof(BEN_VPCH_CORE) - 1
		LDZ	#$00
@loop0:
		INY

		NOP
		LDA	(ptrBenitoPBDat32), Z
		INZ

		STA	(ptrBenitoA32), Y

		DEX
		BPL	@loop0

		LDX	#$07
		LDA	#$00
@loop1:
		INY
		STA	(ptrBenitoA32), Y

		DEX
		BPL	@loop1

		JMP	@accept

@acceptdata:
		LDA	(ptrBenitoPBDes16), Y
		LSR
		STA	(ptrBenitoA32), Z
		INZ
		LDA	ptrBenitoPBDat32
		STA	(ptrBenitoA32), Z
		INZ
		LDA	ptrBenitoPBDat32 + 1
		STA	(ptrBenitoA32), Z
		INZ
		LDA	ptrBenitoPBDat32 + 2
		STA	(ptrBenitoA32), Z

		LDY	#BEN_PBHD_DESC::sizeBE + 1

		CLC
		LDA	(ptrBenitoPBDes16), Y
		ADC	ptrBenitoPBDat32
		STA	ptrBenitoPBDat32
		DEY
		LDA	(ptrBenitoPBDes16), Y
		ADC	ptrBenitoPBDat32 + 1
		STA	ptrBenitoPBDat32 + 1
		LDA	#$00
		ADC	ptrBenitoPBDat32 + 2
		STA	ptrBenitoPBDat32 + 2
		LDA	#$00
		ADC	ptrBenitoPBDat32 + 3
		STA	ptrBenitoPBDat32 + 3

@accept:
		CLC
		RTS


;===========================================================
;===========================================================
;===========================================================


;-----------------------------------------------------------
_benitoInitPB:
;-----------------------------------------------------------
;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020

		LDA	idxBenVPc0
		STA	ptrBenitoA32
		LDA	idxBenVPc0 + 1
		STA	ptrBenitoA32 + 1

		LDX	#$00
@loop0:
		LDA	#$00
		LDY	#.sizeof(BEN_VPCH_REF) - 1
@loop1:
		STA	(ptrBenitoA32), Y
		DEY
		BPL	@loop1

		CLC
		LDA	ptrBenitoA32
		ADC	#<.sizeof(BEN_VPCH_REF)
		STA	ptrBenitoA32
		LDA	ptrBenitoA32 + 1
		ADC	#>.sizeof(BEN_VPCH_REF)
		STA	ptrBenitoA32 + 1

		INX
		CPX	#$40
		BNE	@loop0


		LDA	idxBenSPc0
		STA	ptrBenitoA32
		LDA	idxBenSPc0 + 1
		STA	ptrBenitoA32 + 1

		LDX	#$00
@loop2:
		LDA	#$00
		LDY	#.sizeof(BEN_SPCH_REF) - 1
@loop3:
		STA	(ptrBenitoA32), Y
		DEY
		BPL	@loop3

		CLC
		LDA	ptrBenitoA32
		ADC	#<.sizeof(BEN_SPCH_REF)
		STA	ptrBenitoA32
		LDA	ptrBenitoA32 + 1
		ADC	#>.sizeof(BEN_SPCH_REF)
		STA	ptrBenitoA32 + 1

		INX
		CPX	#$20
		BNE	@loop2


		RTS


;-----------------------------------------------------------
_benitoCCChange:
;-----------------------------------------------------------
		LDA	valBenBuf0
		AND	#$0F
		CMP	#$0C
		BCS	@dac

;	SID voice channels.  Only the filter cutoff, and only on the first
;	chip - the SID side needs its stereo routing sorted out before this
;	is worth extending.
		CMP	#$00
		BNE	@exit

		LDA	valBenBuf0 + 1
		CMP	#$4A
		BNE	@exit

		LDA	#$00
		STA	$D415

		LDA	valBenBuf0 + 2
		ASL
		STA	$D416

@exit:
		RTS

@dac:
		SEC
		SBC	#$0C
		TAX

		LDA	valBenBuf0 + 1
		CMP	#$07
		BEQ	@vol

		CMP	#$0A
		BNE	@exit

;	CC 10, pan
		LDY	#BEN_DCHN_DATA::pan
		JMP	@store

@vol:
;	CC 7, channel volume
		LDY	#BEN_DCHN_DATA::vol

@store:
		PHY

		TXA
		ASL
		TAY
		LDA	idxBenDCh0, Y
		STA	ptrBenitoA32
		LDA	idxBenDCh0 + 1, Y
		STA	ptrBenitoA32 + 1

		PLY

		LDA	valBenBuf0 + 2
		STA	(ptrBenitoA32), Y

		TXA
		JSR	_benitoSetDACLvl

;		LDA	valBenBuf0 + 2
;		ASL
;		STA	$D402
;		STA	$D403

;		STA	$D020

		RTS


;-----------------------------------------------------------
_benitoPrgChange:
;-----------------------------------------------------------
		LDA	valBenBuf0
		AND	#$0F

		CMP	#$0C
		BCS	@tstdacs

		ASL
		TAX
		LDA	idxBenSCh0, X
		STA	ptrBenitoA32
		LDA	idxBenSCh0 + 1, X
		STA	ptrBenitoA32 + 1

		LDA	valBenBuf0 + 1
		AND	#$3F

		ASL
		TAX
		LDY	#BEN_SCHN_DATA::vpptr
		LDA	idxBenVPc0, X
;		STA	ptrBenitoA32 + 2
		STA	(ptrBenitoA32), Y
		INY
		LDA	idxBenVPc0 + 1, X
;		STA	ptrBenitoA32 + 3
		STA	(ptrBenitoA32), Y

		RTS

@tstdacs:
		SEC
		SBC	#$0C

		ASL
		TAX

;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020

		LDA	idxBenDCh0, X
		STA	ptrBenitoA32
		LDA	idxBenDCh0 + 1, X
		STA	ptrBenitoA32 + 1

		LDA	valBenBuf0 + 1
		AND	#$1F

		LDY	#BEN_DCHN_DATA::idx
		STA (ptrBenitoA32), Y

		ASL
		TAX

		LDY	#BEN_DCHN_DATA::spptr
;		INY
		LDA	idxBenSPc0, X
;		STA	ptrBenitoA32 + 2
		STA	(ptrBenitoA32), Y
		INY
		LDA	idxBenSPc0 + 1, X
;		STA	ptrBenitoA32 + 3
		STA	(ptrBenitoA32), Y

		RTS


;-----------------------------------------------------------
_benitoGetSIDBase:
;-----------------------------------------------------------
		CMP	#$0C
		BCS	@fail

		ASL
		TAX

		LDA	valBenSBA0, X
		STA	recBenSIDG + BEN_SIDC_GHOST::base
		LDA	valBenSBA0 + 1, X
		STA	recBenSIDG + BEN_SIDC_GHOST::base + 1

@exit:
		CLC
		RTS

@fail:
		SEC
		RTS


;-----------------------------------------------------------
_benitoProcPWav:
;-----------------------------------------------------------
;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020

		LDY	#BEN_VPCH_REF::wtbl
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 2
		LDA	#$00
		STA	ptrBenitoB32 + 3

		LDY	#BEN_SCHN_DATA::wvti
		LDA	(ptrBenitoA32), Y
		PHA
		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0
		PLA
		CMP	valBenTmp0
		BCS	@skipwav

		ASL
		TAZ

		NOP
		LDA	(ptrBenitoB32), Z

;NULL command?
		BNE	@tstdly

@donewav:
		LDY	#BEN_SCHN_DATA::wvti
		LDA	(ptrBenitoA32), Y
		TAX
		INX
		TXA
		STA	(ptrBenitoA32), Y
		INY
		LDA	#$00
		STA	(ptrBenitoA32), Y

@skipwav:
		RTS

@tstdly:
;delay
		CMP	#$10
		BCS	@tstinaud

		SEC
		SBC	#$10
		STA	valBenTmp0

		LDY	#BEN_SCHN_DATA::wvtc
		LDA	(ptrBenitoA32), Y

		CMP	valBenTmp0
		BCS	@donewav

		TAX
		INX
		TXA
		STA	(ptrBenitoA32), Y
		JMP	@skipwav

@tstinaud:
		CMP	#$E0
		BCC	@wavmask

;inaudible
		CMP	#$F0
		BCS	@tstwfx

		LDA	#$00
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		JMP	@donewav

@tstwfx:
		CMP	#$FF
		BNE	@wavmask

;jump
		INZ
		NOP
		LDA	(ptrBenitoB32), Z

		LDY	#BEN_SCHN_DATA::wvti
		STA	(ptrBenitoA32), Y
		INY
		LDA	#$00
		STA	(ptrBenitoA32), Y

		JMP	@skipwav

@wavmask:
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		JMP	@donewav


;-----------------------------------------------------------
_benitoCalcSmpCtrl:
;-----------------------------------------------------------
;	Build the audio DMA control byte for the sample patch at
;	ptrBenitoA32 + 2 into valBenSmpCtl.
;
;	Carry set if the patch cannot be played at all.

		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::bdpth
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0

		AND	#VAL_BEN_ADCTL_BITS
		CMP	#VAL_BEN_ADCTL_8BIT
		BCS	@depthok

;	4 bit sample, which this synth does not support
		SEC
		RTS

@depthok:
		ORA	#VAL_BEN_ADCTL_EN
		STA	valBenSmpCtl

;	The control bit means UNsigned while the patch flags the
;	opposite sense, so a clear patch flag sets the bit.
		LDA	valBenTmp0
		AND	#VAL_BEN_SDPTH_SGN
		BNE	@signed

		LDA	valBenSmpCtl
		ORA	#VAL_BEN_ADCTL_USGN
		STA	valBenSmpCtl

@signed:
;	Loop whenever the patch gives a loop length
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::llen
		LDA	(ptrBenitoA32 + 2), Y
		INY
		ORA	(ptrBenitoA32 + 2), Y
		BEQ	@exit

		LDA	valBenSmpCtl
		ORA	#VAL_BEN_ADCTL_LOOP
		STA	valBenSmpCtl

@exit:
		CLC
		RTS


;-----------------------------------------------------------
_benitoCalcSmpRate:
;-----------------------------------------------------------
;	Work out the audio DMA rate for the note in valBenBuf0 + 1
;	played from the sample patch at ptrBenitoA32 + 2.
;
;	A sample played at its own native rate needs
;
;		rate = srate * 2^24 / 40500000
;
;	and a note away from the patch's root key scales that by the
;	ratio of the two note frequencies, so
;
;		rate = srate * K * NF[note] / NF[key]
;
;	Result in valBenTmp3, 24 bits used.

;	R0 = srate * K
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::srate
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		__BEN_MATH_MEM32_IMM32	valBenTmp0, VAL_BEN_M65RATEK

;	K is 0.32, so the product is R0 * 2^32.  Keep the 16.16
;	window of it - that leaves plenty of headroom for the
;	second multiply below.
		LDA	$D77A
		STA	valBenTmp1
		LDA	$D77B
		STA	valBenTmp1 + 1
		LDA	$D77C
		STA	valBenTmp1 + 2
		LDA	$D77D
		STA	valBenTmp1 + 3

;	NF[note]
		LDA	valBenBuf0 + 1
		CMP	#(VAL_BEN_MAXMIDIN + 1)
		BCC	@note0

		LDA	#VAL_BEN_DEFSKEY

@note0:
		__BEN_LDNOTEFREQ	valBenTmp0

;	NF[key].  Zero means the patch never had a root key set.
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::key
		LDA	(ptrBenitoA32 + 2), Y
		BEQ	@defkey

		CMP	#(VAL_BEN_MAXMIDIN + 1)
		BCC	@key0

@defkey:
		LDA	#VAL_BEN_DEFSKEY

@key0:
		__BEN_LDNOTEFREQ	valBenTmp2

;	ratio = NF[note] / NF[key], as the 16.16 window of the
;	32.32 quotient
		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp2

		LDA	$D76A
		STA	valBenTmp2
		LDA	$D76B
		STA	valBenTmp2 + 1
		LDA	$D76C
		STA	valBenTmp2 + 2
		LDA	$D76D
		STA	valBenTmp2 + 3

;	rate = R0 * ratio.  Both are 16.16, so the product is
;	rate * 2^32 - take bytes 4 to 6.
		__BEN_MATH_MEM32_MEM32	valBenTmp1, valBenTmp2

;	Saturate rather than wrap if the note ran off the top
		LDA	$D77F
		BNE	@sat

		LDA	$D77C
		STA	valBenTmp3
		LDA	$D77D
		STA	valBenTmp3 + 1
		LDA	$D77E
		STA	valBenTmp3 + 2

;	Round rather than truncate.  A rate LSB is worth the most
;	cents when the rate is small, so this halves the worst case
;	pitch error at low playback rates.  Carrying out of byte 2
;	means it wrapped, so that falls through to saturation.
		LDA	$D77B
		BPL	@tst16

		INC	valBenTmp3
		BNE	@tst16
		INC	valBenTmp3 + 1
		BNE	@tst16
		INC	valBenTmp3 + 2
		BNE	@tst16

@sat:
		LDA	#$FF
		STA	valBenTmp3
		STA	valBenTmp3 + 1
		STA	valBenTmp3 + 2

		RTS

@tst16:
;	The audio DMA steps the play pointer in BYTES, not samples -
;	the end address at $D727/$D728 is a byte address and the
;	pointer at $D72A-$D72C is compared against it.  So two bytes
;	per sample needs twice the rate.
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::bdpth
		LDA	(ptrBenitoA32 + 2), Y
		AND	#VAL_BEN_ADCTL_BITS
		CMP	#VAL_BEN_ADCTL_16BIT
		BNE	@exit

		ASL	valBenTmp3
		ROL	valBenTmp3 + 1
		ROL	valBenTmp3 + 2
		BCS	@sat

@exit:
		RTS


;-----------------------------------------------------------
_benitoNoteOn:
;-----------------------------------------------------------
		LDA	valBenBuf0 + 1
		CMP	#(VAL_BEN_MAXMIDIN + 1)
		BCC	@start

		RTS

@start:
		PHA


		LDA	valBenBuf0
		AND	#$0F
		CMP	#$0C
		LBCC	@tstvpch

		SEC
		SBC	#$0C

;		BEQ	@cont1
;		PLA
;		RTS
;
;@cont1:
		PHA

		ASL
		TAX
		LDA	idxBenDCh0, X
		STA	ptrBenitoA32
		LDA	idxBenDCh0 + 1, X
		STA	ptrBenitoA32 + 1

		LDY	#BEN_DCHN_DATA::spptr
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 2
		INY
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 3


;	Work out the playback rate for this note from the patch's
;	root key and native sample rate.
		JSR	_benitoCalcSmpRate

;	Build the control byte before touching the hardware, so an
;	unsupported patch leaves the channel exactly as it was.
		JSR	_benitoCalcSmpCtrl
		LBCS	@drop

		PLA
		ASL
		ASL
		ASL
		ASL
		TAX

		LDA	#$00
		STA	$D720, X

;	Rate
		LDA	valBenTmp3
		STA	$D724, X
		LDA	valBenTmp3 + 1
		STA	$D725, X
		LDA	valBenTmp3 + 2
		STA	$D726, X

;	Play offset is always the top of the sample.  valBenTmp0 is
;	the sample base from here on.
		LDY	#BEN_SPCH_REF::psmp
		LDA	(ptrBenitoA32 + 2), Y
		STA	$D72A, X
		STA	valBenTmp0
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	$D72B, X
		STA	valBenTmp0 + 1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	$D72C, X
		STA	valBenTmp0 + 2

;	The start address is where the channel restarts from when it
;	hits the end, so for a looping patch it is the loop point
;	rather than the top of the sample.  valBenTmp1 is start,
;	valBenTmp2 is end.
		LDA	valBenSmpCtl
		AND	#VAL_BEN_ADCTL_LOOP
		BEQ	@noloop

;	start = psmp + lstrt,  end = start + llen
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::lstrt
		CLC
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp0
		STA	valBenTmp1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp0 + 1
		STA	valBenTmp1 + 1
		LDA	valBenTmp0 + 2
		ADC	#$00
		STA	valBenTmp1 + 2

		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::llen
		CLC
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp1
		STA	valBenTmp2
		INY
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp1 + 1
		STA	valBenTmp2 + 1

		JMP	@setaddr

@noloop:
;	start = psmp,  end = psmp + ssiz
		LDA	valBenTmp0
		STA	valBenTmp1
		LDA	valBenTmp0 + 1
		STA	valBenTmp1 + 1
		LDA	valBenTmp0 + 2
		STA	valBenTmp1 + 2

		LDY	#BEN_SPCH_REF::ssiz
		CLC
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp0
		STA	valBenTmp2
		INY
		LDA	(ptrBenitoA32 + 2), Y
		ADC	valBenTmp0 + 1
		STA	valBenTmp2 + 1

@setaddr:
;	Sample start
		LDA	valBenTmp1
		STA	$D721, X
		LDA	valBenTmp1 + 1
		STA	$D722, X
		LDA	valBenTmp1 + 2
		STA	$D723, X

;	Sample end
		LDA	valBenTmp2
		STA	$D727, X
		LDA	valBenTmp2 + 1
		STA	$D728, X

@finish:
;	Volume and pan.  .X is the channel times 16 here, and
;	_benitoSetDACLvl leaves it that way for the enable below.
		TXA
		LSR
		LSR
		LSR
		LSR
		JSR	_benitoSetDACLvl

;	Enable the channel last, once it is fully described
		LDA	valBenSmpCtl
		STA	$D720, X

;		TXA
;		LSR
;		LSR
;		LSR
;		LSR
;		TAX
;
;		LDA	#$00
;		STA	$D71C, X

		PLA
		RTS

@drop:
;	Unsupported patch - drop the note, channel untouched
		PLA
		PLA
		RTS

@tstvpch:
		LDA	#$00
		LDX	#.sizeof(BEN_SIDC_GHOST) - 1
@loop0:
		STA	recBenSIDG, X
		DEX
		BPL	@loop0

		LDA	valBenBuf0 + 1
		ASL
		TAX

		PLA
		STA	recBenSIDG + BEN_SIDC_GHOST::key

		LDA	valBenSFq0, X
		STA	recBenSIDG + BEN_SIDC_GHOST::freq

		LDA	valBenSFq0 + 1, X
		STA	recBenSIDG + BEN_SIDC_GHOST::freq + 1

		LDA	valBenBuf0
		AND	#$0F

		STA	valBenTmp0
		JSR	_benitoGetSIDBase
		BCC	@initNote

@exit:
		RTS

@initNote:
		LDA	valBenTmp0
		ASL
		TAX

		LDA	idxBenSCh0, X
		STA	ptrBenitoA32
		LDA	idxBenSCh0 + 1, X
		STA	ptrBenitoA32 + 1

		LDY #BEN_SCHN_DATA::key
		LDA	recBenSIDG + BEN_SIDC_GHOST::key
		STA	(ptrBenitoA32), Y

		LDY	#BEN_SCHN_DATA::curp
		LDA	valBenPP64
		STA	(ptrBenitoA32), Y
		LDA	valBenPP64 + 1
		INY
		STA	(ptrBenitoA32), Y

		LDY #BEN_SCHN_DATA::vpptr
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 2
		INY
		LDA	(ptrBenitoA32), Y
		STA	ptrBenitoA32 + 3

		LDA	ptrBenitoA32 + 2
		ORA	ptrBenitoA32 + 3

		BNE	@readpatch

@defpatch:
		LDA	#$08
		STA	recBenSIDG + BEN_SIDC_GHOST::atk
		STA	recBenSIDG + BEN_SIDC_GHOST::dcy
		STA	recBenSIDG + BEN_SIDC_GHOST::sus
		STA	recBenSIDG + BEN_SIDC_GHOST::rel

		LDA	#VAL_BEN_DEFWAVFM + 1
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

;		LDA	#$3F
;		STA	recBenSIDG + BEN_SIDC_GHOST::width
;		LDA	#$00
;		STA	recBenSIDG + BEN_SIDC_GHOST::width + 1

		JMP	@updatesid

@readpatch:
		LDY	#BEN_VPCH_REF::type
		LDA	(ptrBenitoA32 + 2), Y
		CMP	#$10
		BEQ	@cont0

		JMP	@defpatch

@cont0:
		LDY	#BEN_VPCH_REF::core + BEN_VPCH_CORE::atk
		LDA	(ptrBenitoA32 + 2), Y
		STA	recBenSIDG + BEN_SIDC_GHOST::atk

		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	recBenSIDG + BEN_SIDC_GHOST::dcy

		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	recBenSIDG + BEN_SIDC_GHOST::sus

		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	recBenSIDG + BEN_SIDC_GHOST::rel

		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@readwav

@skipwav:
		LDA	#VAL_BEN_DEFWAVFM + 1
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		JMP	@tstpulse

@readwav:
		LDY	#BEN_SCHN_DATA::wvti
		LDA	#$00
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y

		JSR	_benitoProcPWav

@tstpulse:
;		LDY	#BEN_VPCH_REF::psiz
		LDA	#$3F
		STA	recBenSIDG + BEN_SIDC_GHOST::width
		LDA	#$00
		STA	recBenSIDG + BEN_SIDC_GHOST::width + 1

@updatesid:
;	Shadow the waveform byte before ptrBenitoA32 is repointed at
;	the SID.  SID registers are write only, so note off cannot
;	read the control register back to clear GATE.
		LDY	#BEN_SCHN_DATA::gate
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	(ptrBenitoA32), Y

		LDA	recBenSIDG + BEN_SIDC_GHOST::base
		STA	ptrBenitoA32
		LDA	recBenSIDG + BEN_SIDC_GHOST::base + 1
		STA	ptrBenitoA32 + 1

		LDY	#$00
		LDA	recBenSIDG + BEN_SIDC_GHOST::freq
		STA	(ptrBenitoA32), Y
		INY
		LDA	recBenSIDG + BEN_SIDC_GHOST::freq + 1
		STA	(ptrBenitoA32), Y
;		INY
;		LDA	recBenSIDG + BEN_SIDC_GHOST::width
;		STA	(ptrBenitoA32), Y
;		INY
;		LDA	recBenSIDG + BEN_SIDC_GHOST::width + 1
;		STA	(ptrBenitoA32), Y

		LDY	#$06

		LDA	recBenSIDG + BEN_SIDC_GHOST::sus
		ASL
		ASL
		ASL
		ASL
		STA	valBenTmp0
		LDA	recBenSIDG + BEN_SIDC_GHOST::rel
		AND	#$0F
		ORA	valBenTmp0

		STA	(ptrBenitoA32), Y

		DEY

		LDA	recBenSIDG + BEN_SIDC_GHOST::atk
		ASL
		ASL
		ASL
		ASL
		STA	valBenTmp0
		LDA	recBenSIDG + BEN_SIDC_GHOST::dcy
		AND	#$0F
		ORA	valBenTmp0

		STA	(ptrBenitoA32), Y

		LDY	#$04
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav

		STA	(ptrBenitoA32), Y

		RTS


;-----------------------------------------------------------
_benitoNoteOff:
;-----------------------------------------------------------
		LDA	valBenBuf0
		AND	#$0F
		CMP	#$0C
		BCC	@voice

;	Audio DMA channel.  _benitoGetSIDBase fails for these and
;	idxBenSCh0 has no entry for them, so stop the channel here.
		SEC
		SBC	#$0C

		ASL
		ASL
		ASL
		ASL
		TAX

		LDA	#$00
		STA	$D720, X

		RTS

@voice:
		STA	valBenTmp0
		JSR	_benitoGetSIDBase
		BCS	@exit

		LDA	valBenTmp0
		ASL
		TAX

		LDA	idxBenSCh0, X
		STA	ptrBenitoA32
		LDA	idxBenSCh0 + 1, X
		STA	ptrBenitoA32 + 1

;	Ignore a note off that is not for the sounding key
		LDY #BEN_SCHN_DATA::key
		LDA	(ptrBenitoA32), Y
		CMP	valBenBuf0 + 1
		BNE	@exit

		LDA	#$FF
		STA	(ptrBenitoA32), Y

;	Clear GATE only, so the voice runs its release phase.  The
;	waveform comes from the shadow - SID regs are write only.
		LDY	#BEN_SCHN_DATA::gate
		LDA	(ptrBenitoA32), Y
		AND	#$FE
		STA	(ptrBenitoA32), Y
		STA	recBenSIDG + BEN_SIDC_GHOST::wav

		LDA	recBenSIDG + BEN_SIDC_GHOST::base
		STA	ptrBenitoA32
		LDA	recBenSIDG + BEN_SIDC_GHOST::base + 1
		STA	ptrBenitoA32 + 1

		LDY	#$04
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav

		STA	(ptrBenitoA32), Y

@exit:
		RTS


;-----------------------------------------------------------
_benitoInitSIDs:
;-----------------------------------------------------------
		LDZ	#$02
		LDX	#$00
@loop0:
		TXA
		ASL
		TAY

		LDA	idxBenSCh0, Y
		STA	ptrBenitoA32
		LDA	idxBenSCh0 + 1, Y
		STA	ptrBenitoA32 + 1

		LDY #BEN_SCHN_DATA::key
		LDA	#$FF
		STA	(ptrBenitoA32), Y

;	Match the control register value @loop1 writes below
		LDY	#BEN_SCHN_DATA::gate
		LDA	#$20
		STA	(ptrBenitoA32), Y

		INX
		CPX	#$0C
		BNE	@loop0

		LDX	#$00
@loop1:
		PHX
		TXA
		JSR	_benitoGetSIDBase

		LDA	recBenSIDG + BEN_SIDC_GHOST::base
		STA	ptrBenitoA32
		LDA	recBenSIDG + BEN_SIDC_GHOST::base + 1
		STA	ptrBenitoA32 + 1

		LDA	#$00
		LDY	#$00
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y
		INY

		LDA	#$20
		STA	(ptrBenitoA32), Y
		INY
		LDA	#$88
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y

		PLX
		DEZ
		BMI	@next0

		LDZ	#$02

		LDA	#$00
		LDY	#$07

		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y
		INY
		STA	(ptrBenitoA32), Y
		INY

		LDA	#$0F
		STA	(ptrBenitoA32), Y

@next0:
		INX
		CPX	#$0C
		BNE	@loop1

		RTS


;-----------------------------------------------------------
_benitoInitDACs:
;-----------------------------------------------------------
;	Enable DMA audio
		LDA	#$80
		STA	$D711

		LDA	#$08
		STA	$D720
		STA	$D730
		STA	$D740
		STA	$D750

		LDX	#$00
@loop0:
		TXA
		ASL
		TAY

		LDA	idxBenDCh0, Y
		STA	ptrBenitoA32
		LDA	idxBenDCh0 + 1, Y
		STA	ptrBenitoA32 + 1

		LDY	#BEN_DCHN_DATA::vol
		LDA	#VAL_BEN_DACVOLDEF
		STA	(ptrBenitoA32), Y

		LDY	#BEN_DCHN_DATA::pan
		LDA	valBenDPan0, X
		STA	(ptrBenitoA32), Y

		TXA
		JSR	_benitoSetDACLvl

		INX
		CPX	#$04
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_benitoDACGain:
;-----------------------------------------------------------
;	.A is the side amount 0-127, valBenTmp0 the channel volume.
;	Returns (vol * amount) >> 7 in .A, so a full 127 both ways gives
;	126 - comfortably under the $7F the hardware stops liking.

		STA	$D770
		LDA	#$00
		STA	$D771
		STA	$D772
		STA	$D773

		LDA	valBenTmp0
		STA	$D774
		LDA	#$00
		STA	$D775
		STA	$D776
		STA	$D777

@wait:
		BIT	$D70F
		BMI	@wait

		LDA	$D778
		ASL
		LDA	$D779
		ROL

		RTS


;-----------------------------------------------------------
_benitoSetDACLvl:
;-----------------------------------------------------------
;	.A is the DAC channel, 0 to 3.  Preserves .X and .Y.
;
;	A linear crossfade: the two sides sum to the channel volume, so
;	centre sits 6dB below a hard pan.  The channel's own side goes to
;	$D729 + channel * 16 and the opposite side to $D71C + channel.

		PHX
		PHY

		TAX

		ASL
		TAY
		LDA	idxBenDCh0, Y
		STA	ptrBenitoA32
		LDA	idxBenDCh0 + 1, Y
		STA	ptrBenitoA32 + 1

		LDY	#BEN_DCHN_DATA::vol
		LDA	(ptrBenitoA32), Y
		AND	#$7F
		STA	valBenTmp0

		LDY	#BEN_DCHN_DATA::pan
		LDA	(ptrBenitoA32), Y
		AND	#$7F
		STA	valBenTmp1

;	right = vol * sin(pan) >> 7.  .Y is free here, .X still holds the
;	channel and is needed below.
		LDY	valBenTmp1
		LDA	valBenSinT0, Y
		JSR	_benitoDACGain
		STA	valBenTmp2

;	left = vol * cos(pan) >> 7, and cos(x) is sin(127 - x)
		SEC
		LDA	#127
		SBC	valBenTmp1
		TAY
		LDA	valBenSinT0, Y
		JSR	_benitoDACGain
		STA	valBenTmp2 + 1

		LDA	valBenDSid0, X
		BEQ	@ownleft

;	wired right
		LDA	valBenTmp2
		STA	valBenTmp3
		LDA	valBenTmp2 + 1
		STA	valBenTmp3 + 1
		JMP	@write

@ownleft:
		LDA	valBenTmp2 + 1
		STA	valBenTmp3
		LDA	valBenTmp2
		STA	valBenTmp3 + 1

@write:
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	valBenTmp3
		STA	$D729, Y

		LDA	valBenTmp3 + 1
		STA	$D71C, X

		PLY
		PLX

		RTS


;-----------------------------------------------------------
_benitoCalcSIDFreq:
;-----------------------------------------------------------
;	Calcuate frequency factor

;	Check if NTSC
		LDA	$D06F
		AND	#$80
		BEQ	@pal

		__BEN_DIV_IMM32_IMM32	VAL_BEN_SIZSFQGN, (VAL_BEN_CNTNTSCS * 1000)
		JMP	@cont0

@pal:
		__BEN_DIV_IMM32_IMM32	VAL_BEN_SIZSFQGN, (VAL_BEN_CNTPALCS * 1000)

@cont0:
;	Store fractional result (multiply by $FFFFFFFF effectively)
		LDA	$D768
		STA	valBenTmp0
		LDA	$D769
		STA	valBenTmp0 + 1
		LDA	$D76A
		STA	valBenTmp0 + 2
		LDA	$D76B
		STA	valBenTmp0 + 3

		LDX	#$00
		LDZ	#$00
		LDY	#$00
@loop0:
		LDA	valBenNFL0, X
		STA	$D770
		LDA	valBenNFL0 + 1, X
		STA	$D771
		LDA	valBenNFH0, X
		STA	$D772
		LDA	valBenNFH0 + 1, X
		STA	$D773

		LDA	valBenTmp0
		STA	$D774
		LDA	valBenTmp0 + 1
		STA	$D775
		LDA	valBenTmp0 + 2
		STA	$D776
		LDA	valBenTmp0 + 3
		STA	$D777

		LDA	$D77C
		STA	valBenTmp1
		LDA	$D77D
		STA	valBenTmp1 + 1
		LDA	$D77E
		STA	valBenTmp1 + 2
		LDA	$D77F
		STA	valBenTmp1 + 3

		__BEN_DIV_MEM32_IMM32	valBenTmp1, $FFFFFFFF

		LDA	$D768
		STA	valBenSFq0, Y
		LDA	$D769
		STA	valBenSFq0 + 1, Y

		INX
		INX

		INY
		INY

		INZ
		CPZ	#(VAL_BEN_MAXMIDIN + 1)
		LBNE	@loop0

		RTS
