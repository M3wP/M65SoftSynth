;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;billy - phyllis for a program that keeps the KERNAL
;
;-----------------------------------------------------------
;
;The same far call as phyllis: resident, maps the engine over
;$2000 around every call, counts depth so only the outermost
;call maps.  Three things differ, all because BASIC 65 and the
;KERNAL are still running:
;
;THE VECTOR.  $FFFE is the KERNAL's ROM, and its handler saves
;A, X, Y, Z and the base page, sets the base page to 0 and
;jumps through iirq at $0314.  Billy hooks that.
;
;THE MAP.  Asked of the hypervisor, trap $74, at the outermost
;map, and put back exactly.  NOT the KERNAL's current_map: its
;far call applies a map and records it a few instructions
;apart, and an interrupt between the two put the SYS map back
;under BASIC - the BRK at $3DE2, after SYS's JSR $FF6E.  The
;KERNAL's own IRQ asks the hypervisor for the same reason.
;
;THE MATHS UNIT AND THE DMA LIST ADDRESS are BASIC's too, and
;the engine's tick uses both.  BASIC finds every two index
;array element with the multiplier, $D770 - an interrupt
;between its writing the inputs and reading the product gave
;BAD SUBSCRIPT - and the ROM sets the list address and
;triggers in separate writes.  Saved at the outermost entry
;and put back on the way out, $D70E for the low byte so that
;nothing is started.
;
;NO BASE PAGE.  Page 0 is the KERNAL's, so billy reads through
;self modifying absolute loads, as the engine's own INIT does.
;
;-----------------------------------------------------------
;THE INTERRUPT, and why it does not always chain
;
;basic_irq runs MOVSPR and PLAY's timing on EVERY call into
;the KERNAL's handler, whatever the source.  Chaining the
;engine's 250Hz tick into it would run BASIC's music and
;sprites five times fast.  So:
;
;	VIC raised it	tick, then chain - the 50/60Hz raster,
;			a collision or the lightpen is BASIC's
;	otherwise	tick, then unwind and RTI ourselves - the
;			CIA and the audio DMA alarm are the
;			engine's alone
;
;===========================================================


	.setcpu		"4510"
	.feature	leading_dot_in_identifiers, loose_string_term

	.include	"benito.inc"
	.include	"billy.inc"

	.assert	BIL_BASE < $2000 || BIL_BASE >= $8000, error, "billy is inside the window it maps"


;The KERNAL's.  system.src: iirq is the first of its indirect
;vectors.
VEC_KRN_IIRQ		=	$0314

;Hypervisor trap $74, hyppo's trap_task_get_mapping: six bytes
;to $yy00 for .Y = yy, below $7F.  MAPLO high, MAPLO low, MAPHI
;high, MAPHI low, then the two megabytes - X, A, Z, Y as MAP
;takes them.  billy.cfg ends the image below this page.
VAL_BIL_MAPBUF		=	$1E00
VAL_HYP_GETMAP		=	$74

;The window, as for phyllis.
VAL_BIL_WNDBASE		=	$2000
VAL_BIL_BLKMAX		=	3

;The built-in config, in bank 4: banks 0 and 1 are BASIC's text
;and variables and 2 and 3 are the ROM.  The engine takes 8K
;blocks 0-2 and the rings block 3, so MEM 15,0 keeps BASIC's
;graphics off both.
VAL_BIL_ENGINE		=	$00040000
VAL_BIL_RINGBASE	=	$00046000

;The first bank MAP cannot reach.  Chip RAM is 384K.
VAL_BIL_RAMTOP		=	$06

VAL_BIL_CFGSIZE		=	.sizeof(BIL_CONFIG)

;The KERNAL's jump table, for LOADFILE.
KRN_READST			=	$FFB7
KRN_CHKIN			=	$FFC6
KRN_CLRCHN			=	$FFCC
KRN_CHRIN			=	$FFCF


