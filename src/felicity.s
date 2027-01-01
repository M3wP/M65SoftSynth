;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Felicity
;===========================================================
;
;Loading a patch bank and a device map off disk, the file
;name prompt that names one, and the error line when it will
;not open.
;
;This is everything rene.s and delia.s both need and neither
;should own.  The MIDI FILE reader stays in rene.s - Delia
;has no song - but the M65B and M65D chunks are the synth's
;own format and both programs read them the same way.
;
;Names are left as valRen / strRen / tokRen from when this
;lived in rene.s.  They are shared state now rather than the
;player's, but renaming them buys nothing and touches two
;hundred references.
;
;===========================================================


strRenFNam:
;	.defPStr	""
	.byte		$00
	.byte		$20, $20, $20, $20, $20, $20, $20, $20
	.byte		$20, $20, $20, $20, $20, $20, $20, $20
	.byte		$20, $20, $20, $20
	.byte		$00

strRenFErr:
	.defPStr	"ERROR OPENING FILE!"


;The prompt, the error line and the border flicker while a bank
;loads.  The blob turns it off: it has no screen, and the border is
;its embedder's.  Without it, error is the embedder's to supply.
	.ifndef	DEF_FEL_UI
DEF_FEL_UI		=	1
	.endif


tokRenM65B:
	.asciiz		"M65B"

tokRenM65D:
	.asciiz		"M65D"


;Patch bank descriptor buffer
valRenPBB0:
	.tag		BEN_PBHD_DESC


valRenBuf0:
	.byte		$00, $00, $00, $00


valRenErr0:
	.word		$0000


valRenTmp0:
	.byte		$00
	.byte		$00
	.byte 	$00
	.byte		$00

valRenDummy:
	.dword		$00000000
valRenDummy1:
	.dword		$00000000



	.if	DEF_FEL_UI
;-----------------------------------------------------------
error:
;-----------------------------------------------------------
		SEI

		LDA	#<(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen + 1

		LDA	#<strRenFErr
		STA	ptrTemp0
		LDA	#>strRenFErr
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDA	#<(ADDR_SCREEN + (2 * 80) + 24)
		STA	numConvHeapPtr
		LDA	#>(ADDR_SCREEN + (2 * 80) + 24)
		STA	numConvHeapPtr + 1

		LDA	valRenErr0
		STA	numConvVALUE
		LDA	valRenErr0 + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		CLI

;@halt:
;		JMP	@halt

		RTS


	.endif


;-----------------------------------------------------------
resetPatches:
;-----------------------------------------------------------
		LDA	#<.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData
		LDA	#>.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 1
		LDA	#<.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 2
		LDA	#>.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 3

		JSR	benitoClearPB

;	The map has to go back to the defaults too, or a file with no
;	M65D chunk would quietly inherit the last one that had
		JSR	benitoResetChanMap

;	And the chip globals, for the same reason.  A song that turned
;	the deep vibrato on would otherwise leave it on for the next
;	one, which says nothing about it and is entitled to the
;	default.
;
;	Rhythm mode is NOT cleared here.  benitoResetChanMap above
;	runs _benitoBindVoices, which turns it off when the new map
;	does not ask for it - and doing it in both places would only
;	mean two descriptions of one rule to keep in step.
		LDA	#$00
	.if	DEF_DEV_OPL
		JSR	herbieSetGlob
	.endif

		RTS


	.if	DEF_FEL_UI
;-----------------------------------------------------------
readKeyIn:
;-----------------------------------------------------------
;	The pending key in .A, Z set if there is none.  Does NOT
;	consume it - the caller clears valRenKeyIn when it has
;	decided what the key meant.
;
;	The hardware register is acknowledged the moment it is read,
;	so the queue keeps moving whether or not anybody acts on the
;	key.  A key written straight into valRenKeyIn by something
;	else is indistinguishable from a typed one and survives here
;	until consumed, because only a NON ZERO read overwrites it.
;
;	Only .A is touched.  Both callers had a live .X or .Y at the
;	point this replaced.

		LDA	$D610
		BEQ	@pend0

		STA	valRenKeyIn

		LDA	#$00
		STA	$D610

