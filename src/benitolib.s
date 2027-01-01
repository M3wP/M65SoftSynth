;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;benito, as a standalone blob
;===========================================================
;
;This is the engine with no program around it: no keyboard, no screen,
;no MIDI file reader and no network.  It links at $2000 and puts a JUMP
;TABLE at its very first byte, so an embedder calls it through fixed
;addresses and never has to know where anything moved to.
;
;	benitolib.inc carries those addresses as equates.  They are a
;	PUBLISHED CONTRACT: an entry never changes slot, a new one
;	takes the next reserved slot, and a slot whose feature was
;	built out still answers - with carry set - rather than
;	crashing.  That is why the table is JMPs rather than a list of
;	addresses: the targets move on every build and the table does
;	not.
;
;WHAT IS AND IS NOT HERE, honestly, because a table full of entries
;that do nothing is worse than a short one:
;
;	INIT, SHUTDOWN, POLL, EVENT and CAPS are REAL.
;
;	PLAY, STOP, LOADBANK, LOADFILE and SETTEMPO are STUBS that
;	return carry set.  They need a song reader and a bank loader,
;	which are felicity's and scott's and are not in the blob yet.
;	An embedder can still make sound: a note on for a channel with
;	no patch takes benito's DEFAULT patch, which is what makes
;	EVENT useful on its own.
;
;There is no BSS anywhere in this tree, so every byte of engine state
;is initialised data inside this image.  Loading the blob again is
;therefore a complete reset, and INIT re-initialising is belt and
;braces rather than the only path.

	.setcpu		"4510"
	.feature	leading_dot_in_identifiers, loose_string_term

;	The diagnostics reach into quincy and basil, which are not here.
	.ifndef	DEF_SYN_SHOW
DEF_SYN_SHOW		=	0
	.endif

;	And these three are the PLAYER's scaffolding, not the engine's.
	.ifndef	DEF_SYN_RASTDBG
DEF_SYN_RASTDBG		=	0
	.endif

	.ifndef	DEF_SYN_BEATS
DEF_SYN_BEATS		=	0
	.endif

	.ifndef	DEF_SYN_TIMES
DEF_SYN_TIMES		=	0
	.endif

;	and the bench that reads them.  It measures sandy's refill path
;	through CIA#2, and needs both the timer meters and a DAC.
	.ifndef	DEF_SYN_DMABENCH
DEF_SYN_DMABENCH	=	0
	.endif

;	The clock, and this one an embedder may well want to change.
;	PROBE by default: a game engine writer should not have to know
;	which standard the machine is running, and the note table is
;	built from the answer.
;
;	MEASURE is refused rather than silently downgraded - quincy is
;	not in the blob, and a build that thinks it calibrated and did
;	not is worse than one that would not build.
	.ifndef	DEF_SYN_CLOCK
DEF_SYN_CLOCK		=	1
	.endif

	.if	DEF_SYN_CLOCK > 2
	.error	"DEF_SYN_CLOCK must be 0 assume, 1 probe or 2 measure"
	.endif

;	This build IS the standalone blob, which is what lets the
;	capability block report a contiguous extent.  Rene and Delia
;	include the same engine and have none.
BEN_BLOB		=	1

;	The song player and the bank loader: gerald and felicity, reading
;	an image the embedder has already put in memory through evette.
;	Off, and PLAY, STOP and LOADBANK answer carry set as before.
	.ifndef	DEF_BLB_SONG
DEF_BLB_SONG		=	1
	.endif

	.if	DEF_BLB_SONG
;	Evette answers to minime's names, and the blob has no screen.
DEF_RENE_USEMINI	=	1
DEF_FEL_UI			=	0

;	loadSong copies the track out of the image, so it has to land
;	somewhere the image is not.  The patches stage from $8000000 and
;	an embedder's image goes at $8400000, george's place for its
;	MMA - which leaves the song the top 2MB.
VAL_REN_SONGSTRT	=	$08600000
VAL_REN_SONGEND		=	$08800000
	.endif

	.include	"austin.s"

;	The published contract - the jump table addresses, BEN_CONFIG
;	and the capability bits.  Included rather than restated: two
;	copies of a struct in two files is a drift waiting to happen,
;	and the copy that drifts silently is the one an embedder reads.
	.include	"benito.inc"


;===========================================================
;The jump table
;===========================================================
;
;	Sixteen slots, three bytes each, at the very front of the
;	image.  Fifteen used and one reserved; a reserved slot is an RTS
;	with carry set, so calling one on an older blob fails cleanly
;	instead of running into whatever follows.

	.code
	.org		BEN_BASE

benitoTable:
	JMP	_benLibInit			; $2000	 0  INIT
	JMP	_benLibShutdown			; $2003	 1  SHUTDOWN
	JMP	_benLibPoll			; $2006	 2  POLL
	JMP	_benLibEvent			; $2009	 3  EVENT
	JMP	_benLibPlay			; $200C	 4  PLAY
	JMP	_benLibStop			; $200F	 5  STOP
	JMP	_benLibLoadBank			; $2012	 6  LOADBANK
	JMP	_benLibLoadFile			; $2015	 7  LOADFILE
	JMP	_benLibSetTempo			; $2018	 8  SETTEMPO
	JMP	_benLibCaps			; $201B	 9  CAPS
	JMP	_benLibTick			; $201E	10  TICK
	JMP	_benLibWhere			; $2021	11  WHERE
	JMP	_benLibPlayAt			; $2024	12  PLAYAT
	JMP	_benLibPatch			; $2027	13  PATCH
	JMP	_benLibMask			; $202A	14  MASK
	JMP	_benLibNotImpl			; $202D	15  reserved

	.assert	* = BEN_BASE + $30, error, "The jump table is not sixteen slots"
	.assert	BEN_SOURCEAT::start = .sizeof(BEN_SOURCE), error, "BEN_SOURCEAT is a BEN_SOURCE first"
	.assert	BEN_PATCHSRC::limit = .sizeof(BEN_SOURCE), error, "BEN_PATCHSRC is a BEN_SOURCE first"


