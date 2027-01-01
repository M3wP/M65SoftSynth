;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Benito
;===========================================================
;
;The engine core.  What is left after the devices came out:
;the patch bank, MIDI event handling, the channel map, pitch,
;and the modulation tick that drives all three.
;
;It was nine and a half thousand lines of every device at once
;until robbie.s took the SID and amy.s the DAC, herbie.s having
;been written outside from the start.  What stayed did so for a
;reason, and the reasons are the ones the build flags have to
;respect:
;
;  the note table	valBenNFL0 and valBenNFH0, in milliHz.
;			It reads like the SID's and is not - the
;			DAC reads it through __BEN_LDNOTEFREQ, and
;			robbie only reads it to build valBenSFq0.
;  the bend ratios	valBenFrL0 and valBenFrH0, and the glide
;			step valBenPSt0.  Bend, vibrato and
;			portamento converge on one signed offset in
;			256ths of a semitone, and all three devices
;			consume that same offset.
;  the quarter sine	valBenSinT0.  The DAC's pan reads it and
;			the LFO reads it; it is arithmetic, not
;			device state.
;  channel state	valBenVol0, valBenPan0, valBenExpr0,
;			valBenAtk0/Dcy0/Rel0, valBenPedal0.  Named
;			for whichever device read them first and
;			read by all three now.
;  the maps		valBenChDev0, valBenChVce0, valBenChFlg0,
;			the drum maps and valBenDMBuf0 - the last
;			two core despite the D.
;
;AND THE PART THAT IS NOT CUT YET.  _benitoNoteOn, _benitoNoteOff,
;_benitoCCChange and a dozen more branch on which device a channel
;drives, and every device flag has to remove a branch from each.
;That is the whole risk of the flag work, because a removed branch
;that falls through instead of leaving does not fail to build - it
;plays the wrong thing.
;
;tools/devscan.py is the inventory.  It classifies every one of
;those sites and insists that any which reaches a device BY
;ELIMINATION carries a ;DEVSCAN: note saying what a flag must do
;there.  Run it with --strict before writing a define.
;
;===========================================================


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

;Channel volume default.  100, which is what General MIDI says CC 7
;holds when nobody has sent one.
;
;It was 64 - the Amiga nominal full volume - because valBenVol0 was
;read by the DAC and by nothing else, and 64 is a register habit
;rather than a MIDI number.  The OPL reads the same array now, as an
;attenuation, where 64 is 8.25dB down on every FM note before anyone
;asks for it, so the array has to hold what MIDI means.
;
;THE DAC IS ABOUT 4dB LOUDER FOR THIS.  The registers take up to $FF
;but anything much above $7F misbehaves on the MEGA65, and the pan
;maths is arranged never to exceed 126 - at 100 it tops out at 99, so
;the headroom the old number was protecting is still there.
VAL_BEN_CHVOLDEF	=	100
VAL_BEN_DACPANCTR	=	64

VAL_BEN_DEFWAVFM	=	$20

;SID voice control register bits.  Only the two the synth names.
VAL_BEN_SIDCTL_GATE	=	$01
VAL_BEN_SIDCTL_TEST	=	$08


;Pitch bend range in semitones when the sequencer has not asked for
;another.  Two is the General MIDI default.  SID style writing often
;wants seven or twelve and asks for it through RPN 0 like any other
;synth would, so nothing here is baked into the patch.
VAL_BEN_PBRNGDEF	=	2

;Largest bend range accepted from RPN 0.  The note table only runs to
;VAL_BEN_MAXMIDIN, so a wider range than this would spend most of its
;travel clamped against the end of it.
VAL_BEN_PBRNGMAX	=	24

;Full mod wheel is worth 50 cents of vibrato either way.  Across a span
;that small 2^(c/1200) sits within a cent of 1 + c * ln2 / 1200, so the
;vibrato needs no table of its own:
;
;	delta = bfrq * |lfo| * mfac / 2^24
;	mfac  = depth * 30
;
;where 30 is round(2^32 * 0.028876 / 127^2 / 256), 0.028876 being the
;ratio deviation 50 cents comes to.  Two multiplies per sounding voice,
;and only for voices the wheel has actually touched.
VAL_BEN_MODFAC		=	30

;Vibrato speed, and the factor that turns microseconds per pulse into a
;16 bit phase increment:
;
;	inc = us * 5.5 * 65536 / 1000000 = us * 0.360448
;
;taken as 16.16, so round(0.360448 * 65536) = 23623.
;
;The LFO must NOT be tempo locked the way the wave table deliberately
;is.  A file at 960 PPQN pulses twenty times as often as one at 48, and
;a fixed step per pulse would make the same vibrato twenty times faster.
;Rene rebuilds this wherever it sets the timer.
VAL_BEN_MODSCL		=	23623


VAL_BEN_MAXMIDIN	=	106

;How much hardware there is.  MIDI always has sixteen channels; how
;many of them reach anything is what the channel map decides.
VAL_BEN_NUMSVCE		=	12		;SID voices, three per chip
VAL_BEN_NUMSCHP		=	4		;the SID chips themselves

;The sample voice envelope.  The gain is 8.8, and its whole part is what
;_benitoDACGain calls unity - so ENVFULL as a step crosses the whole
;range in one tick, which is what "instant" means here.
VAL_BEN_ENVMAX		=	$7F
VAL_BEN_ENVFULL		=	$7F00

;The phases.  The ORDER is load bearing: IDLE and HELD are the two
;that cost nothing, so everything at ATK or above is "this voice
;wants a tick" and one compare answers it - in the step, in the
;level apply and in _benitoEnvCheck.
VAL_BEN_ENVP_IDLE	=	$00
VAL_BEN_ENVP_HELD	=	$01
VAL_BEN_ENVP_ATK	=	$02
VAL_BEN_ENVP_REL	=	$03

;Asked for, not yet sounding.  Seated at note on and promoted to ATK
;by the modulation walk once sandyPoll has actually started the
;voice - see _benitoDACEnvOn.  Above ATK, so it is walked.
VAL_BEN_ENVP_PEND	=	$04
VAL_BEN_NUMDVCE		=	4		;audio DMA channels
VAL_BEN_NUMMCHN		=	16		;MIDI channels
VAL_BEN_NUMOVCE		=	9		;OPL melodic channels
VAL_BEN_NUMOPCH		=	32		;OPL patches, as the index masks

;Device classes for the channel map.  The M65D chunk's chip-plus-voice
;encoding folds into these when it loads: the runtime carries a class
;and a FLAT voice index, because valBenSBA0 is already flat across all
;twelve SID voices.
VAL_BEN_DEV_NONE	=	$00
VAL_BEN_DEV_SID		=	$01
VAL_BEN_DEV_DAC		=	$02
VAL_BEN_DEV_OPL		=	$03

;Channel map flags, the top two bits of the voicing byte.
;
;PERKEY and POLY are orthogonal.  PERKEY says which patch a key picks;
;POLY says how many voices the channel may use.  A MONO PERKEY channel
;is one drum channel, tracker style, and needs no voice allocator at
;all - which is why drums work before polyphony does.
;WIDE is how far POLY spreads.  On its own a POLY channel takes the
;rest of its own SID chip and no more, which is three voices and one
;side of the stereo pair - the SIDs are wired R, R, L, L, so a chord
;that spilled onto the next chip would scatter itself across the mix.
;WIDE says take everything going instead.
VAL_BEN_CHFLG_POLY	=	$80
VAL_BEN_CHFLG_PKEY	=	$40
VAL_BEN_CHFLG_WIDE	=	$20
VAL_BEN_SIZSFQGN	=	$01000000
;The SID oscillator clock and the CIA tick rate.  TWO different
;things, measured separately, and they must never be folded back
;into one number - see doc/CLOCKS.md for why that hid a 3.5%
;error in plain sight for months.
;
;The short version: _benitoCalcSIDFreq needs the SID clock as a
;frequency, and reneSetTimer needs the CIA clock as a frequency.
;One constant served both only because it was used MULTIPLIED in
;one place and RECIPROCALLY in the other, which is self consistent
;only when Fsid * Fcia = 10^12.  Nothing makes that true.
;
;NTSC is MEASURED, on hardware, by the clock test - press HELP on
;the main screen.  Two independent references agree on it:
;
;	16569 CIA ticks per video frame, repeated exactly
;	991258 Hz timed against the audio DMA, which owes nothing
;	  to the video timing - and identical at eight times the
;	  DMA rate, so its pointer really is clocked
;
;Oscillator 3 readback works, and Fsid came out equal to Fcia to
;within 0.0015%.  The SIDs and the CIAs on this board run off ONE
;rate, and it is none of the values anyone had guessed - not the
;C64 rate on either standard, not an exact megahertz, not 40.5MHz
;over 40 or 41.
;
;It is 63 * 263 cycles a frame at the C64 NTSC frame rate.  A real
;NTSC C64 is 65 * 263 at 1022727 Hz, so this core is 3.08% slow -
;see doc/CLOCKS.md, which is the thing worth taking to the MEGA65
;team rather than any of the earlier figures.
;
;What that replaced is worth keeping in view.  The ear fitted
;single constant was 1010963, and split into the pair it implied
;that is Fsid 1010963 and Fcia 989156 - so the tempo was 0.21% out
;and the tuning 1.95%, about 34 cents.  One knob was being turned
;to satisfy tempo and the pitch was quietly paying for it.
;
;PAL is measured too, on PAL hardware: 982795 Hz from the DMA and
;982789 at eight times the rate, oscillator 3 working, and Fsid
;equal to Fcia again.  BOTH cores give the same PAL figures to the
;byte, which is what you would expect of a fault that was only ever
;in the NTSC raster line.
;
;So the clock DOES track the video standard - the two differ by
;0.86% - and on that core PAL sat within 0.25% of the C64 rate
;while NTSC was out by 3.08%.
;
;THESE ARE PER CORE.  A newer core measured NTSC at 1020785, which
;is 0.19% off the C64 rate instead of 3.08% - the short raster line
;is fixed in it.  So the numbers below belong to a particular core
;version, and anyone changing cores should press HELP and re-read
;them rather than assume.  See doc/CLOCKS.md.
VAL_BEN_SIDPALCS	=	982795
VAL_BEN_CIAPALCS	=	982795

;These four are only the FALLBACK now.  quincyAutoCal measures the
;clock at startup and overwrites the two runtime values below, so
;the compiled figures are what runs when the measurement cannot be
;made - an emulator with no readable audio DMA pointer, say.
;
;That is what makes a core change a non event instead of a source
;edit: the clock moved 3% between two cores here, which is half a
;semitone and three seconds a minute.

;NTSC, on the NEWER core: 1020785 Hz from the DMA and 1020802 at
;eight times the rate, 17 apart in a million.  The older core gave
;991258 - if you go back to it, these two go back to 991258.
;
;The SID value here is NOT the one the test printed, and the ear has
;since settled why.  Oscillator 3 readback reported 1244377, a ratio
;of 1.219 against the CIA - three and a half semitones - where every
;other measurement gave exactly 1.000000.  Setting it equal to the
;CIA plays perfectly in tune, so the READBACK was wrong by 22% on
;this core and $D41B is not to be trusted on it.
;
;That is why the harness now runs the SID measurement twice and
;throws it away unless the two passes agree.  OSC 3 WRAPS only ever
;meant the loop finished.
VAL_BEN_SIDNTSCS	=	1020785
VAL_BEN_CIANTSCS	=	1020785


;The clocks actually in use, seeded from the constants above and
;then replaced by measurement.  Everything reads THESE, not the
;constants.
valBenSIDCS:
	.dword		VAL_BEN_SIDPALCS

valBenCIACS:
	.dword		VAL_BEN_CIAPALCS

;Set when the startup measurement succeeded, so the display can say
;whether the clocks are measured or assumed
valBenCalOK:
	.byte		$00

VAL_BEN_DEFPPQNT	=	48


;Which sample patch the last page 1 record belonged to, and
;its size while that is being worked out.
;
;A record's size field is sixteen bits, on disk and on the
;wire alike, so a sample bigger than 65,535 bytes cannot
;arrive as one record - it comes as several, and they have to
;ADD UP rather than each replacing the last.  $FF is "none
;yet", which a page 0 record restores.
valBenLastSmp:
	.byte	$FF
valBenSmpIx:
	.byte	$00
valBenSmpSz:
	.word	$0000


ptrBenitoA32	=	VAL_SYN_ZPBASE + $00
ptrBenitoB32	=	VAL_SYN_ZPBASE + $04


ptrBenitoPBDat32=	VAL_SYN_ZPBASE + $10
ptrBenitoPBDes16=	VAL_SYN_ZPBASE + $14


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
		wtbl	.res	4
		psiz	.byte
		ptbl	.res	4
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
		ssiz	.dword
		psmp	.res	4
	.endstruct

;The OPL patch - see doc/OPL.md, "The record".  Eleven of these
;bytes are the chip's own registers, which is why an FM patch is
;SMALLER than a SID voice patch rather than larger.
;
;mod and car are each five registers in $20 $40 $60 $80 $E0 order.
;That is not the order an SBI stores them in - SBI interleaves the
;two operators - so tools/sbiimport.py de-interleaves and nothing
;here ever sees the interleaved form.
;
;conn holds only the low nibble of $C0.  The high nibble is OPL3
;output enables, tied off in this core, and the driver ORs $F0 back
;on when it writes - so storing it would only give a patch a way to
;be wrong about something that cannot matter.
;
;fixed is a MIDI note rather than a raw F-number: $00 plays the key,
;anything else always plays that note.  It is a note and not an
;F-number because this core does not run at the AdLib rate, so a raw
;F-number from any AdLib bank is 20.8 cents out and would not retune
;if the rate were ever measured again.
	.struct	BEN_OPCH_CORE
		meta	.res	8
		fixed	.byte
		fine	.byte
		conn	.byte
		mod		.res	5
		car		.res	5
		role	.byte
		trans	.byte
		rsvd	.byte
	.endstruct				;24

	.struct	BEN_OPCH_REF
		type	.byte
		core	.tag	BEN_OPCH_CORE
	.endstruct				;25


;	Voice state lives in the per field arrays further down rather
;	than in records.  LDA valBenVKey0, X with the voice already in .X
;	beats setting up a pointer for indirect addressing, and it means
;	there is no table of record addresses to carry either.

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

;Pulses per "128th note" - the rate the wave and pulse tables step at.
;
;At 125bpm that is 15ms, so 66 steps a second, against the 50 a C64
;raster player gets.  1/64 was the original choice and sat at 33, which
;is BELOW the machine this is meant to outdo.
;
;1/256 would be 133 and is where it stops being worth it: the divisor
;is PPQN / 64, so a 96 PPQN file - the commonest there is - truncates
;to 1 and runs 50% fast.  PPQN / 32 is exact at 96, 192, 480 and 960.
valBenPP128:
	.word		VAL_BEN_DEFPPQNT / 32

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


;Pitch bend and modulation state.
;
;Bend is kept per MIDI channel in two forms - the raw 14 bit wheel, so
;a later change of range can be re-applied to it, and the offset that
;comes out of it in 256ths of a semitone.
	.if	DEF_EFF_BEND
valBenPBRw0:
	.repeat	16
	.word		8192
	.endrepeat

valBenPBOf0:
	.repeat	16
	.word		$0000
	.endrepeat

;Bend range in semitones, from RPN 0.
valBenPBRg0:
	.repeat	16
	.byte		VAL_BEN_PBRNGDEF
	.endrepeat

;The RPN the channel currently has selected.  127/127 is RPN Null,
;which is what a well behaved sequencer leaves behind after setting
;one, and what these start at so a stray data entry does nothing.
valBenRPNM0:
	.repeat	16
	.byte		$7F
	.endrepeat

valBenRPNL0:
	.repeat	16
	.byte		$7F
	.endrepeat
	.endif

;Expression, CC 11, per MIDI channel.  Channel state that persists
;across notes, so a note starting while the fader is down starts down.
	.if	DEF_EFF_EXPR
valBenExpr0:
	.repeat	16
	.byte		$7F
	.endrepeat
	.endif

;Sustain pedal, CC 64, per MIDI channel.  Zero up, $FF down.
	.if	DEF_EFF_PEDAL
valBenPedal0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat
	.endif

;Loop suppression, CC 67 or CC 80, per MIDI channel.  Zero off.
;
;A looping sample sustains for ever and never reaches whatever the
;patch put after its loop.  Suppressing the loop is the only way to
;hear that tail, so one sample can hold two endings and this chooses
;between them.
;
;It only goes ONE way, which is why it is named suppression rather
;than a toggle: a loop that has been left cannot be rejoined, so
;lifting the pedal changes nothing that is already sounding - only
;what the next note on does.
	.if	DEF_EFF_LOOPSUP
flgBenSupp0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat
	.endif

;Portamento, CC 65 on and off and CC 5 the time, per MIDI channel.
;
;The time is already scaled to the step table's sixteen entries, so a
;note on is a compare and a store.  Zero is the top entry, which
;crosses a whole semitone in one tick - so portamento ON with a time
;of zero is a jump, which is what it should be.
	.if	DEF_EFF_PORTA
flgBenPort0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat

valBenPTim0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat
	.endif

;Set while any voice is still gliding.  Latched rather than counted:
;benitoModulate clears it and every voice that steps and has not
;arrived puts it back, so the walk stops costing anything on the tick
;after the last glide lands.
	.if	DEF_EFF_PORTA
flgBenPrt:
	.byte		$00

;What flgBenPrt said when this tick started, since the tick clears it.
valBenPrtWk:
	.byte		$00
	.endif

;The key a legato note is gliding FROM, held across _benitoDACKeep -
;which is what overwrites it.
valBenPrtK:
	.byte		$00

;Legato footswitch, CC 68, per MIDI channel.  Zero off, $FF on.
;
;A note on for a channel that is ALREADY sounding changes the pitch
;instead of retriggering - no re-gate on a SID, no sandyStart on a
;sample voice.  Off by default, so nothing that has never sent CC 68
;behaves any differently than it did.
;
;This is also the arpeggio feature, and the reason there is not one:
;rapid note ons on a legato channel ARE a tracker arpeggio, driven
;from the file instead of an effect column.
	.if	DEF_EFF_LEGATO
	.export	flgBenLeg0
flgBenLeg0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat
	.endif

;CC 72, 73 and 75 - release, attack and decay, per MIDI channel.
;
;Both devices read the same byte and only the application differs: a
;SID seats it into $D405/$D406 at note on, a sample voice steps a
;gain from it.  Decay is the exception and is SID only, because a
;sample voice has no decay stage - note off stops it outright.
;
;These SET the patch's value rather than scaling it, which is the
;opposite of expression and deliberate: a value the channel was told is
;the value it gets.  $FF means the channel has never been told, so the
;patch's own value stands - any other default would override every
;existing patch's envelope from its first note.
;
;Held already scaled to the SID's four bits, so note on is a compare and
;a store per field.
	.export	valBenAtk0
	.export	valBenDcy0
	.export	valBenRel0
valBenAtk0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$FF
	.endrepeat

valBenDcy0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$FF
	.endrepeat

valBenRel0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$FF
	.endrepeat

	.if	DEF_SYN_TIMES
;The CIA chain as this interrupt entry began, all THIRTY TWO bits of
;it.  It counts down, so the difference at the end is the cost.
;
;Both timers, and that is the whole point.  felicity puts the LOW
;word of the period in Timer A and the high in Timer B, sets B to
;count A's underflows, and takes the interrupt from B - so Timer A
;free-runs and underflows many times between one interrupt and the
;next.  Reading it alone gave a correct elapsed and a meaningless
;late: a borrow said "A's low word wrapped while we were in here",
;which depends on where in its own countdown the entry started and
;not on whether the entry outlasted anything.
valBenT0:
	.dword		$00000000

;Where the chain stands right now.
valBenTNow:
	.dword		$00000000

;The worst entry seen, in CIA counts - which are about 1.015
;microseconds each whatever the CPU is doing, so the number reads as
;microseconds without any conversion and without claiming a
;precision it has not got.
	.export	valBenTPk
valBenTPk:
	.word		$0000

;How many entries outlasted a whole tick.  The border going red says
;it HAPPENED; this says how OFTEN, and that is the difference
;between a glitch and a machine that cannot keep up.
	.export	cntBenLate
cntBenLate:
	.word		$0000

;The tick period in CIA counts, copied by reneSetTimer as it programs
;the timers.  Only used when it fits in sixteen bits: that is exactly
;the case where CIA#1 Timer B's latch is nought, so B never moves and
;cannot say whether a tick went by.
valBenTPer:
	.dword		$00000000

;Where the next entry's readings go, when DEF_SYN_TLOG is on.  Bank 5
;at $5F000, sixteen bytes an entry, wrapping after 256 of them.
;
;NOT $50000.  Something already lives at the bottom of bank 5 - a BASIC
;stub and program image were sitting there when this was checked on the
;machine - and $5F000 upwards read as nothing at all.
ptrBenTLog:
	.dword		$0005F000

;Set once an entry has been logged whose elapsed will not fit in
;sixteen bits.  Logging stops there, so the ring keeps the 256 ticks
;that led up to it instead of scrolling them away in the next second
;and a half.
flgBenTFrz:
	.byte		$00

;The reading benitoPollIn took, and the worst poll seen since.
;
;The main loop's side of the same question: the interrupt's numbers
;say how long the handler took and how late the tick arrived, and
;neither can say WHO made it late.  sandyPoll runs with interrupts
;off, so if it is the one holding them the answer is here.
valBenTPol0:
	.dword		$00000000

	.export	valBenTPolW
valBenTPolW:
	.word		$0000

;The reading benitoTimeIn took LAST time, and whether there is one.
valBenTLst:
	.dword		$00000000
