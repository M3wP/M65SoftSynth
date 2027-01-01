;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Amy
;===========================================================
;
;The audio DMA device: four sample voices, their rates, their
;levels and their envelopes.
;
;NAMED FOR THE HARDWARE, like robbie and herbie, and not to
;be renamed to something functional.  Amy was an early Amiga
;codename, and the sample path is Amiga heritage throughout -
;VAL_BEN_CHVOLDEF was 64 because that is the Amiga nominal
;full volume, valBenDPan0 documents L, R, R, L hard panning
;as the thing the opposite-side volume was always used to
;fake, and VAL_BEN_DEFSKEY is 60 to suit the material.
;
;Cut out of benito.s, which was nine and a half thousand lines
;of every device at once.  What is here is everything only a
;sample voice reads - so a build that wants no DAC can one day
;drop this file and lose the RAM with the code, which is the
;half of it a define alone would not have saved.
;
;THE NAMES ARE STILL _benito AND valBenD.  Deliberately: the
;move is meant to be provable, and the proof is that the
;assembled program did not change size by a byte.  A rename
;across fourteen routines, twenty labels, delia.s, the tools
;and the docs would have hidden that.  It is a mechanical
;sweep and it can happen on its own.
;
;WHAT STAYED IN BENITO, and why:
;
;  valBenSinT0	the quarter sine.  The pan reads it here and
;		the LFO reads it there; it is arithmetic, not
;		device state.
;  valBenVol0	CC 7, and valBenPan0 CC 10.  Channel state.
;		The DAC is what answers them today - the OPL
;		reads valBenVol0 as well now.
;  valBenPSt0	the glide step table.  Shared by all three
;		devices; only _benitoDPrtStep is here.
;  valBenDrmD0	the DAC's drum map, and valBenDMBuf0 the channel
;		map staging.  Both are core despite the D.
;  the constants
;		VAL_BEN_M65RATEK, VAL_BEN_ADCTL_*, and the
;		sample depth bits are interleaved with the SID
;		and pitch ones at the top of benito.s.  They
;		assemble to nothing, so they cost a DAC-less
;		build nothing either, and moving them would
;		have made the size check meaningless.
;
;And what CANNOT come out: _benitoNoteOn, _benitoNoteOff and
;_benitoCCChange each branch three ways on device.  Cutting
;those branches is what the device flags are for, and it is
;where the real work of this split still is.
;
;===========================================================


;===========================================================
;State
;===========================================================

;Note on velocity, per DAC voice.
;
;The SID seats velocity into the sustain at note on and cannot
;raise it afterwards, because a SID sustain is a ceiling.  A
;sample channel has no such constraint - its level is a
;multiply, recomputed whenever anything moves - so velocity is
;kept here and folded in alongside volume and expression.
;
;$7F so that _benitoInitDACs, which sets a level before any
;note exists, does not seat silence.
valBenDVel0:
	.repeat	VAL_BEN_NUMDVCE
	.byte		$7F
	.endrepeat

;And where _benitoDACRate keeps its voice across the two note table
;lookups, because __BEN_LDNOTEFREQ indexes with .X and so eats it.
valBenDRVc:
	.byte		$00

	.if	DEF_EFF_PORTA
	.export	valBenDPrH0
valBenDPrF0:
	.res	VAL_BEN_NUMDVCE, $00
valBenDPrL0:
	.res	VAL_BEN_NUMDVCE, $00
valBenDPrH0:
	.res	VAL_BEN_NUMDVCE, $00
	.endif

;Which output each DAC channel is wired to, 0 = left, 1 = right.
;
;The hardware is L, L, R, R, measured on all four voices.  The Amiga
;convention would be L, R, R, L, and the "other side" volume at $D71C
;is how that gets corrected.  Keep this a table rather than arithmetic
;- the device config chunk is meant to set it.
;
;_benitoSetDACLvl picks which of the two gains goes to the channel's
;own register from this table, so a wrong entry sends the left gain
;right and the right gain left, on that channel and no other.
;
;This has now been wrong twice, and the reason is worth keeping.  A
;CORRECT table lands a panned channel in the same place whatever the
;wiring is - that is the property the design wants - and centre pan
;makes an INCORRECT one inaudible as well, the two gains being within
;a step of each other there.  All four channels power up centred.  So
;only a channel that actually pans reports on its own entry, and it
;reports on no other: run tools/mkpancheck.py, which walks all four.
;
;It also proves $D729 + channel * 16 is genuinely side dependent.  A
;fixed bus would make the correct table all zeroes, and channel 3
;would have been mirrored too.  It was not.
valBenDSid0:
	.byte	$00, $00, $01, $01