;===========================================================
;	The table
;===========================================================

;	A PRG, so BASIC can BLOAD it.  See billy.cfg.
	.segment	"LOADADDR"
	.word		BIL_BASE

	.code
	.org	BIL_BASE

billyTable:
	JMP	_bilInit			; $1600	 0  INIT
	JMP	_bilShutdown			; $1603	 1  SHUTDOWN
	JMP	_bilSlot02			; $1606	 2  POLL
	JMP	_bilSlot03			; $1609	 3  EVENT
	JMP	_bilPlay			; $160C	 4  PLAY
	JMP	_bilSlot05			; $160F	 5  STOP
	JMP	_bilLoadBank			; $1612	 6  LOADBANK
	JMP	_bilLoadFile			; $1615	 7  LOADFILE
	JMP	_bilSlot08			; $1618	 8  SETTEMPO
	JMP	_bilSlot09			; $161B	 9  CAPS
	JMP	_bilSlot10			; $161E	10  TICK
	JMP	_bilSlot11			; $1621	11  reserved
	JMP	_bilSlot12			; $1624	12  reserved
	JMP	_bilSlot13			; $1627	13  reserved
	JMP	_bilSlot14			; $162A	14  reserved
	JMP	_bilSlot15			; $162D	15  reserved

	.assert	* = BIL_BASE + $30, error, "The shim table is not sixteen slots"


;===========================================================
;	State, all of it resident
;===========================================================

;Selection nibble for the blocks at $2000, $4000 and $6000, by
;how many the engine needs.  Bit 0 would be block 0, which is
;the caller's.
tabBilBlkSel:
	.byte		$00
	.byte		$02
	.byte		$06
	.byte		$0E

;One page past the last mapped block, by the same count.
tabBilTopPage:
	.byte		$20
	.byte		$40
	.byte		$60
	.byte		$80

;The map in force when the outermost call or interrupt came in,
;as MAP takes it: A, X, Y, Z.
valBilMap:
	.byte		$00, $00, $00, $00

;And the multiplier's inputs, $D770-$D777, and the DMA list
;address: $D700, $D701, $D702, $D704.
valBilMath:
	.res		8
valBilDMA:
	.byte		$00, $00, $00, $00

;MAPLO that brings the engine in.  MAPHI is kept from valBilMap.
valBilInA:
	.byte		$00
valBilInX:
	.byte		$00

;Registers across a call.
valBilSavA:
	.byte		$00
valBilSavX:
	.byte		$00
valBilSavY:
	.byte		$00
valBilSavZ:
	.byte		$00

;The caller's interrupt flag across a call.
valBilSavI:
	.byte		$00

;$D030 across the outermost map.  Bit 0 puts colour RAM over
;$DC00, which BASIC's editor does, and the engine reads CIA#1
;there.  The KERNAL's own handler clears it for the same
;reason.
valBilD030:
	.byte		$00

;How many calls deep.  The engine is mapped while non zero.
valBilDepth:
	.byte		$00

;Set once the engine may be mapped.
flgBilUp:
	.byte		$00

;Set while iirq is ours.
flgBilHook:
	.byte		$00

;The engine's offset from the window, as MAP wants it.
valBilOffs:
	.word		$0000

;BEN_CAP_END, and the block count derived from it.
valBilEnd:
	.word		$0000
valBilSegs:
	.byte		$00

;iirq as it was found, which is nirq unless something else
;hooked it first.
valBilOldIRQ:
	.word		$0000

;The capability block, COPIED, because the engine's is mapped
;away by the time the caller reads it.
VAL_BIL_CAPMAX		=	$10

recBilCaps:
	.repeat	VAL_BIL_CAPMAX
	.byte		$00
	.endrepeat

;The engine's config, copied here, where the engine can see it.
VAL_BIL_BENMAX		=	$20

recBilConfig:
	.repeat	VAL_BIL_BENMAX
	.byte		$00
	.endrepeat

