	.setcpu		"4510"

;	Determine whether MID loading is from D81 or SDC.
	.define		DEF_RENE_USEMINI	0

;Print the player counters and SID parameters to the screen from
;inside the IRQ.  Scaffolding from bringing the player up, off by
;default - it costs up to seven decimal conversions on every tick.
	.define		DEF_RENE_IRQDBG		0

	.feature	leading_dot_in_identifiers, loose_string_term

ptrPatchData		=	$B0
ptrPatchTemp		=	$B4

ptrScreen			=	$C8
ptrTemp0			=	$CC

numConvLEAD0		=	$C2
numConvDIGIT		=	$C3
numConvVALUE		=	$C4
numConvHeapPtr		=	$C6

;Screen RAM, 80 x 25 = $7D0 bytes, pointed at by $D060-$D063.
;
;It was $4000, which put it 450 bytes above the end of the program
;and made the real size ceiling $4000 rather than the $D000 that
;the I/O page imposes.  Adding a module walked straight into it and
;the screen filled with code.
;
;Up here the program gets $0801 to $CFFF - 51199 bytes - and the
;screen sits clear of everything: the CPU vectors are at $FFFA, six
;kilobytes above where this ends.  $01 is $1D so the KERNAL is
;banked out and $E000 is RAM to the CPU, and the VIC-IV fetches
;chip RAM directly, so both see the same bytes.
ADDR_SCREEN			=	$E000

ADDR_COLOUR			=	$0000
BANK_COLOUR			=	$0FF8

VEC_CPU_IRQ			=	$FFFE
VEC_CPU_RESET		=	$FFFC
VEC_CPU_NMI 		=	$FFFA

;The HELP key, as $D610 reports it in ASCII mode.  The function keys
;beside it come back as $F1 to $FD in the same scheme.
VAL_REN_KEYHELP		=	$1F

;Default tempo of 120bpm in microseconds
VAL_REN_DEFTEMPO	=	500000

VAL_REN_PBNKSTRT	=	$00020000


	.macro	.defPStr Arg
	.byte	.strlen(Arg), Arg
	.endmacro

	.macro	__REN_DIV_MEM32_MEM16 mem0, mem1
	.scope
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
		LDA	#$00
		STA	$D776
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D76C-
	.endscope
	.endmacro


	.macro	__REN_DIV_MEM16_MEM8 mem0, mem1
	.local  @wait
		LDA	mem0
		STA	$D770
		LDA	mem0 + 1
		STA	$D771
		LDA	#$00
		STA	$D772
		STA	$D773

		LDA	mem1
		STA	$D774
		LDA	#$00
		STA	$D775
		STA	$D776
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D76C-
	.endmacro

	.macro	__REN_ASL_MEM32	mem
		CLC
		LDA	mem
		ASL
		STA	mem
		LDA	mem + 1
		ROL
		STA	mem + 1
		LDA	mem + 2
		ROL
		STA	mem + 2
		LDA	mem + 3
		ROL
		STA	mem + 3
	.endmacro

	.macro	__REN_LSR_MEM16	mem
		CLC
		LDA	mem + 1
		LSR
		STA	mem + 1
		LDA	mem
		ROR
		STA	mem
	.endmacro

	.macro	__REN_MOV_MEM32_MEM32	mem0, mem1
		LDA	mem1
		STA	mem0
		LDA	mem1 + 1
		STA	mem0 + 1
		LDA	mem1 + 2
		STA	mem0 + 2
		LDA	mem1 + 3
		STA	mem0 + 3
	.endmacro


;===========================================================
;BASIC interface
;-----------------------------------------------------------
	.code
;start 2 before load address so
;we can inject it into the binary
	.org		$07FF

	.byte		$01, $08		;load address

;BASIC next addr and this line #
	.word		_basNext, $000A
	.byte		$9E			;SYS command
	.asciiz		"2061"			;2061 and line end
_basNext:
	.word		$0000			;BASIC prog terminator
	.assert		* = $080D, error, "BASIC Loader incorrect!"
;-----------------------------------------------------------
bootstrap:
		JMP	init
;===========================================================


;===========================================================
;===========================================================


	.include	"benito.s"


;===========================================================
;===========================================================


strRenFNam:
;	.defPStr	""
	.byte		$00
	.byte		$20, $20, $20, $20, $20, $20, $20, $20
	.byte		$20, $20, $20, $20, $20, $20, $20, $20
	.byte		$20, $20, $20, $20
	.byte		$00

strRenFErr:
	.defPStr	"ERROR OPENING FILE!"


tokRenMThd:
	.asciiz		"MThd"

tokRenMTrk:
	.asciiz		"MTrk"

tokRenM65B:
	.asciiz		"M65B"

tokRenM65D:
	.asciiz		"M65D"


flgRenDirty:
	.byte		$00
flgRenPlay:
	.byte		$00
flgRenLoad:
	.byte		$00
flgRenRsrt:
	.byte		$00
;Set, and left set, the first time an IRQ entry runs long enough that
;the next one is already waiting.  Sticky on purpose: it is the single
;late tick that matters and it is far too quick to see.
flgRenLate:
	.byte		$00

;How many ticks one IRQ entry may take while catching up before it
;gives up and lets the CIA hold the rest.
cntRenCatch:
	.byte		$00

cntRenTick:
	.word		$0000
cntRenNEvt:
	.dword		$00000000


;Last status byte for running status
valRenLstS:
	.byte		$00

;Number of 32nds in quarter note
valRen32PQ:
	.byte		$08

;Tempo
valRenTmpo:
	.dword		VAL_REN_DEFTEMPO

