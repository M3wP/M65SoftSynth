;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;benito - the embedder's interface
;===========================================================
;
;Include this, place benito.bin at BEN_BASE, and call the entries below.
;Nothing else is needed: no symbol table, no linker script of ours, and
;no rebuild of the engine when your own program moves.
;
;	.include	"benito.inc"
;	...
;		LDA	#<myConfig
;		LDX	#>myConfig
;		JSR	BEN_INIT
;
;THESE ADDRESSES ARE A PUBLISHED CONTRACT.  An entry never changes slot.
;A new one takes the next reserved slot.  An entry whose feature was
;built out still answers - with carry set - rather than running into
;whatever follows it.  That is why the table is JMPs and not a list of
;addresses: the targets move on every build and the table does not.

;	OVERRIDABLE.  ca65 -D BEN_BASE='$4000' moves the engine, and the
;	linker has to be told the same with ld65 -D __ENGINE__='$4000'.
;
;	$2000 suits C64 mode.  It does NOT suit BASIC 65, whose program
;	text starts at $2001 - put the engine somewhere else there.
	.ifndef	BEN_BASE
BEN_BASE			=	$2000
	.endif

;	The machine's own vectors, here because BEN_INIT's contract is
;	meaningless without them: install YOUR handler at VEC_CPU_IRQ
;	before calling INIT and the engine saves it and chains to it.
;	They are RAM only once BASIC and the KERNAL are banked out,
;	which is the embedder's job - see george.s.
;	Guarded, because austin.s declares the same three - benitolib.s
;	includes both, and an embedder includes only this.
	.ifndef	VEC_CPU_IRQ
VEC_CPU_NMI			=	$FFFA
VEC_CPU_RESET		=	$FFFC
VEC_CPU_IRQ			=	$FFFE
	.endif

BEN_INIT			=	BEN_BASE + $00
BEN_SHUTDOWN		=	BEN_BASE + $03
BEN_POLL			=	BEN_BASE + $06
BEN_EVENT			=	BEN_BASE + $09
BEN_PLAY			=	BEN_BASE + $0C
BEN_STOP			=	BEN_BASE + $0F
BEN_LOADBANK		=	BEN_BASE + $12
BEN_LOADFILE		=	BEN_BASE + $15
BEN_SETTEMPO		=	BEN_BASE + $18
BEN_CAPS			=	BEN_BASE + $1B
BEN_TICK			=	BEN_BASE + $1E
BEN_WHERE			=	BEN_BASE + $21
BEN_PLAYAT			=	BEN_BASE + $24
BEN_PATCH			=	BEN_BASE + $27
BEN_MASK			=	BEN_BASE + $2A

;	Reserved.  Answers with carry set today.
BEN_RSVD15			=	BEN_BASE + $2D

;	Where the engine's own code starts, and therefore how big the
;	table is.  Sixteen slots of three bytes.
BEN_CODE			=	BEN_BASE + $30


