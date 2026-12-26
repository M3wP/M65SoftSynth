;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;billy - the published contract
;
;-----------------------------------------------------------
;
;Billy is phyllis for a program that keeps BASIC 65 and the
;KERNAL running.  It is resident at $1600, maps the engine in
;from bank 4 around every call, and takes its tick from the
;KERNAL's IRQ vector at $0314 rather than from $FFFE.
;
;Include this AND benito.inc.  Slot n is BEN_BASE + n, as it
;is for phyllis.
;
;-----------------------------------------------------------
;FROM BASIC
;
;	MEM 15,0			keep graphics off $40000-$47FFF
;	BLOAD "BILLY",P($1600)
;	BLOAD "BENITO",P($40000)
;	SYS $1600,0,0			init, built-in config
;	RREG A,X,Y,Z,S			carry is S AND 1
;	SYS $1609,144,60,100		note on, channel 1
;	SYS $1609,128,60,0		note off
;	SYS $1603			shutdown
;
;Carry set is a refusal everywhere, as it is for the engine.
;
;-----------------------------------------------------------
;THE MAP IT RETURNS TO is the one in force when it was entered,
;read from the hypervisor, so nothing has to be passed.  $1E00-
;$1E05 is where the hypervisor writes it: keep off that too.
;
;-----------------------------------------------------------
;NOT WITH BASIC'S OWN SOUND.  PLAY, SOUND, VOL and ENVELOPE
;drive the same SIDs.
;
;NOT WITH A BLOB BUILT WITH DEF_SYN_TIMES.  Its meters run
;CIA#2's timers, which are what BASIC's TI and SLEEP read.
;
;NOT FROM AN NMI HANDLER, for phyllis's reason: the depth
;count is guarded by SEI and an NMI is not.
;
;===========================================================


;Where billy is linked.  BASIC 65 leaves $1600-$1EFF alone:
;$1500 is the DOS block buffer and $1F00 the graphics kernel
;interface.  ld65 -D __SHIM__= moves it; this has to agree.
	.ifndef	BIL_BASE
BIL_BASE			=	$1600
	.endif


;-----------------------------------------------------------
;	The table.  BIL_BASE + n is BEN_BASE + n.
;-----------------------------------------------------------

;Slot 0 is BILLY'S init, which calls the engine's for you.
BIL_INIT			=	BIL_BASE + $00

;Billy's own too: the engine's, then the CIA and the audio
;DMA interrupts masked and the KERNAL's vector put back.
BIL_SHUTDOWN		=	BIL_BASE + $03

BIL_POLL			=	BIL_BASE + $06
BIL_EVENT			=	BIL_BASE + $09
;PLAY and LOADBANK take a BEN_SOURCE in .A and .X, as the
;engine's do - or A and X both ZERO for the image the last
;LOADFILE brought in.  Pass the zeros: SYS keeps whatever the
;last call returned.
;
;	SYS $1612,0,0			the bank: M65D and M65B
;	SYS $160C,0,0,0			the song, from the top, once
;	SYS $160C,0,0,1			the same, looping
;	SYS $160F			stop
;
;PLAY's third argument is .Y, BEN_PLAY's flags.  Give it: SYS
;keeps whatever .Y the last call returned.
BIL_PLAY			=	BIL_BASE + $0C
BIL_STOP			=	BIL_BASE + $0F
BIL_LOADBANK		=	BIL_BASE + $12
;BILLY'S OWN, not the engine's: everything left on a channel
;BASIC has OPENed, into memory anywhere, attic included.
;
;	.A		IN	logical file number
;	.X .Y .Z	IN	destination bits 8-15, 16-23, 24-27
;	.A .X .Y	OUT	bytes read, low to high
;	.Z		OUT	the KERNAL's status at the end
;	.ST_C		OUT	set on any error but end of file
;
;	OPEN 2,8,2,"MACARENA,S,R"
;	SYS $1615,2,0,$40,8		into $8400000
;	CLOSE 2
;
;	$8400000, NOT $8000000.  The engine stages the bank's
;	patches from $8000000 and the song from $8600000, so an
;	image there is overwritten by its own samples.
BIL_LOADFILE		=	BIL_BASE + $15
BIL_SETTEMPO		=	BIL_BASE + $18
BIL_CAPS			=	BIL_BASE + $1B

;Billy's handler calls the engine's tick.  Calling this as
;well doubles every tempo.
BIL_TICK			=	BIL_BASE + $1E

BIL_RSVD11			=	BIL_BASE + $21
BIL_RSVD12			=	BIL_BASE + $24
BIL_RSVD13			=	BIL_BASE + $27
BIL_RSVD14			=	BIL_BASE + $2A
BIL_RSVD15			=	BIL_BASE + $2D


;-----------------------------------------------------------
;	BIL_INIT
;
;	.A		IN	BIL_CONFIG addr lo, or 0
;	.X		IN	BIL_CONFIG addr hi, or 0
;	.ST_C	OUT	Set if refused
;-----------------------------------------------------------
;
;	A and X both zero take the built-in config: the engine at
;	$40000, its rings at $46000, and its base page picked
;	for it.
;
;	MEM SETS BOTH MASKS, it does not add to them.  A program
;	that reserves graphics memory of its own has to include
;	these four blocks in the value it gives.
;
;	Refused means one of:
;
;		the record is shorter than BIL_CONFIG
;		the engine is not page aligned, or not in chip RAM
;		the engine reports no extent, or more than three
;		  8K blocks
;		no page is left in the window for the engine's base
;		  page
;		the engine's own INIT refused
;
;	A second INIT re-initialises the engine and leaves the
;	vector hooked once.

	.struct	BIL_CONFIG
;		Of this record.  Shorter is refused, longer accepted.
		size		.byte

;		The engine's 28 bit base address.  Page aligned and
;		below $60000, the top of chip RAM.
		engine		.dword

;		Your BEN_CONFIG, or 0 for billy's built-in one.
;		COPIED at INIT.
;
;		ITS ZPPAGE OF 0 MEANS "PICK ONE".  Page 0 is the
;		KERNAL's, so billy takes the first whole page past
;		the engine's end, inside the window: mapped exactly
;		when the engine runs and at no other time.
;
;		ITS RINGBASE OF 0 IS NOT SAFE HERE.  It leaves the
;		rings where the blob was built to put them, $10000,
;		which is BASIC's variables.
		config		.word
	.endstruct