flgBenTLHv:
	.byte		$00

;The worst gap between one tick's entry and the next, in CIA counts.
;
;A DIFFERENT QUESTION from valBenTPk, and the difference is the whole
;point of having it.  The peak says how long the handler took; this
;says how long the tick took to ARRIVE.  A tick can be badly late
;while the handler is perfectly quick, because the handler never got
;to run - sandyPoll holds interrupts off across a sample refill, and
;a sample whose loop is shorter than a chunk makes that refill go
;round once per loop.
;
;That is what put rene's border red at a beat where the peak did not
;move and nothing counted late.  All three were right; they were
;answering different questions and only two of them were being asked.
;
;Read against valBenTPer: equal is a tick on time, more is how much
;it slipped.
	.export	valBenTGap
valBenTGap:
	.word		$0000

;Whether benitoTimeIn actually ran for THIS entry.
;
;It does not always.  Sandy's audio DMA alarm shares the interrupt
;line, and rene's handler jumps straight to its exit when the CIA was
;not the source - reaching benitoTimeOut without ever reaching
;benitoTimeIn.  Every one of those used to measure from the last real
;tick's reading and report the answer as if it meant something.
flgBenTHav:
	.byte		$00

;Scratch for the subtraction.  Its own bytes rather than valBenTmp0,
;because this runs at the very end of an entry and borrowing a
;scratch byte the engine also uses is how a timing facility comes to
;cause the fault it is measuring.
valBenTDt:
	.dword		$00000000
	.endif

;Set when any channel in the map is OPL with PERKEY - which is a
;drum kit, and means rhythm mode.  Chip global, so one flag for the
;whole map rather than one per channel.
flgBenRhy:
	.byte		$00

;CC 71, feedback, and CC 74, brightness - both OPL only, and both
;$FF for "never sent, so the patch's own value stands".
;
;The sentinel is the whole reason these do not break every existing
;patch.  Any other resting value would override the instrument from
;the first note, which would quietly make the position a DAW happens
;to leave its knobs in part of the sound.
;
;Stored raw, 0 to 127, and scaled in _herbieVApply.  Unlike the
;envelope pair these are NOT scaled here, because the two fields
;they feed are different widths - three bits of feedback and six of
;total level - and one of them inverts.
	.export	valBenOFbk0
	.export	valBenOBri0

valBenOFbk0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$FF
	.endrepeat

valBenOBri0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$FF
	.endrepeat

;Mod wheel depth, pre-scaled by VAL_BEN_MODFAC.  Per MIDI channel and
;not per voice: the wheel belongs to the channel, and under POLY one
;channel will be driving several voices from this one value.
	.if	DEF_EFF_VIB
valBenMFac0:
	.repeat	VAL_BEN_NUMMCHN
	.word		$0000
	.endrepeat
	.endif

;The same depth again, pre-scaled for the sample voices instead.
;
;A SID wants the swing as a frequency ratio, because it is handed a
;frequency; a sample wants it as a pitch offset, because the rate is
;rebuilt from a note.  Both come from one controller value and both are
;zero together, so flgBenMod covers the pair.
;
;Held as depth * 260 - see _benitoDACSwing for why 260 and not 520.
	.if	DEF_EFF_VIB
valBenMDep0:
	.repeat	VAL_BEN_NUMMCHN
	.word		$0000
	.endrepeat
	.endif

;The channel's current patch.  Program change writes it, note on reads
;it, and the wave table follows it live - which is why a program change
;part way through a note still changes the sound, exactly as before.
valBenPPtr0:
	.repeat	VAL_BEN_NUMMCHN
	.word		$0000
	.endrepeat

;CC 7 and CC 10.  Channel controllers that happen to be answered by a
;DAC channel today; the level has to follow the channel, not the
;hardware that is currently playing it.
valBenVol0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		VAL_BEN_CHVOLDEF
	.endrepeat

	.if	DEF_EFF_PAN
valBenPan0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		VAL_BEN_DACPANCTR
	.endrepeat
	.endif

;Which device each MIDI channel drives, and which voice of it.
;
;This is the mapping the synth has always had, written down as data
;instead of being spelled CMP #$0C in a dozen places.  The M65D chunk
;replaces the contents and nothing else needs to change.
	.export	valBenChDev0
	.export	valBenChVce0
	.export	valBenChFlg0
	.export	valBenPPtr0

valBenChDev0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		VAL_BEN_DEV_SID
	.endrepeat
	.repeat	VAL_BEN_NUMDVCE
	.byte		VAL_BEN_DEV_DAC
	.endrepeat

valBenChVce0:
	.byte		$00, $01, $02, $03, $04, $05
	.byte		$06, $07, $08, $09, $0A, $0B
	.byte		$00, $01, $02, $03

;Per channel flags.  Everything is SINGLE and MONO until an M65D chunk
;says otherwise, which is the behaviour every earlier test expects.
valBenChFlg0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		$00
	.endrepeat

;Where each channel's voice allocator got to last time.  Only a POLY
;channel uses it; starting it at the last voice means the first note on
;wraps straight round to the lowest voice the channel owns.
valBenVCur0:
	.repeat	VAL_BEN_NUMMCHN
	.byte		(VAL_BEN_NUMSVCE - 1)
	.endrepeat

;The drum maps, one per device, shared by that device's PERKEY
;channels.  Each is 256 bytes, as the $40 sub 1 record carries it: a
;patch per key, $FF for an empty key, which drops the note; then a
;note per key, the pitch played, $FF for the key itself.
valBenDrmIx:
	.byte		$00		;the record's index: 0 all, else a device
valBenNote:
	.byte		$00		;the note on's pitch: the key, or the map's
valBenPKNt:
	.byte		$FF		;the map's note for it, $FF none
	.if	DEF_DEV_SID
valBenDrmS0:
	.res	256, $FF
	.endif
	.if	DEF_DEV_DAC
valBenDrmD0:
	.res	256, $FF
	.endif
	.if	DEF_DEV_OPL
valBenDrmO0:
	.res	256, $FF
	.endif

;Staging for the 32 byte channel map as the chunk carries it, before
;benitoSetChanMap unpacks it.
valBenDMBuf0:
	.repeat	(VAL_BEN_NUMMCHN * 2)
	.byte		$00
	.endrepeat

;The MIDI channel of the event in hand.  _benitoChanDev leaves it here
;so a handler can reach the per channel state without picking it out of
;the event buffer again.
valBenCurCh:
	.byte		$00

;The voice the note on in hand is going to.  It needs somewhere of its
;own rather than a valBenTmp - _benitoProcPWav runs part way through
;and uses those as scratch.
valBenCurVc:
	.byte		$00

;And the audio DMA voice, for the same reason.  The note on pushes the
;voice index before it goes looking for the patch, so the routines it
;calls in between cannot see it on the stack.
valBenCurDV:
	.byte		$00

;The vibrato LFO.  One phase for the whole synth rather than one per
;voice - voices wobbling together is both cheaper and the more usual
;sound, and it means the quadrant folding below is paid once a pulse
;instead of once a voice.
	.if	DEF_EFF_VIB
valBenLFOP0:
	.word		$0000

;Phase increment, rebuilt from the tempo by benitoSetLFORate.  The
;value here is only what stands before the first tempo arrives.
valBenLFOI0:
	.word		$00BC

;Current LFO magnitude, 0 to 127, and its sign - 0 up, $FF down.
valBenLFOV0:
	.byte		$00

valBenLFOS0:
	.byte		$00

;Non zero while ANY channel has its mod wheel off zero.  Recomputed by
;_benitoModCheck wherever a depth is written, which is the wheel and the
;two places that force it back down - never on a tick.
;
;benitoModulate walks twelve voices and asks each one's channel for its
;depth, so the usual case of a synth with no modulation on it was paying
;twelve channel lookups a call for the answer "no".  Now it pays a load.
flgBenMod:
	.byte		$00
	.endif

;Fraction of a semitone as a frequency ratio:
;
;	valBenFrT0[f] = round((2^(f/3072) - 1) * 65536)
;
;Whole semitones of bend need no table at all - they just index the
;note table that init already built - so only the fraction between two
;semitones is a multiply.  256 steps to the semitone is 0.39 cents,
;which is finer than the SID itself resolves anywhere above about C 3.
;
;Held as the amount ABOVE 1.0 so it fits in 16 bits: the ratio is
;1 + valBenFrT0[f] / 65536.
valBenFrL0:
	.byte	$00, $0F, $1E, $2C, $3B, $4A, $59, $68
	.byte	$76, $85, $94, $A3, $B2, $C1, $CF, $DE
	.byte	$ED, $FC, $0B, $1A, $28, $37, $46, $55
	.byte	$64, $73, $82, $90, $9F, $AE, $BD, $CC
	.byte	$DB, $EA, $F9, $08, $17, $25, $34, $43
	.byte	$52, $61, $70, $7F, $8E, $9D, $AC, $BB
	.byte	$CA, $D9, $E8, $F6, $05, $14, $23, $32
	.byte	$41, $50, $5F, $6E, $7D, $8C, $9B, $AA
	.byte	$B9, $C8, $D7, $E6, $F5, $04, $13, $22
	.byte	$31, $40, $4F, $5E, $6E, $7D, $8C, $9B
	.byte	$AA, $B9, $C8, $D7, $E6, $F5, $04, $13
	.byte	$22, $31, $40, $50, $5F, $6E, $7D, $8C
	.byte	$9B, $AA, $B9, $C8, $D8, $E7, $F6, $05
	.byte	$14, $23, $32, $41, $51, $60, $6F, $7E
	.byte	$8D, $9C, $AC, $BB, $CA, $D9, $E8, $F8
	.byte	$07, $16, $25, $34, $43, $53, $62, $71
	.byte	$80, $90, $9F, $AE, $BD, $CC, $DC, $EB
	.byte	$FA, $09, $19, $28, $37, $47, $56, $65
	.byte	$74, $84, $93, $A2, $B1, $C1, $D0, $DF
	.byte	$EF, $FE, $0D, $1D, $2C, $3B, $4B, $5A
	.byte	$69, $79, $88, $97, $A7, $B6, $C5, $D5
	.byte	$E4, $F3, $03, $12, $21, $31, $40, $50
	.byte	$5F, $6E, $7E, $8D, $9C, $AC, $BB, $CB
	.byte	$DA, $EA, $F9, $08, $18, $27, $37, $46
	.byte	$56, $65, $74, $84, $93, $A3, $B2, $C2
	.byte	$D1, $E1, $F0, $00, $0F, $1F, $2E, $3E
	.byte	$4D, $5D, $6C, $7C, $8B, $9B, $AA, $BA
	.byte	$C9, $D9, $E8, $F8, $07, $17, $26, $36
	.byte	$45, $55, $65, $74, $84, $93, $A3, $B2
	.byte	$C2, $D2, $E1, $F1, $00, $10, $20, $2F
	.byte	$3F, $4E, $5E, $6E, $7D, $8D, $9C, $AC
	.byte	$BC, $CB, $DB, $EB, $FA, $0A, $1A, $29

valBenFrH0:
	.byte	$00, $00, $00, $00, $00, $00, $00, $00
	.byte	$00, $00, $00, $00, $00, $00, $00, $00
	.byte	$00, $00, $01, $01, $01, $01, $01, $01
	.byte	$01, $01, $01, $01, $01, $01, $01, $01
	.byte	$01, $01, $01, $02, $02, $02, $02, $02
	.byte	$02, $02, $02, $02, $02, $02, $02, $02
	.byte	$02, $02, $02, $02, $03, $03, $03, $03
	.byte	$03, $03, $03, $03, $03, $03, $03, $03
	.byte	$03, $03, $03, $03, $03, $04, $04, $04
	.byte	$04, $04, $04, $04, $04, $04, $04, $04
	.byte	$04, $04, $04, $04, $04, $04, $05, $05
	.byte	$05, $05, $05, $05, $05, $05, $05, $05
	.byte	$05, $05, $05, $05, $05, $05, $05, $06
	.byte	$06, $06, $06, $06, $06, $06, $06, $06
	.byte	$06, $06, $06, $06, $06, $06, $06, $06
	.byte	$07, $07, $07, $07, $07, $07, $07, $07
	.byte	$07, $07, $07, $07, $07, $07, $07, $07
	.byte	$07, $08, $08, $08, $08, $08, $08, $08
	.byte	$08, $08, $08, $08, $08, $08, $08, $08
	.byte	$08, $08, $09, $09, $09, $09, $09, $09
	.byte	$09, $09, $09, $09, $09, $09, $09, $09
	.byte	$09, $09, $0A, $0A, $0A, $0A, $0A, $0A
	.byte	$0A, $0A, $0A, $0A, $0A, $0A, $0A, $0A
	.byte	$0A, $0A, $0A, $0B, $0B, $0B, $0B, $0B
	.byte	$0B, $0B, $0B, $0B, $0B, $0B, $0B, $0B
	.byte	$0B, $0B, $0B, $0C, $0C, $0C, $0C, $0C
	.byte	$0C, $0C, $0C, $0C, $0C, $0C, $0C, $0C
	.byte	$0C, $0C, $0C, $0C, $0D, $0D, $0D, $0D
	.byte	$0D, $0D, $0D, $0D, $0D, $0D, $0D, $0D
	.byte	$0D, $0D, $0D, $0D, $0E, $0E, $0E, $0E
	.byte	$0E, $0E, $0E, $0E, $0E, $0E, $0E, $0E
	.byte	$0E, $0E, $0E, $0E, $0E, $0F, $0F, $0F


;How far a glide moves in one modulation tick, in 65536ths of a
;semitone.  Indexed by CC 5 scaled to four bits, and the times are
;the same geometric series the envelope uses - for one SEMITONE
;rather than the whole gain range:
;
;	 0	   4ms	 4	  26ms	 8	 126ms	12	 613ms
;	 1	   8ms	 5	  39ms	 9	 188ms	13	 909ms
;	 2	  12ms	 6	  57ms	10	 279ms	14	1355ms
;	 3	  18ms	 7	  85ms	11	 413ms	15	2001ms
;
;Entry 0 crosses a whole semitone in a single tick, so portamento
;switched ON with a time of zero is a jump - which is what CC 5 of
;zero has to mean.
	.if	DEF_EFF_PORTA
valBenPSt0:
	.word	$FFFF, $8000, $5555, $38E3, $2762, $1A41, $11F7, $0C0C
	.word	$0820, $0572, $03AB, $027B, $01AC, $0120, $00C1, $0083
	.endif

;Quarter sine, 0 to 127 in, 0 to 127 out:
;
;	valBenSinT0[i] = round(127 * sin(i * pi / 254))
;
;This makes the pan constant power instead of a linear crossfade, so a
;sweep no longer dips about 3dB as it crosses centre.  Because
;cos(x) = sin(127 - x) the one table does both sides, and it sits in
;front of the multiply that was already there - no extra arithmetic.
	.if	DEF_EFF_SINTBL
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
	.endif


valBenDbg0:
	.byte	$00


;-----------------------------------------------------------
;The capability block
;-----------------------------------------------------------
;	What this build contains, readable at RUNTIME.  A game should be
;	able to ASK rather than remember what it asked for - and a game
;	handed the engine as a binary never knew in the first place.
;
;	SIZE FIRST, the same growth idiom BEN_CONFIG uses: a caller
;	built against a six byte block keeps working against a nine byte
;	one, because it reads the length and stops.
;
;	THE BIT ASSIGNMENTS ARE A PUBLISHED CONTRACT, the same as the
;	voice numbering in DEVICEMAP.md.  A bit never moves; a new
;	capability takes the next free one; reserved bits read zero.
;
;	Assembled from the RESOLVED symbols, so it cannot disagree with
;	the build it sits in.  That is the whole reason it is here and
;	not in a table somebody maintains.
VAL_BEN_CAPSIZE		=	8

recBenCaps:
	.byte	VAL_BEN_CAPSIZE

;	b0 SID, b1 DAC, b2 OPL.  b3 to b7 reserved for the per chip
;	flags, which are a correctness feature and still to come.
	.byte	DEF_DEV_SID | (DEF_DEV_DAC << 1) | (DEF_DEV_OPL << 2)

;	b0 bend, b1 portamento, b2 vibrato, b3 pitch, b4 modulate clock.
;	The last two are DERIVED and reported anyway - a caller cares
;	whether the 250Hz clock is live and cannot deduce it.
	.byte	DEF_EFF_BEND | (DEF_EFF_PORTA << 1) | (DEF_EFF_VIB << 2) | (DEF_EFF_PITCH << 3) | (DEF_EFF_MODCLK << 4)

;	b0 filter, b1 wave table, b2 pulse table, b3 pulse clock.
	.byte	DEF_EFF_FILTER | (DEF_EFF_WAVTBL << 1) | (DEF_EFF_PLSTBL << 2) | (DEF_EFF_PULSECLK << 3)

;	b0 sample envelope, b1 loop suppression, b2 pan.
	.byte	DEF_EFF_DACENV | (DEF_EFF_LOOPSUP << 1) | (DEF_EFF_PAN << 2)

;	b0 expression, b1 sustain pedal, b2 legato, b3 envelope CCs.
	.byte	DEF_EFF_EXPR | (DEF_EFF_PEDAL << 1) | (DEF_EFF_LEGATO << 2) | (DEF_EFF_ENVCC << 3)

;	ONE PAST THE LAST BYTE the engine occupies, so a shim mapping
;	it in can work out how many 8K segments that is:
;
;		segments = (end - base + $1FFF) / $2000
;
;	Zero when the engine is not a standalone blob.  In Rene and
;	Delia it is interleaved with a player and has no contiguous
;	extent, and zero says so rather than inventing one.
	.ifdef	BEN_BLOB
	.word	benitoTop
	.else
	.word	$0000
	.endif


;-----------------------------------------------------------
benitoInit:
;-----------------------------------------------------------
	.if	DEF_DEV_SID
		JSR	_benitoCalcSIDFreq
	.endif

;	The OPL FIRST, because herbieInit is what sets the port
;	pointer - without it every register write goes through a
;	null pointer into low memory and nothing is heard.  It also
;	routes the FM into the mixer, and it needs doing whether or
;	not a map ever points at the chip.
;
;	IT USED TO BE BELOW _benitoBindVoices, and that was wrong:
;	bindVoices calls herbieRhythm, which writes registers.  It
;	was harmless only by accident - benitoInit runs once, before
;	any map is loaded, so flgBenRhy is always clear here and
;	herbieRhythm was never actually reached.  An accident is not
;	a reason, and bindVoices has an unconditional write in it
;	now.
;
;	Nothing in herbieInit needs the binding.  The SID and DAC
;	inits do, and they are still below it.
	.if	DEF_DEV_OPL
		JSR	herbieInit
	.endif

;	Before the device inits - they need to know which channel
;	owns each voice
		JSR	_benitoBindVoices

	.if	DEF_DEV_SID
		JSR	_benitoInitSIDs
	.endif

	.if	DEF_DEV_DAC
		JSR	_benitoInitDACs
	.endif

	.if	DEF_SYN_TIMES
;	CIA#2's own pair, chained, for the interrupt timing and
;	nothing else - neither program uses this chip's timers.
;
;	BOTH LATCHES $FFFF, Timer B counting Timer A's underflows.
;	That makes the composite a true 32 bit down counter rather
;	than a divider - see _benitoTimeRd - with about 71 minutes of
;	range, so no interrupt entry can outrun it.
;
;	Sixteen bits was not enough and that is not a margin thing.
;	One Timer A alone wraps in 66ms, and at low PPQN a TICK is
;	longer than that - 125ms at 4 PPQN and 120bpm - so the very
;	entries worth measuring, the ones that outlast a tick, were
;	the ones it wrapped on and reported small.
;
;	NEITHER INTERRUPT IS ENABLED and $DD0D is not touched.  CIA#2
;	is the NMI source and an NMI cannot be masked at the CPU;
;	delia masks it at the chip and that mask is left exactly as
;	it is.  A timer running with its interrupt masked raises
;	nothing.
		LDA	#$FF
		STA	$DD04
		STA	$DD05
		STA	$DD06
		STA	$DD07

		LDA	#%01010001
		STA	$DD0F

		LDA	#%00010001
		STA	$DD0E
	.endif

		JSR	_benitoInitCtrl

		JSR	_benitoInitPB

		RTS


;-----------------------------------------------------------
benitoStop:
;-----------------------------------------------------------
	.if	DEF_DEV_SID
		JSR	_benitoInitSIDs
	.endif

		JSR	_benitoInitCtrl

	.if	DEF_SYN_TIMES
;	Forget the last tick's reading.  A stop and the start that
;	follows it are not one tick apart, and measuring across the
;	pause would report it as the worst the player ever managed.
		LDA	#$00
		STA	flgBenTLHv
	.endif

	.if	DEF_DEV_DAC
;	Silence the four audio DMA channels as well
		LDA	#$00
		STA	$D720
		STA	$D730
		STA	$D740
		STA	$D750
	.endif

;	And the FM chip, which this did not do for as long as it
;	existed - stopping playback left nine voices and five drums
;	sounding.
;
;	Worth naming why it was missed, because it is the third time:
;	this routine has no device BRANCH to audit.  It is a list of
;	registers, and a device that is absent from a list is invisible
;	to any sweep that looks for a test naming the wrong set.  Which is
;	also why devscan.py cannot see this routine and the cross-reference
;	sweep can - the flags here were placed from the second, not the
;	first.
	.if	DEF_DEV_OPL
		JSR	herbieSilence
	.endif

		RTS


