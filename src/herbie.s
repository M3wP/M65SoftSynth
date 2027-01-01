;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Herbie
;===========================================================
;
;The OPL2 device.  Nine melodic voices, thirty two patches out
;of the bank, rhythm mode's five drums, and the chip globals.
;
;NAMED FOR THE HARDWARE, like amy and robbie, and not to be
;renamed to something functional.  Herbie Hancock, for the
;Yamaha FM chip.
;
;It began as a measurement rig - one channel, one hard coded
;patch, one note at a time - and the header said so for far
;longer than it was true.  What is here now:
;
;  voices	nine, allocated MONO or POLY through
;		_herbieAllocVoice.  Round robin from
;		valBenVCur0, which is the SID's cursor as well
;		- a channel has exactly one device, so the two
;		can never want it at once.
;  patches	recBenOPc0, thirty two of them, because
;		benitoAcceptPBPage masks the index to $1F.
;		herbieProgram and _herbieOper write the pair of
;		operators from the record.
;  rhythm	BD, SD, HH, TOM and TC on the $BD triggers.
;		FIVE DRUMS BUT THREE PITCHES - SD and HH share
;		channel 7, TOM and TC channel 8.  That is the
;		chip, not a simplification.
;  level	_herbieAtten and _herbieChanAtt sum velocity,
;		CC 11 and CC 7 in the log domain, so the three
;		attenuations add and the CNT rule is applied
;		once.  Drums hear them too.
;  pitch	bend, portamento and vibrato all arrive as one
;		signed offset in 256ths of a semitone - the
;		same valBenPBOf0 the SID and the DAC use - and
;		_herbieVPitch interpolates the F-number across
;		it.  No per-voice pitch state of herbie's own.
;
;THE QUESTION IT WAS BUILT TO ASK HAS AN ANSWER.  The F-number
;table scales with the chip's sample rate, and nothing
;established what this core clocks its OPL from; 3.579545MHz is
;what an AdLib CARD used, not a promise this machine makes.
;The timers that would have measured it silently are not
;implemented, confirmed on hardware, so it was heard instead -
;this chip beaten against the DAC's calibrated sine, which is
;exact at A4 and A3.
;
;	fs = 49,124Hz, measured 2026-09-05
;
;NOT the AdLib card's 49,715.9Hz, which is 20.8 cents out.  Had
;the assumed table shipped, every FM note would have sounded a
;fifth of a semitone flat against the SIDs and the samples.
;doc/OPL.md:561 has the measurement and the arithmetic; the
;table below is anchored on it, A=440 at MIDI 69, and the range
;is MIDI 19 to 114.
;
;WHAT IS STILL NOT HERE, and will not be:
;
;  the chip's own LFOs.  Neither has a rate control at all -
;  tremolo is fixed at 3.7Hz and vibrato at 6.1Hz, each has a
;  single depth BIT, and both bits are chip GLOBAL.  A
;  controller aimed at them would reach four discrete states
;  and would move every channel on the chip at once.  The
;  engine's own vibrato is continuous, per channel, and runs at
;  the 250Hz modulation clock, so the AM and VIB switches stay
;  PATCH data - a character choice, not a controller.
;  doc/OPL.md:270.
;
;  OPL3.  This is an OPL2 and the extra registers are not
;  there; the SBI import reports the OPL3 bits it is dropping
;  rather than pretending they applied.
;
;See doc/OPL.md for the design and doc/OPLDESIGNER.md for what
;the patch editor exposes.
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
;has always used.  valHrbNte0 is the note its pitch is built from: the
;patch's fixed note, else the drum map's, else the key.
	.export	valHrbKey0
	.export	valHrbGate0
	.export	valHrbVce

valHrbKey0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$FF
	.endrepeat

valHrbNte0:
	.res	VAL_BEN_NUMOVCE, $00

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

;Which MIDI channel OWNS each voice, $FF for none.  Written by
;_benitoBindVoices once per bank load, not at note on.
;
;This is valBenVChn0's opposite number and carries exactly its
;meaning: the static binding from the map.  valHrbKey0 is the other
;half - the dynamic "is this voice sounding" - and the two must not
;be conflated, which they were until POLY needed them apart.
;
;A POLY channel owns several voices before any of them sounds, and
;the allocator has to know which are its to choose between.  A
;controller has to reach all of them.  Neither is answerable from a
;field that only fills in at note on.
	.export	valHrbChn0

valHrbChn0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$FF
	.endrepeat

;The note's velocity, kept because the carrier's total level is
;rebuilt from patch, controllers AND velocity together - so a
;controller arriving later has to be able to put the velocity back.
valHrbVel0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$7F
	.endrepeat

;The patch bytes the controllers and velocity reach, per voice, AS
;PROGRAMMED - the chip cannot be read back, so this is the only
;place the unmodified value survives.
;
;It holds the PATCH's value and never the modified one.  That is
;what makes every controller absolute against the patch instead of
;relative to whatever the last one left, and it is the difference
;between two controllers on one register composing and drifting.
;
;Five bytes rather than all eleven, because these are all the
;controllers reach: modulator $40 is brightness, carrier $40 is
;loudness, carrier $60 and $80 are the envelope, and $C0 carries
;feedback and the connection bit.  MULT, the waveforms, the key
;scaling and the modulator's own envelope are patch only and are
;written once and left alone.
valHrbPMTL0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$3F
	.endrepeat

valHrbPCTL0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$00
	.endrepeat

valHrbPCAD0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$00
	.endrepeat

valHrbPCSR0:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$00
	.endrepeat

valHrbPC00:
	.repeat	VAL_BEN_NUMOVCE
	.byte		$F0
	.endrepeat

;The portamento offset each voice is carrying, in 256ths of a
;semitone with a fraction below that - so [F, L, H] is a signed 24
;bit number and _herbieVAdj takes the top two bytes of it.
;
;Laid out as three arrays rather than one of three byte entries,
;because that is how the SID's and the DAC's are laid out and one
;one .X then serves all three.
;
;It runs from old - new toward ZERO, so the pitch heard on the tick
;a legato note arrives is still the note that was already sounding
;and the movement starts from there.
	.if	DEF_EFF_PORTA
