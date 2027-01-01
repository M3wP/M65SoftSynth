;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Robbie
;===========================================================
;
;The SID device: twelve voices across four chips, their
;registers, their filters, and the wave and pulse tables that
;are the only place this synth is a tracker.
;
;NAMED FOR THE HARDWARE, like amy and herbie, and not to be
;renamed to something functional.  Rob Hubbard, or Bob Yannes
;who designed the chip - and the tables above are why either
;fits: this is the tracker end of the engine.
;
;Cut out of benito.s alongside amy.s, and for the same reason
;- a game that wants the DAC and nothing else should be able
;to drop both this file and the RAM its voice state costs.
;
;THE NAMES ARE STILL _benito AND valBenV.  See amy.s: the move
;is meant to be provable, and a rename would have hidden the
;proof.
;
;WHAT STAYED IN BENITO, and this is the part step 4 has to
;know before it writes a single define:
;
;  valBenNFL0	the note table, in milliHz.  This file READS
;  valBenNFH0	it to build valBenSFq0 - but so does the DAC,
;		through __BEN_LDNOTEFREQ, so it is core pitch
;		and a SID-less build still needs every byte of
;		it.  valBenSFq0, which is derived from it, is
;		here.
;  valBenAtk0	CC 73, 75 and 72.  Named for the SID's four
;  valBenDcy0	bit fields, because that is what read them
;  valBenRel0	first, but all three devices read them now.
;  valBenSIDCS	the measured SID clock.  _benitoCalcSIDFreq
;		reads it here; quincy's calibration display
;		reads it there.
;  valBenPSt0	the glide step table, shared by all three
;		devices.  Only _benitoVPrtStep is here.
;  valBenVCur0	the per channel allocator cursor.  Shared
;		with the OPL's _herbieAllocVoice, which is why
;		it starts at 11 and simply wraps.
;
;And what CANNOT come out: _benitoNoteOn, _benitoNoteOff and
;_benitoCCChange each branch three ways on device.  Cutting
;those branches is the device flag work, and it is where the
;rest of this split actually lives.
;
;===========================================================


;===========================================================
;State
;===========================================================

;The register base of each voice - three voices to a chip, and the
;chips are $20 apart.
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

;The filter register base of each chip - $D415 and up: cutoff low,
;cutoff high, resonance and routing, then mode and master volume.
valBenFBA0:
	.word		$D415
	.word		$D435
	.word		$D455
	.word		$D475

;Which chip each voice is on, and which bit routes it into that chip's
;filter.  Both are a divide and a modulo by three that nothing should
;have to do at run time.
valBenVChp0:
	.byte		$00, $00, $00, $01, $01, $01
	.byte		$02, $02, $02, $03, $03, $03

valBenVBit0:
	.byte		$01, $02, $04, $01, $02, $04
	.byte		$01, $02, $04, $01, $02, $04

;Shadows of $D417 and $D418, which are write only like the rest of the
;SID.  Resonance and routing share one register, mode and master volume
;the other, so neither can be written without knowing what is already
;in the half being kept.
	.if	DEF_EFF_FILTER
valBenFRes0:
	.repeat	VAL_BEN_NUMSCHP
	.byte		$00
	.endrepeat
	.endif

valBenFMod0:
	.repeat	VAL_BEN_NUMSCHP
	.byte		$0F
	.endrepeat

;The cutoff controller, kept per chip as the two halves arrive.  The
;LSB has to be remembered because an MSB on its own has to rebuild the
;whole value, and the MSB because an LSB refining it has to.
	.if	DEF_EFF_FILTER
valBenFCMS0:
	.repeat	VAL_BEN_NUMSCHP
	.byte		$00
	.endrepeat

valBenFCLS0:
	.repeat	VAL_BEN_NUMSCHP
	.byte		$00
	.endrepeat
	.endif


valBenSFq0:
	.repeat	(VAL_BEN_MAXMIDIN + 1)
	.word		$0000
	.endrepeat

;The last voice on each voice's own SID chip.  A three way divide for
;something asked once per channel per bank load is not worth writing.
valBenVEnd0:
	.byte		$02, $02, $02, $05, $05, $05
	.byte		$08, $08, $08, $0B, $0B, $0B

recBenVPc0:
	.repeat	64 * .sizeof(BEN_VPCH_REF)
	.byte		$00
	.endrepeat

idxBenVPc0:
	.repeat	64, I
	.word		recBenVPc0 + ( .sizeof(BEN_VPCH_REF) * I )
	.endrepeat

;SID voice state, one entry per voice, .X indexed throughout.
;
;	chan	which MIDI channel drives this voice, $FF if none does.
;		The channel map runs channel to voice; benitoPulse walks
;		voices and needs the reverse.
;	key	the key sounding, $FF for silent; note off matches it
;	nte	the note its pitch is built from: the key, or on a PERKEY
;		channel the drum map's note for it
;	crp	pulses left until the next wave table step
;	gate	the SID control register as last written.  The registers
;		cannot be read back, so note off has no other way to clear
;		GATE without losing the waveform.
;	wti	wave table index, wtc its delay counter
;	pli	pulse table index, plc its counter
;	bfq	the sounding frequency with the bend applied but NOT the
;		vibrato, which swings around it every pulse
;	sus	the sustain velocity seated, before expression pulls it
;		down - expression needs something to drop FROM
;	csr	the sustain/release byte as last written, so expression
;		can refuse a rise and keep the release nibble
;	hld	set while the sustain pedal holds this voice past its note
;		off.  The key is cleared by then, so this is the only record
;		that the voice is still sounding.
;
;Sixteen bit fields are split low and high rather than indexed by two,
;the way valBenNFL0 and valBenNFH0 already are, so one .X serves.