;===========================================================
;The configuration an embedder hands to INIT
;===========================================================
;
;	Copied out, so the caller does not have to keep the struct
;	alive and nothing would tell them if they did.
;
;	SIZE FIRST.  Nothing past the byte count is read, so a game
;	built against a five field struct keeps working against a
;	seven field one.

VAL_BLB_CFGMIN		=	2	; size and zppage are the minimum

;	What INIT copied, and what SHUTDOWN puts back.
valBlbZPPage:
	.byte		$00

valBlbBufPage:
	.byte		$00

valBlbFnmPage:
	.byte		$00

valBlbRingBase:
	.dword		$00000000

valBlbStageBase:
	.dword		$00000000

;	The interrupt vector as it was found.  The engine CHAINS rather
;	than replaces, so an embedder installs theirs BEFORE calling
;	INIT and keeps whatever raster they already had.
valBlbOldIRQ:
	.word		$0000

;	Set once INIT has run, so a second INIT does not save our own
;	handler as the one to chain to - which would be an infinite
;	loop the first time the timer fired.
flgBlbUp:
	.byte		$00

;	BEN_CFG_* as given.  Bit 0 is NOIRQ: the embedder owns the
;	vector and will call TICK.  Bit 1 is TICKPOLL: the sample
;	starts and refills are done in the tick, not at POLL.
valBlbFlags:
	.byte		$00

;	The modulation clock runs at VAL_SYN_MODHZ and the engine's
;	pulse is a division of it.  Without a song there is no tempo to
;	derive one from, so this is the default until SETTEMPO exists.
VAL_BLB_PULSDIV		=	2

;	CIA ticks per modulation step, one per standard.  Worked out
;	here rather than divided at run time: both are exact, and a
;	32 bit divide to arrive at a number the assembler already knows
;	is work for nothing.
VAL_BLB_TIMERP		=	VAL_BEN_CIAPALCS / VAL_SYN_MODHZ
VAL_BLB_TIMERN		=	VAL_BEN_CIANTSCS / VAL_SYN_MODHZ

;	Which standard the probe found.  Also what picks the timer
;	period below, so the two can never disagree.
flgBlbNTSC:
	.byte		$00

	.if	DEF_SYN_CLOCK >= 1
valBlbPALS:
	.dword		VAL_BEN_SIDPALCS
valBlbPALC:
	.dword		VAL_BEN_CIAPALCS
valBlbNTSCS:
	.dword		VAL_BEN_SIDNTSCS
valBlbNTSCC:
	.dword		VAL_BEN_CIANTSCS
	.endif

cntBlbPulse:
	.byte		VAL_BLB_PULSDIV

;	benitoSetLFORate is the one routine in the engine that reads a
;	player symbol.  It has no callers - its own header says so -
;	but it is still assembled when the vibrato is in, so the blob
;	supplies the value rather than carrying felicity for it.
	.if	.not	DEF_BLB_SONG
valRenMSPP:
	.dword		$00000000
	.endif

;	Set while a song owns the tick and CIA#1 runs at its rate.
flgBlbSong:
	.byte		$00

;	PLAY's .Y.  Bit 0: at the end of the track, from the top.
valBlbPlayFlg:
	.byte		$00
;	PLAYAT's loop tick, 0 for the top
valBlbLoopAt:
	.dword		$00000000

	.if	DEF_BLB_SONG
;	MASK's channels newly masked, whose notes the next tick
;	releases, and its working byte.
valBlbMaskRel0:
	.byte		$00
valBlbMaskRel1:
	.byte		$00
valBlbMaskT:
	.byte		$00
	.endif

;	Set by error, which felicity and gerald call when a load fails.
flgBlbErr:
	.byte		$00

;	PATCH's limit, read from its BEN_PATCHSRC, and spent by the test.
valBlbLimit:
	.dword		$00000000


;===========================================================
;The entries
;===========================================================

;-----------------------------------------------------------
_benLibNotImpl:
;-----------------------------------------------------------
;	Every reserved slot, and every entry whose machinery is not in
;	the blob.  Carry set means "this build cannot do that", which a
;	caller can test; falling through into the next routine would
;	mean it could not.

		SEC
		RTS


;-----------------------------------------------------------
_benLibInit:
;-----------------------------------------------------------
;	.A and .X are the low and high bytes of a BEN_CONFIG.
;
;	READ ABSOLUTELY, through self modifying code, and that is not
;	cleverness for its own sake: the struct carries the base page
;	the engine is about to move to, so at the moment it is read
;	there is no zero page the engine is allowed to touch.  The
;	embedder's belongs to them and ours does not exist yet.

		SEI

