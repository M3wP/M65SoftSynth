;	SPDX-License-Identifier: MIT
;	Copyright (c) 2021, 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;tony - MDTF (MEGA Data Transport File) loader
;
;Derived from MDTF 0.03A, by the same author as Daniel
;England of Ecclestial Solutions (M3wP/ECC), 2021.
;
;-----------------------------------------------------------
;
;Takes a file of sized, self describing blocks and puts each
;one where it says it belongs, anywhere in the 28 bit address
;space.  The CPU can only see 64K at a time, so nothing is
;written to its destination directly: a kilobyte at a time is
;read into a STAGING BUFFER the CPU can reach and then DMAd
;out.  That is what lets a $0801 program place an engine at
;$012000 and a shim at $00F000 without a single MAP.
;
;The buffer address is in the file, not in the code, so one
;loader serves programs with different memory maps.
;
;-----------------------------------------------------------
;WHY THIS DOES NOT ASK THE FILE SYSTEM WHERE THE END IS
;
;The original drove its block loop with miniEOF.  Bigglesworth
;has no such call - it is hypervisor traps, and there is no
;EOF query among them - so an EOF driven loader can only ever
;work on the minime half of the project.
;
;Every MDTF block carries its own size, and the header's size
;covers the whole file, so the FORMAT already knows where the
;end is.  Counting down costs a four byte subtract per block
;and works over either loader unchanged.
;
;It buys one more thing.  A block this build does not
;recognise used to end the load; now it is skipped by its own
;size, so a file written for a later tony still loads what
;this one understands.
;
;-----------------------------------------------------------
;LIMITATIONS
;  - Block move data largest size $FFFF.
;  - Destination addresses 28 bit, page aligned per kilobyte.
;  - Segment cells per segment must be one of 16, 8, 4.
;
;===========================================================


;Segment moves, for sparse tile and sprite data: a run of 1K
;segments where only some cells within each are present.
;
;Music only embedders never load one and can drop it.  It is
;on by default because it is part of the format, and a loader
;that silently ignored a block type the file relies on would
;place nothing and report success.
	.ifndef	DEF_TNY_SEGM
DEF_TNY_SEGM		=	1
	.endif

;Block moves straight from bigglesworth's sector buffer: each
;piece of a sector DMAd to its destination, rather than every
;byte read through the staging buffer.  Roxy's ROXY.MDT, 105K,
;went from 560ms to 29ms with it.  Bigglesworth only, as it takes
;bigglesworth's buffer and count as they are.
	.ifndef	DEF_TNY_SECTORS
DEF_TNY_SECTORS		=	0
	.endif
	.assert	.not (DEF_TNY_SECTORS .and DEF_RENE_USEMINI), error, "DEF_TNY_SECTORS needs bigglesworth"


	.struct	TNYMagic
		_0		.byte
		_1		.byte
		_2		.byte
		_3		.byte
	.endstruct

	.struct	TNYIntent
		_0		.byte
		_1		.byte
		_2		.byte
		_3		.byte
		_4		.byte
		_5		.byte
		_6		.byte
		_7		.byte
		_8		.byte
		_9		.byte
		_A		.byte
		_B		.byte
		_C		.byte
		_D		.byte
		_E		.byte
		_F		.byte
	.endstruct

;	Common to every block.  size counts from version onward,
;	payload included - so the bytes still to read after the
;	28 byte header is size less 20.
	.struct	TNYBlock
		magic	.tag	TNYMagic
		size_lo	.word
		size_hi	.word
		version	.word
		intent	.tag	TNYIntent
		local	.word
	.endstruct

	.struct	TNYHeader
		block	.tag	TNYBlock
		format	.byte
		adLd_lo	.word
		adLd_hi	.word
	.endstruct

	.struct	TNYBlkMove
		block	.tag	TNYBlock
		adDs_lo	.word
		adDs_hi	.word
	.endstruct

	.struct	TNYSegMove
		block	.tag	TNYBlock
		stPg	.byte
		stBank	.word
		cntSegs	.byte
		celPSeg	.byte
	.endstruct

