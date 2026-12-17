;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

;===========================================================
;Munch
;===========================================================
;
;MEGA65 machine setup and audio mixer control.  Sets fast
;mode and the enhanced registers, configures the H640 text
;screen and programs the mixer coefficient table.
;
;===========================================================


;-----------------------------------------------------------
setCoefficient:
;-----------------------------------------------------------
		STX	$D6F4

		STX	$D6F4
		STX	$D6F4
		STX	$D6F4
		STX	$D6F4

		STA	$D6F5

		RTS



valMnchMsVol:
	.word		$FFDC
valMnchLLVol:
	.word		$B31A
valMnchLRVol:
	.word		$332C
valMnchRLVol:
	.word		$332C
valMnchRRVol:
	.word		$B31A
valMnchDummy:
	.byte		$00

;-----------------------------------------------------------
setMasterVolume:
;-----------------------------------------------------------
;	Check if on Nexys - need the amplifier on (bit 0)
		LDA	$D629
		AND	#$40
		BEQ	@nonnexys

		LDA	#$01
		STA	valMnchDummy
		JMP	@cont0

@nonnexys:
		LDA	#$00
		STA	valMnchDummy

@cont0:
		LDX	#$1E				;Speaker Left master
		LDA	valMnchMsVol
		ORA	valMnchDummy

		JSR	setCoefficient

		LDX	#$1F
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$3E				;Speaker right master
		LDA	valMnchMsVol
		ORA	valMnchDummy

		JSR	setCoefficient

		LDX	#$3F
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$DE				;Headphones right? master
		LDA	valMnchMsVol
		ORA	valMnchDummy

		JSR	setCoefficient

		LDX	#$DF
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$FE				;Headphones left? master
		LDA	valMnchMsVol
		ORA	valMnchDummy

		JSR	setCoefficient

		LDX	#$FF
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		RTS

;-----------------------------------------------------------
setLeftLVolume:
;-----------------------------------------------------------
		LDX	#$10				;Speaker left digi left
		LDA	valMnchLLVol
		JSR	setCoefficient

		LDX	#$11
		LDA	valMnchLLVol + 1
		JSR	setCoefficient

		LDX	#$F0				;Headphones left? digi left
		LDA	valMnchLLVol
		JSR	setCoefficient

		LDX	#$F1
		LDA	valMnchLLVol + 1
		JSR	setCoefficient

		RTS


;-----------------------------------------------------------
setLeftRVolume:
;-----------------------------------------------------------
		LDX	#$12				;Speaker left, digi right
		LDA	valMnchLRVol
		JSR	setCoefficient

		LDX	#$13
		LDA	valMnchLRVol + 1
		JSR	setCoefficient

		LDX	#$F2				;Headphone left?, digi right
		LDA	valMnchLRVol
		JSR	setCoefficient

		LDX	#$F3
		LDA	valMnchLRVol + 1
		JSR	setCoefficient

		RTS


;-----------------------------------------------------------
setRightRVolume:
;-----------------------------------------------------------
		LDX	#$32				;Speaker right, digi right
		LDA	valMnchRRVol
		JSR	setCoefficient

		LDX	#$33
		LDA	valMnchRRVol + 1
		JSR	setCoefficient

		LDX	#$D2				;Headphone right?, digi right
		LDA	valMnchRRVol
		JSR	setCoefficient

		LDX	#$D3
		LDA	valMnchRRVol + 1
		JSR	setCoefficient

		RTS

;-----------------------------------------------------------
setRightLVolume:
;-----------------------------------------------------------
		LDX	#$30				;Speaker right, digi left
		LDA	valMnchRLVol
		JSR	setCoefficient

		LDX	#$31
		LDA	valMnchRLVol + 1
		JSR	setCoefficient

		LDX	#$D0				;Headphone right?, digi left
		LDA	valMnchRLVol
		JSR	setCoefficient

		LDX	#$D1
		LDA	valMnchRLVol + 1
		JSR	setCoefficient

		RTS


;-----------------------------------------------------------
initAudio:
;-----------------------------------------------------------
		LDX	#$00
		LDA	#$00
@loop:
		JSR	setCoefficient

		INX
		BNE	@loop

;	Check if on Nexys - mono to right side although appears
;	on left.
		LDA	$D629
		AND	#$40
		BEQ	@cont0

		LDA	#$00
		STA	valMnchLLVol
		STA	valMnchLRVol
		STA	valMnchLLVol + 1
		STA	valMnchLRVol + 1

		LDA	#$EE
		STA	valMnchRLVol
		STA	valMnchRRVol
		LDA	#$7F
		STA	valMnchRLVol + 1
		STA	valMnchRRVol + 1

