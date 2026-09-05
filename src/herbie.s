;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 M3wP
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

;===========================================================
;Herbie
;===========================================================
;
;The OPL2 driver.  Minimal, and deliberately so: one hardware
;channel, one hard coded patch, one note at a time.
;
;IT EXISTS TO ANSWER ONE QUESTION.  The F-number table scales
;with the chip's sample rate, and nothing establishes what the
;core clocks the OPL from - 3.579545MHz is what an AdLib CARD
;used, not a promise this machine makes, and being wrong by
;40.5/11 would be a quarter tone.  See doc/OPL.md.
;
;The timers would have measured it silently and they are not
;implemented, confirmed on hardware.  So it has to be heard:
;this note beaten against the DAC's calibrated sine, which is
;exact at A4 and A3.
;
;SO IT MAKES THE PUREST TONE THE CHIP CAN.  Both operators are
;sines, the connection is ADDITIVE, and the modulator is
;silenced with TL at maximum attenuation - so what leaves the
;chip is one operator alone.  Beats are countable against a
;sine and very much less so against anything with harmonics.
;That is not a placeholder patch, it is the instrument this
;measurement needs.
;
;WHAT IS NOT HERE: patches, polyphony, rhythm mode, envelopes
;worth the name, bend, and any connection to the device map or
;the patch bank.  All of it is designed in doc/OPL.md, and none
;of it can be built honestly until fs is known - every constant
;in that design rests on it.
;
;===========================================================


;Where the table starts, in MIDI notes.  19 is G0: entry 0 at
;block 0.  It is 19 and not the old driver's 31 because the
;table is anchored at A=440 on note 69, which lands on index 2
;at block 4 - the old offset put it at block 3, an octave down.
VAL_HRB_NOTEOF		=	19

;The two notes the measurement uses.  A4 is the anchor itself,
;A3 because it is heard more clearly and because the pair
;separates a wrong clock from wrong block arithmetic: a clock
;error gives the same cents at both and so beats twice as fast
;at A4, while a broken block breaks the octave and the two
;rates do not stand in that ratio.
VAL_HRB_TESTA4		=	69
VAL_HRB_TESTA3		=	57

;The highest block the chip has.  Notes above this simply stop
;climbing rather than wrapping into nonsense.
VAL_HRB_BLKMAX		=	$07


;One octave of F-numbers, G to F sharp, MEASURED.
;
;A is 587 because that is where the ear put it on hardware on
;2026-09-05, and the rest are in true ratio to it - anchored on
;the reading rather than derived back through the rate, so that A
;is exactly what was heard.
;
;It implies fs = 440 * 65536 / 587 = 49,124Hz, which is 20.8 cents
;below the 49,715.9 an AdLib card ran at.  So the core does NOT
;clock its OPL from anything like the colourburst crystal, which
;is exactly what doc/OPL.md warned could be the case.
;
;Worst entry +1.00 cents, against +1.45 for the assumed table.
;The top entry 987 still clears the ten bit field and the wrap by
;doubling is intact at 2 x 523 = 1046.
;
;STILL +/- 1.5 CENTS, because one F-number step is 2.98 cents at A
;and that is the chip's floor.  Better has to come from counting
;beats against the DAC sine rather than from nulling them.
valHrbFreq:
	.word		$20B, $22A, $24B, $26E
	.word		$293, $2BA, $2E4, $310
	.word		$33E, $370, $3A4, $3DB

;What _herbieFreq worked out, ready for $A0 and $B0.
valHrbA0:
	.byte		$00
valHrbB0:
	.byte		$00

valHrbTmp:
	.byte		$00

;The tuning nudge, signed, added to every F-number the table
;gives.  This is the knob the measurement actually turns: the
;table is right in shape and wrong in scale, because it was built
;on the AdLib rate rather than a measured one.
;
;ONE UNIT IS 2.98 CENTS AT A, and that is the floor rather than a
;choice - 580 is already the largest F-number this note can have,
;since block 3 would double it past the ten bit field.  If better
;than +/- 1.5 cents is ever wanted, it has to come from counting
;beats rather than from nulling them.
valHrbAdj:
	.word		$0000

;The F-number last sounded, and the note it was sounded for, so a
;nudge can retrigger without being told which note again.
valHrbFN:
	.word		$0000
valHrbLast:
	.byte		VAL_HRB_TESTA4

;What the table says A is, before any nudge.  Cents are measured
;from here, so the readout says how far the tuning has moved from
;what is now believed correct rather than from an old guess.
VAL_HRB_ANOM		=	587

;Somewhere to put the multiplier's result before it becomes the
;divider's input.  NOT optional - see herbieShow.
valHrbTmp32:
	.dword		$00000000

