;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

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




tokRenMThd:
	.asciiz		"MThd"

tokRenMTrk:
	.asciiz		"MTrk"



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

;Beats since play started, and the ticks left of the current one.
;
;A tick is not a number anybody can act on - a tester asked to listen
;at a particular moment needs somewhere musical to be, and "beat 41" is
;somewhere.  Counted from the PPQN the header gave, so it follows the
;file rather than the wall clock, and printed only when it changes.
cntRenBeat:
	.word		$0000
cntRenPPQ:
	.word		$0001
flgRenBeat:
	.byte		$00
cntRenNEvt:
	.dword		$00000000

;The MIDI track, copied into attic at load and played from there.
;
;It used to be played straight off the card, which put an SD read
;inside the IRQ and cost a late tick every time a sector boundary
;fell in a busy bar.  A game embedding benito would have the song
;resident anyway, so this is what the deployment looks like.
;
;Base and length are kept so a restart is a pointer assignment
;rather than another trip to the card.
valRenSBas0:
	.dword		$00000000
valRenSLen0:
	.dword		$00000000
valRenSEnd0:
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
resetSong:
;-----------------------------------------------------------
		SEI
		LDA	#$00
		STA	flgRenLoad

;	UNCONDITIONALLY.  This used to run only when flgRenPlay was
;	set, which reads as an optimisation - why stop something
;	that is not playing - and is not one, because benitoStop
;	does far more than stop sound.  _benitoInitCtrl inside it
;	resets the pitch bend and its range, the RPN state,
;	expression, the pedal, the modulation depth and the LFO for
;	all sixteen channels.
;
;	And flgRenPlay is cleared at the END OF A TRACK without
;	benitoStop being called - handleEvent does it directly,
;	unlike the failure path beside it, which stops properly.  So
;	the ordinary case of playing one song to its end and loading
;	another skipped the controller reset altogether, and the new
;	song began with the old one's expression and bend standing.
;
;	Idempotent, and stopping a synth that is not playing costs a
;	handful of register writes once per load.
		JSR	benitoStop

		LDA	#$00
		STA	flgRenPlay
		STA	flgRenRsrt

		STA	valRenLstS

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

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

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

;	findTrack leaves the track's length in valRenBuf0 and the file
;	sitting on its first byte.  Take the whole thing into attic now,
;	so that nothing in the tick ever touches the card again.
;
;	It goes at VAL_REN_SONGSTRT, which is in attic - see the note
;	there.  Attic is slow RAM and this is read a byte at a time from
;	inside the IRQ, so it is the tightest thing the engine does; it
;	is in attic anyway because chip RAM belongs to whoever embeds us.
		LDA	#$31
		STA	valRenErr0

		LDA	#<.loword(VAL_REN_SONGSTRT)
		STA	valRenSBas0
		LDA	#>.loword(VAL_REN_SONGSTRT)
		STA	valRenSBas0 + 1
		LDA	#<.hiword(VAL_REN_SONGSTRT)
		STA	valRenSBas0 + 2
		LDA	#>.hiword(VAL_REN_SONGSTRT)
		STA	valRenSBas0 + 3

		__REN_MOV_MEM32_MEM32	valRenSLen0, valRenBuf0

;	Would it walk off the end of attic?  Checked once, here, rather
;	than on every byte written.
		CLC
		LDA	valRenSBas0
		ADC	valRenSLen0
		STA	valRenTmp0
		LDA	valRenSBas0 + 1
		ADC	valRenSLen0 + 1
		STA	valRenTmp0 + 1
		LDA	valRenSBas0 + 2
		ADC	valRenSLen0 + 2
		STA	valRenTmp0 + 2
		LDA	valRenSBas0 + 3
		ADC	valRenSLen0 + 3
		STA	valRenTmp0 + 3

		LDA	valRenTmp0 + 3
		CMP	#(VAL_REN_SONGEND >> 24) & $FF
		BCC	@fits0
		LBNE	@fail0
		LDA	valRenTmp0 + 2
		CMP	#(VAL_REN_SONGEND >> 16) & $FF
		LBCS	@fail0

