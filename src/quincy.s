;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

;===========================================================
;Quincy
;===========================================================
;
;Clock calibration.  Measures the CIA tick rate and the SID
;oscillator clock SEPARATELY, on the machine.
;
;Why this exists: those two rates used to be one constant, used
;multiplied in _benitoCalcSIDFreq and reciprocally in
;reneSetTimer.  That is self consistent only when
;Fsid * Fcia = 10^12, so a value fitted by ear was always a
;compromise and could never say which half it had got right.
;See doc/CLOCKS.md.
;
;THE REFERENCE IS THE AUDIO DMA.  The raster is the cross check.
;
;That is the opposite of what this file said for a while, and the
;reversal is worth recording because both objections to the DMA
;turned out to be answerable.
;
;The first was that the DMA is not unbound from the CPU: it takes
;the bus, blocks the CPU while it does, and has its own yielding
;rules, so its play pointer might advance on fetches rather than on
;the clock.  Running the same span at eight times the rate settles
;it - hardware returned 991258 and 991259, one apart in a million.
;The accumulator is CLOCKED.
;
;The second looked fatal: $D72A-$D72C appeared not to read back as a
;play pointer, and a wait for it fell through in four microseconds.
;That was OUR bug.  $D721-$D723 is the RESTART address; the play
;offset is $D72A-$D72C and has to be written separately, which
;_benitoNoteOn does and this did not.  The channel was carrying on
;from wherever the last sample had left it.
;
;So the DMA wins, because it is timed off the fixed 40.5MHz system
;clock and assumes NOTHING about the video.  The raster assumes a
;frame rate, and on NTSC that assumption was 0.19% wrong - which is
;precisely how the frame rate got measured instead: DMA Fcia divided
;by raster ticks per frame gave 59.826Hz, the C64 NTSC rate, on the
;nose.
;
;The raster still earns its place.  It has no bus arbitration in it
;at all, it is what CIA TICKS/FRAME comes from, and on a core with
;no readable play pointer it is the only thing left - which is why
;its figure is still computed and still shown.
;
;===========================================================


;Frames to count.  400 is about eight seconds either side of the
;Atlantic, which puts one tick of resolution at 0.00002%.
VAL_QNC_FRAMES		=	400

;Fcia = ticks * framerate / VAL_QNC_FRAMES, and that factor
;pre-multiplied by 2^32 is a 0.32 constant, so Fcia is the high 32
;bits of ticks * this.
;
;	PAL   50.000 / 400 * 2^32 = 536870912 exactly
;	NTSC  59.940 / 400 * 2^32 = 643600849
;
;THESE ARE ASSUMPTIONS, and on NTSC hardware the assumption was
;WRONG - the core runs the C64 rate, 59.826, not 59.940, so this
;reads 0.19% high.  It is kept as a cross check rather than
;corrected because the DMA figure needs no frame rate at all and is
;what the report actually offers to paste.  FRAMES/SEC X1000 is the
;measured rate; if it does not say 50000 or 59940 then this line is
;out by that ratio and the DMA line is the one to believe.
VAL_QNC_KFPAL		=	536870912
VAL_QNC_KFNTSC		=	643600849

;Oscillator 3 readback.  A frequency of 256 makes the accumulator
;wrap every 2^24/256 = 65536 SID clocks, about 15Hz, and 64 of those
;is a shade over four seconds.
;
;	Fsid = N * 2^24 * Fcia / (Fn * ticks)
;	     = 2^22 * Fcia / ticks     for N = 64, Fn = 256
;
;SIXTY FOUR, TWICE, rather than 128 once - same total time, and the
;two results have to agree.
;
;A newer core reported Fsid 1244377 against a CIA of 1020785, a ratio
;of 1.219 where every other measurement gave exactly 1.000000.  The
;ear said the SID was fine at the CIA figure, so the READBACK was
;wrong by 22% - and OSC 3 WRAPS said 128, because that only ever
;meant the loop finished, not that it had measured anything.  A
;constant three and a half semitones out passed the check.
;
;Two passes that must agree is the same rule the raster already
;lives under, and for the same reason.
VAL_QNC_SIDFN		=	256
VAL_QNC_OSC3N		=	64
VAL_QNC_OSC3SC		=	$00400000

;How far apart the two SID passes may be before the readback is
;called unusable.  1024 Hz on a megahertz is 0.1% - far tighter than
;anything that would matter musically, far looser than the jitter
;between two honest passes.
VAL_QNC_SIDTOL		=	$04

;The border while calibrating, for a build with no screen to report on.
;
;Two passes that must agree, then the answer: GREEN took the measurement,
;RED fell back to the compiled constant and the tuning is then only as
;good as whichever core that constant was written for.
VAL_QNC_BRDP1		=	$0F		; light grey, first pass
VAL_QNC_BRDP2		=	$0E		; light blue, second pass
VAL_QNC_BRDOK		=	$05		; green, measured
VAL_QNC_BRDNO		=	$02		; red, assumed

;Frames per fade step, and how long the answer stays up.
VAL_QNC_FADEHLD		=	2
VAL_QNC_BRDHOLD		=	28

;How long a single half cycle of osc 3 may take before the readback
;is declared dead, in units of 65536 polls.  A real half cycle is
;about 32ms; fifteen of these is a good deal longer and still a
;blink to a human.
VAL_QNC_SPINMX		=	$0F

;The probe channel's rate and the bank it walks.  It reads whatever
;is in that memory and the volume is held at zero, so nothing is
;heard - only whether the pointer moves.
VAL_QNC_RATE24		=	1676
VAL_QNC_DMABANK		=	$03

;Fcia = ticks * RATE24 * 40500000 / 2^39 over a 32768 byte span, and
;that factor pre-multiplied by 2^32 is a 0.32 constant:
;
;	1676 * 40500000 / 128 = 530296875, exactly
;
;so Fcia is the high 32 bits of ticks * this.  1676 walks the span
;in about eight seconds, and is divisible by four, which is what
;makes the constant come out whole.
VAL_QNC_KFDMA		=	530296875

;AND THE SAME SPAN AT EIGHT TIMES THE MEMORY TRAFFIC.
;
;The audio DMA is not unbound from the CPU: it takes the bus to
;fetch, it blocks the CPU while it does, and it has its own
;yielding rules.  So "the pointer advances at the rate register's
;rate" is an ASSUMPTION - true if the rate accumulator is clocked,
;false if it only advances when a fetch actually lands.
;
;13400 walks the same 32768 bytes in a single second instead of
;eight, which is eight times the fetches and eight times the chance
;to be delayed.  If the accumulator is gated the two runs disagree
;and the DMA is not a timebase; if they agree it is.  One extra
;second to settle it.
;
;	13400 * 40500000 / 128 = 4239843750, exactly, and still
;	inside 32 bits - which is what caps the fast rate.
VAL_QNC_RATEB		=	13400
VAL_QNC_KFDMAB		=	4239843750

;The measured span, from play pointer mid-byte $40 to $C0.  Both
;ends are far from the start and the end of the walk, so nothing is
;timed while the channel is starting or stopping.
VAL_QNC_MIDLO		=	$40
VAL_QNC_MIDHI		=	$C0

;How long to wait for the pointer before giving up, in units of 16
;million polls.  The honest wait is about eight seconds; this is
;several times that, and it is the difference between a nought on
;the screen and a hang.
VAL_QNC_PTRMX		=	$08

;The OPL timer measurement.  Timer 1 ticks at fs/4 on a real part,
;so one period at preset 0 is 256 ticks - 1024/fs seconds, about
;20.6ms at the AdLib rate - and sixty four of them is a shade over
;1.3 seconds.
;
;	fs = N * 1024 * Fcia / ticks
;
;N * 1024 * 256 premultiplied keeps the divide's quotient well
;clear of the bottom of its range, the same worry _quincySIDPass
;has, and the extra 256 is taken back off by reading the product
;one byte higher.  So the answer comes out in whole Hz, which at
;50kHz is 0.035 cents - far finer than anything that matters.
VAL_QNC_OPLN		=	64
VAL_QNC_OPLSC		=	$01000000

;How long one timer period may take before the timers are called
;absent, in units of 65536 polls.  A real period is about 20.6ms;
;this is an order of magnitude past that and still a blink.  It is
;the difference between a nought on the screen and a hang, the
;same as VAL_QNC_SPINMX.
VAL_QNC_OPLMX		=	$10

;How far apart the two startup passes may be before the measurement
;is refused and the compiled constants stand.  1024 Hz on a
;megahertz is 0.1%, about 1.7 cents - well inside anything audible,
;and hundreds of times looser than the 17 parts per million the two
;passes actually differed by on hardware.
VAL_QNC_CALTOL		=	$04