;1200 / log2(e) rounded - the linear coefficient for small
;detunings, since 1200*log2(1+x) is 1731*x to well under a tenth
;of the step size over this range.
VAL_HRB_CENTK		=	1731

strHrbFN:
	.defPStr	"  OPL A F-NUMBER"

strHrbFS:
	.defPStr	"  OPL RATE IMPLIED"

strHrbShp:
	.defPStr	"  TUNED SHARP, CENTS"

strHrbFlt:
	.defPStr	"  TUNED FLAT, CENTS "

;The mixer coefficients for the FM source, as index and value
;pairs.  munch.s programs the digi sources and the masters and
;NOTHING for this, so without these the OPL plays into a source
;left wherever power-on put it - which is silence, and was exactly
;what the first hardware run gave.
;
;Speaker left, speaker right, then the two headphone sides.  Each
;coefficient is sixteen bits so both bytes are written.  The
;numbers are opl2test.s's, and are the one thing worth taking from
;that file.
valHrbMixer:
	.byte		$1C, $A0, $1D, $A0
	.byte		$3C, $A0, $3D, $A0
	.byte		$DC, $A0, $DD, $A0
	.byte		$FC, $A0, $FD, $A0


;-----------------------------------------------------------
_herbieWrite:
;-----------------------------------------------------------
;	Register in .A, value in .X.  Address port, then data port.
;
;	No delay between them.  The old driver's waits are stubs -
;	both routines are PHX/PLX/RTS with the loops commented out,
;	and it went on working.  The $98 spin and the "even $90
;	sometimes fails" note come from opl2test.s, which is ancient
;	and does not work properly.  doc/OPL.md, "Write timing".
;
;	Z IS PRESERVED.  It is the third index register and
;	LDA (zp),Z with Z zero is the ordinary 32 bit indirect, so
;	code all over this program reads Z as nought without ever
;	setting it.  Leaving a port number behind would break the
;	next such access somewhere entirely unrelated.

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
herbieInit:
;-----------------------------------------------------------
;	Silence the chip and load the measurement patch onto
;	hardware channel 0.
;
;	Idempotent, and called on every key press rather than from
;	rene's startup - which keeps the boot path untouched while
;	this is still a test facility.

		LDA	#<(.loword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32
		LDA	#>(.loword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 1
		LDA	#<(.hiword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 2
		LDA	#>(.hiword(ADDR_OPL_PAGE))
		STA	ptrSynOPL32 + 3

;	Route the FM into the mix.  This is in herbie and not in
;	munch deliberately: munch is shared and runs at every boot of
;	both programs, and nothing should be routing an unimplemented
;	device into the mix until the device is real.
;
;	setCoefficient rather than a bare store, because it writes
;	the index five times before the value and that settling is
;	presumably there for a reason.
		LDY	#$00

@loop1:
		LDX	valHrbMixer, Y
		INY
		LDA	valHrbMixer, Y
		INY

		JSR	setCoefficient

		CPY	#$10
		BNE	@loop1

;	Waveform select ENABLED.  Without this every operator is a
;	plain sine whatever $E0 says - which happens to be what this
;	patch wants anyway, but a patch that asked for anything else
;	would be silently ignored and that is a bad thing to leave
;	switched off.
		LDA	#$01
		LDX	#$20
		JSR	_herbieWrite

;	No keyboard split, no CSM
		LDA	#$08
		LDX	#$00
		JSR	_herbieWrite

;	Rhythm mode off, and no AM or vibrato depth
		LDA	#$BD
		LDX	#$00
		JSR	_herbieWrite

;	Key off every channel, so nothing is left sounding from
;	whatever ran before this.
		LDA	#$B0
@loop0:
		PHA
		LDX	#$00
		JSR	_herbieWrite
		PLA

		INC
		CMP	#$B9
		BNE	@loop0

;	The modulator, operator 1 of channel 0.  SILENCED - TL at
;	$3F is maximum attenuation - so that with the additive
;	connection below the carrier is heard alone and the output
;	is one sine.
		LDA	#$20
		LDX	#$21				;sustaining, MULT 1
		JSR	_herbieWrite

		LDA	#$40
		LDX	#$3F				;TL 63, silent
		JSR	_herbieWrite

		LDA	#$60
		LDX	#$F0				;attack immediate, no decay
		JSR	_herbieWrite

		LDA	#$80
		LDX	#$0F				;full sustain, fast release
		JSR	_herbieWrite

		LDA	#$E0
		LDX	#$00				;sine
		JSR	_herbieWrite

