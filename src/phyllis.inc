;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for anything, including commercial use, provided the
;	notice stays attached.  See LICENSE.

;===========================================================
;phyllis - the published contract
;
;-----------------------------------------------------------
;
;Include this AND benito.inc.  Phyllis's table mirrors
;benito's slot for slot, so a program that already calls the
;engine changes BEN_ to PHY_ and nothing else.
;
;What you get for that: the engine no longer has to be at
;$2000.  Put it anywhere page aligned in the first megabyte
;and phyllis MAPs it in around every call.
;
;-----------------------------------------------------------
;NOT FROM AN NMI HANDLER.  Interrupts DO run during a call -
;the shim counts how deep it is and only the outermost maps
;or unmaps - but that counting needs IRQs held off for the
;few cycles it takes, and NMI cannot be masked that way.  An
;NMI handler must not call the engine.
;
;-----------------------------------------------------------
;THE ONE RULE
;
;ANYTHING THE ENGINE READS, OR YOUR IRQ HANDLER RUNS OR
;READS, MUST BE OUTSIDE THE WINDOW.
;
;The window is $2000 and as many 8K blocks as the engine
;needs: $2000-$7FFF for an engine of 24K or less, $2000-$9FFF
;for one up to 32K.  It is the engine while a call is running
;- your own bytes there are not visible to it, nor to your
;IRQ handler, which phyllis chains to and which can be reached
;in the middle of a call.  An event queue, a file name, a
;patch buffer, the handler itself: all of them have to live
;below $2000 or above the window.
;
;The fourth block, $8000, is MAPHI's.  Phyllis maps it only if
;your MAPHI maps nothing, as the engine's offset would move
;what it did.
;
;Phyllis handles the two cases it can see.  Your BEN_CONFIG
;is COPIED at INIT, so it may live anywhere.  PHY_CAPS hands
;back a pointer to a COPY of the capability block, because
;the engine's own pointer would address your memory by the
;time you read it.
;
;-----------------------------------------------------------
;THE INTERRUPT
;
;Phyllis takes $FFFE and chains to whatever was there, and it
;forces BEN_CFG_NOIRQ on regardless of what you pass.  An
;engine that took the vector would point it inside a blob
;that gets mapped away.
;
;So do NOT call PHY_TICK yourself.  Phyllis calls the
;engine's tick from its own handler; calling it again doubles
;every tempo.
;
;===========================================================


;Where the shim is linked.  $FC00 by default - the top of
;bank 0, under the CPU vectors at $FFFA, and 1,018 bytes.
;
;It must never be inside $2000-$9FFF, the most of the window
;it maps.  ld65 -D __SHIM__= moves it; this has to agree.
	.ifndef	PHY_BASE
PHY_BASE			=	$FC00
	.endif


;-----------------------------------------------------------
;	The table.  PHY_BASE + n is BEN_BASE + n, deliberately.
;-----------------------------------------------------------

;Slot 0 is PHYLLIS'S init, not the engine's - it sets the
;mapping up and then calls the engine's for you.
PHY_INIT			=	PHY_BASE + $00

PHY_SHUTDOWN		=	PHY_BASE + $03
PHY_POLL			=	PHY_BASE + $06
PHY_EVENT			=	PHY_BASE + $09
PHY_PLAY			=	PHY_BASE + $0C
PHY_STOP			=	PHY_BASE + $0F
PHY_LOADBANK		=	PHY_BASE + $12
PHY_LOADFILE		=	PHY_BASE + $15
PHY_SETTEMPO		=	PHY_BASE + $18
PHY_CAPS			=	PHY_BASE + $1B

;Phyllis's handler calls this for you.  See THE INTERRUPT.
PHY_TICK			=	PHY_BASE + $1E
PHY_WHERE			=	PHY_BASE + $21
PHY_PLAYAT			=	PHY_BASE + $24
PHY_PATCH			=	PHY_BASE + $27

;Reserved, and they pass straight through to the engine's,
;which answer carry set today.
PHY_RSVD14			=	PHY_BASE + $2A
PHY_RSVD15			=	PHY_BASE + $2D


;-----------------------------------------------------------
;	PHY_INIT
;
;	.A		IN	PHY_CONFIG addr lo
;	.X		IN	PHY_CONFIG addr hi
;	.ST_C	OUT	Set if refused
;-----------------------------------------------------------
;
;	Refused means one of:
;
;		the record is shorter than PHY_CONFIG
;		the engine address is not page aligned
;		it is outside the first megabyte - a MAP offset
;		  is 20 bits, so attic cannot be mapped at all
;		the engine reports no extent, so it is not a
;		  standalone blob
;		it needs more than four 8K blocks, or four and
;		  your MAPHI maps something
;		the engine's own INIT refused
;
;	On any of them nothing is mapped, the vector is left
;	alone, and the caller is exactly where they were.

	.struct	PHY_CONFIG
;		Of this record.  Phyllis refuses a shorter one and
;		accepts a longer, so this can grow.
		size		.byte

;		The engine's 28 bit base address.  Page aligned,
;		and inside the first megabyte.
		engine		.dword

;		YOUR map, which every call returns to.  The MAP
;		registers are write only, so phyllis cannot read
;		back what you had - it has to be told.
;
;		All four zero if you are not mapping anything,
;		which is the C64 map and most small programs.
		maplo_a		.byte
		maplo_x		.byte
		maphi_y		.byte
		maphi_z		.byte

;		Your BEN_CONFIG.  COPIED at INIT, so it may live
;		anywhere - including under the window.
		config		.word
	.endstruct
