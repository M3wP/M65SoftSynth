;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

	.setcpu		"4510"

;	Determine whether MID loading is from D81 or SDC.
	.ifndef	DEF_RENE_USEMINI
DEF_RENE_USEMINI		=	0
	.endif

;Print the player counters and SID parameters to the screen from
;inside the IRQ.  Scaffolding from bringing the player up, off by
;default - it costs up to seven decimal conversions on every tick.
	.ifndef	DEF_RENE_IRQDBG
DEF_RENE_IRQDBG		=	0
	.endif

;Where the MIDI track is buffered.  The engine defaults this to
;attic, because chip RAM belongs to whoever embeds it - see the note
;in austin.s.  RENE IS NOT AN EMBEDDER.  It owns the machine, has no
;tiles or screen layers to protect, and the track read is the
;tightest thing in its tick, so it takes the fast memory instead.
;
;Banks 2 to 5 have been free since the patch payloads moved to attic.
;Bank 1 does not fit: sandy's rings hold $10000 to $17FFF and the C65
;colour RAM mirror is at $1F800, leaving 30K against a track that can
;be fifty.
	.ifndef	VAL_REN_SONGSTRT
VAL_REN_SONGSTRT		=	$00020000
	.endif
	.ifndef	VAL_REN_SONGEND
VAL_REN_SONGEND			=	$00060000
	.endif

	.feature	leading_dot_in_identifiers, loose_string_term

	.include	"austin.s"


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

	.include	"felicity.s"

	.if	DEF_DEV_DAC
	.include	"sandy.s"
	.endif

	.if	DEF_DEV_DAC
	.include	"amy.s"
	.endif

	.if	DEF_DEV_SID
	.include	"robbie.s"
	.endif

	.if	DEF_DEV_OPL
	.include	"herbie.s"
	.endif


;===========================================================
;===========================================================




	.include	"gerald.s"


valRenSIDT:
	.byte		$00
valRenSIDF:
	.byte		$00
valRenSIDR:
	.byte		$00
valRenSIDM:
	.byte		$00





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

;	The stack.  BASIC 65 leaves it sixteen bit and part used, and
;	exomizer's C65 decruncher ran in page 1.  Safe because init is
;	reached by JMP and never returns.
		LDY	#$01
		TYS
		LDX	#$FF
		TXS
		SEE

;	THE MACHINE AS WE NEED IT, whatever we arrived from.  A C64
;	mode boot leaves all of this already true; BASIC 65 does not,
;	and a release build is launched from there.
;
;	The port first.  `a:` forced absolute because $0000 and $0001
;	are the CPU port rather than page zero, and zero page
;	addressing would follow the base page this routine sets later.
		LDA	#$00
		STA	a:$00
		LDA	#$37
		STA	a:$01

;	Then everything unmapped, both halves.
		LDA	#$00
		LDX	#$0F
		LDY	#$00
		LDZ	#$0F
		MAP

		LDA	#0
		TAX
		TAY
		TAZ
		MAP
		EOM

;	And the VIC-IV key, before initM65IOFast turns it again.
		LDA	#$00
		STA	$D02F

		__TTY_S	"--- rene init ---"

    ;LDA $D06F
    ;AND #$7F
    ;STA $D06F

;	Setup Mega65 features and speed
		JSR	initM65IOFast

;	No C65 ROM banked in.  BASIC 65 can leave $D030 set, and its
;	ROM bits win over $01 - a C64 mode start always finds it clear.
		LDA	#$00
		STA	$D030
		__TTY_S	"OK  M65 IO + FAST"

;	Disable ROM write-protect
		LDA	#$70
		STA	$D640
;	The trap needs the instruction slot after it.  CLV rather than
;	NOP, because NOP is the 45GS02's 32 bit prefix and would attach
;	itself to whatever came next.
		CLV

;	And the base page, before anything reads or writes one.  Under
;	the SEI deliberately: an interrupt arriving between here and the
;	TAB would run on the wrong page.
;
;	Emits nothing at all when the page is zero, which is the
;	hardware default and the shipping build.
	.if	DEF_SYN_ZPPAGE
		LDA	#DEF_SYN_ZPPAGE
		TAB
	.endif