valBenVChn0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$FF
	.endrepeat

;The portamento offset each voice is carrying, in 256ths of a
;semitone with a fraction below that - so [F, L, H] is a signed 24
;bit number and the pitch routines take the top two bytes of it.
;
;It runs from old - new toward ZERO, which is why the pitch heard on
;the tick a legato note arrives is still the note that was already
;sounding.  The fraction is not decoration: at 250Hz a two second
;glide moves half a 256th a tick, and without somewhere to keep that
;half the slowest four entries would all round to one and collapse
;into each other.
	.if	DEF_EFF_PORTA
	.export	valBenVPrH0
valBenVPrF0:
	.res	VAL_BEN_NUMSVCE, $00
valBenVPrL0:
	.res	VAL_BEN_NUMSVCE, $00
valBenVPrH0:
	.res	VAL_BEN_NUMSVCE, $00
	.endif

	.export	valBenVKey0
valBenVKey0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$FF
	.endrepeat

valBenVNte0:
	.res	VAL_BEN_NUMSVCE, $00

valBenVCrpL0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVCrpH0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVGat0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

	.if	DEF_EFF_WAVTBL
valBenVWti0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVWtc0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat
	.endif

	.if	DEF_EFF_PLSTBL
valBenVPli0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVPlc0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat
	.endif

;The running pulse width, twelve bits in a byte pair, and the signed
;rate a SWEEP entry is adding to it every pulse.
;
;$800 is a square, and it is the default because a patch with no pulse
;table still has to sound like something if it asks for the PULSE
;waveform.  It used to get $3F - a sliver of a duty cycle, barely
;audible - which is why PULSE was not offered as a waveform anywhere.
valBenVPwL0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVPwH0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$08
	.endrepeat

	.if	DEF_EFF_PLSTBL
valBenVPsw0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat
	.endif

;The sweep's flags, from the low nibble of the $2N that set the rate.
;Bit 0 BOUNCE, bit 1 ONCE, bits 2-3 reserved.  $20 is zero and is the
;saturating sweep every existing patch already holds.
	.if	DEF_EFF_PLSTBL
valBenVPfl0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat
	.endif

;The band a sweep may travel in, as the raw $LH the BOUNDS entry gave:
;low bound L<<8, high bound (H<<8) or $FF.  Naming SIXTEENTHS rather
;than absolute values is what keeps the bound test a single byte
;compare against the width's high nibble.
;
;$0F is the whole register, which is the saturation the sweep did
;before bounds existed - so a table that never sets bounds is
;unchanged.
	.if	DEF_EFF_PLSTBL
valBenVPbn0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$0F
	.endrepeat
	.endif

valBenVBfqL0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVBfqH0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVSus0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVCsr0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat

valBenVHld0:
	.repeat	VAL_BEN_NUMSVCE
	.byte		$00
	.endrepeat


recBenSIDG:
	.tag	BEN_SIDC_GHOST




;===========================================================
;Voices, registers and tables
;===========================================================

;-----------------------------------------------------------
_benitoGetSIDBase:
;-----------------------------------------------------------
;	.A is a SID VOICE, 0 to 11 - flat across all four chips.
		CMP	#VAL_BEN_NUMSVCE
		BCS	@fail

;	Through .Y, so the caller keeps the voice in .X
		ASL
		TAY

		LDA	valBenSBA0, Y
		STA	recBenSIDG + BEN_SIDC_GHOST::base
		LDA	valBenSBA0 + 1, Y
		STA	recBenSIDG + BEN_SIDC_GHOST::base + 1

@exit:
		CLC
		RTS

@fail:
		SEC
		RTS


;-----------------------------------------------------------
_benitoTblSeek:
;-----------------------------------------------------------
;	Guarded with PULSECLK because both walkers use it: inside this
;	file that reads as "either table survives".
	.if	DEF_EFF_PULSECLK
;	Advance ptrBenitoB32 to entry .A of the table it points at.
;
;	Entry n lives at base + n * 2, and this used to be ASL / TAZ - but
;	.Z is eight bits, so n * 2 wrapped the moment a table passed 128
;	entries.  THAT was the 127 entry ceiling, not the size fields:
;	wsiz and the index are bytes and always held 255.
;
;	Putting the doubled index into the pointer instead leaves .Z doing
;	what it should, which is picking the two bytes of one entry.

		ASL
		STA	valBenTmp1
		LDA	#$00
		ROL
		STA	valBenTmp2

		CLC
		LDA	ptrBenitoB32
		ADC	valBenTmp1
		STA	ptrBenitoB32
		LDA	ptrBenitoB32 + 1
		ADC	valBenTmp2
		STA	ptrBenitoB32 + 1
		LDA	ptrBenitoB32 + 2
		ADC	#$00
		STA	ptrBenitoB32 + 2
		LDA	ptrBenitoB32 + 3
		ADC	#$00
		STA	ptrBenitoB32 + 3

		RTS


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoProcPWav:
;-----------------------------------------------------------
	.if	DEF_EFF_WAVTBL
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

;	The top byte, not a forced zero.  Forcing it was harmless
;	while every table lived below $01000000 and fatal the
;	moment one did not - a table at $08xxxxxx read back as
;	$00xxxxxx, which is main memory and whatever happens to be
;	in it.
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 3

		LDA	valBenVWti0, X
		PHA
		LDY	#BEN_VPCH_REF::wsiz
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0
		PLA
		CMP	valBenTmp0
		BCS	@skipwav

		JSR	_benitoTblSeek

		LDZ	#$00
		NOP
		LDA	(ptrBenitoB32), Z

;NULL command?
		BNE	@tstdly