valHrbPrF0:
	.res	VAL_BEN_NUMOVCE, $00
valHrbPrL0:
	.res	VAL_BEN_NUMOVCE, $00
valHrbPrH0:
	.res	VAL_BEN_NUMOVCE, $00
	.endif

;Held past its note off by the sustain pedal.  The key is cleared
;either way, because the note is logically over and a new one may
;take the voice - this is what remembers something is still
;sounding.  Exactly valBenVHld0's job on the SID side.
valHrbHld0:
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

;What _herbieVApply is building.  All five are assembled before any
;of them is written, so a clamp or a branch part way through cannot
;leave the chip holding half an update.
valHrbApM4:
	.byte		$00
valHrbApC4:
	.byte		$00
valHrbApC6:
	.byte		$00
valHrbApC8:
	.byte		$00
valHrbApC0:
	.byte		$00

;Velocity as an attenuation in TL steps, 0 to 63.
valHrbAtt:
	.byte		$00

;Velocity to total level, indexed by velocity >> 2.
;
;Amplitude roughly proportional to (v/127) ** 1.5, which puts 100 at
;3dB down and 15 at 28dB - against 9.75 and 42 for the straight line
;this replaced.  The entry for each bucket is taken at v = i * 4 + 3,
;so the last one is velocity 127 and is exactly nought.
;
;It bottoms out at 63 rather than running to silence, because 63 IS
;the field - 47dB down is as quiet as an operator goes.
valHrbVelT:
	.byte		63, 50, 42, 37, 33, 30, 27, 24
	.byte		22, 21, 19, 17, 16, 15, 13, 12
	.byte		11, 10, 9, 8, 7, 7, 6, 5
	.byte		4, 4, 3, 2, 2, 1, 1, 0

;Scratch.  A WORD, because herbieProgram keeps the two operator
;offsets in it - it always did, and this was declared as one byte,
;so valHrbTmp + 1 was the low byte of valHrbAdj below.
;
;Programming a patch therefore stomped the pitch offset, and got
;away with it because herbieVoiceOn calls _herbieVPitch straight
;afterwards and _herbieVAdj rebuilds the offset from nothing.  An
;accident of ordering rather than a design, and it would have come
;back the first time a patch was programmed without a pitch write
;behind it.
valHrbTmp:
	.word		$0000

;Which of an operator's five registers _herbieOper should write.
;Bit 0 is $20 and bit 4 is $E0, shifted out as the loop runs.
;
;It exists because _herbieVApply overwrites four of the ten operator
;registers the moment herbieProgram has finished writing them, plus
;$C0 twice - sixteen port writes where eleven do.
valHrbOpMsk:
	.byte		$00

;Which register the mask is currently on, 0 to 4.
valHrbOpIdx:
	.byte		$00

;$BD as last written.  Chip global, and it carries three unrelated
;things: the AM depth, the VIB depth, rhythm mode's enable, and the
;five percussion triggers.  Shadowed because the chip cannot be read
;back and every drum hit is a read-modify-write of this one byte.
valHrbBD:
	.byte		$00

;The $50 chip global record's flag byte, as last received.
;
;	bit 0	FORCE WSE OFF	-> $01 bit 5, INVERTED
;	bit 1	NOTE-SEL	-> $08 bit 6
;	bit 2	AM depth	-> $BD bit 7
;	bit 3	VIB depth	-> $BD bit 6
;
;Zero is what a bank that has never heard of this record gets, and it
;is deliberately the state the chip was brought up in before the
;record existed - WSE on, no keyboard split, both depths shallow.  So
;an old file and a new file with an empty record behave identically.
;
;Bit 0 reads backwards for that reason.  WSE is normally ON and the
;flag exists only to turn it off deliberately, so the bit had to be
;the override rather than the setting.
valHrbGlob:
	.byte		$00

VAL_HRB_GLB_NOWSE	=	$01
VAL_HRB_GLB_NOTESEL	=	$02
VAL_HRB_GLB_AMDEP	=	$04
VAL_HRB_GLB_VIBDEP	=	$08

;Four bytes on the wire, three of them reserved.  Exact, the way
;benitoAcceptPBPage is exact about a patch - a record of any other
;size is a record this build does not understand.
VAL_HRB_GLBLEN		=	$04

;The role being worked on, 1 to 5.
valHrbRole:
	.byte		$00

;The key each drum is sounding, $FF for silent, indexed by ROLE -
;so entry 0 is melodic and never used.  Note off scans these five
;rather than looking the patch up again, which is both cheaper and
;correct if the drum map has changed underneath it.
valHrbDKey0:
	.res	6, $FF

;Role to its $BD trigger bit.
valHrbRBit:
	.byte		$00, $10, $08, $04, $02, $01

;Role to the melodic channel whose PITCH registers it borrows.
;
;SD and HH both name channel 7; TOM and TC both name channel 8.
;That is the chip and not a simplification - the hi-hat cannot be
;tuned independently of the snare, so a five entry kit is really
;three pitches.
valHrbRChn:
	.byte		$00, $06, $07, $08, $08, $07

;Role to operator offset.  The bass drum is the only two operator
;percussion voice, so its entry is its MODULATOR and the carrier is
;three above it, exactly as a melodic channel's pair works.
valHrbROp:
	.byte		$00, $10, $14, $12, $15, $11

VAL_HRB_ROLE_BD		=	$01