;-----------------------------------------------------------
;The event queue
;-----------------------------------------------------------
;	What lets an embedder call benitoQueueEvent from a main
;	loop, a raster interrupt, or anywhere else, while the
;	engine's own tick is dispatching a song.
;
;	Sixteen messages.  A game firing a burst of effects while a
;	dense bar plays is the case to survive, and sixteen is two
;	ticks' worth at any tempo anybody uses.
VAL_BEN_EVRING		=	16

;	How many to take in one tick.  Bounded for the same reason
;	every other loop in here is: an interrupt with no ceiling on
;	its work is a late tick waiting to happen.
VAL_BEN_EVBURST		=	8

valBenEvSt0:
	.res	VAL_BEN_EVRING, $00
valBenEvD10:
	.res	VAL_BEN_EVRING, $00
valBenEvD20:
	.res	VAL_BEN_EVRING, $00

cntBenEvHd:
	.byte		$00
cntBenEvTl:
	.byte		$00


;-----------------------------------------------------------
benitoQueueEvent:
;-----------------------------------------------------------
;	Put a MIDI message on the queue.  Status in .A, the two data
;	bytes in .X and .Y.  Carry set means the queue was full and
;	the message was DROPPED - which is the right answer for a
;	sound effect and the wrong one to hide.
;
;	Callable from anywhere.  PHP/SEI/PLP rather than SEI/CLI: a
;	caller who already had interrupts off must not get them back
;	on underneath itself.

		PHP
		SEI

		PHA
		PHX
		PHY

;	Full is head+1 meeting tail.  One slot is spent to tell full
;	from empty, which is cheaper than a count both sides have to
;	agree about.
		LDA	cntBenEvHd
		CLC
		ADC	#$01
		AND	#(VAL_BEN_EVRING - 1)

		CMP	cntBenEvTl
		BEQ	@full

		LDX	cntBenEvHd

		PLA
		STA	valBenEvD20, X
		PLA
		STA	valBenEvD10, X
		PLA
		STA	valBenEvSt0, X

;	The data first and the head LAST, so a drain running in the
;	middle of this sees the slot as not yet written rather than as
;	written and empty.
		LDA	cntBenEvHd
		CLC
		ADC	#$01
		AND	#(VAL_BEN_EVRING - 1)
		STA	cntBenEvHd

		PLP
		CLC
		RTS

@full:
		PLA
		PLA
		PLA

		PLP
		SEC
		RTS


;-----------------------------------------------------------
benitoDrainEvents:
;-----------------------------------------------------------
;	Everything queued since the last tick, up to a burst.  Runs
;	in the engine's own interrupt, which is what keeps it from
;	colliding with the song's events or with benitoPulse.

		LDY	#VAL_BEN_EVBURST

@loop0:
		LDA	cntBenEvHd
		CMP	cntBenEvTl
		BEQ	@exit

		PHY

		LDX	cntBenEvTl
		LDA	valBenEvSt0, X
		STA	valBenBuf0
		LDA	valBenEvD10, X
		STA	valBenBuf0 + 1
		LDA	valBenEvD20, X
		STA	valBenBuf0 + 2

		INX
		TXA
		AND	#(VAL_BEN_EVRING - 1)
		STA	cntBenEvTl

		JSR	benitoEvent

		PLY

		DEY
		BNE	@loop0

@exit:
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
		BNE	@tstbend

		JSR	_benitoPrgChange
		RTS

@tstbend:
	.if	DEF_EFF_BEND
		CMP	#$E0
		BNE	@exit

		JSR	_benitoPitchBend
	.endif

@exit:
		RTS


;-----------------------------------------------------------
benitoPulse:
;-----------------------------------------------------------
;	SID from here: the wave and pulse tables are its alone, so
;	PULSECLK rather than DEF_DEV_SID - with neither table built in,
;	the whole of this is an RTS and the ENGINE has nothing to do on
;	the tempo tick.  The player still needs its own tempo counter.
	.if	DEF_EFF_PULSECLK
	__SYN_RASTER	VAL_SYN_RASTSID

;	The LFO used to step at the top of this and the vibrato used
;	to be applied inside the loop below.  Both now live in
;	benitoModulate, which each program calls from the clock that
;	suits it - see the comment there for why the pulse was the
;	wrong clock for one of them.
;
;	Rene calls benitoModulate immediately after this, at the same
;	rate, so nothing about Rene moved.
;
;	.X is the voice for the whole loop now, so nothing has to be
;	pushed except around the ghost clear, which wants .X itself.
		LDX	#$00
@loop0:
		LDA	valBenVKey0, X
		CMP	#$FF
		LBEQ	@next0

		SEC
		LDA	valBenVCrpL0, X
		SBC	#$01
		STA	valBenVCrpL0, X
		STA	valBenTmp0
		LDA	valBenVCrpH0, X
		SBC	#$00
		STA	valBenVCrpH0, X

		ORA	valBenTmp0

		BNE	@next0

		LDA	valBenPP128
		STA	valBenVCrpL0, X
		LDA	valBenPP128 + 1
		STA	valBenVCrpH0, X

		PHX

		LDA	#$FF
		LDX	#.sizeof(BEN_SIDC_GHOST) - 1
@loop1:
		STA	recBenSIDG, X
		DEX
		BPL	@loop1

		LDA	#$00
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		PLX

		TXA
		JSR	_benitoGetSIDBase

;	The patch belongs to the channel driving this voice.  Reading it
;	live is what lets a program change part way through a note still
;	change the sound, as it always has.
		LDA	valBenVChn0, X
		ASL
		TAY

		LDA	valBenPPtr0, Y
		STA	ptrBenitoA32 + 2
		LDA	valBenPPtr0 + 1, Y
		STA	ptrBenitoA32 + 3

		LDY	#BEN_VPCH_REF::type
		LDA	(ptrBenitoA32 + 2), Y
		CMP	#$10
		BNE	@next0

	.if	DEF_EFF_WAVTBL
		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		BEQ	@pulse0

		JSR	_benitoProcPWav

		LDA	recBenSIDG + BEN_SIDC_GHOST::wmsk
		BEQ	@pulse0

;	Keep the shadow in step with the wavetable
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	valBenVGat0, X

		LDA	recBenSIDG + BEN_SIDC_GHOST::base
		STA	ptrBenitoA32
		LDA	recBenSIDG + BEN_SIDC_GHOST::base + 1
		STA	ptrBenitoA32 + 1

		LDY	#$04
		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	(ptrBenitoA32), Y

		STA	valBenDbg0
	.endif

@pulse0:
;	The pulse table is stepped whether or not there is a wave table -
;	a patch may well modulate its width and leave its waveform alone.
	.if	DEF_EFF_PLSTBL
		LDY	#BEN_VPCH_REF::psiz
		LDA	(ptrBenitoA32 + 2), Y
		BEQ	@next0

		JSR	_benitoProcPPls
	.endif

@next0:
		INX
		CPX	#VAL_BEN_NUMSVCE
		LBNE	@loop0
	.endif

		RTS


;-----------------------------------------------------------
_benitoTimeRd:
;-----------------------------------------------------------
;	CIA#2's chained pair into valBenTNow, all thirty-two bits.
;
;	BOTH LATCHES ARE $FFFF, and that is the whole trick.  A CIA
;	pair is a divider - Timer A reloads from its own latch at
;	every underflow and Timer B counts those underflows - so read
;	as one number the composite normally jumps DOWN by 65536
;	minus the latch at each reload, and is not linear.  With the
;	latch at $FFFF that jump is one, which is what it would have
;	decremented anyway, so this composite counts down by exactly
;	one per cycle and can simply be subtracted.
;
;	CIA#1's pair cannot be read this way and never could: its
;	Timer A latch is the tempo.
;
;	HIGH BYTE FIRST, then low, then high again, on both timers,
;	and round again if anything moved.
;
;	This is not belt and braces, it is the correctness of the
;	reading.  A counter cannot be read atomically: take the low
;	byte first, and if the counter crosses a byte boundary before
;	the high byte is read, the two belong to different values.
;
;	That is not hypothetical.  Reading low then high recorded
;	$3400 for a Timer A that was at $3500 - two hundred and fifty
;	six counts LOW - about one entry in two hundred, which is
;	how often its low byte is near zero.  A too-low reading at
;	TimeIn makes the elapsed come out NEGATIVE, which pegs the
;	peak and counts a false late off one arithmetic accident.
;
;	Reading high first inverts the exposure: a rollover between
;	the two reads must decrement the high byte, so re-reading it
;	catches exactly the case that was being missed.  Timer A
;	underflowing into Timer B is caught by the same checks -
;	which is what the previous version guarded, and all it
;	guarded.

	.if	DEF_SYN_TIMES
@retry:
		LDA	$DD07
		STA	valBenTNow + 3
		LDA	$DD06
		STA	valBenTNow + 2

		LDA	$DD05
		STA	valBenTNow + 1
		LDA	$DD04
		STA	valBenTNow

		LDA	$DD05
		CMP	valBenTNow + 1
		BNE	@retry

		LDA	$DD06
		CMP	valBenTNow + 2
		BNE	@retry

		LDA	$DD07
		CMP	valBenTNow + 3
		BNE	@retry
	.endif

		RTS


;-----------------------------------------------------------
benitoPollIn:
;-----------------------------------------------------------
;	Note where the clock stands as a poll begins.
;
;	Only .A and .X, because the caller is between its own PHZ and
;	PLZ and has nothing else to spare.

	.if	DEF_SYN_TIMES
		JSR	_benitoTimeRd

		LDX	#$03
@copy0:
		LDA	valBenTNow, X
		STA	valBenTPol0, X
		DEX
		BPL	@copy0
	.endif

		RTS


;-----------------------------------------------------------
benitoPollOut:
;-----------------------------------------------------------
;	What that poll cost, into the worst seen.
;
;	valBenTNow and valBenTDt are the interrupt's scratch and are
;	borrowed here on purpose: interrupts are OFF inside the poll,
;	so the two cannot be in the middle of each other.

	.if	DEF_SYN_TIMES
		JSR	_benitoTimeRd

		SEC
		LDA	valBenTPol0
		SBC	valBenTNow
		STA	valBenTDt
		LDA	valBenTPol0 + 1
		SBC	valBenTNow + 1
		STA	valBenTDt + 1
		LDA	valBenTPol0 + 2
		SBC	valBenTNow + 2
		STA	valBenTDt + 2
		LDA	valBenTPol0 + 3
		SBC	valBenTNow + 3
		STA	valBenTDt + 3

		LDA	valBenTDt + 2
		ORA	valBenTDt + 3
		BNE	@peg0

		LDA	valBenTDt + 1
		CMP	valBenTPolW + 1
		BCC	@out0
		BNE	@keep0

		LDA	valBenTDt
		CMP	valBenTPolW
		BCC	@out0

@keep0:
		LDA	valBenTDt
		STA	valBenTPolW
		LDA	valBenTDt + 1
		STA	valBenTPolW + 1

		BRA	@out0

@peg0:
		LDA	#$FF
		STA	valBenTPolW
		STA	valBenTPolW + 1

@out0:
	.endif

		RTS


;-----------------------------------------------------------
benitoTimeIn:
;-----------------------------------------------------------
;	Note where the tick chain stands as this entry begins.
;
;	Called by each program from its own interrupt, the same way
;	benitoModulate is - and for the same reason, that the two
;	programs do not share one.

	.if	DEF_SYN_TIMES
		JSR	_benitoTimeRd

		LDX	#$03
@copy0:
		LDA	valBenTNow, X
		STA	valBenT0, X
		DEX
		BPL	@copy0

;	And say that this entry has a reading to be measured
;	against - see flgBenTHav.
		LDA	#$FF
		STA	flgBenTHav

;	And the gap since the last tick's entry, which is the tick's
;	own timekeeping rather than the handler's.  valBenTDt is
;	scratch here - benitoTimeOut rebuilds it from its own reading
;	before using it.
		LDA	flgBenTLHv
		BEQ	@keep1

		SEC
		LDA	valBenTLst
		SBC	valBenTNow
		STA	valBenTDt
		LDA	valBenTLst + 1
		SBC	valBenTNow + 1
		STA	valBenTDt + 1
		LDA	valBenTLst + 2
		SBC	valBenTNow + 2
		STA	valBenTDt + 2
		LDA	valBenTLst + 3
		SBC	valBenTNow + 3
		STA	valBenTDt + 3

		LDA	valBenTDt + 2
		ORA	valBenTDt + 3
		BNE	@peg1

		LDA	valBenTDt + 1
		CMP	valBenTGap + 1
		BCC	@keep1
		BNE	@set1

		LDA	valBenTDt
		CMP	valBenTGap
		BCC	@keep1

@set1:
		LDA	valBenTDt
		STA	valBenTGap
		LDA	valBenTDt + 1
		STA	valBenTGap + 1

		BRA	@keep1

@peg1:
		LDA	#$FF
		STA	valBenTGap
		STA	valBenTGap + 1

@keep1:
		LDX	#$03
@copy1:
		LDA	valBenTNow, X
		STA	valBenTLst, X
		DEX
		BPL	@copy1

		LDA	#$FF
		STA	flgBenTLHv
	.endif

		RTS


;-----------------------------------------------------------
benitoTimeOut:
;-----------------------------------------------------------
;	What this entry cost, into the peak - and count it if it
;	outlasted a whole tick.
;
;	Clobbers .A, .X, .Y AND .Z, because the subtraction is a Q
;	one and Q is all four of them.  So this belongs after the
;	engine has finished and before the registers are pulled,
;	which is where both callers already put it - delia pulls Z,
;	Y, X, A and P within five instructions of the return.
;
;	It used to say ".A and the flags", which was true of the
;	sixteen bit version it describes no longer.

	.if	DEF_SYN_TIMES
;	An entry benitoTimeIn never saw measures nothing.  Rene
;	reaches here from its non-CIA path as well, and sandy's audio
;	DMA alarm shares the line, so this is the common case rather
;	than a guard against the impossible.
		LDA	flgBenTHav
		LBEQ	@exit0

		LDA	#$00
		STA	flgBenTHav

		JSR	_benitoTimeRd

;	The elapsed.  Thirty-two bits, and correct without any
;	borrow case at all, because CIA#2's composite is linear -
;	see _benitoTimeRd for why that is true here and was not on
;	CIA#1.
;
;	WRITTEN OUT, not looped and not Q.  A loop wants a counter,
;	and CPX SETS THE CARRY - the borrow does not survive to the
;	next byte, which is how the first version of this was wrong
;	while assembling and running perfectly.  DEY would do, but
;	four subtractions written out cannot be subtle at all, and
;	this runs once a tick.
		SEC
		LDA	valBenT0
		SBC	valBenTNow
		STA	valBenTDt
		LDA	valBenT0 + 1
		SBC	valBenTNow + 1
		STA	valBenTDt + 1
		LDA	valBenT0 + 2
		SBC	valBenTNow + 2
		STA	valBenTDt + 2
		LDA	valBenT0 + 3
		SBC	valBenTNow + 3
		STA	valBenTDt + 3

	.if	DEF_SYN_TLOG
;	Frozen once the first unaccountable entry has been recorded -
;	see flgBenTFrz.
		LDA	flgBenTFrz
		BNE	@logend

;	Everything the sum was made of, sixteen bytes, one monitor
;	line an entry:
;
;		+0	valBenT0	what benitoTimeIn read
;		+4	valBenTNow	what this call read
;		+8	valBenTPer	the period reneSetTimer copied
;		+C	valBenTDt	what the subtraction made of it
;
;	Recorded rather than reasoned about, because three designs
;	have now been argued into place from the source and all
;	three were wrong on the machine.
		LDA	ptrBenTLog
		STA	ptrBenitoA32
		LDA	ptrBenTLog + 1
		STA	ptrBenitoA32 + 1
		LDA	ptrBenTLog + 2
		STA	ptrBenitoA32 + 2
		LDA	ptrBenTLog + 3
		STA	ptrBenitoA32 + 3

		LDZ	#$00

		LDX	#$00
@log0:
		LDA	valBenT0, X
		NOP
		STA	(ptrBenitoA32), Z
		INZ
		INX
		CPX	#$04
		BNE	@log0

		LDX	#$00
@log1:
		LDA	valBenTNow, X
		NOP
		STA	(ptrBenitoA32), Z
		INZ
		INX
		CPX	#$04
		BNE	@log1

		LDX	#$00
@log2:
		LDA	valBenTPer, X
		NOP
		STA	(ptrBenitoA32), Z
		INZ
		INX
		CPX	#$04
		BNE	@log2

		LDX	#$00
@log3:
		LDA	valBenTDt, X
		NOP
		STA	(ptrBenitoA32), Z
		INZ
		INX
		CPX	#$04
		BNE	@log3

;	And stop here if this was the entry we cannot account for.
;	The test is the same one that pegs the peak: an elapsed that
;	will not fit in sixteen bits.
		LDA	valBenTDt + 2
		ORA	valBenTDt + 3
		BEQ	@lgnext

		LDA	#$FF
		STA	flgBenTFrz

@lgnext:
;	On to the next slot, and round again after 256 of them - the
;	low byte of the high half is masked rather than compared, so
;	the buffer is exactly $5F000 to $5FFFF and cannot run away
;	into whatever is above it.
		CLC
		LDA	ptrBenTLog
		ADC	#$10
		STA	ptrBenTLog
		LDA	ptrBenTLog + 1
		ADC	#$00
		ORA	#$F0
		STA	ptrBenTLog + 1

@logend:
	.endif

;	LATE IS NOT INFERRED FROM TIMER GEOMETRY ANY MORE.  It is
;	simply whether this entry lasted a whole tick, which is a
;	compare against the period reneSetTimer keeps.
;
;	The test it replaces looked for CIA#1 Timer B to borrow, and
;	that evidence is never there: Timer B has just RELOADED when
;	a tick begins - the reload is the tick - so a whole period
;	later it is back near the same value and the subtraction does
;	not borrow.  It could report nothing and did.
		SEC
		LDA	valBenTDt
		SBC	valBenTPer
		LDA	valBenTDt + 1
		SBC	valBenTPer + 1
		LDA	valBenTDt + 2
		SBC	valBenTPer + 2
		LDA	valBenTDt + 3
		SBC	valBenTPer + 3

		BCC	@peak0

		INC	cntBenLate
		BNE	@peak0
		INC	cntBenLate + 1

@peak0:
;	The peak is sixteen bits and 65535 counts is 66ms.  An entry
;	past that is pegged rather than wrapped - it is still a real
;	measurement, it is simply larger than the field.
		LDA	valBenTDt + 2
		ORA	valBenTDt + 3
		BNE	@peg0

		LDA	valBenTDt + 1
		CMP	valBenTPk + 1
		BCC	@exit0
		BNE	@keep0

		LDA	valBenTDt
		CMP	valBenTPk
		BCC	@exit0

@keep0:
		LDA	valBenTDt
		STA	valBenTPk
		LDA	valBenTDt + 1
		STA	valBenTPk + 1

		BRA	@exit0

@peg0:
		LDA	#$FF
		STA	valBenTPk
		STA	valBenTPk + 1

@exit0:
	.endif

		RTS


;-----------------------------------------------------------
benitoModulate:
;-----------------------------------------------------------
;	Step the shared vibrato LFO and swing every sounding voice
;	around its base frequency.
;
;	This was the top and the middle of benitoPulse, which tied
;	the LFO to the tempo in both programs.  Right for Rene: the
;	pulse is its clock, benitoSetLFORate sizes the increment from
;	exactly the period reneSetTimer was given, and the two agree.
;
;	Wrong for Delia, where they are different numbers.  Its
;	reneSetTimer gets VAL_DEL_TICKUS - a millisecond - while
;	benitoPulse runs off a countdown inside that tick, at the
;	128th note, 15ms at the default tempo.  An increment sized
;	for a 1kHz step taken at 66Hz is not a slightly coarse
;	vibrato, it is a swing sixty six times too slow that also
;	changes speed with the tempo.
;
;	So each program calls this from what it has.  Rene from
;	plyrIRQ right after benitoPulse, unchanged.  Delia from the
;	millisecond tick on a divider, fixed at 250Hz with a constant
;	increment from benitoSetLFOStep.
;
;	The LFO steps whether or not anything is listening, so that a
;	wheel pushed up joins the swing already in progress rather
;	than starting it from wherever it was abandoned.

	.if	DEF_EFF_VIB
		JSR	_benitoStepLFO
	.endif

;	Portamento is latched and re-raised: cleared here, and every
;	voice that steps without arriving puts it back.  So the walk
;	stops costing anything on the tick after the last glide lands,
;	without anybody having to count how many are running.
	.if	DEF_EFF_PORTA
		LDA	flgBenPrt
		BEQ	@prt0

		LDA	#$00
		STA	flgBenPrt

		LDA	#$FF

@prt0:
		STA	valBenPrtWk
	.endif

;	The wheel gates the SID walk only.  It used to gate both, which
;	was right while the rate was the only thing a tick moved.
	.if	DEF_DEV_SID
	__SYN_RASTER	VAL_SYN_RASTSID

	.if	DEF_EFF_MODWALK
	.if	DEF_EFF_VIB
		LDA	flgBenMod
	.if	DEF_EFF_PORTA
		ORA	valBenPrtWk
	.endif
	.else
		LDA	valBenPrtWk
	.endif
		BEQ	@dac

		LDX	#$00
@loop0:
		LDA	valBenVKey0, X
		CMP	#$FF
		BEQ	@next0

;	The glide first, because it moves the BASE the vibrato then
;	swings around.  Both write the frequency; the vibrato writing
;	second is what makes it the outer one.
	.if	DEF_EFF_PORTA
		JSR	_benitoVPrtStep
	.endif

	.if	DEF_EFF_VIB
		JSR	_benitoApplyVib
	.endif