;Pan each DAC channel powers up with, 0 left, 64 centre, 127 right.
;
;Centre is the General MIDI default and makes the wiring invisible -
;which is exactly why a wrong wiring table sat above this for as long
;as it did.  For Amiga style hard panning - L, R, R, L, which is what
;the "other side" volume was always used to fake - make this
;
;These are pan positions, not wiring, so they do not change when the
;table above does.
;
;	.byte	$00, $7F, $7F, $00
;
;The device config chunk is meant to own this eventually.
valBenDPan0:
	.byte	$40, $40, $40, $40

;The sample voice envelope, per DAC channel.
;
;ph is the phase.  Only ATK and REL are stepped - IDLE and HELD cost a
;compare and nothing else, and flgBenEnv says whether any voice is in
;one of the two moving phases at all.
	.if	DEF_EFF_DACENV
	.export	valBenDEPh0
	.export	valBenDEnvH0
valBenDEPh0:
	.byte	$00, $00, $00, $00

;Current gain, 8.8.  The high byte is what multiplies the level.
valBenDEnvL0:
	.byte	$00, $00, $00, $00

valBenDEnvH0:
	.byte	$00, $00, $00, $00
	.endif

	.export	valBenDChn0

;The level chain's answer, cached.  Volume, velocity, expression and the
;constant power pan split are four multiplies and two table lookups, and
;none of them change on a modulation tick - only the envelope does.  So
;the pair is computed when something actually moves it and the tick does
;two multiplies against this instead of the whole chain.
;
;o is the channel's own side, at $D729 + channel * 16; x the opposite
;side, at $D71C + channel.
valBenDLvO0:
	.byte	$00, $00, $00, $00

valBenDLvX0:
	.byte	$00, $00, $00, $00

;Set while any sample voice is rising or fading.  Without it the walk in
;benitoModulate would have to run whenever a wheel was up and never
;otherwise, which is the wrong condition for an envelope.
	.if	DEF_EFF_DACENV
flgBenEnv:
	.byte		$00
	.endif

;Envelope step per modulation tick, 8.8, indexed by the controller value
;the channel holds - which is already value >> 3, so it indexes directly
;and the SID and the sample voices share one stored byte.
;
;Geometric, modelled at VAL_DEL_MODHZ = 250:
;
;	 0	   4ms	 4	  26ms	 8	 126ms	12	 613ms
;	 1	   8ms	 5	  39ms	 9	 188ms	13	 909ms
;	 2	  12ms	 6	  57ms	10	 279ms	14	1355ms
;	 3	  18ms	 7	  85ms	11	 413ms	15	2001ms
;
;Entry 0 crosses the range in a single tick, so a channel told zero
;behaves exactly as one never told at all.
	.if	DEF_EFF_DACENV
valBenESt0:
	.word	$7F00, $3F80, $2ACE, $1CDB, $1373, $0D1D, $08D7, $05F5
	.word	$0404, $02B5, $01D3, $013B, $00D4, $008F, $0060, $0041
	.endif

;Audio DMA voice state.  Same split as the SID voices above.
;
;valBenDKey0 is not read yet - a DAC note off stops the channel without
;matching the key, the way it always has - but it is what a proper
;match would need.
valBenDChn0:
	.repeat	VAL_BEN_NUMDVCE
	.byte		$FF
	.endrepeat

	.export	valBenDKey0
valBenDKey0:
	.repeat	VAL_BEN_NUMDVCE
	.byte		$FF
	.endrepeat

;What a live rate is rebuilt from: the rate the note started on, 24
;bits of it, and the note it started on.
;
;Kept rather than recalculated because _benitoCalcSmpRate works from
;the patch record, and by the time a bend arrives the record is no
;longer in hand - a program change may have moved it somewhere else
;entirely.  Keeping the answer costs twenty bytes and removes the
;reason sample channels did not follow the bend.
;
;$FF in the base note means nothing is sounding on that voice, so a
;bend arriving between notes has nothing to rebuild.
valBenDRat0:
	.repeat	VAL_BEN_NUMDVCE
	.dword		$00000000
	.endrepeat