;What SYS $1600,0,0 gets.
recBilDefault:
	.byte		VAL_BIL_CFGSIZE
	.dword		VAL_BIL_ENGINE
	.word		recBilDefBen

recBilDefBen:
	.byte		.sizeof(BEN_CONFIG)
	.byte		$00				; zppage: pick one
	.byte		$00				; bufpage
	.byte		$00				; fnmpage
	.dword		VAL_BIL_RINGBASE
	.dword		$00000000			; stagebase
;	BASIC polls tens of milliseconds apart.
	.byte		BEN_CFG_NOIRQ | BEN_CFG_TICKPOLL

	.assert	* - recBilDefBen = .sizeof(BEN_CONFIG), error, "recBilDefBen does not match BEN_CONFIG"


;===========================================================
;	The far call
;===========================================================

;-----------------------------------------------------------
_bilMapIn:
;	Engine in at $2000, the KERNAL's MAPHI kept.  Trashes A,
;	X, Y and Z.
;-----------------------------------------------------------
		LDA	valBilInA
		LDX	valBilInX
		LDY	valBilMap + 2
		LDZ	valBilMap + 3

		MAP
;	RTS and nothing else after EOM, which is also the 45GS02's
;	32 bit addressing prefix.
		EOM
		RTS


;-----------------------------------------------------------
_bilMapOut:
;-----------------------------------------------------------
		LDA	valBilMap
		LDX	valBilMap + 1
		LDY	valBilMap + 2
		LDZ	valBilMap + 3

		MAP
		EOM
		RTS


;-----------------------------------------------------------
_bilEnter:
;	Map, if nobody else already has.  Interrupts OFF.  Trashes
;	A, X, Y and Z.
;-----------------------------------------------------------
		LDA	valBilDepth
		BNE	@in0

		LDA	$D030
		STA	valBilD030
		AND	#$FE
		STA	$D030

		JSR	_bilSaveHW
		JSR	_bilGetMap
		JSR	_bilMapIn

@in0:
		INC	valBilDepth

		RTS


;-----------------------------------------------------------
_bilGetMap:
;	The map in force now, into valBilMap.  The MAP registers
;	are write only; the hypervisor saved them on the way into
;	the trap.  I/O must be in.  Trashes A, X, Y and Z.
;-----------------------------------------------------------
		LDY	#>VAL_BIL_MAPBUF
		LDA	#VAL_HYP_GETMAP
		STA	$D640
		CLV

		LDA	VAL_BIL_MAPBUF + 1
		STA	valBilMap
		LDA	VAL_BIL_MAPBUF
		STA	valBilMap + 1
		LDA	VAL_BIL_MAPBUF + 3
		STA	valBilMap + 2
		LDA	VAL_BIL_MAPBUF + 2
		STA	valBilMap + 3

		RTS


;-----------------------------------------------------------
_bilLeave:
;	And unmap, if we were the outermost.  Interrupts OFF.
;-----------------------------------------------------------
		DEC	valBilDepth
		BNE	@out0

		JSR	_bilMapOut
		JSR	_bilRestHW

		LDA	valBilD030
		STA	$D030

@out0:
		RTS


;-----------------------------------------------------------
_bilSaveHW:
;	The maths unit's inputs and the DMA list address, into
;	valBilMath and valBilDMA.  I/O must be in.  Trashes A and X.
;-----------------------------------------------------------
		LDX	#$07
@math0:
		LDA	$D770, X
		STA	valBilMath, X
		DEX
		BPL	@math0

		LDA	$D700
		STA	valBilDMA
		LDA	$D701
		STA	valBilDMA + 1
		LDA	$D702
		STA	valBilDMA + 2
		LDA	$D704
		STA	valBilDMA + 3

		RTS