;-----------------------------------------------------------
quincyAutoCal:
;-----------------------------------------------------------
;	Measure the clock at startup and USE it, so the constants in
;	benito.s are only ever a fallback.
;
;	This exists because the clocks turned out to be per core.  Two
;	MEGA65 cores measured 991258 and 1020785 for NTSC - 3% apart,
;	which is half a semitone of tuning and three seconds a minute of
;	drift.  Editing a source constant after every core update is not
;	a workable answer; measuring at boot is.
;
;	Two seconds, both passes at the FAST rate.  The fast span was
;	within 17 parts per million of the slow one on every core tried,
;	which is a thirtieth of a cent - so the eight second run buys
;	nothing here and only the agreement between two passes matters.
;
;	Fsid is set EQUAL to Fcia.  That is not a guess: it measured
;	exactly equal on three of the four core-and-standard
;	combinations, and on the fourth the oscillator 3 readback was
;	demonstrably lying - the ear said the CIA figure was right.  The
;	readback is not trustworthy enough to calibrate from, and there
;	is nothing else that can measure the SID clock directly.


;	We cannot use CLI at the end of this routine specifically because
;	it kills us coming from the exomizer/BASIC 65 as we haven't yet 
;	set the IRQ vectors!  How this ever worked, I don't know...
		PHP
		SEI

;	The player's IRQ is not running yet at boot, but be explicit -
;	this borrows the CIA
		LDA	#%01111111
		STA	$DC0D

;	Seed the fallbacks for this standard first, so a failed
;	measurement leaves something sensible behind
		LDA	$D06F
		AND	#$80
		BEQ	@pal

		__REN_MOV_MEM32_MEM32	valBenSIDCS, valQncDefSN
		__REN_MOV_MEM32_MEM32	valBenCIACS, valQncDefCN

		JMP	@meas

@pal:
		__REN_MOV_MEM32_MEM32	valBenSIDCS, valQncDefSP
		__REN_MOV_MEM32_MEM32	valBenCIACS, valQncDefCP

@meas:
		LDA	#$00
		STA	valBenCalOK

;	Two seconds of nothing at boot is indistinguishable from a hang,
;	so say what is going on before it starts.  A build with no
;	screen has nowhere to say it and simply waits.
	.if	DEF_SYN_SHOW
		LDA	#<strQncCalW
		STA	ptrTemp0
		LDA	#>strQncCalW
		STA	ptrTemp0 + 1

		JSR	_quincyCalMsg
	.else
;	No screen to say it on, so say it on the BORDER.  $D020 is a
;	fixed register - one of it, at one address, on every machine -
;	where a screen is a pointer that could be anywhere or nowhere.
;	That is the whole difference, and it is why the engine may use
;	one and never the other.
		LDA	$D020
		STA	valQncBordSv

		LDX	#$00
		JSR	_quincyBordUp

		LDA	#VAL_QNC_BRDP1
		STA	$D020
	.endif

		LDA	#<(VAL_QNC_RATEB)
		STA	valQncRate
		LDA	#>(VAL_QNC_RATEB)
		STA	valQncRate + 1

		__REN_MOV_MEM32_MEM32	valQncK, valQncKDB

		JSR	_quincyMeasDMA

		LDA	valQncFciaD
		ORA	valQncFciaD + 1
		ORA	valQncFciaD + 2
		ORA	valQncFciaD + 3
		LBEQ	@done

		__REN_MOV_MEM32_MEM32	valQncFcD2, valQncFciaD

	.if	.not DEF_SYN_SHOW
		LDA	#VAL_QNC_BRDP2
		STA	$D020
	.endif

		JSR	_quincyMeasDMA

		LDA	valQncFciaD
		ORA	valQncFciaD + 1
		ORA	valQncFciaD + 2
		ORA	valQncFciaD + 3
		LBEQ	@done

;	The two passes must agree.  Same rule as everywhere else here,
;	and the only thing standing between a bad reading and a synth
;	that is quietly out of tune.
		SEC
		LDA	valQncFcD2
		SBC	valQncFciaD
		STA	valQncTmp32
		LDA	valQncFcD2 + 1
		SBC	valQncFciaD + 1
		STA	valQncTmp32 + 1
		LDA	valQncFcD2 + 2
		SBC	valQncFciaD + 2
		STA	valQncTmp32 + 2
		LDA	valQncFcD2 + 3
		SBC	valQncFciaD + 3
		STA	valQncTmp32 + 3

		LDA	valQncTmp32 + 2
		ORA	valQncTmp32 + 3
		BNE	@negt

		LDA	valQncTmp32 + 1
		CMP	#VAL_QNC_CALTOL
		LBCC	@take

		JMP	@done

@negt:
		LDA	valQncTmp32 + 2
		AND	valQncTmp32 + 3
		CMP	#$FF
		LBNE	@done

		LDA	valQncTmp32 + 1
		CMP	#($100 - VAL_QNC_CALTOL)
		LBCC	@done

@take:
		__REN_MOV_MEM32_MEM32	valBenCIACS, valQncFciaD
		__REN_MOV_MEM32_MEM32	valBenSIDCS, valQncFciaD

		LDA	#$01
		STA	valBenCalOK

@done:
		LDA	#$00
		STA	$D720

;	And say how it went.  MEASURED means the clock came off this
;	machine; ASSUMED means the compiled fallback is running and the
;	tuning is only as good as whichever core it was written for.
;
;	Reporting only, and the one place quincyAutoCal reaches outside
;	quincy - so a build with no screen keeps the measurement and
;	loses the message.  valBenCalOK still says which happened.
	.if	DEF_SYN_SHOW
		LDA	valBenCalOK
		BEQ	@assumed

		LDA	#<strQncCalM
		STA	ptrTemp0
		LDA	#>strQncCalM
		STA	ptrTemp0 + 1

		JMP	@show

@assumed:
		LDA	#<strQncCalA
		STA	ptrTemp0
		LDA	#>strQncCalA
		STA	ptrTemp0 + 1

@show:
		JSR	_quincyCalMsg

		__REN_MOV_MEM32_MEM32	numConvVAL32, valBenCIACS

		LDA	#<(ADDR_SCREEN + (80 * 24) + 20)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 24) + 20)
		STA	numConvHeapPtr + 1

		JSR	numConvPRT32
	.else
		LDA	valBenCalOK
		BEQ	@bass0

		LDA	#VAL_QNC_BRDOK

		BRA	@bshow0

@bass0:
		LDA	#VAL_QNC_BRDNO

@bshow0:
		STA	$D020

		LDX	#VAL_QNC_BRDHOLD
@bhold0:
		PHX
		JSR	_quincyWaitFrame
		PLX
		DEX
		BNE	@bhold0

		JSR	_quincyBordDn

		LDA	valQncBordSv
		STA	$D020
	.endif

;	Can't CLI unless it was already safe to - see above.
		;CLI
		PLP

		RTS


;-----------------------------------------------------------
_quincyCalMsg:
;-----------------------------------------------------------
	.if	DEF_SYN_SHOW
;	The pascal string at ptrTemp0 along the bottom line.

		LDA	#<(ADDR_SCREEN + (80 * 24))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 24))
		STA	ptrScreen + 1

		JMP	displayPString
	.endif


;-----------------------------------------------------------
;	The interactive calibration report.  Needs basil to print and
;	felicity's reneSetTimer to put the clock back, so it is a
;	program's and not the engine's.
	.if	DEF_SYN_SHOW
;-----------------------------------------------------------
quincyCalibrate:
;-----------------------------------------------------------
;	Playback must be stopped - this takes the CIA away from the
;	player and hands it back at the end.

		SEI

;	Thirty five seconds with the screen taken.  Nothing has to put
;	this back: reaching the main loop again is what clears it.
		LDA	#VAL_SYN_ST_TEST
		STA	valSynStat

;	The player's own IRQ source, off while its timer is borrowed
		LDA	#%01111111
		STA	$DC0D

;	Eight lines of report will not fit politely beside the player's
;	display on a 25 row screen, so the test takes the screen.  What
;	it leaves is the report, which is the point - nothing redraws
;	over it until the next thing that sets flgRenDirty.
		JSR	initScreen

		JSR	_quincyBanner

;	Latch the standard once.  Everything below needs it - the scale
;	factor, and the names the constants are printed under.
		LDA	$D06F
		AND	#$80
		STA	valQncNTSC

;	Twice, because the first thing anyone asks of a measurement is
;	whether it repeats.  Two ticks/frame figures side by side on the
;	screen answer that without anyone having to write a number down
;	and run it again.
		JSR	_quincyMeasRaster

		__REN_MOV_MEM32_MEM32	valQncFrTk1, valQncFrTk

		JSR	_quincyMeasRaster