valBenDBas0:
	.repeat	VAL_BEN_NUMDVCE
	.byte		$FF
	.endrepeat


;Exported so the label file names it.  Nothing in the program
;needs that - it is for reading the loader's work back from
;outside: sample N's psmp is at +25N+21 and its ssiz at +25N+17,
;which is how the chunk alignment gets checked without ears.
	.export	recBenSPc0

recBenSPc0:
	.repeat	32 * .sizeof(BEN_SPCH_REF)
	.byte		$00
	.endrepeat

idxBenSPc0:
	.repeat	32, I
	.word		recBenSPc0 + ( .sizeof(BEN_SPCH_REF) * I )
	.endrepeat



;===========================================================
;Sample voices
;===========================================================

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
_benitoSmpParams:
;-----------------------------------------------------------
;	sandy's parameter block from the sample patch at
;	ptrBenitoA32 + 2, all but the control byte, after
;	_benitoCalcSmpCtrl.  .X survives.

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
		BNE	@exit0

		ASL	valSndPLStrt
		ROL	valSndPLStrt + 1
		ROL	valSndPLStrt + 2
		ROL	valSndPLStrt + 3

		ASL	valSndPLLen
		ROL	valSndPLLen + 1
		ROL	valSndPLLen + 2
		ROL	valSndPLLen + 3

@exit0:
		RTS


;-----------------------------------------------------------
_benitoSmpLive:
;-----------------------------------------------------------
;	The sample head at ptrBenitoA32, just taken, given to each
;	voice sounding its data: a PATCH of a loop heard as it plays.
;	The block is built as a note on builds it, and sandyLoop
;	finds the voices.
;
;	From the loader.  The tick is held off for it, as the block
;	and ptrBenitoA32 + 2 are the note on's too.

		PHP
		SEI

		LDA	ptrBenitoA32 + 2
		PHA
		LDA	ptrBenitoA32 + 3
		PHA
		LDA	ptrBenitoA32
		STA	ptrBenitoA32 + 2
		LDA	ptrBenitoA32 + 1
		STA	ptrBenitoA32 + 3

		JSR	_benitoCalcSmpCtrl
		BCS	@exit0
		JSR	_benitoSmpParams

		LDX	#$00
@voice0:
	.if	DEF_EFF_LOOPSUP
;	The pedal down on the voice's channel keeps it from looping,
;	as at its note on.
		LDA	#$00
		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@ctl0
		LDA	flgBenSupp0, Y
@ctl0:
		TAY
		LDA	valBenSmpCtl
		CPY	#$00
		BEQ	@ctl1
		AND	#(VAL_BEN_ADCTL_LOOP ^ $FF)
@ctl1:
	.else
		LDA	valBenSmpCtl
	.endif
		STA	valSndPCtl

		JSR	sandyLoop

		INX
		CPX	#VAL_BEN_NUMDVCE
		BNE	@voice0

@exit0:
		PLA
		STA	ptrBenitoA32 + 3
		PLA
		STA	ptrBenitoA32 + 2
		PLP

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

;	A PERKEY channel is a drum channel: the note picks the patch, it
;	does not transpose it.  A ratio of exactly 1.0, so the sample
;	plays at its own rate and the patch's root key goes unused.
		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BEQ	@transp

;	Unless the drum map gives the key a note: then from the root
;	key, as a melodic note plays.
		LDA	valBenPKNt
		CMP	#$FF
		BNE	@transp

		LDA	#$00
		STA	valBenTmp2
		STA	valBenTmp2 + 1
		STA	valBenTmp2 + 3
		LDA	#$01
		STA	valBenTmp2 + 2

		JMP	@rate

@transp:
;	NF[note]
		LDA	valBenNote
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