;Microseconds per pulse
valRenMSPP:
	.dword		VAL_REN_DEFTEMPO / VAL_BEN_DEFPPQNT


;Patch bank descriptor buffer
valRenPBB0:
	.tag		BEN_PBHD_DESC


valRenBuf0:
	.byte		$00, $00, $00, $00


valRenSIDT:
	.byte		$00
valRenSIDF:
	.byte		$00
valRenSIDR:
	.byte		$00
valRenSIDM:
	.byte		$00


valRenErr0:
	.word		$0000


valRenTmp0:
	.byte		$00
	.byte		$00
	.byte 	$00
	.byte		$00

valRenDummy:
	.dword		$00000000
valRenDummy1:
	.dword		$00000000



;lstDMATest:
;	.byte $0A				; Request format is F018A
;	.byte $80,$00			; Source MB
;	.byte $81,$00			; Destination MB
;	.byte $00				; No more options
;	.byte $00				; copy +  chained
;	.word $1000				; size of copy
;	.word $0000
;	.byte $01 				; source bank
;	.word $0000
;	.byte $01				; dest bank
;	.word $0000				; modulo


;===========================================================
;===========================================================


;-----------------------------------------------------------
init:
;-----------------------------------------------------------
;	disable standard CIA irqs
		LDA	#$7F
		STA	$DC0D		;CIA IRQ control

;	No decimal mode, no interrupts
		CLD
		SEI

    ;LDA $D06F
    ;AND #$7F
    ;STA $D06F

;	Setup Mega65 features and speed
		JSR	initM65IOFast

;	Disable ROM write-protect
		LDA	#$70
		STA	$D640
;	This is required as part of the hypervisor interface
		NOP

;	Clear the input buffer
		LDX	#$00
@loop0:
		LDA	$D610
		STX	$D610
		BNE	@loop0

	.if	.not	DEF_RENE_USEMINI
		LDA	#$C0
		STA	Z:ptrBigglesBufHi
		LDA	#$03
		STA	Z:ptrBigglesFNmHi
	.endif

		JSR	initState
		JSR	initScreen
		JSR	initAudio

;	Measure the clock BEFORE benitoInit, which builds the note
;	table from it.  Two seconds, and it is what makes a core change
;	a non event - the clock moved 3% between two cores here.
		JSR	quincyAutoCal

		JSR	benitoInit

		JSR	initIRQ

main:
;		LDA	#$03
;		STA	$D020
;
;		LDA #>lstDMATest
;		STA $D701
;		LDA #<lstDMATest
;		STA $D705
;
;		LDA	#$00
;		STA	$D020

		LDA	flgRenRsrt
		BEQ	@tstkeys

		JSR	resetSong
		JSR	loadSong

		JMP	@update

@tstkeys:
		LDA	$D610
		BEQ	main

		LDX	#$00
		STX	$D610

		CMP	#'t'
		BNE	@tstF1

		LDA	#64
		STA	$00

		LDA	#' '
		JMP	@testspc

@tstF1:
		CMP	#$F1
		BNE	@testspc

		JSR	resetSong
		JSR	resetPatches

		JSR	getFileName

		JSR	loadDeviceMap

		JSR	loadPatches
		JSR	loadSong

		JMP	@update

@testspc:
		CMP	#' '
		BNE	@tstF3

		LDA	flgRenLoad
		BNE	@doplay

		JMP	@next0

@doplay:
		SEI
		LDA	flgRenPlay
		EOR	#$01
		STA	flgRenPlay

;	A fresh run gets a fresh verdict on whether it kept up
		LDA	#$00
		STA	flgRenLate

		CLI

		JMP	@update

@tstF3:
		CMP	#$F3
		BNE	@tstF5

		LDA	valRenSIDT
		EOR	#$02
		STA	valRenSIDT

		JMP	@updateSID

@tstF5:
		CMP	#$F5
		BNE	@tstF7

		LDA	valRenSIDF
		EOR	#$01
		STA	valRenSIDF

		JMP	@updateSID

@tstF7:
		CMP	#$F7
		BNE	@tstF8

		LDX	valRenSIDR
		INX
		TXA
		AND	#$0F
		STA	valRenSIDR
		JMP	@updateSID

@tstF8:
		CMP	#$F8
		BNE	@tstF9

		LDX	valRenSIDR
		DEX
		TXA
		AND	#$0F
		STA	valRenSIDR
		JMP	@updateSID

@tstF9:
		CMP	#$F9
		BNE	@tstF11

		LDA	valRenSIDM
		EOR	#$04
		STA	valRenSIDM
		JMP	@updateSID

@tstF11:
		CMP	#$FB
		BNE	@tstF13

		LDA	valRenSIDM
		EOR	#$02
		STA	valRenSIDM
		JMP	@updateSID

@tstF13:
		CMP	#$FD
		BNE	@tstclock

		LDA	valRenSIDM
		EOR	#$01
		STA	valRenSIDM
		JMP	@updateSID

@tstclock:
;	HELP runs the clock test - it measures the CIA tick rate and
;	the SID oscillator clock against the video raster and prints
;	the constants to paste into benito.s.  See doc/CLOCKS.md.
;
;	It borrows the player's timer for twenty five seconds, so it
;	declines while anything is playing rather than wrecking the
;	performance.
;
;	'c' does the same thing and is deliberately undocumented.  This
;	is a test other people are asked to run and report back, and if
;	HELP turns out to be a different code on some keyboard mapping
;	then a second way in is the difference between a report and a
;	shrug.
		CMP	#VAL_REN_KEYHELP
		BEQ	@doclock

		CMP	#'c'
		BNE	@next0

@doclock:
		LDA	flgRenPlay
		BNE	@next0

		JSR	quincyCalibrate

		JMP	@next0