;	Keep the raster figure aside.  It is a CROSS CHECK, not the
;	answer - it is the only number here that assumes a frame rate,
;	and on NTSC that assumption turned out to be 0.19% wrong.
		__REN_MOV_MEM32_MEM32	valQncFcR, valQncFcia

		JSR	_quincyCheckRas

;	The DMA, twice, at rates eight times apart.  Agreement says its
;	rate accumulator is clocked rather than gated on getting the
;	bus, which is the one thing that could still make it a bad
;	timebase.
		LDA	#<(VAL_QNC_RATE24)
		STA	valQncRate
		LDA	#>(VAL_QNC_RATE24)
		STA	valQncRate + 1

		__REN_MOV_MEM32_MEM32	valQncK, valQncKDA

		JSR	_quincyMeasDMA

;	Stash it - the fast run below writes the same place
		__REN_MOV_MEM32_MEM32	valQncFcD2, valQncFciaD

		LDA	#<(VAL_QNC_RATEB)
		STA	valQncRate
		LDA	#>(VAL_QNC_RATEB)
		STA	valQncRate + 1

		__REN_MOV_MEM32_MEM32	valQncK, valQncKDB

		JSR	_quincyMeasDMA

		__REN_MOV_MEM32_MEM32	valQncFcD8, valQncFciaD

;	Put the SLOW run back - a longer window and less to argue with,
;	and it is what the frame rate is worked out from
		__REN_MOV_MEM32_MEM32	valQncFciaD, valQncFcD2

		JSR	_quincyFrameRate

;	The DMA figure assumes NOTHING about the video, so where it
;	exists it is the answer and the raster figure is only the check.
;	Where it does not - a core with no readable play pointer - the
;	raster figure stands on its assumed frame rate, which is why it
;	is still computed at all.
		LDA	valQncFciaD
		ORA	valQncFciaD + 1
		ORA	valQncFciaD + 2
		ORA	valQncFciaD + 3
		BEQ	@keepras

		__REN_MOV_MEM32_MEM32	valQncFcia, valQncFciaD

@keepras:
;	SID comes LAST, because Fsid is measured as a ratio against the
;	CIA and inherits whatever Fcia it is given.  Measured before the
;	DMA it inherited the raster's 0.19% error along with it.
		JSR	_quincyMeasSID

	.if	DEF_SYN_OPLCAL
;	And the OPL, which is a ratio against Fcia the same way.
		JSR	_quincyMeasOPL
	.endif

		JSR	_quincyReport

		JSR	_quincyRelease

		LDA	#%01111111
		STA	$DC0D
		LDA	#%10000010
		STA	$DC0D

		JSR	reneSetTimer

		CLI

		RTS
	.endif


	.if	DEF_SYN_DMABENCH
	.assert	DEF_SYN_TIMES, error, "DEF_SYN_DMABENCH needs DEF_SYN_TIMES - the bench reads CIA#2 through _benitoTimeRd"

;How many jobs each figure is averaged over.  A power of two,
;because the divide at the end of _quincyDMATime is a shift - and
;the assert is what keeps the two agreeing.
VAL_QNC_DMAREPS		=	8
VAL_QNC_DMASHFT		=	3
	.assert	(1 << VAL_QNC_DMASHFT) = VAL_QNC_DMAREPS, error, "VAL_QNC_DMASHFT does not divide by VAL_QNC_DMAREPS"

;Where the bench reads its CHIP case from: ring 2, so a job of up
;to a whole ring cannot overlap ring 0 underneath it.
VAL_QNC_DMACHIP		=	VAL_SND_CHNKBAS + (2 * VAL_SND_RING)

	.macro	__QNC_DMA_SET	src, size, step
		LDA	#<(size)
		STA	valSndTake
		LDA	#>(size)
		STA	valSndTake + 1

		LDA	#<(step)
		STA	valQncDMAStp
		LDA	#>(step)
		STA	valQncDMAStp + 1
		LDA	#(((step) >> 16) & $FF)
		STA	valQncDMAStp + 2
		LDA	#(((step) >> 24) & $FF)
		STA	valQncDMAStp + 3

		LDA	#<(src)
		STA	ptrSndSrc
		LDA	#>(src)
		STA	ptrSndSrc + 1
		LDA	#(((src) >> 16) & $FF)
		STA	ptrSndSrc + 2
		LDA	#(((src) >> 24) & $FF)
		STA	ptrSndSrc + 3
	.endmacro

	.macro	__QNC_DMA_ROW	str, row
		LDA	#<str
		STA	ptrTemp0
		LDA	#>str
		STA	ptrTemp0 + 1

		LDX	#row
		JSR	_quincyRow
	.endmacro


;-----------------------------------------------------------
quincyDMABench:
;-----------------------------------------------------------
;	What one DMA job costs, at the sizes sandy uses.
;
;	sandyPoll holds interrupts off across a refill and its worst
;	pass measured 1771 CIA counts against a 4726 count tick.  An
;	F018 job takes the bus and STOPS THE CPU while it runs, so
;	that time is held whether or not the I flag is set - which
;	makes the size of a job, and not the SEI around it, the only
;	lever there is.
;
;	Four sizes on one source separate the fixed setup from the
;	per byte cost, and three more rows say which part is slow:
;
;	  ATTIC SEQ   the streaming case - $08000000, where samples
;	              live, each rep carrying on from the last
;	  ATTIC COLD  the same size with every rep 64K further on.
;	              THE WORKING FIGURE: the poll serves one channel
;	              a pass, so consecutive jobs land in four
;	              different samples and no job has a run in front
;	              of it
;	  CHIP        the same job out of bank 1, to price attic
;	  FILL        no source fetch at all, so the write side alone
;
;	It runs _sandyCopyFrom and _sandyPad, the production paths,
;	rather than a list of its own.  A bench that measures
;	something the player does not do is worse than no bench, and
;	the setup cost is part of what is being asked.
;
;	It fills ring 0 with rubbish and reads the chip case out of
;	ring 2, so it MUST NOT run while a channel is sounding.  The
;	caller enforces that, exactly as it does for the clock test.
;	Nothing has to clean up afterwards: a channel that starts is
;	filled from its sample before it is enabled.

		SEI

		LDA	#VAL_SYN_ST_TEST
		STA	valSynStat

;	Eight lines of report do not fit beside the player's own
;	display, so the test takes the screen and leaves the report
;	standing until something sets flgRenDirty.
		JSR	initScreen

		LDA	#<(ADDR_SCREEN)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN)
		STA	ptrScreen + 1

		LDA	#<strQncDMAB
		STA	ptrTemp0
		LDA	#>strQncDMAB
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + 80)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + 80)
		STA	ptrScreen + 1

		LDA	#<strQncDMAC
		STA	ptrTemp0
		LDA	#>strQncDMAC
		STA	ptrTemp0 + 1

		JSR	displayPString

;	Every job writes to ring 0, which is set once and left.
		LDA	valSndRingAdr0
		STA	ptrSndDst
		LDA	valSndRingAdr0 + 1
		STA	ptrSndDst + 1
		LDA	valSndRingAdr0 + 2
		STA	ptrSndDst + 2
		LDA	valSndRingAdr0 + 3
		STA	ptrSndDst + 3

		LDA	#$00
		STA	flgQncDMAFil

;	Attic, four sizes, SEQUENTIALLY - each rep picks up where the
;	last one ended, which is what a streaming refill does as it
;	works through a sample.  256 and 4096 are what split the fixed
;	setup from the per byte cost; 1024 and 2048 say whether the
;	line between them is actually straight.
		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $0100, $0100
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA1, $02

		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $0400, $0400
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA2, $03

		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $0800, $0800
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA3, $04

		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $1000, $1000
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA4, $05

;	The same 4096 COLD - every rep 64K further on, so no rep has a
;	run in front of it.  This is the note on case: _sandyBegin
;	fills half 0 from a sample the streamer has not been reading,
;	and a loop rewind jumps back the same way.
;
;	This against the row above IS the sequential optimisation.
;
;	COLD is the one to read.  sandyPoll serves ONE CHANNEL A
;	PASS, so consecutive jobs read four different places in four
;	different samples - the run is broken BETWEEN jobs even when
;	every channel is streaming forward.  SEQ is the optimistic
;	bound and not the working figure.
		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $1000, $10000
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA5, $06