@fits0:
;	Copy it, a byte at a time, exactly the way felicity brings a
;	patch payload in.  This is load time and nobody is listening.
		LDA	#$32
		STA	valRenErr0

		__REN_MOV_MEM32_MEM32	ptrPatchTemp, valRenSBas0

		LDZ	#$00

@copy0:
		LDA	valRenBuf0
		ORA	valRenBuf0 + 1
		ORA	valRenBuf0 + 2
		ORA	valRenBuf0 + 3
		BEQ	@copied0

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		LBCS	@fail0

		NOP
		STA	(ptrPatchTemp), Z

		INZ
		BNE	@less0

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

@less0:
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

		JMP	@copy0

@copied0:
		JSR	rewindSong

		LDA	#$30
		STA	valRenErr0

		JSR	readVariLen
		LBCS	@fail0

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
rewindSong:
;-----------------------------------------------------------
;	Back to the first byte of the track.  This is the whole of what a
;	restart needs now - it used to mean closing the file, reopening
;	it and reading the entire thing off the card again.

		__REN_MOV_MEM32_MEM32	ptrRenSong32, valRenSBas0

		CLC
		LDA	valRenSBas0
		ADC	valRenSLen0
		STA	valRenSEnd0
		LDA	valRenSBas0 + 1
		ADC	valRenSLen0 + 1
		STA	valRenSEnd0 + 1
		LDA	valRenSBas0 + 2
		ADC	valRenSLen0 + 2
		STA	valRenSEnd0 + 2
		LDA	valRenSBas0 + 3
		ADC	valRenSLen0 + 3
		STA	valRenSEnd0 + 3

		RTS


;-----------------------------------------------------------
readSongByte:
;-----------------------------------------------------------
;	The next byte of the track, from attic, in .A - carry SET when
;	there is none left, which is the same answer bigglesReadByte gave
;	at end of file and is why none of the callers had to change.
;
;	.X, .Y and .Z all survive, because the callers hold indexes and
;	counters across this.  The card reader did the same.

;	End of track is the cursor reaching the end.  Testing the SECOND
;	byte first is what makes this cheap - the two differ there
;	everywhere except the last 256 bytes of the track, so a normal
;	read pays one compare and a branch and no arithmetic at all.
		LDA	ptrRenSong32 + 1
		CMP	valRenSEnd0 + 1
		BNE	@go0
		LDA	ptrRenSong32 + 2
		CMP	valRenSEnd0 + 2
		BNE	@go0
		LDA	ptrRenSong32 + 3
		CMP	valRenSEnd0 + 3
		BNE	@go0
		LDA	ptrRenSong32
		CMP	valRenSEnd0
		BEQ	@out0

@go0:
;	The byte survives the cursor advance because INC works on memory
;	and leaves .A alone - which is why there is no PHA here.
		PHZ
		LDZ	#$00
		NOP
		LDA	(ptrRenSong32), Z
		PLZ

		INC	ptrRenSong32
		BNE	@done0
		INC	ptrRenSong32 + 1
		BNE	@done0
		INC	ptrRenSong32 + 2
		BNE	@done0
		INC	ptrRenSong32 + 3

@done0:
		CLC

		RTS

@out0:
		SEC

		RTS


;-----------------------------------------------------------
skipSongBytes:
;-----------------------------------------------------------
;	Step over valRenBuf0 bytes of the track, the way readSkipBytes
;	does for a file - carry SET if the track does not have that many
;	left, which is the same answer it gave at end of file.
;
;	This has to exist rather than reuse readSkipBytes, because that
;	one reads the CARD and still has load time callers in findChunk.
;	Pointing it at attic would break the chunk walk; leaving the
;	skip pointed at it broke playback, silently, one byte at a time.
;
;	It is also cheaper: a cursor add rather than a read and discard
;	per byte.