@next0:
		INX
		CPX	#VAL_BEN_NUMSVCE
		BNE	@loop0
	.endif
	.endif

@dac:
	.if	DEF_DEV_DAC
	__SYN_RASTER	VAL_SYN_RASTDAC

;	And the sample voices.  There is one ring per audio DMA
;	channel, so one voice to a channel and no map to walk - and
;	an idle voice says so in its base note.
;
;	Three independent reasons to walk them now: a wheel that swings
;	the RATE, an envelope that moves the LEVEL, and a glide that
;	moves the rate for a different reason.  A synth doing none of
;	them pays two loads, two ORAs and a branch.
	.if	DEF_EFF_MODCLK
;	Three reasons to walk and any of them may be absent, so the
;	LOAD moves to whichever is still first in the chain while the
;	branch stays put.  All on, this is the four instructions it
;	always was.
	.if	DEF_EFF_DACENV
		LDA	flgBenEnv
	.if	DEF_EFF_VIB
		ORA	flgBenMod
	.endif
	.if	DEF_EFF_PORTA
		ORA	valBenPrtWk
	.endif
	.elseif	DEF_EFF_VIB
		LDA	flgBenMod
	.if	DEF_EFF_PORTA
		ORA	valBenPrtWk
	.endif
	.else
		LDA	valBenPrtWk
	.endif
		BEQ	@opl

		LDX	#$00
@loop1:
		LDA	valBenDBas0, X
		CMP	#$FF
		BEQ	@next1

	.if	DEF_EFF_DACENV
		JSR	_benitoDACEnvStep
	.endif

;	A glide rebuilds the rate itself when it moves, because the
;	wheel below may not be there to do it.
	.if	DEF_EFF_PORTA
		JSR	_benitoDPrtStep
	.endif

;	The rate only wants rebuilding when something is swinging it.
;	An envelope has already written the level and left the pitch
;	alone, so it must not drag the whole rate calculation in with
;	it a thousand times a second.
	.if	DEF_EFF_VIB
		LDA	flgBenMod
		BEQ	@next1

		JSR	_benitoDACRate
	.endif

@next1:
		INX
		CPX	#VAL_BEN_NUMDVCE
		BNE	@loop1
	.endif
	.endif

@opl:
	.if	DEF_DEV_OPL
	__SYN_RASTER	VAL_SYN_RASTOPL

;	And the OPL's nine, under the same gate as the other two.
;
;	Unlike the SID's loop the rebuild is CONDITIONAL.  A SID
;	writes two registers; the OPL writes two PORT PAIRS, which is
;	four writes with a PHZ/PLZ around each, and doing that nine
;	times a tick for a channel whose wheel is at rest is worth
;	the load and the branch to avoid.
	.if	DEF_EFF_MODWALK
	.if	DEF_EFF_VIB
		LDA	flgBenMod
	.if	DEF_EFF_PORTA
		ORA	valBenPrtWk
	.endif
	.else
		LDA	valBenPrtWk
	.endif
		BEQ	@exit

		LDX	#$00
@loop2:
		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@next2

;	The glide first, because it moves the BASE the vibrato swings
;	around - though here both end up in one offset and one write,
;	so the ordering is arithmetic rather than audible.
	.if	DEF_EFF_PORTA
		JSR	_herbieOPrtStep
		BCS	@move2
	.endif

	.if	DEF_EFF_VIB
		LDY	valHrbChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@next2

		TYA
		ASL
		TAY

		LDA	valBenMDep0, Y
		ORA	valBenMDep0 + 1, Y
		BEQ	@next2
	.else
		BRA	@next2
	.endif

@move2:
		JSR	_herbieVPitch

@next2:
		INX
		CPX	#VAL_BEN_NUMOVCE
		BNE	@loop2
	.endif
	.endif

@exit:
;	Back to the tick's own colour, so whatever the caller does
;	next is not credited to whichever device happened to be last.
	__SYN_RASTER	VAL_SYN_RASTTICK

		RTS


;-----------------------------------------------------------
benitoSetLFOStep:
;-----------------------------------------------------------
	.if	DEF_EFF_VIB
;	Set the vibrato phase increment directly, low byte in .A and
;	high byte in .X.
;
;	For a program whose modulation clock is a fixed rate rather
;	than the tempo.  Delia's is, so benitoSetLFORate - which
;	sizes the increment from the PULSE period and is called from
;	inside reneSetTimer - must not have the last word there.

		STA	valBenLFOI0
		STX	valBenLFOI0 + 1
	.endif

		RTS


;-----------------------------------------------------------
_benitoModCheck:
;-----------------------------------------------------------
	.if	DEF_EFF_VIB
;	Recompute flgBenMod from the sixteen channel depths.
;
;	Called wherever a depth is written - the mod wheel, and the
;	two places that force it back to zero - so the scan is paid
;	on a controller event and never on a tick.
;
;	.A and .X survive; every caller is in the middle of its own
;	work and .Y in particular is holding a channel offset.

		PHA
		PHX

		LDA	#$00
		STA	flgBenMod

		LDX	#(VAL_BEN_NUMMCHN * 2) - 2
@loop0:
		LDA	valBenMFac0, X
		ORA	valBenMFac0 + 1, X
		BEQ	@next0

		LDA	#$01
		STA	flgBenMod

		BRA	@done0

@next0:
		DEX
		DEX
		BPL	@loop0

@done0:
		PLX
		PLA
	.endif

		RTS


;-----------------------------------------------------------
benitoClearPB:
;-----------------------------------------------------------
		JSR	_benitoInitPB

		RTS

;The mask that rounds an address DOWN to a chunk boundary,
;which is the two's complement of the chunk size - the low
;byte of it is $00 for any chunk of $100 or more, so only
;this one is worth naming.
VAL_BEN_CHKMSK1	=	($100 - (SIZ_SND_CHUNK >> 8)) & $FF

;-----------------------------------------------------------
benitoAlignPBPage:
;-----------------------------------------------------------
;	Where should the payload of the record at ptrBenitoPBDes16
;	actually be written?  ptrBenitoPBDat32 goes in holding where
;	the loader was going to put it and may come back higher.
;
;	This has to be asked BEFORE the bytes are written, and that
;	is the whole reason it exists as a separate call.  Both
;	loaders write the payload and then hand the record over, so
;	by the time benitoAcceptPBPage sees one the bytes are
;	already down and moving them would mean copying them again.
;
;	Only the FIRST data record of a sample moves, and only up to
;	the next SIZ_SND_CHUNK boundary.  That is what lets sandy
;	assume every psmp is chunk aligned: 64K is a multiple of the
;	chunk, so an aligned chunk sized read can never straddle a
;	bank edge, and what an F018 job does there never has to be
;	answered.  It says nothing about the read after a loop
;	rewind, which starts at lpsrc and is aligned to nothing.
;
;	A continuation must NOT move.  benitoAcceptPBPage grows ssiz
;	for one precisely because its bytes sit straight after the
;	ones before it, and a gap there would be played.
;
;	It reads state and writes none, so asking twice for the same
;	record - or aligning one that is then refused - gives the
;	same answer both times.  A loader that never asks still
;	works exactly as it did; nothing yet depends on the
;	alignment, only benefits from it.

		LDY	#BEN_PBHD_DESC::type
		LDA	(ptrBenitoPBDes16), Y
		CMP	#$20
		BNE	@exit

		LDY	#BEN_PBHD_DESC::page
		LDA	(ptrBenitoPBDes16), Y
		CMP	#$01
		BNE	@exit

;	Same test benitoAcceptPBPage makes, and it must stay the
;	same one: a record this says is a new sample is a record
;	that seats psmp, and a record it says continues one is a
;	record that only grows ssiz.  $FF is "none yet" and no
;	masked index can be it.
		LDY	#BEN_PBHD_DESC::index
		LDA	(ptrBenitoPBDes16), Y
		AND	#$1F
		CMP	valBenLastSmp
		BEQ	@exit

;	Round up: add one less than a chunk, then clear the bits
;	below it.  The low byte of the sum is thrown away rather
;	than masked, because the mask there is zero - but its CARRY
;	is not, which is why the store of $00 sits between the two
;	adds.  Neither LDA, STA nor AND touches the carry.
		CLC
		LDA	ptrBenitoPBDat32
		ADC	#<(SIZ_SND_CHUNK - 1)
		LDA	#$00
		STA	ptrBenitoPBDat32

		LDA	ptrBenitoPBDat32 + 1
		ADC	#>(SIZ_SND_CHUNK - 1)
		AND	#VAL_BEN_CHKMSK1
		STA	ptrBenitoPBDat32 + 1

		LDA	ptrBenitoPBDat32 + 2
		ADC	#$00
		STA	ptrBenitoPBDat32 + 2

		LDA	ptrBenitoPBDat32 + 3
		ADC	#$00
		STA	ptrBenitoPBDat32 + 3

@exit:
		RTS


;-----------------------------------------------------------
benitoAcceptPBPage:
;-----------------------------------------------------------
		LDY	#$00
		LDA	(ptrBenitoPBDes16), Y

;	A record for a device this build does not have is TAKEN AND
;	DISCARDED rather than refused, so a bank written for a full
;	machine still loads on a reduced one - minus the patches it
;	could not have used anyway.
;
;	Refusing would also have behaved two ways: felicity skips a
;	refused record and carries on, scott answers SCO_NAK_ENGINE and
;	fails the transfer.  The same file loading from the card and
;	being rejected over the wire is a bug report waiting to happen.
		CMP	#$10
	.if	DEF_DEV_SID
		LBEQ	@tstcore
	.else
		LBEQ	@shed
	.endif

		CMP	#$20
	.if	DEF_DEV_DAC
		BEQ	@tstsamp
	.else
		BEQ	@shed
	.endif

		CMP	#$30
	.if	DEF_DEV_OPL
		LBEQ	@tstopl
	.else
		LBEQ	@shed
	.endif

@fail:
		SEC
		RTS

	.if	.not (DEF_DEV_SID & DEF_DEV_DAC & DEF_DEV_OPL)
@shed:
;	Took it, did nothing with it.  Carry clear is what tells the
;	loader to move on to the next record.
		CLC
		RTS
	.endif

	.if	DEF_DEV_OPL
@tstopl:
;	One page, one fixed size, and no table to follow it - which
;	makes this simpler than either of the others.  A voice patch
;	has a wave table and a pulse table behind it and a sample
;	arrives in as many pieces as it needs; sixteen bytes of
;	registers is the whole instrument.
		TAZ

		INY
		LDA	(ptrBenitoPBDes16), Y
		AND	#$1F

		ASL
		TAX
		LDA	idxBenOPc0, X
		STA	ptrBenitoA32
		LDA	idxBenOPc0 + 1, X
		STA	ptrBenitoA32 + 1

		INY
		LDA	(ptrBenitoPBDes16), Y
		LBNE	@fail

;	Exactly the core's size.  Not at least - a record claiming
;	more would be read past its own end, and one claiming less
;	would leave half an instrument behind with no way to know.
		LDY	#BEN_PBHD_DESC::sizeBE
		LDA	(ptrBenitoPBDes16), Y
		LBNE	@fail

		INY
		LDA	(ptrBenitoPBDes16), Y
		CMP	#.sizeof(BEN_OPCH_CORE)
		LBNE	@fail

		LDY	#$00
		TZA
		STA	(ptrBenitoA32), Y

		LDX	#.sizeof(BEN_OPCH_CORE) - 1
		LDZ	#$00
@oplcp0:
		INY

		NOP
		LDA	(ptrBenitoPBDat32), Z
		INZ

		STA	(ptrBenitoA32), Y

		DEX
		BPL	@oplcp0

		JMP	@accept
	.endif

	.if	DEF_DEV_DAC
@tstsamp:
		TAZ

		INY
		LDA	(ptrBenitoPBDes16), Y
		AND	#$1F

		STA	valBenSmpIx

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
;	This record's size, little endian, where the frame carries
;	it big endian.
		LDY	#BEN_PBHD_DESC::sizeBE
		LDA	(ptrBenitoPBDes16), Y
		STA	valBenSmpSz + 1
		INY
		LDA	(ptrBenitoPBDes16), Y
		STA	valBenSmpSz

;	Same sample as the last data record?  Then this one
;	CONTINUES it - the loader wrote the bytes straight after
;	the ones before, so the address stands and only the length
;	grows.  That is what carries a sample past 65,535 bytes.
		LDA	valBenSmpIx
		CMP	valBenLastSmp
		BEQ	@valsapp

		STA	valBenLastSmp

		LDZ	#BEN_SPCH_REF::ssiz
		LDA	valBenSmpSz
		STA	(ptrBenitoA32), Z
		INZ
		LDA	valBenSmpSz + 1
		STA	(ptrBenitoA32), Z
		INZ
		LDA	#$00
		STA	(ptrBenitoA32), Z
		INZ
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

;	The fourth byte is the whole point.  psmp used to be three
;	bytes because the audio DMA could only address 24 bits and
;	there was no sense holding what it could not use.  It does
;	not address the sample at all now - sandy copies the sample
;	down to a ring the DMA CAN see - so this can name attic RAM
;	at $08000000, which is where the payload now lives.
		INZ
		LDA	ptrBenitoPBDat32 + 3
		STA	ptrBenitoB32 + 3
		STA	(ptrBenitoA32), Z

		JMP	@valsadv


@valsapp:
;	A continuation.  Only the length moves; the data is
;	contiguous with what came before it, so psmp still names
;	the first byte of the whole sample.
		LDZ	#BEN_SPCH_REF::ssiz

		CLC
		LDA	(ptrBenitoA32), Z
		ADC	valBenSmpSz
		STA	(ptrBenitoA32), Z
		INZ
		LDA	(ptrBenitoA32), Z
		ADC	valBenSmpSz + 1
		STA	(ptrBenitoA32), Z
		INZ
		LDA	(ptrBenitoA32), Z
		ADC	#$00
		STA	(ptrBenitoA32), Z
		INZ
		LDA	(ptrBenitoA32), Z
		ADC	#$00
		STA	(ptrBenitoA32), Z


@valsadv:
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
;	A core record starts a sample afresh, so the next data
;	record for it begins rather than continues.  Without this
;	a second load of the same bank would append to the length
;	the first one left behind.
		LDA	#$FF
		STA	valBenLastSmp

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

;	ssiz and psmp are left alone, so a PATCH of the head alone
;	keeps the sample's data.  A bank load clears them first in
;	_benitoInitPB, and the next data record seats them afresh.

		JMP	@accept
	.endif

	.if	DEF_DEV_SID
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
;	Up to 510 bytes, which is 255 entries - the ceiling on both sides,
;	since wsiz and the index that walks it are both bytes.  An odd
;	length is not a table of pairs at all.
		LDY	#BEN_PBHD_DESC::sizeBE
		LDA	(ptrBenitoPBDes16), Y
		CMP	#$02
		LBCS	@fail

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
;	The entry count is the byte length halved.  The length reaches 510
;	now, so this is a sixteen bit shift and the answer is its low
;	byte.  .Y arrives on the LOW length byte.
		DEY
		LDA	(ptrBenitoPBDes16), Y
		LSR
		INY
		LDA	(ptrBenitoPBDes16), Y
		ROR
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

;	The fourth byte, without which a table staged in attic RAM
;	is read back from main memory with its top byte missing.
		INZ
		LDA	ptrBenitoPBDat32 + 3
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
	.endif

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

	.if	DEF_DEV_SID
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
	.endif


	.if	DEF_DEV_OPL
		LDA	idxBenOPc0
		STA	ptrBenitoA32
		LDA	idxBenOPc0 + 1
		STA	ptrBenitoA32 + 1

		LDX	#$00
@loop4:
		LDA	#$00
		LDY	#.sizeof(BEN_OPCH_REF) - 1
@loop5:
		STA	(ptrBenitoA32), Y
		DEY
		BPL	@loop5

		CLC
		LDA	ptrBenitoA32
		ADC	#<.sizeof(BEN_OPCH_REF)
		STA	ptrBenitoA32
		LDA	ptrBenitoA32 + 1
		ADC	#>.sizeof(BEN_OPCH_REF)
		STA	ptrBenitoA32 + 1

		INX
		CPX	#VAL_BEN_NUMOPCH
		BNE	@loop4
	.endif


	.if	DEF_DEV_DAC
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
	.endif


		RTS


;-----------------------------------------------------------
_benitoCCChange:
;-----------------------------------------------------------
;	Controllers that mean the same thing whatever the channel is
;	come first - the mod wheel, and the RPN pair with the data
;	entry that follows it.

		LDA	valBenBuf0 + 1

	.if	DEF_EFF_VIB
		CMP	#$01
		LBEQ	@modwhl
	.endif

	.if	DEF_EFF_BEND
		CMP	#$06
		LBEQ	@dataent
	.endif

	.if	DEF_EFF_EXPR
		CMP	#$0B
		LBEQ	@expr
	.endif

	.if	DEF_EFF_PEDAL
		CMP	#$40
		LBEQ	@pedal
	.endif

	.if	DEF_EFF_LEGATO
		CMP	#$44
		LBEQ	@legato
	.endif

	.if	DEF_EFF_PORTA
		CMP	#$05
		LBEQ	@porttim

		CMP	#$41
		LBEQ	@portsw
	.endif

;	Two numbers, one control, the same way CC 74 and CC 16 both
;	reach the filter cutoff.  67 is the SOFT PEDAL, which this
;	synth has never implemented and which is where a performer's
;	foot already is; 80 is General Purpose 5, which is what a file
;	should send, because a file claiming 67 is claiming something
;	about una corda that it does not mean.
	.if	DEF_EFF_LOOPSUP
		CMP	#$43
		LBEQ	@loopsup

		CMP	#$50
		LBEQ	@loopsup
	.endif

;	The envelope controllers are device independent, because the
;	CHANNEL STATE is - both devices read the same byte and only the
;	application differs.  A SID seats it into $D405/$D406 at note
;	on; a sample voice steps a gain from it.
	.if	DEF_EFF_ENVCC
		CMP	#$48
		LBEQ	@envrel

		CMP	#$49
		LBEQ	@envatk

		CMP	#$4B
		LBEQ	@envdcy
	.endif

;	Channel mode messages.  122 is Local Control and means nothing
;	here; 124 to 127 are the omni/mono/poly switches, which the
;	spec says also imply All Notes Off.
		CMP	#$78
		LBEQ	@allsnd

		CMP	#$79
		LBEQ	@rstctl

		CMP	#$7A
		LBEQ	@ignore

		CMP	#$7B
		LBCS	@allnote

	.if	DEF_EFF_BEND
		CMP	#$64
		LBEQ	@rpnlsb

		CMP	#$65
		LBEQ	@rpnmsb
	.endif

		LDA	valBenBuf0
		JSR	_benitoChanDev
		BCS	@exit

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@dac
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@opl
	.endif

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@exit

;	The filter is CHIP state - one cutoff, one resonance and one mode
;	for all three voices - so a channel sets the filter of whichever
;	chip its own voices sit on.  Two channels sharing a chip share
;	its filter and the last write wins, which is the hardware showing
;	through rather than being hidden.
		LDA	valBenBuf0 + 1

;	Cutoff MSB.  CC 74 is what a DAW calls brightness; CC 16 is
;	General Purpose 1, whose defined LSB partner is CC 48, so a
;	sequencer emitting a proper 14 bit pair lands here too.
	.if	DEF_EFF_FILTER
		CMP	#$4A
		BEQ	@fcutms

		CMP	#$10
		BNE	@tstfcls

@fcutms:
		JMP	_benitoFCutMS

@tstfcls:
		CMP	#$30
		BNE	@tstfres

		JMP	_benitoFCutLS

@tstfres:
		CMP	#$47
		BNE	@tstfmod

		JMP	_benitoFRes

@tstfmod:
		CMP	#$46
		BNE	@tstvol

		JMP	_benitoFMode
	.endif

;	CC 7 is master volume, and it IS SID only by construction - a
;	DAC channel never reaches this chain, and answers CC 7 in its
;	own branch as a per channel level.
;
;	The envelope controllers used to be tested here too.  They are
;	not device specific any more, so they moved to the top.
@tstvol:
		CMP	#$07
		BNE	@exit

		JMP	_benitoSVol
	.else
		JMP	@exit
	.endif

@exit:
		RTS

	.if	DEF_DEV_OPL
@opl:
;	.X is the OPL voice, valBenCurCh the channel that owns it.
;
;	Both numbers are ones the SID branch uses for something else -
;	71 is resonance there and 74 is cutoff - and neither collides,
;	because a channel reaches one branch or the other and never
;	both.  That is the pattern CC 7 set.
;
;	The envelope trio is NOT here.  It is device independent,
;	stored at the top of this routine, and read at note on by
;	_herbieVApply - the same "next note only" rule the SID states.
		LDA	valBenBuf0 + 1

		CMP	#$47
		BEQ	@oplfbk

		CMP	#$07
		BEQ	@oplvol

		CMP	#$4A
		BNE	@exit

;	CC 74, brightness
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		STA	valBenOBri0, Y

		BRA	@oplset

@oplvol:
;	CC 7, channel volume.  Genuinely PER CHANNEL here, unlike
;	the SID's, which is the chip's master level and takes its
;	neighbours with it - the OPL has a total level per operator
;	and nothing has to be shared.
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenVol0, Y

		BRA	@oplset

@oplfbk:
;	CC 71, feedback
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		STA	valBenOFbk0, Y

@oplset:
;	And onto every voice the channel is sounding.  Unlike the
;	envelope, both of these are heard for as long as a note lasts
;	rather than only at the front of it, so a live rewrite is the
;	entire point of them.
		LDX	#$FF
