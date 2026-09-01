;===========================================================
;Quincy
;===========================================================
;
;Clock calibration.  Measures the CIA tick rate and the SID
;oscillator clock SEPARATELY, on the machine, against the one
;timebase on this board that is known and fixed.
;
;Why this exists: those two rates used to be one constant, used
;multiplied in _benitoCalcSIDFreq and reciprocally in
;reneSetTimer.  That is self consistent only when
;Fsid * Fcia = 10^12, so a value fitted by ear was always a
;compromise and could never say which half it had got right.
;See doc/CLOCKS.md.
;
;THE REFERENCES, and why there are two of them.
;
;The audio DMA is clocked from the fixed 40.5MHz system clock and
;is independent of PAL/NTSC - see STRUCTURE.md "Sample rates" -
;so its play pointer at $D72A-$D72C looks like a stopwatch.  But
;it is NOT unbound from the CPU: it takes the bus to fetch, it
;blocks the CPU while it does, and it has its own yielding rules.
;If its rate accumulator only advances when a fetch lands rather
;than on the clock, the pointer is not a timebase at all.
;
;So the DMA run happens TWICE, at rates eight times apart.  Same
;answer means the accumulator is clocked and the pointer is a
;stopwatch; different answers mean it is not, and the number to
;believe is the third one:
;
;the VIDEO RASTER, counted as CIA ticks per frame.  There is no
;bus arbitration anywhere in that path - video timing is pinned by
;what a display will accept - and it is reported per frame rather
;than as a frequency so that it assumes nothing about the frame
;rate either.
;
;Nothing here depends on an ear, a DAW or a wall clock.
;
;===========================================================


;The DMA rate register value the reference channel runs at, and
;the bank it walks.  It reads whatever happens to be in that
;memory - the volume is held at zero and the audio is never
;heard; only the POINTER matters.
;
;1676 is chosen because it makes the scale factor below come out
;an exact integer, and because it walks the measured span in a
;little over eight seconds - long enough that the pointer's one
;byte granularity is nothing.
VAL_QNC_RATE24		=	1676
VAL_QNC_DMABANK		=	$03

;Fcia = ticks * RATE24 * 40500000 / 2^39, and that whole factor
;pre-multiplied by 2^32 is a 0.32 constant:
;
;	1676 * 40500000 / 128 = 530296875, exactly
;
;so Fcia is just the high 32 bits of ticks * this.
VAL_QNC_KFCIA		=	530296875

;THE SAME MEASUREMENT AT EIGHT TIMES THE MEMORY TRAFFIC.
;
;The audio DMA is not unbound from the CPU: it takes the bus to
;fetch, it blocks the CPU while it does, and it has its own
;yielding rules.  So "the pointer advances at the rate register's
;rate" is an ASSUMPTION - true if the rate accumulator is clocked,
;false if it only advances when a fetch actually lands.
;
;Running the whole thing again at 13400 instead of 1676 is what
;tests it.  Eight times the fetches is eight times the chance to
;be delayed, so if the accumulator is gated the two runs disagree
;and the audio DMA is not a timebase.  If they agree, it is.
;
;	13400 * 40500000 / 128 = 4239843750, exactly, and still
;	inside 32 bits - which is what caps the fast rate.
VAL_QNC_RATEB		=	13400
VAL_QNC_KFCIAB		=	4239843750

;Frames to count for the raster cross check.  400 is about eight
;seconds either side of the Atlantic.
;
;This reference has NO memory arbitration anywhere in it - the
;video timing is pinned by what a display will accept, not by the
;bus - so it is the one number here that the DMA objection cannot
;touch.  It is reported as ticks PER FRAME rather than as a
;frequency, because that needs no assumption about the frame rate
;at all.  Multiply by 50 or by 59.94 to taste.
VAL_QNC_FRAMES		=	400

;The measured span, from pointer mid-byte $40 to $C0.  Both ends
;are far from the start and end of the walk, so nothing is being
;timed while the channel is starting or stopping.
VAL_QNC_MIDLO		=	$40
VAL_QNC_MIDHI		=	$C0

;How long to wait for the play pointer before giving up on it, in
;units of 16 million polls.  The honest wait is about eight
;seconds; this is several times that, and it is the difference
;between "the DMA reference is unavailable" on screen and a hang
;that needs the power switch.
VAL_QNC_PTRMX		=	$08