@donewav:
		INC	valBenVWti0, X

		LDA	#$00
		STA	valBenVWtc0, X

@skipwav:
		RTS

@tstdly:
;delay - hold this entry for n pulses, n being the value itself
;
;	This used to SBC #$10 first, a leftover from an encoding where the
;	delay band started at $10 rather than $01.  Below $10 that wraps,
;	so Delay 1 compared against 241 and Delay 15 against 255 - every
;	delay was nine seconds at 100bpm and the table read as frozen.
;
;	Counting up BEFORE the compare is what makes Delay n cost exactly
;	n pulses.  Testing first would spend one pulse arriving at the
;	entry and n more waiting on it.
		CMP	#$10
		BCS	@tstinaud

		STA	valBenTmp0

		INC	valBenVWtc0, X
		LDA	valBenVWtc0, X

		CMP	valBenTmp0
		BCS	@donewav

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

		STA	valBenVWti0, X

		LDA	#$00
		STA	valBenVWtc0, X

		JMP	@skipwav

@wavmask:
		STA	recBenSIDG + BEN_SIDC_GHOST::wav
		LDA	#$FF
		STA	recBenSIDG + BEN_SIDC_GHOST::wmsk

		JMP	@donewav


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoPWWrite:
;-----------------------------------------------------------
;	Put the running pulse width of voice .X into that voice's $D402
;	and $D403 - the low eight bits, then the top four.
;
;	The SID has twelve bits of pulse width and the high register holds
;	only a nibble; the other four bits read back as whatever the chip
;	feels like, which is one more reason everything is shadowed.

		TXA
		ASL
		TAY

		LDA	valBenSBA0, Y
		STA	ptrBenitoB32
		LDA	valBenSBA0 + 1, Y
		STA	ptrBenitoB32 + 1

		LDY	#$02
		LDA	valBenVPwL0, X
		STA	(ptrBenitoB32), Y

		INY
		LDA	valBenVPwH0, X
		AND	#$0F
		STA	(ptrBenitoB32), Y

		RTS


;Seed for _benitoPRand.  Fixed, and deliberately: a piece plays the
;same way twice, which is worth more here than unpredictability.  Any
;non-zero value does, since an LFSR at zero stays there.
valBenRSeed:
	.byte		$A5


;-----------------------------------------------------------
_benitoPRand:
;-----------------------------------------------------------
;	A fresh pseudo-random byte in .A, leaving .X and .Y alone.
;
;	Eight bit Galois LFSR, taps $B8.  It is only asked to keep
;	repeated notes from starting on the same pulse width, so period
;	and distribution matter far less than costing nothing.

		LDA	valBenRSeed
		ASL
		BCC	@nofb

		EOR	#$B8

@nofb:
		STA	valBenRSeed

		RTS


;-----------------------------------------------------------
_benitoProcPPls:
;-----------------------------------------------------------
	.if	DEF_EFF_PLSTBL
;	One step of the pulse table for voice .X, with the patch at
;	ptrBenitoA32 + 2.  Runs on the same 1/64 note tick as the wave
;	table, and for the same reason - tracker style patch stepping is
;	part of the rhythm.
;
;		$00        no-op, advance
;		$01-$0F    delay: hold this entry for that many pulses
;		$10-$1F    SET    width := ((cmd & $0F) << 8) | data
;		$20-$2F    SWEEP  width += data every pulse, data SIGNED.
;		                  cmd bit 0 BOUNCE, bit 1 ONCE
;		$30        BOUNDS data is $LH, the sixteenths the sweep
;		                  may travel between
;		$FF        jump; data is the target index
;
;	Everything else is reserved and advances like a no-op.
;
;	The SWEEP is applied BEFORE the table steps, so a SET landing on
;	this pulse is not immediately dragged off the value it just asked
;	for.  A sweep also survives the delays after it, which is what
;	makes a slow drift three entries instead of sixty.

		LDA	valBenVPsw0, X
		BEQ	@table

		CLC
		ADC	valBenVPwL0, X
		STA	valBenTmp0

;	Sign extend the rate into the high byte - a negative rate carries
;	$FF, not $00
		LDA	valBenVPsw0, X
		BMI	@negs

		LDA	#$00
		ADC	valBenVPwH0, X
		STA	valBenTmp1

;	Clamp rather than wrap.  A wrapped width jumps from one extreme to
;	the other and clicks.
;
;	The high bound is the TOP of sixteenth H, so being past it is
;	exactly "high byte greater than H" - no low byte compare, whatever
;	the bounds are.
		LDA	valBenVPbn0, X
		AND	#$0F

		CMP	valBenTmp1
		BCS	@store

		STA	valBenTmp1
		LDA	#$FF
		STA	valBenTmp0

		JMP	@bound

@negs:
		LDA	#$FF
		ADC	valBenVPwH0, X
		STA	valBenTmp1

;	And the low bound is the BOTTOM of sixteenth L, so a high byte
;	equal to L is still inside the band.
		LDA	valBenVPbn0, X
		LSR
		LSR
		LSR
		LSR

;	Underflow first: the add went below zero and left $FF in the high
;	byte, which reads as ABOVE every bound rather than below it.
		LDY	valBenTmp1
		CPY	#$80
		BCS	@low

		CMP	valBenTmp1
		BCC	@store
		BEQ	@store

@low:
		STA	valBenTmp1
		LDA	#$00
		STA	valBenTmp0

@bound:
;	BOUNCE wins over ONCE - the two together are a bad entry and this
;	is a cheaper answer than refusing it.  Neither flag parks at the
;	bound, which is what every table written before bounds existed
;	expects.
		LDA	valBenVPfl0, X
		LSR
		BCS	@bounce

		LSR
		BCC	@store

		LDA	#$00
		STA	valBenVPsw0, X

		JMP	@store