@oplwalk:
		JSR	_herbieNextVoice
		BCS	@exit

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@oplwalk

		JSR	_herbieVApply

		BRA	@oplwalk
	.endif

	.if	DEF_EFF_ENVCC
@envrel:
		JMP	_benitoSRel

@envatk:
		JMP	_benitoSAtk

@envdcy:
		JMP	_benitoSDcy
	.endif

	.if	DEF_DEV_DAC
@dac:
;	.X is the DAC voice, valBenCurCh the channel that owns it.  The
;	level and the pan are stored against the CHANNEL - they have to
;	follow it if the map ever points it somewhere else.
		LDA	valBenBuf0 + 1
		CMP	#$07
		BEQ	@vol

	.if	DEF_EFF_PAN
		CMP	#$0A
		BNE	@exit

;	CC 10, pan
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		STA	valBenPan0, Y

		JMP	@setlvl
	.else
		BRA	@exit
	.endif

@vol:
;	CC 7, channel volume
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		STA	valBenVol0, Y

@setlvl:
	.if	DEF_DEV_DAC
		TXA
		JSR	_benitoSetDACLvl
	.endif

;		LDA	valBenBuf0 + 2
;		ASL
;		STA	$D402
;		STA	$D403

;		STA	$D020

		RTS
	.endif


	.if	DEF_EFF_BEND
@rpnmsb:
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		STA	valBenRPNM0, X

		RTS

@rpnlsb:
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		STA	valBenRPNL0, X

		RTS

@dataent:
;	CC 6.  Only RPN 0 - pitch bend sensitivity - means anything
;	here, and only the whole semitones of it; the cents that would
;	arrive in CC 38 are ignored.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenRPNM0, X
		ORA	valBenRPNL0, X
		BNE	@exit2

		LDA	valBenBuf0 + 2
		BEQ	@exit2

		CMP	#(VAL_BEN_PBRNGMAX + 1)
		BCC	@setrng

		LDA	#VAL_BEN_PBRNGMAX

@setrng:
		STA	valBenPBRg0, X

;	The wheel may already be off centre, so the standing bend has
;	to be re-derived against the range that just arrived
		JSR	_benitoPBUpdate
	.endif

@exit2:
		RTS

	.if	DEF_EFF_PEDAL
@pedal:
;	CC 64.  64 and up is "down" by convention.  The pedal is channel
;	state, so it is latched whatever the channel drives.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		CMP	#$40
		BCC	@pedup

		LDA	#$FF
		STA	valBenPedal0, X

		RTS

@pedup:
		JSR	_benitoPedalUp

		RTS
	.endif

	.if	DEF_EFF_LEGATO
@legato:
;	CC 68, Legato Footswitch.  64 and up is on, the same
;	convention as the pedal above, and channel state for the same
;	reason - it is latched whatever the channel drives.
;
;	The spec has a controller for this, so there is no RPN to
;	invent and no general purpose number to borrow.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		CMP	#$40

		LDA	#$00
		BCC	@legoff

		LDA	#$FF

@legoff:
		STA	flgBenLeg0, X

		RTS
	.endif

	.if	DEF_EFF_PORTA
@portsw:
;	CC 65, Portamento On/Off.  A switch, so 64 and up, like the two
;	pedals above it.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		CMP	#$40

		LDA	#$00
		BCC	@portof

		LDA	#$FF

@portof:
		STA	flgBenPort0, X

		RTS
	.endif

	.if	DEF_EFF_LOOPSUP
@loopsup:
;	CC 67 or CC 80, loop suppression.  A switch, so 64 and up, like
;	the pedals it sits among.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		CMP	#$40

		LDA	#$00
		BCC	@lsset

		LDA	#$FF

@lsset:
		STA	flgBenSupp0, X

		CMP	#$00
		BEQ	@lsdone

;	And take effect NOW, on whatever this channel is already
;	sounding.  That is the whole point of putting it on a pedal:
;	the decision is made during the note, not before it.
;
;	A sample voice index and a sandy channel are the same number,
;	which is why there is no map to walk.
	.if	DEF_DEV_DAC
		TXA
		LDX	#$00

@lsloop:
		CMP	valBenDChn0, X
		BNE	@lsnext

		JSR	sandySuppress

@lsnext:
		INX
		CPX	#VAL_BEN_NUMDVCE
		BNE	@lsloop
	.endif

@lsdone:
		RTS
	.endif

	.if	DEF_EFF_PORTA
@porttim:
;	CC 5, Portamento Time.  Scaled to the step table's four bits
;	here, so a note on is a compare and a store - the same trade the
;	envelope controllers make.
;
;	Higher is SLOWER, which is the spec's sense and also the way the
;	table runs: entry 0 crosses a semitone in one tick.
		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	valBenBuf0 + 2
		LSR
		LSR
		LSR
		STA	valBenPTim0, X

		RTS
	.endif

@allsnd:
;	CC 120, All Sound Off - stop dead, no release
		LDA	#$FF
		STA	valBenTmp3

		JMP	@silence

@allnote:
;	CC 123 and up, All Notes Off - release properly
		LDA	#$00
		STA	valBenTmp3

@silence:
		LDA	valBenBuf0
		AND	#$0F
		TAX

		JSR	_benitoChanSilence

@ignore:
		RTS

@rstctl:
		LDA	valBenBuf0
		AND	#$0F
		TAX

		JSR	_benitoResetCtrl

		RTS

	.if	DEF_EFF_EXPR
@expr:
;	CC 11.  SID sustain is a ceiling the envelope can only fall to, so
;	expression pulls a sounding note down but can never lift it back -
;	writing a higher sustain mid note does nothing on real hardware.
;	Hence the refusal below rather than a plain write.
		LDA	valBenBuf0
		JSR	_benitoChanDev
		LBCS	@exit2

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BEQ	@exsid
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@exopl
	.endif

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		LBNE	@exit2

;	A sample channel's level is a multiply that is recomputed
;	whenever anything moves it, so expression can LIFT as well
;	as pull down here - the refusal below is a property of the
;	SID's sustain register, not of expression.
;
;	_benitoChanDev leaves the voice in .X.
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenExpr0, Y

		TXA
		JMP	_benitoSetDACLvl
	.endif

	.if	DEF_DEV_OPL
@exopl:
;	An FM channel's expression is BIDIRECTIONAL on a sounding
;	note - down and back up - because total level is a direct
;	attenuator and _herbieVApply rebuilds it from the patch
;	shadow every time.  That is what a performer expects, and
;	it is what the SID below cannot give them.
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenExpr0, Y

		LDX	#$FF
@exowalk:
		JSR	_herbieNextVoice
		LBCS	@exit2

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@exowalk

		JSR	_herbieVApply

		BRA	@exowalk
	.endif

@exsid:
	.if	DEF_DEV_SID
		LDY	valBenCurCh
		LDA	valBenBuf0 + 2
		STA	valBenExpr0, Y

;	Every voice the channel is sounding, which on a MONO channel is
;	the one.  A voice with no key latches nothing - the channel value
;	just seated is what the next note on will read.
		LDX	#$FF
@exloop:
		JSR	_benitoNextVoice
		LBCS	@exit2

		LDA	valBenVKey0, X
		CMP	#$FF
		BEQ	@exloop

		JSR	_benitoVExpr

		JMP	@exloop
	.endif
	.endif

	.if	DEF_EFF_VIB
@modwhl:
;	CC 1, vibrato depth.  Scaling it here rather than in the pulse
;	loop is what keeps the per pulse cost at two multiplies.
		LDA	valBenBuf0
		JSR	_benitoChanDev
		LBCS	@exit2

		CMP	#VAL_BEN_DEV_SID
		BEQ	@moddev

		CMP	#VAL_BEN_DEV_OPL
		BEQ	@moddev

		CMP	#VAL_BEN_DEV_DAC
		LBNE	@exit2

@moddev:
;	Which of the THREE it is decides how the wheel coming back to
;	zero re-seats, at the bottom of this.
;
;	The OPL was missing here, and the arithmetic behind it was
;	not - _herbieVAdj has read valBenMDep0 and called
;	_benitoDACSwing since the modulation walk went in.  It simply
;	read a depth this routine never wrote, so FM vibrato was a
;	complete signal path with nothing at the front of it.
		STA	valBenTmp3

;	Drums do not wobble - unless they are SAMPLE drums, where a
;	wobble on a held hit is the tracker gesture the idiom was
;	built on.  A synthesised kit is a different thing: vibrato on
;	a SID or an FM drum is a mistake nobody asked for.
;
;	A PERKEY sample channel needs nothing else for this.  It has
;	a base note and a base rate from _benitoDACKeep like any
;	other note on, and _benitoDACRate scales that rate by a
;	RATIO rather than rebuilding a pitch - so the drum key's own
;	ratio of 1.0 is what the swing rides on, and equal
;	temperament makes the cents come out the same wherever in
;	the note table the key happens to sit.
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@modwob

		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		LBNE	@exit2

@modwob:

		LDA	valBenBuf0 + 2
		STA	valBenTmp0
		LDA	#$00
		STA	valBenTmp0 + 1

;	mfac = depth * VAL_BEN_MODFAC, which is 30 - so (d << 5) minus
;	(d << 1), and no multiply at all
		ASL	valBenTmp0
		ROL	valBenTmp0 + 1

		LDA	valBenTmp0
		STA	valBenTmp1
		LDA	valBenTmp0 + 1
		STA	valBenTmp1 + 1

	.repeat	4
		ASL	valBenTmp0
		ROL	valBenTmp0 + 1
	.endrepeat

		SEC
		LDA	valBenTmp0
		SBC	valBenTmp1
		STA	valBenTmp0
		LDA	valBenTmp0 + 1
		SBC	valBenTmp1 + 1
		STA	valBenTmp0 + 1

		LDA	valBenCurCh
		ASL
		TAY

		LDA	valBenTmp0
		STA	valBenMFac0, Y
		LDA	valBenTmp0 + 1
		STA	valBenMFac0 + 1, Y

;	And the same depth as a pitch offset for the sample voices:
;	depth * 260, which is (d << 8) + (d << 2) and no multiply
;	here either.  See _benitoDACSwing.
		LDA	valBenBuf0 + 2
		STA	valBenTmp1 + 1
		LDA	#$00
		STA	valBenTmp1

		LDA	valBenBuf0 + 2
		STA	valBenTmp2
		LDA	#$00
		STA	valBenTmp2 + 1

	.repeat	2
		ASL	valBenTmp2
		ROL	valBenTmp2 + 1
	.endrepeat

		CLC
		LDA	valBenTmp1
		ADC	valBenTmp2
		STA	valBenMDep0, Y
		LDA	valBenTmp1 + 1
		ADC	valBenTmp2 + 1
		STA	valBenMDep0 + 1, Y

		JSR	_benitoModCheck

;	The wheel coming back to zero stops the swing, but it would
;	otherwise leave the note wherever the last one put it
		LDA	valBenTmp0
		ORA	valBenTmp0 + 1
		LBNE	@exit2

		LDA	valBenTmp3

;DEVSCAN: OPL and DAC are named; SID is @zsid, reached by falling past
;	both.
;
;	Flagged 2026-09-09, and not the way the note proposed.  @zsid
;	KEEPS ITS LABEL and only its body is guarded, so every branch
;	that lands there is right in every combination and the all-on
;	build does not move.  Prefer that shape wherever another arm
;	branches to a label.
	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BNE	@ztstdac

;	An FM voice re-seats through the routine that builds its
;	offset from all three sources, which now finds a depth of
;	zero and gives back whatever bend and glide are standing.
;
;	Every voice the channel owns, because POLY.
		LDX	#$FF
@zopl:
		JSR	_herbieNextVoice
		BCS	@zoplx

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@zopl

		JSR	_herbieVPitch

		BRA	@zopl

@zoplx:
		RTS

@ztstdac:
	.endif

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BNE	@zsid

;	A sample voice re-seats through the one routine that knows
;	how, which now finds a depth of zero and gives back whatever
;	bend is standing on its own
		JSR	_benitoDACRate

		RTS
	.endif

@zsid:
	.if	DEF_DEV_SID
		LDA	valBenVKey0, X
		CMP	#$FF
		LBEQ	@exit2

		LDA	valBenVBfqL0, X
		STA	valBenTmp3
		LDA	valBenVBfqH0, X
		STA	valBenTmp3 + 1

		JSR	_benitoWrSIDFrq

		RTS
	.else
		JMP	@exit2
	.endif
;	Closes DEF_EFF_VIB, opened at @modwhl - the wheel's whole branch
;	including the three re-seat arms below it.
	.endif


;-----------------------------------------------------------
_benitoPrgChange:
;-----------------------------------------------------------
;	The program belongs to the MIDI channel.  Which patch table it
;	indexes is decided by what the channel drives - voice patches for
;	a SID, sample patches for a DAC channel.

		LDA	valBenBuf0
		JSR	_benitoChanDev
		BCS	@exit

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@tstdacs
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@tstopls
	.endif

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@exit

;	A PERKEY channel has nothing for a program change to select -
;	the drum map decides, key by key
		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BNE	@exit

		LDA	valBenBuf0 + 1
		AND	#$3F
		ASL
		TAX

		LDA	valBenCurCh
		ASL
		TAY

		LDA	idxBenVPc0, X
		STA	valBenPPtr0, Y
		LDA	idxBenVPc0 + 1, X
		STA	valBenPPtr0 + 1, Y

		RTS
	.else
		JMP	@exit
	.endif

	.if	DEF_DEV_DAC
@tstdacs:
		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BNE	@exit

		LDA	valBenBuf0 + 1
		AND	#$1F
		ASL
		TAX

		LDA	valBenCurCh
		ASL
		TAY

		LDA	idxBenSPc0, X
		STA	valBenPPtr0, Y
		LDA	idxBenSPc0 + 1, X
		STA	valBenPPtr0 + 1, Y
	.endif

@exit:
		RTS

	.if	DEF_DEV_OPL
@tstopls:
		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BNE	@exit

		LDA	valBenBuf0 + 1
		AND	#$1F
		ASL
		TAX

		LDA	valBenCurCh
		ASL
		TAY

		LDA	idxBenOPc0, X
		STA	valBenPPtr0, Y
		LDA	idxBenOPc0 + 1, X
		STA	valBenPPtr0 + 1, Y

		RTS
	.endif


;-----------------------------------------------------------
_benitoNoteOn:
;-----------------------------------------------------------
		LDA	valBenBuf0 + 1
		CMP	#(VAL_BEN_MAXMIDIN + 1)
		BCC	@start

		RTS

@start:
		PHA
;	The pitch is the key unless a drum map gives a note
		STA	valBenNote


		LDA	valBenBuf0
		JSR	_benitoChanDev
		LBCS	@drop0

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		LBEQ	@tstvpch
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		LBEQ	@tstopch
	.endif

;	The DAC is last, so ITS test is the one that sends a no-match
;	away.  Without the .else the fall-through lands on @drop, which
;	pops two where only one was pushed - and assembles.
	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		LBNE	@drop0

;	Audio DMA voice, index in .X.  Push it the way the channel
;	number used to be pushed - the code below pops it for the
;	register offset.
;
;	And keep a copy somewhere the routines called in between can
;	see, because they cannot see the stack.
		STX	valBenCurDV

		PHX

		LDA	#VAL_BEN_DEV_DAC
		JSR	_benitoNotePatch
		LBCS	@ddrop


;	Work out the playback rate for this note from the patch's
;	root key and native sample rate.
		JSR	_benitoCalcSmpRate

;	Legato: this channel is already sounding, so the note is a
;	continuation and only its PITCH is new.  The ring keeps
;	streaming from where it is, the play position survives and the
;	envelope carries on - none of which would be true through
;	sandyStart.
;
;	valBenDKey0 is $FF once note off has been handled, and stays
;	$FF through a release fade, so a note arriving into a fade
;	retriggers properly rather than gliding out of a dying voice.
;
;	On a PERKEY channel this does nothing audible: the key picks
;	the PATCH there and every sample plays at its own rate.  Legato
;	on a drum channel is a contradiction rather than a case to
;	handle.
	.if	DEF_EFF_LEGATO
		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	flgBenLeg0, Y
		BEQ	@dacn0
	.else
		JMP	@dacn0
	.endif

;	Tested through .Y as well, so the path that falls through to the
;	full note on leaves every register exactly as it found them.
		LDY	valBenCurDV
		LDA	valBenDKey0, Y
		CMP	#$FF
		BEQ	@dacn0

;	Portamento, seated from old - new BEFORE _benitoDACKeep below
;	overwrites the old key.  Kept in its own byte rather than a
;	scratch one, because _benitoCalcSmpRate has already left its
;	answer in valBenTmp3 and DACKeep is about to read it.
	.if	DEF_EFF_PORTA
		STA	valBenPrtK

		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	flgBenPort0, Y
		BEQ	@dacp0

		SEC
		LDA	valBenPrtK
		SBC	valBenBuf0 + 1

		LDY	valBenCurDV
		STA	valBenDPrH0, Y

		LDA	#$00
		STA	valBenDPrF0, Y
		STA	valBenDPrL0, Y

		LDA	#$FF
		STA	flgBenPrt

		BRA	@dacp1

@dacp0:
		LDY	valBenCurDV
		LDA	#$00
		STA	valBenDPrF0, Y
		STA	valBenDPrL0, Y
		STA	valBenDPrH0, Y
	.endif

;	Y is valBenCurDV on every path into here - set at the top of
;	this block, and re-set by both arms above - which is what
;	_benitoDACKeep wants.
@dacp1:
		JSR	_benitoDACKeep

		LDX	valBenCurDV
		JSR	_benitoDACRate

;	The voice and the key, neither of which the short path has
;	popped
		PLA
		PLA

		RTS

@dacn0:
;	Not a continuation, so this note starts ON its own pitch.
		LDY	valBenCurDV
	.if	DEF_EFF_PORTA
		LDA	#$00
		STA	valBenDPrF0, Y
		STA	valBenDPrL0, Y
		STA	valBenDPrH0, Y
	.endif

;	Keep what a live rate will be rebuilt from, before anything
;	below has a chance to reuse valBenTmp3.
		JSR	_benitoDACKeep

;	Build the control byte before touching the hardware, so an
;	unsupported patch leaves the channel exactly as it was.
		JSR	_benitoCalcSmpCtrl
		LBCS	@ddrop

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

;	Everything the streamer needs, out of the patch record.
;	sandy never reads a patch - it is handed a parameter block
;	- so the record's shape stays this module's business, which
;	matters because the record is what changes.
		LDY	#BEN_SPCH_REF::psmp
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPSrc
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPSrc + 1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPSrc + 2
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPSrc + 3

;	ssiz is a word, and that word is the cap this whole
;	exercise exists to lift.  Widened to the streamer's 32
;	bits here; the record catches up separately.
		LDY	#BEN_SPCH_REF::ssiz
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLen
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLen + 1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLen + 2
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLen + 3

;	Loop start and length, as offsets from the sample.  Read
;	whether or not the patch loops - sandy ignores them if it
;	does not, and a branch to save four reads would cost more
;	in label than it saves in cycles.
		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::lstrt
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLStrt
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLStrt + 1
		LDA	#$00
		STA	valSndPLStrt + 2
		STA	valSndPLStrt + 3

		LDY	#BEN_SPCH_REF::core + BEN_SPCH_CORE::llen
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLLen
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	valSndPLLen + 1
		LDA	#$00
		STA	valSndPLLen + 2
		STA	valSndPLLen + 3

;	lstrt and llen are counted in SAMPLES.  The audio DMA and
;	the ring both work in BYTES, and sixteen bit data is two
;	bytes to the sample - the same doubling _benitoCalcSmpRate
;	already applies to the rate, and for the same reason.
;
;	Nothing did this before, here or on the old direct path,
;	which added lstrt straight onto a byte address.  So a
;	SIXTEEN BIT looping patch has been looping over half its
;	intended region since long before any of this - inaudible
;	on the eight bit material everything has been tested with,
;	because there samples and bytes are the same thing.
;
;	It also removes the parity hazard rather than guarding it:
;	a whole number of samples is always a whole number of
;	frames, so a rewind can never shift the byte alignment.
		LDA	valBenSmpCtl
		AND	#VAL_BEN_ADCTL_BITS
		CMP	#VAL_BEN_ADCTL_16BIT
		BNE	@snd80

		ASL	valSndPLStrt
		ROL	valSndPLStrt + 1
		ROL	valSndPLStrt + 2
		ROL	valSndPLStrt + 3

		ASL	valSndPLLen
		ROL	valSndPLLen + 1
		ROL	valSndPLLen + 2
		ROL	valSndPLLen + 3

@snd80:
;	The pedal, if it is down when the note starts.  Taken out of
;	the control byte here rather than left to sandySuppress after
;	the fact, so the note never loops even once - a resident sample
;	short enough to be unrolled could have wrapped before anything
;	had a chance to say otherwise.
;
;	.X is the register offset here and must survive, so this goes
;	through .Y.
;	There is no LDY abs,Y, and the channel has to index the flag -
;	so .X borrows the job and the register offset goes on the
;	stack.  PLX sets the flags from what it pulled, which is why
;	the test below re-derives them from .A.
	.if	DEF_EFF_LOOPSUP
		PHX

		LDA	valBenBuf0
		AND	#$0F
		TAX

		LDA	flgBenSupp0, X

		PLX

		CMP	#$00
		BEQ	@snd81

		LDA	valBenSmpCtl
		AND	#(VAL_BEN_ADCTL_LOOP ^ $FF)

		BRA	@snd82
	.endif

@snd81:
		LDA	valBenSmpCtl

@snd82:
		STA	valSndPCtl

@finish:
;	Down to the voice number once, rather than shifting twice.
		TXA
		LSR
		LSR
		LSR
		LSR
		TAX