;The operator offset the drum being programmed sits on.
;
;Its own byte and not a shared scratch, because _herbieOper keeps
;ITS state in valHrbTmp2 and advances the patch offset in the high
;half of it as it walks the five registers.  The bass drum is where
;sharing it would have shown: two calls with a +3 between them, so
;the carrier would have been programmed at wherever the modulator's
;walk happened to finish.
valHrbDOp:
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
;coefficient is sixteen bits so both bytes are written.
;
;$B31A, which is munch's valMnchLLVol - what every digi source is
;already set to, and about -3dB.
;
;NOT full scale, deliberately.  This is a summing mixer into
;sixteen bits with no headroom management at all, so a source at
;full scale is a source that clips the moment anything else plays.
;
;It was $A0A0, from opl2test.s along with the rest of that file's
;numbers - and it is worth being honest that this change is worth
;0.95dB.  The device sounded quiet for two other reasons entirely:
;a velocity curve that cost 9.75dB at velocity 100, and a key off
;that wrote $B0 as nought and took the block with it.
valHrbMixer:
	.byte		$1C, $1A, $1D, $B3
	.byte		$3C, $1A, $3D, $B3
	.byte		$DC, $1A, $DD, $B3
	.byte		$FC, $1A, $FD, $B3


;The OPL patches.  Thirty two rather than the voice side's sixty
;four, because benitoAcceptPBPage masks the index to $1F - the wire
;allows 0 to 127 and widening needs nothing from the protocol.
	.export	recBenOPc0

recBenOPc0:
	.repeat	VAL_BEN_NUMOPCH * .sizeof(BEN_OPCH_REF)
	.byte		$00
	.endrepeat

idxBenOPc0:
	.repeat	VAL_BEN_NUMOPCH, I
	.word		recBenOPc0 + ( .sizeof(BEN_OPCH_REF) * I )
	.endrepeat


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

;	The three chip global registers, from the $50 record if one
;	has arrived and from its all zero default if none has -
;	which is waveform select ON, no keyboard split and no CSM,
;	rhythm mode off and both depths shallow.  Exactly the three
;	literal writes this replaces.
;
;	Waveform select matters most of the three: without it every
;	operator is a plain sine whatever $E0 says, so a patch that
;	asked for anything else would be silently ignored.
;
;	The SHADOW is cleared first.  $BD comes up empty here -
;	rhythm mode off, every percussion trigger released - and
;	herbieGlobals then folds the depths into it, so the byte on
;	the chip and the byte in valHrbBD agree from the start.
;	They did not before: this wrote $BD raw and left the shadow
;	holding whatever the last run had put there.
		LDA	#$00
		STA	valHrbBD

		JSR	herbieGlobals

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
;	The registers named by valHrbOpMsk, from the patch at offset
;	.Y onto the operator whose offset is in .A.  Bit 0 is $20 and
;	bit 4 is $E0.
;
;	It was unrolled with a fall-through, which is a good shape for
;	five unconditional writes and a poor one for five conditional
;	ones.  So it loops, over valHrbOpRg - the register table that
;	has been sitting unused since this was a test rig.
;
;	The patch offset advances whether or not the register is
;	written, because the mask says which registers to SEND, not
;	which bytes the patch has.

		STA	valHrbTmp2
		STY	valHrbTmp2 + 1

		LDA	#$00
		STA	valHrbOpIdx

@one:
		LSR	valHrbOpMsk
		BCC	@skip

		LDY	valHrbTmp2 + 1
		LDA	(ptrBenitoA32 + 2), Y
		TAX

		LDY	valHrbOpIdx
		LDA	valHrbOpRg, Y
		CLC
		ADC	valHrbTmp2

		JSR	_herbieWrite

@skip:
		INC	valHrbTmp2 + 1
		INC	valHrbOpIdx

		LDA	valHrbOpIdx
		CMP	#$05
		BNE	@one

		RTS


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

;	Only what _herbieVApply is not about to overwrite.
;
;	The modulator keeps $40 back - that is brightness, and CC 74
;	and an additive patch's velocity both land on it.  The carrier
;	keeps back $40, $60 and $80 - loudness and the two envelope
;	bytes, which velocity and CC 72/73/75 reach.
;
;	%11101 and %10001.  Bit 0 is $20 and bit 4 is $E0.
		LDA	#%00011101
		STA	valHrbOpMsk

		LDA	valHrbTmp
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::mod)
		JSR	_herbieOper

		LDA	#%00010001
		STA	valHrbOpMsk

		LDA	valHrbTmp + 1
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car)
		JSR	_herbieOper

;	The five bytes a controller or a velocity can reach, kept as
;	the PATCH has them.  The chip cannot be read back, so this is
;	the only copy of the unmodified value that survives.
		LDX	valHrbVce

		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::mod + 1)
		LDA	(ptrBenitoA32 + 2), Y
		STA	valHrbPMTL0, X

		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car + 1)
		LDA	(ptrBenitoA32 + 2), Y
		STA	valHrbPCTL0, X

		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car + 2)
		LDA	(ptrBenitoA32 + 2), Y
		STA	valHrbPCAD0, X

		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car + 3)
		LDA	(ptrBenitoA32 + 2), Y
		STA	valHrbPCSR0, X

;	And $C0, which is per CHANNEL rather than per operator.  The
;	high nibble is forced on: the core ignores it, an unfixed core
;	needs it, and a real OPL3 reads it as all four outputs
;	enabled - so it cannot be wrong and is not made conditional.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::conn)
		LDA	(ptrBenitoA32 + 2), Y
		AND	#$0F
		ORA	#$F0

;	Shadowed with the high nibble ALREADY forced, so the feedback
;	controller can mask against it without having to know why it
;	is there.
;
;	Shadowed and NOT written.  _herbieVApply writes $C0 itself,
;	with the feedback controller folded in - so writing it here as
;	well would be the same register twice in the same note on.
		LDX	valHrbVce
		STA	valHrbPC00, X

;	And now the five the controllers and velocity reach.  Together
;	with the six above that is eleven writes, which is every
;	register the chip has for a channel and none of them twice.
		JSR	_herbieVApply

		LDX	valHrbVce
		RTS