;	Clear the input buffer, and the byte that stands in for it.
;	A key poked in before the program was ready to read one is
;	not a key anybody meant.
		LDX	#$00
@loop0:
		LDA	$D610
		STX	$D610
		BNE	@loop0

		STX	valRenKeyIn

;	And say what we are doing.  Zero page holds whatever BASIC
;	left in it, and quincyAutoCal below spends two seconds before
;	the main loop gets a chance to derive anything.  .X is zero
;	here, which is VAL_SYN_ST_BOOT.
		STX	valSynStat

;	$0400, not $C000.  The buffer used to sit just above a program
;	that stopped at $C000; the ceiling is the I/O page now, so up
;	there it would be overwritten by the code it is meant to load.
	.if	.not	DEF_RENE_USEMINI
		LDA	#$04
		STA	Z:ptrBigglesBufHi
		LDA	#$03
		STA	Z:ptrBigglesFNmHi
	.endif

;	BASIC and KERNAL out of the map, before anything reads $E000
;	and up - the screen is there, and the IRQ vector has to be
;	read from RAM once felicitySafeIRQ has written it.
		LDA	a:$00
		ORA	#$07
		STA	a:$00

		LDA	#$1D
		STA	a:$01

		JSR	initState
		__TTY_S	"OK  initState"
		JSR	initScreen
		__TTY_S	"OK  initScreen"
		JSR	initAudio
		__TTY_S	"OK  initAudio"

;	quincyAutoCal ends with CLI, and the player's handler is not
;	installed until initIRQ.
		JSR	felicitySafeIRQ

;	Measure the clock BEFORE benitoInit, which builds the note
;	table from it.  Two seconds, and it is what makes a core change
;	a non event - the clock moved 3% between two cores here.
		JSR	quincyAutoCal
		__TTY_S	"OK  quincyAutoCal"

;	And say which build this is, top left.  A report that begins
;	"it went red" could not say what it went red ON: Delia drew
;	its version and Rene, which is the program a tester actually
;	holds, drew nothing.
;
;	Row 0, columns 0 to 13.  showTimes owns that row from column
;	50, so nothing has to move.
;
;	AFTER quincyAutoCal deliberately - the calibration paints the
;	whole screen on its way past and would take this with it.
;	quincyCalibrate and quincyDMABench do the same when a tester
;	asks for them, and say so; their reports are meant to stand,
;	and this goes until the next repaint like everything else.
		LDA	#<ADDR_SCREEN
		STA	ptrScreen
		LDA	#>ADDR_SCREEN
		STA	ptrScreen + 1

		LDA	#<strSynVersion
		STA	ptrTemp0
		LDA	#>strSynVersion
		STA	ptrTemp0 + 1

		JSR	displayPString
		__TTY_S	"OK  version shown"

		JSR	benitoInit
		__TTY_S	"OK  benitoInit"
	.if	DEF_DEV_DAC
		JSR	sandyInit
		__TTY_S	"OK  sandyInit"
	.endif

		JSR	initIRQ
		__TTY_S	"OK  initIRQ"

main:
;	What we are doing, for anything driving us from outside.
;
;	DERIVED, every pass, rather than set at the transitions - see
;	valSynStat in austin.  Being in this loop at all is what says
;	we are not loading, and end of track clears flgRenPlay with
;	nobody pressing anything, so reading the flags is the only
;	version of this that cannot go stale.
;
;	Bit 7 of flgRenPlay is the WAS PLAYING latch and not the
;	request, which is why this masks it off exactly as the tick
;	does.
		LDA	flgRenPlay
		AND	#$7F
		BEQ	@stnot0

		LDA	#VAL_SYN_ST_PLAY
		BRA	@stset0

@stnot0:
		LDA	flgRenLoad
		BEQ	@stidl0

		LDA	#VAL_SYN_ST_READY
		BRA	@stset0

@stidl0:
		LDA	#VAL_SYN_ST_IDLE

@stset0:
		STA	valSynStat

;	Refill any sample that needs it.  This is a spin while the
;	song plays from the IRQ, so a chunk that comes due is
;	picked up within microseconds of coming due.
	.if	DEF_DEV_DAC
		JSR	sandyPoll
	.endif

	.if	DEF_SYN_BEATS