@pend0:
		LDA	valRenKeyIn

		RTS


;-----------------------------------------------------------
felicitySafeIRQ:
;-----------------------------------------------------------
;	Somewhere harmless for an interrupt to land, and nothing left
;	that can raise one.  Needed before the first CLI, which is in
;	quincyAutoCal.
;
;	BASIC 65 runs its interrupt off the VIC raster, not CIA#1, so
;	masking $DC0D alone leaves it live.  Never acknowledged, it
;	fires again on the way out of every handler and the main loop
;	never runs - the program draws and then ignores the keyboard.

		LDA	#<felicityNOP
		STA	VEC_CPU_IRQ
		STA	VEC_CPU_NMI
		STA	VEC_CPU_RESET
		LDA	#>felicityNOP
		STA	VEC_CPU_IRQ + 1
		STA	VEC_CPU_NMI + 1
		STA	VEC_CPU_RESET + 1

;	No raster or sprite interrupts, and acknowledge anything the
;	ROM left pending
		LDA	#$00
		STA	$D01A
		LDA	#$0F
		STA	$D019

;	Both CIAs quiet.  CIA#2 is the NMI source, and an NMI cannot
;	be masked at the CPU - only at the chip.
		LDA	#%01111111
		STA	$DC0D
		STA	$DD0D

		LDA	$DC0D
		LDA	$DD0D

		RTS


;-----------------------------------------------------------
felicityNOP:
;-----------------------------------------------------------
		RTI


;-----------------------------------------------------------
getFileName:
;-----------------------------------------------------------
;	Start empty, every time.
;
;	NAME while it is up, so a driver knows the prompt is taking
;	keys - and LOAD on the way out, because the very next thing
;	both programs do is load.  Setting it here rather than at the
;	call sites is what gets Delia the same signal for free.
		LDA	#VAL_SYN_ST_NAME
		STA	valSynStat

;	This used to carry the previous name in so it could be edited.
;	A person backspaces the old text away without thinking about
;	it; something driving the prompt from outside cannot, because
;	"how long was the last name" is state it has no way to know.
;	Starting empty removes the state rather than exposing it.
		LDX	#$14
		LDA	#$20

@blank0:
		STA	strRenFNam, X
		DEX
		BNE	@blank0

		LDA	#$00
		STA	valRenDummy

		LDA	#$14
		STA	strRenFNam

@loop0:
;	Both pointers again on every pass.  felicityIdle is free to use
;	them - Delia's mDNS and session display do - so a key typed
;	after a packet would otherwise draw their string, not ours.
		LDA	#<(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen
		LDA	#>(ADDR_SCREEN + 2 * 80)
		STA	ptrScreen + 1

		LDA	#<strRenFNam
		STA	ptrTemp0
		LDA	#>strRenFNam
		STA	ptrTemp0 + 1

		JSR	displayPString

		LDY	valRenDummy
		LDA	(ptrScreen), Y
		ORA	#$80
		STA	(ptrScreen), Y

		INY
		LDA	#$20
		STA	(ptrScreen), Y

@loop1:
;	Whatever the program has to keep doing while it waits.  This
;	can be half a minute of typing, and for Delia that is long
;	enough for an unattended network session to be dropped at
;	the far end.
		JSR	felicityIdle

		JSR	readKeyIn
		BEQ	@loop1

		CMP	#$14
		BEQ	@delkey

		CMP	#$0D
		BEQ	@retkey

		CMP	#$20
		BCC	@next1

		CMP	#$7B
		BCC	@acceptkey

@next1:
		LDA	#$00
		STA	valRenKeyIn
		JMP	@loop1