@rate:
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
_benitoDACKeep:
;-----------------------------------------------------------
;	Remember what voice valBenCurDV's rate was built from, so a
;	bend arriving later can rebuild it without the patch record.
;
;	Called at note on AFTER _benitoCalcSmpRate, because the
;	sixteen bit doubling that routine ends with is part of the
;	number the hardware gets and so part of what a ratio scales.
;
;	.X survives.

		PHX

		LDA	valBenCurDV
		ASL
		ASL
		TAY

		LDA	valBenTmp3
		STA	valBenDRat0, Y
		LDA	valBenTmp3 + 1
		STA	valBenDRat0 + 1, Y
		LDA	valBenTmp3 + 2
		STA	valBenDRat0 + 2, Y

		LDX	valBenCurDV

		LDA	valBenBuf0 + 1
		STA	valBenDKey0, X
		LDA	valBenNote
		STA	valBenDBas0, X

		PLX

		RTS


;-----------------------------------------------------------
_benitoDACRate:
;-----------------------------------------------------------
;	Rebuild audio DMA voice .X's playback rate from the pitch
;	offset standing on the channel that drives it, and write it
;	to $D724 - $D726.
;
;		rate = rate0 * NF[base + s] / NF[base] * (1 + Fr[f])
;
;	rate0 and base were kept at note on by _benitoDACKeep.  The
;	offset is in 256ths of a semitone, exactly as the SID uses
;	it: the whole semitones index the note table, so only the
;	fraction is a multiply, and shifting the offset arithmetically
;	floors it so the fraction stays positive on a downward bend.
;
;	Nothing here reads the patch record.  That is the whole point
;	- see the comment on valBenDRat0.
;
;	.X survives.  valBenTmp0 to valBenTmp3 do not.

		STX	valBenDRVc

		LDA	valBenDBas0, X
		CMP	#$FF
		LBEQ	@exit

		STA	valBenTmp1 + 2

		LDY	valBenDChn0, X
		CPY	#$FF
		LBEQ	@exit

		TYA
		ASL
		TAY

	.if	DEF_EFF_BEND
		LDA	valBenPBOf0, Y
		STA	valBenTmp1
		LDA	valBenPBOf0 + 1, Y
		STA	valBenTmp1 + 1
	.else
;	The glide and the swing ADD to this, so it starts at zero.
		LDA	#$00
		STA	valBenTmp1
		STA	valBenTmp1 + 1
	.endif

;	The glide, which the comment below has been promising since the
;	vibrato went in.  A non zero one also takes the @off0 fast path
;	out of play by itself, which is exactly right - there IS
;	something standing on the channel now.
	.if	DEF_EFF_PORTA
		CLC
		LDA	valBenTmp1
		ADC	valBenDPrL0, X
		STA	valBenTmp1
		LDA	valBenTmp1 + 1
		ADC	valBenDPrH0, X
		STA	valBenTmp1 + 1
	.endif

;	The vibrato rides on top of the bend.  Both are offsets in
;	256ths of a semitone, so they add, and one call then carries
;	whatever combination happens to be standing - which is the
;	reason for putting the bend in these units in the first
;	place.  Portamento will arrive the same way.
	.if	DEF_EFF_VIB
		LDA	valBenMDep0, Y
		ORA	valBenMDep0 + 1, Y
		BEQ	@off0

		JSR	_benitoDACSwing
	.endif

@off0:
;	Nothing standing on the channel, so the rate is the one the
;	note started on and no arithmetic is worth doing to arrive
;	back at it.  This is the usual case: no wheel, no bend - and
;	with no pitch effect built in at all it is the ONLY case, so
;	the whole bend path below comes out with the test.
	.if	DEF_EFF_PITCH
		LDA	valBenTmp1
		ORA	valBenTmp1 + 1
		BNE	@bend0
	.endif

		TXA
		ASL
		ASL
		TAY

		LDA	valBenDRat0, Y
		STA	valBenTmp3
		LDA	valBenDRat0 + 1, Y
		STA	valBenTmp3 + 1
		LDA	valBenDRat0 + 2, Y
		STA	valBenTmp3 + 2

		JMP	@write

	.if	DEF_EFF_PITCH
@bend0:
;	Sign extend the whole semitones before adding them to the
;	base note
		LDA	#$00
		BIT	valBenTmp1 + 1
		BPL	@sext0

		LDA	#$FF