;-----------------------------------------------------------
;What each entry wants and gives back
;-----------------------------------------------------------
;
;	CARRY IS THE ANSWER EVERYWHERE.  Clear is done, set is not
;	done - a queue that was full, a feature this build does not
;	carry, a configuration that was refused.  Test it; do not
;	assume.
;
;	BEN_INIT	.A/.X	pointer to a BEN_CONFIG, low then high
;			out	carry set if the config was refused
;
;		Takes the interrupt, SAVING what was there and chaining
;		to it - so install your own raster handler BEFORE
;		calling this and it keeps working.  Programs CIA#1's
;		timers, which is not optional: the audio DMA alarm
;		shares that interrupt line and an unacknowledged one
;		re-enters for ever.
;
;	BEN_SHUTDOWN	out	carry clear
;
;		Silences everything and puts the interrupt back.  Call
;		it before you return to a menu, or the vector points
;		into an engine nobody is talking to and it fails long
;		after the code that caused it.
;
;	BEN_POLL	out	carry clear
;
;		From your main loop, as often as you like.  Refills any
;		sample ring that is running dry.  An RTS in a build
;		with no DAC, so it is always safe to call.
;
;	BEN_EVENT	.A	MIDI status byte
;			.X	first data byte
;			.Y	second data byte
;			out	carry SET means the queue was full and
;				the message was DROPPED
;
;		The one that makes sound.  QUEUED rather than
;		dispatched: the engine's tick may be inside its own
;		event handling at this exact moment and they share
;		state, so calling straight in would collide and the
;		symptom would be an occasional wrong note.
;
;		A note on for a channel with no patch loaded takes the
;		engine's DEFAULT patch, so this works before any bank
;		exists.  Channels 0 to 11 drive SID voices 0 to 11 and
;		channels 12 to 15 drive the four sample voices, until a
;		bank's channel map says otherwise.
;
;	BEN_CAPS	out	.A/.X	address of the capability block
;			out	carry clear
;
;		Size first: read the length, then as many bytes as you
;		understand, and stop.  Assembled from the resolved
;		build flags, so it cannot disagree with the blob it
;		sits in.  See BEN_CAP_* below.
;
;	BEN_TICK	out	carry clear
;
;		The engine's tick, for an embedder who took BEN_CFG_NOIRQ
;		and owns the vector themselves.  Call it from your
;		handler, once per interrupt, whatever the source - it
;		reads the CIA and works out whether there was anything
;		to do.
;
;		Do NOT call it as well as letting INIT take the vector.
;		The engine would tick twice and every tempo would be
;		double.
;
;	BEN_LOADBANK	.A/.X	pointer to a BEN_SOURCE
;			out	carry set if the size was zero or the bank
;				would not load
;
;		The M65D device map and the M65B patches, out of an MMA
;		image you have already put in memory.  Stops a song
;		first.  Patches stage in attic from $8000000, so the
;		image must not be there - $8400000 is the place.
;
;	BEN_PLAY	.A/.X	pointer to a BEN_SOURCE
;			.Y	BEN_PLAY_* flags; zero for none
;			out	carry set if the size was zero or the song
;				would not load
;
;		The MIDI track of the same image, from the top: format
;		0, one track.  It is COPIED to $8600000, so the image
;		may go afterwards.  While it plays CIA#1 runs at the
;		song's tick; at the end of the track it goes back to
;		the 250Hz clock - or, with BEN_PLAY_LOOP, to the top of
;		the track until BEN_STOP.  EVENT works throughout.
;
;	BEN_STOP	out	carry clear
;
;		The song stopped and everything silenced.
;
;	BEN_WHERE	out	.A/.X/.Y  the song's position, low first
;			out	carry set if no song plays, and 0
;
;		The song's tick: from the top of the track, or
;		PLAYAT's start, and counted again from 0 when it
;		loops.
;
;	BEN_PLAYAT	.A/.X	pointer to a BEN_SOURCEAT
;			.Y	BEN_PLAY_* flags; zero for none
;			out	carry set as PLAY
;
;		PLAY, from the start tick.  Every event before it is
;		applied but the notes and poly pressure: the tempo,
;		the time signature, programs, controllers, bend and
;		pressure stand at the start as they would have.  Its
;		first tick plays the events at the start.  A loop goes
;		to the top, or with BEN_PLAY_LOOPAT to the loop tick,
;		its events before applied again as the start's are,
;		inside the tick; a start past the end is the top.  The
;		events before the start are read under SEI, as the
;		copy is.  To loop a part of a song, end the track at
;		the part's end.
;
;	BEN_PATCH	.A/.X	pointer to a BEN_PATCHSRC
;			out	carry set if the size was zero, the
;				staging would reach the limit, or the
;				image would not read
;
;		LOADBANK without the stop and the clear: records added
;		to the bank already loaded, for an editor to be heard
;		at once.  The image is an M65D chunk, an M65B chunk or
;		both, holding only the records that change; a record
;		for a patch already loaded replaces it.  A song keeps
;		playing.
;
;		New data is staged after the old, which stays where it
;		was, so a voice still reading the old patch reads bytes
;		that are still there.  Nothing is reclaimed until the
;		next LOADBANK, so each call uses up staging.  Refused,
;		before a byte is written, when the staging cursor plus
;		the size plus SIZ_SND_CHUNK (1K) would pass the limit:
;		LOADBANK the whole bank then, which starts the staging
;		again.  The 1K is one sample's alignment, so send one
;		sample a call.  Before any LOADBANK the staging starts
;		at $8000000.  A sample's head without its data keeps
;		the data already loaded, so a change to the key, rate
;		or loop sends the head alone.  A new loop is heard on
;		the notes of that sample already sounding, once what
;		is in a streamed voice's ring has played; the key and
;		rate wait for the next note.
;
;		A channel map in it rebinds the voices, as LOADBANK's
;		does, and a sounding note may be cut by that.
;
;	BEN_MASK	.A	channels 0 to 7, a bit each, 0 the lowest
;			.X	channels 8 to 15
;			out	carry clear
;
;		Mute and solo while a song plays, with no restart: a
;		channel in the mask plays none of the song's notes, on,
;		off or poly pressure.  Its other events still apply, so
;		programs, controllers and bend stand as the song has
;		them when it leaves the mask.  A channel newly in the
;		mask has its notes released, as All Notes Off, on the
;		next tick.  EVENT is not masked.  It stands through
;		PLAY, STOP and the loop until set again; INIT clears
;		it.
;
;	BEN_LOADFILE, BEN_SETTEMPO
;			out	carry SET - not in the blob
;
;		The disk is the embedder's: load the image yourself and
;		hand it to PLAY and LOADBANK.  A build without
;		DEF_BLB_SONG answers carry set to PLAY, STOP and
;		LOADBANK as well.