@bounce:
		SEC
		LDA	#$00
		SBC	valBenVPsw0, X
		STA	valBenVPsw0, X

@store:
		LDA	valBenTmp0
		STA	valBenVPwL0, X
		LDA	valBenTmp1
		STA	valBenVPwH0, X

@table:
		LDY	#BEN_VPCH_REF::ptbl
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 1
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 2

;	The top byte, not a forced zero.  Forcing it was harmless
;	while every table lived below $01000000 and fatal the
;	moment one did not - a table at $08xxxxxx read back as
;	$00xxxxxx, which is main memory and whatever happens to be
;	in it.
		INY
		LDA	(ptrBenitoA32 + 2), Y
		STA	ptrBenitoB32 + 3

		LDA	valBenVPli0, X
		PHA
		LDY	#BEN_VPCH_REF::psiz
		LDA	(ptrBenitoA32 + 2), Y
		STA	valBenTmp0
		PLA
		CMP	valBenTmp0
		BCC	@run

		JMP	@write

@run:
		JSR	_benitoTblSeek

		LDZ	#$00
		NOP
		LDA	(ptrBenitoB32), Z

;	no-op
		BNE	@tstdly

@donepls:
		INC	valBenVPli0, X

		LDA	#$00
		STA	valBenVPlc0, X

		JMP	@write

@tstdly:
		CMP	#$10
		BCS	@tstset

;	Count up before the compare, so Delay n is exactly n pulses -
;	the same shape as the wave table's
		STA	valBenTmp0

		INC	valBenVPlc0, X
		LDA	valBenVPlc0, X

		CMP	valBenTmp0
		BCS	@donepls

		JMP	@write

@tstset:
		CMP	#$20
		BCS	@tstswp

		AND	#$0F
		STA	valBenVPwH0, X

		INZ
		NOP
		LDA	(ptrBenitoB32), Z
		STA	valBenVPwL0, X

		JMP	@donepls

@tstswp:
		CMP	#$30
		BCS	@tstbnd

		AND	#$0F
		STA	valBenVPfl0, X

		INZ
		NOP
		LDA	(ptrBenitoB32), Z
		STA	valBenVPsw0, X

		JMP	@donepls

@tstbnd:
;	$30 alone; $31-$3F stay reserved
		CMP	#$31
		BCS	@tstjmp

;	BOUNDS.  $LH names the sixteenths the sweep may travel between,
;	and it is VOICE state rather than part of any one sweep - so one
;	entry at the top of a table governs every sweep below it.
;
;	It does not move the width.  A width already outside the new band
;	is left where it is and the sweep meets the bound in whichever
;	direction it is travelling, which makes BOUNDS before or after a
;	SET both mean something sensible.
		INZ
		NOP
		LDA	(ptrBenitoB32), Z
		STA	valBenTmp1

		AND	#$0F
		STA	valBenTmp0

		LDA	valBenTmp1
		LSR
		LSR
		LSR
		LSR

		CMP	valBenTmp0
		BEQ	@bndok
		BCC	@bndok

;	L above H is a bad entry.  Take it as the whole register rather
;	than inventing a behaviour for it.
		LDA	#$0F
		STA	valBenTmp1

@bndok:
		LDA	valBenTmp1
		STA	valBenVPbn0, X

		JMP	@donepls

@tstjmp:
		CMP	#$FF
		BNE	@donepls

		INZ
		NOP
		LDA	(ptrBenitoB32), Z
		STA	valBenVPli0, X

		LDA	#$00
		STA	valBenVPlc0, X

@write:
		JMP	_benitoPWWrite


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoWrSIDCtl:
;-----------------------------------------------------------
;	Write the byte in valBenTmp3 to voice X's control register.
;	Like the other two register helpers this goes through
;	ptrBenitoB32 and leaves X alone.

		TXA
		ASL
		TAY

		LDA	valBenSBA0, Y
		STA	ptrBenitoB32
		LDA	valBenSBA0 + 1, Y
		STA	ptrBenitoB32 + 1

		LDY	#$04
		LDA	valBenTmp3
		STA	(ptrBenitoB32), Y

		RTS


;-----------------------------------------------------------
_benitoSVol:
;-----------------------------------------------------------
;	CC 7 on a SID channel.  Master volume is the low nibble of
;	$D418, which is CHIP state and not channel state - the three
;	voices of a SID share one level, so two channels on the same
;	chip move each other and a value of zero silences all three.
;
;	That is the same hardware showing through that the filter
;	already has, and it was chosen rather than overlooked.  Folding
;	volume into the sustain beside velocity and expression would
;	have been properly per channel, but would have inherited the
;	sustain ratchet - a fader pushed up would do nothing until the
;	next note.  A volume that only goes down is worse than one that
;	occasionally takes a neighbour with it.
;
;	_benitoFBase gives the chip the MAP puts this channel on rather
;	than whichever voice a POLY channel happens to be using, so
;	volume and filter can never disagree about which chip they are
;	addressing.

		JSR	_benitoFBase
		BCS	@exit

		LDA	valBenBuf0 + 2
		LSR
		LSR
		LSR
		STA	valBenTmp0

;	The mode nibble is the other half of the same register and the
;	SID cannot be read back, so it has to come from the shadow
		LDA	valBenFMod0, X
		AND	#$F0
		ORA	valBenTmp0
		STA	valBenFMod0, X

		LDY	#$03
		STA	(ptrBenitoB32), Y

@exit:
		RTS


