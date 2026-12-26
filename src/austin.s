;	SPDX-License-Identifier: MIT
;	Copyright (c) 2026 Daniel England (M3wP)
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


;===========================================================
;The zero page map
;===========================================================
;
;THE WHOLE OF IT, in one place, because it is spread over five files
;and an embedder has to be told all of it.  There is no ZEROPAGE
;segment - nothing declares one and the linker's comes out empty - so
;every one of these is an absolute equate.
;
;	THE ENGINE'S, 34 bytes.  These are what george links and what
;	an embedder loses:
;
;		$80  ptrBenitoA32		benito, 4
;		$84  ptrBenitoB32		benito, 4
;		$88  ptrSndSrc			sandy, 4
;		$8C  ptrSndDst			sandy, 4
;		$90  ptrBenitoPBDat32		benito, 4
;		$94  ptrBenitoPBDes16		benito, 2
;		$A4  ptrSynOPL32		quincy and herbie, 4
;		$B0  ptrPatchData		the loaders, 4
;		$B4  ptrPatchTemp		the loaders, 4
;
;	THE PLAYERS', which george does not link:
;
;		$98  ptrRenSong32		rene, 4
;		$9E  valSynStat			poked from outside
;		$9F  valRenKeyIn		poked from outside
;		$A0  ptrNigChk			nigel, 2
;		$A2  ptrNigCpy			nigel, 2
;		$A0  ptrEveSrc32		evette, 4 - the blob's, never
;						with nigel
;		$A8  ptrMusOpt			mustafa, 2
;		$AA  ptrFoxMid			foxxy, 2
;		$B8  ptrScoDat			scott, 4
;		$BC  ptrFrauQ			frau, 2
;		$C2  numConv*			the display, 6
;		$C8  ptrScreen			the display, 4
;		$CC  ptrTemp0			the display, 4
;		$DE  bigglesworth or minime, whichever loader is built
;
;NOTHING HERE IS EVER USED AS A VALUE.  No immediate takes one, no DMA
;job descriptor holds one, and the hypervisor traps in bigglesworth
;pass their arguments in .X and .Y rather than through zero page.  That
;is what makes the base page safe to move: everything that reads these
;reads them as an ADDRESS, so B carries them all.
;
;And nothing reaches page zero by ABSOLUTE addressing, which would not
;follow B.  Checked, and worth re-checking after any sweep.

;The page the engine's zero page lives on, chosen at RUN time with TAB.
;
;Zero is the hardware default and emits no code at all, so the default
;build is byte for byte what it was without this.  Set it non zero to
;prove the mechanism on hardware - and note that valSynStat and
;valRenKeyIn move with it, so a monitor poking keys in has to follow.
	.ifndef	DEF_SYN_ZPPAGE
DEF_SYN_ZPPAGE		=	$00
	.endif

;Where the engine's own block starts within that page.  The symbols
;below must stay inside $00 to $FF or ca65 stops emitting base page
;addressing and the relocation silently stops working.
VAL_SYN_ZPBASE		=	$80

	.assert	VAL_SYN_ZPBASE >= $02 && VAL_SYN_ZPBASE <= $DB, error, "VAL_SYN_ZPBASE leaves the base page"


ptrPatchData		=	VAL_SYN_ZPBASE + $30
ptrPatchTemp		=	VAL_SYN_ZPBASE + $34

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

;Rene's read cursor into the buffered MIDI track, four bytes at $98.
;It has to be zero page because the tick reads through it with a 32
;bit indirect, and it is here rather than in rene.s so that the zero
;page map stays in one place - which is how $9F was known to be free.
ptrRenSong32		=	$98

;The window onto the OPL, four bytes at $A4.  ONE pointer rather
;than three: the register, data and status ports differ only in
;their low byte, so Z carries the port and this holds the page.
;$A4 to $A7 is the gap between nigel's pointers and mustafa's -
;both of nigel's are two bytes wide and mustafa starts at $A8.
;
;Shared by quincy and herbie, which is why it is not named for
;either of them.  They never run at the same time and each sets it
;before use.
ptrSynOPL32			=	VAL_SYN_ZPBASE + $24

