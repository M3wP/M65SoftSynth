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

;The notes the tests use.  A4 is the anchor itself, A3 because it
;is heard more clearly and because the pair separates a wrong
;clock from wrong block arithmetic: a clock error gives the same
;cents at both and so beats twice as fast at A4, while a broken
;block breaks the octave and the two rates do not stand in that
;ratio.
VAL_HRB_TESTA4		=	69
VAL_HRB_TESTA3		=	57

;And F#4, which exists to reach the WRAP.  A3 and A4 are index 2
;of the table and nothing the bend keys could do would get them
;near the top of an octave.  66 - 19 is 47, which is index 11 of
;block 3, so bending up from here crosses the seam within a few
;presses: the BLOCK row steps from 3 to 4 while the note carries
;on rising smoothly, and that is the normalise working, visible
;in one glance.
VAL_HRB_TESTFS		=	66

;The highest block the chip has.  Notes above this simply stop
;climbing rather than wrapping into nonsense.
VAL_HRB_BLKMAX		=	$07


;The five registers an operator has, in the order the patch stores
;them.
valHrbOpRg:
	.byte		$20, $40, $60, $80, $E0

;The operator offsets, as modulator/carrier pairs for each of the
;nine melodic channels.  They are NOT contiguous - the chip lays its
;eighteen operators out in three groups of six - and this is the old
;driver's valBenOpOffsets kept rather than rederived, because it is
;one of the things that file had certainly right.
valHrbOpOf:
	.byte		0, 3, 1, 4, 2, 5
	.byte		8, 11, 9, 12, 10, 13
	.byte		16, 19, 17, 20, 18, 21

;The voice being worked on.  One byte of state rather than passing
;it on the stack - the first attempt did that and the PHX/PLX pairs
;outnumbered the work.
valHrbVce:
	.byte		$00

;The key each voice is sounding, $FF for silent.  Note off matches
;on it rather than trusting the channel, the same rule the SID side
;has always used.
	.export	valHrbKey0
	.export	valHrbGate0
	.export	valHrbVce

valHrbKey0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$FF
	.endrepeat

;KEY-ON per voice, $20 or nought.
valHrbGate0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$00
	.endrepeat

;$B0 as last written, per voice.  KEY-ON shares that byte with the
;block and the top of the F-number, and the chip cannot be read
;back, so a pitch change has nowhere else to learn the gate from.
;This is valBenChnB0Reg in the old driver and BEN_SCHN_DATA::gate on
;the SID side - the third time the same idiom has been wanted for
;the same reason.
valHrbB0v0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$00
	.endrepeat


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

;The pitch offset, signed, in 256THS OF A SEMITONE.
;
;That is not an arbitrary unit: it is what valBenPBOf0 already
;carries for bend, vibrato and portamento alike.  When herbie is
;wired to a MIDI channel it consumes that directly and the OPL
;inherits all three at once, with no new per-voice state.
;
;The chip still quantises to whole F-numbers, which is 1.75 cents
;a step at the top of the table and 3.31 at the bottom.  So a bend
;is smooth in intent and stepped in fact, and there is nothing to
;be done about that - 587 is already the largest F-number A can
;have, since block 3 would double it past the field.
valHrbAdj:
	.word		$0000

;The note plus the offset, in 256ths.  The whole semitones are the
;HIGH byte and the fraction is the LOW one, which is the whole
;reason 256ths is a convenient unit and not merely the engine's.
valHrbTot:
	.word		$0000

;The block in force, kept so the readout can show it - the wrap is
;invisible without it, since a halved F-number and a stepped block
;sound identical to a correct one.
valHrbBlk:
	.byte		$00

;KEY-ON, shadowed.  $20 while a note is sounding, nought otherwise.
;
;It has to be shadowed because $B0 carries the gate in the SAME
;byte as the block and the top of the F-number, so every pitch
;change rewrites it and there is nothing to read back.  Forcing it
;on instead - which is what this did at first - keys the note off
;and on again on every bend step, and that is audible as a click.
;
;valBenChnB0Reg in the old driver and BEN_SCHN_DATA::gate on the
;SID side are the same idiom for the same reason.
valHrbGate:
	.byte		$00

valHrbTmp2:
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

;Cents per 256th of a semitone, times 256.  1200 / 12 = 100, and
;the division by 256 is taking the product one byte up - so this
;is exact rather than the linear approximation it replaced.
VAL_HRB_CENTK		=	100