@sext0:
		STA	valBenTmp1 + 3

		CLC
		LDA	valBenTmp1 + 2
		ADC	valBenTmp1 + 1
		STA	valBenTmp0
		LDA	#$00
		ADC	valBenTmp1 + 3
		STA	valBenTmp0 + 1

;	Clamp to the note table.  A bend wide enough to run off
;	either end simply stops travelling there, as it does on the
;	SID.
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
;	NF[base + s] over NF[base], as the 16.16 window of the 32.32
;	quotient.  Both are milliHz, so the ratio is dimensionless
;	and the sample rate never enters into it.
		LDA	valBenTmp0
		__BEN_LDNOTEFREQ	valBenTmp0

		LDA	valBenTmp1 + 2
		__BEN_LDNOTEFREQ	valBenTmp2

;	The macro indexes with .X, so the voice has to come back
;	before anything below builds a register offset out of it
		LDX	valBenDRVc

		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp2

		LDA	$D76A
		STA	valBenTmp2
		LDA	$D76B
		STA	valBenTmp2 + 1
		LDA	$D76C
		STA	valBenTmp2 + 2
		LDA	$D76D
		STA	valBenTmp2 + 3

;	The fraction of a semitone, folded into the ratio rather than
;	applied to the rate afterwards - one saturation test instead
;	of two, and the ratio has the headroom for it.
		LDY	valBenTmp1
		BEQ	@rate0

		LDA	valBenFrL0, Y
		STA	valBenTmp0
		LDA	valBenFrH0, Y
		STA	valBenTmp0 + 1
		LDA	#$00
		STA	valBenTmp0 + 2
		STA	valBenTmp0 + 3

		__BEN_MATH_MEM32_MEM32	valBenTmp2, valBenTmp0

;	The table holds the amount ABOVE 1.0, so the product is the
;	delta on its own - one add rather than a second multiply.
;	Ratio is 16.16 and the table is 0.16, so the delta as 16.16
;	is bytes 2 to 5.
		CLC
		LDA	valBenTmp2
		ADC	$D77A
		STA	valBenTmp2
		LDA	valBenTmp2 + 1
		ADC	$D77B
		STA	valBenTmp2 + 1
		LDA	valBenTmp2 + 2
		ADC	$D77C
		STA	valBenTmp2 + 2
		LDA	valBenTmp2 + 3
		ADC	$D77D
		STA	valBenTmp2 + 3

@rate0:
		TXA
		ASL
		ASL
		TAY

		LDA	valBenDRat0, Y
		STA	valBenTmp0
		LDA	valBenDRat0 + 1, Y
		STA	valBenTmp0 + 1
		LDA	valBenDRat0 + 2, Y
		STA	valBenTmp0 + 2
		LDA	#$00
		STA	valBenTmp0 + 3

;	rate0 is an integer and the ratio is 16.16, so the product is
;	rate * 2^16 - take bytes 2 to 4, and anything above them
;	means the bend ran off the top.
		__BEN_MATH_MEM32_MEM32	valBenTmp0, valBenTmp2

		LDA	$D77D
		ORA	$D77E
		ORA	$D77F
		BNE	@sat

		LDA	$D77A
		STA	valBenTmp3
		LDA	$D77B
		STA	valBenTmp3 + 1
		LDA	$D77C
		STA	valBenTmp3 + 2

;	Round rather than truncate, for the same reason the note on
;	rate does: an LSB is worth the most cents when the rate is
;	small.  Carrying out of byte 2 means it wrapped.
		LDA	$D779
		BPL	@write

		INC	valBenTmp3
		BNE	@write
		INC	valBenTmp3 + 1
		BNE	@write
		INC	valBenTmp3 + 2
		BNE	@write

@sat:
		LDA	#$FF
		STA	valBenTmp3
		STA	valBenTmp3 + 1
		STA	valBenTmp3 + 2
	.endif

@write:
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	valBenTmp3
		STA	$D724, Y
		LDA	valBenTmp3 + 1
		STA	$D725, Y
		LDA	valBenTmp3 + 2
		STA	$D726, Y