;-----------------------------------------------------------
_herbieAtten:
;-----------------------------------------------------------
;	Add the velocity attenuation in valHrbAtt to the total level
;	byte in .A, keeping its key scale bits and clamping rather
;	than wrapping.
;
;	The clamp is not defensive tidiness.  An overflow here comes
;	out as a note LOUDER than the one below it, which is the worst
;	failure a velocity can have - it does not sound like a bug, it
;	sounds like the player.
;
;	.X and .Y survive.

		STA	valHrbTmp + 1

		AND	#$3F
		CLC
		ADC	valHrbAtt
		CMP	#$40
		BCC	@keep0

		LDA	#$3F

@keep0:
		STA	valHrbTmp

		LDA	valHrbTmp + 1
		AND	#$C0
		ORA	valHrbTmp

		RTS


;-----------------------------------------------------------
_herbieChanAtt:
;-----------------------------------------------------------
;	Add channel expression and channel volume to valHrbAtt, for
;	the MIDI channel in .Y.  .Y survives, .X does not.
;
;	Total level is a log domain attenuator, so attenuations ADD -
;	and a product in amplitude is a sum in decibels, which is
;	exactly what MIDI means by velocity x expression x volume.
;	So the spec's arithmetic is also the cheapest available, and
;	one table serves all three: the curve wanted is the same one
;	and only the value driving it differs.
;
;	This is BETTER here than on a SID, which is worth saying
;	because the SID's version is the one anyone will have met
;	first.  A SID sustain is a ceiling the envelope can only fall
;	to, so _benitoVExpr has to refuse a lift on a sounding note.
;	Total level is a direct attenuator applied continuously, and
;	_herbieVApply rebuilds from the patch shadow every time, so
;	FM expression goes down AND back up while the note sounds.
;
;	No overflow: three table entries cap at 63 each and
;	_herbieAtten adds at most another 63 on top, which is 252.
;	It then clamps, so anything past 63 is simply silence.
	.if	DEF_EFF_EXPR
		LDA	valBenExpr0, Y
		AND	#$7F
		LSR
		LSR
		TAX
	.else
;	No expression, so every channel sits where one nobody has
;	touched sits - 127, the table's top entry, and no attenuation
;	added from it.
		LDX	#(127 >> 2)
	.endif

		CLC
		LDA	valHrbVelT, X
		ADC	valHrbAtt
		STA	valHrbAtt

		LDA	valBenVol0, Y
		AND	#$7F
		LSR
		LSR
		TAX

		CLC
		LDA	valHrbVelT, X
		ADC	valHrbAtt
		STA	valHrbAtt

		RTS


;-----------------------------------------------------------
_herbieVApply:
;-----------------------------------------------------------
;	Rebuild and write the five registers that channel controllers
;	and velocity reach, for the voice in .X, which survives.
;
;	Every one of them starts from the patch shadow rather than
;	from what is currently on the chip.  That is what makes each
;	controller absolute against the patch instead of relative to
;	whatever the last one left behind - two controllers on one
;	register compose, rather than drifting apart.
;
;	A voice with no channel gets the patch exactly as authored.

		STX	valHrbVce

		TXA
		ASL
		TAY

		LDA	valHrbOpOf, Y
		STA	valHrbTmp2
		LDA	valHrbOpOf + 1, Y
		STA	valHrbTmp2 + 1

		LDA	valHrbPMTL0, X
		STA	valHrbApM4
		LDA	valHrbPCTL0, X
		STA	valHrbApC4
		LDA	valHrbPCAD0, X
		STA	valHrbApC6
		LDA	valHrbPCSR0, X
		STA	valHrbApC8
		LDA	valHrbPC00, X
		STA	valHrbApC0

;	Velocity as an attenuation, through a table.
;
;	It was (127 - v) >> 1, which is linear in TOTAL LEVEL - and
;	total level is 0.75dB a step, so that is linear in DECIBELS.
;	A velocity does not mean that.  It put a firm note at 100 a
;	full 9.75dB down on its own, which is most of why the whole
;	device sounded quiet.
;
;	A table because the curve wanted is logarithmic and the
;	arithmetic to approximate it costs more than 32 bytes.
		LDA	valHrbVel0, X
		LSR
		LSR
		TAY
		LDA	valHrbVelT, Y
		STA	valHrbAtt

		LDY	valHrbChn0, X
		CPY	#VAL_BEN_NUMMCHN
		LBCS	@vel0

;	CC 11 and CC 7 join velocity in the attenuation, which is
;	why they are here rather than in a branch of their own: all
;	three end up in one number and go through one _herbieAtten
;	call, so the CNT rule below - only what is HEARD gets scaled
;	- covers all three by construction instead of three times
;	over.
;
;	Past the guard, so they need a channel and velocity does
;	not.  A voice with no channel gets the patch as authored.
		JSR	_herbieChanAtt

;	CC 71, feedback - $C0 bits 3 to 1.  Timbre / Harmonic
;	Intensity, and feedback is exactly that: how hard operator 1
;	drives itself.  Three bits, so the top three of the value.
		LDA	valBenOFbk0, Y
		CMP	#$FF
		BEQ	@bri0

	.repeat	4
		LSR
	.endrepeat
		ASL
		AND	#$0E
		STA	valHrbTmp

		LDA	valHrbApC0
		AND	#$F1
		ORA	valHrbTmp
		STA	valHrbApC0

@bri0:
;	CC 74, brightness - the modulator's total level.  On an FM
;	patch that IS brightness, and it is the single most useful
;	live control the chip has.
;
;	Total level is an ATTENUATION, so the sense inverts: 127 is
;	brightest and that is TL 0.  KSL in the top two bits is patch
;	data and survives untouched.
		LDA	valBenOBri0, Y
		CMP	#$FF
		BEQ	@atk0

		LSR
		EOR	#$3F
		STA	valHrbTmp

		LDA	valHrbApM4
		AND	#$C0
		ORA	valHrbTmp
		STA	valHrbApM4