@updateSID:
		JSR	updateSID

@update:
		SEI
		LDA	#$01
		STA	flgRenDirty
		CLI

@next0:
		JMP	main


;-----------------------------------------------------------
updateSID:
;-----------------------------------------------------------
		LDA	valRenSIDT
		STA	$D63C

		JSR	_benitoInitSIDs

		LDA	#$00
		STA	valRenDummy

		LDA	#$0F
		STA	valRenDummy + 1

		LDA	valRenSIDF
		BEQ	@res

		LDA	#$07
		ORA	valRenDummy
		STA	valRenDummy

@res:
		LDA	valRenSIDR
		AND	#$0F
		ASL
		ASL
		ASL
		ASL
		ORA	valRenDummy
		STA	valRenDummy


		LDA	valRenSIDM
		ASL
		ASL
		ASL
		ASL
		ORA	valRenDummy + 1
		STA	valRenDummy + 1


		LDA	valRenDummy
		STA	$D417
		LDA	valRenDummy + 1
		STA	$D418

		RTS


;-----------------------------------------------------------
error:
;-----------------------------------------------------------
		SEI

		LDA	#<(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen + 1

		LDA	#<strRenFErr
		STA	ptrTemp0
		LDA	#>strRenFErr
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (2 * 80) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (2 * 80) + 24)
		STA	numConvHeapPtr + 1

		LDA	valRenErr0
		STA	numConvVALUE
		LDA	valRenErr0 + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		CLI

;@halt:
;		JMP	@halt

		RTS


;-----------------------------------------------------------
resetSong:
;-----------------------------------------------------------
		SEI
		LDA	#$00
		STA	flgRenLoad

		LDA	flgRenPlay
		BEQ	@cont0

		JSR	benitoStop

@cont0:
		LDA	#$00
		STA	flgRenPlay
		STA	flgRenRsrt

		STA	valRenLstS

		CLI

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

		RTS


;-----------------------------------------------------------
resetPatches:
;-----------------------------------------------------------
		LDA	#<.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData
		LDA	#>.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 1
		LDA	#<.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 2
		LDA	#>.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 3

		JSR	benitoClearPB

;	The map has to go back to the defaults too, or a file with no
;	M65D chunk would quietly inherit the last one that had
		JSR	benitoResetChanMap

		RTS


;-----------------------------------------------------------
getFileName:
;-----------------------------------------------------------
		LDA	strRenFNam
		STA	valRenDummy

		LDA	#$14
		STA	strRenFNam

		LDA	#<(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen + 1

		LDA	#<strRenFNam
		STA	ptrTemp0
		LDA	#>strRenFNam
		STA	ptrTemp0 + 1

@loop0:
		JSR	displayPString

		LDY	valRenDummy
		LDA	(ptrScreen), Y
		ORA	#$80
		STA	(ptrScreen), Y

		INY
		LDA	#$20
		STA	(ptrScreen), Y

@loop1:
		LDA	$D610
		BEQ	@loop1

		CMP	#$14
		BEQ	@delkey

		CMP	#$0D
		BEQ	@retkey

		CMP	#$20
		BCC	@next1

		CMP	#$7B
		BCC	@acceptkey

@next1:
		LDA	#$00
		STA	$D610
		JMP	@loop1

@acceptkey:
		LDY	valRenDummy
		CPY	#$10
		BCC	@append0

		JMP	@next1

@append0:
		CMP	#$61
		BCC	@append1

		CMP	#$7B
		BCC	@append2

@append1:
		INY
		STA	strRenFNam, Y
		STY	valRenDummy

		JMP	@next0

@append2:
		SEC
		SBC	#$20
		JMP	@append1

@delkey:
		LDY	valRenDummy
		BEQ	@next1

		LDA	#$20
		STA	strRenFNam, Y
		DEY
		STY	valRenDummy

		JMP	@next0

@retkey:
		LDY	valRenDummy
		BEQ	@next1

		STY	strRenFNam
		LDA	#$00
		STA	$D610

;		JMP	@load0
		RTS

@next0:
		LDA	#$00
		STA	$D610
		JMP	@loop0

		RTS


;-----------------------------------------------------------
loadPatches:
;-----------------------------------------------------------
		SEI

		LDA	#$01
		STA	valRenErr0
		LDA	#$01
		STA	valRenErr0 + 1

	.if	.not	DEF_RENE_USEMINI
		LDY	strRenFNam
		INY
		LDA	#$00
		STA	strRenFNam, Y

		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	bigglesSetFileName

		LDY	strRenFNam
		INY
		LDA	#$20
		STA	strRenFNam, Y

		JSR	bigglesOpenFile
	.else
		LDA	strRenFNam
		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	miniSetFileName

		LDA	#VAL_DOSFTYPE_SEQ
		JSR	miniSetFileType

		JSR	miniOpenFile
	.endif
		BCC	@cont1

@fail0:
		LDA	#$00
		STA	$D020

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif
		JSR	error

		CLI
		RTS

@cont1:
		LDA	#$10
		STA	valRenErr0
		LDA	#$01
		STA	valRenErr0 + 1

		JSR	findPatchBank
		BCC	@loop0

@done:
		LDA	#$00
		STA	$D020

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

		CLI
		RTS

@loop0:
		LDX	#$00
@loop1:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@done
		STA	valRenPBB0, X
		INX
		CPX	#$05
		BNE	@loop1

		LDA	valRenPBB0 + BEN_PBHD_DESC::sizeBE + 1
		STA	valRenTmp0
		LDA	valRenPBB0 + BEN_PBHD_DESC::sizeBE
		STA	valRenTmp0 + 1

		__REN_MOV_MEM32_MEM32	ptrPatchTemp, ptrPatchData

		LDZ	#$00