;	The Pascal writer computes size as (blockbytes + databytes)
;	- 8, the 8 being magic and size themselves.  If either side
;	of that ever moves, these stop agreeing and the load walks
;	off the end of the file reading garbage as block headers.
	.assert	.sizeof(TNYBlock) = 28, error, "TNYBlock is not 28 bytes"
	.assert	TNYBlock::version = 8, error, "size no longer precedes version"
	.assert	.sizeof(TNYHeader) = 33, error, "TNYHeader is not 33 bytes"
	.assert	.sizeof(TNYBlkMove) = 32, error, "TNYBlkMove is not 32 bytes"
	.assert	.sizeof(TNYSegMove) = 33, error, "TNYSegMove is not 33 bytes"


;	$D0 to $DD is the documented gap between the display's
;	ptrTemp0 and whichever loader is built at $DE.  See the
;	zero page map in austin.s.
ptrTnyFNam		=	$D4
ptrTnyLoad0		=	$D8
ptrTnyStr0		=	$DC
;...........................................................


idxTnyBlockHdr:
	.byte		$00

blockTnyBuf0:
	.repeat	$0100
	.byte		$00
	.endrepeat


textTnyHdr0:
		.byte	"MDTF"
textTnyBlkM0:
		.byte	"BLKM"
	.if	DEF_TNY_SEGM
textTnySegM0:
		.byte	"SEGM"
	.endif

valTnyVer0:
		.word	$0100

;	Bytes still to read for the block in hand.
valTnySize0:
		.word	$0000
		.word	$0000

;	Bytes still to read in the whole file.  This is what ends
;	the load, not the file system.
valTnyLeft0:
		.word	$0000
		.word	$0000

valTnyLoad0:
		.word	$0000
		.word	$0000

valTnyDest0:
		.word	$0000
		.word	$0000

valTnyTemp0:
		.word	$0000
valTnyTemp2:
		.word	$0000

;	Called with an unrecognised block already parsed into
;	blockTnyBuf0 and valTnySize0 holding the bytes of payload
;	still to read.  It must consume exactly that many and
;	return carry clear.  Zero means skip them instead.
vecTnyCBack:
		.word	$0000


dmaTny:
		.byte	$0A				; Request format is F018A
		.byte	$80
dmaTnySrcMB:
		.byte	$00				; Source MB
		.byte	$81
dmaTnyDstMB:
		.byte	$FF				; Destination MB
		.byte	$00				; No more options
;F018A DMA list
		.byte	$00				; copy + last request in chain
dmaTnyCnt:
		.word	$0400			; size of copy
dmaTnySrc:
		.word	$E800			; starting at
		.byte	$01				; of bank
dmaTnyDst:
		.word	$0000			; destination addr
		.byte	$08				; of bank

		.word	$0000			; modulo
;...........................................................


;...........................................................
	.macro	TNY_SUB_3216I	addr, val
;...........................................................
		SEC
		LDA	addr
		SBC	#<val
		STA	addr
		LDA	addr + 1
		SBC	#>val
		STA	addr + 1
		LDA	addr + 2
		SBC	#$00
		STA	addr + 2
		LDA	addr + 3
		SBC	#$00
		STA	addr + 3
	.endmacro


;...........................................................
	.macro	TNY_ADD_3216I	addr, val
;...........................................................
		CLC
		LDA	addr
		ADC	#<val
		STA	addr
		LDA	addr + 1
		ADC	#>val
		STA	addr + 1
		LDA	addr + 2
		ADC	#$00
		STA	addr + 2
		LDA	addr + 3
		ADC	#$00
		STA	addr + 3
	.endmacro


;===========================================================
;	The file system, which is one of two and chosen at build
;	time exactly as it is in rene and delia.  Wrapped once
;	here rather than at every call site, because tony reads a
;	byte in six places and none of them cares which loader is
;	underneath.
;===========================================================

;-----------------------------------------------------------
tonyOpen:
;	.X		IN	Addr lo of a length prefixed name
;	.Y		IN	Addr hi
;	.ST_C	OUT	Set if error
;-----------------------------------------------------------
		STX	ptrTnyFNam
		STY	ptrTnyFNam + 1

	.if	.not	DEF_RENE_USEMINI