;	The beat, if it moved.  Out here rather than in the tick
;	because printing is five stores and a divide loop, and the
;	whole point of that session was getting work OUT of the tick.
		LDA	flgRenBeat
		BEQ	@nobeat

		LDA	#$00
		STA	flgRenBeat

		JSR	showBeat

@nobeat:
	.endif

	.if	DEF_SYN_TIMES
;	And the worst entry and the late count, out here for exactly
;	the same reason - a timing display that cost enough to change
;	the number it displays would be worse than none at all.
		JSR	showTimes
	.endif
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

;	A restart reloads the track without going near the prompt, so
;	it has to say so itself.
		LDA	#VAL_SYN_ST_LOAD
		STA	valSynStat

		JSR	resetSong
		JSR	loadSong

		JMP	@update

@tstkeys:
;	A key from the keyboard or a key written into valRenKeyIn by
;	something else - this cannot tell, which is the point.
		JSR	readKeyIn
		BEQ	main

		LDX	#$00
		STX	valRenKeyIn

	.if	DEF_SYN_EVTEST
		CMP	#'q'
		BNE	@tstevoff

;	Note on, channel 9, key 38, velocity 100.  Queued rather than
;	dispatched: this is the main loop, and the tick may be inside
;	benitoEvent for the song at this exact moment.
		LDX	#38
		LDY	#100
		LDA	#$99
		JSR	benitoQueueEvent

		JMP	@next0

@tstevoff:
		CMP	#'w'
		BNE	@tstevx

		LDX	#38
		LDY	#$00
		LDA	#$89
		JSR	benitoQueueEvent

		JMP	@next0

@tstevx:
	.endif

		CMP	#'t'
		BNE	@tstF1

 ;	The CPU PORT, not zero page - $0000 and $0001 are intercepted by
;	the processor itself.  a: forces absolute so they cannot follow
;	the base page, which is exactly what must not happen here.
		LDA	#64
		STA	a:$00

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

;	A fresh run gets a fresh verdict on whether it kept up, and a
;	fresh count of where it is
		LDA	#$00
		STA	flgRenLate
		STA	cntRenBeat
		STA	cntRenBeat + 1
		STA	cntRenPPQ + 1

		STA	valRenModAcc
		STA	valRenModAcc + 1
		STA	valRenModAcc + 2
		STA	valRenModAcc + 3

		LDA	#$01
		STA	cntRenPPQ
		STA	flgRenBeat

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
	.if	DEF_SYN_OPLTEST
;	The OPL, by ear.  O sounds A4 and P sounds A3 - the anchor
;	note and the one that is heard more clearly - against the
;	DAC's calibrated sine, and I stops them.  Counting the beats
;	is how the chip's sample rate gets established, because its
;	timers are not implemented and there is nothing else on it
;	to read.  See doc/OPL.md.
		CMP	#'o'
		BNE	@tstopl0

		JSR	herbieInit
		LDA	#VAL_HRB_TESTA4
		JSR	herbieNote

		JMP	@next0

@tstopl0:
		CMP	#'p'
		BNE	@tstopl1

		JSR	herbieInit
		LDA	#VAL_HRB_TESTA3
		JSR	herbieNote

		JMP	@next0

@tstopl1:
;	F#4, which is index 11 of the table - the only one of the
;	three that can reach the wrap.  Bend up from here and the
;	BLOCK row should step while the pitch keeps climbing.
		CMP	#'w'
		BNE	@tstopl1a

		JSR	herbieInit
		LDA	#VAL_HRB_TESTFS
		JSR	herbieNote

		JMP	@next0

@tstopl1a:
		CMP	#'i'
		BNE	@tstopl2

		JSR	herbieInit
		JSR	herbieOff

		JMP	@next0

@tstopl2:
;	The bend.  Full stop sharpens by one F-number step, comma
;	flattens, and the screen says how far that is in cents and
;	what sample rate the setting implies.  One step is 2.98
;	cents at A and that is the chip's floor, not a choice.
		CMP	#'.'
		BNE	@tstopl3

		LDA	#VAL_HRB_BENDSTEP
	.if	DEF_SYN_SHOW
		JSR	herbieTune
	.endif

		JMP	@next0