@loop2:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@fail0

		NOP
		STA	(ptrPatchTemp), Z

		STA	$D020

		INZ
		BNE	@cont2

		CLC
		LDA	#$00
		ADC	ptrPatchTemp
		STA	ptrPatchTemp
		LDA	#$01
		ADC	ptrPatchTemp + 1
		STA	ptrPatchTemp + 1
		LDA	#$00
		ADC	ptrPatchTemp + 2
		STA	ptrPatchTemp + 2
		LDA	#$00
		ADC	ptrPatchTemp + 3
		STA	ptrPatchTemp + 3

@cont2:
		SEC
		LDA	valRenTmp0
		SBC	#$01
		STA	valRenTmp0
		LDA	valRenTmp0 + 1
		SBC	#$00
		STA	valRenTmp0 + 1

		LDA	valRenTmp0
		ORA	valRenTmp0 + 1

		BNE	@loop2

		LDA	#<valRenPBB0
		STA	ptrBenitoPBDes16
		LDA	#>valRenPBB0
		STA	ptrBenitoPBDes16 + 1

		__REN_MOV_MEM32_MEM32	ptrBenitoPBDat32, ptrPatchData

		JSR	benitoAcceptPBPage
		BCC	@accept

		JMP	@loop0

@accept:
		__REN_MOV_MEM32_MEM32	ptrPatchData, ptrBenitoPBDat32
		JMP	@loop0


;-----------------------------------------------------------
findPatchBank:
;-----------------------------------------------------------
		LDA	#<tokRenM65B
		STA	ptrTemp0
		LDA	#>tokRenM65B
		STA	ptrTemp0 + 1

;	falls into findChunk


;-----------------------------------------------------------
findChunk:
;-----------------------------------------------------------
;	Scan forward for the chunk whose four character ID ptrTemp0
;	points at, leaving its length read on success.

@loop0:
		JSR	readChunkID
		BCC	@found0

@next0:
		JSR	readChunkLen
		BCS	@fail0

		JSR	readSkipBytes
		BCS	@fail0

		JMP	@loop0

@found0:
		JSR	readChunkLen
		BCS	@fail0

		CLC
		RTS

@fail0:
		SEC
		RTS



;-----------------------------------------------------------
loadSong:
;-----------------------------------------------------------
		SEI

		LDA	#$01
		STA	valRenErr0
		LDA	#$00
		STA	valRenErr0 + 1

	.if	.not	DEF_RENE_USEMINI
		LDY	strRenFNam
		INY
		LDA	#$00
		STA	strRenFNam, Y

		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	bigglesSetFileName

		LDY	strRenFNam
		INY
		LDA	#$20
		STA	strRenFNam, Y

		JSR	bigglesOpenFile
	.else
		LDA	strRenFNam
		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	miniSetFileName

		LDA	#VAL_DOSFTYPE_SEQ
		JSR	miniSetFileType

		JSR	miniOpenFile
	.endif
		BCC	@cont1

@fail0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif
		JSR	error

		CLI
		RTS

@cont1:
		LDA	#$10
		STA	valRenErr0
		LDA	#$00
		STA	valRenErr0 + 1

		JSR	readHeader
		BCS	@fail0

		LDA	#$20
		STA	valRenErr0

		JSR	findTrack
		BCS	@fail0

		LDA	#$30
		STA	valRenErr0

		JSR	readVariLen
		BCS	@fail0

		__REN_MOV_MEM32_MEM32 cntRenNEvt, valRenBuf0

;@loop2:
;	.if	.not	DEF_RENE_USEMINI
;		JSR	bigglesReadByte
;	.else
;		JSR	miniReadByte
;	.endif
;		BCC	@loop2

@done:
		LDA	#$01
		STA	flgRenLoad
		STA	flgRenDirty
		CLI

		RTS


;-----------------------------------------------------------
readVariLen:
;-----------------------------------------------------------
		LDA	#$00
		STA	valRenBuf0
		STA	valRenBuf0 + 1
		STA	valRenBuf0 + 2
		STA	valRenBuf0 + 3

		LDY	#$03
@loop0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@fail0

		STA	valRenTmp0

		LDX	#$06
@loop1:
		__REN_ASL_MEM32 valRenBuf0

		DEX
		BPL	@loop1

		LDA	valRenTmp0
		AND	#$7F
		ORA	valRenBuf0
		STA	valRenBuf0

		DEY
		BMI	@done0

		LDA	valRenTmp0
		AND	#$80
		BNE	@loop0

@done0:

;@halt:
;		INC	$D020
;		JMP	@halt

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
findTrack:
;-----------------------------------------------------------
;	Read MIDI Header ID
		LDA	#<tokRenMTrk
		STA	ptrTemp0
		LDA	#>tokRenMTrk
		STA	ptrTemp0 + 1

@loop0:
		JSR	readChunkID
		BCC	@found0

@next0:
		JSR	readChunkLen
		BCS	@fail0

		JSR	readSkipBytes
		BCS	@fail0

		JMP	@loop0

@found0:
		JSR	readChunkLen
		BCS	@fail0

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
readSkipBytes:
;-----------------------------------------------------------
@loop0:
		LDA	valRenBuf0
		ORA	valRenBuf0 + 1
		ORA	valRenBuf0 + 2
		ORA	valRenBuf0 + 3

		BEQ	@done0

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@fail0

		SEC
		LDA	valRenBuf0
		SBC	#$01
		STA	valRenBuf0
		LDA	valRenBuf0 + 1
		SBC	#$00
		STA	valRenBuf0 + 1
		LDA	valRenBuf0 + 2
		SBC	#$00
		STA	valRenBuf0 + 2
		LDA	valRenBuf0 + 3
		SBC	#$00
		STA	valRenBuf0 + 3

		JMP	@loop0