;	The caller's page, kept for the way out.  It cannot be switched
;	yet: the page being switched TO is inside the struct that has
;	not been read.
		PHA
		TBA
		TAZ
		PLA

		STA	_benLibCfgRd + 1
		STX	_benLibCfgRd + 2

;	Nothing past the size byte is read.  A struct too short to
;	carry a base page is refused rather than guessed at.
		LDY	#BEN_CONFIG::size
		JSR	_benLibCfgRd
		CMP	#VAL_BLB_CFGMIN
		LBCC	@fail0

		STA	valBlbTmp

		LDY	#BEN_CONFIG::zppage
		JSR	_benLibCfgByte
		STA	valBlbZPPage

		LDY	#BEN_CONFIG::bufpage
		JSR	_benLibCfgByte
		STA	valBlbBufPage

		LDY	#BEN_CONFIG::fnmpage
		JSR	_benLibCfgByte
		STA	valBlbFnmPage

		LDY	#BEN_CONFIG::flags
		JSR	_benLibCfgByte
		STA	valBlbFlags

		PHZ

		LDX	#$00
@ring0:
		TXA
		CLC
		ADC	#BEN_CONFIG::ringbase
		TAY
		JSR	_benLibCfgByte
		STA	valBlbRingBase, X

		TXA
		CLC
		ADC	#BEN_CONFIG::stagebase
		TAY
		JSR	_benLibCfgByte
		STA	valBlbStageBase, X

		INX
		CPX	#$04
		BNE	@ring0

		PLZ

;	And now the base page, before anything below reads or writes
;	one.  Page 1 is the CPU stack and would put the engine's
;	pointers through the return addresses.
;	EVERY CHECK HAPPENS HERE, before the base page is switched and
;	before anything is pushed.  A refusal that jumps out of a
;	PHZ/PLZ region leaves the stack unbalanced and the RTS returns
;	to garbage - which is not a refusal, it is a crash wearing one's
;	clothes, and it tells the caller nothing at all.
		LDA	valBlbZPPage
		CMP	#$01
		LBEQ	@fail0

	.if	DEF_DEV_DAC
;	The ring base, if one was given.  Zero means leave them where
;	the build put them.
		LDA	valBlbRingBase
		ORA	valBlbRingBase + 1
		ORA	valBlbRingBase + 2
		ORA	valBlbRingBase + 3
		BEQ	@rchk0

;	$D714 takes a PAGE count, so a base with a low byte is not one
;	the hardware can express.
		LDA	valBlbRingBase
		LBNE	@fail0

;	And all four have to sit in ONE 64K bank: a channel's start and
;	end share a 16 bit end register at $D727, so a fourth ring over
;	the boundary would wrap to the bottom of the bank and play
;	whatever lives there.
		CLC
		LDA	valBlbRingBase
		ADC	#<((VAL_SND_NUMCHAN * VAL_SND_RING) - 1)
		LDA	valBlbRingBase + 1
		ADC	#>((VAL_SND_NUMCHAN * VAL_SND_RING) - 1)
		LBCS	@fail0

@rchk0:
	.endif

		LDA	valBlbZPPage
		TAB

;	The mixer first - without it the machine is silent whatever
;	the engine does.
		PHZ

		JSR	initAudio

	.if	DEF_SYN_CLOCK >= 1
;	THE CLOCK BEFORE THE ENGINE, and the order is the whole point:
;	benitoInit's first act is _benitoCalcSIDFreq, which builds the
;	note table from valBenSIDCS.  Probing afterwards would leave
;	every note tuned to the wrong standard.
;
;	$D06F bit 7 set is NTSC.  Both arms write, rather than the PAL
;	arm relying on the declared values, so a second INIT after a
;	first cannot inherit the wrong pair.
		LDA	$D06F
		AND	#$80
		BEQ	@pal0

		__REN_MOV_MEM32_MEM32	valBenSIDCS, valBlbNTSCS
		__REN_MOV_MEM32_MEM32	valBenCIACS, valBlbNTSCC

		LDA	#$FF
		STA	flgBlbNTSC

		BRA	@clk0

@pal0:
		__REN_MOV_MEM32_MEM32	valBenSIDCS, valBlbPALS
		__REN_MOV_MEM32_MEM32	valBenCIACS, valBlbPALC

		LDA	#$00
		STA	flgBlbNTSC

@clk0:
	.endif

	.if	DEF_SYN_CLOCK = 2
;	And then MEASURE, which overwrites both clocks with what this
;	machine actually runs at.  The probe above still ran, because
;	the timer period below is one of two constants and picking
;	between them wants the standard - so the TUNING is measured and
;	the modulation period is picked.  A tenth of a percent on a
;	250Hz clock is inaudible; 3.9% on the note table is two thirds
;	of a semitone.
;
;	Two seconds, which is why this is a choice and not the default.
;
;	It ends with CLI - right for a program calling it at startup,
;	wrong here, where everything below is still being set up.
		PHZ
		JSR	quincyAutoCal
		PLZ

		SEI
	.endif

		JSR	benitoInit

	.if	DEF_DEV_DAC