;	Velocity, which the level below folds in.
		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenDVel0, X

;	The envelope first, because _benitoSetDACLvl applies it - a
;	note with an attack has to arrive at zero rather than at full
;	and duck on the next tick.
	.if	DEF_EFF_DACENV
		JSR	_benitoDACEnvOn
	.endif

;	Volume, velocity, expression and pan BEFORE the channel is
;	enabled rather than after, because sandyStart is what
;	enables it now.  _benitoSetDACLvl preserves .X.
		TXA
		JSR	_benitoSetDACLvl

;	A note started with the wheel already off centre arrives
;	bent, rather than jumping there on the next event - which is
;	what the SID has always done, at the end of _benitoNoteOn's
;	own path, and there is no reason for a sample to differ.
		JSR	_benitoDACRate

;	And hand it over.  sandyStart primes the ring, points the
;	hardware at it and enables the channel last, so there is
;	no moment where a half described ring is playing.
		JSR	sandyStart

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

@ddrop:
;	Unsupported patch - drop the note, channel untouched.  The
;	voice was pushed as well as the key, so this unwinds both.
		PLA
		PLA
		RTS

	.else
		JMP	@drop0
	.endif

@drop0:
;	The channel drives nothing at all
		PLA
		RTS

	.if	DEF_DEV_OPL
@tstopch:
;	OPL voice, index in .X.
;
;	Legato first: this voice is already sounding and the channel
;	says to join rather than restart.  The note changes pitch, the
;	envelope does not, and a glide - if portamento is on - starts
;	from where the old note was.
;
;	flgBenLeg0 is off until CC 68 turns it on, so an existing file
;	takes @opnew every time for two loads and two branches.
	.if	DEF_EFF_LEGATO
		LDY	valBenCurCh
		LDA	flgBenLeg0, Y
		BEQ	@opnew
	.else
		JMP	@opnew
	.endif

;	Is this CHANNEL sounding anything?  Not "is the mapped voice
;	sounding" - under POLY the note to continue from may be on
;	any voice the channel owns, and testing only the mapped one
;	would glide just when the allocator happened to hand back the
;	same voice twice.
;
;	Under MONO the walk finds exactly one voice, so this is the
;	same test it always was.
		PHX

		LDX	#$FF
@opleg2:
		JSR	_herbieNextVoice
		BCS	@opleg3

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@opleg2

;	Found one, and .X is now the voice to continue rather than
;	the one the map names.
		PLA

		LDY	valBenCurCh

		BRA	@opleg4

@opleg3:
		PLX

		BRA	@opnew

@opleg4:

;	The glide, seated from old - new BEFORE the key moves.  It is
;	walked toward ZERO, so the pitch on this tick is still exactly
;	the note that was already sounding and the movement starts
;	from there.
;
;	Whole semitones only, in the high byte - a key difference is
;	whole semitones by definition.
	.if	DEF_EFF_PORTA
		LDA	flgBenPort0, Y
		BEQ	@opleg0

		SEC
		LDA	valHrbKey0, X
		SBC	valBenBuf0 + 1
		STA	valHrbPrH0, X

		LDA	#$00
		STA	valHrbPrF0, X
		STA	valHrbPrL0, X

		LDA	#$FF
		STA	flgBenPrt

		BRA	@opleg1

@opleg0:
;	Legato without portamento, so the note simply arrives at its
;	new pitch without retriggering.
		LDA	#$00
		STA	valHrbPrF0, X
		STA	valHrbPrL0, X
		STA	valHrbPrH0, X
	.endif

@opleg1:
;	The new key, then the pitch rebuilt through the same routine
;	the bend and the walk use - so the glide, the wheel and the
;	bend compose without any of them knowing about the others.
;
;	No key off anywhere in here.  That is what legato IS.
		LDA	valBenBuf0 + 1
		STA	valHrbKey0, X
		STA	valHrbNte0, X

		JSR	_herbieVPitch

		PLA
		RTS

@opnew:
;	A new note.  Pushed the way the DAC's is, so a refused patch
;	lands on @drop and unwinds both it and the note - following
;	the convention rather than inventing a third depth for that
;	label to know about.
		PHX

		LDA	#VAL_BEN_DEV_OPL
		JSR	_benitoNotePatch
		LBCS	@odrop

;	Percussion?  On a PERKEY channel the key chose the patch and
;	the patch carries its role.  Role 0 is melodic and falls
;	through; 1 to 5 take none of what follows - no allocation,
;	because the role IS the allocation, and no voice, because the
;	hardware is fixed.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::role)
		LDA	(ptrBenitoA32 + 2), Y
		BEQ	@opmel

		CMP	#$06
		BCS	@odrop

		JSR	herbieDrumOn

		PLA
		PLA
		RTS

@opmel:
		PLX

;	Which of the channel's voices this note takes.  MONO hands
;	back the mapped one untouched; POLY walks the channel's own
;	from wherever it left off and takes the first idle one,
;	stealing the oldest if every one is busy.
		JSR	_herbieAllocVoice
		BCS	@drop0

		JSR	herbieVoiceOn

		PLA
		RTS

@odrop:
;	As @ddrop, for the OPL - the voice and the note both unwind
		PLA
		PLA
		RTS
	.endif

	.if	DEF_DEV_SID
@tstvpch:
;	Legato: the first voice of this channel that is still sounding
;	takes the new pitch, and its gate is never touched - so the
;	envelope, the wave table and the pulse sweep all carry on from
;	where they stand.
;
;	Tested BEFORE the allocator runs.  On a POLY channel it would
;	otherwise hand out a second voice for a note that is meant to
;	stay on the first.
;
;	Scanned with .Y, and this is not a style choice: _benitoAllocVoice
;	below takes the voice the MAP gave this channel in .X, and says so
;	in its first line.  A scan that used .X as its index left the
;	allocator looking at voice 12, which is bound to no channel, so it
;	returned carry set and every note on a legato channel was dropped.
;	Silence, and nothing to do with legato.
	.if	DEF_EFF_LEGATO
		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	flgBenLeg0, Y
		BEQ	@vpch0
	.else
		JMP	@vpch0
	.endif

		LDY	#$00

@legs0:
		LDA	valBenVKey0, Y
		CMP	#$FF
		BEQ	@legs1

;	The channel comes back out of the buffer each time round rather
;	than living in .A, so nothing has to survive the compare above.
		LDA	valBenBuf0
		AND	#$0F
		CMP	valBenVChn0, Y
		BEQ	@legs2

@legs1:
		INY
		CPY	#VAL_BEN_NUMSVCE
		BNE	@legs0

		BRA	@vpch0

@legs2:
;	Now .X may go - this path never reaches the allocator.
		TYA
		TAX

		PLA
		STA	valBenPrtK

;	Portamento.  The voice does not arrive at the new key, it takes
;	a glide offset of old - new and walks that to zero - so the
;	pitch on THIS tick is still exactly the note that was already
;	sounding, and the movement starts from there.
;
;	Whole semitones only, in the high byte, because a key
;	difference is whole semitones by definition.
	.if	DEF_EFF_PORTA
		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	flgBenPort0, Y
		BEQ	@legs3

		SEC
		LDA	valBenVKey0, X
		SBC	valBenPrtK
		STA	valBenVPrH0, X

		LDA	#$00
		STA	valBenVPrF0, X
		STA	valBenVPrL0, X

		LDA	#$FF
		STA	flgBenPrt

		BRA	@legs4

@legs3:
		LDA	#$00
		STA	valBenVPrF0, X
		STA	valBenVPrL0, X
		STA	valBenVPrH0, X
	.endif

@legs4:
;	The new key, then the frequency rebuilt from it through the
;	same routine the bend uses - so the glide, the wheel and the
;	bend all compose without any of them knowing about the others.
		LDA	valBenPrtK
		STA	valBenVKey0, X
		STA	valBenVNte0, X

		JSR	_benitoCalcBFrq

		LDA	valBenVBfqL0, X
		STA	valBenTmp3
		LDA	valBenVBfqH0, X
		STA	valBenTmp3 + 1

		JSR	_benitoWrSIDFrq

		RTS

@vpch0:
;	SID voice.  On a MONO channel the map decides it; on a POLY
;	channel the allocator picks one of the channel's own.
		JSR	_benitoAllocVoice
		LBCS	@drop0

;	Park it before the ghost clear below takes .X for a counter.
		STX	valBenCurVc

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

		LDA	valBenCurVc
		JSR	_benitoGetSIDBase
		BCC	@initNote

@exit:
		RTS

@initNote:
		LDX	valBenCurVc

		LDA	recBenSIDG + BEN_SIDC_GHOST::key
		STA	valBenVKey0, X

;	A note that is not a continuation starts ON its own pitch.
;	That is portamento's trigger rule, and it is legato's rule
;	read twice - glide when the note continues, jump when it does
;	not.
	.if	DEF_EFF_PORTA
		LDA	#$00
		STA	valBenVPrF0, X
		STA	valBenVPrL0, X
		STA	valBenVPrH0, X
	.endif

		LDA	valBenPP128
		STA	valBenVCrpL0, X
		LDA	valBenPP128 + 1
		STA	valBenVCrpH0, X

		LDA	#VAL_BEN_DEV_SID
		JSR	_benitoNotePatch
;	The note the patch's lookup left, the drum map's or the key
		LDA	valBenNote
		STA	valBenVNte0, X
		BCS	@defpatch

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

;	No patch at all still wants a width seated, or a default patch
;	asking for PULSE would play whatever the last note left behind.
;	There is no hrp to consult here, so it is always a square.
		LDX	valBenCurVc

		LDA	#$00
	.if	DEF_EFF_PLSTBL
		STA	valBenVPli0, X
		STA	valBenVPlc0, X
		STA	valBenVPsw0, X
		STA	valBenVPfl0, X
	.endif
		STA	valBenVPwL0, X
		LDA	#$08
		STA	valBenVPwH0, X
	.if	DEF_EFF_PLSTBL
		LDA	#$0F
		STA	valBenVPbn0, X
	.endif

		JMP	@nopulse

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

	.if	DEF_EFF_WAVTBL
		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@readwav
	.endif

@skipwav:
		LDA	#VAL_BEN_DEFWAVFM + 1
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		JMP	@tstpulse

	.if	DEF_EFF_WAVTBL
@readwav:
		LDX	valBenCurVc

		LDA	#$00
		STA	valBenVWti0, X
		STA	valBenVWtc0, X

		JSR	_benitoProcPWav
	.endif

@tstpulse:
;	A new note starts the pulse table at the beginning, with nothing
;	sweeping and the whole register to sweep in - so a table whose
;	first entry is a SWEEP rather than a SET starts somewhere
;	sensible, and one note's BOUNDS cannot leak into the next.
		LDX	valBenCurVc

	.if	DEF_EFF_PLSTBL
		LDA	#$00
		STA	valBenVPli0, X
		STA	valBenVPlc0, X
		STA	valBenVPsw0, X
		STA	valBenVPfl0, X
		LDA	#$0F
		STA	valBenVPbn0, X
	.endif

;	The width itself is the patch's call - hrp's low nibble.  It
;	cannot be a table entry: the width is seated before the table
;	runs, so an entry asking to keep it would arrive too late.
		LDY	#BEN_VPCH_REF::core + BEN_VPCH_CORE::hrp
		LDA	(ptrBenitoA32 + 2), Y
		AND	#$0F

		CMP	#$01
		BEQ	@pwdone

		CMP	#$02
		BEQ	@pwrand

;	0, and every reserved value, is a square
		LDA	#$00
		STA	valBenVPwL0, X
		LDA	#$08
		STA	valBenVPwH0, X

		JMP	@pwdone

@pwrand:
;	The FULL register, deliberately, and it does not honour BOUNDS -
;	those come from a table entry that has not run yet, and coupling
;	the two would mean moving the band into the patch as well.  A
;	following SET or SWEEP collects it back within a tick or two.
		JSR	_benitoPRand
		STA	valBenVPwL0, X

		JSR	_benitoPRand
		AND	#$0F
		STA	valBenVPwH0, X

@pwdone:
	.if	DEF_EFF_PLSTBL
		LDY	#BEN_VPCH_REF::psiz
		LDA	(ptrBenitoA32 + 2), Y
		BEQ	@nopulse

;	Run it once now so the table's first entry lands AT note on,
;	exactly as the wave table does
		JSR	_benitoProcPPls

		JMP	@updatesid
	.endif

@nopulse:
		JSR	_benitoPWWrite

@updatesid:
;	Shadow the waveform byte - SID registers are write only, so note
;	off cannot read the control register back to clear GATE.
		LDX	valBenCurVc

		LDA	recBenSIDG + BEN_SIDC_GHOST::wav
		STA	valBenVGat0, X

;	Seat the base frequency through whatever bend the channel is
;	already holding, so a note started with the wheel off centre
;	arrives bent instead of jumping there on the next event.
		JSR	_benitoCalcBFrq

		LDA	valBenVBfqL0, X
		STA	recBenSIDG + BEN_SIDC_GHOST::freq
		LDA	valBenVBfqH0, X
		STA	recBenSIDG + BEN_SIDC_GHOST::freq + 1

;	CC 72, 73 and 75 replace the patch's envelope times outright.
;	$FF means the channel was never told, so the patch stands and an
;	untouched bank sounds exactly as it did.
;
;	This sits before the sustain is seated and packed, which is what
;	lets a new release reach both $D406 and valBenVCsr0.
		LDY	valBenCurCh

		LDA	valBenAtk0, Y
		CMP	#$FF
		BEQ	@noatk0

		STA	recBenSIDG + BEN_SIDC_GHOST::atk

@noatk0:
		LDA	valBenDcy0, Y
		CMP	#$FF
		BEQ	@nodcy0

		STA	recBenSIDG + BEN_SIDC_GHOST::dcy

@nodcy0:
		LDA	valBenRel0, Y
		CMP	#$FF
		BEQ	@norel0

		STA	recBenSIDG + BEN_SIDC_GHOST::rel

@norel0:

;	Velocity seats the sustain.  SID sustain is a ceiling the note can
;	never rise above once it is gated, so velocity scales the patch's
;	own value DOWN rather than replacing it - that way the patch still
;	says what the instrument sounds like and a full velocity note is
;	exactly the patch as designed.
		LDA	valBenBuf0 + 2
		STA	valBenTmp3
		LDA	recBenSIDG + BEN_SIDC_GHOST::sus
		JSR	_benitoScaleSus

		STA	valBenVSus0, X

;	Expression is channel state and persists across notes, so a note
;	arriving while the fader is down starts down.  It scales the value
;	velocity just seated, never the patch, so the two do not compound
;	on a second message.
	.if	DEF_EFF_EXPR
		PHA
		LDY	valBenCurCh
		LDA	valBenExpr0, Y
		STA	valBenTmp3
		PLA
		JSR	_benitoScaleSus

		STA	recBenSIDG + BEN_SIDC_GHOST::sus
	.else
;	Expression at rest is 127, and scaling by 127/127 gives back
;	what was handed in - so with no expression the sustain velocity
;	just seated is the answer already.
		STA	recBenSIDG + BEN_SIDC_GHOST::sus
	.endif

;	Pack sustain and release while the record is still addressable -
;	expression has to rewrite this byte later without the ghost, and
;	cannot read the SID back to find the release nibble.
		ASL
		ASL
		ASL
		ASL
		STA	valBenTmp2
		LDA	recBenSIDG + BEN_SIDC_GHOST::rel
		AND	#$0F
		ORA	valBenTmp2

		STA	valBenVCsr0, X

;	A new note owns the voice, whatever the pedal was holding
		LDA	#$00
		STA	valBenVHld0, X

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

;	The pulse width at $D402/$D403 is NOT written here - _benitoPWWrite
;	has already done it from the per voice shadow, which is the only
;	thing that knows where a sweep has got to.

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
	.endif


;-----------------------------------------------------------
_benitoNoteOff:
;-----------------------------------------------------------
		LDA	valBenBuf0
		JSR	_benitoChanDev
		LBCS	@exit

		BRA	@dev0

	.if	DEF_DEV_OPL
@opl:
;	A drum first.  Its key is one of five rather than one of
;	nine, and scanning them is both cheaper than looking the
;	patch up again and correct if the drum map has been changed
;	underneath a sounding note.
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_PKEY
		BEQ	@oplvce

		LDX	#$01
@opldrm:
		LDA	valHrbDKey0, X
		CMP	valBenBuf0 + 1
		BEQ	@opldof

		INX
		CPX	#$06
		BNE	@opldrm

		LBRA	@exit

@opldof:
		TXA
		JMP	herbieDrumOff

@oplvce:
;	Match on the KEY, not merely the channel.  The SID side has
;	always done this and the OPL prior art does too; the DAC is
;	the odd one out, which is the open question in PLAN.md rather
;	than something to settle here.
;
;	And SEARCH for it.  Under POLY the note may be on any voice
;	the channel owns, and testing only the mapped one does not
;	drop the note - it STRANDS it, sounding for ever with no note
;	off that can ever find it again.
		LDX	#$FF
@oplfind:
		JSR	_herbieNextVoice
		LBCS	@exit

		LDA	valHrbKey0, X
		CMP	valBenBuf0 + 1
		BNE	@oplfind

;	The sustain pedal holds the note past its note off.  The key
;	is cleared EITHER WAY, which reads wrong and is not: the note
;	is logically over and a new one may take the voice, and the
;	hold flag is what remembers something is still sounding.
;
;	Word for word the SID's rule, including the consequence - a
;	held voice stops following the wheel, because the modulation
;	walk tests the key.
	.if	DEF_EFF_PEDAL
		LDY	valBenCurCh
		LDA	valBenPedal0, Y
		BEQ	@oplrel

		LDA	#$FF
		STA	valHrbKey0, X
		STA	valHrbHld0, X

		LBRA	@exit
	.endif

@oplrel:
		JMP	herbieVoiceOff
	.endif

@dev0:

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		LBEQ	@voice
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		LBEQ	@opl
	.endif

;	Last again, so the .else is what stops a no-match falling into
;	@voice and releasing a SID voice for a sample channel
	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		LBNE	@exit

;	Audio DMA voice.  A release turns this into a fade rather than
;	a stop: the voice keeps sounding, keeps streaming and keeps
;	following the bend, and _benitoDACEnvStep is what finally
;	calls sandyStop when the gain reaches zero.
;
;	Stopping is sandy's job either way, because the ring has to be
;	left silent and the alarm disarmed as well as the channel
;	disabled.  .X is already the channel.
;
;	On a LEGATO channel a note off only counts if it is for the key
;	the voice is actually sounding.  Legato playing means OVERLAP,
;	so without this the phrase dies on the first release: the voice
;	has moved on to a later key and this off belongs to one it left
;	behind.
;
;	Non legato channels keep the old behaviour, where any note off
;	stops the voice.  The same argument applies to them - and the
;	SID side has always matched on the key - but changing it is a
;	change to how every existing file behaves, and that is not what
;	this is.
	.if	DEF_EFF_LEGATO
		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@dleg0

		LDA	flgBenLeg0, Y
		BEQ	@dleg0

		LDA	valBenBuf0 + 1
		CMP	valBenDKey0, X
		BEQ	@dleg0

		RTS
	.endif

@dleg0:
	.if	DEF_EFF_DACENV
		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@dstop

		LDA	valBenRel0, Y
		CMP	#$FF
		BEQ	@dstop
		CMP	#$00
		BEQ	@dstop

		LDA	#VAL_BEN_ENVP_REL
		STA	valBenDEPh0, X

		LDA	#$FF
		STA	flgBenEnv

;	The key goes now - the note is over as far as MIDI is
;	concerned, and a second note off must not restart the fade.
;	valBenDBas0 stays until the fade finishes, because the voice
;	is still sounding and still has a pitch to follow.
		STA	valBenDKey0, X

		RTS
	.endif

@dstop:
;	Nothing sounding, so a bend arriving before the next note on
;	has nothing to rebuild and must not write a rate to a voice
;	that has been stopped.
;
;	With no envelope built in this is the ONLY path: a note off
;	stops the channel where it would otherwise have started a
;	release.  Audible, and intended.
		JSR	sandyStop

	.if	DEF_EFF_DACENV
		LDA	#$00
		STA	valBenDEPh0, X
	.endif

		LDA	#$FF
		STA	valBenDKey0, X
		STA	valBenDBas0, X

	.if	DEF_EFF_DACENV
		JMP	_benitoEnvCheck
	.else
		RTS
	.endif

	.else
		JMP	@exit
	.endif

	.if	DEF_DEV_SID
@voice:
;	Find the voice sounding this key.  A MONO channel owns one, so
;	this is the old "is it the sounding key" test; a POLY channel
;	owns several and any of them may have taken the note on.  A note
;	off for a key nothing is playing is dropped either way.
		LDX	#$FF
@find:
		JSR	_benitoNextVoice
		BCS	@exit

		LDA	valBenVKey0, X
		CMP	valBenBuf0 + 1
		BNE	@find

		LDA	#$FF
		STA	valBenVKey0, X

;	The sustain pedal holds the note past its note off.  The key is
;	cleared either way, because the note is logically over and a new
;	one may take the voice - the hold flag is what remembers that
;	something is still sounding.
	.if	DEF_EFF_PEDAL
		LDY	valBenCurCh
		LDA	valBenPedal0, Y
		BEQ	@release

		LDA	#$FF
		STA	valBenVHld0, X

		RTS
	.endif

@release:
;	Clear GATE only, so the voice runs its release phase.  The
;	waveform comes from the shadow - SID regs are write only.
		LDA	valBenVGat0, X
		AND	#(255 - VAL_BEN_SIDCTL_GATE)
		STA	valBenVGat0, X
		STA	valBenTmp3

		JSR	_benitoWrSIDCtl
	.endif