@done0:
		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
readHeader:
;-----------------------------------------------------------
		LDA	#$11
		STA	valRenErr0

;	Read MIDI Header ID
		LDA	#<tokRenMThd
		STA	ptrTemp0
		LDA	#>tokRenMThd
		STA	ptrTemp0 + 1

		JSR	readChunkID
		BCS	@exit

		LDA	#$12
		STA	valRenErr0

;	Read chunk length
		JSR	readChunkLen
		BCS	@exit

		LDA	#$13
		STA	valRenErr0

		LDA	valRenBuf0 + 3
		ORA	valRenBuf0 + 2
		ORA	valRenBuf0 + 1
		BNE	@fail

		LDA	#$14
		STA	valRenErr0

		LDA	valRenBuf0
		CMP	#$06
		BNE	@fail

		LDA	#$15
		STA	valRenErr0

;	Read MIDI format
		JSR	readChunkWord

		LDA	valRenBuf0
		ORA	valRenBuf0 + 1
		BNE	@fail

		LDA	#$16
		STA	valRenErr0

;	Read MIDI track count
		JSR	readChunkWord

		LDA	valRenBuf0 + 1
		BNE	@fail

		LDA	#$17
		STA	valRenErr0

		LDA	valRenBuf0
		CMP	#$01
		BNE	@fail

		LDA	#$18
		STA	valRenErr0

;	Read MIDI division (PPQN)
		JSR	readChunkWord
		BCS	@exit

		LDA	valRenBuf0
		STA	valBenPPQN
		LDA	valRenBuf0 + 1
		STA	valBenPPQN + 1

		JSR	reneCalcTimer

		CLC
		RTS

@fail:
		SEC

@exit:
		RTS


;-----------------------------------------------------------
readChunkWord:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0 + 1

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0

		CLC

@exit:
		RTS


;-----------------------------------------------------------
readByte:
;-----------------------------------------------------------
;	Whichever DOS is built in.  The older code inlines this with an
;	.if at every site; new code can just call it.

	.if	.not	DEF_RENE_USEMINI
		JMP	bigglesReadByte
	.else
		JMP	miniReadByte
	.endif


;-----------------------------------------------------------
loadDeviceMap:
;-----------------------------------------------------------
;	Read the M65D chunk into the channel map and the drum map.
;
;	A file without one keeps the defaults, which are the mapping the
;	synth had before any of this existed - so every earlier test
;	still plays exactly as it always did.
;
;	This is its own pass over the file rather than part of
;	loadPatches, because that loop reads records until the FILE runs
;	out rather than until its chunk does.  M65D therefore has to come
;	before M65B, and doc/mkbank.py writes it that way.

		SEI

	.if	.not	DEF_RENE_USEMINI
		LDY	strRenFNam
		INY
		LDA	#$00
		STA	strRenFNam, Y

		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	bigglesSetFileName

		LDY	strRenFNam
		INY
		LDA	#$20
		STA	strRenFNam, Y

		JSR	bigglesOpenFile
	.else
		LDA	strRenFNam
		LDX	#<(strRenFNam + 1)
		LDY	#>(strRenFNam + 1)

		JSR	miniSetFileName

		LDA	#VAL_DOSFTYPE_SEQ
		JSR	miniSetFileType

		JSR	miniOpenFile
	.endif
		BCS	@shut

		LDA	#<tokRenM65D
		STA	ptrTemp0
		LDA	#>tokRenM65D
		STA	ptrTemp0 + 1

		JSR	findChunk
		BCS	@done

@loop0:
;	Record header - type, index, subtype, length
		LDX	#$00
@loop1:
		JSR	readByte
		BCS	@done

		STA	valRenPBB0, X
		INX
		CPX	#$05
		BNE	@loop1

		LDA	valRenPBB0
		CMP	#$40
		BNE	@done

		LDA	valRenPBB0 + 2
		BEQ	@chanmap

		CMP	#$01
		BEQ	@drummap

		JMP	@done

@chanmap:
		LDY	#$00
@loop2:
		JSR	readByte
		BCS	@done

		STA	valBenDMBuf0, Y
		INY
		CPY	#(16 * 2)
		BNE	@loop2

		JSR	benitoSetChanMap

		JMP	@loop0

@drummap:
		LDY	#$00
@loop3:
		JSR	readByte
		BCS	@done

		STA	valBenDrum0, Y
		INY
		BPL	@loop3

		JMP	@loop0

@done:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

@shut:
		CLI
		RTS


;-----------------------------------------------------------
readChunkLen:
;-----------------------------------------------------------
		LDY	#$03
@loop0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0, Y

		DEY
		BPL	@loop0

		CLC

@exit:
		RTS


;-----------------------------------------------------------
readChunkID:
;-----------------------------------------------------------
		LDY	#$00
@loop0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0, Y

		INY
		CPY	#$04
		BNE	@loop0


		LDY	#$00
@loop1:
		LDA	(ptrTemp0), Y
		CMP	valRenBuf0, Y
		BNE	@fail

		INY
		CPY	#$04
		BNE	@loop1

		CLC
		RTS

@fail:
		SEC

@exit:
		RTS


;-----------------------------------------------------------
reneCalcTimer:
;-----------------------------------------------------------
		__REN_DIV_MEM32_MEM16 valRenTmpo, valBenPPQN

		LDA	$D76C
		STA	valRenMSPP
		LDA	$D76D
		STA	valRenMSPP + 1
		LDA	$D76E
		STA	valRenMSPP + 2
		LDA	$D76F
		STA	valRenMSPP + 3

