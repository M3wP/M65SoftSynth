;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

;===========================================================
;george - the smallest thing that embeds benito
;===========================================================
;
;A worked example, and one that compiles - which is the whole reason it
;exists.  Prose about an interface goes stale; this either builds and
;makes a noise or it does not.
;
;It does four things and nothing else:
;
;	puts the machine in fast mode and banks the ROMs out, which
;	is the embedder's job and not the engine's
;	installs its own interrupt handler FIRST, so that the engine
;	chains to it rather than replacing it
;	calls BEN_INIT with a BEN_CONFIG
;	plays a scale by calling BEN_EVENT, with no bank loaded at all
;
;THERE IS NO SONG HERE.  BEN_PLAY and BEN_LOADFILE answer carry set in
;this blob, and that is the point: a game does not need them.  A note on
;for a channel with no patch takes the engine's default, so BEN_EVENT
;alone makes sound - which is exactly the sound effect case.
;
;george knows NOTHING about the engine's layout.  It includes
;benito.inc for the addresses and LOADS the blob to $2000 with tony;
;the engine can be rebuilt, reflagged and reordered underneath it
;without george changing by a byte.
;
;tony places BOTH: phyllis at $00FC00 where it stays put, and the
;engine at $012000 where the CPU cannot reach it at all.  Every
;call goes through the shim, which MAPs the engine over $2000 and
;takes it away again - so george never sees it and the whole of
;$2000 to $7FFF is george's between calls.

	.setcpu		"4510"
	.feature	leading_dot_in_identifiers, loose_string_term

;	Which file system tony reads through.  Zero is bigglesworth and
;	the SD card, matching rene and delia; one is minime and a D81.
	.ifndef	DEF_RENE_USEMINI
DEF_RENE_USEMINI	=	0
	.endif

	.include	"benito.inc"
	.include	"phyllis.inc"

;	The engine's base page.  george itself uses page zero, so the
;	two never meet - and the engine puts george's page back on the
;	way out of every entry anyway.
VAL_GEO_ZPPAGE		=	$02

;	Where tony puts the engine, and it has to agree with the
;	address the MDTF was built with - see GEORGEENG in the
;	Makefile.  Page aligned and inside the first megabyte,
;	because a MAP offset is twenty bits.
	.ifndef	VAL_GEO_ENGINE
VAL_GEO_ENGINE		=	$00012000
	.endif

;	Frames between one note and the next, at about 50Hz.
VAL_GEO_TEMPO		=	20

;	Where the sample rings go.  ZERO leaves them where the engine
;	was built to put them, which is what a program with no opinion
;	passes - and george has none, since its demo is a SID voice.
;
;	Overridable so the placement can be exercised:
;	    ca65 -D VAL_GEO_RINGBASE='$00012000'
;
;	Must be page aligned, and all four rings must land in one 64K
;	bank.  INIT refuses either and george shows a red border.
	.ifndef	VAL_GEO_RINGBASE
VAL_GEO_RINGBASE	=	$00000000
	.endif

;	The vector is PHYLLIS'S, and not by choice.  A banked
;	engine's handler would be mapped out at the moment the CIA
;	fired, so the shim takes $FFFE, forces BEN_CFG_NOIRQ on
;	whatever config it is given, and calls the tick itself.
;
;	georgeIRQ still runs - phyllis chains to it exactly as the
;	engine used to.
VAL_GEO_CFGFLG		=	BEN_CFG_NOIRQ


;===========================================================
;BASIC interface
;-----------------------------------------------------------
	.code
	.org		$07FF

	.byte		$01, $08		;load address

	.word		_basNext, $000A
	.byte		$9E			;SYS
	.asciiz		"2061"
_basNext:
	.word		$0000

	.assert		* = $080D, error, "BASIC Loader incorrect!"
;-----------------------------------------------------------
bootstrap:
		JMP	init
;===========================================================


;	A minor, up and back down.  Ordinary MIDI key numbers.
tabGeoScale:
	.byte	45, 47, 48, 50, 52, 53, 55, 57
	.byte	57, 55, 53, 52, 50, 48, 47, 45
