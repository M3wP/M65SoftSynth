;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;phyllis - the shim between a banked engine and its caller
;
;-----------------------------------------------------------
;
;Benito is linked at $2000 and can live anywhere in the first
;megabyte.  Phyllis is what makes those the same thing: it is
;RESIDENT, it owns the interrupt vector, and it MAPs the
;engine in around every call and out again afterwards.
;
;Its jump table mirrors benito's slot for slot, so an
;embedder changes BEN_ to PHY_ and nothing else.
;
;-----------------------------------------------------------
;WHY A SHIM AT ALL
;
;A banked engine CANNOT own $FFFE.  The vector would point
;inside the blob, and the moment the blob is mapped out that
;address holds whatever replaced it - the CIA fires and the
;CPU executes somebody else's bytes.  So phyllis takes the
;vector, and calls BEN_TICK from a handler that is never
;mapped away.
;
;-----------------------------------------------------------
;WHY IT HAS TO BE TOLD THE CALLER'S MAP
;
;The MAP registers are WRITE ONLY as far as the CPU goes, so
;phyllis cannot restore "whatever the caller had" - it has to
;be given it.  Four bytes in the config, and they are what
;every call returns to.
;
;M3wP's, 2026-09-09: the HYPERVISOR can read them back, with
;trap $74 - LDY #page / LDA #$74 / STA $D640 / CLV - which
;writes the six bytes of MAP state to page:00 through
;page:05.  Hideously slow, so nowhere near a per-call option,
;but INIT happens once.
;
;THAT IS WHERE THIS SHOULD END UP: phyllis reading the
;caller's map itself, so an embedder does not have to know
;its own and cannot get it wrong.  Not built yet, because the
;order of those six bytes has not been confirmed on hardware
;and guessing it would put the caller back somewhere else.
;
;-----------------------------------------------------------
;WHAT AN EMBEDDER MUST NOT DO
;
;NOT FROM AN NMI HANDLER.  Interrupts run during a call -
;the shim counts how deep it is and only the outermost maps -
;but that counting is done with IRQs held off for the few
;cycles it takes, and NMI cannot be masked that way.  An NMI
;handler must not call the engine.
;
;NOT FROM TWO THREADS.  There is one depth count and one set
;of scratch; the interrupt is allowed in because it has its
;own path and only ever calls TICK.
;
;ANYTHING BENITO READS HAS TO BE OUTSIDE THE MAPPED WINDOW.
;A buffer at $3000 is invisible for the duration of a call,
;because benito is sitting on it.  Phyllis solves this for
;the one case it can - it copies the BEN_CONFIG into its own
;resident scratch at INIT - but an event queue or a file name
;is the embedder's problem.
;
;NOR ANYTHING YOUR IRQ HANDLER RUNS OR READS.  Phyllis chains
;to it, and an interrupt during a call reaches it with the
;engine still mapped.
;
;===========================================================


	.setcpu		"4510"
	.feature	leading_dot_in_identifiers, loose_string_term

	.include	"benito.inc"

;	PHY_BASE, the slot addresses and PHY_CONFIG all come from
;	here - the same file an embedder includes, so there is
;	only one of each to be wrong.
	.include	"phyllis.inc"



;Phyllis's zero page.  Six bytes, and $F0 because austin's map
;documents nothing above the loader at $DE-$E3 and tony holds
;$D4-$DD - so a program can carry both.
	.ifndef	VAL_PHY_ZPBASE
VAL_PHY_ZPBASE		=	$F0
	.endif

ptrPhyCfg		=	VAL_PHY_ZPBASE + $00
ptrPhyCaps		=	VAL_PHY_ZPBASE + $02
ptrPhyBen		=	VAL_PHY_ZPBASE + $04

	.assert	VAL_PHY_ZPBASE >= $02 && VAL_PHY_ZPBASE <= $FA, error, "VAL_PHY_ZPBASE leaves page zero"


;The window, which is benito's link address and the 8K blocks
;above it, as many as the engine reports it needs: $2000 to
;$9FFF at most.
VAL_PHY_WNDBASE		=	$2000