;Oscillator 3 readback.  A frequency of 256 makes the accumulator
;wrap every 2^24/256 = 65536 SID clocks, about 15Hz, and 128 of
;those is a shade over eight seconds - the same window as above.
;
;	Fsid = N * 2^24 * Fcia / (Fn * ticks)
;	     = 2^23 * Fcia / ticks     for N = 128, Fn = 256
VAL_QNC_SIDFN		=	256
VAL_QNC_OSC3N		=	128
VAL_QNC_OSC3SC		=	$00800000

;How long a single half cycle of osc 3 may take before the
;readback is declared dead, counted in units of 65536 polls.  A
;real half cycle is about 32ms; fifteen of these is a good deal
;longer than that and still a blink to a human.
VAL_QNC_SPINMX		=	$0F


;-----------------------------------------------------------
quincyCalibrate:
;-----------------------------------------------------------
;	The whole measurement.  Playback must be stopped - this takes
;	the CIA away from the player and hands it back at the end.

		SEI

;	The player's own IRQ source, off while its timer is borrowed
		LDA	#%01111111
		STA	$DC0D

		JSR	_quincyBanner

;	The reference run, slow and long
		LDA	#<(VAL_QNC_RATE24)
		STA	valQncRate
		LDA	#>(VAL_QNC_RATE24)
		STA	valQncRate + 1

		__REN_MOV_MEM32_MEM32	valQncK, valQncKA

		JSR	_quincyMeasCIA

		__REN_MOV_MEM32_MEM32	valQncFciaA, valQncFcia

;	The same thing at eight times the memory traffic.  If the DMA
;	rate accumulator is gated on fetches rather than clocked, this
;	is where it shows.
		LDA	#<(VAL_QNC_RATEB)
		STA	valQncRate
		LDA	#>(VAL_QNC_RATEB)
		STA	valQncRate + 1

		__REN_MOV_MEM32_MEM32	valQncK, valQncKB

		JSR	_quincyMeasCIA

		__REN_MOV_MEM32_MEM32	valQncFciaB, valQncFcia

;	The reference that has no bus in it
		JSR	_quincyMeasRaster

;	Fsid hangs off the slow run, which is the one to trust
		__REN_MOV_MEM32_MEM32	valQncFcia, valQncFciaA

		JSR	_quincyMeasSID

		JSR	_quincyReport

;	Hand the hardware back exactly as init left it
		JSR	_quincyRelease

		LDA	#%01111111
		STA	$DC0D
		LDA	#%10000010
		STA	$DC0D

		JSR	reneSetTimer

		CLI

		RTS


;-----------------------------------------------------------
_quincyBanner:
;-----------------------------------------------------------
		LDA	#<(ADDR_SCREEN + (80 * 17))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 17))
		STA	ptrScreen + 1

		LDA	#<strQncBusy
		STA	ptrTemp0
		LDA	#>strQncBusy
		STA	ptrTemp0 + 1

		JSR	displayPString

		RTS


;-----------------------------------------------------------
_quincyStartDMA:
;-----------------------------------------------------------
;	Channel 0 walks a whole bank at a known rate, silently.

		LDA	#$00
		STA	$D720

;	Start of the walk
		LDA	#$00
		STA	$D721
		STA	$D722
		LDA	#VAL_QNC_DMABANK
		STA	$D723

;	End of it, low word only - start and end share $D723, so the
;	walk cannot leave the bank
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

;	Silent, both sides.  The channel is reading whatever is in
;	that bank and it is not music.
		LDA	#$00
		STA	$D729
		STA	$D71C

;	Enable, eight bit, no loop
		LDA	#(VAL_BEN_ADCTL_EN | VAL_BEN_ADCTL_8BIT)
		STA	$D720

		RTS