@exit:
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
;	The power on level and pan belong to whichever channel drives
;	the voice, so an unclaimed voice gets nothing seeded at all.
		LDA	valBenDChn0, X
		CMP	#$FF
		BEQ	@next0

		TAY

		LDA	#VAL_BEN_CHVOLDEF
		STA	valBenVol0, Y

	.if	DEF_EFF_PAN
		LDA	valBenDPan0, X
		STA	valBenPan0, Y
	.endif

		TXA
		JSR	_benitoSetDACLvl

@next0:
		INX
		CPX	#VAL_BEN_NUMDVCE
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
;	A CONSTANT POWER pan through valBenSinT0: the two sides are
;	sin and cos of the pan rather than a linear split, so centre
;	sits about 3dB below a hard pan and the sum of the SQUARES is
;	what stays constant.  A linear crossfade - which this said it
;	was, and which is what the code did before the table - dips
;	6dB as it crosses the middle, and that dip is audible on a
;	sweep.  Part 9 of tools/mkpancheck.py is the check.
;
;	The channel's own side goes to $D729 + channel * 16 and the
;	opposite side to $D71C + channel.  Which is which comes from
;	valBenDSid0, and nothing else in the engine knows.

		PHX
		PHY

		TAX

;	The level and the pan belong to the MIDI channel driving this
;	voice, not to the voice itself
		LDY	valBenDChn0, X

		LDA	valBenVol0, Y
		AND	#$7F
		STA	valBenTmp0

;	Velocity and expression scale the channel volume before the
;	pan splits it, so all three multiply rather than one of them
;	winning.  _benitoDACGain is (valBenTmp0 * .A) >> 7 and
;	touches neither index register, so .X stays the voice and
;	.Y the channel across both.
		LDA	valBenDVel0, X
		JSR	_benitoDACGain
		STA	valBenTmp0

	.if	DEF_EFF_EXPR
		LDA	valBenExpr0, Y
		AND	#$7F
		JSR	_benitoDACGain
		STA	valBenTmp0
	.endif

	.if	DEF_EFF_PAN
		LDA	valBenPan0, Y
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
	.else
;	No pan, so the voice sits centre - which on hardware wired
;	L, L, R, R is the same level to both sides, and neither the
;	sin/cos split nor valBenDSid0 has anything to decide.
		LDA	valBenTmp0
		STA	valBenTmp3
		STA	valBenTmp3 + 1
	.endif

@write:
;	Keep the answer.  Nothing above changes on a modulation tick -
;	only the envelope does - so this is what the tick scales.
		LDA	valBenTmp3
		STA	valBenDLvO0, X

		LDA	valBenTmp3 + 1
		STA	valBenDLvX0, X

		JSR	_benitoDACEnvApply

		PLY
		PLX

		RTS


;-----------------------------------------------------------
_benitoDACEnvApply:
;-----------------------------------------------------------
;	Write voice X's cached level pair to the hardware, scaled by
;	its envelope.
;
;	Only a RISING, FADING or PENDING voice pays the two
;	multiplies.  Idle and held write the pair straight through, so
;	a synth using no envelope is exactly as expensive as before
;	and loses nothing to a gain of 127/128 either.

;	Pending scales too, and at a gain of zero: it is what holds a
;	note that has been asked for but has not started at silence
;	until it does.
;
;	.X survives.  valBenTmp0 and valBenTmp2 do not.

	.if	DEF_EFF_DACENV
		LDA	valBenDEPh0, X
		CMP	#VAL_BEN_ENVP_ATK
		BCS	@scale
	.endif

		LDA	valBenDLvO0, X
		STA	valBenTmp2
		LDA	valBenDLvX0, X
		STA	valBenTmp2 + 1

	.if	DEF_EFF_DACENV
		BRA	@write

@scale:
		LDA	valBenDLvO0, X
		STA	valBenTmp0
		LDA	valBenDEnvH0, X
		JSR	_benitoDACGain
		STA	valBenTmp2

		LDA	valBenDLvX0, X
		STA	valBenTmp0
		LDA	valBenDEnvH0, X
		JSR	_benitoDACGain
		STA	valBenTmp2 + 1
	.endif

@write:
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	valBenTmp2
		STA	$D729, Y

		LDA	valBenTmp2 + 1
		STA	$D71C, X

		RTS


;-----------------------------------------------------------
_benitoDACEnvStp:
;-----------------------------------------------------------
	.if	DEF_EFF_DACENV