;The most it can map.  Block 0 is the caller's - their stack,
;their vectors, their own code.  Blocks 1-3 are MAPLO's and
;block 4, $8000, is MAPHI's, and MAP has one offset for each
;half: so a fourth is mapped only when the caller's MAPHI
;maps nothing, or the engine's offset would move it.
VAL_PHY_BLKMAX		=	4

	.assert	PHY_BASE < VAL_PHY_WNDBASE || PHY_BASE >= VAL_PHY_WNDBASE + VAL_PHY_BLKMAX * $2000, error, "phyllis is inside the window it maps"

VAL_PHY_CFGSIZE		=	.sizeof(PHY_CONFIG)


;===========================================================
;	The table.  Sixteen slots, three bytes each, mirroring
;	benito's exactly - PHY_BASE + n is BEN_BASE + n.
;===========================================================

	.org	PHY_BASE

phyllisTable:
	JMP	_phyInit			; $F000	 0  INIT
	JMP	_phySlot01			; $F003	 1  SHUTDOWN
	JMP	_phySlot02			; $F006	 2  POLL
	JMP	_phySlot03			; $F009	 3  EVENT
	JMP	_phySlot04			; $F00C	 4  PLAY
	JMP	_phySlot05			; $F00F	 5  STOP
	JMP	_phySlot06			; $F012	 6  LOADBANK
	JMP	_phySlot07			; $F015	 7  LOADFILE
	JMP	_phySlot08			; $F018	 8  SETTEMPO
	JMP	_phySlot09			; $F01B	 9  CAPS
	JMP	_phySlot10			; $F01E	10  TICK
	JMP	_phySlot11			; $F021	11  reserved
	JMP	_phySlot12			; $F024	12  reserved
	JMP	_phySlot13			; $F027	13  reserved
	JMP	_phySlot14			; $F02A	14  reserved
	JMP	_phySlot15			; $F02D	15  reserved

	.assert	* = PHY_BASE + $30, error, "The shim table is not sixteen slots"


;===========================================================
;	State.  All of it resident, because none of it can be
;	read while the engine is mapped over it.
;===========================================================

;MAPLO's selection nibble for the blocks at $2000, $4000 and
;$6000.  Bit 0 is the block at $0000, so the first one we want
;is bit 1 - and the table is indexed by how many blocks the
;engine actually turns out to need.  Four is all of MAPLO's
;and MAPHI's $8000: see _phyInMap.
;
;BELOW THE TABLE, and everything else is too: .org sets the
;address counter but does not move the segment, so anything
;emitted above it lands at PHY_BASE and pushes the jump table
;along.  The assert cannot see that - it measures from the
;org - so the check that matters is the first three bytes of
;the linked binary being a JMP.
tabPhyBlkSel:
	.byte		$00		; 0 blocks - refused
	.byte		$02		; $2000
	.byte		$06		; $2000-$5FFF
	.byte		$0E		; $2000-$7FFF
	.byte		$0E		; and MAPHI's $8000


;The map that brings the engine in.  Built at INIT from the
;engine address and the size it reports.  MAPHI is the
;caller's unless the engine needs a fourth block.
valPhyInA:
	.byte		$00
valPhyInX:
	.byte		$00
valPhyInY:
	.byte		$00
valPhyInZ:
	.byte		$00

;The caller's map, which every call puts back.
valPhyOutA:
	.byte		$00
valPhyOutX:
	.byte		$00
valPhyOutY:
	.byte		$00
valPhyOutZ:
	.byte		$00

;The most blocks this caller lets us map: VAL_PHY_BLKMAX, or
;three if their MAPHI maps anything.
valPhyMax:
	.byte		$00

;Registers across a call.  MAP eats all four, so they go here
;on the way in and come back before the JSR.
valPhySavA:
	.byte		$00
valPhySavX:
	.byte		$00
valPhySavY:
	.byte		$00
valPhySavZ:
	.byte		$00

;The caller's interrupt flag across a call.  Not on the
;stack, because it has to be put back without disturbing the
;carry the engine answered with.
valPhySavI:
	.byte		$00

;How many calls deep.  The engine is mapped while this is non
;zero, and only the outermost call maps or unmaps.
valPhyDepth:
	.byte		$00

;Set once INIT has succeeded.  Until then nothing may map.
flgPhyUp:
	.byte		$00

;The engine's offset from the window, as MAP wants it: low
;byte is offset bits 15-8, high nibble of the second is bits
;19-16.
valPhyOffs:
	.word		$0000