;	Where the rings go, if the caller had an opinion.  BEFORE
;	sandyInit, which arms the hardware from this table.
;
;	Zero is "leave them where they were built" - what a caller with
;	nothing to say gets, and what george passes.
		LDA	valBlbRingBase
		ORA	valBlbRingBase + 1
		ORA	valBlbRingBase + 2
		ORA	valBlbRingBase + 3
		BEQ	@rngd0

		LDA	valBlbRingBase
		STA	valBlbTmp32
		LDA	valBlbRingBase + 1
		STA	valBlbTmp32 + 1
		LDA	valBlbRingBase + 2
		STA	valBlbTmp32 + 2
		LDA	valBlbRingBase + 3
		STA	valBlbTmp32 + 3

		LDX	#$00
		LDY	#$00

@rng0:
;	A running total rather than a multiply - each ring is one
;	stride past the last.
		LDA	valBlbTmp32
		STA	valSndRingAdr0, X
		LDA	valBlbTmp32 + 1
		STA	valSndRingAdr0 + 1, X
		LDA	valBlbTmp32 + 2
		STA	valSndRingAdr0 + 2, X
		LDA	valBlbTmp32 + 3
		STA	valSndRingAdr0 + 3, X

		CLC
		LDA	valBlbTmp32
		ADC	#<VAL_SND_RING
		STA	valBlbTmp32
		LDA	valBlbTmp32 + 1
		ADC	#>VAL_SND_RING
		STA	valBlbTmp32 + 1
		LDA	valBlbTmp32 + 2
		ADC	#$00
		STA	valBlbTmp32 + 2
		LDA	valBlbTmp32 + 3
		ADC	#$00
		STA	valBlbTmp32 + 3

		INX
		INX
		INX
		INX

		INY
		CPY	#VAL_SND_NUMCHAN
		BNE	@rng0

@rngd0:
		JSR	sandyInit
	.endif

		PLZ

;	Take the interrupt, saving what was there.  Only the FIRST
;	INIT saves: a second one would chain to our own handler.
;	NOIRQ means the embedder owns the vector and will call TICK -
;	which is the only thing that works for a BANKED engine, since
;	_benLibIRQ would otherwise be mapped out when the CIA fired.
		LDA	valBlbFlags
		AND	#BEN_CFG_NOIRQ
		BNE	@vecd0

		LDA	flgBlbUp
		BNE	@vec0

		LDA	VEC_CPU_IRQ
		STA	valBlbOldIRQ
		LDA	VEC_CPU_IRQ + 1
		STA	valBlbOldIRQ + 1

		LDA	#$FF
		STA	flgBlbUp

@vec0:
		LDA	#<_benLibIRQ
		STA	VEC_CPU_IRQ
		LDA	#>_benLibIRQ
		STA	VEC_CPU_IRQ + 1

@vecd0:

;	CIA#1 Timer B at the modulation rate.  The engine programs its
;	own timer because it has to: DEF_SND_USEALARM puts the audio
;	DMA alarm on this same line, and an unacknowledged one does not
;	go unnoticed, it re-enters for ever.
		LDA	#%01111111
		STA	$DC0D

		LDA	#%10000010
		STA	$DC0D

		PHZ
		JSR	_benLibSetTimer
		PLZ

		LDA	#VAL_BLB_PULSDIV
		STA	cntBlbPulse

	.if	DEF_BLB_SONG
		LDA	#$00
		STA	valRenMask0
		STA	valRenMask1
		STA	valBlbMaskRel0
		STA	valBlbMaskRel1
	.endif

		TZA
		TAB

		CLI

		CLC
		RTS

@fail0:
		TZA
		TAB

		CLI

		SEC
		RTS


;-----------------------------------------------------------
_benLibCfgByte:
;-----------------------------------------------------------
;	Field at offset .Y of the config, or zero if the struct stopped
;	before it.  .X survives; .Y does not.
;
;	This is what makes the struct growable: a caller built against
;	an older, shorter one gets zero for everything it never knew
;	about, and zero is the "not supplied" answer for every field.

		CPY	valBlbTmp
		BCS	@none0

		JMP	_benLibCfgRd

@none0:
		LDA	#$00
		RTS

valBlbTmp:
	.byte		$00

;	The running ring address while INIT places them.
valBlbTmp32:
	.dword		$00000000


;-----------------------------------------------------------
_benLibCfgRd:
;-----------------------------------------------------------
;	Byte .Y of the config, read ABSOLUTELY.  The operand is patched
;	by INIT, because at the moment the struct is read there is no
;	zero page the engine may use: the caller's is theirs, and ours
;	is whatever the struct is about to name.

		LDA	$FFFF, Y

		RTS


;-----------------------------------------------------------
_benLibShutdown:
;-----------------------------------------------------------
;	Put the interrupt back and stop everything sounding.
;
;	Without this a game that returns to its menu leaves a vector
;	pointing into an engine nobody is talking to - and it fails
;	long after the code that caused it.

		SEI

		TBA
		TAZ
		LDA	valBlbZPPage
		TAB

;	Silence whatever the engine took the vector for, or not - it
;	is sounding either way and has to stop.
		PHZ
		JSR	benitoStop
		PLZ

;	And put the vector back ONLY if it was ours to take.  flgBlbUp
;	is set by INIT and only on the path that saved one, so an
;	embedder who kept the vector gets it left alone.
		LDA	flgBlbUp
		BEQ	@exit0

		LDA	valBlbOldIRQ
		STA	VEC_CPU_IRQ
		LDA	valBlbOldIRQ + 1
		STA	VEC_CPU_IRQ + 1

		LDA	#$00
		STA	flgBlbUp

@exit0:
		TZA
		TAB

		CLI

		CLC
		RTS