;	.A is a controller value - $FF, or the 0 to 15 the CC handler
;	already scaled it to.  Returns its per tick step as a word in
;	valBenTmp0.  .X and .Y survive.

		PHY

		CMP	#$FF
		BEQ	@instant

		ASL
		TAY

		LDA	valBenESt0, Y
		STA	valBenTmp0
		LDA	valBenESt0 + 1, Y
		STA	valBenTmp0 + 1

		PLY
		RTS

@instant:
		LDA	#<VAL_BEN_ENVFULL
		STA	valBenTmp0
		LDA	#>VAL_BEN_ENVFULL
		STA	valBenTmp0 + 1

		PLY
		RTS


;-----------------------------------------------------------
_benitoDACEnvOn:
;-----------------------------------------------------------
;	Seat voice X's envelope at note on, from the attack standing on
;	the channel that drives it.
;
;	The envelope does NOT start here - it is seated PENDING and the
;	modulation walk promotes it when the voice actually sounds.
;
;	$FF means the channel was never told and zero means it was told
;	"instant".  Both come to the same thing - full level from the
;	first sample, which is what this did before there was an
;	envelope at all - and that equivalence is what stops this
;	changing how any existing bank sounds.
;
;	.X survives.

		PHY

		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@instant

		LDA	valBenAtk0, Y
		CMP	#$FF
		BEQ	@instant
		CMP	#$00
		BEQ	@instant

		LDA	#$00
		STA	valBenDEnvL0, X
		STA	valBenDEnvH0, X

;	The gate down first, and this is the whole reason the pending
;	phase exists.  sandyStart no longer starts the voice - it raises
;	flgSndPend0 and sandyPoll begins the sample on the next pass of
;	the main loop - so a clock started HERE would be running before
;	there was any sound to apply it to.
;
;	sandyStart does clear the gate, through sandyStop, but it is
;	called well after this and the two are not adjacent.  In Delia
;	the modulation tick is an interrupt and the note on is not, so
;	a walk landing in between would find the gate of the note this
;	one is REPLACING still up, and promote a note that has not
;	begun.  Cleared before the phase is seated, so the worst an
;	interrupt in the middle can see is the old phase with the gate
;	down - a state nothing acts on.
		LDA	#$00
		STA	flgSndGate0, X

		LDA	#VAL_BEN_ENVP_PEND
		STA	valBenDEPh0, X

		LDA	#$FF
		STA	flgBenEnv

		PLY
		RTS

@instant:
		LDA	#$00
		STA	valBenDEnvL0, X

		LDA	#VAL_BEN_ENVMAX
		STA	valBenDEnvH0, X

		LDA	#VAL_BEN_ENVP_HELD
		STA	valBenDEPh0, X

		PLY
		JMP	_benitoEnvCheck


;-----------------------------------------------------------
_benitoDACEnvStep:
;-----------------------------------------------------------
;	Advance voice X's envelope by one modulation tick, and write
;	the level if it moved.
;
;	Called at VAL_DEL_MODHZ for every sounding sample voice, so the
;	common case has to be cheap: a load, one compare and a branch
;	for a voice that is neither rising nor fading.
;
;	It is also where a PENDING voice is promoted, because the walk
;	is the one thing that already visits every sample voice on
;	every tick.
;
;	The step is looked up live rather than cached per voice, so a
;	controller moved during a long fade takes effect on that fade.
;
;	.X survives.

		LDA	valBenDEPh0, X
		CMP	#VAL_BEN_ENVP_ATK
		BCS	@moving

;	IDLE or HELD, which is most voices most of the time.
		RTS

@moving:
;	BCS left the flags alone, so this still answers the compare
;	above.
		BEQ	@attack

		CMP	#VAL_BEN_ENVP_REL
		BEQ	@release

;	PEND.  The note was asked for but sandyPoll has not started the
;	voice yet, so nothing steps and the gain stays at zero.
;
;	flgSndGate0 is set by _sandyBegin at the end of the hardware
;	setup, on both the streaming and the resident path, which is
;	exactly the moment sound begins.
;
;	This is the promotion point for EVERY per note clock, not just
;	this one - portamento wants the same signal at the same place,
;	which is why it is here rather than folded into the attack.
		LDA	flgSndGate0, X
		BNE	@promote

		RTS