@atk0:
;	CC 73, attack, on the carrier - the carrier's envelope is the
;	loudness envelope, so it carries the same musical meaning it
;	does on a SID voice.  The modulator's is timbral and stays
;	patch data.
;
;	Effect is at the NEXT note on, the same rule _benitoSAtk
;	states for the SID, and for the same reason: the chip uses
;	attack and decay only while it is in those phases.
		LDA	valBenAtk0, Y
		CMP	#$FF
		BEQ	@dcy0

		JSR	@rate

	.repeat	4
		ASL
	.endrepeat
		STA	valHrbTmp

		LDA	valHrbApC6
		AND	#$0F
		ORA	valHrbTmp
		STA	valHrbApC6

@dcy0:
;	CC 75, decay - the low nibble of the same register.
		LDA	valBenDcy0, Y
		CMP	#$FF
		BEQ	@rel0

		JSR	@rate
		STA	valHrbTmp

		LDA	valHrbApC6
		AND	#$F0
		ORA	valHrbTmp
		STA	valHrbApC6

@rel0:
;	CC 72, release.  Sustain level shares the byte and is patch
;	data - there is no controller for it, because CC 11 already
;	means expression and a second loudness knob would fight it.
		LDA	valBenRel0, Y
		CMP	#$FF
		BEQ	@vel0

		JSR	@rate
		STA	valHrbTmp

		LDA	valHrbApC8
		AND	#$F0
		ORA	valHrbTmp
		STA	valHrbApC8

@vel0:
;	Velocity onto the CARRIER's total level - and which operator
;	that is depends on CNT.  With CNT clear only operator 2 is
;	heard, so only it scales.  With CNT set both are heard and
;	both must.
;
;	Always scaling operator 2 is silently wrong on every additive
;	patch, and scaling the modulator in FM mode does not change
;	loudness at all - it changes brightness.  Inaudible in one
;	direction, a filter sweep in the other.
		LDA	valHrbApC4
		JSR	_herbieAtten
		STA	valHrbApC4

		LDA	valHrbApC0
		AND	#$01
		BEQ	@write0

		LDA	valHrbApM4
		JSR	_herbieAtten
		STA	valHrbApM4

@write0:
		LDA	valHrbTmp2
		CLC
		ADC	#$40
		LDX	valHrbApM4
		JSR	_herbieWrite

		LDA	valHrbTmp2 + 1
		CLC
		ADC	#$40
		LDX	valHrbApC4
		JSR	_herbieWrite

		LDA	valHrbTmp2 + 1
		CLC
		ADC	#$60
		LDX	valHrbApC6
		JSR	_herbieWrite

		LDA	valHrbTmp2 + 1
		CLC
		ADC	#$80
		LDX	valHrbApC8
		JSR	_herbieWrite

		LDA	valHrbVce
		CLC
		ADC	#$C0
		LDX	valHrbApC0
		JSR	_herbieWrite

		LDX	valHrbVce
		RTS

@rate:
;	A channel envelope value into an OPL rate.
;
;	The stored 0 to 15 runs SHORT TO LONG, because that is what a
;	SID envelope value means and the byte is shared with the SID.
;	An OPL field is a RATE and runs the other way, so it inverts -
;	and 0 is not the slowest rate, it is one that never advances
;	at all, so the slowest usable one is 1.
		EOR	#$0F
		BNE	@rate0

		LDA	#$01

@rate0:
		RTS


;-----------------------------------------------------------
_herbieVAdj:
;-----------------------------------------------------------
;	Build valHrbAdj for the voice in .X: the channel's bend, plus
;	this voice's glide, plus the shared vibrato swing.
;
;	All three are offsets in 256ths of a semitone, so they simply
;	ADD - which is the whole reason the bend was put in those
;	units rather than in F-numbers.  One routine then carries
;	whatever combination is standing and none of the three has to
;	know about the others.
;
;	_benitoDACSwing is the sample voices' and is reused exactly as
;	it is: offset in valBenTmp1, channel index in .Y, and it
;	preserves both index registers.  The arithmetic was always
;	shared - it simply had no caller on this side.
;
;	.X survives.  valBenTmp0 and valBenTmp2 do not.

		LDY	valHrbChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@none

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

;	The glide.  Its fraction is below the 256ths and is the
;	stepper's business, so only the top two bytes are pitch.
	.if	DEF_EFF_PORTA
		CLC
		LDA	valBenTmp1
		ADC	valHrbPrL0, X
		STA	valBenTmp1
		LDA	valBenTmp1 + 1
		ADC	valHrbPrH0, X
		STA	valBenTmp1 + 1
	.endif

;	And the swing on top, if the wheel is up at all.  A channel
;	nobody has touched costs two loads and a branch.
	.if	DEF_EFF_VIB
		LDA	valBenMDep0, Y
		ORA	valBenMDep0 + 1, Y
		BEQ	@seat

		JSR	_benitoDACSwing
	.endif

@seat:
		LDA	valBenTmp1
		STA	valHrbAdj
		LDA	valBenTmp1 + 1
		STA	valHrbAdj + 1

		RTS

@none:
;	No channel, so nothing is standing on this voice at all.
		LDA	#$00
		STA	valHrbAdj
		STA	valHrbAdj + 1

		RTS


;-----------------------------------------------------------
_herbieOPrtStep:
;-----------------------------------------------------------
	.if	DEF_EFF_PORTA
;	Step OPL voice .X's glide.  Carry set means it MOVED and the
;	caller has a pitch to rebuild; carry clear means there was
;	nothing to do, which is the usual case.
;
;	The write is NOT done here, unlike the SID's and the DAC's
;	steppers.  _herbieVPitch rebuilds from the sum of all three
;	offsets anyway, so having the glide write as well would put
;	two writes on a tick where one will do.
;
;	.X survives.

		LDY	valHrbChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@nostep

		LDA	valHrbPrF0, X
		STA	valBenTmp0
		LDA	valHrbPrL0, X
		STA	valBenTmp0 + 1
		LDA	valHrbPrH0, X
		STA	valBenTmp0 + 2

		JSR	_benitoPrtStep
		BCC	@nostep

		LDA	valBenTmp0
		STA	valHrbPrF0, X
		LDA	valBenTmp0 + 1
		STA	valHrbPrL0, X
		LDA	valBenTmp0 + 2
		STA	valHrbPrH0, X

		SEC
		RTS