;How far one press of the bend keys moves, in 256ths of a
;semitone.  Eight is 3.125 cents, which is about one F-number
;step at A - fine enough to be smooth in intent, coarse enough
;that every press does something.
VAL_HRB_BENDSTEP	=	8

strHrbFN:
	.defPStr	"  OPL A F-NUMBER"

strHrbBlk:
	.defPStr	"  OPL BLOCK"

strHrbFS:
	.defPStr	"  OPL RATE AT ZERO BEND"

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

	.if	DEF_SYN_OPLTEST
;	THE MEASUREMENT PATCH, and scaffolding rather than part of
;	bringing the chip up - a driver that left a test sine on
;	channel 0 would be leaving a bug for somebody to find.  The
;	first note on any channel programs its own patch over the
;	top of whatever is there.
;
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
	.endif

		RTS


;-----------------------------------------------------------
_herbieFreq:
;-----------------------------------------------------------
;	MIDI note in .A, plus valHrbAdj in 256ths of a semitone,
;	into valHrbA0 and valHrbB0 with KEY-ON set.
;
;	Notes bent below the table's bottom clamp rather than
;	wrapping: silence at the wrong pitch is a worse diagnostic
;	than the lowest note.

		SEC
		SBC	#VAL_HRB_NOTEOF
		BPL	@tot0

		LDA	#$00

@tot0:
;	Note times 256 is just the note in the high byte, so the
;	offset adds straight on underneath it.
		STA	valHrbTot + 1
		LDA	#$00
		STA	valHrbTot

		CLC
		LDA	valHrbTot
		ADC	valHrbAdj
		STA	valHrbTot
		LDA	valHrbTot + 1
		ADC	valHrbAdj + 1
		STA	valHrbTot + 1

		BPL	@div0

		LDA	#$00
		STA	valHrbTot
		STA	valHrbTot + 1

@div0:
;	The whole semitones ARE the high byte and the fraction IS
;	the low one - which is the whole reason 256ths is a
;	convenient unit and not merely the engine's.
		LDA	valHrbTot + 1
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

		LDA	valHrbFreq, Y
		STA	valHrbFN
		LDA	valHrbFreq + 1, Y
		STA	valHrbFN + 1

;	The entry above this one.  At the top of the octave that is
;	TWICE the first entry, which is what the table starting
;	where it does buys - the seam is exact rather than
;	approximate.
		CPY	#$16
		BNE	@nxt0

		LDA	valHrbFreq
		ASL
		STA	valHrbTmp2
		LDA	valHrbFreq + 1
		ROL
		STA	valHrbTmp2 + 1

		BRA	@sub0

@nxt0:
		LDA	valHrbFreq + 2, Y
		STA	valHrbTmp2
		LDA	valHrbFreq + 3, Y
		STA	valHrbTmp2 + 1

@sub0:
;	The gap between adjacent entries is at most 59, even at the
;	wrap, so a byte holds it and gap times fraction fits in
;	sixteen bits.
		SEC
		LDA	valHrbTmp2
		SBC	valHrbFN
		STA	valHrbTmp2

		LDA	valHrbTmp2
		STA	$D770
		LDA	#$00
		STA	$D771
		STA	$D772
		STA	$D773

		LDA	valHrbTot
		STA	$D774
		LDA	#$00
		STA	$D775
		STA	$D776
		STA	$D777

@wait0:
		BIT	$D70F
		BMI	@wait0

;	The high byte of the product IS the interpolation, since
;	the fraction is out of 256.  Linear across one semitone is
;	what every OPL tracker does, and the error is a fraction of
;	a cent - far under what one F-number step is worth anyway.
		LDA	$D779

		CLC
		ADC	valHrbFN
		STA	valHrbFN
		LDA	#$00
		ADC	valHrbFN + 1
		STA	valHrbFN + 1

@norm0:
;	TEN BITS, and the entry above the top of the table is 1046,
;	which does not fit.  So this is not a defensive branch: it
;	is on the ordinary path for any bend near the top of an
;	octave, and oplcheck.py counts it firing 286 times across a
;	two semitone sweep.  Halve and step the block - the seam is
;	exact, because halving twice the first entry gives it back.
		LDA	valHrbFN + 1
		CMP	#$04
		BCC	@blk0

		LSR	valHrbFN + 1
		ROR	valHrbFN
		INX

		BRA	@norm0