;	Round rather than truncate.  The dropped remainder is a larger
;	share of a smaller microseconds-per-pulse, so truncation alone
;	drifts more the HIGHER the PPQN - 960 PPQN is a DAW default.
		LDA	$D76B
		BPL	@nornd

		INC	valRenMSPP
		BNE	@nornd
		INC	valRenMSPP + 1
		BNE	@nornd
		INC	valRenMSPP + 2
		BNE	@nornd
		INC	valRenMSPP + 3

@nornd:
		__REN_DIV_MEM16_MEM8 valBenPPQN, valRen32PQ

		LDA	$D76C
		STA	valBenPP32
		STA	valBenPP128
		LDA	$D76D
		STA	valBenPP32 + 1
		STA	valBenPP128 + 1

;	32nds to 128ths is two halvings.  It was one, giving 1/64 and 33
;	steps a second at 125bpm - below the 50 a C64 raster player runs
;	at, which is the wrong side of the machine this is meant to beat.
		__REN_LSR_MEM16 valBenPP128
		__REN_LSR_MEM16 valBenPP128

;	Both of these are reload values for a countdown, so a zero is not
;	"step every pulse" - it is decremented to $FFFF and the wave and
;	pulse tables stop for 65535 pulses.  PPQN / 16 truncates, so any
;	file below 16 PPQN lands there, and the failure is silent: the
;	notes play, the patches simply never modulate.
		LDA	valBenPP32
		ORA	valBenPP32 + 1
		BNE	@chk64

		LDA	#$01
		STA	valBenPP32

@chk64:
		LDA	valBenPP128
		ORA	valBenPP128 + 1
		BNE	@setit

		LDA	#$01
		STA	valBenPP128

@setit:
		JSR	reneSetTimer

		RTS


;-----------------------------------------------------------
reneSetTimer:
;-----------------------------------------------------------
;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020


;	Calcuate frequency factor
;
;	Ticks per pulse is microseconds per pulse times the CIA clock in
;	MHz - Fcia / 1000000.  Dimensionally that is the only thing it
;	can be: a counter ticking Fcia times a second covers Fcia / 1e6
;	ticks in a microsecond.
;
;	This was 1000000 / VAL_BEN_CNT..., the reciprocal, with a comment
;	saying not to correct it.  It measured right because the SID and
;	CIA clocks on this hardware happen to multiply to within a
;	fraction of a percent of 10^12, so the reciprocal of one is very
;	nearly the other.  That is an accident of the divider choices,
;	not a rule, and it made every calibration ambiguous - see
;	doc/CLOCKS.md.

;	The measured clock, not an assembly time constant
		__BEN_DIV_MEM32_IMM32	valBenCIACS, 1000000

@cont0:
;	Take a 16.16 slice of the 32.32 quotient - the low half of the
;	whole part and the high half of the fraction.  The factor sits
;	just under 1 now on both standards, but the whole part still has
;	to be carried: a clock above 1MHz puts it back over 1, and the
;	fraction on its own was the bug that made PAL 66x too fast.
		LDA	$D76A
		STA	valRenDummy1
		LDA	$D76B
		STA	valRenDummy1 + 1
		LDA	$D76C
		STA	valRenDummy1 + 2
		LDA	$D76D
		STA	valRenDummy1 + 3

		LDA	valRenMSPP
		STA	$D770
		LDA	valRenMSPP + 1
		STA	$D771
		LDA	valRenMSPP + 2
		STA	$D772
		LDA	valRenMSPP + 3
		STA	$D773

		LDA	valRenDummy1
		STA	$D774
		LDA	valRenDummy1 + 1
		STA	$D775
		LDA	valRenDummy1 + 2
		STA	$D776
		LDA	valRenDummy1 + 3
		STA	$D777

;	The factor is 16.16, so the product is ticks * 2^16 - take
;	bytes 2 to 5.
		LDA	$D77A
		STA	valRenDummy
		LDA	$D77B
		STA	valRenDummy + 1
		LDA	$D77C
		STA	valRenDummy + 2
		LDA	$D77D
		STA	valRenDummy + 3

;	Round rather than truncate.  Bit 15 of the product is the top of
;	the discarded half, so it is bit 7 of $D779.
		LDA	$D779
		BPL	@nornd1

		INC	valRenDummy
		BNE	@nornd1
		INC	valRenDummy + 1
		BNE	@nornd1
		INC	valRenDummy + 2
		BNE	@nornd1
		INC	valRenDummy + 3

@nornd1:
;	Timer A to LOWORD
		LDA	valRenDummy
		STA	$DC04
		LDA	valRenDummy + 1
		STA	$DC05

;	Timer B to HIWORD
		LDA	valRenDummy + 2
		STA	$DC06
		LDA	valRenDummy + 3
		STA	$DC07

;	CIA#1 Timer B to count on Timer A underflow and init
		LDA	#%01010011
		STA	$DC0F

;	Timer A to count on system phi and init
		LDA	#%00010001
		STA	$DC0E

;	The vibrato speed is fixed in Hz, so it has to be rebuilt from
;	the pulse rate that was just chosen
		JSR	benitoSetLFORate

		RTS

;-----------------------------------------------------------
plyrNOP:
;-----------------------------------------------------------
		RTI


;-----------------------------------------------------------
plyrIRQ:
;-----------------------------------------------------------
		PHP				;save the initial state
		PHA
		PHX
		PHY
		PHZ

		CLD

		LDA	$DC0D		;IRQ regs, timer b?
		AND	#$02
		BNE	@proc