@cont0:
		JSR	setMasterVolume
		JSR	setLeftLVolume
		JSR	setLeftRVolume
		JSR	setRightRVolume
		JSR	setRightLVolume

		LDX	#$00				;SID left
		LDA	valMnchMsVol
		JSR	setCoefficient

		LDX	#$01
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$C0				;SID left
		LDA	valMnchMsVol
		JSR	setCoefficient

		LDX	#$C1
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$22				;SID right
		LDA	valMnchMsVol
		JSR	setCoefficient

		LDX	#$23
		LDA	valMnchMsVol + 1
		JSR	setCoefficient

		LDX	#$E2				;SID right
		LDA	valMnchMsVol
		JSR	setCoefficient

		LDX	#$E3
		LDA	valMnchMsVol + 1
		JSR	setCoefficient



		RTS



;-----------------------------------------------------------
initM65IOFast:
;-----------------------------------------------------------
;	Go fast, first attempt
;	The CPU PORT, not zero page - $0000 and $0001 are intercepted by
;	the processor itself.  a: forces absolute so they cannot follow
;	the base page, which is exactly what must not happen here.
		LDA	#65
		STA	a:$00

;	Enable M65 enhanced registers
		LDA	#$47
		STA	$D02F
		LDA	#$53
		STA	$D02F
;	Switch to fast mode, be sure
; 	1. C65 fast-mode enable
		LDA	$D031
		ORA	#$40
		STA	$D031
; 	2. MEGA65 48MHz enable (requires C65 or C128 fast
;	mode to truly enable, hence the above)
		LDA	#$40
		TSB	$D054

		RTS


;-----------------------------------------------------------
initState:
;-----------------------------------------------------------
;	The VIC and the screen, which belong to whatever program is
;	around the engine and not to the engine.  initState sets $D060
;	to $D063 - where screen RAM lives - and initScreen writes to it.
;	A blob has no business with either: an embedder's screen could
;	be anywhere, or absent.
	.if	DEF_SYN_SHOW
;	Prevent VIC-II compatibility changes
		LDA	#$80
		TRB	$D05D

		LDA	#$00
		STA	$D020
		STA	$D021

;	Set the location of screen RAM
		LDA	#<ADDR_SCREEN
		STA	$D060
		LDA	#>ADDR_SCREEN
		STA	$D061
		LDA	#$00
		STA	$D062
		STA	$D063

;	lower case
		LDA	#$16
		STA	$D018

;	Normal text mode
		LDA	#$00
		STA	$D054

;	H640, fast CPU, extended attributes
		LDA	#$E0
		STA	$D031

;	Adjust D016 smooth scrolling for VIC-III H640 offset
;		LDA	#$C9
;		STA	$D016
		LDA	$D016
		AND	#$F8
		ORA	#$02
		STA	$D016


;	640x200 16bits per char, 16 pixels wide per char
;	= 640/16 x 16 bits = 80 bytes per row
		LDA	#<80
		STA	$D058
		LDA	#>80
		STA	$D059
;	Draw 80 chars per row
		LDA	#80
		STA	$D05E

		RTS


;-----------------------------------------------------------
initScreen:
;-----------------------------------------------------------
		LDA	#<ADDR_SCREEN
		STA	ptrScreen
		LDA	#>ADDR_SCREEN
		STA	ptrScreen + 1

		LDX	#$18
@loop0:
		LDZ	#$00
		LDA	#$20
@loop1:
		STA	(ptrScreen), Z
		INZ

		CPZ	#$50
		BNE	@loop1

		CLC
		LDA	#$50
		ADC	ptrScreen
		STA	ptrScreen
		LDA	#$00
		ADC	ptrScreen + 1
		STA	ptrScreen + 1

		DEX
		BPL	@loop0

		LDA	#<ADDR_COLOUR
		STA	ptrScreen
		LDA	#>ADDR_COLOUR
		STA	ptrScreen + 1
		LDA	#<BANK_COLOUR
		STA	ptrScreen + 2
		LDA	#>BANK_COLOUR
		STA	ptrScreen + 3

		LDX	#$18
@loop2:
		LDZ	#$00
		LDA	#$0F
@loop3:
		NOP
		STA	(ptrScreen), Z
		INZ

		CPZ	#$50
		BNE	@loop3

		CLC
		LDA	#$50
		ADC	ptrScreen
		STA	ptrScreen
		LDA	#$00
		ADC	ptrScreen + 1
		STA	ptrScreen + 1

		DEX
		BPL	@loop2


		RTS
	.endif