;BEN_PLAY's .Y
BEN_PLAY_LOOP		=	$01	; from the top at the end of the track
BEN_PLAY_LOOPAT		=	$02	; PLAYAT: from its loop tick instead


;-----------------------------------------------------------
;An image handed to BEN_PLAY and BEN_LOADBANK
;-----------------------------------------------------------
;
;	Read where you put it, before anything of the engine's is
;	mapped - so outside the window under a shim: $2000 to
;	$7FFF or $9FFF, as big as the engine is.

	.struct	BEN_SOURCE
		base		.dword	; 28 bit, attic included
		size		.dword	; bytes; zero is refused
	.endstruct

;	BEN_PLAYAT's: a BEN_SOURCE, and the tick to start from.
	.struct	BEN_SOURCEAT
		base		.dword
		size		.dword
		start		.dword	; ticks from the top
		loop		.dword	; read only with BEN_PLAY_LOOPAT
	.endstruct

;	BEN_PATCH's: a BEN_SOURCE, and the first address the staging
;	may not reach.  The embedder's, since only it knows what
;	follows the staging in attic.
	.struct	BEN_PATCHSRC
		base		.dword
		size		.dword
		limit		.dword
	.endstruct


;-----------------------------------------------------------
;The configuration handed to BEN_INIT
;-----------------------------------------------------------
;
;	Copied out, so you need not keep it alive - and nothing would
;	tell you if you did.
;
;	SIZE FIRST, and nothing past it is read.  A program built
;	against a short struct keeps working against a longer one, and
;	every field it never knew about reads as zero, which is the
;	"not supplied" answer for all of them.

	.struct	BEN_CONFIG
		size		.byte	; sizeof, this byte included
		zppage		.byte	; the engine's base page.  NOT $01.
		bufpage		.byte	; sector buffer, 512 bytes, page aligned
		fnmpage		.byte	; filename buffer, one page
		ringbase	.dword	; sample rings, 28 bit address
		stagebase	.dword	; patch staging, in attic
		flags		.byte	; BEN_CFG_* below
	.endstruct

;	INIT does not take the interrupt vector; you will call BEN_TICK
;	yourself from your own handler.
;
;	FOR A BANKED ENGINE THIS IS NOT OPTIONAL.  The vector would
;	point inside the blob, and the moment you map the blob out that
;	address holds whatever replaced it - the CIA fires and the CPU
;	executes somebody else's bytes.  Set this, own the vector in
;	code that is always resident, map the engine in, call TICK, map
;	it out.
;
;	The engine still programs CIA#1's timers, because it has to -
;	the audio DMA alarm shares that interrupt line and an
;	unacknowledged one re-enters for ever.  TICK reads the CIA
;	itself, so your handler needs to know nothing about which timer
;	fired.
BEN_CFG_NOIRQ		=	$01

;	POLL'S WORK IN THE TICK.  Without it a note on only asks, and
;	the DMA that starts it runs at your next POLL; and a sample
;	longer than its ring needs a POLL per channel every 46ms at
;	22kHz, or a half plays twice.  POLL serves one channel a call,
;	so a main loop slower than about 10ms puts hits late and
;	repeats halves.  With it the tick pays that DMA: a chunk, or
;	the whole sample if it fits the ring, for each channel that
;	hit, and a chunk for each half played.  POLL stays safe to
;	call and has less to do.
BEN_CFG_TICKPOLL	=	$02

;	WHICH FIELDS DO ANYTHING TODAY, because a struct that promises
;	more than it delivers is worse than a short one:
;
;	  zppage    HONOURED.  $01 and $D0-$DF are refused.
;	  ringbase  HONOURED.  Zero leaves the rings where the build
;	            put them.  Must be PAGE ALIGNED - $D714 takes a
;	            page count - and all four rings must land in ONE
;	            64K bank, because a channel's start and end share
;	            a 16 bit end register.  Either is refused.
;	  stagebase STORED, NOT YET USED.  Its consumers are the bank
;	            loaders, and LOADBANK and LOADFILE both answer
;	            carry set in this blob.
;	  bufpage   STORED, NOT YET USED.  The disk loader's, and it
;	  fnmpage   is not in this blob either.
;
;	The three stored ones are read from the struct and kept, so a
;	build that gains the loaders gains them without an embedder
;	changing anything.