;-----------------------------------------------------------
_benitoFBase:
;-----------------------------------------------------------
;	The chip the current channel's filter belongs to, in .X, with
;	its register base in ptrBenitoB32.  Carry set if the channel
;	does not drive a SID voice at all.
;
;	It is the chip of the voice the MAP names, not of whatever voice
;	a POLY channel happens to be using - the filter has to stay
;	where the user put it while the notes move around underneath.

		LDY	valBenCurCh
		LDA	valBenChVce0, Y
		CMP	#VAL_BEN_NUMSVCE
		BCS	@fail

		TAY
		LDA	valBenVChp0, Y
		TAX

		ASL
		TAY

		LDA	valBenFBA0, Y
		STA	ptrBenitoB32
		LDA	valBenFBA0 + 1, Y
		STA	ptrBenitoB32 + 1

		CLC
		RTS

@fail:
		SEC
		RTS


;-----------------------------------------------------------
_benitoFCutMS:
;-----------------------------------------------------------
	.if	DEF_EFF_FILTER
;	Cutoff, high half.  Receiving an MSB zeroes the LSB, which is
;	the MIDI convention and is what makes a lone CC 74 behave
;	exactly as it did before any of this: 128 steps, evenly spread
;	across the range, and no stale fine value hiding underneath.

		JSR	_benitoFBase
		BCS	@exit

		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenFCMS0, X

		LDA	#$00
		STA	valBenFCLS0, X

		JMP	_benitoFCutWr

@exit:
		RTS


;-----------------------------------------------------------
_benitoFCutLS:
;-----------------------------------------------------------
;	Cutoff, low half.  Sent after the MSB, it fills in the fifteen
;	steps between two of the MSB's - which is the difference between
;	128 positions and all 2048 the chip has, and the difference
;	between a resonant sweep that steps and one that glides.

		JSR	_benitoFBase
		BCS	@exit

		LDA	valBenBuf0 + 2
		AND	#$7F
		STA	valBenFCLS0, X

		JMP	_benitoFCutWr

@exit:
		RTS


;-----------------------------------------------------------
_benitoFCutWr:
;-----------------------------------------------------------
;	Put the 14 bit controller value into the cutoff register.  .X is
;	the chip and ptrBenitoB32 its register base.
;
;	The cutoff is ELEVEN bits: three in FC LOW and eight in FC HIGH.
;	Fourteen of controller is more than enough to reach all 2048 of
;	them, so the value is shifted down and the bottom three bits of
;	it fall off the end.
;
;		fc      = msb * 16 + lsb / 8		11 bits
;		FC LOW  = (lsb >> 3) & 7		 3 of them
;		FC HIGH = (msb << 1) | (lsb >> 6)	 8 of them
;
;	Seven bits alone reaches 128 of the 2048, evenly spread - which
;	is why a resonant sweep on CC 74 by itself steps, and why the
;	low byte exists.

		LDA	valBenFCLS0, X
		LSR
		LSR
		LSR
		AND	#$07

		LDY	#$00
		STA	(ptrBenitoB32), Y

;	Bit 6 of the LSB is the one that carries into FC HIGH
		LDA	valBenFCLS0, X
		ASL
		ASL
		LDA	#$00
		ROL
		STA	valBenTmp0

		LDA	valBenFCMS0, X
		ASL
		ORA	valBenTmp0

		INY
		STA	(ptrBenitoB32), Y

		RTS


;-----------------------------------------------------------
_benitoFRes:
;-----------------------------------------------------------
;	CC 71, resonance.  Four bits in the high nibble of $D417, with
;	the routing bits in the low nibble left where they were.
;
;	Seven bits of controller onto four of resonance is plenty - the
;	chip has sixteen settings and no amount of MIDI resolution will
;	find a seventeenth.

		JSR	_benitoFBase
		BCS	@exit

		LDA	valBenFRes0, X
		AND	#$0F
		STA	valBenTmp0

		LDA	valBenBuf0 + 2
		AND	#$78
		ASL
		ORA	valBenTmp0
		STA	valBenFRes0, X

		LDY	#$02
		STA	(ptrBenitoB32), Y

@exit:
		RTS


;-----------------------------------------------------------
_benitoFMode:
;-----------------------------------------------------------
;	CC 70, filter mode and routing together - on the SID they are
;	one decision, because a voice is either filtered or it is not
;	and the chip has a single mode for all of it.
;
;		0	off - this channel's voices bypass the filter
;		1	low pass
;		2	band pass
;		4	high pass
;		5	notch, low and high at once
;
;	Those numbers are not arbitrary: the low three bits of the value
;	ARE bits 4 to 6 of $D418, shifted into place and no more.

		JSR	_benitoFBase
		BCS	@exit

		STX	valBenTmp2

		LDA	valBenBuf0 + 2
		AND	#$07
		STA	valBenTmp1

;	Zero unroutes without disturbing the mode, so a channel can drop
;	out of the filter and come back to the same one
		BEQ	@route

		ASL
		ASL
		ASL
		ASL
		STA	valBenTmp0

		LDA	valBenFMod0, X
		AND	#$0F
		ORA	valBenTmp0
		STA	valBenFMod0, X

		LDY	#$03
		STA	(ptrBenitoB32), Y

@route:
;	Only the voices on this chip.  A WIDE channel spanning two of
;	them filters the half that lives where its map points and leaves
;	the rest alone - there is no second filter to put them through.
		LDX	#$FF
@loop0:
		JSR	_benitoNextVoice
		BCS	@write

		LDY	valBenVChp0, X
		CPY	valBenTmp2
		BNE	@loop0

		LDY	valBenTmp2

		LDA	valBenTmp1
		BEQ	@clear

		LDA	valBenFRes0, Y
		ORA	valBenVBit0, X
		STA	valBenFRes0, Y

		JMP	@loop0