@tstopl3:
		CMP	#','
		BNE	@tstopl4

		LDA	#(256 - VAL_HRB_BENDSTEP)
	.if	DEF_SYN_SHOW
		JSR	herbieTune
	.endif

		JMP	@next0

@tstopl4:
	.endif

	.if	DEF_SYN_DMABENCH
;	'd' prices one DMA job at the sizes sandy uses - see
;	quincyDMABench.  Like the clock test it takes the screen, and
;	like the clock test it declines while anything is playing:
;	it fills ring 0 with rubbish and reads out of ring 2.
		CMP	#'d'
		BNE	@tstdma0

		LDA	flgRenPlay
		BNE	@next0

		JSR	quincyDMABench

		JMP	@next0

@tstdma0:
	.endif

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


	.if	DEF_SYN_TIMES
;-----------------------------------------------------------
showTimes:
;-----------------------------------------------------------
;	The worst interrupt entry in microseconds, and how many
;	entries outlasted a whole tick.  Top of line one, left of
;	the beat.
;
;	Five characters each and eight apart, because numConvPRTINT
;	always writes five - it pads with spaces rather than skipping
;	- so anything closer would have one field eat another's last
;	digit.

;	The tick's own timekeeping first: how many counts LATE the
;	worst one was.  It tells a slow handler apart from a blocked
;	one, and only the second of those goes red.
;
;	valBenTGap holds how long the tick took to ARRIVE, which is
;	the period plus however much it slipped.  Printing that raw
;	cannot be read without the period beside it and the period is
;	not on the screen: robot's 6154 looks worse than children's
;	5204 and is BETTER, robot's tick being 970 counts longer.  So
;	the subtraction happens here, and the field is comparable
;	across songs and directly against the red threshold.
		LDA	#<(ADDR_SCREEN + 50)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 50)
		STA	numConvHeapPtr + 1

		LDA	valBenTPer + 2
		ORA	valBenTPer + 3
		BNE	@nolate

		SEC
		LDA	valBenTGap
		SBC	valBenTPer
		STA	numConvVALUE
		LDA	valBenTGap + 1
		SBC	valBenTPer + 1
		STA	numConvVALUE + 1

		BCS	@dolate

@nolate:
;	Nothing to report.  A gap under the period is a tick that
;	arrived early, which happens on the entry after a tempo
;	change, and a period wider than sixteen bits cannot be
;	compared against a sixteen bit gap at all.  Both print zero:
;	letting the borrow through would show 65000-odd and read as
;	a catastrophe.
		LDA	#$00
		STA	numConvVALUE
		STA	numConvVALUE + 1

@dolate:
		JSR	numConvPRTINT

		LDA	#<(ADDR_SCREEN + 58)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 58)
		STA	numConvHeapPtr + 1

		LDA	valBenTPk
		STA	numConvVALUE
		LDA	valBenTPk + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		LDA	#<(ADDR_SCREEN + 66)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 66)
		STA	numConvHeapPtr + 1

		LDA	cntBenLate
		STA	numConvVALUE
		LDA	cntBenLate + 1
		STA	numConvVALUE + 1

		JMP	numConvPRTINT
	.endif


	.if	DEF_SYN_BEATS
;-----------------------------------------------------------
showBeat:
;-----------------------------------------------------------
;	The beat, top right of line one.
;
;	numConvPRTINT writes five characters every time and blanks its
;	leading zeros to spaces, so the field cleans up after itself
;	and a restart cannot leave the tens of the last one standing.

		LDA	#<(ADDR_SCREEN + 74)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + 74)
		STA	numConvHeapPtr + 1

		LDA	cntRenBeat
		STA	numConvVALUE
		LDA	cntRenBeat + 1
		STA	numConvVALUE + 1

		JMP	numConvPRTINT
	.endif


;-----------------------------------------------------------
felicityIdle:
;-----------------------------------------------------------
;	Rene has nothing it must keep doing while a file name is
;	being typed.  The hook exists for Delia, which does.

		RTS


;-----------------------------------------------------------
updateSID:
;-----------------------------------------------------------
	.if	DEF_DEV_SID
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
	.endif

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

;	The tick is gerald's, shared with the blob.  Everything
;	between the register saves and the RTI used to be here.
		JSR	geraldTick

		PLZ
		PLY
		PLX
		PLA
		PLP

		RTI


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
