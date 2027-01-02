;	SPDX-License-Identifier: MIT
;	Copyright (c) 2021, 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;biggleswoth simplified SD card DOS replacement for MEGA65
;
;Version 0.13A
;Written by Daniel England of Ecclestial Solutions (M3wP/ECC).
;
;-----------------------------------------------------------
;
;A simple DOS replacement library.  Use bigglesSetFileName
;to describe your file and bigglesOpenFile to open it.
;
;You must put the pages to use for the read buffer and file
;name into ptrBigglesBufHi and ptrBigglesFNmHi, respectively.
;
;Supports only character reads but block reads will be added
;in the future.  Read a byte with bigglesReadByte.
;
;With DEF_BIGGLES_WRITE set to 1 before the include,
;bigglesWriteFile replaces the named file with one sector, the
;512 bytes at the read buffer's page.
;
;With a macro BIGGLES_READSEG defined before the include, which
;selects a segment, the reads go there: a program that reads
;only at start up can put them in code it then writes over.
;The rest stays in the segment the include is in.
;
;-----------------------------------------------------------
;
;I want to release this under the LGPL.  I'll make the 
;commitment and include the licensing infomation soon.
;
;===========================================================


ptrBigglesBufHi	=	$DE
ptrBigglesFNmHi	=	$DF
ptrBigglesBufOff=	$E2

	.ifndef	DEF_BIGGLES_WRITE
DEF_BIGGLES_WRITE	=	0
	.endif


;-----------------------------------------------------------
bigglesSetFileName:
;	.X		IN	File Name Addr Lo
;	.Y		IN	File Name Addr Hi
;
;	.C		OUT	Set if error
;-----------------------------------------------------------
;***Do error checking 'cause this is the interface

		PHX
		PHY

		JSR	_bigglesCloseAll

		PLY
		PLX

		STX	ptrBigglesBufOff
		STY	ptrBigglesBufOff + 1

		LDA	ptrBigglesFNmHi
		STA	@nmsta + 2

		LDY	#$00
@NameCopyLoop:
		LDA	(ptrBigglesBufOff), Y
@nmsta:
		STA	$0300, Y
		INY
		CMP	#$00
		BNE	@NameCopyLoop

		LDX	#$00
		LDY	ptrBigglesFNmHi

		JSR	_bigglesSetFN

		RTS


	.if	.definedmacro(BIGGLES_READSEG)
	.pushseg
	BIGGLES_READSEG
	.endif

;-----------------------------------------------------------
bigglesOpenFile:
;-----------------------------------------------------------
		LDA	flgBigglesErr
		BNE	@err

		JSR	_bigglesOpenFile

		RTS

@err:
		SEC
		RTS


;-----------------------------------------------------------
bigglesCloseFile:
;-----------------------------------------------------------
		JSR	_bigglesCloseAll

		RTS


;-----------------------------------------------------------
bigglesReadByte:
;	.A		OUT	Data
;	.ST_C	OUT	Set if error
;-----------------------------------------------------------
;***Do more error checking 'cause this is the interface
		PHX
		PHY
		PHZ

		JSR	_bigglesReadByte

		PLZ
		PLY
		PLX

		RTS

	.if	.definedmacro(BIGGLES_READSEG)
	.popseg
	.endif


;===========================================================
;===========================================================
;===========================================================

flgBigglesErr:
		.byte	$01
sizBigglesBuf:
		.word	$0000
adrBigglesFN:
		.word	$0000


	.if	.definedmacro(BIGGLES_READSEG)
	.pushseg
	BIGGLES_READSEG
	.endif

lstBigglesDMA:
	;; Copy $FFD6E00 - $FFD6FFF down to low memory 
	;; MEGA65 Enhanced DMA options
        .byte $0A  ;; Request format is F018A
        .byte $80,$FF ;; Source is $FFxxxxx
        .byte $81,$00 ;; Destination is $FF
        .byte $00  ;; No more options
        ;; F018A DMA list
        ;; (MB offsets get set in routine)
        .byte $00 ;; copy + last request in chain
        .word $0200 ;; size of copy is 512 bytes
        .word $6E00 ;; starting at $6E00
        .byte $0D   ;; of bank $D
adrBigglesDest:
        .word $8000 ;; destination address is $8000
        .byte $00   ;; of bank $0
        .word $0000 ;; modulo (unused)



;-----------------------------------------------------------
_bigglesOpenFile:
;-----------------------------------------------------------
;		JSR	_bigglesCloseAll

		LDX	adrBigglesFN
		LDY	adrBigglesFN + 1

;		JSR	_bigglesSetFN

		LDA	#$34
		STA	$D640
		CLV
		BCC	@fail

		LDA	#$00
		STA	$D640
		CLV

		LDA	#$18
		STA	$D640
		CLV

		LDA	#$00
		STA	flgBigglesErr
		STA	sizBigglesBuf
		STA	sizBigglesBuf + 1

		CLC

		RTS

@fail:
		LDA	#$01
		STA	flgBigglesErr

		SEC
		RTS

;-----------------------------------------------------------
_bigglesReadByte:
;-----------------------------------------------------------
		LDA	flgBigglesErr
		BEQ	@begin

		SEC
		RTS