@nostep:
	.endif
		CLC
		RTS


;-----------------------------------------------------------
_herbieVPitch:
;-----------------------------------------------------------
;	The voice in .X to its pitch registers, gate as it stands.
;	A silent voice writes nothing.
;
;	The offset is built HERE rather than by the caller.  It used
;	to be seated by hand at each of the two call sites, and
;	neither of them knew about a glide or an LFO - which is why
;	the bend arrived and the other two did not.

		STX	valHrbVce

		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@exit0

		JSR	_herbieVAdj

		LDX	valHrbVce
		LDA	valHrbNte0, X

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
_herbieNextVoice:
;-----------------------------------------------------------
;	Step .X to the next OPL voice owned by valBenCurCh, carry
;	clear.  Carry set when there are no more.  Start with .X=$FF.
;
;	_benitoNextVoice's opposite number, and separate rather than
;	a device test inside it because both are on the hot path and
;	they index different arrays of different lengths.

@loop0:
		INX
		CPX	#VAL_BEN_NUMOVCE
		BCS	@done

		LDA	valHrbChn0, X
		CMP	valBenCurCh
		BNE	@loop0

		CLC
		RTS

@done:
		SEC
		RTS


;-----------------------------------------------------------
_herbieAllocVoice:
;-----------------------------------------------------------
;	Pick the OPL voice a note on should sound.  valBenCurCh is
;	the channel and .X the voice the map gives it; returns the
;	voice in .X, carry clear.  Carry set means there is nothing
;	to play on.
;
;	Line for line _benitoAllocVoice, over nine voices instead of
;	twelve, with valHrbChn0 for ownership and valHrbKey0 and
;	valHrbHld0 for busy.  Round robin rather than lowest first is
;	what makes the walk order approximate oldest first, since the
;	longest idle voice is the furthest from the cursor.
;
;	valBenVCur0 is shared with the SID's.  A channel has exactly
;	one device, so the cursor can never be wanted for both at
;	once - and it starts at 11, which is past the end here and
;	simply wraps to 0 on the first note.

		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_POLY
		BNE	@poly

;	MONO takes the voice the map gives it - but only if the
;	channel really owns it.  Two channels mapped to one voice is
;	a bad map, and the one that lost the binding falling silent
;	is kinder than it starting notes its own note offs can never
;	find again.
		LDA	valHrbChn0, X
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

		LDY	#VAL_BEN_NUMOVCE
@loop1:
		INX
		CPX	#VAL_BEN_NUMOVCE
		BCC	@test1

		LDX	#$00

@test1:
		LDA	valHrbChn0, X
		CMP	valBenCurCh
		BNE	@next1

		LDA	valBenTmp0
		CMP	#$FF
		BNE	@idle1

		STX	valBenTmp0

@idle1:
;	Idle means no key and nothing the pedal is holding.  A voice
;	still running its release looks idle here, which is right -
;	the note is over and the tail is worth less than the new one.
		LDA	valHrbKey0, X
		CMP	#$FF
		BNE	@next1

		LDA	valHrbHld0, X
		BEQ	@take

@next1:
		DEY
		BNE	@loop1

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
herbieVoiceOn:
;-----------------------------------------------------------
;	Sound valBenBuf0 + 1 on the OPL channel in .X, with the patch
;	at (ptrBenitoA32 + 2).

		STX	valHrbVce

;	Key off FIRST.  KEY-ON lives in the same register as the
;	pitch, so without this a second note would slide rather than
;	retrigger - legato by accident.
;
;	Silencing before reprogramming is the better order in any
;	case: the operator registers are rewritten with the gate
;	already down rather than under a sounding note.
		JSR	herbieVoiceOff

;	The velocity, which herbieProgram is about to apply -
;	_herbieVApply reads it.  Seated here rather than beside the
;	key below, where it would naturally go, because programming
;	the patch is what applies it.
;
;	The channel is NOT seated.  It is ownership now, written by
;	_benitoBindVoices when the map is read.
		LDX	valHrbVce

		LDA	valBenBuf0 + 2
		STA	valHrbVel0, X

		JSR	herbieProgram

;	The pitch offset is NOT seated here any more.  _herbieVPitch
;	builds it, from the bend AND the glide AND the swing - this
;	site only ever knew about the first of the three, which is
;	why the other two never arrived.

;	The patch's fixed note, if it has one - $00 means play the key
;	that arrived, or the drum map's note, anything else means
;	always play that note.  The key is kept apart for note off.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::fixed)
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@key0

		LDA	valBenNote

@key0:
		LDX	valHrbVce
		STA	valHrbNte0, X
		LDA	valBenBuf0 + 1
		STA	valHrbKey0, X

		LDA	#$20
		STA	valHrbGate0, X

		JMP	_herbieVPitch


;-----------------------------------------------------------
herbieSilence:
;-----------------------------------------------------------
;	Stop every FM voice and every drum, whatever is playing them.
;
;	Unlike a note off this does not ask which channel owns what,
;	and it does not need to - not having to know what is sounding
;	is the whole point of a stop.
;
;	The releases still run.  Dropping KEY-ON is the only stop the
;	chip has - there is no TEST bit to halt an envelope where it
;	stands - so All Sound Off and All Notes Off come to the same
;	thing on this device, which they do not on the other two.

		LDX	#$00
@loop0:
		PHX
		JSR	herbieVoiceOff
		PLX

		INX
		CPX	#VAL_BEN_NUMOVCE
		BNE	@loop0