;What the program is DOING, for anything driving it from outside.
;
;valRenKeyIn lets a harness type.  This is the other half: after a
;filename is entered there is a load of several seconds with nothing
;to read that says when it has finished, so a driver either sleeps
;and hopes or reads the screen and infers.  Both were tried today
;and both were wrong.
;
;$9E is deliberate.  It is the byte BELOW valRenKeyIn, so one
;sixteen byte monitor read of the $90 row carries the status and the
;key buffer together - and that is already the row a driver reads to
;see whether its last key was taken.
;
;IDLE, READY and PLAYING are DERIVED in the main loop, not set at
;the transitions into them.  A flag set on the way in has to be
;cleared on every way out, and the way out that gets missed is the
;one that matters - rene clears flgRenPlay at the end of a track
;with nobody pressing anything, which is precisely the path that
;would leave a hand maintained byte saying PLAYING for ever.
;
;The transient states are set, because the main loop is not running
;while they are true.  That is also what makes them safe: reaching
;the main loop at all is what clears them.
;
;READY and PLAYING are Rene's.  Delia has no transport and reports
;IDLE whenever it is in its main loop.
valSynStat			=	$9E

VAL_SYN_ST_BOOT		=	$00	;starting up
VAL_SYN_ST_IDLE		=	$01	;main loop, nothing loaded
VAL_SYN_ST_NAME		=	$02	;waiting for a filename
VAL_SYN_ST_LOAD		=	$03	;loading, do not send keys
VAL_SYN_ST_READY	=	$04	;loaded and stopped
VAL_SYN_ST_PLAY		=	$05	;playing
VAL_SYN_ST_TEST		=	$06	;a measurement has the machine