;-----------------------------------------------------------
_benLibPoll:
;-----------------------------------------------------------
;	Called from the embedder's main loop, as often as it likes.
;
;	Only the sample streamer needs it, and only when a ring is
;	running dry - so with no DAC in the build this is an RTS and
;	an embedder can call it anyway.

		TBA
		TAZ
		LDA	valBlbZPPage
		TAB

	.if	DEF_DEV_DAC
		PHZ
		JSR	sandyPoll
		PLZ
	.endif

		TZA
		TAB

		CLC
		RTS


;-----------------------------------------------------------
_benLibEvent:
;-----------------------------------------------------------
;	A MIDI message: status in .A, the two data bytes in .X and .Y.
;
;	QUEUED rather than dispatched, which is the entire point.  The
;	engine's tick may be inside benitoEvent for a song at this
;	exact moment, and they share valBenBuf0 and the current
;	channel; a game calling straight in would collide on all of it
;	and the symptom would be an occasional wrong note.
;
;	Carry set means the queue was full and the message was DROPPED
;	- the right answer for a sound effect, and the wrong one to
;	hide.

		PHA
		TBA
		TAZ
		LDA	valBlbZPPage
		TAB
		PLA

		PHZ
		JSR	benitoQueueEvent
		PLZ

		TZA
		TAB

		RTS


;-----------------------------------------------------------
_benLibCaps:
;-----------------------------------------------------------
;	Address of the capability block in .A and .X, carry clear.
;
;	Size first, so a caller reads the length and stops.  What is in
;	it is assembled from the RESOLVED build flags, so it cannot
;	disagree with the blob it sits in.

		LDA	#<recBenCaps
		LDX	#>recBenCaps

		CLC
		RTS


	.if	DEF_BLB_SONG
;-----------------------------------------------------------
_benLibLoadBank:
;-----------------------------------------------------------
;	The M65D device map and the M65B patches out of an image in
;	memory, which the caller has already loaded.
;
;	.A .X	IN	a BEN_SOURCE, outside the engine
;	.ST_C	OUT	Set if the size is zero or a load failed
;
;	A song stops first: the patches are about to be cleared from
;	under it.

		PHA
		TBA
		TAZ
		LDA	valBlbZPPage
		TAB
		PLA

		PHZ

		JSR	evetteSetSource
		BCS	@out0

		JSR	_benLibStopSong

		LDA	#$00
		STA	flgBlbErr

;	Rene's order: the map before the bank, because a patch lands
;	on whatever device the map gives its channel.
		JSR	resetPatches
		JSR	loadDeviceMap
		JSR	loadPatches

		LDA	flgBlbErr
		CMP	#$01

@out0:
		PLZ
		TZA
		TAB

		RTS


;-----------------------------------------------------------
_benLibPatch:
;-----------------------------------------------------------
;	Records added to the bank already loaded, while a song plays.
;
;	.A .X	IN	a BEN_PATCHSRC, outside the engine
;	.ST_C	OUT	Set if the size is zero, the staging would
;			reach the limit, or the image would not read
;
;	LOADBANK's loaders without its stop and resetPatches, so the
;	staging cursor carries on from where the bank left it.  The
;	limit is read here, self modifying as evette reads the source.

		STA	@rd0 + 1
		STX	@rd0 + 2

		PHY
		LDY	#BEN_PATCHSRC::limit + 3
@loop0:
@rd0:
		LDA	$FFFF, Y
		STA	valBlbLimit - BEN_PATCHSRC::limit, Y
		DEY
		CPY	#BEN_PATCHSRC::limit
		BCS	@loop0
		PLY

		LDA	@rd0 + 1

		PHA
		TBA
		TAZ
		LDA	valBlbZPPage
		TAB
		PLA

		PHZ

		JSR	evetteSetSource
		BCS	@out0

;	No LOADBANK yet, and the cursor is whatever INIT left.  Below
;	the staging is never right, so start it there.
		LDA	ptrPatchData + 3
		CMP	#>.hiword(VAL_REN_PBNKSTRT)
		BCS	@floor0

		LDA	#<.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData
		LDA	#>.loword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 1
		LDA	#<.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 2
		LDA	#>.hiword(VAL_REN_PBNKSTRT)
		STA	ptrPatchData + 3

@floor0:
;	limit - cursor - size - a chunk, and a borrow anywhere is a
;	refusal before a byte is written.
		SEC
		LDX	#$00
@sub0:
		LDA	valBlbLimit, X
		SBC	ptrPatchData, X
		STA	valBlbLimit, X
		INX
		TXA
		EOR	#$04
		BNE	@sub0
		BCC	@fail0

		SEC
		LDX	#$00
@sub1:
		LDA	valBlbLimit, X
		SBC	valEveSize, X
		STA	valBlbLimit, X
		INX
		TXA
		EOR	#$04
		BNE	@sub1
		BCC	@fail0

		SEC
		LDA	valBlbLimit + 1
		SBC	#>SIZ_SND_CHUNK
		LDA	valBlbLimit + 2
		SBC	#$00
		LDA	valBlbLimit + 3
		SBC	#$00
		BCC	@fail0

		LDA	#$00
		STA	flgBlbErr

;	The map before the patches, as LOADBANK: a patch lands on the
;	device the map gives its channel.  Either chunk may be absent.
		JSR	loadDeviceMap
		JSR	loadPatches

		LDA	flgBlbErr
		CMP	#$01
		BRA	@out0