;BEN_CAP_END, then the block count derived from it.
valPhyEnd:
	.word		$0000
valPhySegs:
	.byte		$00

;The caller's interrupt vector, and ours in its place.
valPhyOldIRQ:
	.word		$0000

;The capability block, COPIED.  The engine hands back a
;pointer into itself and phyllis maps the engine out before
;returning, so the pointer the caller gets has to be to
;something that is still there.
VAL_PHY_CAPMAX		=	$10

recPhyCaps:
	.repeat	VAL_PHY_CAPMAX
	.byte		$00
	.endrepeat

;The engine's config, COPIED here.  The caller's own may be
;anywhere, including under the window, where benito could not
;read it.
recPhyConfig:
	.repeat	$20
	.byte		$00
	.endrepeat


;===========================================================
;	The far call
;===========================================================

;-----------------------------------------------------------
_phyMapIn:
;	Engine in.  Trashes A, X, Y and Z, which is why every
;	caller saves them first.
;-----------------------------------------------------------
		LDA	valPhyInA
		LDX	valPhyInX
		LDY	valPhyInY
		LDZ	valPhyInZ

		MAP
;	NOTHING BUT RTS AFTER EOM.  EOM assembles as NOP, which
;	is also the 45GS02 prefix for 32 bit indirect addressing,
;	so a load or a store here is a load or store that might
;	not mean what it says.  Keep the next instruction dull.
		EOM
		RTS


;-----------------------------------------------------------
_phyMapOut:
;-----------------------------------------------------------
		LDA	valPhyOutA
		LDX	valPhyOutX
		LDY	valPhyOutY
		LDZ	valPhyOutZ

		MAP
;	As above: RTS, and nothing else.
		EOM
		RTS


;-----------------------------------------------------------
_phyEnter:
;	Map, if nobody else already has.  MUST be called with
;	interrupts off: an interrupt between the map and the
;	count sees the two disagree, and acts on it.
;-----------------------------------------------------------
		LDA	valPhyDepth
		BNE	@in0

		JSR	_phyMapIn

@in0:
		INC	valPhyDepth

		RTS


;-----------------------------------------------------------
_phyLeave:
;	And unmap, if we were the outermost.  Interrupts off,
;	for the same reason.
;-----------------------------------------------------------
		DEC	valPhyDepth
		BNE	@out0

		JMP	_phyMapOut

@out0:
		RTS


;-----------------------------------------------------------
_phySave:
;-----------------------------------------------------------
		STA	valPhySavA
		STX	valPhySavX
		STY	valPhySavY
		TZA
		STA	valPhySavZ

		RTS


;-----------------------------------------------------------
_phyRestore:
;	LDZ cannot address zero page, so these are absolute -
;	which they are anyway, phyllis having no zero page.
;-----------------------------------------------------------
		LDA	valPhySavZ
		TAZ
		LDY	valPhySavY
		LDX	valPhySavX
		LDA	valPhySavA

		RTS


;-----------------------------------------------------------
_phyFar:
;	The whole of the shim.  The engine's slot offset is
;	already in the JSR below, put there by the stub that
;	got us here.
;
;	.A .X .Y .Z	IN	the engine's arguments
;			OUT	the engine's results
;	.ST_C		OUT	the engine's carry
;-----------------------------------------------------------
		JSR	_phySave

;	Interrupts off for the MAP and the COUNT only - see
;	_phyEnter - and back on for the call itself, which may be
;	two seconds of clock measurement.
		JSR	_phyHoldIRQ
		JSR	_phyEnter
		JSR	_phyRestore
		JSR	_phyFreeIRQ

_phyJSR:
		JSR	VAL_PHY_WNDBASE

;	Carry is the answer, so it is the first thing saved and
;	the last thing put back.
		PHP

		JSR	_phySave

		SEI
		JSR	_phyLeave

		JSR	_phyRestore

		PLP

		JMP	_phyFreeIRQ


;-----------------------------------------------------------
_phyHoldIRQ:
;	Remember the caller's interrupt flag and set it, for the
;	few cycles it takes to map and count.
;
;	Trashes A, which every caller has already saved.
;-----------------------------------------------------------
		PHP
		PLA
		AND	#$04
		STA	valPhySavI

		SEI

		RTS