;-----------------------------------------------------------
_bilRestHW:
;	Back from valBilMath and valBilDMA.  The product follows
;	the inputs; a division restarts, and BASIC waits on
;	mathbusy for it.  $D702 clears the megabyte, so it goes
;	first.  I/O must be in.  Trashes A and X.
;-----------------------------------------------------------
		LDX	#$07
@math0:
		LDA	valBilMath, X
		STA	$D770, X
		DEX
		BPL	@math0

		LDA	valBilDMA + 2
		STA	$D702
		LDA	valBilDMA + 3
		STA	$D704
		LDA	valBilDMA + 1
		STA	$D701
		LDA	valBilDMA
		STA	$D70E

		RTS


;-----------------------------------------------------------
_bilSave:
;-----------------------------------------------------------
		STA	valBilSavA
		STX	valBilSavX
		STY	valBilSavY
		TZA
		STA	valBilSavZ

		RTS


;-----------------------------------------------------------
_bilRestore:
;-----------------------------------------------------------
		LDA	valBilSavZ
		TAZ
		LDY	valBilSavY
		LDX	valBilSavX
		LDA	valBilSavA

		RTS


;-----------------------------------------------------------
_bilFar:
;	.A .X .Y .Z	IN	the engine's arguments
;			OUT	the engine's results
;	.ST_C		OUT	the engine's carry
;-----------------------------------------------------------
		JSR	_bilSave

		JSR	_bilHoldIRQ
		JSR	_bilEnter
		JSR	_bilRestore
		JSR	_bilFreeIRQ

_bilJSR:
		JSR	VAL_BIL_WNDBASE

		PHP

		JSR	_bilSave

		SEI
		JSR	_bilLeave

		JSR	_bilRestore

		PLP

		JMP	_bilFreeIRQ


;-----------------------------------------------------------
_bilHoldIRQ:
;	Trashes A, which every caller has saved.
;-----------------------------------------------------------
		PHP
		PLA
		AND	#$04
		STA	valBilSavI

		SEI

		RTS


;-----------------------------------------------------------
_bilFreeIRQ:
;	The caller's interrupt flag back without touching carry.
;-----------------------------------------------------------
		PHA

		LDA	valBilSavI
		BNE	@held0

		PLA
		CLI
		RTS

@held0:
		PLA
		SEI
		RTS


;-----------------------------------------------------------
;	The stubs
;-----------------------------------------------------------

	.macro	__BIL_SLOT	slot
		PHA
		LDA	#<(VAL_BIL_WNDBASE + (slot * 3))
		STA	_bilJSR + 1
		LDA	#>(VAL_BIL_WNDBASE + (slot * 3))
		STA	_bilJSR + 2

;	The flag test in A: EVENT passes arguments in A, X and Y.
		LDA	flgBilUp
		BEQ	@down0

		PLA
		JMP	_bilFar

@down0:
		PLA
		SEC
		RTS
	.endmacro

_bilSlot01:
		__BIL_SLOT	1
_bilSlot02:
		__BIL_SLOT	2
_bilSlot03:
		__BIL_SLOT	3
_bilSlot05:
		__BIL_SLOT	5
_bilSlot08:
		__BIL_SLOT	8
_bilSlot10:
		__BIL_SLOT	10
_bilSlot11:
		__BIL_SLOT	11
_bilSlot12:
		__BIL_SLOT	12
_bilSlot13:
		__BIL_SLOT	13
_bilSlot14:
		__BIL_SLOT	14
_bilSlot15:
		__BIL_SLOT	15


;-----------------------------------------------------------
_bilSlot09:
;	CAPS, copied out before the engine goes away.
;
;	.A .X	OUT	the capability block, in RESIDENT memory
;	.ST_C	OUT	Set if the engine is not up
;-----------------------------------------------------------
		LDA	flgBilUp
		BNE	@up0

		SEC
		RTS