@fail0:
		SEC

@out0:
		PLZ
		TZA
		TAB

		RTS


;-----------------------------------------------------------
_benLibPlayAt:
;-----------------------------------------------------------
;	PLAY from a tick part way through.
;
;	.A .X	IN	a BEN_SOURCEAT, outside the engine
;	.Y	IN	BEN_PLAY_* flags
;	.ST_C	OUT	as PLAY
;
;	The start is read here, self modifying as evette reads the
;	source, and the rest is PLAY's.

		STA	@rd0 + 1
		STX	@rd0 + 2
		STA	@rd1 + 1
		STX	@rd1 + 2

		PHY
		LDY	#BEN_SOURCEAT::start + 3
@loop0:
@rd0:
		LDA	$FFFF, Y
		STA	valRenSeek - BEN_SOURCEAT::start, Y
		DEY
		CPY	#BEN_SOURCEAT::start
		BCS	@loop0
		PLY

;	The loop's tick with BEN_PLAY_LOOPAT, else the top.
		LDA	#$00
		STA	valBlbLoopAt
		STA	valBlbLoopAt + 1
		STA	valBlbLoopAt + 2
		STA	valBlbLoopAt + 3
		TYA
		AND	#BEN_PLAY_LOOPAT
		BEQ	@from0
		PHY
		LDY	#BEN_SOURCEAT::loop + 3
@loop1:
@rd1:
		LDA	$FFFF, Y
		STA	valBlbLoopAt - BEN_SOURCEAT::loop, Y
		DEY
		CPY	#BEN_SOURCEAT::loop
		BCS	@loop1
		PLY

@from0:
		LDA	@rd0 + 1
		LDX	@rd0 + 2
		BRA	_benLibPlayFrom


;-----------------------------------------------------------
_benLibPlay:
;-----------------------------------------------------------
;	The song in an image in memory, from its first event.
;
;	.A .X	IN	a BEN_SOURCE, outside the engine
;	.Y	IN	BEN_PLAY_* flags
;	.ST_C	OUT	Set if the size is zero or it would not load
;
;	The track is copied out, so the image may be overwritten
;	afterwards and a second PLAY needs it again.  While it plays
;	CIA#1 is the song's tick; at the end of the track it loops
;	or goes back to the 250Hz clock, and EVENT keeps working
;	throughout.

		PHA
		LDA	#$00
		STA	valRenSeek
		STA	valRenSeek + 1
		STA	valRenSeek + 2
		STA	valRenSeek + 3
		STA	valBlbLoopAt
		STA	valBlbLoopAt + 1
		STA	valBlbLoopAt + 2
		STA	valBlbLoopAt + 3
		PLA

_benLibPlayFrom:
;	Read by the tick only while flgBlbSong is set, which the stop
;	below clears first.
		STY	valBlbPlayFlg

		PHA
		TBA
		TAZ
		LDA	valBlbZPPage
		TAB
		PLA

		PHZ

		JSR	evetteSetSource
		BCS	@out0

		JSR	_benLibStopSong

		JSR	loadSong

		LDA	flgRenLoad
		BEQ	@fail0

;	The events before the start, then the flags together, so no
;	tick sees one without the other.  loadSong has already set the
;	timer to the song's rate, and a tempo before the start sets it
;	again.
		SEI
		JSR	geraldSeek
		BCC	@seek0

		CLI
		BRA	@fail0

@seek0:
		LDA	#$01
		STA	flgRenPlay
		LDA	#$FF
		STA	flgBlbSong
		CLI

		CLC
		BRA	@out0

@fail0:
		JSR	_benLibStopSong

		SEC

@out0:
		PLZ
		TZA
		TAB

		RTS


;-----------------------------------------------------------
_benLibStop:
;-----------------------------------------------------------
;	The song, stopped and silenced, and the 250Hz clock back.

		TBA
		TAZ
		LDA	valBlbZPPage
		TAB

		PHZ
		JSR	_benLibStopSong
		PLZ

		TZA
		TAB

		CLC
		RTS


;-----------------------------------------------------------
_benLibStopSong:
;-----------------------------------------------------------
;	resetSong silences everything and clears the player; the
;	timer is ours to put back.

		SEI
		LDA	#$00
		STA	flgBlbSong

		JSR	resetSong

		SEI
		JSR	_benLibSetTimer
		CLI

		RTS


;-----------------------------------------------------------
error:
;-----------------------------------------------------------
;	Felicity's and gerald's, which on Rene print a line.  There is
;	no screen here, so the entry that started the load reports it.

		LDA	#$FF
		STA	flgBlbErr

		RTS


;-----------------------------------------------------------
_benLibLoadFile:
_benLibSetTempo:
;-----------------------------------------------------------
;	LOADFILE is the embedder's: the disk belongs to whoever owns
;	the KERNAL, and PLAY and LOADBANK take what they loaded.
;	SETTEMPO waits for a reason to override the file's.

		SEC
		RTS

;-----------------------------------------------------------
_benLibWhere:
;-----------------------------------------------------------
;	The song's position: its tick, from PLAYAT's start or the top,
;	and from 0 again when it loops.
;
;	.A .X .Y	OUT	the ticks, low, middle and high
;	.ST_C		OUT	Set, and the ticks 0, if no song plays

		LDA	flgBlbSong
		BEQ	@none0