@clear:
		LDA	valBenVBit0, X
		EOR	#$FF
		AND	valBenFRes0, Y
		STA	valBenFRes0, Y

		JMP	@loop0

@write:
		LDY	valBenTmp2
		LDA	valBenFRes0, Y

		LDY	#$02
		STA	(ptrBenitoB32), Y

@exit:
		RTS


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoSIDWait:
;-----------------------------------------------------------
;	About 20us at 40MHz.  Clobbers .X.
		LDX	#$00
@loop0:
		DEX
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_benitoInitSIDs:
;-----------------------------------------------------------
;	The filter shadows have to match what @loop1 writes below -
;	no resonance, nothing routed, full master volume, no cutoff.
		LDX	#(VAL_BEN_NUMSCHP - 1)
@loopf:
	.if	DEF_EFF_FILTER
		LDA	#$00
		STA	valBenFRes0, X
		STA	valBenFCMS0, X
		STA	valBenFCLS0, X
	.endif
		LDA	#$0F
		STA	valBenFMod0, X
		DEX
		BPL	@loopf

		LDZ	#$02
		LDX	#$00
@loop0:
		TXA
		ASL
		TAY

		LDA	#$FF
		STA	valBenVKey0, X

;	Match the control register value @loop1 writes below
		LDA	#$20
		STA	valBenVGat0, X

;	Nothing is sweeping, every width is a square, and the band is the
;	whole register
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

;	Nothing is sounding, so nothing is bent, sustaining or held.
;	The owning channel is NOT cleared - that comes from the channel
;	map, not from whether a note happens to be playing.
		LDA	#$00
		STA	valBenVBfqL0, X
		STA	valBenVBfqH0, X
		STA	valBenVSus0, X
		STA	valBenVCsr0, X
		STA	valBenVHld0, X

		INX
		CPX	#VAL_BEN_NUMSVCE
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

;	Seed the noise register.  It is zero from power on and nothing
;	else puts a 1 in it, so noise is silent.  The 6581 model seeds
;	it when TEST is released; the 8580 only on a rise of oscillator
;	bit 19 while TEST is on, so: TEST, run from 0 so bit 19 is 0,
;	TEST again.  Each step is held past two 1MHz cycles.
		LDY	#$04
		LDA	#$08
		STA	(ptrBenitoA32), Y
		JSR	_benitoSIDWait

		LDY	#$00
		LDA	#$01
		STA	(ptrBenitoA32), Y
		INY
		LDA	#$00
		STA	(ptrBenitoA32), Y
		LDY	#$04
		STA	(ptrBenitoA32), Y
		JSR	_benitoSIDWait

		LDA	#$08
		STA	(ptrBenitoA32), Y
		JSR	_benitoSIDWait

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

;	The filter and the master volume are per CHIP, so they are set
;	once every third voice - and from that third voice's base, which
;	is where the numbers come from: $D40E + 7 is $D415, cutoff low.
;	The other two voices of the chip have no chip registers under
;	them at all, and writing there would land on the next voice's
;	frequency.
;
;	This branch used to be BMI, which could never be taken because
;	the LDZ below reseats the count on every pass.  It happened to
;	come out right - the third voice of each chip does get its
;	registers - at the cost of eight stray writes into voice
;	frequency and pulse width at init.
		DEZ
		BPL	@next0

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
		CPX	#VAL_BEN_NUMSVCE
		BNE	@loop1

		RTS


;-----------------------------------------------------------
_benitoWrSIDFrq:
;-----------------------------------------------------------
;	Write the 16 bit value in valBenTmp3 to voice X's frequency
;	registers.  Goes through ptrBenitoB32 so the caller keeps
;	whatever it had in ptrBenitoA32, and leaves X alone.

		TXA
		ASL
		TAY

		LDA	valBenSBA0, Y
		STA	ptrBenitoB32
		LDA	valBenSBA0 + 1, Y
		STA	ptrBenitoB32 + 1

		LDY	#$00
		LDA	valBenTmp3
		STA	(ptrBenitoB32), Y
		INY
		LDA	valBenTmp3 + 1
		STA	(ptrBenitoB32), Y

		RTS


;-----------------------------------------------------------
_benitoNextVoice:
;-----------------------------------------------------------
;	Step .X to the next SID voice owned by valBenCurCh, carry clear.
;	Carry set when there are no more.  Start a walk with .X = $FF.
;
;		LDX	#$FF
;	@loop:	JSR	_benitoNextVoice
;		BCS	@done
;		...voice .X...
;		JMP	@loop
;
;	A MONO channel owns exactly one voice, so every caller that walks
;	this way is monophonic and polyphonic at once and needs no test
;	for which it is dealing with.

@loop0:
		INX
		CPX	#VAL_BEN_NUMSVCE
		BCS	@done

		LDA	valBenVChn0, X
		CMP	valBenCurCh
		BNE	@loop0

		CLC
		RTS

@done:
		SEC
		RTS


;-----------------------------------------------------------
_benitoAllocVoice:
;-----------------------------------------------------------
;	Pick the voice a note on should sound.  valBenCurCh is the
;	channel and .X the voice the map gives it; returns the voice in
;	.X, carry clear.  Carry set means there is nothing to play on.
;
;	A MONO channel hands back the mapped voice untouched, which is
;	what every test built before polyphony expects.
;
;	A POLY channel walks its own voices from wherever it left off
;	and takes the first that is idle.  Round robin rather than
;	lowest first is what makes the walk order approximate oldest
;	first, since the longest idle voice is the furthest from the
;	cursor - and when every voice is busy the note steals the one
;	the cursor lands on, which is the oldest still sounding.

		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_POLY
		BNE	@poly