@up0:
		JSR	_bilHoldIRQ
		JSR	_bilEnter
		JSR	_bilFreeIRQ

		JSR	VAL_BIL_WNDBASE + (9 * 3)

		STA	_bilCapRd + 1
		STX	_bilCapRd + 2

		LDY	#$00
		JSR	_bilCapRd
		TAX

		CPX	#(VAL_BIL_CAPMAX + 1)
		BCC	@loop0
		LDX	#VAL_BIL_CAPMAX

@loop0:
		JSR	_bilCapRd
		STA	recBilCaps, Y
		INY
		DEX
		BNE	@loop0

		SEI
		JSR	_bilLeave

		LDA	#<recBilCaps
		LDX	#>recBilCaps

		CLC
		JMP	_bilFreeIRQ


;-----------------------------------------------------------
_bilPlay:
;	PLAY and LOADBANK, given a BEN_SOURCE in .A and .X - or
;	A and X both zero, for whatever LOADFILE last brought in.
;	Give the zeros: SYS keeps the registers the last call
;	returned, and LOADFILE returns a byte count.
;-----------------------------------------------------------
		JSR	_bilSrcArg
		__BIL_SLOT	4

;-----------------------------------------------------------
_bilLoadBank:
;-----------------------------------------------------------
		JSR	_bilSrcArg
		__BIL_SLOT	6

;-----------------------------------------------------------
_bilSrcArg:
;-----------------------------------------------------------
		CMP	#$00
		BNE	@out0
		CPX	#$00
		BNE	@out0

		LDA	#<recBilSource
		LDX	#>recBilSource

@out0:
		RTS


;-----------------------------------------------------------
;	The three reads.  Self modifying, because there is no
;	base page of ours to put a pointer in.
;-----------------------------------------------------------
_bilCapRd:
		LDA	$FFFF, Y
		RTS

_bilCfgRd:
		LDA	$FFFF, Y
		RTS

_bilBenRd:
		LDA	$FFFF, Y
		RTS


;===========================================================
;	INIT
;===========================================================

;-----------------------------------------------------------
_bilInit:
;	.A		IN	BIL_CONFIG addr lo, or 0
;	.X		IN	BIL_CONFIG addr hi, or 0
;	.ST_C	OUT	Set if refused
;-----------------------------------------------------------
		STA	_bilCfgRd + 1
		STX	_bilCfgRd + 2

		ORA	_bilCfgRd + 2
		BNE	@cfg0

		LDA	#<recBilDefault
		STA	_bilCfgRd + 1
		LDA	#>recBilDefault
		STA	_bilCfgRd + 2

@cfg0:
;	Everything checked before anything is mapped.
		LDY	#BIL_CONFIG::size
		JSR	_bilCfgRd
		CMP	#VAL_BIL_CFGSIZE
		LBCC	@fail0

;	Page aligned, and below the top of chip RAM.
		LDY	#BIL_CONFIG::engine
		JSR	_bilCfgRd
		LBNE	@fail0

		LDY	#BIL_CONFIG::engine + 3
		JSR	_bilCfgRd
		LBNE	@fail0

		LDY	#BIL_CONFIG::engine + 2
		JSR	_bilCfgRd
		CMP	#VAL_BIL_RAMTOP
		LBCS	@fail0

;	The offset from the window, in MAP's units.
		SEC
		LDY	#BIL_CONFIG::engine + 1
		JSR	_bilCfgRd
		SBC	#>VAL_BIL_WNDBASE
		STA	valBilOffs
		LDY	#BIL_CONFIG::engine + 2
		JSR	_bilCfgRd
		SBC	#$00
		STA	valBilOffs + 1
		LBCC	@fail0

;	The engine's config, or ours.
		LDY	#BIL_CONFIG::config
		JSR	_bilCfgRd
		STA	_bilBenRd + 1
		INY
		JSR	_bilCfgRd
		STA	_bilBenRd + 2

		ORA	_bilBenRd + 1
		BNE	@ben0

		LDA	#<recBilDefBen
		STA	_bilBenRd + 1
		LDA	#>recBilDefBen
		STA	_bilBenRd + 2