;	Where would this land?  Work it out once, refuse if it is past
;	the end, and only then commit it to the cursor.
		CLC
		LDA	ptrRenSong32
		ADC	valRenBuf0
		STA	valRenTmp0
		LDA	ptrRenSong32 + 1
		ADC	valRenBuf0 + 1
		STA	valRenTmp0 + 1
		LDA	ptrRenSong32 + 2
		ADC	valRenBuf0 + 2
		STA	valRenTmp0 + 2
		LDA	ptrRenSong32 + 3
		ADC	valRenBuf0 + 3
		STA	valRenTmp0 + 3

		SEC
		LDA	valRenSEnd0
		SBC	valRenTmp0
		LDA	valRenSEnd0 + 1
		SBC	valRenTmp0 + 1
		LDA	valRenSEnd0 + 2
		SBC	valRenTmp0 + 2
		LDA	valRenSEnd0 + 3
		SBC	valRenTmp0 + 3
		BCC	@out0

		__REN_MOV_MEM32_MEM32	ptrRenSong32, valRenTmp0

		CLC

		RTS

@out0:
		SEC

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
		JSR	readSongByte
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
;	How much of a modulation step this tick is worth, 16.16.  The
;	divide leaves the whole part at $D76C and the fraction at
;	$D768, most significant byte last - so the two bytes either
;	side of $D76C are exactly the 16.16 answer, in order.
		__REN_DIV_MEM32_MEM16 valRenMSPP, valRenModUS

		LDA	$D76A
		STA	valRenModInc
		LDA	$D76B
		STA	valRenModInc + 1
		LDA	$D76C
		STA	valRenModInc + 2
		LDA	$D76D
		STA	valRenModInc + 3

;	A tempo fast enough to round this to nothing would stop every
;	time driven thing dead rather than slow it, so floor it at the
;	smallest fraction there is.  Same guard, and the same reason,
;	as the one benitoSetLFORate used to carry.
		LDA	valRenModInc
		ORA	valRenModInc + 1
		ORA	valRenModInc + 2
		ORA	valRenModInc + 3
		BNE	@setit0

		LDA	#$01
		STA	valRenModInc

@setit0:
		JSR	reneSetTimer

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

;	The audio DMA's alarm shares this line with Timer B, and
;	reading $DC0D below acknowledges only the CIA - so this
;	has to run whether or not the timer fired.
	.if	DEF_DEV_DAC
		JSR	sandyIRQ
	.endif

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

	.if	DEF_SYN_RASTDBG
		LDA	#$01
		STA	$D020
	.endif

;	Only while it is PLAYING.  Loading holds SEI for long
;	stretches, so ticks are genuinely missed - but the entry that
;	runs after the CLI is a short one, and timing it says nothing
;	about anything.  Worse, it says it confidently: the peak and
;	the late count would both be describing the loader.
;
;	No matching benitoTimeIn means benitoTimeOut measures
;	nothing, so the one test covers both ends.
		LDA	flgRenPlay
		AND	#$7F
		BEQ	@notime

		JSR	benitoTimeIn

@notime:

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

	.if	DEF_SYN_BEATS
;	One tick off the beat.  Sixteen bit because the PPQN is, and
;	decremented before it is tested so the FIRST playing tick lands
;	on beat one - which is where an event at tick zero happens.
		LDA	cntRenPPQ
		BNE	@beat0

		DEC	cntRenPPQ + 1

@beat0:
		DEC	cntRenPPQ

		LDA	cntRenPPQ
		ORA	cntRenPPQ + 1
		BNE	@loop0

		LDA	valBenPPQN
		STA	cntRenPPQ
		LDA	valBenPPQN + 1
		STA	cntRenPPQ + 1

		INC	cntRenBeat
		BNE	@beat1

		INC	cntRenBeat + 1

@beat1:
		LDA	#$01
		STA	flgRenBeat
	.endif