;	Bigglesworth wants a terminated string, so the byte past
;	the name is nulled for the call and put back after.  The
;	original written back a space regardless; keeping the byte
;	means a caller can hold its name in the middle of a table.
		LDY	#$00
		LDA	(ptrTnyFNam), Y
		TAY
		INY

		LDA	(ptrTnyFNam), Y
		STA	valTnyTemp0

		LDA	#$00
		STA	(ptrTnyFNam), Y

		CLC
		LDA	ptrTnyFNam
		ADC	#$01
		TAX
		LDA	ptrTnyFNam + 1
		ADC	#$00
		TAY

		JSR	bigglesSetFileName

		LDY	#$00
		LDA	(ptrTnyFNam), Y
		TAY
		INY

		LDA	valTnyTemp0
		STA	(ptrTnyFNam), Y

		JMP	bigglesOpenFile
	.else
		LDY	#$00
		LDA	(ptrTnyFNam), Y

		CLC
		PHA
		LDA	ptrTnyFNam
		ADC	#$01
		TAX
		LDA	ptrTnyFNam + 1
		ADC	#$00
		TAY
		PLA

		JSR	miniSetFileName

		LDA	#VAL_DOSFTYPE_SEQ
		JSR	miniSetFileType

		JMP	miniOpenFile
	.endif


;-----------------------------------------------------------
tonyClose:
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JMP	bigglesCloseFile
	.else
		JMP	miniCloseFile
	.endif


;-----------------------------------------------------------
tonyReadByte:
;	.A		OUT	Data
;	.ST_C	OUT	Set if error
;-----------------------------------------------------------
	.if	.not	DEF_RENE_USEMINI
		JMP	bigglesReadByte
	.else
		JMP	miniReadByte
	.endif


;===========================================================


;-----------------------------------------------------------
tonyLoad:
;	.X		IN	Addr lo of a length prefixed name
;	.Y		IN	Addr hi
;	.ST_C	OUT	Set if error
;-----------------------------------------------------------
		JSR	tonyOpen
		LBCS	@fail

		JSR	_tnyReadBlock
		LBCS	@fail

		LDA	#<textTnyHdr0
		STA	ptrTnyStr0
		LDA	#>textTnyHdr0
		STA	ptrTnyStr0 + 1

		JSR	tonyTestBlock
		LBCS	@fail

		JSR	_tnyContHeader
		JSR	_tnyGetLoadAddr

		JSR	_tnyPrepSrcXferAddr

;	The header's size spans the whole file, and 33 bytes of it
;	are now read - 8 of which were never counted.  What is
;	left to read is therefore size less 25.
		JSR	_tnyGetBlockSize
		TNY_SUB_3216I valTnySize0, (.sizeof(TNYHeader) - TNYBlock::version)

		LDX	#$00
@cpy0:
		LDA	valTnySize0, X
		STA	valTnyLeft0, X
		INX
		CPX	#$04
		BNE	@cpy0

@loop0:
;	Nothing left says the file is done, and it says so without
;	asking the file system - see the note at the top.
		LDA	valTnyLeft0
		ORA	valTnyLeft0 + 1
		ORA	valTnyLeft0 + 2
		ORA	valTnyLeft0 + 3
		LBEQ	@done

		JSR	_tnyReadBlock
		LBCS	@fail

;	Every block costs its size plus the eight bytes its size
;	does not count.  Taken off here, once, whatever kind it
;	turns out to be.
		JSR	_tnyGetBlockSize
		JSR	_tnyTakeFromLeft

		LDA	#<textTnyBlkM0
		STA	ptrTnyStr0
		LDA	#>textTnyBlkM0
		STA	ptrTnyStr0 + 1

		JSR	tonyTestBlock
		BCS	@tstseg

		JSR	_tnyBlockMove
		LBCS	@fail

		JMP	@loop0

@tstseg:
	.if	DEF_TNY_SEGM
		LDA	#<textTnySegM0
		STA	ptrTnyStr0
		LDA	#>textTnySegM0
		STA	ptrTnyStr0 + 1

		JSR	tonyTestBlock
		BCS	@applayer

		JSR	_tnySegMove
		BCS	@fail

		JMP	@loop0
	.endif