@blk0:
		CPX	#(VAL_HRB_BLKMAX + 1)
		BCC	@blk1

		LDX	#VAL_HRB_BLKMAX

@blk1:
		STX	valHrbBlk

;	The top two bits of the F-number share $B0 with the block
;	and with KEY-ON, which is why every pitch change rewrites
;	the gate - the same reason the SID side keeps a control
;	register shadow.
		TXA
		ASL
		ASL
		STA	valHrbTmp

		LDA	valHrbFN + 1
		ORA	valHrbTmp
		ORA	valHrbGate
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

		LDA	#$20
		STA	valHrbGate

		PLA
		JMP	herbiePitch


;-----------------------------------------------------------
herbiePitch:
;-----------------------------------------------------------
;	The MIDI note in .A to the pitch registers, LEAVING THE GATE
;	ALONE.
;
;	This is what a bend wants and what herbieNote is built on
;	top of.  Writing $B0 with bit 5 already set does not
;	retrigger - the envelope only restarts on a 0 to 1
;	transition - so a bend is a clean two register write and the
;	note carries on sounding through it.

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

		LDA	#$00
		STA	valHrbGate

		LDA	#$B0
		LDX	#$00
		JSR	_herbieWrite

		RTS


;-----------------------------------------------------------
_herbieOper:
;-----------------------------------------------------------
;	One operator: five registers, from the patch at offset .Y
;	onto the operator whose offset is in .A.
;
;	Unrolled rather than looped.  The register bases are not a
;	sequence - $20 $40 $60 $80 then $E0 - so a loop would need a
;	table and an index, and the index would want a register this
;	routine has already spent.

		STA	valHrbTmp2
		STY	valHrbTmp2 + 1

		LDA	#$20
		JSR	@one
		LDA	#$40
		JSR	@one
		LDA	#$60
		JSR	@one
		LDA	#$80
		JSR	@one
		LDA	#$E0

@one:
		CLC
		ADC	valHrbTmp2
		PHA

		LDY	valHrbTmp2 + 1
		INC	valHrbTmp2 + 1
		LDA	(ptrBenitoA32 + 2), Y
		TAX

		PLA
		JMP	_herbieWrite


;-----------------------------------------------------------
herbieProgram:
;-----------------------------------------------------------
;	Load the patch at (ptrBenitoA32 + 2) onto the OPL channel in
;	.X.  Eleven register writes, and .X survives.
;
;	The patch stores each operator's five registers TOGETHER,
;	which is not how an SBI stores them - sbiimport de-interleaves
;	on the way in, so nothing here ever sees the interleaved form.

		STX	valHrbVce

		TXA
		ASL
		TAY

		LDA	valHrbOpOf, Y
		STA	valHrbTmp
		LDA	valHrbOpOf + 1, Y
		STA	valHrbTmp + 1

		LDA	valHrbTmp
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::mod)
		JSR	_herbieOper

		LDA	valHrbTmp + 1
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car)
		JSR	_herbieOper

;	And $C0, which is per CHANNEL rather than per operator.  The
;	high nibble is forced on: the core ignores it, an unfixed core
;	needs it, and a real OPL3 reads it as all four outputs
;	enabled - so it cannot be wrong and is not made conditional.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::conn)
		LDA	(ptrBenitoA32 + 2), Y
		AND	#$0F
		ORA	#$F0
		TAX

		LDA	valHrbVce
		CLC
		ADC	#$C0
		JSR	_herbieWrite

		LDX	valHrbVce
		RTS


;-----------------------------------------------------------
_herbieVPitch:
;-----------------------------------------------------------
;	The voice in .X to its pitch registers, gate as it stands.
;	A silent voice writes nothing.

		STX	valHrbVce

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@exit0

		PHA
		LDA	valHrbGate0, X
		STA	valHrbGate
		PLA

		JSR	_herbieFreq

		LDX	valHrbA0
		LDA	valHrbVce
		CLC
		ADC	#$A0
		JSR	_herbieWrite

		LDX	valHrbVce
		LDA	valHrbB0
		STA	valHrbB0v0, X

		TAX
		LDA	valHrbVce
		CLC
		ADC	#$B0
		JSR	_herbieWrite