@acceptkey:
		LDY	valRenDummy
		CPY	#$10
		BCC	@append0

		JMP	@next1

@append0:
		CMP	#$61
		BCC	@append1

		CMP	#$7B
		BCC	@append2

@append1:
		INY
		STA	strRenFNam, Y
		STY	valRenDummy

		JMP	@next0

@append2:
		SEC
		SBC	#$20
		JMP	@append1

@delkey:
		LDY	valRenDummy
		BEQ	@next1

		LDA	#$20
		STA	strRenFNam, Y
		DEY
		STY	valRenDummy

		JMP	@next0

@retkey:
		LDY	valRenDummy
		BEQ	@next1

		STY	strRenFNam
		LDA	#$00
		STA	valRenKeyIn

		LDA	#VAL_SYN_ST_LOAD
		STA	valSynStat

;		JMP	@load0
		RTS

@next0:
		LDA	#$00
		STA	valRenKeyIn
		JMP	@loop0

		RTS


	.endif


;-----------------------------------------------------------
loadPatches:
;-----------------------------------------------------------
		SEI

		LDA	#$01
		STA	valRenErr0
		LDA	#$01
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
	.if	DEF_FEL_UI
		LDA	#$00
		STA	$D020
	.endif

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
		LDA	#$01
		STA	valRenErr0 + 1

		JSR	findPatchBank
		BCC	@loop0

@done:
	.if	DEF_FEL_UI
		LDA	#$00
		STA	$D020
	.endif

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

		CLI
		RTS

@loop0:
		LDX	#$00
@loop1:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@done
		STA	valRenPBB0, X
		INX
		CPX	#$05
		BNE	@loop1

		LDA	valRenPBB0 + BEN_PBHD_DESC::sizeBE + 1
		STA	valRenTmp0
		LDA	valRenPBB0 + BEN_PBHD_DESC::sizeBE
		STA	valRenTmp0 + 1

;	The descriptor is in hand and not one payload byte has been
;	read yet, which is the only moment this can be asked.  A
;	sample's first data record starts on a ring chunk boundary
;	and benito is the one that knows which record that is.
		LDA	#<valRenPBB0
		STA	ptrBenitoPBDes16
		LDA	#>valRenPBB0
		STA	ptrBenitoPBDes16 + 1

		__REN_MOV_MEM32_MEM32	ptrBenitoPBDat32, ptrPatchData
		JSR	benitoAlignPBPage
		__REN_MOV_MEM32_MEM32	ptrPatchData, ptrBenitoPBDat32

		__REN_MOV_MEM32_MEM32	ptrPatchTemp, ptrPatchData

		LDZ	#$00

@loop2:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		LBCS	@fail0

		NOP
		STA	(ptrPatchTemp), Z

	.if	DEF_FEL_UI
		STA	$D020
	.endif

		INZ
		BNE	@cont2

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

@cont2:
		SEC
		LDA	valRenTmp0
		SBC	#$01
		STA	valRenTmp0
		LDA	valRenTmp0 + 1
		SBC	#$00
		STA	valRenTmp0 + 1

		LDA	valRenTmp0
		ORA	valRenTmp0 + 1

		BNE	@loop2

		LDA	#<valRenPBB0
		STA	ptrBenitoPBDes16
		LDA	#>valRenPBB0
		STA	ptrBenitoPBDes16 + 1

		__REN_MOV_MEM32_MEM32	ptrBenitoPBDat32, ptrPatchData

		JSR	benitoAcceptPBPage
		BCC	@accept

		JMP	@loop0

@accept:
		__REN_MOV_MEM32_MEM32	ptrPatchData, ptrBenitoPBDat32
		JMP	@loop0


;-----------------------------------------------------------
findPatchBank:
;-----------------------------------------------------------
		LDA	#<tokRenM65B
		STA	ptrTemp0
		LDA	#>tokRenM65B
		STA	ptrTemp0 + 1