;	And 4096 out of chip RAM, sequentially.  This against the
;	sequential attic row is the price of attic itself.
;
;	It walks $14000 upwards - ring 2 and above - which stays clear
;	of ring 0 underneath it and of the colour RAM mirror at
;	$1F800, and it only ever reads.
		__QNC_DMA_SET	VAL_QNC_DMACHIP, $1000, $1000
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA6, $07

;	And a fill, which fetches no source at all - so what is left
;	is the write side and the setup.
		LDA	#$01
		STA	flgQncDMAFil

		__QNC_DMA_SET	VAL_REN_PBNKSTRT, $1000, $0000
		JSR	_quincyDMATime
		__QNC_DMA_ROW	strQncDMA7, $08

		LDA	#$00
		STA	flgQncDMAFil

		CLI

		RTS


;-----------------------------------------------------------
_quincyDMATime:
;-----------------------------------------------------------
;	Time VAL_QNC_DMAREPS jobs of whatever is already set up in
;	ptrSndSrc, ptrSndDst and valSndTake, average into
;	valQncTmp32.  flgQncDMAFil picks the fill path instead.
;
;	CIA#2, through _benitoTimeRd, which is the SAME clock the
;	poll's own worst case is measured on - so a figure here and
;	valBenTPolW can be compared directly rather than scaled.  It
;	counts DOWN, so the elapsed is start minus end.
;
;	Repeated and averaged because a single 256 byte job is small
;	enough for one raster steal to show in it, and because the
;	first thing to ask of a measurement is whether it repeats.

		PHX

		JSR	_benitoTimeRd

		__REN_MOV_MEM32_MEM32	valQncDMA0, valBenTNow

		LDX	#VAL_QNC_DMAREPS

@loop0:
		PHX

		LDA	flgQncDMAFil
		BEQ	@copy0

;	_sandyPad takes its length from valSndWant, not valSndTake.
		LDA	valSndTake
		STA	valSndWant
		LDA	valSndTake + 1
		STA	valSndWant + 1

		LDA	#$00
		JSR	_sandyPad

		BRA	@next0

@copy0:
		JSR	_sandyCopyFrom

@next0:
;	On to where the next rep reads.  For a copy this is what makes
;	the run sequential or cold; for a fill it does nothing, since
;	the fill takes no source.
		CLC
		LDA	ptrSndSrc
		ADC	valQncDMAStp
		STA	ptrSndSrc
		LDA	ptrSndSrc + 1
		ADC	valQncDMAStp + 1
		STA	ptrSndSrc + 1
		LDA	ptrSndSrc + 2
		ADC	valQncDMAStp + 2
		STA	ptrSndSrc + 2
		LDA	ptrSndSrc + 3
		ADC	valQncDMAStp + 3
		STA	ptrSndSrc + 3

		PLX
		DEX
		BNE	@loop0

		JSR	_benitoTimeRd

		SEC
		LDA	valQncDMA0
		SBC	valBenTNow
		STA	valQncTmp32
		LDA	valQncDMA0 + 1
		SBC	valBenTNow + 1
		STA	valQncTmp32 + 1
		LDA	valQncDMA0 + 2
		SBC	valBenTNow + 2
		STA	valQncTmp32 + 2
		LDA	valQncDMA0 + 3
		SBC	valBenTNow + 3
		STA	valQncTmp32 + 3

;	Down to one job.  A shift, which is why the count is a power
;	of two and why there is an assert above saying so.
		LDX	#VAL_QNC_DMASHFT

@div0:
		LSR	valQncTmp32 + 3
		ROR	valQncTmp32 + 2
		ROR	valQncTmp32 + 1
		ROR	valQncTmp32

		DEX
		BNE	@div0

		PLX

		RTS

	.endif


;-----------------------------------------------------------
_quincyBanner:
;-----------------------------------------------------------
	.if	DEF_SYN_SHOW
		LDA	#<(ADDR_SCREEN)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN)
		STA	ptrScreen + 1

		LDA	#<strQncBusy
		STA	ptrTemp0
		LDA	#>strQncBusy
		STA	ptrTemp0 + 1

		JSR	displayPString

		RTS


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_quincyStartCIA:
;-----------------------------------------------------------
;	Timer A and Timer B chained into one 32 bit down counter on
;	phi2, free running.  Exactly the chaining reneSetTimer sets up
;	for the player, with the latches wide open instead.

		LDA	#$FF
		STA	$DC04
		STA	$DC05
		STA	$DC06
		STA	$DC07

		LDA	#%01010011
		STA	$DC0F

		LDA	#%00010001
		STA	$DC0E

		RTS


;-----------------------------------------------------------
_quincyReadCIA:
;-----------------------------------------------------------
;	The 32 bit count into valQncNow.
;
;	Read high, low, then high again - the low half can roll under
;	between the two reads and would otherwise take a whole 65536
;	off the answer.

@retry:
		LDA	$DC07
		STA	valQncNow + 3
		LDA	$DC06
		STA	valQncNow + 2
		LDA	$DC05
		STA	valQncNow + 1
		LDA	$DC04
		STA	valQncNow

		LDA	$DC07
		CMP	valQncNow + 3
		BNE	@retry

		LDA	$DC06
		CMP	valQncNow + 2
		BNE	@retry

		RTS


;-----------------------------------------------------------
_quincyElapsed:
;-----------------------------------------------------------
;	valQncT0 - valQncNow into valQncTick.  It counts DOWN, so the
;	subtraction is that way round.

		SEC
		LDA	valQncT0
		SBC	valQncNow
		STA	valQncTick
		LDA	valQncT0 + 1
		SBC	valQncNow + 1
		STA	valQncTick + 1
		LDA	valQncT0 + 2
		SBC	valQncNow + 2
		STA	valQncTick + 2
		LDA	valQncT0 + 3
		SBC	valQncNow + 3
		STA	valQncTick + 3

		RTS


;-----------------------------------------------------------
	.if	.not DEF_SYN_SHOW
;-----------------------------------------------------------
tabQncFade:
;-----------------------------------------------------------
;	The C64 grey ladder.  The palette has no intensity axis, so
;	these five are the only ones that step evenly by luminance -
;	which is why every demo faded through exactly these.
	.byte	$00, $0B, $0C, $0F, $01
VAL_QNC_FADEN		=	5


;-----------------------------------------------------------
_quincyBordUp:
;-----------------------------------------------------------
;	Up the ladder, a couple of frames a rung.

		LDX	#$00

@up0:
		LDA	tabQncFade, X
		STA	$D020

		LDY	#VAL_QNC_FADEHLD
@up1:
		PHX
		PHY
		JSR	_quincyWaitFrame
		PLY
		PLX
		DEY
		BNE	@up1

		INX
		CPX	#VAL_QNC_FADEN
		BNE	@up0

		RTS


;-----------------------------------------------------------
_quincyBordDn:
;-----------------------------------------------------------
;	And back down it.

		LDX	#VAL_QNC_FADEN

@dn0:
		DEX

		LDA	tabQncFade, X
		STA	$D020

		LDY	#VAL_QNC_FADEHLD
@dn1:
		PHX
		PHY
		JSR	_quincyWaitFrame
		PLY
		PLX
		DEY
		BNE	@dn1

		CPX	#$00
		BNE	@dn0

		RTS
	.endif


;-----------------------------------------------------------
_quincyWaitFrame:
;-----------------------------------------------------------
;	One video frame, off the raster's bit 8.
;
;	Bit 8 is set only for the lines above 255 - 256 to 311 on PAL,
;	256 to 262 on NTSC - so it rises exactly once a frame on both,
;	and nothing here needs to know which standard it is in.

@high:
		LDA	$D011
		AND	#$80
		BEQ	@high

@low:
		LDA	$D011
		AND	#$80
		BNE	@low

		RTS


;-----------------------------------------------------------
_quincyMeasRaster:
;-----------------------------------------------------------
;	CIA ticks per frame, and Fcia from it.

		JSR	_quincyStartCIA

;	Start on a frame edge, not part way through one
		JSR	_quincyWaitFrame

		JSR	_quincyReadCIA

		__REN_MOV_MEM32_MEM32	valQncT0, valQncNow

		LDA	#<(VAL_QNC_FRAMES)
		STA	valQncFrCnt
		LDA	#>(VAL_QNC_FRAMES)
		STA	valQncFrCnt + 1

@loop:
		JSR	_quincyWaitFrame

		LDA	valQncFrCnt
		BNE	@dec
		DEC	valQncFrCnt + 1
@dec:
		DEC	valQncFrCnt

		LDA	valQncFrCnt
		ORA	valQncFrCnt + 1
		BNE	@loop

		JSR	_quincyReadCIA
		JSR	_quincyElapsed