@applayer:
;	Payload still to read for a block we did not recognise.
		JSR	_tnyGetBlockSize
		TNY_SUB_3216I valTnySize0, (.sizeof(TNYBlock) - TNYBlock::version)

		LDA	vecTnyCBack
		ORA	vecTnyCBack + 1
		BEQ	@skip0

		JSR	(vecTnyCBack)
		BCS	@fail

		JMP	@loop0

@skip0:
;	No handler, so read past it.  The block said how big it
;	was and that is enough - a file written for a later tony
;	still loads whatever this one understands.
		LDA	valTnySize0
		ORA	valTnySize0 + 1
		ORA	valTnySize0 + 2
		ORA	valTnySize0 + 3
		LBEQ	@loop0

		JSR	tonyReadByte
		BCS	@fail

		TNY_SUB_3216I valTnySize0, $0001
		JMP	@skip0

@done:
		JSR	tonyClose

		CLC
		RTS

@fail:
		JSR	tonyClose

		SEC
		RTS


;-----------------------------------------------------------
_tnyTakeFromLeft:
;	Take the block in valTnySize0, plus the eight bytes it
;	does not count, off the file total.
;-----------------------------------------------------------
		SEC
		LDA	valTnyLeft0
		SBC	valTnySize0
		STA	valTnyLeft0
		LDA	valTnyLeft0 + 1
		SBC	valTnySize0 + 1
		STA	valTnyLeft0 + 1
		LDA	valTnyLeft0 + 2
		SBC	valTnySize0 + 2
		STA	valTnyLeft0 + 2
		LDA	valTnyLeft0 + 3
		SBC	valTnySize0 + 3
		STA	valTnyLeft0 + 3

;	And the eight bytes size never counted, which is exactly
;	the offset of the field it starts counting from.
		TNY_SUB_3216I valTnyLeft0, TNYBlock::version

		RTS


;-----------------------------------------------------------
tonyTestBlock:
;	.ST_C	OUT	Set if the block is not the one named by
;				ptrTnyStr0
;-----------------------------------------------------------
		LDY	#$00
@loop0:
		LDA	(ptrTnyStr0), Y
		CMP	blockTnyBuf0, Y
		BNE	@fail
		INY
		CPY	#$04
		BNE	@loop0

		LDY	#TNYBlock::version
		LDX	#$00
@loop1:
		LDA	valTnyVer0, X
		CMP	blockTnyBuf0, Y
		BNE	@fail
		INY
		INX
		CPX	#$02
		BNE	@loop1

@succeed:
		CLC
		RTS

@fail:
		SEC
		RTS


;===========================================================


;-----------------------------------------------------------
_tnyReadBlock:
;-----------------------------------------------------------
		LDY	#$00
@loop:
		JSR	tonyReadByte
		BCS	@fail

		STA	blockTnyBuf0, Y
		INY
		CPY	#.sizeof(TNYBlock)
		BNE	@loop

		STY	idxTnyBlockHdr

		CLC

@fail:
		RTS


;-----------------------------------------------------------
_tnyContHeader:
;-----------------------------------------------------------
		LDY	idxTnyBlockHdr
		LDX	#$00
@loop:
		JSR	tonyReadByte
		STA	blockTnyBuf0, Y
		INY
		INX
		CPX	#(.sizeof(TNYHeader) - .sizeof(TNYBlock))
		BNE	@loop

		STY	idxTnyBlockHdr

		RTS


;-----------------------------------------------------------
_tnyGetLoadAddr:
;-----------------------------------------------------------
		LDY	#TNYHeader::adLd_lo
		LDX	#$00
@loop:
		LDA	blockTnyBuf0, Y
		STA	valTnyLoad0, X
		INY
		INX
		CPX	#$04
		BNE	@loop

		RTS


;-----------------------------------------------------------
_tnyGetBlockSize:
;-----------------------------------------------------------
		LDY	#TNYBlock::size_lo
		LDA	blockTnyBuf0, Y
		STA	valTnySize0
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnySize0 + 1
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnySize0 + 2
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnySize0 + 3

		RTS


;-----------------------------------------------------------
_tnyContBlockM:
;-----------------------------------------------------------
		LDY	idxTnyBlockHdr
		LDX	#$00