;	falls into findChunk


;-----------------------------------------------------------
findChunk:
;-----------------------------------------------------------
;	Scan forward for the chunk whose four character ID ptrTemp0
;	points at, leaving its length read on success.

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
readSkipBytes:
;-----------------------------------------------------------
@loop0:
		LDA	valRenBuf0
		ORA	valRenBuf0 + 1
		ORA	valRenBuf0 + 2
		ORA	valRenBuf0 + 3

		BEQ	@done0

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@fail0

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

		JMP	@loop0

@done0:
		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
readChunkWord:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0 + 1

	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0

		CLC

@exit:
		RTS


;-----------------------------------------------------------
readByte:
;-----------------------------------------------------------
;	Whichever DOS is built in.  The older code inlines this with an
;	.if at every site; new code can just call it.

	.if	.not	DEF_RENE_USEMINI
		JMP	bigglesReadByte
	.else
		JMP	miniReadByte
	.endif


;-----------------------------------------------------------
loadDeviceMap:
;-----------------------------------------------------------
;	Read the M65D chunk into the channel map and the drum map.
;
;	A file without one keeps the defaults, which are the mapping the
;	synth had before any of this existed - so every earlier test
;	still plays exactly as it always did.
;
;	This is its own pass over the file rather than part of
;	loadPatches, because that loop reads records until the FILE runs
;	out rather than until its chunk does.  M65D therefore has to come
;	before M65B, and tools/mkbank.py writes it that way.

		SEI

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
		BCS	@shut

		LDA	#<tokRenM65D
		STA	ptrTemp0
		LDA	#>tokRenM65D
		STA	ptrTemp0 + 1

		JSR	findChunk
		BCS	@done

@loop0:
;	Record header - type, index, subtype, length
		LDX	#$00
@loop1:
		JSR	readByte
		BCS	@done

		STA	valRenPBB0, X
		INX
		CPX	#$05
		BNE	@loop1

		LDA	valRenPBB0
		CMP	#$50
		BEQ	@setting

		CMP	#$40
		BNE	@done

		LDA	valRenPBB0 + 2
		BEQ	@chanmap

		CMP	#$01
		BEQ	@drummap

		JMP	@done

@chanmap:
		LDY	#$00
@loop2:
		JSR	readByte
		BCS	@done

		STA	valBenDMBuf0, Y
		INY
		CPY	#(16 * 2)
		BNE	@loop2

		JSR	benitoSetChanMap

		JMP	@loop0

@drummap:
		JSR	loadDrumMap
		BCS	@done

		JMP	@loop0

;	The $50 chip global record.  It is in M65D and not M65B
;	because it is a device setting and not a patch - and that
;	turns out to be exactly what it needs, because this chunk
;	is read before the bank and the chip is therefore
;	configured before a single instrument lands on it.
;
;	All four bytes are read even though three are reserved.
;	This walk has no length to skip by - the next header must
;	start where the record ends - so they are consumed rather
;	than stepped over.
@setting:
;	The $50 chip globals are the OPL's.  Without it there is no
;	such record to recognise, so this sheds to @done and the walk
;	carries on - the same as a patch record for a missing device.
	.if	DEF_DEV_OPL
		LDA	valRenPBB0 + 3
		BNE	@done
		LDA	valRenPBB0 + 4
		CMP	#VAL_HRB_GLBLEN
		BNE	@done

		JSR	readByte
		BCS	@done

		JSR	herbieSetGlob
	.else
		JMP	@done
	.endif

		LDY	#$03
@loop4:
		JSR	readByte
		BCS	@done

		DEY
		BNE	@loop4

		JMP	@loop0

@done:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesCloseFile
	.else
		JSR	miniCloseFile
	.endif

@shut:
		CLI
		RTS