;-----------------------------------------------------------
_quincyStartCIA:
;-----------------------------------------------------------
;	Timer A and Timer B chained into one 32 bit down counter on
;	phi2, free running.  Exactly the chaining reneSetTimer sets
;	up for the player, with the latches wide open instead.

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
_quincyWaitPtr:
;-----------------------------------------------------------
;	Spin until the DMA play pointer's middle byte reaches .A.
;	Carry set if it never got there.
;
;	Middle byte alone is enough: the pointer only climbs, and it
;	starts at zero in a bank of its own.  One byte of granularity
;	is 247us against an eight second span.
;
;	BOUNDED, because this runs with interrupts off and the whole
;	premise is that we are not certain how the audio DMA behaves.
;	A pointer that never moves - wrong register, channel refusing
;	to start, a core that does not implement the readback - would
;	otherwise hang the machine hard enough to need the power
;	switch.  The limit is a few times the longest honest wait.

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
_quincyMeasCIA:
;-----------------------------------------------------------
;	Fcia, against the audio DMA.

		JSR	_quincyStartDMA
		JSR	_quincyStartCIA

;	Let the walk get well clear of its start before timing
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

		__REN_MOV_MEM32_MEM32	valQncCTck, valQncTick

;	Fcia is the high half of ticks * the 0.32 scale
		__BEN_MATH_MEM32_MEM32	valQncCTck, valQncK

		LDA	$D77C
		STA	valQncFcia
		LDA	$D77D
		STA	valQncFcia + 1
		LDA	$D77E
		STA	valQncFcia + 2
		LDA	$D77F
		STA	valQncFcia + 3

;	The channel has done its job
		LDA	#$00
		STA	$D720

		RTS

@dead:
;	The pointer never arrived.  Zero says so on the report, and the
;	raster reference below is unaffected - which is most of why it
;	is there.
		LDA	#$00
		STA	$D720

		STA	valQncFcia
		STA	valQncFcia + 1
		STA	valQncFcia + 2
		STA	valQncFcia + 3

		STA	valQncCTck
		STA	valQncCTck + 1
		STA	valQncCTck + 2
		STA	valQncCTck + 3

		RTS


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
;	CIA ticks per video frame.
;
;	The second reference, and the one with no bus arbitration in
;	it at all.  If this and the audio DMA agree then the DMA is a
;	clock; if they do not, this is the one to believe.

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

		__BEN_DIV_MEM32_IMM32	valQncTick, VAL_QNC_FRAMES

		LDA	$D76C
		STA	valQncFrTk
		LDA	$D76D
		STA	valQncFrTk + 1
		LDA	$D76E
		STA	valQncFrTk + 2
		LDA	$D76F
		STA	valQncFrTk + 3

		RTS


;-----------------------------------------------------------
_quincyOsc3Half:
;-----------------------------------------------------------
;	Spin until oscillator 3's readback crosses .A's side of the
;	half way mark.  Carry set if it never did, which is what a
;	chip without working readback looks like.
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

;	Only the top byte is worth testing - the two below it have
;	already wrapped 65536 times to get here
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
;	Fsid, by counting oscillator 3's accumulator wraps against the
;	CIA we have just calibrated.
;
;	Voice 3 of SID 0 runs a sawtooth with the gate CLOSED - the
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
;	No readback.  valQncOsc3 stays zero, and the report says so
;	rather than printing a number that means nothing.
		LDA	#$00
		STA	valQncFsid
		STA	valQncFsid + 1
		STA	valQncFsid + 2
		STA	valQncFsid + 3

		JMP	@quiet


;-----------------------------------------------------------
_quincyRelease:
;-----------------------------------------------------------
		LDA	#$00
		STA	$D720
		STA	$D412

		RTS


;-----------------------------------------------------------
_quincyReport:
;-----------------------------------------------------------
;	Everything measured, plus the two lines to paste into
;	benito.s.  The constants are printed, not the raw rates,
;	because the constants are what anyone actually needs.

;	Which standard this machine is in decides which pair of
;	constants the numbers belong to, so it is latched here and the
;	labels below name the constant outright.  Printing "CIA?CS" and
;	leaving the reader to work out which half of the pair they are
;	holding is exactly the sort of thing that gets pasted into the
;	wrong line.
		LDA	$D06F
		AND	#$80
		STA	valQncNTSC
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
		LDA	#<(ADDR_SCREEN + (80 * 17))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 17))
		STA	ptrScreen + 1

		JSR	displayPString

;	CIA ticks over the measured span
		LDA	#<(ADDR_SCREEN + (80 * 18))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 18))
		STA	ptrScreen + 1

		LDA	#<strQncTick
		STA	ptrTemp0
		LDA	#>strQncTick
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (80 * 18) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 18) + 24)
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncCTck

		JSR	numConvPRT32