;Exported so they land in the linker's label file as well.  The
;addresses are fixed and will not move, but a harness that reads
;them out of obj/*.lbl cannot be wrong about them either.
	.export	valRenKeyIn
	.export	valSynStat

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

;Development scaffolding, for BOTH programs, and off in anything
;anybody else runs.
;
;RASTDBG paints the border to say where the time is going:
;
;	black		between interrupts - the machine is idle
;	white		the tick, general
;	light blue	processing MIDI messages, in handleEvent
;	CYAN		SID - the wave and pulse tables, and its
;			modulation walk
;	GREEN		DAC - its modulation walk
;	light green	DAC - a deferred sample transfer, in sandy
;	YELLOW		OPL - its modulation walk
;	RED		LATE, and sticky from the first time
;
;The OPL is yellow rather than orange because orange sits beside red
;on this palette, and red is the one colour here that has to be
;unmistakable at a glance.  A phase colour that can be confused with
;the alarm is a phase colour in the wrong place.
;
;The three device colours are the reason this was reworked.  The
;border could already say where the time went in the large; what it
;could not say is which DEVICE was spending it, and that became the
;question the moment the modulation walk grew a third loop over nine
;OPL voices with nobody able to see what it cost.
;
;It earned its place before that - the late ticks were found by
;watching red and the cost of fixing them was confirmed by watching
;green move out of the interrupt - but the green lives in sandy, and
;sandy is SHARED, so Delia painted it too and nobody had asked it to.
;The same is now true of benito, which is why every marker in there
;is behind the flag as well.
;
;BEATS prints the beat, top right, so a tester asked to listen at a
;particular moment has somewhere musical to be.  Separate because it
;is a different kind of thing: the border says where the TIME goes
;and is only ever useful to whoever is changing the engine, while
;the beat is useful to whoever is listening to it.
;
;Neither is expensive, and it is worth writing down that they are
;not, so nobody switches them off for the wrong reason.  A border
;write is four cycles.  The beat print is under a thousand cycles
;twice a second at 120bpm - five parts per million of a 40MHz
;machine, and it runs in the main loop rather than the tick.  They
;are off because scaffolding does not ship, not because they cost
;anything.
	.ifndef	DEF_SYN_RASTDBG
DEF_SYN_RASTDBG		=	1
	.endif
	.ifndef	DEF_SYN_BEATS
DEF_SYN_BEATS		=	1
	.endif


;===========================================================
;Device flags
;===========================================================
;
;Declared GUARDED rather than .define'd, so `ca65 -D DEF_DEV_SID=0`
;wins.  That is the whole point: an embedder configures from their
;own build line and never edits this file.  The DEF_SYN_ flags above
;are .define and cannot be overridden that way; converting them is
;its own change.
;
;Dropping a device drops its module whole - code, voice state and
;patch records together - because there is no BSS and every array is
;initialised data in the image.  robbie.s is 4,279 bytes, herbie.s
;5,623, amy.s 2,833.
;
;A FLAG MUST NEVER RENUMBER VOICES.  DEVICEMAP.md puts the voice
;number in the wire format, so an existing bank names SID voice 7
;absolutely.  The per-voice arrays stay twelve wide whatever is off.

	.ifndef	DEF_DEV_SID
DEF_DEV_SID		=	1
	.endif

	.ifndef	DEF_DEV_DAC
DEF_DEV_DAC		=	1
	.endif

	.ifndef	DEF_DEV_OPL
DEF_DEV_OPL		=	1
	.endif


;===========================================================
;Effect flags
;===========================================================
;
;These cut DIFFERENTLY from the device flags above, and the difference
;is the whole design.  A device flag wraps a whole .include and there
;is not one .if inside amy.s, robbie.s or herbie.s.  An effect is a
;thread running through the core AND through all three device modules
;at once, so these put guards inside them for the first time.
;
;What an embedder gets for turning the lot off is note on, note off
;and nothing else - about 3,400 bytes, which is 11% of Rene on top of
;whatever the device flags already took.
;
;Three more are DERIVED at the bottom of this file and are never
;requested: PITCH, MODCLK and PULSECLK.  Deriving beats forcing,
;because forcing lets somebody set DEF_EFF_PITCH=1 with nothing above
;it and buy an empty layer.
;
;WHAT A MISSING EFFECT DOES TO A PATCH: nothing.  A SID voice patch
;carrying a pulse table loads exactly as it does today on a build with
;no DEF_EFF_PLSTBL - the record is valid, the fields are there, and
;the walker simply never runs.  Unlike a missing DEVICE, which is
;accepted and dropped, this needs no loader change at all.
;
;CC 120, CC 123 and CC 121 are NOT here and never will be.  All Sound
;Off, All Notes Off and Reset All Controllers are panic controls; a
;build that ignores them hangs notes on with no way to get them back.

;The pitch family.  All three reduce to one offset in 256ths of a
;semitone, which is why they add rather than compose - but the devices
;consume that offset in two different shapes.  The DAC and the OPL sum
;all three (_benitoDACRate, _herbieVAdj); the SID bakes bend and glide
;into the base frequency and swings it at write time, so
;_benitoApplyVib is purely vibrato.
	.ifndef	DEF_EFF_BEND
DEF_EFF_BEND		=	1
	.endif

	.ifndef	DEF_EFF_PORTA
DEF_EFF_PORTA		=	1
	.endif

;	Reaches OUTSIDE the engine, alone among these: delia.s calls
;	benitoSetLFOStep directly and benitoSetLFORate is reached from
;	reneSetTimer.  Both programs have sites, not just benito.
	.ifndef	DEF_EFF_VIB
DEF_EFF_VIB		=	1
	.endif

;The SID's three.  Inside robbie.s and benitoPulse.
;
;	FILTER does NOT own _benitoFBase or the valBenFMod0 shadow.
;	_benitoSVol - CC 7, master volume - calls the one and read
;	modify writes the other, because the volume nibble and the
;	filter mode nibble are the same $D418 byte and a SID cannot be
;	read back.  Guard the whole filter block and CC 7 goes with it,
;	and the build still assembles: it just plays at whatever volume
;	the chip powered up with.
	.ifndef	DEF_EFF_FILTER
DEF_EFF_FILTER		=	1
	.endif

	.ifndef	DEF_EFF_WAVTBL
DEF_EFF_WAVTBL		=	1
	.endif

	.ifndef	DEF_EFF_PLSTBL
DEF_EFF_PLSTBL		=	1
	.endif

;The DAC's three.  Inside amy.s.
;
;	DACENV off CHANGES BEHAVIOUR AUDIBLY and is not a bug: a sample
;	note off cuts instead of releasing.
	.ifndef	DEF_EFF_DACENV
DEF_EFF_DACENV		=	1
	.endif

;	PAN alone drops CC 10 and the pan half of _benitoSetDACLvl.  The
;	128 byte quarter sine goes only when VIB is off too - see
;	DEF_EFF_SINTBL below.
	.ifndef	DEF_EFF_PAN
DEF_EFF_PAN		=	1
	.endif

	.ifndef	DEF_EFF_LOOPSUP
DEF_EFF_LOOPSUP		=	1
	.endif

;The channel controllers.  All four live in _benitoCCChange,
;_benitoNoteOn, _benitoNoteOff, _benitoInitCtrl and _benitoResetCtrl,
;and nowhere else.
	.ifndef	DEF_EFF_EXPR
DEF_EFF_EXPR		=	1
	.endif

	.ifndef	DEF_EFF_PEDAL
DEF_EFF_PEDAL		=	1
	.endif

	.ifndef	DEF_EFF_LEGATO
DEF_EFF_LEGATO		=	1
	.endif

	.ifndef	DEF_EFF_ENVCC
DEF_EFF_ENVCC		=	1
	.endif


;TIMES puts two numbers on the screen: the WORST interrupt entry
;seen, in microseconds, and how many entries ran past a whole tick.
;
;It exists because the border saying red is not a bug report.  Red
;says something ran late; these say how much headroom there was and
;how often it ran out, which is the difference between a machine
;comfortably inside its budget and one a tester got lucky with.
;
;It runs on CIA#2, which neither program uses for anything else,
;chained with BOTH LATCHES $FFFF so the composite counts down by
;exactly one per cycle and can simply be subtracted.  A CIA pair is
;a divider and not a 32 bit counter - Timer A reloads from its own
;latch at every underflow - so any other latch makes the composite
;jump and stop being linear.
;
;It used to read the tick's own CIA#1, and that was wrong twice: a
;borrow there means Timer A's low word wrapped, which depends on
;where in its countdown the entry began and not on whether the entry
;outlasted anything, and CIA#1's Timer A latch is the tempo so the
;composite cannot be read as one number at all.
;
	.ifndef	DEF_SYN_TIMES
DEF_SYN_TIMES		=	1
	.endif

;Dump every entry's raw timer readings into bank 5 - see
;benitoTimeOut.  Sixteen bytes a tick, 256 ticks, wrapping, so the
;buffer always holds the last few seconds.  For finding out what the
;timers are actually doing rather than what they ought to be.
	.ifndef	DEF_SYN_TLOG
DEF_SYN_TLOG		=	0
	.endif

;Price one DMA job on this machine - see quincyDMABench, reached
;with 'd' in Rene.
;
;It exists because sandy's comments have said "roughly 260us a
;chunk" since before the sample payloads moved to ATTIC RAM, and
;that figure was never measured against attic.  It matters more than
;an out of date comment usually does: an F018 job takes the bus and
;stops the CPU while it runs, so a refill holds the tick off for its
;whole duration whatever the I flag says, and the SIZE of a job is
;the only lever there is on that.  SIZ_SND_CHUNK is the knob and
;this is the instrument that says where to set it.
;
;Needs DEF_SYN_TIMES: it reads CIA#2 through _benitoTimeRd, which
;is the same clock valBenTPolW is measured on, so a number from the
;bench and a number from the poll compare directly.
;	Defaulted to the DEVICE, not to 1.  The bench measures sandy's
;	refill path, so without a DAC there is nothing for it to time -
;	and an .error alone would fail every DAC-less build by default.
;	Asking for it explicitly with no DAC still errors, below.
	.ifndef	DEF_SYN_DMABENCH
DEF_SYN_DMABENCH		=	DEF_DEV_DAC
	.endif

;Quincy measures the OPL's sample rate as well as the CIA and the
;SID.  It matters because the FM's F-number table scales with it
;and nothing establishes what the core clocks the OPL from - see
;doc/OPL.md.  A quarter tone is in play, not a rounding error.
;
;OFF by default for two reasons, neither of them cost.  Nothing
;consumes the number yet, so measuring it at every boot of a
;shipped build is scaffolding.  And these ports sit in the
;cartridge IO page - the FM landed at $DF40 by oversight rather
;than by design - so writing there unasked on somebody else's
;machine is not obviously free.
;
;The timers are believed unimplemented in the core, which does NOT
;make this pointless: its failure is the answer, and if a later
;core implements them the measurement is already written.
	.ifndef	DEF_SYN_OPLCAL
DEF_SYN_OPLCAL		=	0
	.endif

;Herbie, the minimal OPL driver, and rene's O / P / I keys that
;sound it.  Separate from OPLCAL because they do not have the same
;life: quincy's measurement stays useful the day a core implements
;the timers, while these keys come out the moment the driver is
;real and reachable through the device map.
	.ifndef	DEF_SYN_OPLTEST
DEF_SYN_OPLTEST		=	0
	.endif

;EVTEST puts a note on Q and its note off on W, queued from the MAIN
;LOOP through benitoQueueEvent while the song plays from the tick.
;
;That context is the one benitoQueueEvent exists for and the one that
;used to be unsafe, so it is the only place the queue can actually be
;tested.  Channel 9 key 38, which is a snare on any kit that follows
;the drum map.
;	GUARDED rather than .define'd, so `ca65 -D DEF_SYN_EVTEST=1`
;	turns it on without editing this file.  A .define cannot be
;	overridden that way, which is why every new flag takes this
;	shape and why the DEF_SYN_ ones above are still to convert.
	.ifndef	DEF_SYN_EVTEST
DEF_SYN_EVTEST		=	0
	.endif

;The diagnostic panels - herbieTune, herbieShow and sandyShow.
;
;They are the ONLY places the engine reaches outside itself for
;something that is not engine: quincy's row helper and scratch, and
;basil's number printer.  A standalone benito.bin has none of those, so
;the blob builds with this off and everything else builds with it on.
;
;Neither is load bearing.  herbieTune is two debug keys in rene.s, and
;sandyShow has no callers at all - it is assembled into both programs
;today only because nothing eliminates dead code from a single object.
	.ifndef	DEF_SYN_SHOW
DEF_SYN_SHOW		=	1
	.endif

;How the engine learns the SID and CIA clock rates.
;
;THIS IS TUNING, NOT A DETAIL.  benitoInit's first act is
;_benitoCalcSIDFreq, which builds the whole SID frequency table from
;valBenSIDCS - so a PAL constant on an NTSC machine puts every note on
;the wrong pitch, and the two standards are 3.9% apart.
;
;	0	ASSUME.  Whatever benito.s declares, which is PAL.
;		For a build that knows its machine and wants the
;		twenty bytes back.
;	1	PROBE.  $D06F bit 7, set for NTSC, picks the pair.
;		Exact for either standard as shipped.
;	2	MEASURE.  quincyAutoCal times it against the raster.
;		The only one that survives a core whose dividers are
;		not the stock ones, and the only one needing quincy.
;
;Rene and Delia call quincyAutoCal at startup, so 2 is what they are and
;what this defaults to.  benitolib.s defaults to 1 and refuses 2, since
;quincy is not in the blob.
	.ifndef	DEF_SYN_CLOCK
DEF_SYN_CLOCK		=	2
	.endif


;-----------------------------------------------------------
;What this build contains
;-----------------------------------------------------------
;	Printed at assembly rather than checked against a table of
;	expected sizes.  A size table goes stale the first time
;	anybody adds a routine, and a check that cries wolf is one
;	nobody reads.  This cannot go stale: it IS the flags.

	.out	"FEATURES LIST:"

	.if	DEF_DEV_SID
	.out	"  DEVICE SID"
	.endif

	.if	DEF_DEV_DAC
	.out	"  DEVICE DAC"
	.endif

	.if	DEF_DEV_OPL
	.out	"  DEVICE OPL"
	.endif

	.if	.not (DEF_DEV_SID | DEF_DEV_DAC | DEF_DEV_OPL)
	.error	"REQUIRES FEATURE: at least one DEVICE"
	.endif

;	Dependencies.  Each one names what is MISSING in the same words
;	the list above prints, so the error says which line to add
;	rather than which symbol failed to link.
	.if	DEF_SYN_OPLTEST
	.if	.not DEF_DEV_OPL
	.error	"DEF_SYN_OPLTEST REQUIRES FEATURE: DEVICE OPL"
	.endif
	.endif

;	The bench reads CIA#2 through _benitoTimeRd, whose state lives
;	behind DEF_SYN_TIMES.  quincy.s has asserted this all along and
;	never got to say it: an undefined symbol in the same file fires
;	first.  Stated HERE it wins, because austin is included first.
	.if	DEF_SYN_DMABENCH
	.if	.not DEF_SYN_TIMES
	.error	"DEF_SYN_DMABENCH REQUIRES FEATURE: DEF_SYN_TIMES"
	.endif
	.endif

;	And the rings it copies into, which are sandy's and go with the
;	DAC.  Reached only by asking for the bench explicitly, since the
;	default above already follows the device.
	.if	DEF_SYN_DMABENCH
	.if	.not DEF_DEV_DAC
	.error	"DEF_SYN_DMABENCH REQUIRES FEATURE: DEVICE DAC"
	.endif
	.endif

;	Two base pages that can never be right, and the first one is
;	why the proof build used $02 rather than $01.
;
;	Page 1 is the CPU STACK.  The engine's thirty four bytes would
;	land straight through the return addresses, and the crash would
;	arrive somewhere else entirely, minutes later.
	.if	DEF_SYN_ZPPAGE = $01
	.error	"DEF_SYN_ZPPAGE CANNOT BE $01 - page 1 is the CPU stack"
	.endif

;	And the I/O window.  The engine needs I/O banked in to reach the
;	SIDs, the audio DMA and the OPL, so a zero page on top of it
;	cannot work in any configuration.
	.if	(DEF_SYN_ZPPAGE >= $D0) && (DEF_SYN_ZPPAGE <= $DF)
	.error	"DEF_SYN_ZPPAGE CANNOT BE $D0 TO $DF - that is the I/O window"
	.endif

;	Six effects exist for one device only.  A device that is off
;	does NOT silently take them with it - it ERRORS, for the reason
;	DMABENCH established: a flag that appears to work is worse than
;	one that fails.
	.if	DEF_EFF_FILTER
	.if	.not DEF_DEV_SID
	.error	"DEF_EFF_FILTER REQUIRES FEATURE: DEVICE SID"
	.endif
	.endif

	.if	DEF_EFF_WAVTBL
	.if	.not DEF_DEV_SID
	.error	"DEF_EFF_WAVTBL REQUIRES FEATURE: DEVICE SID"
	.endif
	.endif

	.if	DEF_EFF_PLSTBL
	.if	.not DEF_DEV_SID
	.error	"DEF_EFF_PLSTBL REQUIRES FEATURE: DEVICE SID"
	.endif
	.endif

	.if	DEF_EFF_DACENV
	.if	.not DEF_DEV_DAC
	.error	"DEF_EFF_DACENV REQUIRES FEATURE: DEVICE DAC"
	.endif
	.endif

	.if	DEF_EFF_LOOPSUP
	.if	.not DEF_DEV_DAC
	.error	"DEF_EFF_LOOPSUP REQUIRES FEATURE: DEVICE DAC"
	.endif
	.endif

	.if	DEF_EFF_PAN
	.if	.not DEF_DEV_DAC
	.error	"DEF_EFF_PAN REQUIRES FEATURE: DEVICE DAC"
	.endif
	.endif


;-----------------------------------------------------------
;The derived flags
;-----------------------------------------------------------
;	Computed, never requested, and every .if in the code tests
;	these rather than working the graph out at the site.  Without
;	one resolution pass a dependency is a link error found one at a
;	time by whoever picked the unlucky combination.

;	The offset summation in _benitoDACRate and _herbieVAdj, and
;	_herbieVPitch's modulation call.  All three sources land in the
;	same 256ths of a semitone, so the arithmetic is worth carrying
;	for any one of them and worth nothing for none.
DEF_EFF_PITCH		=	DEF_EFF_BEND | DEF_EFF_PORTA | DEF_EFF_VIB

;	Whether benitoModulate's SID and OPL loops have any reason to
;	walk.  Exactly two things move a sounding voice on a tick - a
;	swing and a glide - and with neither of them the loop is twelve
;	iterations of nothing.
DEF_EFF_MODWALK		=	DEF_EFF_VIB | DEF_EFF_PORTA

;	Whether benitoModulate is anything but an RTS.  If it is not,
;	THE 250Hz CLOCK IS NOT NEEDED AT ALL - which george has to know,
;	because it is what decides whether the divider gets programmed.
;
;	The walk plus the sample envelope, which is the third thing the
;	clock exists for and the only one that is not a pitch.
DEF_EFF_MODCLK		=	DEF_EFF_MODWALK | DEF_EFF_DACENV

;	And whether benitoPulse is.  It is ENTIRELY the SID tables, so
;	a build without them has an engine with nothing to do on the
;	tempo tick.  The PLAYER still needs its own tempo counter; the
;	engine does not need this call.
DEF_EFF_PULSECLK	=	DEF_DEV_SID & (DEF_EFF_WAVTBL | DEF_EFF_PLSTBL)

;	valBenSinT0, the 128 byte quarter sine, is read by
;	_benitoSetDACLvl for the constant power pan AND by
;	_benitoStepLFO for the vibrato shape.  It is maths, not device
;	state, and it goes only when neither wants it.
DEF_EFF_SINTBL		=	DEF_EFF_PAN | DEF_EFF_VIB


	.if	DEF_EFF_BEND
	.out	"  EFFECT bend"
	.endif

	.if	DEF_EFF_PORTA
	.out	"  EFFECT portamento"
	.endif

	.if	DEF_EFF_VIB
	.out	"  EFFECT vibrato"
	.endif

	.if	DEF_EFF_FILTER
	.out	"  EFFECT filter"
	.endif

	.if	DEF_EFF_WAVTBL
	.out	"  EFFECT wave table"
	.endif

	.if	DEF_EFF_PLSTBL
	.out	"  EFFECT pulse table"
	.endif

	.if	DEF_EFF_DACENV
	.out	"  EFFECT sample envelope"
	.endif

	.if	DEF_EFF_PAN
	.out	"  EFFECT pan"
	.endif

	.if	DEF_EFF_LOOPSUP
	.out	"  EFFECT loop suppression"
	.endif

	.if	DEF_EFF_EXPR
	.out	"  EFFECT expression"
	.endif

	.if	DEF_EFF_PEDAL
	.out	"  EFFECT sustain pedal"
	.endif

	.if	DEF_EFF_LEGATO
	.out	"  EFFECT legato"
	.endif

	.if	DEF_EFF_ENVCC
	.out	"  EFFECT envelope controllers"
	.endif

;	The clocks are reported because a caller cannot work them out
;	from the effects without knowing the graph, and because an
;	embedder wiring up an interrupt needs to know which of them has
;	anything behind it.
	.if	DEF_EFF_MODCLK
	.out	"  CLOCK modulate, 250Hz"
	.endif

	.if	DEF_EFF_PULSECLK
	.out	"  CLOCK pulse, tempo"
	.endif

	.out	"END FEATURES"


;The OPL's three ports, in the slow device window.  $DF40, $DF50
;and $DF60.  Addressed through ptrQncOPL32 with Z carrying the
;port, so the page is what the pointer holds.
ADDR_OPL_PAGE		=	$07FFDF00
VAL_OPL_PRTREG		=	$40
VAL_OPL_PRTVAL		=	$50
VAL_OPL_PRTSTA		=	$60

;How often anything clocked in REAL time is stepped - the sample
;envelope, the vibrato, and the portamento that is coming.  Shared,
;because the step tables are calibrated in milliseconds and a table
;that means one thing in Delia and another in Rene is not a table.
;
;Delia divides its 1ms interrupt down to this.  Rene's interrupt is
;the MIDI tick and moves with the tempo, so it accumulates instead -
;see valRenModInc.
VAL_SYN_MODHZ		=	250

;The vibrato's phase increment at that rate: 5.5Hz over a 16 bit
;phase.  Rene used to size this from the tempo, which it no longer
;needs to do now that the clock underneath it is fixed.
VAL_SYN_MODINC		=	(11 * 65536 + VAL_SYN_MODHZ) / (2 * VAL_SYN_MODHZ)

;Microseconds per modulation step, which is what a tick period gets
;divided by to say how much of a step it is worth.
VAL_SYN_MODUS		=	1000000 / VAL_SYN_MODHZ

;Most modulation steps one tick may run before it gives up and lets
;the next one carry the rest.  Only a file under about 16 PPQN can
;reach it, and the same bound for the same reason as cntRenCatch:
;an interrupt with no ceiling on its work is a late tick waiting to
;happen.
VAL_SYN_MODMAX		=	8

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

;And the top of it.  The patch bank and the buffered song share this
;range, the song going in above whatever the patches used, so the one
;thing worth checking is that the song still fits.
VAL_REN_PBNKEND		=	$08800000

;Where rene buffers the MIDI track.  ATTIC, above the patches, and
;the reason is that chip RAM is not the engine's to spend - banks 2
;to 5 are where an embedder puts tiles and screen layers.
;
;Attic is slow RAM and the tick reads the track a byte at a time, so
;this IS the deadline, and a dense track may not make it.  That is
;why it is a knob: a build with chip RAM to spare can have it back
;with -D VAL_REN_SONGSTRT='$00020000' -D VAL_REN_SONGEND='$00060000',
;which is where this sat until 2026-09-09.
;
;4MB IN, NOT AT THE BOTTOM.  The patch bank starts at the bottom, and
;a song buffered there would land on the patches.  george has no
;patch bank and puts its raw MMA here instead, buffering back down to
;$08000000 - the same two halves in the opposite order, which is why
;this is a knob and not a constant.
	.ifndef	VAL_REN_SONGSTRT
VAL_REN_SONGSTRT	=	$08400000
	.endif
	.ifndef	VAL_REN_SONGEND
VAL_REN_SONGEND		=	$08800000
	.endif

;Half a sample ring, and a pure LATENCY knob.
;
;A refill is one DMA out of attic RAM, and an F018 job takes the
;bus and stops the CPU while it runs - so a refill holds the tick
;off for its whole duration whether or not interrupts are enabled.
;The size of a job is the only lever there is on that.
;
;quincyDMABench, on the machine, says attic costs 0.417 CIA counts
;a byte with a SEVEN count intercept, dead straight from 256 bytes
;to 4096.  A big DMA buys nothing: there is no per job economy to
;amortise, which is what $1000 was assuming.  Nor does it matter
;whether the read is sequential or cold - both measured the same,
;so the channel interleave costs nothing either.
;
;The total is fixed whatever this is set to.  At 44100Hz one
;streaming channel is 44100 * 0.417 = 18,390 counts a second, 1.84%
;of the machine, and four is 7.4%.  Shrinking the chunk does not
;reduce that by a byte; it chops it into pieces small enough to fit
;between ticks, and costs seven counts per extra piece.
;
;$400 is the knee.  A chunk is 435 counts against a tick of 4726
;and a handler of about 1700, so it is 15% of the budget where
;$1000 was 58%; the setup waste is 1.6%; and the alarm fires 43
;times a second per channel at 44100Hz, 172 across four, which is
;about 0.13% of the CPU.  Halving again halves something already
;small and doubles both of those.
;
;It also caps the RESIDENT load, which was the worse number.
;_sandyLoadWhole is one unsplittable DMA of up to a whole ring: at
;$1000 that was 3420 counts, over the red threshold on its own, on
;the first strike of any 8K sample.  It is 860 now.
;
;Two hard constraints on any value put here.  _sandyArm writes
;$D714 as a PAGE COUNT, so it must be a whole number of pages;
;and VAL_BEN_CHKMSK1 masks with its high byte, so it must be a
;power of two of at least $100.  Four rings must also still fit
;one 64K bank, because $D727/$D728 is 16 bits - at $400 they come
;to $2000 rather than $8000, which hands 24K of bank 1 back.
;
;It lives here rather than in sandy because benito aligns every
;sample in the staging area to it and benito is included first.
SIZ_SND_CHUNK		=	$0400


	.macro	__SYN_RASTER	col
;	Paint the border, if anybody is watching.
;
;	CLOBBERS .A AND THE FLAGS, deliberately - it is two
;	instructions and four cycles, and making it safe everywhere
;	would cost a PHA/PLA pair on a debug facility.  So it goes at
;	the TOP of a phase, where both are dead, and having one name
;	for it is what makes that rule reviewable in one place.
	.if	DEF_SYN_RASTDBG
		LDA	#col
		STA	$D020
	.endif
	.endmacro

;The border colours.  See the RASTDBG note above for what each one
;means; they are named here so a marker reads as the DEVICE it is
;timing rather than as a number.
VAL_SYN_RASTIDLE	=	$00
VAL_SYN_RASTTICK	=	$01
VAL_SYN_RASTLATE	=	$02
VAL_SYN_RASTSID	=	$03
VAL_SYN_RASTDAC	=	$05
VAL_SYN_RASTOPL	=	$07
VAL_SYN_RASTMIDI	=	$0E
VAL_SYN_RASTXFER	=	$0D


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

;The 45GS02's Q register is .A, .X, .Y and .Z taken together as one
;32 bit accumulator, and every Q instruction is the corresponding A
;instruction with a NEG NEG prefix in front of it.
;
;ca65 will not assemble LDQ by name.  This build rejects .setcpu
;"45GS02" outright and the sources ask for "4510", which knows
;nothing of Q - the mnemonics simply parse as labels.  It does know
;NEG though, and emits $42 for it, so the prefix is written as
;itself here rather than as a pair of .byte directives nobody can
;read.
;
;NOT PROVEN ON HARDWARE.  The bytes are certain - ca65 emits
;42 42 AD for NEG NEG LDA and that was checked - but the bytes are
;not the behaviour, and "the prefix promotes the A form to the Q
;form" is documentation and recollection, not something this project
;has measured.  If it is wrong, 42 42 AD simply runs as two negates
;and an eight bit load, and the top three bytes of whatever was
;being moved keep their old values - which looks like arithmetic
;going wrong somewhere else entirely.
;
;Nothing uses them for that reason.  benitoTimeOut did, and while it
;did there was no way to tell a fault in the timing from a fault in
;the prefix.  Prove them on something with an obvious answer before
;putting them anywhere that matters.
;
;EVERY ONE OF THESE CLOBBERS ALL FOUR REGISTERS.  That is what Q
;IS, and it is the reason they are not used everywhere a 32 bit
;value is handled: __REN_MOV_MEM32_MEM32 below costs three times
;the bytes and touches only .A, which is what most of its call
;sites need.  Reach for these only where .X, .Y and .Z are provably
;dead.
	.macro	__SYN_LDQ	mem
		NEG
		NEG
		LDA	mem
	.endmacro

	.macro	__SYN_STQ	mem
		NEG
		NEG
		STA	mem
	.endmacro

	.macro	__SYN_SBCQ	mem
		NEG
		NEG
		SBC	mem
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


;===========================================================
;TTY milestone reporting, over the hypervisor's serial trap
;===========================================================
;
;$D643 takes a character in .A and puts it on the debug TTY -
;the same COM4 the monitor uses, so a report can be read
;without stopping the machine or timing a breakpoint against
;a four second boot.
;
;OFF BY DEFAULT and emits nothing when it is.  Scaffolding.

	.ifndef	DEF_SYN_TTY
DEF_SYN_TTY		=	0
	.endif


;...........................................................
;	Say something, with a newline.  Costs one line where it
;	is used: the text goes after the branch that skips it, so
;	there is no string table to keep in step with the calls.
;
;	Every register is preserved, because a milestone that
;	changed the thing it reports on would be worse than none.
;...........................................................
	.macro	__TTY_S	text
	.if	DEF_SYN_TTY
	.local	@str, @over
		PHA
		PHX
		PHY

		LDX	#<@str
		LDY	#>@str
		JSR	ttyMsg

		PLY
		PLX
		PLA

		BRA	@over

@str:
		.byte	text, $0D, $0A, $00
@over:
	.endif
	.endmacro