;	The carrier, operator 2 of channel 0, at full level.  This
;	is the one that is heard.
		LDA	#$23
		LDX	#$21
		JSR	_herbieWrite

		LDA	#$43
		LDX	#$00				;TL 0, loudest
		JSR	_herbieWrite

		LDA	#$63
		LDX	#$F0
		JSR	_herbieWrite

		LDA	#$83
		LDX	#$0F
		JSR	_herbieWrite

		LDA	#$E3
		LDX	#$00
		JSR	_herbieWrite

;	Feedback nought, connection ADDITIVE, and the high nibble
;	set.  The core ignores that nibble - it was decoding it with
;	OPL3 semantics and nothing behind them, and would go dead
;	until M3wP fixed it - but $F0 is right on a fixed core
;	(ignored), right on an unfixed one (the workaround), and
;	right on a real OPL3 (all four outputs enabled).  It cannot
;	be wrong, so it is not made conditional.
		LDA	#$C0
		LDX	#$F1
		JSR	_herbieWrite

		RTS


;-----------------------------------------------------------
_herbieFreq:
;-----------------------------------------------------------
;	MIDI note in .A, into valHrbA0 and valHrbB0 with KEY-ON set.
;
;	Notes below the table's bottom clamp rather than wrapping,
;	which is what the old driver did and is right: silence at
;	the wrong pitch is a worse diagnostic than the lowest note.

		SEC
		SBC	#VAL_HRB_NOTEOF
		BPL	@div0

		LDA	#$00

@div0:
		LDX	#$00

@div1:
		CMP	#$0C
		BCC	@got0

		SBC	#$0C
		INX

		BRA	@div1

@got0:
;	.A is the index, .X the block
		ASL
		TAY

		CPX	#(VAL_HRB_BLKMAX + 1)
		BCC	@blk0

		LDX	#VAL_HRB_BLKMAX

@blk0:
		TXA
		ASL
		ASL
		STA	valHrbTmp

;	The top two bits of the F-number share $B0 with the block
;	and with KEY-ON, which is why every pitch change rewrites
;	the gate - the same reason the SID side keeps a control
;	register shadow.
;	The table entry plus the tuning nudge, clamped into the ten
;	bits the field actually has.  Clamped rather than wrapped:
;	a wrap would jump an octave mid-tune and read as the ear's
;	mistake rather than the code's.
		CLC
		LDA	valHrbFreq, Y
		ADC	valHrbAdj
		STA	valHrbFN
		LDA	valHrbFreq + 1, Y
		ADC	valHrbAdj + 1
		STA	valHrbFN + 1

		BMI	@low0

		CMP	#$04
		BCC	@fit0

		LDA	#$FF
		STA	valHrbFN
		LDA	#$03
		STA	valHrbFN + 1

		BRA	@fit0

@low0:
		LDA	#$00
		STA	valHrbFN
		STA	valHrbFN + 1

@fit0:
		LDA	valHrbFN + 1
		ORA	valHrbTmp
		ORA	#$20
		STA	valHrbB0

		LDA	valHrbFN
		STA	valHrbA0

		RTS


;-----------------------------------------------------------
herbieNote:
;-----------------------------------------------------------
;	Sound the MIDI note in .A on hardware channel 0.
;
;	Key off FIRST.  KEY-ON lives in the same register as the
;	pitch, so without this a second note would slide rather than
;	retrigger - which is legato by accident, and hides whether
;	the envelope is doing anything at all.

		STA	valHrbLast
		PHA

		JSR	herbieOff

		PLA
		JSR	_herbieFreq

		LDA	#$A0
		LDX	valHrbA0
		JSR	_herbieWrite

		LDA	#$B0
		LDX	valHrbB0
		JSR	_herbieWrite

		RTS


;-----------------------------------------------------------
herbieOff:
;-----------------------------------------------------------
;	Release channel 0.  Writing $B0 as nought drops KEY-ON and
;	the block together, which is fine here because the next note
;	writes both back.

		LDA	#$B0
		LDX	#$00
		JSR	_herbieWrite

		RTS


;-----------------------------------------------------------
herbieTune:
;-----------------------------------------------------------
;	Nudge the F-number by the signed byte in .A, sound the last
;	note again at the new pitch, and show where that leaves it.
;
;	THIS IS THE MEASUREMENT.  Tune until the note is right
;	against any reference worth trusting - a phone tuner
;	resolves a cent without anybody counting anything - and read
;	the rate off the screen.  Every other constant in
;	doc/OPL.md is waiting on that one number.

		TAX
		AND	#$80
		BEQ	@pos0

		LDA	#$FF
		BRA	@add0

@pos0:
		LDA	#$00

@add0:
		STA	valHrbTmp

		CLC
		TXA
		ADC	valHrbAdj
		STA	valHrbAdj
		LDA	valHrbTmp
		ADC	valHrbAdj + 1
		STA	valHrbAdj + 1

		LDA	valHrbLast
		JSR	herbieNote

		JMP	herbieShow