;-----------------------------------------------------------
_phyFreeIRQ:
;	The caller's interrupt flag back, WITHOUT touching the
;	carry the engine answered with - which is why this is not
;	a PLP.
;-----------------------------------------------------------
		PHA

		LDA	valPhySavI
		BNE	@held0

		PLA
		CLI
		RTS

@held0:
;	SEI rather than nothing, because PLP just restored the
;	ENGINE's flags - and if the engine cleared I somewhere
;	inside itself, interrupts would come back on under a
;	caller that had them off.  Neither touches carry.
		PLA
		SEI
		RTS


;-----------------------------------------------------------
;	The stubs.  Each one says which of the engine's slots
;	it is and falls into the shim.  PLA sets N and Z, which
;	is why the contract passes arguments in registers and
;	answers in carry.
;-----------------------------------------------------------

	.macro	__PHY_SLOT	slot
		PHA
		LDA	#<(VAL_PHY_WNDBASE + (slot * 3))
		STA	_phyJSR + 1
		LDA	#>(VAL_PHY_WNDBASE + (slot * 3))
		STA	_phyJSR + 2

;	THE FLAG TEST GOES IN A, NOT X.  EVENT passes arguments in
;	A, X AND Y - an LDX here destroys one of them, and the
;	engine gets a note on it cannot make sense of.  Queued,
;	drained, and silently dropped.
		LDA	flgPhyUp
		BEQ	@down0

		PLA
		JMP	_phyFar

@down0:
;	Nothing is mapped and nothing can be.  Carry set, the
;	same answer the engine gives for anything it cannot do.
		PLA
		SEC
		RTS
	.endmacro

_phySlot01:
		__PHY_SLOT	1
_phySlot02:
		__PHY_SLOT	2
_phySlot03:
		__PHY_SLOT	3
_phySlot04:
		__PHY_SLOT	4
_phySlot05:
		__PHY_SLOT	5
_phySlot06:
		__PHY_SLOT	6
_phySlot07:
		__PHY_SLOT	7
_phySlot08:
		__PHY_SLOT	8
_phySlot09:
;-----------------------------------------------------------
;	CAPS, and the one slot that is not a plain trampoline.
;
;	.A .X	OUT	the capability block, in RESIDENT memory
;	.ST_C	OUT	Set if the engine is not up
;-----------------------------------------------------------
		LDA	flgPhyUp
		BNE	@up0

		SEC
		RTS

@up0:
;	CAPS maps on its own rather than through _phyFar, so it
;	counts on its own too.
		JSR	_phyHoldIRQ
		JSR	_phyEnter
		JSR	_phyFreeIRQ

		JSR	VAL_PHY_WNDBASE + (9 * 3)

		STA	ptrPhyCaps
		STX	ptrPhyCaps + 1

;	Zero page is never in the window, so the pointer itself
;	is readable - it is what it POINTS AT that is about to
;	go away.
		LDY	#$00
		LDA	(ptrPhyCaps), Y
		TAX

		CPX	#(VAL_PHY_CAPMAX + 1)
		BCC	@sz0
		LDX	#VAL_PHY_CAPMAX

@sz0:
@loop0:
		LDA	(ptrPhyCaps), Y
		STA	recPhyCaps, Y
		INY
		DEX
		BNE	@loop0

		SEI
		JSR	_phyLeave

		LDA	#<recPhyCaps
		LDX	#>recPhyCaps

		CLC
		JMP	_phyFreeIRQ
_phySlot10:
		__PHY_SLOT	10
_phySlot11:
		__PHY_SLOT	11
_phySlot12:
		__PHY_SLOT	12
_phySlot13:
		__PHY_SLOT	13
_phySlot14:
		__PHY_SLOT	14
_phySlot15:
		__PHY_SLOT	15


;===========================================================
;	INIT
;===========================================================

;-----------------------------------------------------------
_phyInit:
;	.A		IN	PHY_CONFIG addr lo
;	.X		IN	PHY_CONFIG addr hi
;	.ST_C	OUT	Set if refused
;-----------------------------------------------------------
		STA	ptrPhyCfg
		STX	ptrPhyCfg + 1