@ben0:
;	Map the most to bootstrap, and narrow once the engine says
;	how big it is.
		LDA	valBilOffs
		STA	valBilInA

		LDX	#VAL_BIL_BLKMAX
		JSR	_bilSetInX

		LDA	#$FF
		STA	flgBilUp

		JSR	_bilSlot09
		LBCS	@fail1

		JSR	_bilReadEnd
		LBCS	@fail1

		LDX	valBilSegs
		JSR	_bilSetInX

		JSR	_bilCopyCfg
		LBCS	@fail1

;	NOIRQ forced: the engine's own handler would be mapped out.
		LDA	recBilConfig + BEN_CONFIG::flags
		ORA	#BEN_CFG_NOIRQ
		STA	recBilConfig + BEN_CONFIG::flags

;	Base page 0 is "pick one": the first whole page past the
;	engine, which has to be inside what is mapped.
		LDA	recBilConfig + BEN_CONFIG::zppage
		BNE	@zp0

		LDA	valBilEnd
		CMP	#$01
		LDA	valBilEnd + 1
		ADC	#$00

		LDX	valBilSegs
		CMP	tabBilTopPage, X
		LBCS	@fail1

		STA	recBilConfig + BEN_CONFIG::zppage

@zp0:
;	THE VECTOR BEFORE THE ENGINE, and with interrupts held from
;	here until the engine's INIT lets them go.  The engine arms
;	CIA#1 and ends with CLI.  If the KERNAL's handler were still
;	the one in iirq at that moment it would never read $DC0D,
;	and the CIA would re-enter it for ever.
		JSR	_bilHoldIRQ

		LDA	flgBilHook
		BNE	@hooked0

		LDA	VEC_KRN_IIRQ
		STA	valBilOldIRQ
		LDA	VEC_KRN_IIRQ + 1
		STA	valBilOldIRQ + 1

		LDA	#<_bilIRQ
		STA	VEC_KRN_IIRQ
		LDA	#>_bilIRQ
		STA	VEC_KRN_IIRQ + 1

		LDA	#$FF
		STA	flgBilHook

@hooked0:
		JSR	_bilEnter

		LDA	#<recBilConfig
		LDX	#>recBilConfig
		JSR	VAL_BIL_WNDBASE + (0 * 3)

		PHP
		SEI
		JSR	_bilLeave
		PLP

		BCS	@fail2

		CLC
		JMP	_bilFreeIRQ

@fail2:
;	PLP put back the engine's I, which its INIT cleared.
		SEI
		JSR	_bilUnhook
		JSR	_bilFreeIRQ

@fail1:
		LDA	#$00
		STA	flgBilUp

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
_bilSetInX:
;	MAPLO's high byte for .X blocks.  The selection NIBBLE,
;	not the count: three blocks from $2000 is %1110.
;-----------------------------------------------------------
		LDA	tabBilBlkSel, X
		ASL
		ASL
		ASL
		ASL
		ORA	valBilOffs + 1
		STA	valBilInX

		RTS


;-----------------------------------------------------------
_bilReadEnd:
;	How many 8K blocks the engine occupies, from the COPY of
;	its capability block.  valBilEnd keeps the address itself,
;	for the base page.
;
;	.ST_C	OUT	Set if the engine reports no extent
;-----------------------------------------------------------
		LDA	recBilCaps
		CMP	#(BEN_CAP_END + 2)
		BCC	@fail0

		LDA	recBilCaps + BEN_CAP_END
		STA	valBilEnd
		LDA	recBilCaps + BEN_CAP_END + 1
		STA	valBilEnd + 1

		ORA	valBilEnd
		BEQ	@fail0