@promote:
		LDA	#VAL_BEN_ENVP_ATK
		STA	valBenDEPh0, X

;	And fall into the attack, so the first step lands on the very
;	tick that saw the voice start rather than the one after it.

@attack:
		PHY
		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@top
		LDA	valBenAtk0, Y
		PLY

		JSR	_benitoDACEnvStp

		CLC
		LDA	valBenDEnvL0, X
		ADC	valBenTmp0
		STA	valBenDEnvL0, X
		LDA	valBenDEnvH0, X
		ADC	valBenTmp0 + 1
		STA	valBenDEnvH0, X

		CMP	#VAL_BEN_ENVMAX
		BCC	@level

;	Topped out.  Held costs nothing from here on.
		LDA	#$00
		STA	valBenDEnvL0, X
		LDA	#VAL_BEN_ENVMAX
		STA	valBenDEnvH0, X
		LDA	#VAL_BEN_ENVP_HELD
		STA	valBenDEPh0, X

		JSR	_benitoEnvCheck

		JMP	_benitoDACEnvApply

@top:
		PLY

		LDA	#$00
		STA	valBenDEnvL0, X
		LDA	#VAL_BEN_ENVMAX
		STA	valBenDEnvH0, X
		LDA	#VAL_BEN_ENVP_HELD
		STA	valBenDEPh0, X

		JSR	_benitoEnvCheck

		JMP	_benitoDACEnvApply

@release:
		PHY
		LDY	valBenDChn0, X
		CPY	#$FF
		BEQ	@done
		LDA	valBenRel0, Y
		PLY

		JSR	_benitoDACEnvStp

		SEC
		LDA	valBenDEnvL0, X
		SBC	valBenTmp0
		STA	valBenDEnvL0, X
		LDA	valBenDEnvH0, X
		SBC	valBenTmp0 + 1
		STA	valBenDEnvH0, X

		BCS	@level

@fin:
;	Faded out, and only NOW does the voice actually stop.  It kept
;	streaming and kept following the bend the whole way down.
		LDA	#$00
		STA	valBenDEnvL0, X
		STA	valBenDEnvH0, X
		STA	valBenDEPh0, X

		JSR	sandyStop

		LDA	#$FF
		STA	valBenDKey0, X
		STA	valBenDBas0, X

		JMP	_benitoEnvCheck

@done:
		PLY
		BRA	@fin

@level:
		JMP	_benitoDACEnvApply


;-----------------------------------------------------------
_benitoEnvCheck:
;-----------------------------------------------------------
;	Recompute flgBenEnv from the four sample voices.  Anything at
;	ATK or above counts: the two moving phases because they step,
;	and PEND because the walk is what promotes it - clear the flag
;	on a pending voice and it would wait for a tick that never
;	comes.
;
;	.A, .X and .Y survive.

		PHA
		PHX

		LDA	#$00
		STA	flgBenEnv

		LDX	#(VAL_BEN_NUMDVCE - 1)
@loop0:
		LDA	valBenDEPh0, X
		CMP	#VAL_BEN_ENVP_ATK
		BCS	@set

		DEX
		BPL	@loop0

		BRA	@done

@set:
		LDA	#$FF
		STA	flgBenEnv

@done:
		PLX
		PLA

		RTS


	.endif


;-----------------------------------------------------------
_benitoDPrtStep:
;-----------------------------------------------------------
	.if	DEF_EFF_PORTA
;	Step sample voice .X's glide and rebuild its rate if it moved.
;
;	.X survives.

		LDY	valBenDChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@exit

		LDA	valBenDPrF0, X
		STA	valBenTmp0
		LDA	valBenDPrL0, X
		STA	valBenTmp0 + 1
		LDA	valBenDPrH0, X
		STA	valBenTmp0 + 2

		JSR	_benitoPrtStep
		BCC	@exit

		LDA	valBenTmp0
		STA	valBenDPrF0, X
		LDA	valBenTmp0 + 1
		STA	valBenDPrL0, X
		LDA	valBenTmp0 + 2
		STA	valBenDPrH0, X

		JMP	_benitoDACRate

@exit:
	.endif
		RTS