@loop:
		JSR	tonyReadByte
		STA	blockTnyBuf0, Y
		INY
		INX
		CPX	#(.sizeof(TNYBlkMove) - .sizeof(TNYBlock))
		BNE	@loop

		STY	idxTnyBlockHdr

		JSR	_tnyGetBlockSize
		TNY_SUB_3216I valTnySize0, (.sizeof(TNYBlkMove) - TNYBlock::version)

		LDY	#TNYBlkMove::adDs_lo
		LDA	blockTnyBuf0, Y
		STA	valTnyDest0
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnyDest0 + 1
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnyDest0 + 2
		INY
		LDA	blockTnyBuf0, Y
		STA	valTnyDest0 + 3

		RTS


;-----------------------------------------------------------
_tnyInitLoadPtr:
;-----------------------------------------------------------
		LDA	valTnyLoad0
		STA	ptrTnyLoad0
		LDA	valTnyLoad0 + 1
		STA	ptrTnyLoad0 + 1
		LDA	valTnyLoad0 + 2
		STA	ptrTnyLoad0 + 2
		LDA	valTnyLoad0 + 3
		STA	ptrTnyLoad0 + 3

		RTS


;-----------------------------------------------------------
_tnyPrepSrcXferAddr:
;-----------------------------------------------------------
		LDA	#$00
		STA	dmaTnySrcMB

		LDA	valTnyLoad0
		STA	dmaTnySrc
		LDA	valTnyLoad0 + 1
		STA	dmaTnySrc + 1
		LDA	valTnyLoad0 + 2
		AND	#$0F
		STA	dmaTnySrc + 2

		RTS


;-----------------------------------------------------------
_tnyPrepDestXferAddr:
;	The DMA splits a 28 bit address across a megabyte register
;	and a 24 bit field, so the top nibbles have to be shifted
;	out into dmaTnyDstMB.
;-----------------------------------------------------------
		LDA	valTnyDest0 + 3
		AND	#$0F
		STA	valTnyTemp0 + 1

		LDA	valTnyDest0 + 2
		ASL
		STA	valTnyTemp0
		LDA	valTnyTemp0 + 1
		ROL
		STA	valTnyTemp0 + 1
		LDA	valTnyTemp0
		ASL
		STA	valTnyTemp0
		LDA	valTnyTemp0 + 1
		ROL
		STA	valTnyTemp0 + 1
		LDA	valTnyTemp0
		ASL
		STA	valTnyTemp0
		LDA	valTnyTemp0 + 1
		ROL
		STA	valTnyTemp0 + 1
		LDA	valTnyTemp0
		ASL
		STA	valTnyTemp0
		LDA	valTnyTemp0 + 1
		ROL
		STA	valTnyTemp0 + 1

		STA	dmaTnyDstMB

		LDA	valTnyDest0 + 2
		AND	#$0F
		STA	dmaTnyDst + 2

		LDA	valTnyDest0
		STA	dmaTnyDst
		LDA	valTnyDest0 + 1
		STA	dmaTnyDst + 1

		RTS


;-----------------------------------------------------------
_tnyRunDMA:
;-----------------------------------------------------------
		LDA	#$00
		STA	$D702
		LDA	#>dmaTny
		STA	$D701
		LDA	#<dmaTny
		STA	$D705

		RTS


	.if	DEF_TNY_SECTORS
;-----------------------------------------------------------
_tnyBlockMove:
;	From bigglesworth's sector buffer: what is left of the
;	sector, or of the block if that is less, DMAd to the
;	destination, then the buffer's place and count moved on as
;	bigglesReadByte moves them, so the next header reads on from
;	there.  An empty buffer is the next sector read.
;-----------------------------------------------------------
		JSR	_tnyContBlockM

@loop:
		LDA	valTnySize0
		ORA	valTnySize0 + 1
		ORA	valTnySize0 + 2
		ORA	valTnySize0 + 3
		LBEQ	@done

		LDA	flgBigglesErr
		LBNE	@fail
		LDA	sizBigglesBuf
		ORA	sizBigglesBuf + 1
		BNE	@have
		JSR	_bigglesReadSect
		LDA	sizBigglesBuf
		ORA	sizBigglesBuf + 1
		LBEQ	@fail