;	Some other interrupt source
;		LDA	#$0C
;		INC	$D020

		JMP	@done

@proc:
;	Left over from bringing the player up.  The values behind these
;	are still live - the key loop edits them - it is only the display
;	of them that was debug.  Something more useful belongs here once
;	the DACs are on ring buffers and their own IRQs.
	.if	DEF_RENE_IRQDBG
		LDA	flgRenDirty
		BEQ	@cont

		LDA	#$00
		STA	flgRenDirty


		LDA	#<(ADDR_SCREEN + (80 * 15))
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 15))
		STA	numConvHeapPtr + 1

		LDA	valRenSIDT
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		LDA	#<(ADDR_SCREEN + (80 * 15) + 8)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 15) + 8)
		STA	numConvHeapPtr + 1

		LDA	valRenSIDF
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		LDA	#<(ADDR_SCREEN + (80 * 15) + 16)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 15) + 16)
		STA	numConvHeapPtr + 1

		LDA	valRenSIDR
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		JSR	numConvPRTINT


		LDA	#<(ADDR_SCREEN + (80 * 15) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 15) + 24)
		STA	numConvHeapPtr + 1

		LDA	valRenSIDM
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		JSR	numConvPRTINT
	.endif


@cont:
;		LDA	cntRenTick
;		AND	#$01
;		STA	$D020

		LDA	#$01
		STA	$D020

;	Left over from bringing the player up.  The values behind these
;	are still live - the key loop edits them - it is only the display
;	of them that was debug.  Something more useful belongs here once
;	the DACs are on ring buffers and their own IRQs.
	.if	DEF_RENE_IRQDBG
		LDA	#<ADDR_SCREEN
		STA	numConvHeapPtr
		LDA	#>ADDR_SCREEN
		STA	numConvHeapPtr + 1

		LDA	cntRenTick
		STA	numConvVALUE
		LDA	cntRenTick + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		LDA	#<(ADDR_SCREEN + 8)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 8)
		STA	numConvHeapPtr + 1

		LDA	cntRenNEvt
		STA	numConvVALUE
		LDA	cntRenNEvt + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT
	.endif

		CLC
		LDA	#$01
		ADC	cntRenTick
		STA	cntRenTick
		LDA	#$00
		ADC	cntRenTick + 1
		STA	cntRenTick + 1

		LDA	flgRenLoad
		LBEQ	@finish

		LDA	flgRenPlay
		AND	#$7F
		BNE	@play0

		LDA	flgRenPlay
		LBPL	@finish

		JSR	benitoStop

		LDA	#$00
		STA	flgRenPlay
		JMP	@skip0

@play0:
		ORA	#$80
		STA	flgRenPlay

		LDA	#$04
		STA	cntRenCatch

@loop0:
		LDA	cntRenNEvt
		ORA	cntRenNEvt + 1
		ORA	cntRenNEvt + 2
		ORA	cntRenNEvt + 3

		BNE	@update0

		JSR	handleEvent
		BCS	@fail0

		LDA	flgRenRsrt
		BNE	@finish

		JSR	readVariLen
		BCS	@fail0

		__REN_MOV_MEM32_MEM32 cntRenNEvt, valRenBuf0

		JMP	@loop0

@update0:
;	The counter cannot be zero here - @loop0 only falls through when
;	it is not - so every tick that reaches this point is one tick off
;	the wait, INCLUDING the one that just processed events.
;
;	It used to skip the decrement on that tick, which cost one extra
;	tick per event GROUP.  At one group a beat that is under a
;	percent and invisible.  At one group every three ticks, which is
;	what a filter sweep sends, it is a third of the tempo.
		SEC
		LDA	cntRenNEvt
		SBC	#$01
		STA	cntRenNEvt
		LDA	cntRenNEvt + 1
		SBC	#$00
		STA	cntRenNEvt + 1
		LDA	cntRenNEvt + 2
		SBC	#$00
		STA	cntRenNEvt + 2
		LDA	cntRenNEvt + 3
		SBC	#$00
		STA	cntRenNEvt + 3

@skip0:
		JSR	benitoPulse

;	Left over from bringing the player up.  The values behind these
;	are still live - the key loop edits them - it is only the display
;	of them that was debug.  Something more useful belongs here once
;	the DACs are on ring buffers and their own IRQs.
	.if	DEF_RENE_IRQDBG
		LDA	#<(ADDR_SCREEN + 16)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 16)
		STA	numConvHeapPtr + 1

		LDA	valBenDbg0
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		JSR	numConvPRTINT
	.endif


;	Did Timer B come round again while we were in here?  If it did,
;	this entry took longer than a tick and the CIA is holding the
;	next one for us.
;
;	Reading $DC0D is what CLEARS it, so a late tick cannot merely be
;	noticed and left - it would be lost rather than late, and a
;	player that drops ticks drops notes.  So the work is done here
;	instead, which is what would have happened after the RTI anyway
;	minus the round trip, and cntRenCatch stops it spiralling if the
;	load is simply too high to keep up with at all.
;	Not when the stop path brought us here - there is nothing left to
;	catch up on, and the CIA can hold its flag for the next entry.
		LDA	flgRenPlay
		BEQ	@finish

		LDA	$DC0D
		AND	#$02
		BEQ	@finish

		LDA	#$FF
		STA	flgRenLate

		DEC	cntRenCatch
		BNE	@loop0

@finish:
;		LDA	#%11111101
;		LDA	#%10000010
;		STA	$DC0D

@done:
;	The border is this IRQ's own instrument: black between entries,
;	white while it works, and RED from the first time it ran late.
		LDA	flgRenLate
		BEQ	@black

		LDA	#$02
		STA	$D020

		JMP	@restore