;	Ticks per frame - the number that assumes nothing
		__BEN_DIV_MEM32_IMM32	valQncTick, VAL_QNC_FRAMES

		LDA	$D76C
		STA	valQncFrTk
		LDA	$D76D
		STA	valQncFrTk + 1
		LDA	$D76E
		STA	valQncFrTk + 2
		LDA	$D76F
		STA	valQncFrTk + 3

;	And Fcia, which assumes the frame rate
		LDA	valQncNTSC
		BEQ	@pal

		__REN_MOV_MEM32_MEM32	valQncK, valQncKN
		JMP	@scale

@pal:
		__REN_MOV_MEM32_MEM32	valQncK, valQncKP

@scale:
		__BEN_MATH_MEM32_MEM32	valQncTick, valQncK

		LDA	$D77C
		STA	valQncFcia
		LDA	$D77D
		STA	valQncFcia + 1
		LDA	$D77E
		STA	valQncFcia + 2
		LDA	$D77F
		STA	valQncFcia + 3

		RTS


;-----------------------------------------------------------
_quincyCheckRas:
;-----------------------------------------------------------
;	Decide whether the raster measurement is worth anything, and
;	throw it away if it is not.
;
;	Two runs that disagree are not a measurement.  A newer core
;	returned 17226 and then 23 - twenty three CIA ticks across four
;	hundred frames, which is every frame wait falling straight
;	through in a couple of microseconds, so $D011 bit 7 was not
;	behaving as raster bit 8.  The trouble was not that it failed;
;	it was that the failure went on to produce an Fcia of 1387 and a
;	frame rate of 44381956, both of which LOOK like numbers.
;
;	So: the two runs must agree within two ticks, and a frame must
;	be at least 256 ticks long.  Otherwise everything derived from
;	the raster reads zero, which the report already means as "not
;	available" - and the DMA, which needs none of it, carries on.

		LDA	#$00
		STA	valQncRasOK

;	A frame of under 256 ticks is not a frame
		LDA	valQncFrTk + 1
		ORA	valQncFrTk + 2
		ORA	valQncFrTk + 3
		BEQ	@bad

		SEC
		LDA	valQncFrTk1
		SBC	valQncFrTk
		STA	valQncTmp32
		LDA	valQncFrTk1 + 1
		SBC	valQncFrTk + 1
		STA	valQncTmp32 + 1
		LDA	valQncFrTk1 + 2
		SBC	valQncFrTk + 2
		STA	valQncTmp32 + 2
		LDA	valQncFrTk1 + 3
		SBC	valQncFrTk + 3
		STA	valQncTmp32 + 3

;	Within +2?
		LDA	valQncTmp32 + 1
		ORA	valQncTmp32 + 2
		ORA	valQncTmp32 + 3
		BNE	@negtest

		LDA	valQncTmp32
		CMP	#$03
		BCC	@good

		JMP	@bad

@negtest:
;	Or within -2, which is $FFFFFFFE or $FFFFFFFF
		LDA	valQncTmp32 + 1
		AND	valQncTmp32 + 2
		AND	valQncTmp32 + 3
		CMP	#$FF
		BNE	@bad

		LDA	valQncTmp32
		CMP	#$FE
		BCC	@bad

@good:
		LDA	#$01
		STA	valQncRasOK

		RTS

@bad:
		LDA	#$00
		STA	valQncFcR
		STA	valQncFcR + 1
		STA	valQncFcR + 2
		STA	valQncFcR + 3

		RTS


;-----------------------------------------------------------
_quincyOsc3Half:
;-----------------------------------------------------------
;	Spin until oscillator 3's readback crosses .A's side of the
;	half way mark.  Carry set if it never did, which is what a core
;	without working readback looks like.
;
;	.A is $00 to wait for the bottom half, $80 for the top.

		STA	valQncTmp

		LDA	#$00
		STA	valQncSpin
		STA	valQncSpin + 1
		STA	valQncSpin + 2

@loop:
		LDA	$D41B
		AND	#$80
		CMP	valQncTmp
		BEQ	@done

		INC	valQncSpin
		BNE	@loop
		INC	valQncSpin + 1
		BNE	@loop

		INC	valQncSpin + 2
		LDA	valQncSpin + 2
		CMP	#VAL_QNC_SPINMX
		BCC	@loop

		SEC
		RTS

@done:
		CLC
		RTS


;-----------------------------------------------------------
_quincyMeasSID:
;-----------------------------------------------------------
;	Two passes of the oscillator 3 measurement, which must agree.
;
;	One pass on its own cannot tell a real reading from a broken
;	one - see the note on VAL_QNC_OSC3N.

		JSR	_quincySIDPass

		LDA	valQncOsc3
		BEQ	@exit

		__REN_MOV_MEM32_MEM32	valQncFsid1, valQncFsid

		JSR	_quincySIDPass

		LDA	valQncOsc3
		BEQ	@exit

;	Do the two passes agree?
		SEC
		LDA	valQncFsid1
		SBC	valQncFsid
		STA	valQncTmp32
		LDA	valQncFsid1 + 1
		SBC	valQncFsid + 1
		STA	valQncTmp32 + 1
		LDA	valQncFsid1 + 2
		SBC	valQncFsid + 2
		STA	valQncTmp32 + 2
		LDA	valQncFsid1 + 3
		SBC	valQncFsid + 3
		STA	valQncTmp32 + 3

		LDA	valQncTmp32 + 2
		ORA	valQncTmp32 + 3
		BNE	@negtest

		LDA	valQncTmp32 + 1
		CMP	#VAL_QNC_SIDTOL
		BCC	@exit

		JMP	@disagree

@negtest:
		LDA	valQncTmp32 + 2
		AND	valQncTmp32 + 3
		CMP	#$FF
		BNE	@disagree

		LDA	valQncTmp32 + 1
		CMP	#($100 - VAL_QNC_SIDTOL)
		BCS	@exit

@disagree:
;	The readback exists but does not repeat, so it is measuring
;	something other than what it is supposed to.  Say nothing
;	rather than something wrong.
		LDA	#$00
		STA	valQncOsc3

		STA	valQncFsid
		STA	valQncFsid + 1
		STA	valQncFsid + 2
		STA	valQncFsid + 3

@exit:
		RTS


;-----------------------------------------------------------
_quincySIDPass:
;-----------------------------------------------------------
;	One pass: Fsid by counting oscillator 3's accumulator wraps
;	against the CIA the DMA has just calibrated.
;
;	Voice 3 of SID 0 runs a sawtooth with the gate SHUT - the
;	envelope never opens, so nothing is heard, but the oscillator
;	free runs and $D41B reports the top eight bits of it.

		LDA	#$00
		STA	valQncOsc3

		LDA	#<(VAL_QNC_SIDFN)
		STA	$D40E
		LDA	#>(VAL_QNC_SIDFN)
		STA	$D40F

;	Sawtooth, no gate
		LDA	#$20
		STA	$D412

		JSR	_quincyStartCIA

;	Line up on a wrap before timing anything
		LDA	#$80
		JSR	_quincyOsc3Half
		LBCS	@dead

		LDA	#$00
		JSR	_quincyOsc3Half
		LBCS	@dead

		JSR	_quincyReadCIA

		__REN_MOV_MEM32_MEM32	valQncT0, valQncNow

		LDX	#VAL_QNC_OSC3N
@loop0:
		PHX

		LDA	#$80
		JSR	_quincyOsc3Half
		LBCS	@dead0

		LDA	#$00
		JSR	_quincyOsc3Half
		LBCS	@dead0

		PLX
		DEX
		BNE	@loop0

		JSR	_quincyReadCIA
		JSR	_quincyElapsed

;	Fsid = 2^23 * Fcia / ticks.  Divide first, because 2^23 times
;	Fcia would not fit the divider's dividend.
		LDA	#<(.loword(VAL_QNC_OSC3SC))
		STA	$D770
		LDA	#>(.loword(VAL_QNC_OSC3SC))
		STA	$D771
		LDA	#<(.hiword(VAL_QNC_OSC3SC))
		STA	$D772
		LDA	#>(.hiword(VAL_QNC_OSC3SC))
		STA	$D773

		LDA	valQncTick
		STA	$D774
		LDA	valQncTick + 1
		STA	$D775
		LDA	valQncTick + 2
		STA	$D776
		LDA	valQncTick + 3
		STA	$D777

@wait0:
		BIT	$D70F
		BMI	@wait0

;	A 16.16 slice of the 32.32 quotient, the same shape
;	reneSetTimer takes - the ratio sits just either side of 1, so
;	the whole part has to come with it
		__REN_MOV_MEM32_MEM32	valQncTmp32, $D76A

		__BEN_MATH_MEM32_MEM32	valQncFcia, valQncTmp32