;	And the five drum triggers, together.  They are five bits of
;	one chip-global register that also carries rhythm mode's
;	enable and both LFO depths, so this clears the triggers and
;	leaves the rest exactly as it found it.
		LDX	#$01
@loop1:
		LDA	#$FF
		STA	valHrbDKey0, X

		INX
		CPX	#$06
		BNE	@loop1

		LDA	valHrbBD
		AND	#(255 - $1F)
		STA	valHrbBD

		JMP	_herbieBDWr


;-----------------------------------------------------------
_herbieSilenceChan:
;-----------------------------------------------------------
;	Silence every FM voice channel valBenCurCh owns, and every
;	drum if it is a kit.
;
;	All Sound Off and All Notes Off come to the same thing here,
;	unlike on the other two devices.  Dropping KEY-ON is the only
;	stop the chip has - there is no TEST bit to halt an envelope
;	mid-release - so the release always runs.

		LDX	#$FF
@loop0:
		JSR	_herbieNextVoice
		BCS	@drums0

		JSR	herbieVoiceOff

		BRA	@loop0

@drums0:
;	And the kit.  A PERKEY channel's notes are not on voices at
;	all - each drum is its own hardware - so the walk above
;	cannot have caught them.
		LDY	valBenCurCh
		LDA	valBenChFlg0, Y
		AND	#VAL_BEN_CHFLG_PKEY
		BEQ	@exit0

		LDX	#$01
@loop1:
		PHX
		TXA
		JSR	herbieDrumOff
		PLX

		INX
		CPX	#$06
		BNE	@loop1

@exit0:
		RTS


;-----------------------------------------------------------
herbieSetGlob:
;-----------------------------------------------------------
;	Take the $50 record's flag byte in .A, keep it, and apply
;	it.
;
;	Kept as well as applied because herbieInit applies it
;	again.  A record may arrive either side of the chip being
;	brought up - Rene reads M65D before benitoInit has ever
;	run on a restart, Delia takes one live from the wire - and
;	the answer has to be the same both ways round.

		STA	valHrbGlob

;	falls into herbieGlobals


;-----------------------------------------------------------
herbieGlobals:
;-----------------------------------------------------------
;	valHrbGlob out to the three chip global registers.
;
;	$BD is a READ MODIFY WRITE on the shadow and not a bare
;	write, because that byte also carries rhythm mode's enable
;	and the five percussion triggers.  Writing it whole would
;	silence a kit that was sounding and desynchronise the
;	shadow every drum hit depends on.

;	$01 bit 5, waveform select.  The flag is FORCE OFF, so the
;	bit is its inverse and a bank that says nothing gets WSE
;	on - which is what this chip was brought up with before the
;	record existed.
		LDX	#$20
		LDA	valHrbGlob
		AND	#VAL_HRB_GLB_NOWSE
		BEQ	@wse0

		LDX	#$00

@wse0:
		LDA	#$01
		JSR	_herbieWrite

;	$08 bit 6, NOTE-SEL, which moves the split point the key
;	scale number is worked out from.  Bit 7 is CSM and stays
;	off - this driver has no use for a timer driven voice.
		LDX	#$00
		LDA	valHrbGlob
		AND	#VAL_HRB_GLB_NOTESEL
		BEQ	@nsel0

		LDX	#$40

@nsel0:
		LDA	#$08
		JSR	_herbieWrite

;	$BD bits 7 and 6, the AM and VIB depths.  Deep when set:
;	4.8dB rather than 1.0dB of tremolo, 14 cents rather than 7
;	of vibrato, and both of them chip wide - which is why they
;	are here and not in a patch.
		LDA	valHrbBD
		AND	#$3F
		STA	valHrbBD

		LDA	valHrbGlob
		AND	#VAL_HRB_GLB_AMDEP
		BEQ	@am0

		LDA	valHrbBD
		ORA	#$80
		STA	valHrbBD

@am0:
		LDA	valHrbGlob
		AND	#VAL_HRB_GLB_VIBDEP
		BEQ	@vib0

		LDA	valHrbBD
		ORA	#$40
		STA	valHrbBD

@vib0:
		JMP	_herbieBDWr


;-----------------------------------------------------------
herbieRhythm:
;-----------------------------------------------------------
;	Turn rhythm mode on.  Chip global, and it CONSUMES melodic
;	channels 6, 7 and 8 - so _benitoBindVoices has to have
;	claimed them before anything spreads into them.
;
;	Their KEY-ON bits are dropped on the way, because a
;	percussion voice keys on from $BD and a $B0 gate left
;	standing would be a second, wrong one.

		LDX	#$06
@sil0:
		STX	valHrbVce

		LDA	valHrbB0v0, X
		AND	#(255 - $20)
		STA	valHrbB0v0, X
		TAX

		LDA	valHrbVce
		CLC
		ADC	#$B0
		JSR	_herbieWrite

		LDX	valHrbVce
		INX
		CPX	#VAL_BEN_NUMOVCE
		BNE	@sil0

		LDA	valHrbBD
		ORA	#$20
		STA	valHrbBD
		TAX

		LDA	#$BD
		JMP	_herbieWrite


;-----------------------------------------------------------
_herbieBDWr:
;-----------------------------------------------------------
;	The shadow of $BD out to the chip.

		LDX	valHrbBD
		LDA	#$BD
		JMP	_herbieWrite


;-----------------------------------------------------------
herbieDrumOff:
;-----------------------------------------------------------
;	Release the drum whose ROLE is in .A.

		TAX

		LDA	#$FF
		STA	valHrbDKey0, X

		LDA	valHrbRBit, X
		EOR	#$FF
		AND	valHrbBD
		STA	valHrbBD

		JMP	_herbieBDWr


;-----------------------------------------------------------
herbieDrumOn:
;-----------------------------------------------------------
;	Sound the drum whose ROLE is in .A, from the patch at
;	(ptrBenitoA32 + 2), at velocity valBenBuf0 + 2.

		STA	valHrbRole