@exit:
		RTS


;-----------------------------------------------------------
_benitoPedalUp:
;-----------------------------------------------------------
	.if	DEF_EFF_PEDAL
;	Lift the sustain pedal on channel X and release whatever it was
;	holding.  Called from CC 64 and from Reset All Controllers.

		LDA	#$00
		STA	valBenPedal0, X

;	.X is the channel on the way in and has to survive - Reset All
;	Controllers calls this and then carries on using it
		PHX

		TXA
		JSR	_benitoChanDev
		BCS	@exit

;DEVSCAN: OPL and SID are named and the no match LEAVES.  The DAC is
;	absent on purpose rather than by elimination - the pedal does
;	nothing at all on a sample channel, because no DAC note off
;	consults valBenPedal0, so there is never anything held for this
;	to release.
;
;	Flagged 2026-09-09.  The note above had the shape right and the
;	risk understated: the SID arm falls through from its own test,
;	so with DEF_DEV_SID off the fall past the OPL test lands INSIDE
;	@opl0 and a sample channel walks the OPL's held voices.  The
;	.else is what stops it.
	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@opl0
	.endif

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@exit

		LDX	#$FF
@loop0:
		JSR	_benitoNextVoice
		BCS	@exit

		LDA	valBenVHld0, X
		BEQ	@loop0

		LDA	#$00
		STA	valBenVHld0, X

;	The note off was consumed when the pedal caught it, so this is
;	where its release finally runs
		LDA	valBenVGat0, X
		AND	#(255 - VAL_BEN_SIDCTL_GATE)
		STA	valBenVGat0, X
		STA	valBenTmp3

		JSR	_benitoWrSIDCtl

		JMP	@loop0
	.else
		JMP	@exit
	.endif

	.if	DEF_DEV_OPL
@opl0:
;	Every OPL voice the channel is holding.  Each note off was
;	consumed when the pedal caught it, so this is where their
;	releases finally run - and herbieVoiceOff is that release,
;	since dropping KEY-ON is all the chip needs to enter its
;	release phase.
;
;	Falls through to @exit rather than jumping out - .X was
;	pushed on the way in and Reset All Controllers is still
;	using it.
		LDX	#$FF
@oplped:
		JSR	_herbieNextVoice
		BCS	@exit

		LDA	valHrbHld0, X
		BEQ	@oplped

		JSR	herbieVoiceOff

		BRA	@oplped
	.endif

@exit:
		PLX
	.endif

		RTS


;-----------------------------------------------------------
_benitoChanSilence:
;-----------------------------------------------------------
;	Silence channel X.
;
;	valBenTmp3 zero releases the note, so the envelope runs its
;	release phase - that is CC 123, All Notes Off.  Non-zero stops
;	the oscillator and the envelope dead through the TEST bit,
;	which is CC 120, All Sound Off.
;
;	Unlike a note off this does not match against the sounding
;	key.  Not having to know what is sounding is the whole point.

		TXA
		JSR	_benitoChanDev
		LBCS	@exit

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BEQ	@voice
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BNE	@tstdac

		JMP	_herbieSilenceChan

@tstdac:
	.endif

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		LBNE	@exit

;	Audio DMA voice.  These no longer come to the same thing:
;	there IS a release now, so All Notes Off runs it and All
;	Sound Off does not.
;
;	Both go through sandy either way.  Writing $D720 directly left
;	the ring loaded and the alarm armed, which is exactly what
;	note off stopped doing when sandyStop arrived - this was
;	simply missed at the time.
	.if	DEF_EFF_DACENV
		LDA	valBenTmp3
		BNE	@dstop

		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@dstop

		LDA	valBenRel0, Y
		CMP	#$FF
		BEQ	@dstop
		CMP	#$00
		BEQ	@dstop

		LDA	#VAL_BEN_ENVP_REL
		STA	valBenDEPh0, X

		LDA	#$FF
		STA	flgBenEnv
		STA	valBenDKey0, X

		RTS
	.endif

@dstop:
		JSR	sandyStop

	.if	DEF_EFF_DACENV
		LDA	#$00
		STA	valBenDEPh0, X
	.endif

		LDA	#$FF
		STA	valBenDKey0, X
		STA	valBenDBas0, X

	.if	DEF_EFF_DACENV
		JMP	_benitoEnvCheck
	.else
		RTS
	.endif

	.else
		JMP	@exit
	.endif

	.if	DEF_DEV_SID
@voice:
;	The mode has to outlive the loop, and valBenTmp3 cannot hold it -
;	_benitoWrSIDCtl takes its byte from there.
		LDA	valBenTmp3
		STA	valBenTmp2

;	The vibrato has nothing left to swing around.  That is channel
;	state rather than voice state, so it happens once whether the
;	channel has one voice or twelve.
	.if	DEF_EFF_VIB
		LDA	valBenCurCh
		ASL
		TAY

		LDA	#$00
		STA	valBenMFac0, Y
		STA	valBenMFac0 + 1, Y
		STA	valBenMDep0, Y
		STA	valBenMDep0 + 1, Y

		JSR	_benitoModCheck
	.endif

		LDX	#$FF
@loop0:
		JSR	_benitoNextVoice
		BCS	@exit

		LDA	valBenVKey0, X
		CMP	#$FF
		BNE	@sound

;	No key, so either the voice is idle or the pedal is holding the
;	tail of one.  All Sound Off takes that too; All Notes Off leaves
;	it, because the pedal is still down and the note is still meant
;	to be sounding.
		LDA	valBenVHld0, X
		BEQ	@loop0

		LDA	valBenTmp2
		BEQ	@loop0

@sound:
		LDA	#$FF
		STA	valBenVKey0, X

;	The pedal has nothing left to hold
		LDA	#$00
		STA	valBenVHld0, X

		LDA	valBenTmp2
		BNE	@kill

;	Clear GATE only.  The waveform comes from the shadow, since
;	SID registers cannot be read back.
		LDA	valBenVGat0, X
		AND	#(255 - VAL_BEN_SIDCTL_GATE)

		JMP	@write

@kill:
;	TEST holds the oscillator and the envelope where they stand.
;	A later note on writes a fresh control byte and lifts it.
		LDA	#VAL_BEN_SIDCTL_TEST

@write:
		STA	valBenVGat0, X
		STA	valBenTmp3

		JSR	_benitoWrSIDCtl

		JMP	@loop0
	.endif

@exit:
		RTS


;-----------------------------------------------------------
_benitoResetCtrl:
;-----------------------------------------------------------
;	CC 121, Reset All Controllers, on channel X.  Notes carry on
;	sounding - this resets the controllers, not the voices.
;
;	Channel volume and pan are deliberately left alone; the MIDI
;	spec excludes them, and on the DAC channels they are the only
;	thing holding the mix together.
;
;	Expression going back to 127 does NOT lift a note that is
;	already sounding.  That is the ratchet doing its job rather
;	than an oversight - the SID envelope cannot climb to a higher
;	sustain once it has settled.

		LDA	#$7F
	.if	DEF_EFF_EXPR
		STA	valBenExpr0, X
	.endif
	.if	DEF_EFF_BEND
		STA	valBenRPNM0, X
		STA	valBenRPNL0, X
	.endif

;	The envelope controllers go back to "never told", which puts the
;	patch's own attack, decay and release back.  Channel volume is
;	not reset - the spec excludes it, and on a SID it is chip state
;	that another channel may be relying on.
		LDA	#$FF
		STA	valBenAtk0, X
		STA	valBenDcy0, X
		STA	valBenRel0, X

;	And the OPL's pair, for the same reason and by the same
;	sentinel.  Not pushed to the chip: a sounding note keeps the
;	timbre it was played with, exactly as expression going back to
;	127 does not lift a note that has already settled.  The next
;	note gets the patch.
		STA	valBenOFbk0, X
		STA	valBenOBri0, X

;	Legato off, and portamento with it.  They are pedals in all but
;	name and the spec resets the pedals - which is also what makes a
;	sequencer that left one down something a tester can recover
;	from.  The glide TIME goes back to zero as well, so a channel
;	that is switched on again later starts from a jump rather than
;	from whatever was standing.
		LDA	#$00
	.if	DEF_EFF_LEGATO
		STA	flgBenLeg0, X
	.endif
	.if	DEF_EFF_PORTA
		STA	flgBenPort0, X
		STA	valBenPTim0, X
	.endif
	.if	DEF_EFF_LOOPSUP
		STA	flgBenSupp0, X
	.endif

	.if	DEF_EFF_PEDAL
		JSR	_benitoPedalUp
	.endif

		TXA
		ASL
		TAY

	.if	DEF_EFF_BEND
		LDA	#<8192
		STA	valBenPBRw0, Y
		LDA	#>8192
		STA	valBenPBRw0 + 1, Y
	.endif

;	Mod wheel to zero before the re-seat, so the note ends up on its
;	unbent pitch rather than wherever the last swing left it
	.if	DEF_EFF_VIB
		LDA	#$00
		STA	valBenMFac0, Y
		STA	valBenMFac0 + 1, Y
		STA	valBenMDep0, Y
		STA	valBenMDep0 + 1, Y

		JSR	_benitoModCheck
	.endif

	.if	DEF_EFF_BEND
		JSR	_benitoPBUpdate
	.endif

		RTS


;-----------------------------------------------------------
benitoSetLFORate:
;-----------------------------------------------------------
	.if	DEF_EFF_VIB
;	Rebuild the vibrato phase increment from the current tempo.
;
;		inc = us_per_pulse * 5.5 * 65536 / 1000000
;
;	NOTHING CALLS THIS.  It existed because Rene stepped the LFO
;	once per MIDI tick, so the increment had to chase whatever
;	rate the tempo and the PPQN happened to give.  That approach
;	rescales one consumer of the clock; it does not scale to the
;	envelope beside it or the portamento after that, and the
;	envelope proved it by running 30% slow.
;
;	The clock itself is fixed at VAL_SYN_MODHZ now, in both
;	programs, and both set the increment with benitoSetLFOStep.
;	Kept because a build that wants modulation ON the tick would
;	need exactly this, and it is the only record of how that
;	arithmetic went.

		__BEN_MATH_MEM32_IMM32	valRenMSPP, VAL_BEN_MODSCL

;	The factor is 16.16, so the increment is bytes 2 and 3
		LDA	$D77A
		STA	valBenLFOI0
		LDA	$D77B
		STA	valBenLFOI0 + 1

;	A tempo fast enough to round the increment to nothing would
;	stop the vibrato dead rather than slow it, so floor it at one
		ORA	valBenLFOI0
		BNE	@exit

		LDA	#$01
		STA	valBenLFOI0

@exit:
	.endif
		RTS


;-----------------------------------------------------------
_benitoStepLFO:
;-----------------------------------------------------------
	.if	DEF_EFF_VIB
;	Advance the shared vibrato LFO one pulse and fold the phase
;	into a magnitude and a sign.
;
;	The quarter sine the pan already uses serves as the whole
;	cycle: bit 8 of the phase index picks the half, and so the
;	sign, while bit 7 picks the quarter within that half - and the
;	second quarter of each half is the first one read backwards.

		CLC
		LDA	valBenLFOP0
		ADC	valBenLFOI0
		STA	valBenLFOP0
		LDA	valBenLFOP0 + 1
		ADC	valBenLFOI0 + 1
		STA	valBenLFOP0 + 1

;	Index the 512 step cycle with the top 9 bits of the phase,
;	which leaves bit 8 of it in carry
		LDA	valBenLFOP0
		ASL
		LDA	valBenLFOP0 + 1
		ROL

		TAX

		LDY	#$00
		BCC	@sign0

		LDY	#$FF

@sign0:
		STY	valBenLFOS0

		AND	#$80
		BEQ	@up0

;	Falling quarter - mirror within the low 7 bits
		TXA
		EOR	#$7F
		AND	#$7F
		TAX

		BRA	@look0

@up0:
		TXA
		AND	#$7F
		TAX

@look0:
		LDA	valBenSinT0, X
		STA	valBenLFOV0
	.endif

		RTS


;-----------------------------------------------------------
_benitoChanDev:
;-----------------------------------------------------------
;	MIDI channel in .A, or a whole status byte - only the low
;	nibble is read.
;
;	Returns the device class in .A and the voice index within that
;	device in .X, carry clear.  Carry set if the channel drives
;	nothing at all, in which case .X means nothing.
;
;	The channel is left in valBenCurCh either way.
;
;	This is the ONLY place that knows how channels reach hardware.

		AND	#$0F
		STA	valBenCurCh
		TAX

		LDA	valBenChDev0, X
		BEQ	@none

		PHA
		LDA	valBenChVce0, X
		TAX
		PLA

;	The voice index reaches array indexing everywhere downstream, so a
;	map pointing off the end has to fail HERE.  The synth does not
;	validate maps, but "let the user make bad decisions" stops short of
;	writing outside the arrays.
	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@tstdac

		CPX	#VAL_BEN_NUMSVCE
		BCS	@none

		CLC
		RTS
	.endif

@tstdac:
	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BNE	@tstopl

		CPX	#VAL_BEN_NUMDVCE
		BCS	@none

		CLC
		RTS
	.endif

@tstopl:
	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BNE	@none

;	Nine melodic channels.  Rhythm mode takes 6, 7 and 8 for its
;	five percussion voices, but that is the BIND's business - a
;	map naming voice 7 is still naming a voice that exists.
		CPX	#VAL_BEN_NUMOVCE
		BCS	@none

		CLC
		RTS
	.endif

@none:
		SEC
		RTS


;-----------------------------------------------------------
benitoResetChanMap:
;-----------------------------------------------------------
;	Put the channel map back to the hardcoded arrangement and empty
;	the drum map.
;
;	Loading a bank has to start from a known map, or a file with no
;	M65D chunk would silently inherit the last one that had.

		LDX	#$00
@loop0:
		CPX	#VAL_BEN_NUMSVCE
		BCS	@dac0

		LDA	#VAL_BEN_DEV_SID
		STA	valBenChDev0, X

		TXA
		STA	valBenChVce0, X

		JMP	@next0

@dac0:
		LDA	#VAL_BEN_DEV_DAC
		STA	valBenChDev0, X

		TXA
		SEC
		SBC	#VAL_BEN_NUMSVCE
		STA	valBenChVce0, X

@next0:
		LDA	#$00
		STA	valBenChFlg0, X

		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@loop0

		LDA	#$00
		STA	valBenDrmIx
		LDA	#$FF
		LDY	#$00
@loop1:
		JSR	benitoDrumSet
		INY
		BNE	@loop1

		JSR	_benitoBindVoices

		RTS


;-----------------------------------------------------------
benitoSetChanMap:
;-----------------------------------------------------------
;	Unpack the 32 bytes in valBenDMBuf0 - device, then voicing and
;	flags, for each of the sixteen channels - into the runtime
;	arrays, and rebuild the reverse binding.
;
;	The chunk's device byte is a class in the high nibble and an
;	instance in the low.  The runtime wants a class and a FLAT voice
;	index, because valBenSBA0 already runs flat across all four
;	chips, so a SID's chip and voice fold together here.

		LDX	#$00
		LDY	#$00
@loop0:
		LDA	valBenDMBuf0, Y
		STA	valBenTmp0
		INY
		LDA	valBenDMBuf0, Y
		STA	valBenTmp1
		INY

		LDA	valBenTmp0
		LSR
		LSR
		LSR
		LSR
		STA	valBenChDev0, X

		LDA	valBenTmp1
		AND	#(VAL_BEN_CHFLG_POLY | VAL_BEN_CHFLG_PKEY | VAL_BEN_CHFLG_WIDE)
		STA	valBenChFlg0, X

		LDA	valBenTmp1
		AND	#$0F
		STA	valBenTmp2

		LDA	valBenChDev0, X
		CMP	#VAL_BEN_DEV_SID
		BNE	@flat0

;	chip * 3 + voice
		LDA	valBenTmp0
		AND	#$0F
		STA	valBenTmp3

		ASL
		CLC
		ADC	valBenTmp3
		CLC
		ADC	valBenTmp2
		STA	valBenChVce0, X

		JMP	@next0

@flat0:
		LDA	valBenTmp2
		STA	valBenChVce0, X

@next0:
		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@loop0

		JSR	_benitoBindVoices

		RTS


;-----------------------------------------------------------
benitoDrumSet:
;-----------------------------------------------------------
;	.A into byte .Y of the drum maps valBenDrmIx names: 0 every
;	device's, else the VAL_BEN_DEV_* one's.  Bytes 0-127 are the
;	patches, 128-255 the notes.  .A, .Y and .Z survive; .X does not.

		LDX	valBenDrmIx
	.if	DEF_DEV_SID
		BEQ	@sid0
		CPX	#VAL_BEN_DEV_SID
		BNE	@sid1
@sid0:
		STA	valBenDrmS0, Y
@sid1:
		CPX	#$00
	.endif
	.if	DEF_DEV_DAC
		BEQ	@dac0
		CPX	#VAL_BEN_DEV_DAC
		BNE	@dac1
@dac0:
		STA	valBenDrmD0, Y
@dac1:
		CPX	#$00
	.endif
	.if	DEF_DEV_OPL
		BEQ	@opl0
		CPX	#VAL_BEN_DEV_OPL
		BNE	@opl1
@opl0:
		STA	valBenDrmO0, Y
@opl1:
	.endif
		RTS


;-----------------------------------------------------------
_benitoDrumGet:
;-----------------------------------------------------------
;	Key .Y's patch in the drum map of the device in valBenTmp2,
;	into .A, $FF for none.  Its note into valBenPKNt, and into
;	valBenNote unless $FF.  .X survives.

		LDA	valBenTmp2
	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@sid0
		LDA	valBenDrmS0 + 128, Y
		JSR	@note
		LDA	valBenDrmS0, Y
		RTS
@sid0:
	.endif
	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BNE	@dac0
		LDA	valBenDrmD0 + 128, Y
		JSR	@note
		LDA	valBenDrmD0, Y
		RTS
@dac0:
	.endif
	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BNE	@opl0
		LDA	valBenDrmO0 + 128, Y
		JSR	@note
		LDA	valBenDrmO0, Y
		RTS
@opl0:
	.endif
		LDA	#$FF
		RTS

@note:
		STA	valBenPKNt
		CMP	#$FF
		BEQ	@key
		STA	valBenNote
@key:
		RTS


;-----------------------------------------------------------
_benitoNotePatch:
;-----------------------------------------------------------
;	Work out which patch the note on in hand should use, into
;	ptrBenitoA32 + 2.  .A is the device class on the way in.  Carry
;	set means the note has no patch at all and should be dropped.
;
;	On a SINGLE channel that is just the channel's program.  On a
;	PERKEY channel the note picks it out of the device's drum map
;	instead, $FF there meaning the key is empty, and the map's note
;	for the key, if it has one, becomes valBenNote.

		STA	valBenTmp2

		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BNE	@perkey

		TYA
		ASL
		TAY

		LDA	valBenPPtr0, Y
		STA	ptrBenitoA32 + 2
		LDA	valBenPPtr0 + 1, Y
		STA	ptrBenitoA32 + 3

		CLC
		RTS

@perkey:
		LDY	valBenBuf0 + 1
		JSR	_benitoDrumGet
		CMP	#$FF
		BEQ	@none

		LDY	valBenTmp2

;DEVSCAN: OPL and SID are named; the DAC is @samp, reached by falling
;	past both.
;
;	Flagged 2026-09-09, and the note above missed the harder case:
;	with the SID and the DAC BOTH out, the fall past the OPL test
;	lands in @opch and an unmapped channel reads the OPL patch
;	table.  @nosid answers both - it sits exactly where @samp was,
;	so with everything on this is the same branch to the same
;	address and the build does not move.
	.if	DEF_DEV_OPL
		CPY	#VAL_BEN_DEV_OPL
		BEQ	@opch
	.endif

	.if	DEF_DEV_SID
		CPY	#VAL_BEN_DEV_SID
		BNE	@nosid

		AND	#$3F
		ASL
		TAY

		LDA	idxBenVPc0, Y
		STA	ptrBenitoA32 + 2
		LDA	idxBenVPc0 + 1, Y
		STA	ptrBenitoA32 + 3

		CLC
		RTS

@nosid:
	.endif

	.if	DEF_DEV_DAC
@samp:
		AND	#$1F
		ASL
		TAY

		LDA	idxBenSPc0, Y
		STA	ptrBenitoA32 + 2
		LDA	idxBenSPc0 + 1, Y
		STA	ptrBenitoA32 + 3

		CLC
		RTS
	.else
		JMP	@none
	.endif

	.if	DEF_DEV_OPL
@opch:
		AND	#$1F
		ASL
		TAY

		LDA	idxBenOPc0, Y
		STA	ptrBenitoA32 + 2
		LDA	idxBenOPc0 + 1, Y
		STA	ptrBenitoA32 + 3

		CLC
		RTS
	.endif

@none:
		SEC
		RTS


;-----------------------------------------------------------
_benitoBindVoices:
;-----------------------------------------------------------
;	Fill in each voice's owning channel from the channel map.
;
;	The map runs channel to voice, but benitoPulse walks voices and
;	has to find the channel state for whatever it is playing, so the
;	reverse has to exist as well.  A voice no channel claims is left
;	unowned and simply never sounds.

		LDA	#$FF

	.if	DEF_DEV_SID
		LDX	#(VAL_BEN_NUMSVCE - 1)
@loop0:
		STA	valBenVChn0, X
		DEX
		BPL	@loop0
	.endif

	.if	DEF_DEV_DAC
		LDX	#(VAL_BEN_NUMDVCE - 1)