;	MONO takes the voice the map gives it - but only if the channel
;	really owns it.  Two channels mapped to one voice is a bad map,
;	and the one that lost the binding falling silent is a great deal
;	kinder than it starting notes that its own note offs can never
;	find again.
		LDA	valBenVChn0, X
		CMP	valBenCurCh
		BNE	@none

		CLC
		RTS

@poly:
;	valBenTmp0 is the fallback: the first voice the walk passes,
;	stolen if nothing turns out to be idle.  $FF is none yet.
		LDA	#$FF
		STA	valBenTmp0

		LDX	valBenVCur0, Y

		LDY	#VAL_BEN_NUMSVCE
@loop0:
		INX
		CPX	#VAL_BEN_NUMSVCE
		BCC	@test0

		LDX	#$00

@test0:
		LDA	valBenVChn0, X
		CMP	valBenCurCh
		BNE	@next0

		LDA	valBenTmp0
		CMP	#$FF
		BNE	@idle0

		STX	valBenTmp0

@idle0:
;	Idle means no key and nothing the pedal is holding.  A voice
;	still running its release looks idle here, which is right - the
;	note is over and the tail is worth less than the new note.
		LDA	valBenVKey0, X
		CMP	#$FF
		BNE	@next0

		LDA	valBenVHld0, X
		BEQ	@take

@next0:
		DEY
		BNE	@loop0

;	Every voice busy, so steal
		LDA	valBenTmp0
		CMP	#$FF
		BEQ	@none

		TAX

@take:
		LDY	valBenCurCh
		TXA
		STA	valBenVCur0, Y

		CLC
		RTS

@none:
		SEC
		RTS


;-----------------------------------------------------------
_benitoVExpr:
;-----------------------------------------------------------
	.if	DEF_EFF_EXPR
;	Apply the expression value in valBenBuf0 + 2 to sounding voice
;	.X.  Split out of the controller so a POLY channel can run it
;	over every voice it owns.

		LDA	valBenBuf0 + 2
		STA	valBenTmp3

		LDA	valBenVSus0, X
		JSR	_benitoScaleSus

		STA	valBenTmp2

		LDA	valBenVCsr0, X
		PHA

		LSR
		LSR
		LSR
		LSR

		CMP	valBenTmp2
		BCC	@nolift
		BEQ	@nolift

		PLA
		AND	#$0F
		STA	valBenTmp1

		LDA	valBenTmp2
		ASL
		ASL
		ASL
		ASL
		ORA	valBenTmp1

		STA	valBenVCsr0, X

		STA	valBenTmp3
		JSR	_benitoWrSIDSR

		RTS

@nolift:
		PLA

		RTS


;-----------------------------------------------------------
	.endif


;-----------------------------------------------------------
_benitoScaleSus:
;-----------------------------------------------------------
;	A is a sustain, valBenTmp3 a 0 to 127 controller value.  Returns
;
;		A = sustain * (value + 1) / 128
;
;	The + 1 is what hands the sustain back exactly at 127; a plain
;	/ 127 would round the top step down.  It can never round up.
;
;	X and Y survive.  valBenTmp0 and valBenTmp1 do not.

		AND	#$0F
		STA	valBenTmp0
		LDA	#$00
		STA	valBenTmp0 + 1
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		LDA	valBenTmp3
		AND	#$7F
		CLC
		ADC	#$01
		STA	valBenTmp1
		LDA	#$00
		STA	valBenTmp1 + 1
		STA	valBenTmp1 + 2
		STA	valBenTmp1 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp1

;	The product cannot pass 15 * 128, so >> 7 of two bytes does it
		LDA	$D778
		ASL
		LDA	$D779
		ROL

		RTS


;-----------------------------------------------------------
_benitoWrSIDSR:
;-----------------------------------------------------------
;	Write the byte in valBenTmp3 to voice X's sustain/release
;	register.  Like _benitoWrSIDFrq this goes through ptrBenitoB32
;	and leaves X alone.

		TXA
		ASL
		TAY

		LDA	valBenSBA0, Y
		STA	ptrBenitoB32
		LDA	valBenSBA0 + 1, Y
		STA	ptrBenitoB32 + 1

		LDY	#$06
		LDA	valBenTmp3
		STA	(ptrBenitoB32), Y

		RTS


;-----------------------------------------------------------
_benitoCalcBFrq:
;-----------------------------------------------------------
;	Seat a SID voice's base frequency from its note and the bend
;	standing on the channel that drives it.  .X is the voice; the
;	answer lands in valBenVBfqL0/H0.  .X survives, valBenTmp0 to
;	valBenTmp3 do not.
;
;	The offset is in 256ths of a semitone.  Whole semitones of it
;	just index the note table init already built, so only the
;	fraction costs a multiply:
;
;		bfrq = SFq[key + s] * (1 + frac[f])
;
;	Shifting the offset arithmetically floors it, which is what
;	leaves the fraction positive on a downward bend.

		LDA	valBenVKey0, X
		CMP	#$FF
		LBEQ	@exit

		LDA	valBenVNte0, X
		STA	valBenTmp0

;	The bend belongs to whichever channel drives this voice
		LDA	valBenVChn0, X
		ASL
		TAY

	.if	DEF_EFF_BEND
		LDA	valBenPBOf0, Y
		STA	valBenTmp1
		LDA	valBenPBOf0 + 1, Y
		STA	valBenTmp2
	.else
;	The glide below ADDS to this, so it has to start at zero
;	rather than at whatever the last call left behind.
		LDA	#$00
		STA	valBenTmp1
		STA	valBenTmp2
	.endif