;	The less of the two; the buffer's is never over a sector.
@have:
		LDA	valTnySize0 + 2
		ORA	valTnySize0 + 3
		BNE	@sect
		LDA	valTnySize0
		CMP	sizBigglesBuf
		LDA	valTnySize0 + 1
		SBC	sizBigglesBuf + 1
		BCS	@sect
		LDA	valTnySize0
		LDX	valTnySize0 + 1
		BRA	@count
@sect:
		LDA	sizBigglesBuf
		LDX	sizBigglesBuf + 1
@count:
		STA	dmaTnyCnt
		STX	dmaTnyCnt + 1

		LDA	#$00
		STA	dmaTnySrcMB
		STA	dmaTnySrc + 2
		LDA	ptrBigglesBufOff
		STA	dmaTnySrc
		LDA	ptrBigglesBufOff + 1
		STA	dmaTnySrc + 1
		JSR	_tnyPrepDestXferAddr
		JSR	_tnyRunDMA

		CLC
		LDA	ptrBigglesBufOff
		ADC	dmaTnyCnt
		STA	ptrBigglesBufOff
		LDA	ptrBigglesBufOff + 1
		ADC	dmaTnyCnt + 1
		STA	ptrBigglesBufOff + 1

		SEC
		LDA	sizBigglesBuf
		SBC	dmaTnyCnt
		STA	sizBigglesBuf
		LDA	sizBigglesBuf + 1
		SBC	dmaTnyCnt + 1
		STA	sizBigglesBuf + 1

		SEC
		LDA	valTnySize0
		SBC	dmaTnyCnt
		STA	valTnySize0
		LDA	valTnySize0 + 1
		SBC	dmaTnyCnt + 1
		STA	valTnySize0 + 1
		LDA	valTnySize0 + 2
		SBC	#$00
		STA	valTnySize0 + 2
		LDA	valTnySize0 + 3
		SBC	#$00
		STA	valTnySize0 + 3

		CLC
		LDA	valTnyDest0
		ADC	dmaTnyCnt
		STA	valTnyDest0
		LDA	valTnyDest0 + 1
		ADC	dmaTnyCnt + 1
		STA	valTnyDest0 + 1
		LDA	valTnyDest0 + 2
		ADC	#$00
		STA	valTnyDest0 + 2
		LDA	valTnyDest0 + 3
		ADC	#$00
		STA	valTnyDest0 + 3
		JMP	@loop

;	The DMA's source back to the staging buffer, for SEGM.
@done:
		JSR	_tnyPrepSrcXferAddr
		CLC
		RTS

@fail:
		SEC
		RTS

	.else
;-----------------------------------------------------------
_tnyBlockMove:
;	A kilobyte at a time into the staging buffer, then DMA it
;	out and advance the destination.  The buffer is the only
;	part of this the CPU can address.
;-----------------------------------------------------------
		JSR	_tnyContBlockM

@loop0:
		JSR	_tnyInitLoadPtr
		JSR	_tnyPrepDestXferAddr

		LDZ	#$00
		STZ	dmaTnyCnt
		LDY	#$00
		STY	dmaTnyCnt + 1

@loop1:
		JSR	tonyReadByte
		LBCS	@exit

		NOP
		STA	(ptrTnyLoad0), Z
		INZ

		CLC
		LDA	#$01
		ADC	dmaTnyCnt
		STA	dmaTnyCnt
		LDA	#$00
		ADC	dmaTnyCnt + 1
		STA	dmaTnyCnt + 1

		SEC
		LDA	valTnySize0
		SBC	#$01
		STA	valTnySize0
		LDA	valTnySize0 + 1
		SBC	#$00
		STA	valTnySize0 + 1

		LDA	#$00
		ORA	valTnySize0
		ORA	valTnySize0 + 1
		BEQ	@finish

		CPZ	#$00
		BNE	@loop1

		INC	ptrTnyLoad0 + 1

		INY
		CPY	#$04
		BNE	@loop1

		JSR	_tnyRunDMA

		TNY_ADD_3216I valTnyDest0, $0400
		JMP	@loop0

@finish:
		JSR	_tnyRunDMA

		CLC

@exit:
		RTS
	.endif


	.if	DEF_TNY_SEGM