;	The tick counts it; all three bytes from one moment.
		PHP
		SEI
		LDY	cntRenPos + 2
		LDX	cntRenPos + 1
		LDA	cntRenPos
		PLP

		CLC
		RTS

@none0:
		LDA	#$00
		TAX
		TAY

		SEC
		RTS


;-----------------------------------------------------------
_benLibMask:
;-----------------------------------------------------------
;	Mute and solo while a song plays: the song's notes dropped on
;	the channels in the mask.
;
;	.A	IN	channels 0-7, a bit each
;	.X	IN	channels 8-15
;	.ST_C	OUT	clear
;
;	A channel newly in it is released from the tick, as the queue
;	is, so this never calls into the synth beside it.

		PHP
		SEI
		STA	valBlbMaskT
		LDA	valRenMask0
		EOR	#$FF
		AND	valBlbMaskT
		ORA	valBlbMaskRel0
		STA	valBlbMaskRel0
		LDA	valBlbMaskT
		STA	valRenMask0

		STX	valBlbMaskT
		LDA	valRenMask1
		EOR	#$FF
		AND	valBlbMaskT
		ORA	valBlbMaskRel1
		STA	valBlbMaskRel1
		STX	valRenMask1
		PLP

		CLC
		RTS


;-----------------------------------------------------------
_benLibMaskRel:
;-----------------------------------------------------------
;	All Notes Off on each channel MASK newly masked, lowest first,
;	and none left to do.  From the tick.

		LDX	#$00
@ch0:
		LSR	valBlbMaskRel1
		ROR	valBlbMaskRel0
		BCC	@next0

		PHX
		TXA
		ORA	#$B0
		STA	valBenBuf0
		LDA	#123
		STA	valBenBuf0 + 1
		LDA	#$00
		STA	valBenBuf0 + 2
		JSR	benitoEvent
		PLX

@next0:
		INX
		CPX	#$10
		BCC	@ch0
		RTS

	.else
;-----------------------------------------------------------
_benLibPlay:
_benLibPlayAt:
_benLibStop:
_benLibLoadBank:
_benLibPatch:
_benLibLoadFile:
_benLibSetTempo:
_benLibWhere:
_benLibMask:
;-----------------------------------------------------------
;	Built without DEF_BLB_SONG.  Carry set, so a caller can test
;	rather than guess.  EVENT still makes sound: a note on for a
;	channel with no patch takes benito's default.

		SEC
		RTS
	.endif


;-----------------------------------------------------------
_benLibSetTimer:
;-----------------------------------------------------------
;	CIA#1's two timers are ONE 32 bit counter: Timer A counts phi
;	and is the low word, Timer B counts A's underflows and is the
;	high word.  Both halves have to be written or the period is
;	half whatever was there before.
;
;	Both counts are worked out at assembly time and the standard
;	picks between them, so the timer and the note table can never
;	disagree about which machine this is.
;
;	What this still does NOT do is MEASURE.  A core whose dividers
;	are not the stock ones is out by however much they differ, and
;	only quincyAutoCal catches that - DEF_SYN_CLOCK=2, which needs
;	quincy linked in.

		LDA	flgBlbNTSC
		BEQ	@pal1

		LDA	#<VAL_BLB_TIMERN
		STA	$DC04
		LDA	#>VAL_BLB_TIMERN
		STA	$DC05

		LDA	#<(VAL_BLB_TIMERN >> 16)
		STA	$DC06
		LDA	#>(VAL_BLB_TIMERN >> 16)
		STA	$DC07

		BRA	@tmr1

@pal1:
		LDA	#<VAL_BLB_TIMERP
		STA	$DC04
		LDA	#>VAL_BLB_TIMERP
		STA	$DC05

		LDA	#<(VAL_BLB_TIMERP >> 16)
		STA	$DC06
		LDA	#>(VAL_BLB_TIMERP >> 16)
		STA	$DC07

@tmr1:

;	Timer B counts Timer A underflows, force load, start.
;	NOT PBON (bit 1).  That puts Timer B's output on PB7, which
;	is bit 7 of $DC01 - the row the KERNAL reads for STOP.  In
;	pulse mode it sits low, so STOP looks held, and the KERNAL's
;	NMI handler answers with a warm start or, mid SYS, the monitor.
		LDA	#%01010001
		STA	$DC0F

;	Timer A counts system phi, force load, start
		LDA	#%00010001
		STA	$DC0E

		RTS


;-----------------------------------------------------------
_benLibIRQ:
;-----------------------------------------------------------
;	The engine's tick, and the one entry an embedder never makes.
;
;	IT IS ENTERED ASYNCHRONOUSLY, with the base page set to
;	whatever the embedder's foreground code was using - so the
;	base page has to be saved and switched HERE as well as in the
;	jump table, and getting that wrong would read every engine
;	pointer out of the caller's memory.
;
;	Chains rather than returns.  The registers go back exactly as
;	the interrupt left them, so the handler we chain to sees a
;	fresh entry and does its own RTI.

		PHP
		PHA
		PHX
		PHY
		PHZ

		CLD

		TBA
		PHA

		LDA	valBlbZPPage
		TAB

		JSR	_benLibTickBody

		PLA
		TAB

		PLZ
		PLY
		PLX
		PLA
		PLP

		JMP	(valBlbOldIRQ)