VAL_GEO_NOTES		=	16

;	The MDTF holding the engine.  LENGTH PREFIXED, with a spare byte
;	after it: tony nulls that byte for bigglesworth and puts it back
;	afterwards.
;
;	Three character extension, because the hypervisor's directory
;	record is 8.3 and a longer one does not survive the round trip.
strGeoFNam:
		.byte	10
		.byte	"GEORGE.MDT"
		.byte	$20

idxGeoNote:
	.byte		$00

cntGeoFrame:
	.byte		VAL_GEO_TEMPO

valGeoRaster:
	.byte		$00

flgGeoOn:
	.byte		$00


;	The configuration.  Five fields; the two buffer pages and the
;	two base addresses are only wanted by the loaders, which this
;	blob does not carry, so they are declared and left at zero.
recGeoConfig:
	.byte		.sizeof(BEN_CONFIG)
	.byte		VAL_GEO_ZPPAGE
	.byte		$00			; bufpage - no file loading here
	.byte		$00			; fnmpage - likewise
	.dword		VAL_GEO_RINGBASE	; ringbase
	.dword		$00000000		; stagebase
	.byte		VAL_GEO_CFGFLG		; flags


;	The SHIM's record, which is what george actually inits.
;	It carries the engine's, and phyllis copies that out to
;	somewhere the engine can still see once it is mapped in.
recGeoShim:
	.byte		.sizeof(PHY_CONFIG)
	.dword		VAL_GEO_ENGINE		; where tony put the engine

;	Our map, which every call returns to.  All zero: george
;	is in the C64 map and maps nothing of its own, so there
;	is nothing to put back but the plain view.
	.byte		$00			; maplo_a
	.byte		$00			; maplo_x
	.byte		$00			; maphi_y
	.byte		$00			; maphi_z

	.word		recGeoConfig		; the engine's own


;===========================================================
;===========================================================

;-----------------------------------------------------------
init:
;-----------------------------------------------------------
		SEI
		CLD

;	Silence the CIA before anything else touches it
		LDA	#$7F
		STA	$DC0D

;	Fast mode.  The CPU PORT, not zero page - $0000 and $0001 are
;	intercepted by the processor itself, so a: forces absolute and
;	they cannot follow a base page.
		LDA	#65
		STA	a:$00

		LDA	#$47
		STA	$D02F
		LDA	#$53
		STA	$D02F

		LDA	$D031
		ORA	#$40
		STA	$D031

		LDA	#$40
		TSB	$D054

;	The port to output, then BASIC and the KERNAL out of the map -
;	which is what makes $FFFE RAM and the vectors ours to set.
		LDA	a:$00
		ORA	#$07
		STA	a:$00

		LDA	#$1D
		STA	a:$01

;	Bigglesworth wants a page for its read buffer and a page for the
;	file name.  $0400 and $0300 are both below george and free once
;	BASIC is out of the map.
;
;	$0400 IS THE C64 SCREEN, and left there deliberately: george
;	never touches the VIC, so the load scrambles the display while
;	it runs and that is the only sign the machine is doing anything.
;	Rene puts its buffer here too and does not show it, because its
;	screen is at ADDR_SCREEN.  An embedder with a display of its own
;	should pick a page it is not looking at.
		LDA	#$04
		STA	Z:ptrBigglesBufHi
		LDA	#$03
		STA	Z:ptrBigglesFNmHi

;	THE ENGINE ARRIVES HERE.  Everything below this line calls into
;	$2000, and until this returns there is nothing there but
;	whatever the machine happened to have.
;
;	Still under SEI: the hypervisor traps are synchronous, and an
;	interrupt of ours firing while the blob was half written would
;	be jumping into a half written engine.
		LDX	#<strGeoFNam
		LDY	#>strGeoFNam
		JSR	tonyLoad
		LBCS	failload