@begin:
		LDA	sizBigglesBuf
		ORA	sizBigglesBuf + 1

		BNE	@cont0

		JSR	_bigglesReadSect

		LDA	sizBigglesBuf
		ORA	sizBigglesBuf + 1

		BNE	@cont0

		LDA	#$01
		STA	flgBigglesErr

		SEC
		RTS

@cont0:
		LDY	#$00
		LDA	(ptrBigglesBufOff), Y

		PHA

		CLC
		LDA	ptrBigglesBufOff
		ADC	#$01
		STA	ptrBigglesBufOff
		LDA	ptrBigglesBufOff + 1
		ADC	#$00
		STA	ptrBigglesBufOff + 1

		SEC
		LDA	sizBigglesBuf
		SBC	#$01
		STA	sizBigglesBuf
		LDA	sizBigglesBuf + 1
		SBC	#$00
		STA	sizBigglesBuf + 1

		PLA

		CLC
		RTS


;-----------------------------------------------------------
_bigglesReadSect:
;-----------------------------------------------------------
		LDA	#$00
		STA	ptrBigglesBufOff

		LDA	ptrBigglesBufHi
		STA	ptrBigglesBufOff +1
		STA	adrBigglesDest + 1

		LDA	#$1A
		STA	$D640
		CLV

;@halt:
;		INC	$D020
;		JMP	@halt


		STX	sizBigglesBuf
		STY	sizBigglesBuf + 1

		LDA	sizBigglesBuf
		ORA	sizBigglesBuf + 1

		BEQ	@exit


		LDA	#$80
		TSB	$D689

		LDA	#$00
		STA	$D702
		STA	$D704
		LDA	#>lstBigglesDMA
		STA	$D701
		LDA	#<lstBigglesDMA
		STA	$D705

@exit:
		RTS

	.if	.definedmacro(BIGGLES_READSEG)
	.popseg
	.endif


;-----------------------------------------------------------
_bigglesSetFN:
;-----------------------------------------------------------
		STX	adrBigglesFN
		STY	adrBigglesFN + 1

		LDA	#$2E				; dos_setname Hypervisor trap
		STA	$D640				; Do hypervisor trap
		CLV
		BCS	@ok

		LDA	#$01
		STA	flgBigglesErr

		SEC
		RTS

@ok:
		LDA	#$00
		STA	flgBigglesErr

		CLC
		RTS


;-----------------------------------------------------------
_bigglesCloseAll:
;-----------------------------------------------------------
		LDA	#$22
		STA	$D640
		CLV

		LDA	#$00
		STA	flgBigglesErr

		RTS


	.if	DEF_BIGGLES_WRITE
;-----------------------------------------------------------
bigglesWriteFile:
;	After bigglesSetFileName.  The file made again, one sector
;	long, from the read buffer's page.  HYPPO's mkfile takes an
;	8.3 name only, and will not make a file that is there.
;
;	.C		OUT	Set if error
;-----------------------------------------------------------
		PHZ

		JSR	_bigglesWrName
		BCS	@fail
		LDA	#$34				; dos_findfile
		STA	$D640
		CLV
		BCC	@make
		LDA	#$26				; dos_rmfile
		STA	$D640
		CLV
		BCC	@fail
		JSR	_bigglesCloseAll

;	Its size in .Z.Y.X
@make:
		JSR	_bigglesWrName
		BCS	@fail
		LDX	#$00
		LDY	#$02
		LDZ	#$00
		LDA	#$1E				; dos_mkfile
		STA	$D640
		CLV
		BCC	@fail
		JSR	_bigglesCloseAll

		JSR	_bigglesWrName
		BCS	@fail
		LDA	#$34				; dos_findfile
		STA	$D640
		CLV
		BCC	@fail
		LDA	#$18				; dos_openfile
		STA	$D640
		CLV
		BCC	@fail

;	The buffer to the SD controller's, with the IRQ held off so
;	no other DMA comes between the registers.
		LDA	ptrBigglesBufHi
		STA	adrBigglesWSrc + 1
		LDA	#$80
		TSB	$D689
		PHP
		SEI
		LDA	#$00
		STA	$D702
		STA	$D704
		LDA	#>lstBigglesWDMA
		STA	$D701
		LDA	#<lstBigglesWDMA
		STA	$D705
		PLP

		LDA	#$1C				; dos_writefile
		STA	$D640
		CLV
		BCC	@fail

		JSR	_bigglesCloseAll
		PLZ
		CLC
		RTS

@fail:
		JSR	_bigglesCloseAll
		PLZ
		SEC
		RTS


;-----------------------------------------------------------
_bigglesWrName:
;	The name again: the traps between forget it.
;	.C		OUT	Set if error
;-----------------------------------------------------------
		LDX	adrBigglesFN
		LDY	adrBigglesFN + 1
		JMP	_bigglesSetFN


lstBigglesWDMA:
	;; Copy the buffer up to $FFD6E00 - $FFD6FFF
        .byte $0A  ;; Request format is F018A
        .byte $80,$00 ;; Source is $00xxxxx
        .byte $81,$FF ;; Destination is $FFxxxxx
        .byte $00  ;; No more options
        .byte $00 ;; copy + last request in chain
        .word $0200 ;; size of copy is 512 bytes
adrBigglesWSrc:
        .word $0000 ;; from the buffer's page
        .byte $00   ;; of bank $0
        .word $6E00 ;; to $6E00
        .byte $0D   ;; of bank $D
        .word $0000 ;; modulo (unused)
	.endif