;-----------------------------------------------------------
_tnyContSegM:
;-----------------------------------------------------------
		LDY	idxTnyBlockHdr
		LDX	#$00
@loop:
		JSR	tonyReadByte
		STA	blockTnyBuf0, Y
		INY
		INX
		CPX	#(.sizeof(TNYSegMove) - .sizeof(TNYBlock))
		BNE	@loop

		STY	idxTnyBlockHdr

		JSR	_tnyGetBlockSize
		TNY_SUB_3216I valTnySize0, (.sizeof(TNYSegMove) - TNYBlock::version)

;	Cell size is 1024 divided by the cell count, worked out by
;	shifting rather than dividing.
		LDA	#$00
		STA	valTnyTemp2
		LDA	#$04
		STA	valTnyTemp2 + 1

		LDA	blockTnyBuf0 + TNYSegMove::celPSeg
		AND	#$1E
		STA	valTnyTemp0

@loop0:
		LSR
		STA	valTnyTemp0
		LDA	valTnyTemp2 + 1
		LSR
		STA	valTnyTemp2 + 1
		LDA	valTnyTemp2
		ROR
		STA	valTnyTemp2

		LDA	valTnyTemp0
		CMP	#$01
		BNE	@loop0

		LDA	valTnyTemp2
		STA	valTnySize0
		LDA	valTnyTemp2 + 1
		STA	valTnySize0 + 1

		LDA	blockTnyBuf0 + TNYSegMove::cntSegs
		STA	valTnySize0 + 2

		LDA	#$00
		STA	valTnyDest0

		LDA	blockTnyBuf0 + TNYSegMove::stPg
		STA	valTnyDest0 + 1
		LDA	blockTnyBuf0 + TNYSegMove::stBank
		STA	valTnyDest0 + 2
		LDA	blockTnyBuf0 + TNYSegMove::stBank + 1
		STA	valTnyDest0 + 3

		RTS


;-----------------------------------------------------------
_tnySegMove:
;	A run of 1K segments where only some cells are present.
;	The per segment cell counts come first, and they land in
;	the block buffer over the header that has already been
;	read out of it.
;-----------------------------------------------------------
		JSR	_tnyContSegM

		LDX	#$00
@loopa:
		JSR	tonyReadByte
		LBCS	@exit

		STA	blockTnyBuf0, X
		INX
		CPX	valTnySize0 + 2
		BNE	@loopa

		LDX	#$00
		STX	idxTnyBlockHdr

@loop0:
		JSR	_tnyInitLoadPtr
		JSR	_tnyPrepDestXferAddr

		LDZ	#$00
		LDY	#$00

		STZ	dmaTnyCnt
		STY	dmaTnyCnt + 1

		LDA	blockTnyBuf0, X
		BEQ	@next0

@loop1:
		JSR	tonyReadByte
		BCS	@exit

		NOP
		STA	(ptrTnyLoad0), Z
		INZ

		CLC
		LDA	#$01
		ADC	dmaTnyCnt
		STA	dmaTnyCnt
		LDA	#$00
		ADC	dmaTnyCnt + 1
		STA	dmaTnyCnt + 1

		CPZ	valTnySize0
		BNE	@loop1

		CLC
		LDA	ptrTnyLoad0
		ADC	valTnySize0
		STA	ptrTnyLoad0
		LDA	ptrTnyLoad0 + 1
		ADC	valTnySize0 + 1
		STA	ptrTnyLoad0 + 1
		LDA	ptrTnyLoad0 + 2
		ADC	#$00
		STA	ptrTnyLoad0 + 2
		LDA	ptrTnyLoad0 + 3
		ADC	#$00
		STA	ptrTnyLoad0 + 3

		INY

		LDZ	#$00

		LDX	idxTnyBlockHdr
		TYA
		CMP	blockTnyBuf0, X
		BNE	@loop1

		JSR	_tnyRunDMA

@next0:
		TNY_ADD_3216I valTnyDest0, $0400

		INC	idxTnyBlockHdr
		LDX	idxTnyBlockHdr
		CPX	valTnySize0 + 2
		LBNE	@loop0

		CLC
@exit:
		RTS
	.endif


;===========================================================