@exit0:
		LDX	valHrbVce
		RTS


;-----------------------------------------------------------
herbieVoiceOn:
;-----------------------------------------------------------
;	Sound valBenBuf0 + 1 on the OPL channel in .X, with the patch
;	at (ptrBenitoA32 + 2).

		STX	valHrbVce

		JSR	herbieProgram

;	Key off first.  KEY-ON lives in the same register as the
;	pitch, so without this a second note would slide rather than
;	retrigger - legato by accident.
		LDX	valHrbVce
		JSR	herbieVoiceOff

;	The channel's pitch offset, in 256ths of a semitone.  This is
;	where bend, vibrato and portamento all arrive - the OPL
;	inherits all three by reading one array, which is what the
;	interpolated F-number was for.
		LDA	valBenCurCh
		ASL
		TAY
		LDA	valBenPBOf0, Y
		STA	valHrbAdj
		LDA	valBenPBOf0 + 1, Y
		STA	valHrbAdj + 1

;	The patch's fixed note, if it has one - $00 means play the key
;	that arrived, anything else means always play that note.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::fixed)
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@key0

		LDA	valBenBuf0 + 1

@key0:
		LDX	valHrbVce
		STA	valHrbKey0, X

		LDA	#$20
		STA	valHrbGate0, X

		JMP	_herbieVPitch


;-----------------------------------------------------------
herbieVoiceOff:
;-----------------------------------------------------------
;	Release the OPL channel in .X, which survives.

		STX	valHrbVce

		LDA	#$FF
		STA	valHrbKey0, X
		LDA	#$00
		STA	valHrbGate0, X

		LDX	#$00
		LDA	valHrbVce
		CLC
		ADC	#$B0
		JSR	_herbieWrite

		LDX	valHrbVce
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

;	herbiePitch, NOT herbieNote - the whole point of the fix.
		LDA	valHrbLast
		JSR	herbiePitch

		JMP	herbieShow


;-----------------------------------------------------------
herbieShow:
;-----------------------------------------------------------
;	Four rows: the F-number in force, the block it is in, the
;	sample rate that implies, and the bend in cents.
;
;	THE BLOCK MATTERS TO LOOK AT.  A halved F-number with a
;	stepped block sounds identical to a correct one, so without
;	it there is no way to see the wrap normalise fire.
;
;	The rate row is only the rate when the bend is ZERO - it
;	assumes the F-number is the unbent A.  That is what it is
;	for: re-measuring on a machine whose core differs.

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

		LDA	valHrbBlk
		STA	valQncTmp32
		LDA	#$00
		STA	valQncTmp32 + 1
		STA	valQncTmp32 + 2
		STA	valQncTmp32 + 3

		LDA	#<strHrbBlk
		STA	ptrTemp0
		LDA	#>strHrbBlk
		STA	ptrTemp0 + 1

		LDX	#$15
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

		LDX	#$16
		JSR	_quincyRow

;	And the bend in cents, which is the unit an ear argues in.
;	The sign picks the label rather than being printed, because
;	numConvPRT32 has no notion of one.
;
;	EXACT, not approximate.  The offset is already logarithmic,
;	so cents is adj * 1200 / (12 * 256) = adj * 100 / 256 - the
;	high byte of adj times a hundred.  No logarithm, and the
;	old 1731/580 linear fudge is retired.
		LDA	valHrbAdj
		STA	valQncTmp32
		LDA	valHrbAdj + 1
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
		LDA	valQncTmp32
		STA	$D770
		LDA	valQncTmp32 + 1
		STA	$D771
		LDA	#$00
		STA	$D772
		STA	$D773

		LDA	#VAL_HRB_CENTK
		STA	$D774
		LDA	#$00
		STA	$D775
		STA	$D776
		STA	$D777

@wait1:
		BIT	$D70F
		BMI	@wait1

;	Dividing by 256 is taking the product one byte up, so the
;	second stage that used to divide by 580 is gone - and with
;	it the place the multiplier fed its own output back into
;	its input one byte at a time.
		LDA	$D779
		STA	valQncTmp32
		LDA	$D77A
		STA	valQncTmp32 + 1
		LDA	$D77B
		STA	valQncTmp32 + 2
		LDA	#$00
		STA	valQncTmp32 + 3

		LDX	#$17
		JSR	_quincyRow

		RTS