;	Everything is checked BEFORE anything is mapped or
;	pushed.  A refusal that has already changed the map
;	leaves the caller looking at the engine instead of
;	their own code, which is not a refusal.
		LDY	#PHY_CONFIG::size
		LDA	(ptrPhyCfg), Y
		CMP	#VAL_PHY_CFGSIZE
		LBCC	@fail0

;	The caller's map, taken first because it is what a
;	refusal from here on has to return to.
		LDY	#PHY_CONFIG::maplo_a
		LDA	(ptrPhyCfg), Y
		STA	valPhyOutA
		INY
		LDA	(ptrPhyCfg), Y
		STA	valPhyOutX
		INY
		LDA	(ptrPhyCfg), Y
		STA	valPhyOutY
		INY
		LDA	(ptrPhyCfg), Y
		STA	valPhyOutZ

;	A fourth block only if the caller's MAPHI selects none of
;	its own.
		LDX	#VAL_PHY_BLKMAX
		AND	#$F0
		BEQ	@max0
		LDX	#$03
@max0:
		STX	valPhyMax

;	The engine's offset from the window.  A MAP offset is a
;	multiple of $100 and tops out at $FFF00, so the engine
;	has to be page aligned and inside the first megabyte -
;	attic is out of reach by design, not by oversight.
		LDY	#PHY_CONFIG::engine
		LDA	(ptrPhyCfg), Y
		LBNE	@fail0

		SEC
		INY
		LDA	(ptrPhyCfg), Y
		SBC	#>VAL_PHY_WNDBASE
		STA	valPhyOffs
		INY
		LDA	(ptrPhyCfg), Y
		SBC	#$00
		STA	valPhyOffs + 1
		INY
		LDA	(ptrPhyCfg), Y
		SBC	#$00
		LBNE	@fail0

		LDA	valPhyOffs + 1
		AND	#$F0
		LBNE	@fail0

;	Map the most we may to bootstrap.  We cannot ask the
;	engine how big it is without it being there, so every
;	block goes in and the answer narrows them.
		LDX	valPhyMax
		JSR	_phyInMap

		LDA	#$FF
		STA	flgPhyUp

;	CAPS, through the shim, so the bootstrap map is proved
;	by the same path every other call uses.
		JSR	_phySlot09
		LBCS	@fail1

		JSR	_phyReadEnd
		LBCS	@fail1

;	Narrow to what the engine actually occupies, so a small
;	blob leaves the blocks above it to the caller.
		LDX	valPhySegs
		JSR	_phyInMap

;	The engine's own config, copied out of whatever the
;	caller keeps it in and into memory that stays visible
;	while the engine is mapped.
		JSR	_phyCopyCfg

;	NOIRQ is forced, not required.  An engine that took the
;	vector under a shim would point it into a blob that
;	gets mapped away, and there is no reason an embedder
;	would want that - phyllis calls TICK from its own
;	handler either way.
		LDA	recPhyConfig + BEN_CONFIG::flags
		ORA	#BEN_CFG_NOIRQ
		STA	recPhyConfig + BEN_CONFIG::flags

;	The engine, before the vector.
		LDA	#<recPhyConfig
		LDX	#>recPhyConfig
		JSR	_phySlot00Body
		LBCS	@fail1

;	AND THE VECTOR LAST.  Taken any earlier and an interrupt
;	arriving mid INIT would find a handler that ticks an
;	engine which is not up - which george cannot hit, holding
;	SEI throughout, but an embedder can.  It also means no
;	failure path has to put it back.
		LDA	VEC_CPU_IRQ
		STA	valPhyOldIRQ
		LDA	VEC_CPU_IRQ + 1
		STA	valPhyOldIRQ + 1

		LDA	#<_phyIRQ
		STA	VEC_CPU_IRQ
		LDA	#>_phyIRQ
		STA	VEC_CPU_IRQ + 1

		CLC
		RTS

@fail1:
		LDA	#$00
		STA	flgPhyUp

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
_phyInMap:
;	The map that brings .X blocks of the engine in.
;
;	.X	IN	blocks, 1 to valPhyMax
;-----------------------------------------------------------
		LDA	valPhyOffs
		STA	valPhyInA

;	THE SELECTION NIBBLE, not the block count.  Three blocks
;	from $2000 is %1110, and 3 is %0011 - which would map
;	everything except the address the engine is called at.
		LDA	tabPhyBlkSel, X
		ASL
		ASL
		ASL
		ASL
		ORA	valPhyOffs + 1
		STA	valPhyInX

		CPX	#$04
		BCC	@lo0

