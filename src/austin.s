;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 M3wP
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;Austin
;===========================================================
;
;The ground both programs stand on.  Zero page allocation,
;the screen and vector addresses, and the arithmetic macros
;that wrap the MEGA65 math unit.
;
;Included before anything else declares storage, by rene.s
;and by delia.s alike - which is the whole point of it being
;here rather than at the top of one of them.
;
;===========================================================


ptrPatchData		=	$B0
ptrPatchTemp		=	$B4

;The last key read from $D610, held rather than acted on.
;
;$D610 is read in ONE place - readKeyIn - and a non zero read is
;STORED here.  Everything that wants a key tests this instead, so
;anything that can write one byte of memory can type: the serial
;monitor included, which is what lets a test drive the program
;with nobody at the keyboard.
;
;The address is fixed deliberately.  A variable left wherever the
;assembler puts it moves with every build, and an address that
;moves is no use to something poking it from outside.  $98 to $9F
;is the gap between benito's pointers and nigel's.
valRenKeyIn			=	$9F

;Exported so it lands in the linker's label file as well.  The
;address is fixed and will not move, but a harness that reads it
;out of obj/*.lbl cannot be wrong about it either.
	.export	valRenKeyIn

ptrScreen			=	$C8
ptrTemp0			=	$CC

numConvLEAD0		=	$C2
numConvDIGIT		=	$C3
numConvVALUE		=	$C4
numConvHeapPtr		=	$C6

;Screen RAM, 80 x 25 = $7D0 bytes, pointed at by $D060-$D063.
;
;It was $4000, which put it 450 bytes above the end of the program
;and made the real size ceiling $4000 rather than the $D000 that
;the I/O page imposes.  Adding a module walked straight into it and
;the screen filled with code.
;
;Up here the program gets $0801 to $CFFF - 51199 bytes - and the
;screen sits clear of everything: the CPU vectors are at $FFFA, six
;kilobytes above where this ends.  $01 is $1D so the KERNAL is
;banked out and $E000 is RAM to the CPU, and the VIC-IV fetches
;chip RAM directly, so both see the same bytes.
ADDR_SCREEN			=	$E000

ADDR_COLOUR			=	$0000
BANK_COLOUR			=	$0FF8

VEC_CPU_IRQ			=	$FFFE
VEC_CPU_RESET		=	$FFFC
VEC_CPU_NMI 		=	$FFFA

;The HELP key, as $D610 reports it in ASCII mode.  The function keys
;beside it come back as $F1 to $FD in the same scheme.
VAL_REN_KEYHELP		=	$1F

;Default tempo of 120bpm in microseconds
VAL_REN_DEFTEMPO	=	500000

;Where patch payloads are staged: ATTIC RAM.
;
;$08000000 is megabyte $80 - the same source megabyte sandy's
;DMA list has carried since it was extracted - and there are
;eight of them, so the ceiling goes from 256K to 8M.
;
;This was tried once before and reverted, because every SID
;patch went silent while samples carried on.  The theory then
;was that a CPU 32 bit indirect cannot read attic back the way
;a DMA can, since voice patches are copied out by the CPU and
;samples are fetched by the DMA.  Wrong, and a good lesson in
;how well a false theory can fit: the reads were fine.
;
;A voice patch keeps LIVE POINTERS into the staging area for
;its wave and pulse tables - wtbl and ptbl - and those were
;three bytes with the fourth forced to zero, exactly as psmp
;used to be.  A table at $08xxxxxx came back as $00xxxxxx,
;which is main memory and whatever is lying in it.  Not a
;failure to read attic; a failure to ask for it.
;
;The audio DMA still cannot see any of this - its address
;registers are 24 bit and always were.  That is what sandy is
;for: the sample is copied down into a ring in bank 1 that the
;DMA can reach, and the DMA never learns where it came from.
VAL_REN_PBNKSTRT	=	$08000000

;Half a sample ring.  Big enough that refills are rare - 64ms
;at the worst sample rate we support - and small enough that
;four channels of double buffer still fit in one 64K bank,
;which they must, because $D727/$D728 is 16 bits.
;
;It lives here rather than in sandy because benito aligns every
;sample in the staging area to it and benito is included first.
;It is also the one of these that wants to become a build knob,
;and this is where the knobs will be.
SIZ_SND_CHUNK		=	$1000


	.macro	.defPStr Arg
	.byte	.strlen(Arg), Arg
	.endmacro

	.macro	__REN_DIV_MEM32_MEM16 mem0, mem1
	.scope
		LDA	mem0
		STA	$D770
		LDA	mem0 + 1
		STA	$D771
		LDA	mem0 + 2
		STA	$D772
		LDA	mem0 + 3
		STA	$D773

		LDA	mem1
		STA	$D774
		LDA	mem1 + 1
		STA	$D775
		LDA	#$00
		STA	$D776
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D76C-
	.endscope
	.endmacro


	.macro	__REN_DIV_MEM16_MEM8 mem0, mem1
	.local  @wait
		LDA	mem0
		STA	$D770
		LDA	mem0 + 1
		STA	$D771
		LDA	#$00
		STA	$D772
		STA	$D773

		LDA	mem1
		STA	$D774
		LDA	#$00
		STA	$D775
		STA	$D776
		STA	$D777

	@wait:
		BIT	$D70F
		BMI	@wait

;	Result in $D76C-
	.endmacro

	.macro	__REN_ASL_MEM32	mem
		CLC
		LDA	mem
		ASL
		STA	mem
		LDA	mem + 1
		ROL
		STA	mem + 1
		LDA	mem + 2
		ROL
		STA	mem + 2
		LDA	mem + 3
		ROL
		STA	mem + 3
	.endmacro

	.macro	__REN_LSR_MEM16	mem
		CLC
		LDA	mem + 1
		LSR
		STA	mem + 1
		LDA	mem
		ROR
		STA	mem
	.endmacro

	.macro	__REN_MOV_MEM32_MEM32	mem0, mem1
		LDA	mem1
		STA	mem0
		LDA	mem1 + 1
		STA	mem0 + 1
		LDA	mem1 + 2
		STA	mem0 + 2
		LDA	mem1 + 3
		STA	mem0 + 3
	.endmacro