;	THE ENGINE OWNS ITS BASE PAGE OUTRIGHT.  It uses 34 bytes of
;	the 256 and you should not use any of them, because there is
;	no way for either side to check.  Two pages can never be
;	right and INIT refuses one of them:
;
;		$01	the CPU STACK.  Refused.
;		$D0-$DF	the I/O window.  The engine needs I/O banked
;			in to reach the SIDs, the audio DMA and the OPL.
;
;-----------------------------------------------------------
;The clock, which is TUNING and not a detail
;-----------------------------------------------------------
;
;	The engine builds its whole SID note table from the machine's
;	clock - _benitoCalcSIDFreq is the first thing INIT does - so
;	getting it wrong puts every note on the wrong pitch.  PAL and
;	NTSC are 3.9% apart, which is two thirds of a semitone.
;
;	DEF_SYN_CLOCK, when you build the blob:
;
;	  0  ASSUME.  The compiled fallback, which is PAL.  For a
;	     build that knows its machine.
;	  1  PROBE.  $D06F bit 7 picks the pair.  Exact for either
;	     standard as shipped, costs nothing, and is the default.
;	  2  MEASURE.  Times the clock against the raster at INIT.
;	     The only one that survives a core whose dividers are not
;	     the stock ones.  About 1,900 bytes and TWO SECONDS at
;	     INIT, which is why it is not the default.
;
;	In mode 2 the border changes colour for those two seconds and
;	goes back afterwards.  Two seconds of silence at startup is
;	indistinguishable from a hang, and the border is the only thing
;	the engine can say it on - see below.
;
;	THE ENGINE NEVER TOUCHES A SCREEN.  Not in any build.  Your
;	screen could be anywhere or absent, and a pointer to it is not
;	something the engine can be told.  The BORDER is different -
;	$D020 is one fixed register on every machine - so that is what
;	it uses, and only when it has something to report.
;
;	Build with DEF_SYN_RASTDBG=1 and the engine paints the border
;	while it works: one colour per device, so you can see where
;	the tick's time actually goes.


;	Every jump table entry saves your base page, switches to the
;	engine's, and puts yours back - so you never have to think
;	about it, including in the interrupt, which is the one entry
;	you never make.


;-----------------------------------------------------------
;The capability block BEN_CAPS points at
;-----------------------------------------------------------
;
;	BYTE 0 IS THE LENGTH, this byte included.  Read it first and do
;	not read past it.
;
;	THE BIT ASSIGNMENTS NEVER MOVE.  A new capability takes the
;	next free bit; reserved bits read zero.

BEN_CAP_SIZE		=	0	; length, including itself
BEN_CAP_DEVICES		=	1
BEN_CAP_PITCH		=	2
BEN_CAP_SID			=	3
BEN_CAP_DAC			=	4
BEN_CAP_CTRL		=	5
BEN_CAP_END			=	6	; word - one past the engine's last byte

;	byte 1 - the devices built in
BEN_CAPB_SID		=	$01
BEN_CAPB_DAC		=	$02
BEN_CAPB_OPL		=	$04

;	byte 2 - pitch.  The last two are DERIVED and are reported
;	because you cannot work them out from the three above without
;	knowing the engine's dependency graph.
BEN_CAPB_BEND		=	$01
BEN_CAPB_PORTA		=	$02
BEN_CAPB_VIB		=	$04
BEN_CAPB_PITCH		=	$08	; any of the three above
BEN_CAPB_MODCLK		=	$10	; the 250Hz clock has work to do

;	byte 3 - the SID's
BEN_CAPB_FILTER		=	$01
BEN_CAPB_WAVTBL		=	$02
BEN_CAPB_PLSTBL		=	$04
BEN_CAPB_PULSECLK	=	$08	; the tempo tick has work to do

;	byte 4 - the sample voices'
BEN_CAPB_DACENV		=	$01
BEN_CAPB_LOOPSUP	=	$02
BEN_CAPB_PAN		=	$04

;	bytes 6 and 7 - ONE PAST the last byte the engine occupies, so
;	a shim that maps it in can size the mapping from the engine
;	rather than from whatever it was built against:
;
;		segments = (BEN_CAP_END - BEN_BASE + $1FFF) / $2000
;
;	ZERO means the engine is not a standalone blob and has no
;	contiguous extent - which is what Rene and Delia report, since
;	there the engine is interleaved with a player.

;	byte 5 - the channel controllers
BEN_CAPB_EXPR		=	$01
BEN_CAPB_PEDAL		=	$02
BEN_CAPB_LEGATO		=	$04
BEN_CAPB_ENVCC		=	$08

;	WHAT BEN_CAPB_WAVTBL BEING CLEAR ACTUALLY MEANS, because the
;	name badly understates it: the SID patch record has no waveform
;	field, so the wave table is the ONLY source of one.  Without it
;	every SID voice plays a bare sawtooth, and sync, ring
;	modulation, pulse, triangle and noise all go with it - they are
;	bits of the same byte.