;-----------------------------------------------------------
_benLibTick:
;-----------------------------------------------------------
;	The jump table's TICK, for an embedder who took BEN_CFG_NOIRQ
;	and owns the vector themselves - which is the ONLY thing that
;	works for a banked engine, since _benLibIRQ above would be
;	mapped out at the moment the CIA fired.
;
;	Their handler has already saved the registers, so this saves
;	only the base page and returns rather than chaining.

		TBA
		TAZ

		LDA	valBlbZPPage
		TAB

		PHZ
		JSR	_benLibTickBody
		PLZ

		TZA
		TAB

		CLC
		RTS


;-----------------------------------------------------------
_benLibTickBody:
;-----------------------------------------------------------
;	Everything the engine does on an interrupt, with the base page
;	already switched and nothing saved.  Shared, so the two callers
;	cannot drift - and reading the CIA is IN HERE deliberately: the
;	engine programs the timers, so the engine works out whether
;	they fired.  A shim that had to know would break the day the
;	engine changed timer.

	.if	DEF_BLB_SONG
;	MASK's newly masked channels, released before anything plays.
		LDA	valBlbMaskRel0
		ORA	valBlbMaskRel1
		BEQ	@nomask0
		JSR	_benLibMaskRel
@nomask0:
	.endif

;	The audio DMA alarm shares this line, and reading $DC0D below
;	acknowledges only the CIA - so this runs whether or not the
;	timer was the source.
	.if	DEF_BLB_SONG
;	A song owns the tick while it plays, timer included.  The track
;	ending - or failing - clears flgRenPlay, and the clock goes back
;	to 250Hz for the events, unless PLAY asked for a loop.
		LDA	flgBlbSong
		BEQ	@plain0

		JSR	geraldTick
		JSR	_benLibTickPoll

		LDA	flgRenPlay
		BNE	@song0

;	A loop only from the end of the track.  flgRenRsrt is set by
;	the end of track meta event and by nothing else, so a track
;	that failed stops.
		LDA	valBlbPlayFlg
		AND	#BEN_PLAY_LOOP
		BEQ	@end0
		LDA	flgRenRsrt
		BEQ	@end0

		JSR	geraldRestart
		BCS	@end0

;	PLAYAT's loop tick: the events before it again, as its start.
		LDA	valBlbLoopAt
		ORA	valBlbLoopAt + 1
		ORA	valBlbLoopAt + 2
		ORA	valBlbLoopAt + 3
		BEQ	@song0
		__REN_MOV_MEM32_MEM32	valRenSeek, valBlbLoopAt
		JSR	geraldSeek
		BCC	@song0

@end0:
		LDA	#$00
		STA	flgBlbSong
		STA	flgRenLoad

		JSR	_benLibSetTimer

@song0:
		RTS

@plain0:
	.endif

	.if	DEF_DEV_DAC
		JSR	sandyIRQ
	.endif

		LDA	$DC0D
		AND	#$02
		BEQ	@out0

;	Everything a game queued since the last tick.  BEFORE the
;	engine's own walks, so an effect fired this frame is heard on
;	this tick rather than the next.
		JSR	benitoDrainEvents
		JSR	_benLibTickPoll

;	The tempo tick, divided down from the modulation clock.  It is
;	the SID's wave and pulse tables and nothing else, so a build
;	with neither has no reason to run it at all.
	.if	DEF_EFF_PULSECLK
		DEC	cntBlbPulse
		BNE	@mod0

		LDA	#VAL_BLB_PULSDIV
		STA	cntBlbPulse

		JSR	benitoPulse

@mod0:
	.endif

;	And the modulation walk, at the rate it is calibrated for.
	.if	DEF_EFF_MODCLK
		JSR	benitoModulate
	.endif

@out0:
		RTS


;-----------------------------------------------------------
_benLibTickPoll:
;-----------------------------------------------------------
;	With BEN_CFG_TICKPOLL, the sample starts this tick asked for
;	and the refills owed are done here rather than at POLL.

	.if	DEF_DEV_DAC
		LDA	valBlbFlags
		AND	#BEN_CFG_TICKPOLL
		BEQ	@out0

		JSR	sandyTick

@out0:
	.endif
		RTS


;===========================================================
;The engine
;===========================================================

	.include	"benito.s"

	.if	DEF_DEV_DAC
	.include	"sandy.s"
	.include	"amy.s"
	.endif

	.if	DEF_DEV_SID
	.include	"robbie.s"
	.endif

	.if	DEF_DEV_OPL
	.include	"herbie.s"
	.endif

;	The mixer.  initAudio is what routes anything to the speakers,
;	and setCoefficient is the only thing herbie reaches out of the
;	engine for.
	.include	"munch.s"

;	The calibration.  Seventeen measurement routines with no
;	dependency outside themselves; everything in quincy that needs
;	a screen is behind DEF_SYN_SHOW, which is off here.
	.if	DEF_SYN_CLOCK = 2
	.include	"quincy.s"
	.endif

;	The bank loader, the player and the image they read.
	.if	DEF_BLB_SONG
	.include	"felicity.s"
	.include	"gerald.s"
	.include	"evette.s"
	.endif

;	One past the last byte, reported through BEN_CAP_END so a shim
;	knows how much to map without being built against this blob.
benitoTop:

;	Four 8K blocks are the most phyllis maps.
	.assert	* - BEN_BASE <= $8000, error, "The engine blob is over 32K, more than phyllis can map"