;	The factor was 16.16, so the product is Fsid * 2^16
		LDA	$D77A
		STA	valQncFsid
		LDA	$D77B
		STA	valQncFsid + 1
		LDA	$D77C
		STA	valQncFsid + 2
		LDA	$D77D
		STA	valQncFsid + 3

		LDA	#VAL_QNC_OSC3N
		STA	valQncOsc3

@quiet:
		LDA	#$00
		STA	$D412
		STA	$D40E
		STA	$D40F

		RTS

@dead0:
		PLX

@dead:
;	No readback.  valQncOsc3 stays zero and the report says so
;	rather than printing a number that means nothing.
		LDA	#$00
		STA	valQncFsid
		STA	valQncFsid + 1
		STA	valQncFsid + 2
		STA	valQncFsid + 3

		JMP	@quiet


;-----------------------------------------------------------
_quincyWaitPtr:
;-----------------------------------------------------------
;	Spin until the play pointer's middle byte reaches .A.  Carry
;	set if it never got there.
;
;	Middle byte alone is enough: the pointer only climbs and it
;	starts at zero in a bank of its own.  One byte of granularity
;	is 247us against an eight second span.
;
;	Bounded, because this runs with interrupts off.

		STA	valQncTmp

		LDA	#$00
		STA	valQncSpin
		STA	valQncSpin + 1
		STA	valQncSpin + 2
		STA	valQncSpin + 3

@loop:
		LDA	$D72B
		CMP	valQncTmp
		BCS	@done

		INC	valQncSpin
		BNE	@loop
		INC	valQncSpin + 1
		BNE	@loop
		INC	valQncSpin + 2
		BNE	@loop

		INC	valQncSpin + 3
		LDA	valQncSpin + 3
		CMP	#VAL_QNC_PTRMX
		BCC	@loop

		SEC
		RTS

@done:
		CLC
		RTS


;-----------------------------------------------------------
_quincyMeasDMA:
;-----------------------------------------------------------
;	Fcia again, timed against the audio DMA instead of the raster.
;
;	This matters because the DMA runs off the fixed 40.5MHz system
;	clock, so it needs NO assumption about the frame rate.  Agreeing
;	with the raster figure is what turns the assumed frame rate into
;	a measured one - see _quincyFrameRate below.
;
;	It failed the first time round for a reason worth recording:
;	$D721-$D723 is the RESTART address, not the play position.  The
;	play offset is $D72A-$D72C and has to be written separately -
;	benitoNoteOn does exactly that.  Without it the channel carried
;	on from wherever the last sample left it, the pointer read
;	$05C295, and a wait for its middle byte to reach $C0 fell
;	straight through.

		LDA	#$00
		STA	$D720

;	Restart address, and the play offset that actually decides
;	where the channel is NOW
		LDA	#$00
		STA	$D721
		STA	$D722
		LDA	#VAL_QNC_DMABANK
		STA	$D723

		LDA	#$00
		STA	$D72A
		STA	$D72B
		LDA	#VAL_QNC_DMABANK
		STA	$D72C

		LDA	#$F0
		STA	$D727
		LDA	#$FF
		STA	$D728

;	Rate, whichever run this is
		LDA	valQncRate
		STA	$D724
		LDA	valQncRate + 1
		STA	$D725
		LDA	#$00
		STA	$D726

;	Silent, both sides
		LDA	#$00
		STA	$D729
		STA	$D71C

		LDA	#(VAL_BEN_ADCTL_EN | VAL_BEN_ADCTL_8BIT)
		STA	$D720

		JSR	_quincyStartCIA

		LDA	#VAL_QNC_MIDLO
		JSR	_quincyWaitPtr
		LBCS	@dead

		JSR	_quincyReadCIA

		__REN_MOV_MEM32_MEM32	valQncT0, valQncNow

		LDA	#VAL_QNC_MIDHI
		JSR	_quincyWaitPtr
		LBCS	@dead

		JSR	_quincyReadCIA
		JSR	_quincyElapsed

		__BEN_MATH_MEM32_MEM32	valQncTick, valQncK

		LDA	$D77C
		STA	valQncFciaD
		LDA	$D77D
		STA	valQncFciaD + 1
		LDA	$D77E
		STA	valQncFciaD + 2
		LDA	$D77F
		STA	valQncFciaD + 3

		LDA	#$00
		STA	$D720

		RTS

@dead:
		LDA	#$00
		STA	$D720

		STA	valQncFciaD
		STA	valQncFciaD + 1
		STA	valQncFciaD + 2
		STA	valQncFciaD + 3

		RTS


;-----------------------------------------------------------
_quincyFrameRate:
;-----------------------------------------------------------
;	Frames per second times 1000, from the DMA's Fcia divided by
;	the raster's ticks per frame.
;
;	Nothing here assumes a frame rate - it MEASURES one.  50000 or
;	59940 says the display standards are right and the constants
;	above can be trusted as they stand; anything else says they
;	cannot, and this is the number to scale them by.

;	Both halves have to be real.  Dividing a good Fcia by a bad
;	ticks per frame is how 44381956 frames a second happened.
		LDA	valQncRasOK
		LBEQ	@none

		LDA	valQncFciaD
		ORA	valQncFciaD + 1
		ORA	valQncFciaD + 2
		ORA	valQncFciaD + 3
		LBEQ	@none

		__BEN_MATH_MEM32_IMM32	valQncFciaD, 1000

;	Take the product SOMEWHERE ELSE before feeding it back in.
;
;	Writing $D770 restarts the unit, so copying $D778 straight into
;	$D770 corrupts the very product being copied: the first byte is
;	from the old result and the rest are from a new one started with
;	a half written input.  That is what put 109725 on the screen
;	where 59826 belonged.
		__REN_MOV_MEM32_MEM32	valQncTmp32, $D778

		LDA	valQncTmp32
		STA	$D770
		LDA	valQncTmp32 + 1
		STA	$D771
		LDA	valQncTmp32 + 2
		STA	$D772
		LDA	valQncTmp32 + 3
		STA	$D773

		LDA	valQncFrTk
		STA	$D774
		LDA	valQncFrTk + 1
		STA	$D775
		LDA	valQncFrTk + 2
		STA	$D776
		LDA	valQncFrTk + 3
		STA	$D777

@wait:
		BIT	$D70F
		BMI	@wait

		LDA	$D76C
		STA	valQncFps
		LDA	$D76D
		STA	valQncFps + 1
		LDA	$D76E
		STA	valQncFps + 2
		LDA	$D76F
		STA	valQncFps + 3

		RTS

@none:
		LDA	#$00
		STA	valQncFps
		STA	valQncFps + 1
		STA	valQncFps + 2
		STA	valQncFps + 3

		RTS


;-----------------------------------------------------------
_quincyRelease:
;-----------------------------------------------------------
		LDA	#$00
		STA	$D720
		STA	$D412

		RTS


	.if	DEF_SYN_OPLCAL
;-----------------------------------------------------------
_quincyOPLWr:
;-----------------------------------------------------------
;	Register in .A, value in .X.  Address port then data port,
;	back to back.
;
;	No delay between them: the OPL driver that actually works
;	has its waits stubbed out and went on working.  See
;	doc/OPL.md, "Write timing".
;
;	Z IS PRESERVED.  It is the third index register and
;	LDA (zp),Z with Z zero is the ordinary 32 bit indirect, so
;	code elsewhere reads Z as nought without ever setting it.
;	Leaving a port number in it would break the next such
;	access somewhere entirely unrelated.  _write_OPL in the old
;	driver brackets itself the same way.

		PHZ

		LDZ	#VAL_OPL_PRTREG
		NOP
		STA	(ptrSynOPL32), Z

		TXA
		LDZ	#VAL_OPL_PRTVAL
		NOP
		STA	(ptrSynOPL32), Z

		PLZ
		RTS


;-----------------------------------------------------------
_quincyOPLFlag:
;-----------------------------------------------------------
;	Spin until timer 1's flag shows in the status register, then
;	clear it ready for the next period.  Carry set if it never
;	came.
;
;	That is what a core without the timers looks like, and it is
;	the answer this is really asking for - the same shape as
;	_quincyOsc3Half returning carry on a core with no readback.

		PHZ

		LDA	#$00
		STA	valQncSpin
		STA	valQncSpin + 1
		STA	valQncSpin + 2

		LDZ	#VAL_OPL_PRTSTA

@loop:
		NOP
		LDA	(ptrSynOPL32), Z
		AND	#$40
		BNE	@done

		INC	valQncSpin
		BNE	@loop
		INC	valQncSpin + 1
		BNE	@loop

		INC	valQncSpin + 2
		LDA	valQncSpin + 2
		CMP	#VAL_QNC_OPLMX
		BCC	@loop

		SEC
		PLZ
		RTS