;	The CIA constant
		LDA	#<(ADDR_SCREEN + (80 * 19))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 19))
		STA	ptrScreen + 1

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
		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (80 * 19) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 19) + 24)
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncFciaA

		JSR	numConvPRT32

;	The same measurement at eight times the traffic.  These two
;	agreeing is what says the audio DMA is a clock and not just a
;	consequence of getting the bus.
		LDA	#<(ADDR_SCREEN + (80 * 20))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 20))
		STA	ptrScreen + 1

		LDA	#<strQncFast
		STA	ptrTemp0
		LDA	#>strQncFast
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (80 * 20) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 20) + 24)
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncFciaB

		JSR	numConvPRT32

;	Ticks per frame - the reference with no bus arbitration in it
		LDA	#<(ADDR_SCREEN + (80 * 21))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 21))
		STA	ptrScreen + 1

		LDA	#<strQncFrame
		STA	ptrTemp0
		LDA	#>strQncFrame
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (80 * 21) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 21) + 24)
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncFrTk

		JSR	numConvPRT32

;	The SID constant, or a note that the readback is not there
		LDA	#<(ADDR_SCREEN + (80 * 22))
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + (80 * 22))
		STA	ptrScreen + 1

		LDA	valQncOsc3
		BNE	@sidok

		LDA	#<strQncNoOs
		STA	ptrTemp0
		LDA	#>strQncNoOs
		STA	ptrTemp0 + 1

		JSR	displayPString

		RTS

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
		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (80 * 22) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (80 * 22) + 24)
		STA	numConvHeapPtr + 1

		__REN_MOV_MEM32_MEM32	numConvVAL32, valQncFsid

		JSR	numConvPRT32

		RTS


;Screen RAM takes SCREEN CODES, not ASCII.  Uppercase $41-$5A and
;the digits $30-$39 pass through unchanged, which is why the rest of
;this program is written in capitals - lowercase $61-$7A lands in the
;graphics range and comes out as garbage, and so does underscore at
;$5F.  Hyphens instead, and everything shouted.
strQncBusy:
	.defPStr	"CLOCK: MEASURING, ABOUT 28 SECONDS. PLEASE WAIT."

strQncPAL:
	.defPStr	"CLOCK: MACHINE REPORTS PAL - USE THE PAL LINES. "

strQncNTSC:
	.defPStr	"CLOCK: MACHINE REPORTS NTSC - USE THE NTSC LINES"

strQncTick:
	.defPStr	"  CIA TICKS/SPAN"

strQncCIAP:
	.defPStr	"  VAL-BEN-CIAPALCS"

strQncCIAN:
	.defPStr	"  VAL-BEN-CIANTSCS"

strQncFast:
	.defPStr	"  SAME AT 8X DMA RATE"

strQncFrame:
	.defPStr	"  CIA TICKS/FRAME"

strQncSIDP:
	.defPStr	"  VAL-BEN-SIDPALCS"

strQncSIDN:
	.defPStr	"  VAL-BEN-SIDNTSCS"

strQncNoOs:
	.defPStr	"  SID CLOCK: NO OSC 3 READBACK ON THIS CORE"


valQncNow:
	.dword		$00000000

valQncT0:
	.dword		$00000000

valQncTick:
	.dword		$00000000

valQncCTck:
	.dword		$00000000

valQncFcia:
	.dword		$00000000

valQncFciaA:
	.dword		$00000000

valQncFciaB:
	.dword		$00000000

valQncFrTk:
	.dword		$00000000

valQncK:
	.dword		$00000000

valQncKA:
	.dword		VAL_QNC_KFCIA

valQncKB:
	.dword		VAL_QNC_KFCIAB

valQncRate:
	.word		$0000

valQncFrCnt:
	.word		$0000

valQncFsid:
	.dword		$00000000

valQncTmp32:
	.dword		$00000000

;Four bytes, because the pointer wait legitimately runs for eight
;seconds and has to be bounded above that
valQncSpin:
	.dword		$00000000

valQncTmp:
	.word		$0000

valQncOsc3:
	.byte		$00

;Zero for PAL, non zero for NTSC, latched when the report runs so
;the constant labels can name themselves
valQncNTSC:
	.byte		$00