;	OUR handler goes in FIRST.  The engine saves whatever it finds
;	and chains to it, so this is how an embedder keeps a raster of
;	their own - and george having one at all is what proves the
;	chaining works.
		LDA	#<georgeIRQ
		STA	VEC_CPU_IRQ
		LDA	#>georgeIRQ
		STA	VEC_CPU_IRQ + 1

		LDA	#<georgeNOP
		STA	VEC_CPU_NMI
		LDA	#>georgeNOP
		STA	VEC_CPU_NMI + 1

		LDA	#<georgeNOP
		STA	VEC_CPU_RESET
		LDA	#>georgeNOP
		STA	VEC_CPU_RESET + 1

;	And now the engine, which takes the interrupt from here.
		LDA	#<recGeoShim
		LDX	#>recGeoShim
		JSR	PHY_INIT
		BCS	fail

		CLI

;-----------------------------------------------------------
main:
;-----------------------------------------------------------
;	Everything a game's main loop owes the engine is this one call.
		JSR	PHY_POLL

;	A frame edge, counted off the raster.  Nothing musical depends
;	on it - the engine keeps its own time - it is only how often
;	george decides to send something.
		LDA	$D012
		CMP	valGeoRaster
		BEQ	main

		STA	valGeoRaster
		CMP	#$00
		BNE	main

		DEC	cntGeoFrame
		BNE	main

		LDA	#VAL_GEO_TEMPO
		STA	cntGeoFrame

;	Note off for the one that is sounding, then on for the next.
		LDA	flgGeoOn
		BEQ	@on0

		LDA	#$00
		STA	flgGeoOn

		LDX	idxGeoNote
		LDA	tabGeoScale, X
		TAX
		LDY	#$00
		LDA	#$80			; note off, channel 0
		JSR	PHY_EVENT

		INC	idxGeoNote
		LDA	idxGeoNote
		CMP	#VAL_GEO_NOTES
		BNE	main

		LDA	#$00
		STA	idxGeoNote

		JMP	main

@on0:
		LDA	#$FF
		STA	flgGeoOn

		LDX	idxGeoNote
		LDA	tabGeoScale, X
		TAX
		LDY	#100			; velocity
		LDA	#$90			; note on, channel 0
		JSR	PHY_EVENT

		JMP	main


;-----------------------------------------------------------
failload:
;-----------------------------------------------------------
;	Tony could not load the engine - no card, no GEORGE.MDT, or a
;	file that is not one.  YELLOW, so it is not confused with a
;	refusal from an engine that did arrive.
		LDA	#$07
		STA	$D020

@halt0:
		JMP	@halt0


;-----------------------------------------------------------
fail:
;-----------------------------------------------------------
;	INIT refused the config.  Red border, and stop - there is
;	nothing sensible to carry on with.
		LDA	#$02
		STA	$D020

@halt0:
		JMP	@halt0


;-----------------------------------------------------------
georgeIRQ:
;-----------------------------------------------------------
;	The embedder's own handler.
;
;	WITHOUT OWNIRQ it is what the ENGINE chains to: entered after
;	the engine has ticked and put every register and the base page
;	back, so it sees a fresh interrupt and ends with RTI exactly as
;	it would have with no engine underneath it.  Doing nothing but
;	acknowledging is enough to prove the chain - if it were never
;	reached the machine would lock the first time the timer fired.
;
;	It is reached from PHYLLIS now rather than from the engine,
;	and it cannot tell the difference: the shim ticks the engine,
;	unmaps it, restores everything and chains here.

		PHP
		PHA
		PHX
		PHY
		PHZ

		LDA	$D019
		STA	$D019

		PLZ
		PLY
		PLX
		PLA
		PLP

georgeNOP:
		RTI


;===========================================================
;The loader
;===========================================================
;
;	Below BEN_BASE with george's own code, because it has to still
;	be there after the engine lands on top of $2000.

	.include	"bigglesworth.s"
	.include	"tony.s"


;	BELOW the loader, not above it.  Where this used to sit it only
;	covered george's own code, and tony crossing $2000 would have
;	shown up as the blob landing on the loader that placed it.
	.assert		* < BEN_BASE, error, "george has run into the engine"