;-----------------------------------------------------------
herbieShow:
;-----------------------------------------------------------
;	Three rows: the F-number in force, the sample rate it
;	implies, and how far it has been tuned in cents.

		LDA	valHrbFN
		STA	valQncTmp32
		LDA	valHrbFN + 1
		STA	valQncTmp32 + 1
		LDA	#$00
		STA	valQncTmp32 + 2
		STA	valQncTmp32 + 3

		LDA	#<strHrbFN
		STA	ptrTemp0
		LDA	#>strHrbFN
		STA	ptrTemp0 + 1

		LDX	#$14
		JSR	_quincyRow

;	fs = 440 * 2^(20 - block) / fnum, and because A3 and A4 are
;	the same table entry one block apart that is 440 * 65536 =
;	$01B80000 either way.  It does not matter which is sounding.
		LDA	#$00
		STA	$D770
		STA	$D771
		LDA	#$B8
		STA	$D772
		LDA	#$01
		STA	$D773

		LDA	valHrbFN
		STA	$D774
		LDA	valHrbFN + 1
		STA	$D775
		LDA	#$00
		STA	$D776
		STA	$D777

@wait0:
		BIT	$D70F
		BMI	@wait0

;	The whole part of the 32.32 quotient
		LDA	$D76C
		STA	valQncTmp32
		LDA	$D76D
		STA	valQncTmp32 + 1
		LDA	$D76E
		STA	valQncTmp32 + 2
		LDA	$D76F
		STA	valQncTmp32 + 3

		LDA	#<strHrbFS
		STA	ptrTemp0
		LDA	#>strHrbFS
		STA	ptrTemp0 + 1

		LDX	#$15
		JSR	_quincyRow

;	And the same thing said in cents, which is the unit an ear
;	argues in.  The sign picks the label rather than being
;	printed, because numConvPRT32 has no notion of one.
		SEC
		LDA	valHrbFN
		SBC	#<VAL_HRB_ANOM
		STA	valQncTmp32
		LDA	valHrbFN + 1
		SBC	#>VAL_HRB_ANOM
		STA	valQncTmp32 + 1

		LDA	#<strHrbShp
		STA	ptrTemp0
		LDA	#>strHrbShp
		STA	ptrTemp0 + 1

		LDA	valQncTmp32 + 1
		BPL	@cnt0

;	Negative, so negate it and say FLAT instead
		SEC
		LDA	#$00
		SBC	valQncTmp32
		STA	valQncTmp32
		LDA	#$00
		SBC	valQncTmp32 + 1
		STA	valQncTmp32 + 1

		LDA	#<strHrbFlt
		STA	ptrTemp0
		LDA	#>strHrbFlt
		STA	ptrTemp0 + 1

@cnt0:
;	cents = 1731 * delta / 580.  1200*log2(1+x) is 1731*x to
;	better than a quarter cent over any range this will move,
;	which is an eighth of one step.
		LDA	valQncTmp32
		STA	$D770
		LDA	valQncTmp32 + 1
		STA	$D771
		LDA	#$00
		STA	$D772
		STA	$D773

		LDA	#<VAL_HRB_CENTK
		STA	$D774
		LDA	#>VAL_HRB_CENTK
		STA	$D775
		LDA	#$00
		STA	$D776
		STA	$D777

@wait1:
		BIT	$D70F
		BMI	@wait1

;	COPY THE PRODUCT OUT FIRST.  Reading $D778 straight into
;	$D770 feeds the multiplier's output back into its own
;	input: the first store changes MULTINA, the product
;	recomputes, and every byte after that comes from a
;	different multiplication than the one before it.  It read
;	2708811 where it should have read 21.
		__REN_MOV_MEM32_MEM32	valHrbTmp32, $D778

		LDA	valHrbTmp32
		STA	$D770
		LDA	valHrbTmp32 + 1
		STA	$D771
		LDA	valHrbTmp32 + 2
		STA	$D772
		LDA	valHrbTmp32 + 3
		STA	$D773

		LDA	#<VAL_HRB_ANOM
		STA	$D774
		LDA	#>VAL_HRB_ANOM
		STA	$D775
		LDA	#$00
		STA	$D776
		STA	$D777

@wait2:
		BIT	$D70F
		BMI	@wait2

		LDA	$D76C
		STA	valQncTmp32
		LDA	$D76D
		STA	valQncTmp32 + 1
		LDA	$D76E
		STA	valQncTmp32 + 2
		LDA	$D76F
		STA	valQncTmp32 + 3

		LDX	#$16
		JSR	_quincyRow

		RTS