;-----------------------------------------------------------
loadDrumMap:
;-----------------------------------------------------------
;	The $40 sub 1 record whose header is in valRenPBB0: a patch per
;	key, 128 bytes, or then a note per key too, 256.  The index
;	names the device, 0 every one.  With no notes, the notes are
;	the keys.  Carry set if the size is neither, or the file ends.

		LDA	valRenPBB0 + 1
		STA	valBenDrmIx
		LDX	valRenPBB0 + 4
		LDA	valRenPBB0 + 3
		BEQ	@dm128

		CMP	#$01
		BNE	@bad
		CPX	#$00
		BNE	@bad
		BEQ	@read

@dm128:
		CPX	#$80
		BNE	@bad

		LDA	#$FF
		LDY	#$80
@fill:
		JSR	benitoDrumSet
		INY
		BNE	@fill

@read:
		LDY	#$00
@loop0:
		JSR	readByte
		BCS	@exit

		JSR	benitoDrumSet
		INY
		CPY	valRenPBB0 + 4
		BNE	@loop0

		CLC
@exit:
		RTS

@bad:
		SEC
		RTS


;-----------------------------------------------------------
readChunkLen:
;-----------------------------------------------------------
		LDY	#$03
@loop0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0, Y

		DEY
		BPL	@loop0

		CLC

@exit:
		RTS


;-----------------------------------------------------------
readChunkID:
;-----------------------------------------------------------
		LDY	#$00
@loop0:
	.if	.not	DEF_RENE_USEMINI
		JSR	bigglesReadByte
	.else
		JSR	miniReadByte
	.endif
		BCS	@exit

		STA	valRenBuf0, Y

		INY
		CPY	#$04
		BNE	@loop0


		LDY	#$00
@loop1:
		LDA	(ptrTemp0), Y
		CMP	valRenBuf0, Y
		BNE	@fail

		INY
		CPY	#$04
		BNE	@loop1

		CLC
		RTS

@fail:
		SEC

@exit:
		RTS


;Microseconds per pulse
valRenMSPP:
	.dword		VAL_REN_DEFTEMPO / VAL_BEN_DEFPPQNT

;How much of a modulation step one tick is worth, 16.16, and the
;running fraction of one that has not been spent yet.
;
;Rene's interrupt IS the MIDI tick, so its rate follows the tempo and
;the PPQN - 192Hz at 120bpm and 96 PPQN, 960Hz at 480 PPQN.  Anything
;calibrated in milliseconds has to be clocked from something steadier
;than that, so the tick earns fractions of a modulation step and runs
;the whole ones it has accumulated.
valRenModInc:
	.dword		$00000000
valRenModAcc:
	.dword		$00000000

;The divisor above, in memory because the math unit reads it there.
valRenModUS:
	.word		VAL_SYN_MODUS



;-----------------------------------------------------------
;	Setting the CIA is shared, not the player's.
;
;	quincy.s calls reneSetTimer to hand the timer back after it
;	has borrowed it for a calibration run, so every program that
;	calibrates needs this - and both of them do.  Delia wants it
;	in its own right too: its 1kHz tick is the same conversion
;	with a different number of microseconds in it.
;
;	The name stays as it is.  Renaming it would touch rene.s,
;	quincy.s and delia.s to buy nothing.
;-----------------------------------------------------------

;-----------------------------------------------------------
reneSetTimer:
;-----------------------------------------------------------
;@halt:
;		INC	$D020
;		JMP	@halt
;		LDA	#$00
;		STA	$D020


;	Calcuate frequency factor
;
;	Ticks per pulse is microseconds per pulse times the CIA clock in
;	MHz - Fcia / 1000000.  Dimensionally that is the only thing it
;	can be: a counter ticking Fcia times a second covers Fcia / 1e6
;	ticks in a microsecond.
;
;	This was 1000000 / VAL_BEN_CNT..., the reciprocal, with a comment
;	saying not to correct it.  It measured right because the SID and
;	CIA clocks on this hardware happen to multiply to within a
;	fraction of a percent of 10^12, so the reciprocal of one is very
;	nearly the other.  That is an accident of the divider choices,
;	not a rule, and it made every calibration ambiguous - see
;	doc/CLOCKS.md.