;	And the glide rides on the bend.  Both are offsets in 256ths of
;	a semitone, so they add - which is the entire reason the bend
;	was put in these units.
	.if	DEF_EFF_PORTA
		CLC
		LDA	valBenTmp1
		ADC	valBenVPrL0, X
		STA	valBenTmp1
		LDA	valBenTmp2
		ADC	valBenVPrH0, X
		STA	valBenTmp2
	.endif

;	Sign extend the whole semitones before adding them to the key
		LDA	#$00
		BIT	valBenTmp2
		BPL	@sext0

		LDA	#$FF

@sext0:
		STA	valBenTmp2 + 1

		CLC
		LDA	valBenTmp0
		ADC	valBenTmp2
		STA	valBenTmp0
		LDA	#$00
		ADC	valBenTmp2 + 1
		STA	valBenTmp0 + 1

;	Clamp to the note table.  A bend wide enough to run off either
;	end simply stops travelling there.
		BEQ	@tsthi

		BMI	@clamplo

		LDA	#VAL_BEN_MAXMIDIN
		STA	valBenTmp0

		BRA	@got0

@clamplo:
		LDA	#$00
		STA	valBenTmp0

		BRA	@got0

@tsthi:
		LDA	valBenTmp0
		CMP	#(VAL_BEN_MAXMIDIN + 1)
		BCC	@got0

		LDA	#VAL_BEN_MAXMIDIN
		STA	valBenTmp0

@got0:
		LDA	valBenTmp0
		ASL
		TAY

		LDA	valBenSFq0, Y
		STA	valBenTmp2
		STA	valBenTmp3
		LDA	valBenSFq0 + 1, Y
		STA	valBenTmp2 + 1
		STA	valBenTmp3 + 1
		LDA	#$00
		STA	valBenTmp2 + 2
		STA	valBenTmp2 + 3

;	The table holds the amount ABOVE 1.0, so the product is the
;	delta on its own - one add rather than a second multiply.
		LDY	valBenTmp1
		LDA	valBenFrL0, Y
		STA	valBenTmp0
		LDA	valBenFrH0, Y
		STA	valBenTmp0 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp2, valBenTmp0

		CLC
		LDA	valBenTmp3
		ADC	$D77A
		STA	valBenTmp3
		LDA	valBenTmp3 + 1
		ADC	$D77B
		STA	valBenTmp3 + 1
		BCC	@round0

;	Ran off the top of the register - hold it there
		LDA	#$FF
		STA	valBenTmp3
		STA	valBenTmp3 + 1

		BRA	@store0

@round0:
;	Bit 15 of the product is the top of the discarded half
		LDA	$D779
		BPL	@store0

		INC	valBenTmp3
		BNE	@store0
		INC	valBenTmp3 + 1

@store0:
		LDA	valBenTmp3
		STA	valBenVBfqL0, X
		LDA	valBenTmp3 + 1
		STA	valBenVBfqH0, X

@exit:
		RTS


;-----------------------------------------------------------
_benitoVPrtStep:
;-----------------------------------------------------------
	.if	DEF_EFF_PORTA
;	Step SID voice .X's glide and rebuild its frequency if it moved.
;
;	The write happens HERE rather than being left to the vibrato,
;	because _benitoApplyVib returns without writing anything when the
;	channel has no depth - which is the usual case for a glide.
;
;	.X survives.

		LDY	valBenVChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@exit

		LDA	valBenVPrF0, X
		STA	valBenTmp0
		LDA	valBenVPrL0, X
		STA	valBenTmp0 + 1
		LDA	valBenVPrH0, X
		STA	valBenTmp0 + 2

		JSR	_benitoPrtStep
		BCC	@exit

		LDA	valBenTmp0
		STA	valBenVPrF0, X
		LDA	valBenTmp0 + 1
		STA	valBenVPrL0, X
		LDA	valBenTmp0 + 2
		STA	valBenVPrH0, X

		JSR	_benitoCalcBFrq

		LDA	valBenVBfqL0, X
		STA	valBenTmp3
		LDA	valBenVBfqH0, X
		STA	valBenTmp3 + 1

		JMP	_benitoWrSIDFrq

@exit:
	.endif
		RTS


;-----------------------------------------------------------
_benitoCalcSIDFreq:
;-----------------------------------------------------------
;	Calcuate frequency factor

;	Check if NTSC
;	Fsid arrives in Hz and the note table is in milliHz, so the
;	divisor is Fsid * 1000.  Two math unit passes rather than one
;	assembly time constant, because the clock is measured now.
		__BEN_MATH_MEM32_IMM32	valBenSIDCS, 1000

;	Take the product ASIDE before feeding it back in - writing
;	$D770 restarts the unit and would corrupt the very product
;	being copied
		LDA	$D778
		STA	valBenTmp1
		LDA	$D779
		STA	valBenTmp1 + 1
		LDA	$D77A
		STA	valBenTmp1 + 2
		LDA	$D77B
		STA	valBenTmp1 + 3

		LDA	#<(.loword(VAL_BEN_SIZSFQGN))
		STA	$D770
		LDA	#>(.loword(VAL_BEN_SIZSFQGN))
		STA	$D771
		LDA	#<(.hiword(VAL_BEN_SIZSFQGN))
		STA	$D772
		LDA	#>(.hiword(VAL_BEN_SIZSFQGN))
		STA	$D773

		LDA	valBenTmp1
		STA	$D774
		LDA	valBenTmp1 + 1
		STA	$D775
		LDA	valBenTmp1 + 2
		STA	$D776
		LDA	valBenTmp1 + 3
		STA	$D777

@waitsf:
		BIT	$D70F
		BMI	@waitsf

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