@black:
		LDA	#$00
		STA	$D020

@restore:
		PLZ
		PLY
		PLX
		PLA
		PLP

		RTI

@fail0:
		JSR	benitoStop

		LDA	#$00
		STA	flgRenPlay

		JMP	@done

;-----------------------------------------------------------
handleEvent:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		LDY	#$00

		CMP	#$80
		BCC	@running

		STA	valBenBuf0
		JMP	@event

@running:
		STA	valBenBuf0 + 1
		LDA	valRenLstS
		STA	valBenBuf0
		INY

@event:
		LDA	valBenBuf0
		AND	#$F0
		CMP	#$F0
		BNE	@voiced

		LDA	valBenBuf0
		CMP	#$FF
		BEQ	@meta

		JSR	handleSysEvent
		BCS	@exit

		JMP	@finish

@meta:
		JSR	handleMetaEvent
		JMP	@exit

@voiced:
		STY	valRenDummy
		INY

		LDA	valBenBuf0
		AND	#$7F
		LSR
		LSR
		LSR
		LSR

		TAX
		LDA	valBenEvB0, X
		TAX
		INX
		STX	valBenLen0

		SEC
		SBC	valRenDummy

		TAX
		DEX
@loop0:
		BMI	@update

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valBenBuf0, Y
		INY

		DEX
		JMP	@loop0

@update:
		LDA	valBenBuf0
		STA	valRenLstS

		JSR	benitoEvent

@finish:
		CLC

@exit:
		RTS


;-----------------------------------------------------------
readTempo:
;-----------------------------------------------------------
		LDA	#$00
		STA	valRenTmpo + 3

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenTmpo + 2

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenTmpo + 1

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenTmpo

		JSR	reneCalcTimer
		CLC

@exit:
		RTS


;-----------------------------------------------------------
readTimeSig:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

;	The time signature's "32nds per quarter note" byte, 8 in every
;	sane file.  It is the divisor that makes valBenPP32, so a zero
;	would divide by zero - take the default rather than the file.
		CMP	#$00
		BNE	@got32

		LDA	#$08

@got32:
		STA	valRen32PQ

		JSR	reneCalcTimer
		CLC

@exit:
		RTS


;-----------------------------------------------------------
handleMetaEvent:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenDummy

		JSR	readVariLen
		BCS	@exit

		LDA	valRenDummy

		CMP	#$2F
		BNE	@tstTempo

;	End of track
		LDA	#$01
		STA	flgRenRsrt

		LDA	#$00
		STA	flgRenPlay

;	Dummy read to push into EOF
;@loop0:
;	.if	.not	DEF_RENE_USEMINI
;		JSR	bigglesReadByte
;	.else
;		JSR	miniReadByte
;	.endif
;		BCC	@loop0

		JMP	@finish

@tstTempo:
		CMP	#$51
		BNE	@tstTimeSig

		JSR	readTempo
		JMP	@exit

@tstTimeSig:
		CMP	#$58
		BNE	@finish

		JSR	readTimeSig
		JMP	@exit

@finish:
		JSR	readSkipBytes
		BCS	@exit

@done:
		CLC

@exit:
		RTS


;-----------------------------------------------------------
handleSysEvent:
;-----------------------------------------------------------
		LDA	valBenBuf0
		AND	#$0F
		TAX
		LDA	valBenSyB0, X

		CMP	#$FF
		BNE	@fixed

		JSR	readVariLen
		BCS	@exit

		JMP	@cont

@fixed:
		STA	valRenBuf0
		LDA	#$00
		STA	valRenBuf0 + 1
		STA	valRenBuf0 + 2
		STA	valRenBuf0 + 3

@cont:
		JSR	readSkipBytes

@exit:
		RTS


	.include	"basil.s"

	.include	"quincy.s"


	.include	"munch.s"

;-----------------------------------------------------------
initIRQ:
;-----------------------------------------------------------
		LDA	#<plyrIRQ		;install our handler
		STA	VEC_CPU_IRQ
		LDA	#>plyrIRQ
		STA	VEC_CPU_IRQ + 1

		LDA	#<plyrNOP		;install our handler
		STA	VEC_CPU_RESET
		LDA	#>plyrNOP
		STA	VEC_CPU_RESET + 1

		LDA	#<plyrNOP		;install our handler
		STA	VEC_CPU_NMI
		LDA	#>plyrNOP
		STA	VEC_CPU_NMI + 1

;	make sure that the IO port is set to output
		LDA	$00
		ORA	#$07
		STA	$00

;	Now, exclude BASIC + KERNAL from the memory map
		LDA	#$1D
		STA	$01

;	Unset all CIA#1 IRQ sources
		LDA	#%01111111
		STA	$DC0D

;	Set Timer B CIA#1 IRQ source
		LDA	#%10000010
		STA	$DC0D

		JSR	reneSetTimer

		CLI

		RTS


	.if	.not	DEF_RENE_USEMINI
	.include	"bigglesworth.s"
	.else
	.include	"minime.s"
	.endif

;-----------------------------------------------------------
;	The program is one flat block loaded at $0801, so anything it
;	grows into, it corrupts - silently, at run time, looking like
;	a hardware fault rather than a build problem.
;
;	The screen used to sit at $4000 with 450 bytes of headroom
;	below it.  Adding a module walked into it and filled the
;	display with code, which is a long way from the symptom back
;	to the cause.  These two turn that into a build error.
	.assert		* < ADDR_SCREEN, error, "Program has run into screen RAM"
	.assert		* < $D000, error, "Program has run into the I/O page"