;	The measured clock, not an assembly time constant
		__BEN_DIV_MEM32_IMM32	valBenCIACS, 1000000

@cont0:
;	Take a 16.16 slice of the 32.32 quotient - the low half of the
;	whole part and the high half of the fraction.  The factor sits
;	just under 1 now on both standards, but the whole part still has
;	to be carried: a clock above 1MHz puts it back over 1, and the
;	fraction on its own was the bug that made PAL 66x too fast.
		LDA	$D76A
		STA	valRenDummy1
		LDA	$D76B
		STA	valRenDummy1 + 1
		LDA	$D76C
		STA	valRenDummy1 + 2
		LDA	$D76D
		STA	valRenDummy1 + 3

		LDA	valRenMSPP
		STA	$D770
		LDA	valRenMSPP + 1
		STA	$D771
		LDA	valRenMSPP + 2
		STA	$D772
		LDA	valRenMSPP + 3
		STA	$D773

		LDA	valRenDummy1
		STA	$D774
		LDA	valRenDummy1 + 1
		STA	$D775
		LDA	valRenDummy1 + 2
		STA	$D776
		LDA	valRenDummy1 + 3
		STA	$D777

;	The factor is 16.16, so the product is ticks * 2^16 - take
;	bytes 2 to 5.
		LDA	$D77A
		STA	valRenDummy
		LDA	$D77B
		STA	valRenDummy + 1
		LDA	$D77C
		STA	valRenDummy + 2
		LDA	$D77D
		STA	valRenDummy + 3

;	Round rather than truncate.  Bit 15 of the product is the top of
;	the discarded half, so it is bit 7 of $D779.
		LDA	$D779
		BPL	@nornd1

		INC	valRenDummy
		BNE	@nornd1
		INC	valRenDummy + 1
		BNE	@nornd1
		INC	valRenDummy + 2
		BNE	@nornd1
		INC	valRenDummy + 3

@nornd1:
;	Timer A to LOWORD
		LDA	valRenDummy
		STA	$DC04
		LDA	valRenDummy + 1
		STA	$DC05

	.if	DEF_SYN_TIMES
;	And a copy of the whole period, for the one case CIA#1 Timer
;	B cannot report: when this fits in sixteen bits, Timer B's
;	latch is nought and it never moves, so an entry that outlasts
;	a tick has to be found by comparing against this instead.
		LDX	#$03
@per0:
		LDA	valRenDummy, X
		STA	valBenTPer, X
		DEX
		BPL	@per0
	.endif

;	Timer B to HIWORD
		LDA	valRenDummy + 2
		STA	$DC06
		LDA	valRenDummy + 3
		STA	$DC07

;	CIA#1 Timer B to count on Timer A underflow and init.
;	NOT PBON (bit 1).  That puts Timer B's output on PB7, which
;	is bit 7 of $DC01 - the row the KERNAL reads for STOP.  In
;	pulse mode it sits low, so STOP looks held, and the KERNAL's
;	NMI handler answers with a warm start or, mid SYS, the monitor.
		LDA	#%01010001
		STA	$DC0F

;	Timer A to count on system phi and init
		LDA	#%00010001
		STA	$DC0E

;	The vibrato speed is fixed in Hz, and so is the clock that
;	steps it now - benitoModulate runs at VAL_SYN_MODHZ in both
;	programs.  So the increment is a constant rather than
;	something rebuilt from the tempo, which is what
;	benitoSetLFORate was for.
	.if	DEF_EFF_VIB
		LDA	#<VAL_SYN_MODINC
		LDX	#>VAL_SYN_MODINC
		JSR	benitoSetLFOStep
	.endif

		RTS