;	Key OFF first.  The chip keys a percussion voice on at the
;	0 to 1 EDGE of its $BD bit, so a second hit on a drum that is
;	still sounding has to drop the bit before raising it - miss
;	this and a roll plays its first stroke and then nothing.
		LDX	valHrbRole
		LDA	valHrbRBit, X
		EOR	#$FF
		AND	valHrbBD
		STA	valHrbBD

		JSR	_herbieBDWr

		JSR	_herbieDrumPrg

;	The pitch, on the channel this role borrows.  KEY-ON MASKED
;	OUT - see above.
		LDA	#$00
		STA	valHrbGate
		STA	valHrbAdj
		STA	valHrbAdj + 1

		LDX	valHrbRole

;	The patch's fixed note if it has one, which every drum in a
;	kit does - a kick that follows the key it was played on is a
;	kick that changes pitch when the part is transposed.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::fixed)
		LDA	(ptrBenitoA32 + 2), Y
		BNE	@key0

		LDA	valBenNote

@key0:
		JSR	_herbieFreq

		LDY	valHrbRole
		LDA	valHrbRChn, Y
		STA	valHrbTmp

		LDX	valHrbA0
		CLC
		ADC	#$A0
		JSR	_herbieWrite

		LDX	valHrbB0
		LDA	valHrbTmp
		CLC
		ADC	#$B0
		JSR	_herbieWrite

;	And trigger.
		LDX	valHrbRole

		LDA	valBenBuf0 + 1
		STA	valHrbDKey0, X

		LDA	valHrbRBit, X
		ORA	valHrbBD
		STA	valHrbBD

		JMP	_herbieBDWr


;-----------------------------------------------------------
_herbieDrumPrg:
;-----------------------------------------------------------
;	Program the drum whose role is in valHrbRole from the patch
;	at (ptrBenitoA32 + 2).
;
;	Velocity, expression and channel volume.  Drums are PERKEY,
;	and a PERKEY channel is excluded from the wheel and the bend
;	everywhere else in the engine - but a drum with no velocity
;	is not a drum, and a kit that ignores the fader while the
;	melodic channel beside it answers is the half built version
;	of this.

		LDA	valBenBuf0 + 2
		LSR
		LSR
		TAY
		LDA	valHrbVelT, Y
		STA	valHrbAtt

		LDY	valBenCurCh
		JSR	_herbieChanAtt

		LDX	valHrbRole
		LDA	valHrbROp, X
		STA	valHrbDOp

		CPX	#VAL_HRB_ROLE_BD
		BEQ	@bd0

;	One operator, and its parameters are the patch's CARRIER
;	fields with the modulator left mute.  That is how the kit is
;	authored and the only sensible convention for a one operator
;	voice in a two operator record.
		LDA	#%00011101
		STA	valHrbOpMsk

		LDA	valHrbDOp
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car)
		JSR	_herbieOper

		JMP	@tl0

@bd0:
;	The bass drum is channel 6's PAIR and is programmed exactly
;	like a melodic patch - the only percussion voice that is
;	really FM, which is where its click comes from.
		LDA	#%00011111
		STA	valHrbOpMsk

		LDA	valHrbDOp
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::mod)
		JSR	_herbieOper

;	$C0, per channel.  High nibble forced for the same reason
;	herbieProgram forces it.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::conn)
		LDA	(ptrBenitoA32 + 2), Y
		AND	#$0F
		ORA	#$F0
		TAX

		LDA	#($C0 + $06)
		JSR	_herbieWrite

		LDA	#%00011101
		STA	valHrbOpMsk

		CLC
		LDA	valHrbDOp
		ADC	#$03
		STA	valHrbDOp

		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car)
		JSR	_herbieOper

@tl0:
;	And $40 last, with the velocity folded into it.  Held back
;	from the mask above rather than written twice.
		LDY	#(BEN_OPCH_REF::core + BEN_OPCH_CORE::car + 1)
		LDA	(ptrBenitoA32 + 2), Y
		JSR	_herbieAtten
		TAX

		LDA	valHrbDOp
		CLC
		ADC	#$40
		JMP	_herbieWrite


;-----------------------------------------------------------
herbieVoiceOff:
;-----------------------------------------------------------
;	Release the OPL channel in .X, which survives.
;
;	The channel does NOT go with it - it is ownership, and a
;	silent voice still belongs to its channel.  What stops a
;	silent voice answering a controller is the KEY, which every
;	one of those sites already tests.
;
;	KEY-ON ONLY.  $B0 does not hold just the gate - the block and
;	the top two bits of the F-number live there as well, so
;	writing nought here dropped every release to block 0 with the
;	F-number truncated.  Several octaves below the note that was
;	playing, which is not a wrong note but an inaudible one, and
;	it is why the release controller appeared to do nothing.
;
;	It still retriggers.  The chip keys on at the 0 to 1 EDGE of
;	this bit, not at the write, so dropping the bit is all a
;	retrigger has ever needed.

		STX	valHrbVce

		LDA	#$FF
		STA	valHrbKey0, X
		LDA	#$00
		STA	valHrbGate0, X
		STA	valHrbHld0, X

;	And the glide.  A phrase that ends part way through one would
;	otherwise leave the offset standing, and the next note on this
;	voice would start bent by however far the last one still had
;	to travel.
	.if	DEF_EFF_PORTA
		STA	valHrbPrF0, X
		STA	valHrbPrL0, X
		STA	valHrbPrH0, X
	.endif

		LDA	valHrbB0v0, X
		AND	#(255 - $20)
		STA	valHrbB0v0, X
		TAX

		LDA	valHrbVce
		CLC
		ADC	#$B0
		JSR	_herbieWrite

		LDX	valHrbVce
		RTS


;-----------------------------------------------------------
herbieTune:
;-----------------------------------------------------------
	.if	DEF_SYN_SHOW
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
	.endif