@done:
		LDA	#$04
		LDX	#$80
		JSR	_quincyOPLWr

		CLC
		PLZ
		RTS


;-----------------------------------------------------------
_quincyMeasOPL:
;-----------------------------------------------------------
;	The OPL's sample rate, by timing its own timer against the
;	CIA the DMA has just calibrated.
;
;	It matters because the FM's F-number table scales with it,
;	and 3.579545MHz is what an ADLIB CARD used rather than
;	anything this machine promises.  Being wrong by 40.5/11
;	would be a quarter tone.  Timer 1 ticks at fs/4 on a real
;	part, so timing a span the OPL itself defines needs no
;	knowledge of the divider chain or the crystal.
;
;	THE TIMERS ARE BELIEVED UNIMPLEMENTED IN THIS CORE, and that
;	is not a reason to leave this out.  Its failure is the
;	answer, reported the way a SID with no oscillator readback
;	already is, and a later core that implements them finds the
;	measurement already written.
;
;	Fcia has to be calibrated before this runs, exactly as
;	_quincyMeasSID does - and for the same reason, since both
;	are ratios against it.

		LDA	#$00
		STA	valQncOplN

		STA	valQncFopl
		STA	valQncFopl + 1
		STA	valQncFopl + 2
		STA	valQncFopl + 3

;	The window onto the ports
		LDA	#<(.loword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32
		LDA	#>(.loword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 1
		LDA	#<(.hiword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 2
		LDA	#>(.hiword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 3

;	Mask both timers, give timer 1 a full 256 tick period, clear
;	whatever the flags were, then start it with timer 2 still
;	masked.
		LDA	#$04
		LDX	#$60
		JSR	_quincyOPLWr

		LDA	#$02
		LDX	#$00
		JSR	_quincyOPLWr

		LDA	#$04
		LDX	#$80
		JSR	_quincyOPLWr

		LDA	#$04
		LDX	#$21
		JSR	_quincyOPLWr

		JSR	_quincyStartCIA

;	Line up on a period boundary before timing anything
		JSR	_quincyOPLFlag
		LBCS	@dead

		JSR	_quincyReadCIA

		__REN_MOV_MEM32_MEM32	valQncT0, valQncNow

		LDX	#VAL_QNC_OPLN
@loop0:
		PHX

		JSR	_quincyOPLFlag
		LBCS	@dead0

		PLX
		DEX
		BNE	@loop0

		JSR	_quincyReadCIA
		JSR	_quincyElapsed

;	fs * 256 = OPLSC * Fcia / ticks.  Divide FIRST, the same way
;	the SID pass does, because OPLSC times Fcia would not fit
;	the dividend.
		LDA	#<(.loword(VAL_QNC_OPLSC))
		STA	$D770
		LDA	#>(.loword(VAL_QNC_OPLSC))
		STA	$D771
		LDA	#<(.hiword(VAL_QNC_OPLSC))
		STA	$D772
		LDA	#>(.hiword(VAL_QNC_OPLSC))
		STA	$D773

		LDA	valQncTick
		STA	$D774
		LDA	valQncTick + 1
		STA	$D775
		LDA	valQncTick + 2
		STA	$D776
		LDA	valQncTick + 3
		STA	$D777

@wait0:
		BIT	$D70F
		BMI	@wait0

		__REN_MOV_MEM32_MEM32	valQncTmp32, $D76A

		__BEN_MATH_MEM32_MEM32	valQncFcia, valQncTmp32

;	One byte HIGHER than the SID pass reads its product, which is
;	where the extra 256 in OPLSC comes back off.  Whole Hz.
		LDA	$D77B
		STA	valQncFopl
		LDA	$D77C
		STA	valQncFopl + 1
		LDA	$D77D
		STA	valQncFopl + 2
		LDA	$D77E
		STA	valQncFopl + 3

		LDA	#VAL_QNC_OPLN
		STA	valQncOplN

@quiet:
;	Stop the timer whatever happened, so nothing is left running
;	behind the player.
		LDA	#$04
		LDX	#$60
		JSR	_quincyOPLWr

		RTS

@dead0:
		PLX

@dead:
;	No timers.  valQncOplN stays zero and the report says so
;	rather than printing a number that means nothing.
		LDA	#$00
		STA	valQncFopl
		STA	valQncFopl + 1
		STA	valQncFopl + 2
		STA	valQncFopl + 3

		JMP	@quiet
	.endif


;-----------------------------------------------------------
_quincyRow:
;-----------------------------------------------------------
	.if	DEF_SYN_SHOW
;	Label at ptrTemp0 on row .X, its value from valQncTmp32 at
;	column 24.

		PHX

;	row * 80 is row * 64 PLUS row * 16.  This read "row * 16 then
;	doubled twice", which is row * 64 - so every line landed a fifth
;	of the way up the screen from where it belonged, at a column
;	that slid 16 further left each row, and the report wrote over
;	itself and over the player's own display.
		TXA
		STA	valQncTmp
		LDA	#$00
		STA	valQncTmp + 1

;	row * 16
		ASL	valQncTmp
		ROL	valQncTmp + 1
		ASL	valQncTmp
		ROL	valQncTmp + 1
		ASL	valQncTmp
		ROL	valQncTmp + 1
		ASL	valQncTmp
		ROL	valQncTmp + 1

		LDA	valQncTmp
		STA	valQncTmp2
		LDA	valQncTmp + 1
		STA	valQncTmp2 + 1

;	twice more, so row * 64
		ASL	valQncTmp
		ROL	valQncTmp + 1
		ASL	valQncTmp
		ROL	valQncTmp + 1

;	and the row * 16 back on top
		CLC
		LDA	valQncTmp
		ADC	valQncTmp2
		STA	valQncTmp
		LDA	valQncTmp + 1
		ADC	valQncTmp2 + 1
		STA	valQncTmp + 1

		CLC
		LDA	valQncTmp
		ADC	#<(ADDR_SCREEN)
		STA	ptrScreen
		LDA	valQncTmp + 1
		ADC	#>(ADDR_SCREEN)
		STA	ptrScreen + 1

		JSR	displayPString

		CLC
		LDA	ptrScreen
		ADC	#24
		STA	numConvHeapPtr
		LDA	ptrScreen + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncTmp32

		JSR	numConvPRT32

		PLX

		RTS


;-----------------------------------------------------------
_quincyReport:
;-----------------------------------------------------------

;	The banner says which standard, and the constant labels below
;	name themselves from it - printing CIA?CS and leaving the
;	reader to work out which half of the pair they are holding is
;	how a number ends up pasted into the wrong line.
		LDA	valQncNTSC
		BEQ	@pal

		LDA	#<strQncNTSC
		STA	ptrTemp0
		LDA	#>strQncNTSC
		STA	ptrTemp0 + 1

		JMP	@head

@pal:
		LDA	#<strQncPAL
		STA	ptrTemp0
		LDA	#>strQncPAL
		STA	ptrTemp0 + 1

@head:
		LDA	#<(ADDR_SCREEN)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN)
		STA	ptrScreen + 1

		JSR	displayPString

;	Ticks per frame, both runs.  These two agreeing is the whole
;	claim that anything else on this screen is worth reading.
		LDA	#<strQncFrm1
		STA	ptrTemp0
		LDA	#>strQncFrm1
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFrTk1

		LDX	#$02
		JSR	_quincyRow

		LDA	#<strQncFrm2
		STA	ptrTemp0
		LDA	#>strQncFrm2
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFrTk

		LDX	#$03
		JSR	_quincyRow

;	The CIA constant
		LDA	valQncNTSC
		BEQ	@ciapal

		LDA	#<strQncCIAN
		STA	ptrTemp0
		LDA	#>strQncCIAN
		STA	ptrTemp0 + 1

		JMP	@ciashow

@ciapal:
		LDA	#<strQncCIAP
		STA	ptrTemp0
		LDA	#>strQncCIAP
		STA	ptrTemp0 + 1

@ciashow:
		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFcia

		LDX	#$04
		JSR	_quincyRow

;	The SID constant, or a note that the readback is not there
		LDA	valQncOsc3
		BNE	@sidok

		LDA	#<(ADDR_SCREEN + (80 * 5))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 5))
		STA	ptrScreen + 1

		LDA	#<strQncNoOs
		STA	ptrTemp0
		LDA	#>strQncNoOs
		STA	ptrTemp0 + 1

		JSR	displayPString

		JMP	@wraps