;	Blocks, rounded up:  (end - base + $1FFF) / $2000
		SEC
		LDA	valBilEnd
		SBC	#<VAL_BIL_WNDBASE
		TAX
		LDA	valBilEnd + 1
		SBC	#>VAL_BIL_WNDBASE
		BCC	@fail0

		TAY
		CLC
		TXA
		ADC	#<$1FFF
		TYA
		ADC	#>$1FFF
		BCS	@fail0

		LSR
		LSR
		LSR
		LSR
		LSR

		BEQ	@fail0
		CMP	#(VAL_BIL_BLKMAX + 1)
		BCS	@fail0

		STA	valBilSegs

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
_bilCopyCfg:
;	The BEN_CONFIG into ours, by its own size byte.
;
;	.ST_C	OUT	Set if it is empty or too long
;-----------------------------------------------------------
		LDY	#$00
		JSR	_bilBenRd
		BEQ	@fail0
		CMP	#(VAL_BIL_BENMAX + 1)
		BCS	@fail0

		TAX

@loop0:
		JSR	_bilBenRd
		STA	recBilConfig, Y
		INY
		DEX
		BNE	@loop0

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
_bilUnhook:
;	iirq back, if it is ours.  Interrupts OFF.
;-----------------------------------------------------------
		LDA	flgBilHook
		BEQ	@out0

		LDA	valBilOldIRQ
		STA	VEC_KRN_IIRQ
		LDA	valBilOldIRQ + 1
		STA	VEC_KRN_IIRQ + 1

		LDA	#$00
		STA	flgBilHook

@out0:
		RTS


;===========================================================
;	LOADFILE
;===========================================================

;Where the next byte goes, a 28 bit pointer the engine never
;sees.  Addressed through billy's own base page for the one
;instruction that stores - the page this sits in - so it must
;not straddle one.
ptrBilDest:
	.dword		$00000000

	.assert	>ptrBilDest = >(ptrBilDest + 3), error, "ptrBilDest straddles a page"

valBilCount:
	.byte		$00, $00, $00

;What the last LOADFILE brought in, as a BEN_SOURCE: where it
;started and how long it was.  PLAY and LOADBANK take it when
;they are given no other.  Resident, so the engine can read it.
recBilSource:
	.dword		$00000000
	.dword		$00000000

	.assert	.sizeof(BEN_SOURCE) = 8, error, "recBilSource does not match BEN_SOURCE"
valBilByte:
	.byte		$00
valBilST:
	.byte		$00
valBilB:
	.byte		$00


;-----------------------------------------------------------
_bilLoadFile:
;	Everything left on an open channel, into memory anywhere,
;	attic included.  BASIC opens the file, so the name, the
;	device and its errors are BASIC's.
;
;	.A		IN	logical file number, already OPEN
;	.X .Y .Z	IN	destination bits 8-15, 16-23 and
;				24-27 - page aligned, so $8000000
;				is X=0, Y=0, Z=8
;	.A .X .Y	OUT	bytes read, low to high
;	.Z		OUT	the KERNAL's status at the end
;	.ST_C		OUT	Set if the channel would not open or
;				reported anything but end of file
;
;	A byte at a time through CHRIN, which is the slow part and
;	the price of reading a disk image.  The engine need not be
;	up, and if it is it goes on ticking.
;-----------------------------------------------------------
		STX	ptrBilDest + 1
		STX	recBilSource + 1
		STY	ptrBilDest + 2
		STY	recBilSource + 2
		PHA
		TZA
		STA	ptrBilDest + 3
		STA	recBilSource + 3

		LDA	#$00
		STA	ptrBilDest
		STA	recBilSource
		STA	recBilSource + 4
		STA	recBilSource + 5
		STA	recBilSource + 6
		STA	recBilSource + 7
		STA	valBilCount
		STA	valBilCount + 1
		STA	valBilCount + 2
		STA	valBilST

;	The KERNAL wants base page 0, whatever SYS handed over.
		TBA
		STA	valBilB
		LDA	#$00
		TAB

		PLA
		TAX
		JSR	KRN_CHKIN
		BCS	@fail0