@loop0:
		LDA	cntRenNEvt
		ORA	cntRenNEvt + 1
		ORA	cntRenNEvt + 2
		ORA	cntRenNEvt + 3

		BNE	@update0

	.if	DEF_SYN_RASTDBG
		LDA	$D020
		PHA
		LDA	#$0E
		STA	$D020
	.endif

		JSR	handleEvent
		LBCS	@fail0

	.if	DEF_SYN_RASTDBG
		PLA
		STA	$D020
	.endif

		LDA	flgRenRsrt
		LBNE	@finish

		JSR	readVariLen
		LBCS	@fail0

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
		JSR	benitoDrainEvents

		JSR	benitoPulse

;	The modulation clock, which is NOT the tick.
;
;	Everything benitoModulate steps is calibrated in real time -
;	the envelope table is in milliseconds, the vibrato in Hz - and
;	the tick is not: it follows the tempo and the PPQN.  Calling
;	modulate once per tick therefore scaled every one of those
;	times by 250/tickrate, which measured 30% slow at 120bpm and
;	96 PPQN and would be four times FAST at 480.
;
;	So the tick earns a fraction of a modulation step and runs the
;	whole ones it has earned.  Above 250Hz of ticks most run none;
;	below it some run two.  Delia divides its 1ms interrupt down to
;	the same rate, so the two programs now agree about what a
;	millisecond in a table means.
		CLC
		LDA	valRenModAcc
		ADC	valRenModInc
		STA	valRenModAcc
		LDA	valRenModAcc + 1
		ADC	valRenModInc + 1
		STA	valRenModAcc + 1
		LDA	valRenModAcc + 2
		ADC	valRenModInc + 2
		STA	valRenModAcc + 2
		LDA	valRenModAcc + 3
		ADC	valRenModInc + 3
		STA	valRenModAcc + 3

;	The whole part is what is owed.  Capped, because an interrupt
;	with no ceiling on its work is a late tick waiting to happen -
;	and only a file under about 16 PPQN can reach the ceiling.
		LDA	valRenModAcc + 3
		BNE	@mod0

		LDA	valRenModAcc + 2
		CMP	#VAL_SYN_MODMAX
		BCC	@mod1

@mod0:
		LDA	#VAL_SYN_MODMAX

@mod1:
		TAX
		BEQ	@mod3

;	Spent, including anything the cap threw away - carrying a debt
;	the next tick cannot pay either would only grow it.
		LDA	#$00
		STA	valRenModAcc + 2
		STA	valRenModAcc + 3

@mod2:
		PHX
		JSR	benitoModulate
		PLX

		DEX
		BNE	@mod2

@mod3:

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
		LBNE	@loop0

@finish:
;		LDA	#%11111101
;		LDA	#%10000010
;		STA	$DC0D

@done:
		JSR	benitoTimeOut

	.if	DEF_SYN_RASTDBG
;	The border is this IRQ's own instrument: black between entries,
;	white while it works, and RED from the first time it ran late.
;
;	flgRenLate itself is NOT behind the flag - it is the verdict on
;	whether the player kept up, and something wants to read it back
;	whether or not anybody is watching the screen.
		LDA	flgRenLate
		BEQ	@black

		LDA	#$02
		STA	$D020

		JMP	@restore

@black:
		LDA	#$00
		STA	$D020
	.endif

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
		JSR	readSongByte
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

		JSR	readSongByte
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

		JSR	readSongByte
		BCS	@exit

		STA	valRenTmpo + 2

		JSR	readSongByte
		BCS	@exit

		STA	valRenTmpo + 1

		JSR	readSongByte
		BCS	@exit

		STA	valRenTmpo

		JSR	reneCalcTimer
		CLC

@exit:
		RTS


;-----------------------------------------------------------
readTimeSig:
;-----------------------------------------------------------
		JSR	readSongByte
		BCS	@exit

		JSR	readSongByte
		BCS	@exit

		JSR	readSongByte
		BCS	@exit

		JSR	readSongByte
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
		JSR	readSongByte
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
		JSR	skipSongBytes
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
		JSR	skipSongBytes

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