@sidok:
		LDA	valQncNTSC
		BEQ	@sidpal

		LDA	#<strQncSIDN
		STA	ptrTemp0
		LDA	#>strQncSIDN
		STA	ptrTemp0 + 1

		JMP	@sidshow

@sidpal:
		LDA	#<strQncSIDP
		STA	ptrTemp0
		LDA	#>strQncSIDP
		STA	ptrTemp0 + 1

@sidshow:
		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFsid

		LDX	#$05
		JSR	_quincyRow

@wraps:
;	The wrap count says outright whether the SID number above came
;	from a real measurement.  128 is a pass; 0 means this core has
;	no oscillator 3 readback and the SID clock needs the beat method
;	instead.
		LDA	#<strQncWrap
		STA	ptrTemp0
		LDA	#>strQncWrap
		STA	ptrTemp0 + 1

		LDA	valQncOsc3
		STA	valQncTmp32
		LDA	#$00
		STA	valQncTmp32 + 1
		STA	valQncTmp32 + 2
		STA	valQncTmp32 + 3

		LDX	#$06
		JSR	_quincyRow

@dma:
;	What the DMA pointer reads, and whether it moved.  Diagnosis,
;	not measurement.
		LDA	#<strQncFcR
		STA	ptrTemp0
		LDA	#>strQncFcR
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFcR

		LDX	#$07
		JSR	_quincyRow

		LDA	#<strQncFcB
		STA	ptrTemp0
		LDA	#>strQncFcB
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFcD8

		LDX	#$08
		JSR	_quincyRow

		LDA	#<strQncFps
		STA	ptrTemp0
		LDA	#>strQncFps
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFps

		LDX	#$09
		JSR	_quincyRow

	.if	DEF_SYN_OPLCAL
;	The OPL's rate, and the period count that says whether the
;	rate above came from a real measurement.  64 is a pass; 0
;	means this core has no OPL timers and fs has to come from
;	the beat method instead - see doc/OPL.md.
		LDA	#<strQncFopl
		STA	ptrTemp0
		LDA	#>strQncFopl
		STA	ptrTemp0 + 1

		__REN_MOV_MEM32_MEM32	valQncTmp32, valQncFopl

		LDX	#$0A
		JSR	_quincyRow

		LDA	#<strQncOplN
		STA	ptrTemp0
		LDA	#>strQncOplN
		STA	ptrTemp0 + 1

		LDA	valQncOplN
		STA	valQncTmp32
		LDA	#$00
		STA	valQncTmp32 + 1
		STA	valQncTmp32 + 2
		STA	valQncTmp32 + 3

		LDX	#$0B
		JSR	_quincyRow
	.endif

		RTS


;Screen RAM takes SCREEN CODES, not ASCII.  Uppercase $41-$5A and
;the digits $30-$39 pass through unchanged, which is why the rest of
;this program is written in capitals - lowercase $61-$7A lands in the
;graphics range and comes out as garbage, and so does underscore at
;$5F.  Hyphens instead, and everything shouted.
strQncCalW:
	.defPStr	"CLOCK: CALIBRATING...                    "

strQncCalM:
	.defPStr	"CLOCK: MEASURED                      HZ  "

strQncCalA:
	.defPStr	"CLOCK: ASSUMED - NOT MEASURED        HZ  "

strQncBusy:
	.defPStr	"CLOCK TEST: MEASURING, ABOUT 35 SECONDS. PLEASE WAIT."

strQncPAL:
	.defPStr	"CLOCK TEST - PAL.  REPORT ALL EIGHT NUMBERS.         "

strQncNTSC:
	.defPStr	"CLOCK TEST - NTSC. REPORT ALL EIGHT NUMBERS.         "

	.if	DEF_SYN_DMABENCH
strQncDMAB:
	.defPStr	"DMA BENCH - CIA COUNTS FOR ONE JOB, AVERAGED OVER EIGHT."

strQncDMAC:
	.defPStr	"SEQ WALKS FORWARD; COLD JUMPS 64K A JOB.  ATTIC IS $08000000."

strQncDMA1:
	.defPStr	"  ATTIC 256 SEQ"

strQncDMA2:
	.defPStr	"  ATTIC 1024 SEQ"

strQncDMA3:
	.defPStr	"  ATTIC 2048 SEQ"

strQncDMA4:
	.defPStr	"  ATTIC 4096 SEQ"

strQncDMA5:
	.defPStr	"  ATTIC 4096 COLD"

strQncDMA6:
	.defPStr	"  CHIP 4096 SEQ"

strQncDMA7:
	.defPStr	"  FILL 4096"

	.endif

strQncFrm1:
	.defPStr	"  CIA TICKS/FRAME 1"

strQncFrm2:
	.defPStr	"  CIA TICKS/FRAME 2"

strQncWrap:
	.defPStr	"  OSC 3 WRAPS"

strQncCIAP:
	.defPStr	"  VAL-BEN-CIAPALCS"

strQncCIAN:
	.defPStr	"  VAL-BEN-CIANTSCS"

strQncSIDP:
	.defPStr	"  VAL-BEN-SIDPALCS"

strQncSIDN:
	.defPStr	"  VAL-BEN-SIDNTSCS"

strQncNoOs:
	.defPStr	"  SID CLOCK: NO OSC 3 READBACK ON THIS CORE"

strQncFcR:
	.defPStr	"  FCIA FROM RASTER"

strQncFcB:
	.defPStr	"  FCIA DMA AT 8X"

strQncFps:
	.defPStr	"  FRAMES/SEC X1000"

	.if	DEF_SYN_OPLCAL
strQncFopl:
	.defPStr	"  OPL SAMPLE RATE"

strQncOplN:
	.defPStr	"  OPL TIMER PERIODS"
	.endif


	.endif

	.if	.not DEF_SYN_SHOW
;	The border as it was found, for the two seconds this borrows it.
valQncBordSv:
	.byte		$00
	.endif

valQncNow:
	.dword		$00000000

valQncT0:
	.dword		$00000000

valQncTick:
	.dword		$00000000

valQncFcia:
	.dword		$00000000

valQncFsid:
	.dword		$00000000

;The first SID pass, kept to compare the second against
valQncFsid1:
	.dword		$00000000

valQncFrTk:
	.dword		$00000000

valQncFrTk1:
	.dword		$00000000

valQncFciaD:
	.dword		$00000000

valQncFcD2:
	.dword		$00000000

valQncFcD8:
	.dword		$00000000

;The raster derived Fcia, kept only as a cross check - it is the one
;figure here that assumes a frame rate
valQncFcR:
	.dword		$00000000

valQncRate:
	.word		$0000

valQncKDA:
	.dword		VAL_QNC_KFDMA

valQncKDB:
	.dword		VAL_QNC_KFDMAB

;The compiled fallbacks, as dwords so the startup seed can copy them
valQncDefSP:
	.dword		VAL_BEN_SIDPALCS
valQncDefCP:
	.dword		VAL_BEN_CIAPALCS
valQncDefSN:
	.dword		VAL_BEN_SIDNTSCS
valQncDefCN:
	.dword		VAL_BEN_CIANTSCS

valQncFps:
	.dword		$00000000

	.if	DEF_SYN_DMABENCH
;The DMA bench's start reading, and which path it is timing.
valQncDMA0:
	.dword		$00000000
;What the source advances by between one timed job and the next.
;
;It is not a detail.  Attic RAM reads faster in sequence than it
;does cold, so a bench that repeats one job at one address measures
;an access pattern the player never makes.
valQncDMAStp:
	.dword		$00000000
flgQncDMAFil:
	.byte		$00
	.endif

valQncTmp32:
	.dword		$00000000

valQncK:
	.dword		$00000000

valQncKP:
	.dword		VAL_QNC_KFPAL

valQncKN:
	.dword		VAL_QNC_KFNTSC

valQncSpin:
	.dword		$00000000

valQncTmp:
	.word		$0000

valQncTmp2:
	.word		$0000

valQncFrCnt:
	.word		$0000

valQncOsc3:
	.byte		$00

	.if	DEF_SYN_OPLCAL
;The OPL's sample rate in whole Hz, and the number of timer
;periods it was measured over.  The count is the one that says
;whether the rate means anything: VAL_QNC_OPLN is a pass, zero is
;a core with no OPL timers.
valQncFopl:
	.dword		$00000000

valQncOplN:
	.byte		$00
	.endif

;Set only when the two raster runs agreed and the frames were a
;plausible length.  Zero means the raster reference is unusable on
;this core and everything derived from it reads zero.
valQncRasOK:
	.byte		$00

;Zero for PAL, non zero for NTSC, latched at the start so the scale
;factor and the constant labels agree with each other
valQncNTSC:
	.byte		$00