@loop1:
		STA	valBenDChn0, X
		DEX
		BPL	@loop1
	.endif

	.if	DEF_DEV_OPL
		LDX	#(VAL_BEN_NUMOVCE - 1)
@loop1a:
		STA	valHrbChn0, X
		DEX
		BPL	@loop1a
	.endif

		LDA	#$00
		STA	flgBenRhy

;	Now let each channel claim whatever it points at.  Two channels
;	claiming one voice is a bad map, and the last one wins - the
;	synth does not validate, that is the tool's job.
		LDX	#$00
@loop2:
		LDA	valBenChDev0, X

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BEQ	@sid
	.endif

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@dac
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@opl
	.endif

;	The no-match is an explicit JMP, so the three tests above guard
;	on their own - there is nothing for a dropped one to fall into
		JMP	@next

	.if	DEF_DEV_OPL
@opl:
;	A PERKEY OPL channel is a drum kit, and rhythm mode takes
;	voices 6, 7 and 8 for its five percussion voices.  Claim all
;	three HERE, in the first pass, so that no POLY channel can
;	spread into them afterwards - a melodic channel mapped at
;	voice 4 would otherwise reach straight through the kit and
;	start notes on hardware rhythm mode has taken over.
;
;	It is CHIP GLOBAL: it costs the whole file three melodic
;	voices, not just this channel.  The synth does not validate
;	that, because it never validates a map - InsDesigner has to be
;	the one to catch it.
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_PKEY
		BEQ	@oplmel

		LDY	#$06
@oplrhy:
		TXA
		STA	valHrbChn0, Y
		INY
		CPY	#VAL_BEN_NUMOVCE
		BNE	@oplrhy

		LDA	#$FF
		STA	flgBenRhy

		JMP	@next

@oplmel:
		LDA	valBenChVce0, X
		CMP	#VAL_BEN_NUMOVCE
		BCS	@next

		TAY
		TXA
		STA	valHrbChn0, Y

		JMP	@next
	.endif

	.if	DEF_DEV_SID
@sid:
		LDA	valBenChVce0, X
		CMP	#VAL_BEN_NUMSVCE
		BCS	@next

		TAY
		TXA
		STA	valBenVChn0, Y

		JMP	@next
	.endif

	.if	DEF_DEV_DAC
@dac:
		LDA	valBenChVce0, X
		CMP	#VAL_BEN_NUMDVCE
		BCS	@next

		TAY
		TXA
		STA	valBenDChn0, Y
	.endif

@next:
		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@loop2

;	Now let the POLY channels spread.  A POLY channel takes the
;	voices after the one it is mapped to, up to the end of its own
;	SID chip, and stops early at the first that another channel has
;	already claimed.
;
;	That is the whole voice count mechanism - there is no count in
;	the map.  A channel gets what is left over after the others are
;	placed, so a POLY channel mapped to voice 0 of a chip nothing
;	else touches has three voices, and mapping another channel at
;	voice 2 leaves it two.  WIDE lifts the chip limit and lets it
;	run to the end of the bank, twelve voices if nothing is in the
;	way.
;
;	The pass runs in channel order, so a low channel spreads before
;	a high one gets the chance.
;
;	DAC channels do not spread.  Sample voices are used one sound
;	each - a kick, a snare, a pad - and allocating them out from
;	under a sound part way through would only ever be a surprise.
		LDX	#$00
@loop3:
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_POLY
		BEQ	@next3

	.if	DEF_DEV_SID
		LDA	valBenChDev0, X
		CMP	#VAL_BEN_DEV_SID
		BNE	@next3

		LDY	valBenChVce0, X
		CPY	#VAL_BEN_NUMSVCE
		BCS	@next3

;	How far it may reach - the end of its own chip, or the end of
;	the bank if it is WIDE
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_WIDE
		BEQ	@chip3

		LDA	#(VAL_BEN_NUMSVCE - 1)

		JMP	@limit3

@chip3:
		LDA	valBenVEnd0, Y

@limit3:
		STA	valBenTmp0

@spread:
		INY
		CPY	valBenTmp0
		BEQ	@claim3
		BCS	@next3

@claim3:
		LDA	valBenVChn0, Y
		CMP	#$FF
		BNE	@next3

		TXA
		STA	valBenVChn0, Y

		JMP	@spread
	.endif

@next3:
		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@loop3

;	The same spread for the OPL, in its own pass so that every
;	SID channel is placed before any OPL one starts reaching.
;
;	No chip boundary here.  A SID channel may not spread past the
;	end of its own chip because the filter and the master volume
;	are shared per chip; the OPL is one chip of nine, so the limit
;	is simply the last voice and WIDE means nothing.
;
;	Rhythm mode will take 6, 7 and 8 and will have to claim them
;	in the FIRST pass, so that this one stops before it reaches
;	them.
		LDX	#$00
@loop5:
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_POLY
		BEQ	@next5

	.if	DEF_DEV_OPL
		LDA	valBenChDev0, X
		CMP	#VAL_BEN_DEV_OPL
		BNE	@next5

		LDY	valBenChVce0, X
		CPY	#VAL_BEN_NUMOVCE
		BCS	@next5

@spread5:
		INY
		CPY	#VAL_BEN_NUMOVCE
		BCS	@next5

		LDA	valHrbChn0, Y
		CMP	#$FF
		BNE	@next5

		TXA
		STA	valHrbChn0, Y

		JMP	@spread5
	.endif

@next5:
		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@loop5

;	Every channel starts its round robin at the top, so the first
;	note on wraps to the lowest voice it owns
		LDA	#(VAL_BEN_NUMSVCE - 1)
		LDX	#(VAL_BEN_NUMMCHN - 1)
@loop4:
		STA	valBenVCur0, X
		DEX
		BPL	@loop4

	.if	DEF_DEV_OPL
;	And rhythm mode last, once the reservation above is certain -
;	it drops KEY-ON on 6, 7 and 8 on the way, and doing that
;	before the spread had been stopped would silence a voice that
;	was about to be given away again.
		LDA	flgBenRhy
		BNE	@rhy0

;	OFF is not the same as LEAVE IT ALONE, and there was no off
;	path here at all.  Rhythm mode is chip global and survives a
;	map change: herbieSilence deliberately clears the five
;	triggers and leaves the enable standing, so a drum song
;	followed by one without drums left OPL voices 6, 7 and 8
;	stolen by a kit that was no longer in the file.
;
;	Through the SHADOW, because $BD also carries both LFO depths
;	and the triggers.
		LDA	valHrbBD
		AND	#(255 - $20)
		STA	valHrbBD

		JMP	_herbieBDWr

@rhy0:
		JMP	herbieRhythm
	.else
		RTS
	.endif


;-----------------------------------------------------------
_benitoPrtStep:
;-----------------------------------------------------------
	.if	DEF_EFF_PORTA
;	Walk one glide toward zero by the step standing on channel .Y.
;
;	The offset is the signed 24 bit [valBenTmp0, +1, +2], and comes
;	back there.  Carry set means it MOVED, so the caller has a pitch
;	to rebuild; carry clear means there was nothing to do, which is
;	the common case and costs three loads and a branch.
;
;	.X and .Y survive.  valBenTmp3 does not.

		LDA	valBenTmp0
		ORA	valBenTmp0 + 1
		ORA	valBenTmp0 + 2
		BEQ	@none

		PHY

		LDA	valBenPTim0, Y
		ASL
		TAY

		LDA	valBenPSt0, Y
		STA	valBenTmp3
		LDA	valBenPSt0 + 1, Y
		STA	valBenTmp3 + 1

		PLY

;	Which way, from the sign of the whole part
		LDA	valBenTmp0 + 2
		BMI	@up

;	Positive: the note is gliding DOWN to its target, so the offset
;	shrinks.  If it crosses zero it has arrived, and arriving early
;	is the only sane place to stop.
		SEC
		LDA	valBenTmp0
		SBC	valBenTmp3
		STA	valBenTmp0
		LDA	valBenTmp0 + 1
		SBC	valBenTmp3 + 1
		STA	valBenTmp0 + 1
		LDA	valBenTmp0 + 2
		SBC	#$00
		STA	valBenTmp0 + 2

		BPL	@moved

		BRA	@land

@up:
;	Negative: gliding UP, so the offset grows toward zero.
		CLC
		LDA	valBenTmp0
		ADC	valBenTmp3
		STA	valBenTmp0
		LDA	valBenTmp0 + 1
		ADC	valBenTmp3 + 1
		STA	valBenTmp0 + 1
		LDA	valBenTmp0 + 2
		ADC	#$00
		STA	valBenTmp0 + 2

		BMI	@moved

@land:
;	Arrived.  Zeroed rather than left at whatever it overshot to,
;	so the note ends up exactly on its key and not near it.
		LDA	#$00
		STA	valBenTmp0
		STA	valBenTmp0 + 1
		STA	valBenTmp0 + 2

		SEC
		RTS

@moved:
;	Still travelling, so the walk is wanted again next tick
		LDA	#$FF
		STA	flgBenPrt
	.endif

		SEC
		RTS

@none:
		CLC
		RTS


;-----------------------------------------------------------
_benitoDACSwing:
;-----------------------------------------------------------
	.if	DEF_EFF_VIB
;	Add the shared LFO's current swing to the offset already in
;	valBenTmp1, for the channel whose depth sits at .Y.
;
;		swing = |lfo| * (depth * 260) / 2^15
;
;	Full wheel and full swing is 128, which is half a semitone -
;	the same 50 cents the SID gets, and by the same reasoning
;	that a span that small needs no table.
;
;	260 with a shift of fifteen rather than 520 with a shift of
;	sixteen, because 127 * 520 does not fit in the sixteen bits
;	the depth is kept in.
;
;	.X and .Y survive, and so does valBenTmp1 + 2 - the caller is
;	keeping its base note there.  valBenTmp0 and valBenTmp2 do
;	not survive.

		LDA	valBenMDep0, Y
		STA	valBenTmp0
		LDA	valBenMDep0 + 1, Y
		STA	valBenTmp0 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		LDA	valBenLFOV0
		STA	valBenTmp2
		LDA	#$00
		STA	valBenTmp2 + 1
		STA	valBenTmp2 + 2
		STA	valBenTmp2 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp2

;	The product cannot pass 127 * 33020, so >> 15 is byte 2
;	shifted up once with the top bit of byte 1 coming in under
;	it - and the bit below THAT is the rounding one.
		LDA	$D779
		ASL
		LDA	$D77A
		ROL
		STA	valBenTmp0

		LDA	$D779
		AND	#$40
		BEQ	@sign0

		INC	valBenTmp0

@sign0:
		LDA	valBenLFOS0
		BNE	@down0

		CLC
		LDA	valBenTmp1
		ADC	valBenTmp0
		STA	valBenTmp1
		LDA	valBenTmp1 + 1
		ADC	#$00
		STA	valBenTmp1 + 1

		RTS

@down0:
		SEC
		LDA	valBenTmp1
		SBC	valBenTmp0
		STA	valBenTmp1
		LDA	valBenTmp1 + 1
		SBC	#$00
		STA	valBenTmp1 + 1
	.endif

		RTS


;-----------------------------------------------------------
_benitoSAtk:
;-----------------------------------------------------------
	.if	DEF_EFF_ENVCC
;	CC 73, attack.  Scaled to the SID's four bits here, so note on
;	is a compare and a store.  See valBenAtk0 for why these set
;	rather than scale, and why $FF is the resting value.
;
;	Effect is at the next note on.  Rewriting $D405 under a
;	sounding voice was left out on purpose: the SID uses attack and
;	decay only while it is in those phases, so a live rewrite is
;	audible for a few milliseconds at the start of a note and
;	silent for the rest - a per voice shadow and a walk bought for
;	very little.

		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	valBenBuf0 + 2
		LSR
		LSR
		LSR
		STA	valBenAtk0, Y

		RTS


;-----------------------------------------------------------
_benitoSDcy:
;-----------------------------------------------------------
;	CC 75, decay.  See _benitoSAtk.

		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	valBenBuf0 + 2
		LSR
		LSR
		LSR
		STA	valBenDcy0, Y

		RTS


;-----------------------------------------------------------
_benitoSRel:
;-----------------------------------------------------------
;	CC 72, release.  See _benitoSAtk.
;
;	Release costs nothing beyond the store, because of where the
;	note on override sits.  The ghost's rel is read twice and both
;	times after it: once into $D406, and once into valBenVCsr0 by
;	the pack that exists so expression can rewrite the sustain
;	nibble later without the ghost.  So a new release reaches the
;	chip AND survives any later CC 11.

		LDA	valBenBuf0
		AND	#$0F
		TAY

		LDA	valBenBuf0 + 2
		LSR
		LSR
		LSR
		STA	valBenRel0, Y

		RTS


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoApplyVib:
;-----------------------------------------------------------
	.if	DEF_DEV_SID & DEF_EFF_VIB
;	Swing a sounding voice around its base frequency by the shared
;	LFO.  .X is the voice and survives, so benitoPulse can call this
;	in the middle of its loop.
;
;		delta = bfrq * |lfo| * mfac / 2^24
;
;	A voice the mod wheel has not touched costs a load and a
;	branch, which is why the depth is pre-scaled at the controller
;	rather than here.

		LDA	valBenVChn0, X
		ASL
		TAY

		LDA	valBenMFac0, Y
		STA	valBenTmp0
		ORA	valBenMFac0 + 1, Y
		LBEQ	@exit

		LDA	valBenMFac0 + 1, Y
		STA	valBenTmp0 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		LDA	valBenLFOV0
		STA	valBenTmp1
		LDA	#$00
		STA	valBenTmp1 + 1
		STA	valBenTmp1 + 2
		STA	valBenTmp1 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp1

		LDA	$D778
		STA	valBenTmp1
		LDA	$D779
		STA	valBenTmp1 + 1
		LDA	$D77A
		STA	valBenTmp1 + 2
		LDA	#$00
		STA	valBenTmp1 + 3

		LDA	valBenVBfqL0, X
		STA	valBenTmp0
		STA	valBenTmp3
		LDA	valBenVBfqH0, X
		STA	valBenTmp0 + 1
		STA	valBenTmp3 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp1

;	mfac carries 24 fractional bits, so the deviation is bytes 3
;	and 4 of the product
		LDA	$D77B
		STA	valBenTmp2
		LDA	$D77C
		STA	valBenTmp2 + 1

		LDA	valBenLFOS0
		BNE	@down0

		CLC
		LDA	valBenTmp3
		ADC	valBenTmp2
		STA	valBenTmp3
		LDA	valBenTmp3 + 1
		ADC	valBenTmp2 + 1
		STA	valBenTmp3 + 1
		BCC	@write0

		LDA	#$FF
		STA	valBenTmp3
		STA	valBenTmp3 + 1

		BRA	@write0

@down0:
		SEC
		LDA	valBenTmp3
		SBC	valBenTmp2
		STA	valBenTmp3
		LDA	valBenTmp3 + 1
		SBC	valBenTmp2 + 1
		STA	valBenTmp3 + 1
		BCS	@write0

		LDA	#$00
		STA	valBenTmp3
		STA	valBenTmp3 + 1

@write0:
		JSR	_benitoWrSIDFrq

@exit:
	.endif
		RTS


;-----------------------------------------------------------
_benitoPBUpdate:
;-----------------------------------------------------------
	.if	DEF_EFF_BEND
;	Turn the raw wheel on channel X into an offset in 256ths of a
;	semitone and re-seat whatever the channel is sounding.
;
;		offset = (raw - 8192) * range / 32
;
;	which at full deflection with the default range of two gives
;	512 - exactly two semitones.  The 32 is a shift, so no divide
;	is needed here either.

		TXA
		ASL
		TAY

		SEC
		LDA	valBenPBRw0, Y
		SBC	#<8192
		STA	valBenTmp0
		LDA	valBenPBRw0 + 1, Y
		SBC	#>8192
		STA	valBenTmp0 + 1

;	Work on the magnitude and put the sign back afterwards - the
;	math unit is unsigned.  LDZ sets the flags itself, so the sign
;	has to be read back off the byte rather than tested before it.
		LDZ	#$00

		LDA	valBenTmp0 + 1
		BPL	@abs0

		LDZ	#$FF

		SEC
		LDA	#$00
		SBC	valBenTmp0
		STA	valBenTmp0
		LDA	#$00
		SBC	valBenTmp0 + 1
		STA	valBenTmp0 + 1

@abs0:
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		LDA	valBenPBRg0, X
		STA	valBenTmp2
		LDA	#$00
		STA	valBenTmp2 + 1
		STA	valBenTmp2 + 2
		STA	valBenTmp2 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp2

;	8192 * VAL_BEN_PBRNGMAX needs 18 bits, so three bytes of the
;	product is always enough
		LDA	$D778
		STA	valBenTmp1
		LDA	$D779
		STA	valBenTmp1 + 1
		LDA	$D77A
		STA	valBenTmp1 + 2

		LDY	#$05
@shr0:
		LSR	valBenTmp1 + 2
		ROR	valBenTmp1 + 1
		ROR	valBenTmp1
		DEY
		BNE	@shr0

		CPZ	#$00
		BEQ	@sign0

		SEC
		LDA	#$00
		SBC	valBenTmp1
		STA	valBenTmp1
		LDA	#$00
		SBC	valBenTmp1 + 1
		STA	valBenTmp1 + 1

	.if	DEF_DEV_OPL
@opl0:
;	The offset is already seated above; this is what makes a
;	SOUNDING note follow it.  herbieVoiceOn reads it at note on,
;	so without this a bend only ever took effect on the NEXT note
;	- which is what M3wP heard, or rather did not.
;
;	_herbieVPitch writes the two pitch registers with the gate as
;	it stands, and builds the offset itself from the bend, the
;	glide and the swing together.  A silent voice writes nothing.
;
;	_benitoChanDev left the voice in .X.
		JMP	_herbieVPitch
	.endif


@sign0:
		TXA
		ASL
		TAY

		LDA	valBenTmp1
		STA	valBenPBOf0, Y
		LDA	valBenTmp1 + 1
		STA	valBenPBOf0 + 1, Y

;	Drums do not follow the bend, on either device: the note
;	picks the patch on a PERKEY channel, so bending it would be
;	bending the choice of drum rather than a pitch.
		LDA	valBenChFlg0, X
		AND	#VAL_BEN_CHFLG_PKEY
		BNE	@exit

		TXA
		JSR	_benitoChanDev
		BCS	@exit

	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@dac0
	.endif

	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@opl0
	.endif

	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BNE	@exit

		LDX	#$FF
@loop0:
		JSR	_benitoNextVoice
		BCS	@exit

		LDA	valBenVKey0, X
		CMP	#$FF
		BEQ	@loop0

		JSR	_benitoCalcBFrq

;	Vibrato will move it again on the next pulse, but a wheel that
;	is standing still must not leave the note where the last swing
;	happened to put it
		LDA	valBenVBfqL0, X
		STA	valBenTmp3
		LDA	valBenVBfqH0, X
		STA	valBenTmp3 + 1

		JSR	_benitoWrSIDFrq

		JMP	@loop0
	.else
		JMP	@exit
	.endif

	.if	DEF_DEV_DAC
@dac0:
;	One sample voice to a channel, and _benitoChanDev has just
;	handed it over in .X.  No loop to walk: a DAC channel cannot
;	be POLY, because there is one ring per audio DMA channel.
		JSR	_benitoDACRate
	.endif

@exit:
	.endif
		RTS


;-----------------------------------------------------------
_benitoPitchBend:
;-----------------------------------------------------------
	.if	DEF_EFF_BEND
;	$E0.  Latch the 14 bit wheel and re-seat the channel.

		LDA	valBenBuf0
		AND	#$0F
		TAX

		ASL
		TAY

;	raw = MSB << 7 | LSB
		LDA	valBenBuf0 + 2
		LSR
		STA	valBenPBRw0 + 1, Y
		LDA	#$00
		ROR
		ORA	valBenBuf0 + 1
		STA	valBenPBRw0, Y

		JSR	_benitoPBUpdate
	.endif

		RTS


;-----------------------------------------------------------
_benitoInitCtrl:
;-----------------------------------------------------------
;	Reset the per channel controller state.  Separate from the SID
;	and DAC init because it covers all sixteen MIDI channels, not
;	the twelve voices or the four sample channels.

		LDX	#(VAL_BEN_NUMMCHN - 1)
@loop0:
		TXA
		ASL
		TAY

	.if	DEF_EFF_BEND
		LDA	#<8192
		STA	valBenPBRw0, Y
		LDA	#>8192
		STA	valBenPBRw0 + 1, Y

		LDA	#$00
		STA	valBenPBOf0, Y
		STA	valBenPBOf0 + 1, Y

		LDA	#VAL_BEN_PBRNGDEF
		STA	valBenPBRg0, X
	.endif

		LDA	#$7F
	.if	DEF_EFF_BEND
		STA	valBenRPNM0, X
		STA	valBenRPNL0, X
	.endif
	.if	DEF_EFF_EXPR
		STA	valBenExpr0, X
	.endif

		LDA	#$00
	.if	DEF_EFF_PEDAL
		STA	valBenPedal0, X
	.endif
	.if	DEF_EFF_VIB
		STA	valBenMFac0, Y
		STA	valBenMFac0 + 1, Y
		STA	valBenMDep0, Y
		STA	valBenMDep0 + 1, Y
	.endif

		DEX
		BPL	@loop0

	.if	DEF_EFF_VIB
		LDA	#$00
		STA	valBenLFOP0
		STA	valBenLFOP0 + 1
		STA	valBenLFOV0
		STA	valBenLFOS0
		STA	flgBenMod
	.endif

		RTS