@loop0:
		JSR	KRN_CHRIN
		STA	valBilByte

;	The byte that comes with end of file is a real one.  Any
;	other bit is an error and its byte is not.
		JSR	KRN_READST
		STA	valBilST
		AND	#$BF
		BNE	@fail1

		LDA	#>ptrBilDest
		TAB
		LDA	valBilByte
		LDZ	#$00
		NOP
		STA	(<ptrBilDest), Z
		LDA	#$00
		TAB

		INC	ptrBilDest
		BNE	@inc0
		INC	ptrBilDest + 1
		BNE	@inc0
		INC	ptrBilDest + 2
		BNE	@inc0
		INC	ptrBilDest + 3
@inc0:
		INC	valBilCount
		BNE	@inc1
		INC	valBilCount + 1
		BNE	@inc1
		INC	valBilCount + 2
@inc1:
		LDA	valBilST
		AND	#$40
		BEQ	@loop0

		JSR	KRN_CLRCHN

		LDA	valBilCount
		STA	recBilSource + 4
		LDA	valBilCount + 1
		STA	recBilSource + 5
		LDA	valBilCount + 2
		STA	recBilSource + 6

		JSR	_bilLoadOut
		CLC
		RTS

@fail1:
		JSR	KRN_CLRCHN
@fail0:
		JSR	_bilLoadOut
		SEC
		RTS


;-----------------------------------------------------------
_bilLoadOut:
;	The caller's base page back and the answer in registers.
;	Leaves carry alone.
;-----------------------------------------------------------
		LDA	valBilB
		TAB

		LDA	valBilST
		TAZ
		LDY	valBilCount + 2
		LDX	valBilCount + 1
		LDA	valBilCount

		RTS


;===========================================================
;	SHUTDOWN
;===========================================================

;-----------------------------------------------------------
_bilShutdown:
;	The engine's, then everything it left armed.  The engine
;	puts back only a vector it took, and under billy it took
;	none - so CIA#1 and the audio DMA would go on interrupting
;	a KERNAL handler that acknowledges neither.
;
;	.ST_C	OUT	Set if the engine was not up
;-----------------------------------------------------------
		LDA	flgBilUp
		BNE	@up0

		SEC
		RTS

@up0:
		JSR	_bilSlot01

		JSR	_bilHoldIRQ

		LDA	$D030
		PHA
		AND	#$FE
		STA	$D030

;	CIA#1: every source masked, anything pending read away.
		LDA	#%01111111
		STA	$DC0D
		LDA	$DC0D

;	Audio DMA: enables in the low nibble off, status in the
;	high nibble acknowledged.
		LDA	#$FF
		TRB	$D713

		PLA
		STA	$D030

		JSR	_bilUnhook

		LDA	#$00
		STA	flgBilUp

		CLC
		JMP	_bilFreeIRQ


;===========================================================
;	The interrupt
;===========================================================

;-----------------------------------------------------------
_bilIRQ:
;	Through iirq.  The KERNAL has pushed A, X, Y, Z and the
;	base page, set the base page to 0, and I is set.
;-----------------------------------------------------------
		LDA	flgBilUp
		BEQ	@chain0

;	The KERNAL's CLD is in nirq, after us.  BASIC runs BCD
;	conversions with interrupts on.
		CLD

;	Whether VIC raised it, read BEFORE the tick and without
;	writing: the KERNAL's handler acknowledges $D019 and keeps
;	the copy BASIC reads.
		LDA	$D019
		PHA

		JSR	_bilEnter

		JSR	VAL_BIL_WNDBASE + (10 * 3)

		JSR	_bilLeave

		PLA
		BMI	@chain0

;	The engine's alone.  The KERNAL's own exit, less its $D030
;	restore, which _bilLeave has done.
		PLA
		TAB
		PLZ
		PLY
		PLX
		PLA
		RTI

@chain0:
		JMP	(valBilOldIRQ)