;	A fourth: MAPHI's $8000, at the same offset, as a MAP
;	offset is added to the CPU's address.
		LDA	valPhyOffs
		STA	valPhyInY
		LDA	valPhyOffs + 1
		ORA	#$10
		STA	valPhyInZ
		RTS

@lo0:
		LDA	valPhyOutY
		STA	valPhyInY
		LDA	valPhyOutZ
		STA	valPhyInZ
		RTS


;-----------------------------------------------------------
_phySlot00Body:
;	The engine's own INIT, reached only from ours - the
;	table's slot 0 is phyllis's INIT, not benito's.
;-----------------------------------------------------------
		PHA
		LDA	#<(VAL_PHY_WNDBASE + (0 * 3))
		STA	_phyJSR + 1
		LDA	#>(VAL_PHY_WNDBASE + (0 * 3))
		STA	_phyJSR + 2
		PLA

		JMP	_phyFar


;-----------------------------------------------------------
_phyReadEnd:
;	How many 8K blocks the engine occupies, out of the
;	capability block it just handed us.
;
;	.ST_C	OUT	Set if the engine reports no extent
;-----------------------------------------------------------
;	An older block that stops before BEN_CAP_END, or a
;	build that is not a standalone blob, both report
;	nothing - and phyllis has nothing to map.  Read from the
;	COPY: the original is behind the window by now.
		LDA	recPhyCaps
		CMP	#(BEN_CAP_END + 2)
		BCC	@fail0

		LDA	recPhyCaps + BEN_CAP_END
		STA	valPhyEnd
		LDA	recPhyCaps + BEN_CAP_END + 1
		STA	valPhyEnd + 1

		ORA	valPhyEnd
		BEQ	@fail0

;	Blocks, rounded up:  (end - base + $1FFF) / $2000
		SEC
		LDA	valPhyEnd
		SBC	#<VAL_PHY_WNDBASE
		STA	valPhyEnd
		LDA	valPhyEnd + 1
		SBC	#>VAL_PHY_WNDBASE
		STA	valPhyEnd + 1
		BCC	@fail0

		CLC
		LDA	valPhyEnd
		ADC	#<$1FFF
		LDA	valPhyEnd + 1
		ADC	#>$1FFF
		BCS	@fail0

		LSR
		LSR
		LSR
		LSR
		LSR

		BEQ	@fail0
		STA	valPhySegs

		LDA	valPhyMax
		CMP	valPhySegs
		BCC	@fail0

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
_phyCopyCfg:
;	The caller's BEN_CONFIG into ours, by its own size
;	byte so a longer one still copies whole.
;-----------------------------------------------------------
		LDY	#PHY_CONFIG::config
		LDA	(ptrPhyCfg), Y
		STA	ptrPhyBen
		INY
		LDA	(ptrPhyCfg), Y
		STA	ptrPhyBen + 1

		LDY	#$00
		LDA	(ptrPhyBen), Y
		TAX

@loop0:
		LDA	(ptrPhyBen), Y
		STA	recPhyConfig, Y
		INY
		DEX
		BNE	@loop0

		RTS


;===========================================================
;	The interrupt
;===========================================================

;-----------------------------------------------------------
_phyIRQ:
;	Resident, which is the entire reason phyllis exists.
;	The engine's handler would be mapped out at the moment
;	the CIA fired.
;-----------------------------------------------------------
		PHP
		PHA
		PHX
		PHY
		PHZ

		LDA	flgPhyUp
		BEQ	@out0

;	Its own path, sharing NOTHING with _phyFar.  TICK takes
;	no arguments and answers in a carry we discard, so the
;	registers on the stack above are the whole of the state -
;	no _phyJSR to overwrite, no scratch to collide with.
;
;	Already at I=1, the hardware having set it, so _phyEnter
;	and _phyLeave are safe as they stand.
		JSR	_phyEnter

		JSR	VAL_PHY_WNDBASE + (10 * 3)

		JSR	_phyLeave

@out0:
		PLZ
		PLY
		PLX
		PLA
		PLP

		JMP	(valPhyOldIRQ)


;===========================================================
