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

;Where patch payloads are staged, which is now ATTIC RAM.
;
;$08000000 is megabyte $80 - the same source megabyte the DMA
;list has always carried - and there are eight of them, so the
;ceiling goes from 256K of main memory to 8M.
;
;Nothing here had to learn a new trick for it.  felicity and
;scott both already wrote payload bytes through 32 bit
;indirects, NOP + STA (ptr),Z, because $00020000 was beyond
;16 bit reach anyway; benitoAcceptPBPage already read them
;back the same way.  Only the starting value changed.
;
;The audio DMA still cannot see any of this - its address
;registers are 24 bit and always were.  That is what sandy is
;for: the sample is copied down into a ring in bank 1 that the
;DMA can reach, and the DMA never learns where it came from.
VAL_REN_PBNKSTRT	=	$08000000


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
