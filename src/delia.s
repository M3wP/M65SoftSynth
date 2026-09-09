;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 M3wP
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

	.setcpu		"4510"

;	Determine whether patch loading is from D81 or SDC.
	.ifndef	DEF_RENE_USEMINI
DEF_RENE_USEMINI		=	0
	.endif

;	Where the address comes from.  1 asks a server for one, 0
;	stands on the fixed address compiled into nigel.s.
;
;	Windows ICS is the reason 0 exists.  It has no reservation of
;	any kind - no interface for one and no supported registry key
;	- and it does not honour its own bindings across a restart.
;	The MEGA65's MAC is stable, being generated once from an
;	internal ID and kept in the configuration, so the machine is
;	asking as the same client every time and still being handed
;	a different address.
;
;	That matters more than it looks.  Bonjour makes the NAME
;	stable, but anything at the far end that remembers a
;	participant by address rather than resolving the name again -
;	rtpMIDI among them - is left pointing at a machine that has
;	moved, and shows the same synth twice.
	.ifndef	DEF_DELIA_USEDHCP
DEF_DELIA_USEDHCP		=	1
	.endif

	.feature	leading_dot_in_identifiers, loose_string_term

	.include	"austin.s"


;Microseconds per tick.  A millisecond, which divides exactly
;into the hundred microsecond units AppleMIDI counts in - the
;timestamp is the tick count times ten, with nothing rounded.
VAL_DEL_TICKUS		=	1000

;Ticks between wave and pulse table steps.  A 128th note at the
;tracker default of 125bpm is 15ms.
VAL_DEL_PULSE		=	15

;Column the version sits at on the banner row.  Past the banner, which
;is 38 characters, and clear of the 80 column edge.
VAL_DEL_VERCOL		=	48

;And where the two timing numbers sit on the same row: the worst
;interrupt entry in microseconds, then how many entries outlasted a
;whole tick.
;
;63 and not 58, which is where Rene's are.  The version is fourteen
;characters from column 48, so it ends at 62 - and numConvPRTINT
;always writes FIVE, padding rather than skipping, so anything
;earlier would have the version eat the peak's first digit.
VAL_DEL_TPKCOL		=	63
VAL_DEL_TLTCOL		=	71

;How often the vibrato LFO steps, in Hz, and the millisecond divider
;that gets there from the tick.
;
;This used to ride on benitoPulse, at the 128th note - 32 to 66Hz, and
;varying with the tempo.  A modulation clock that changes speed when the
;tempo does is wrong on its own, but the increment was worse: it came
;from reneSetTimer, sized for the millisecond period the CIA was given
;rather than for the pulse it was actually taken at, so the swing ran
;something like sixty six times too slow.
;
;250Hz is a flat divider off the tick, well past what an ear resolves as
;steps on a 5.5Hz swing, and it costs twelve key tests and a flag test
;when nothing is modulating.
VAL_DEL_MODHZ		=	VAL_SYN_MODHZ
VAL_DEL_MODMS		=	1000 / VAL_DEL_MODHZ

;Phase increment for that rate: 5.5Hz of a 16 bit phase, rounded.
;
;	inc = 5.5 * 65536 / VAL_DEL_MODHZ
;
;A constant because the rate is a constant, which is the whole point of
;moving off the pulse.
VAL_DEL_MODINC		=	(11 * 65536 + VAL_DEL_MODHZ) / (2 * VAL_DEL_MODHZ)

;Clocks measured before the tempo is believed.  Twenty four is one
;quarter note, which is both the natural window and long enough that
;the millisecond tick's own resolution stops mattering.
VAL_DEL_CLKWIN		=	24

;Except the first time.  Waiting a whole quarter note before believing
;anything leaves half a second on the default at 120bpm, and a note
;played into that has its tables change rate underneath it.  Six
;clocks is a sixteenth note - 125ms at 120bpm, so still under one
;percent, and four times sooner.
VAL_DEL_CLKFAST		=	6

;What a 128th note is allowed to be, in milliseconds.  120 is about
;16bpm and 4 is about 470 - well outside anything musical either
;way, so these only ever catch a garbled measurement.
VAL_DEL_PULSMIN		=	4
VAL_DEL_PULSMAX		=	120

;The MIDI queue between the network and the synth.  A power of
;two so the indices wrap with an AND.
VAL_DEL_MRING		=	32

;How many messages the tick will dispatch before handing the
;machine back.  A chord spreads over a few ticks instead of
;being done inside one, which keeps the tick short and the
;session clock honest.
VAL_DEL_MBURST		=	$04


;===========================================================
;Delia
;===========================================================
;
;A MEGA65 synthesizer you can PLAY, rather than one that plays
;a file at you.  A PC or a Mac opens an AppleMIDI session over
;the LAN and drives Benito's twelve SID voices and four audio
;DMA channels live.
;
;Same engine as Rene, same patch banks, same device map.  What
;is gone is the song: no MIDI file, no tempo map, no seeking.
;What is new is the network.
;
;Milestone one is the link and nothing above it.  Static
;address, ARP, and an answer to a ping.  That last is the whole
;point of stopping here: one command from the PC exercises the
;receive filter, both DMA directions, the checksum, ARP and
;IPv4 at once, and until it works nothing built on top of it
;could be trusted to be failing for its own reasons.
;
;===========================================================


;===========================================================
;BASIC interface
;-----------------------------------------------------------
	.code
;start 2 before load address so
;we can inject it into the binary
	.org		$07FF

	.byte		$01, $08		;load address

;BASIC next addr and this line #
	.word		_basNext, $000A
	.byte		$9E			;SYS command
	.asciiz		"2061"			;2061 and line end
_basNext:
	.word		$0000			;BASIC prog terminator
	.assert		* = $080D, error, "BASIC Loader incorrect!"
;-----------------------------------------------------------
bootstrap:
		JMP	init
;===========================================================


	.include	"benito.s"

	.include	"felicity.s"

	.if	DEF_DEV_DAC
	.include	"sandy.s"
	.endif

	.if	DEF_DEV_DAC
	.include	"amy.s"
	.endif

	.if	DEF_DEV_SID
	.include	"robbie.s"
	.endif

	.if	DEF_DEV_OPL
	.include	"herbie.s"
	.endif

	.include	"nigel.s"

	.include	"mustafa.s"

	.include	"foxxy.s"

	.include	"scott.s"

	.include	"frau.s"


;===========================================================
;===========================================================


;Shadow of the counters, so the screen is only redrawn when
;something has actually moved.  Redrawing five decimal
;conversions on every lap of a loop that does nothing else
;would be most of what the loop did.
valDelSeen:
	.word		$0000, $0000, $0000, $0000, $0000

valDelTmp:
	.byte		$00

;Last DHCP state drawn, so the line is only rewritten when it
;actually changes
valDelDHCP:
	.byte		$FF

;Milliseconds since the tick was started.  This is the clock the
;AppleMIDI session is timed from - Foxxy multiplies it by ten to
;get the hundred microsecond units the protocol counts in - so
;it is worth saying where its accuracy comes from: Quincy
;measures the CIA rate on this machine at boot, and
;reneSetTimer converts microseconds per tick against THAT,
;rather than against a constant that was right for some other
;core.
cntDelTick:
	.dword		$00000000

;Time left until the next benitoPulse, in milliseconds with eight
;fractional bits.
;
;Fractional because the tick counts WHOLE milliseconds and a 128th
;note is not one.  Rounding the period put the tables up to six and a
;half percent out - 10ms where 10.71 was wanted, at 175bpm - and a
;table stepping an arpeggio drifts a step against the beat every
;fifteen.  Keeping the remainder costs one subtract a tick and takes
;the error down to what the measurement has, under a tenth of one
;percent.
cntDelPulse:
	.word		VAL_DEL_PULSE * 256

;How long a 128th note is NOW, same 8.8.  Rene takes it from the
;file's tempo and division; Delia takes it from the DAW's timing
;clock, and stands on the 125bpm default until one arrives.
valDelPulse:
	.word		VAL_DEL_PULSE * 256

;Milliseconds left until the LFO steps again.
cntDelMod:
	.byte		VAL_DEL_MODMS

;Clocks seen in the window being measured, and the tick the window
;started at.
cntDelClk:
	.byte		$00
valDelClkT:
	.dword		$00000000

;Which page is on the screen.
;
;OFF is not a third page, it is the absence of one - and it is
;the headless mode from the roadmap.  Only the DRAWING stops:
;deliaIRQ keeps ticking, because the session clock is built on
;it and stopping that would drop the connection rather than
;merely tidy the screen.
VAL_DEL_PGSTAT		=	$00
VAL_DEL_PGCHAN		=	$01
VAL_DEL_PGOFF		=	$02

valDelPage:
	.byte	VAL_DEL_PGSTAT

;When the channel page was last drawn, and scratch for the
;subtraction that decides whether it is due again.
valDelChnTick:
	.word	$0000
valDelChnD:
	.word	$0000

;A note is gated on each MIDI channel, as the screen code to
;draw for it - a reverse space when it is, a plain one when it
;is not.
;
;Built per pass rather than kept up to date, because the
;ownership runs the wrong way: a voice knows its channel and a
;channel does not know its voices, and a POLY channel has
;several of them.
valDelGate0:
	.res	VAL_BEN_NUMMCHN, $20

;Where the channel page puts things.
VAL_DEL_CHNHDR		=	$02
VAL_DEL_CHNTOP		=	$04

;numConvPRTINT always writes FIVE characters - it pads with
;spaces rather than skipping - so every numeric field is five
;wide and whatever follows must start at least five later.
;Laid out four apart, "   13" lost its last digit to the mode
;beside it and every DAC row read 1.
VAL_DEL_CHNCCH		=	$00
VAL_DEL_CHNCDV		=	$06
VAL_DEL_CHNCVC		=	$0A
VAL_DEL_CHNCEX		=	$10
VAL_DEL_CHNCGT		=	$17

;How often the channel page may redraw, in milliseconds.
;
;Not a cosmetic limit.  The main loop is what refills sandy's
;rings, and a page that took long enough to miss a chunk would
;produce underruns and then display them - a diagnostic that
;manufactures the fault it reports is worse than none, because
;the number it shows is real.
VAL_DEL_CHNRATE		=	100

VAL_DEL_RNGCOL		=	$22
VAL_DEL_RNGCDA		=	$22
VAL_DEL_RNGCMD		=	$28
VAL_DEL_RNGCHF		=	$2D
VAL_DEL_RNGCFL		=	$33
VAL_DEL_RNGCUN		=	$3A

;Scratch for the subtraction.  Not shared with anything - it is
;written from the main loop with interrupts off and read one
;instruction later.
valDelClkD:
	.dword		$00000000

;The dividend for the tempo display, and the period the line was
;last drawn for, so it is only rewritten when it moves.
valDelBpmD:
	.dword		$00000000
valDelShown:
	.word		$0000

;A tempo has actually been measured, so the screen can say so rather
;than showing the default as though it meant something.
flgDelClk:
	.byte		$00

;Last session state drawn
valDelSess:
	.byte		$FF

;Set once a bank has been loaded, so the display can say NONE
;rather than an empty line - a synth with no instruments in it
;still makes a noise, and the difference matters.
flgDelBank:
	.byte		$00

;MIDI messages waiting to be played.
;
;The network is polled on the main loop and the synth is stepped
;from the tick, so a message parsed out of a packet cannot be
;handed straight to benitoEvent - it would land in the middle of
;benitoPulse walking the same twelve voices.  Wrapping the call
;in SEI would work and would stall the tick for the length of a
;note on; a queue removes the race instead of narrowing it, and
;lets a burst be spread over several ticks.
valDelMSt:
	.res		VAL_DEL_MRING, $00
valDelMD1:
	.res		VAL_DEL_MRING, $00
valDelMD2:
	.res		VAL_DEL_MRING, $00

cntDelMHead:
	.byte		$00
cntDelMTail:
	.byte		$00

;Messages dropped because the queue was full.  Should never
;move; if it does, the tick is not draining fast enough.
cntDelMLost:
	.word		$0000

valDelPutS:
	.byte		$00
valDelPutD1:
	.byte		$00
valDelPutD2:
	.byte		$00

;The math unit's inputs, held across the tick.  See deliaIRQ.
valDelMath:
	.res		8, $00


strDelBanner:
	.defPStr	"DELIA - MEGA65 NETWORK MIDI SYNTHESIZER"

strDelLink:
	.defPStr	"LINK"
strDelMAC:
	.defPStr	"MAC"
strDelIP:
	.defPStr	"IP"

strDelRX:
	.defPStr	"RX FRAMES"
strDelTX:
	.defPStr	"TX FRAMES"
strDelARP:
	.defPStr	"ARP"
strDelICMP:
	.defPStr	"ICMP"
strDelUDP:
	.defPStr	"UDP"
strDelDrop:
	.defPStr	"DROPPED"

strDelFlip:
	.defPStr	"FLIPS/TXF"

strDelDHCP:
	.defPStr	"DHCP"

strDelSess:
	.defPStr	"SESSION"
strDelCK:
	.defPStr	"CK/IN/MIDI"

strDelUp2:
	.defPStr	"UPTIME/LOST"

;The labels sit over five wide, right aligned number fields,
;so they are right aligned too - see VAL_DEL_CHNCCH.
strDelChanHd:
	.defPStr	"   CH DEV   VCE   EXP  ON"
strDelRingHd:
	.defPStr	"  DAC MODE  HALF FILLS  UNDER"

strDelDevSID:
	.defPStr	"SID"
strDelDevDAC:
	.defPStr	"DAC"
strDelDevOPL:
	.defPStr	"OPL"
strDelDevOff:
	.defPStr	"---"

;All one length, so a shorter mode never leaves the tail of a
;longer one behind it.
strDelModStrm:
	.defPStr	"STRM"
strDelModRes:
	.defPStr	"RES "
strDelModOff:
	.defPStr	"OFF "

strDelTempo:
	.defPStr	"TEMPO"

;All one length, so a shorter state never leaves the tail of a
;longer one behind it on the line.
strDelTNone:
	.defPStr	"125 DEFAULT - NO CLOCK "
strDelTBpm:
	.defPStr	"      FROM MIDI CLOCK  "

strDelBank:
	.defPStr	"BANK"
strDelKeys:
	.defPStr	"F1 LOAD BANK   HELP CLOCK TEST"

strDelNoBank:
	.defPStr	"NONE - PRESS F1                     "
strDelBlank:
	.defPStr	"                                    "

strDelLoad:
	.defPStr	"LOAD PATCH BANK - NAME, THEN RETURN"
strDelAnyK:
	.defPStr	"PRESS A KEY"

strDelSIdle:
	.defPStr	"LISTENING ON 5004           "
strDelSCtrl:
	.defPStr	"INVITED - AWAITING DATA PORT"
strDelSUp:
	.defPStr	"UP                          "

;All one length, so a shorter state never leaves the tail of a
;longer one behind it on the line.
strDelDOff:
	.defPStr	"OFF - FIXED ADDRESS         "
strDelDDis:
	.defPStr	"DISCOVERING...              "
strDelDReq:
	.defPStr	"REQUESTING...               "
strDelDBnd:
	.defPStr	"BOUND                       "
strDelDFai:
	.defPStr	"NO SERVER - FIXED ADDRESS   "

strDelEth:
	.defPStr	"ETH D6E1/5"
strDelLast:
	.defPStr	"LAST FRAME"

strDelBring:
	.defPStr	"BRINGING UP - FOUR SECONDS FOR THE PHY"
strDelUp:
	.defPStr	"UP                                    "


;-----------------------------------------------------------
init:
;-----------------------------------------------------------
;	disable standard CIA irqs
		LDA	#$7F
		STA	$DC0D		;CIA IRQ control

;	No decimal mode, no interrupts
		CLD
		SEI

;	THE MACHINE AS WE NEED IT, whatever we arrived from.  A C64
;	mode boot leaves all of this already true; BASIC 65 does not,
;	and a release build is launched from there.
;
;	The port first.  `a:` forced absolute because $0000 and $0001
;	are the CPU port rather than page zero, and zero page
;	addressing would follow the base page this routine sets later.
		LDA	#$00
		STA	a:$00
		LDA	#$37
		STA	a:$01

;	Then everything unmapped, both halves.
		LDA	#$00
		LDX	#$0F
		LDY	#$00
		LDZ	#$0F
		MAP

		LDA	#0
		TAX
		TAY
		TAZ
		MAP
		EOM

;	And the VIC-IV key, before initM65IOFast turns it again.
		LDA	#$00
		STA	$D02F

;	Setup Mega65 features and speed
		JSR	initM65IOFast

;	Disable ROM write-protect
		LDA	#$70
		STA	$D640
;	The trap needs the instruction slot after it.  CLV rather than
;	NOP, because NOP is the 45GS02's 32 bit prefix and would attach
;	itself to whatever came next.
		CLV

;	And the base page, before anything reads or writes one.  Under
;	the SEI deliberately: an interrupt arriving between here and the
;	TAB would run on the wrong page.
;
;	Emits nothing at all when the page is zero, which is the
;	hardware default and the shipping build.
	.if	DEF_SYN_ZPPAGE
		LDA	#DEF_SYN_ZPPAGE
		TAB
	.endif

;	Clear the input buffer
		LDX	#$00
@loop0:
		LDA	$D610
		STX	$D610
		BNE	@loop0

;	$0400, not $C000.  The buffer used to sit just above a program
;	that stopped at $C000; the ceiling is the I/O page now, so up
;	there it would be overwritten by the code it is meant to load.
	.if	.not	DEF_RENE_USEMINI
		LDA	#$04
		STA	Z:ptrBigglesBufHi
		LDA	#$03
		STA	Z:ptrBigglesFNmHi
	.endif

;	make sure that the IO port is set to output
;	The CPU PORT, not zero page - $0000 and $0001 are intercepted by
;	the processor itself.  a: forces absolute so they cannot follow
;	the base page, which is exactly what must not happen here.
		LDA	a:$00
		ORA	#$07
		STA	a:$00

;	Exclude BASIC and KERNAL from the memory map.  Rene does this
;	inside initIRQ; Delia needs it much earlier, because Nigel's
;	frame buffers live at $EA00 and $F200 and the CPU has to see
;	RAM there rather than the KERNAL.
		LDA	#$1D
		STA	a:$01

		JSR	initState
		JSR	initScreen
		JSR	initAudio

		JSR	_deliaBanner

;	quincyAutoCal ends with CLI, and Delia has no player IRQ to
;	come back to yet.  Somewhere to land, and nothing left able
;	to raise an interrupt, before that happens.
		JSR	_deliaSafeIRQ

;	Measure the clock BEFORE benitoInit, which builds the note
;	table from it.  It is also what the session clock will be
;	timed from once there is a session.
		JSR	quincyAutoCal

		JSR	benitoInit
	.if	DEF_DEV_DAC
		JSR	sandyInit
	.endif

;	Four and a half seconds of it, nearly all waiting for the
;	PHY, so say so first - silence that long is indistinguishable
;	from a hang.
		LDA	#$02
		LDX	#<strDelBring
		LDY	#>strDelBring
		JSR	_deliaSayVal

		JSR	nigelInit

;	Ask for an address.  It carries on in the main loop rather
;	than blocking here - the screen is more use showing the
;	attempt than frozen during it.
	.if	DEF_DELIA_USEDHCP
		JSR	mustafaStart
	.endif

		JSR	foxxyInit

		JSR	scottInit

;	After nigelInit, because the name is made out of the MAC.
		JSR	frauInit

;	Last, because it is the point at which the synth starts
;	stepping and the session clock starts running
		JSR	_deliaStartIRQ

		JSR	_deliaRedraw


;-----------------------------------------------------------
main:
;-----------------------------------------------------------
;	Being here at all is what says we are not loading - see
;	valSynStat in austin.  Delia has no transport, so IDLE is the
;	only steady state it has to report.
		LDA	#VAL_SYN_ST_IDLE
		STA	valSynStat

		JSR	nigelPoll

	.if	DEF_DEV_DAC
		JSR	sandyPoll
	.endif

	.if	DEF_DELIA_USEDHCP
		JSR	mustafaPoll
	.endif

		JSR	scottPoll

		JSR	frauPoll

		JSR	_deliaRefresh

		LDA	$D610
		BEQ	main

		LDX	#$00
		STX	$D610

;	HELP runs the clock test, exactly as it does in Rene.  'c'
;	does the same and stays undocumented, because this is a test
;	other people are asked to run and a second way in is the
;	difference between a report and a shrug.
		CMP	#$F1
		BNE	@tstpage

		JSR	_deliaLoadBank

		JMP	main

@tstpage:
		CMP	#$F5
		BNE	@tstf7

		LDA	#VAL_DEL_PGCHAN
		JSR	_deliaPage

		JMP	main

@tstf7:
		CMP	#$F7
		BNE	@tstclock

		LDA	#VAL_DEL_PGSTAT
		JSR	_deliaPage

		JMP	main

@tstclock:
		CMP	#VAL_REN_KEYHELP
		BEQ	@doclock

		CMP	#'c'
		BNE	main

@doclock:
		JSR	quincyCalibrate

;	The report IS the test - it is the thing testers are asked to
;	read back.  quincyCalibrate takes the whole screen to print
;	it, and Delia's counters would start writing over it within
;	the second, so hold it until a key says it has been read.
@wait0:
		LDA	$D610
		BEQ	@wait0

		LDX	#$00
		STX	$D610

		JSR	initScreen
		JSR	_deliaRedraw

		JMP	main


;-----------------------------------------------------------
deliaUDPRecv:
;-----------------------------------------------------------
;	Every datagram that survives Nigel arrives here, and gets
;	routed by the port it was addressed to.
;
;	This is the seam the session module plugs into: 5004 and
;	5005 join the chain below, and 5353 after that.  Nigel
;	deliberately knows none of those numbers.

		LDA	valNigUDstP
		BNE	@no0

		LDA	valNigUDstP + 1

		CMP	#VAL_MUS_PORTC
		BNE	@no0

		JMP	mustafaUDP

@no0:
		LDA	valNigUDstP
		CMP	#>VAL_FOX_CTRLP
		BNE	@none0

		LDA	valNigUDstP + 1

		CMP	#<VAL_FOX_CTRLP
		BNE	@tstdata0

		JMP	foxxyCtrl

@tstdata0:
		CMP	#<VAL_FOX_DATAP
		BNE	@none0

		JMP	foxxyData

@none0:
		LDA	valNigUDstP
		CMP	#>VAL_FRAU_PORT
		BNE	@nomdns0

		LDA	valNigUDstP + 1
		CMP	#<VAL_FRAU_PORT
		BNE	@nomdns0

		JMP	frauUDP

@nomdns0:
		RTS


;-----------------------------------------------------------
_deliaPage:
;-----------------------------------------------------------
;	.A	IN	The page this key asks for.
;
;	Asking for the page you are already looking at turns the
;	display off instead.  One key per page and no separate
;	key for "off" - which also means there is no way to end up
;	on a page you did not ask for.

		CMP	valDelPage
		BNE	@set0

		LDA	#VAL_DEL_PGOFF

@set0:
		STA	valDelPage

		JSR	initScreen

		LDA	valDelPage
		CMP	#VAL_DEL_PGOFF
		BEQ	@out0

		JMP	_deliaRedraw

@out0:
		RTS


;-----------------------------------------------------------
_deliaAtRC:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X	IN	Column
;
;	_deliaRow only reaches the start of a line, and the channel
;	page is two columns of things rather than one.

		PHX

		JSR	_deliaRow

		PLX

		TXA
		CLC
		ADC	numConvHeapPtr
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		RTS


;-----------------------------------------------------------
_deliaSayRC:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X	IN	Column
;	ptrTemp0 IN	Pascal string

		JSR	_deliaAtRC

		JMP	_deliaSay


;-----------------------------------------------------------
_deliaRedraw:
;-----------------------------------------------------------
;	Everything on the screen, from scratch.  Used once at
;	startup and again after the clock test has taken the
;	display over.

		LDA	valDelPage
		CMP	#VAL_DEL_PGCHAN
		LBEQ	_deliaChanDraw
		CMP	#VAL_DEL_PGOFF
		BEQ	@off0

		JSR	_deliaBanner

		LDA	#$02
		LDX	#<strDelUp
		LDY	#>strDelUp
		JSR	_deliaSayVal

		JSR	_deliaShowMAC
		JSR	_deliaShowIP
		JSR	_deliaShowDHCP
		JSR	_deliaShowSess
		JSR	_deliaShowTempo
		JSR	_deliaShowBank
		JSR	scottShow

		JMP	_deliaCounters

@off0:
		RTS


;-----------------------------------------------------------
_deliaChanDraw:
;-----------------------------------------------------------
;	The channel page, from scratch.  Only what never changes -
;	the headings and the channel numbers - because everything
;	else is redrawn every lap anyway.

		JSR	_deliaBanner

		LDA	#<strDelChanHd
		STA	ptrTemp0
		LDA	#>strDelChanHd
		STA	ptrTemp0 + 1
		LDA	#VAL_DEL_CHNHDR
		LDX	#$00
		JSR	_deliaSayRC

		LDA	#<strDelRingHd
		STA	ptrTemp0
		LDA	#>strDelRingHd
		STA	ptrTemp0 + 1
		LDA	#VAL_DEL_CHNHDR
		LDX	#VAL_DEL_RNGCOL
		JSR	_deliaSayRC

;	Channel numbers, one based, because that is what a DAW
;	shows and arguing with the DAW helps nobody.
		LDX	#$00

@chan0:
		PHX

		TXA
		CLC
		ADC	#$01
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_CHNCCH
		JSR	_deliaAtRC

		JSR	numConvPRTINT

		PLX
		INX
		CPX	#VAL_BEN_NUMMCHN
		BNE	@chan0

;	And the four DAC numbers, which are MIDI channels 13 to 16
;	however they are addressed here.
	.if	DEF_DEV_DAC
		LDX	#$00

@ring0:
		PHX

		TXA
		CLC
		ADC	#(VAL_BEN_NUMSVCE + 1)
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_RNGCDA
		JSR	_deliaAtRC

		JSR	numConvPRTINT

		PLX
		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@ring0
	.endif

		RTS


	.if	DEF_SYN_TIMES
;-----------------------------------------------------------
_deliaShowTimes:
;-----------------------------------------------------------
;	The worst interrupt entry in microseconds, and how many
;	entries outlasted a whole tick.  On the banner row, because
;	that row is there whichever page is showing - a tester should
;	not have to find the right page to read a fault.

		LDA	#$00
		JSR	_deliaRow

		CLC
		LDA	numConvHeapPtr
		ADC	#VAL_DEL_TPKCOL
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	valBenTPk
		STA	numConvVALUE
		LDA	valBenTPk + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

		LDA	#$00
		JSR	_deliaRow

		CLC
		LDA	numConvHeapPtr
		ADC	#VAL_DEL_TLTCOL
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	cntBenLate
		STA	numConvVALUE
		LDA	cntBenLate + 1
		STA	numConvVALUE + 1

		JMP	numConvPRTINT
	.endif


;-----------------------------------------------------------
_deliaChanRefresh:
;-----------------------------------------------------------
;	The live half of the channel page.
;
;	Rate limited, and for a real reason rather than tidiness -
;	see VAL_DEL_CHNRATE.  Sixteen channels and four rings come
;	to sixty four decimal conversions, and this loop is also
;	what keeps the rings fed.
;
;	The tick is read without SEI.  A torn read of a millisecond
;	counter being compared against a hundred costs one frame
;	drawn early, which is a better trade than stalling the
;	interrupt that the session clock is built on.

		SEC
		LDA	cntDelTick
		SBC	valDelChnTick
		STA	valDelChnD
		LDA	cntDelTick + 1
		SBC	valDelChnTick + 1
		STA	valDelChnD + 1

		LDA	valDelChnD + 1
		BNE	@draw0

		LDA	valDelChnD
		CMP	#VAL_DEL_CHNRATE
		BCS	@draw0

		RTS

@draw0:
		LDA	cntDelTick
		STA	valDelChnTick
		LDA	cntDelTick + 1
		STA	valDelChnTick + 1

	.if	DEF_SYN_TIMES
		JSR	_deliaShowTimes
	.endif

;	Which channels are gated.  Walked from the VOICES, because
;	that is the direction the map runs - valBenVChn0 says who
;	owns a voice, and a POLY channel owns several, so asking
;	the channel would miss whichever one actually took the note.
		LDX	#(VAL_BEN_NUMMCHN - 1)
		LDA	#$20

@gate0:
		STA	valDelGate0, X
		DEX
		BPL	@gate0

	.if	DEF_DEV_SID
		LDX	#$00

@gate1:
		LDA	valBenVKey0, X
		CMP	#$FF
		BEQ	@gate2

		LDY	valBenVChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@gate2

		LDA	#$A0
		STA	valDelGate0, Y

@gate2:
		INX
		CPX	#VAL_BEN_NUMSVCE
		BNE	@gate1
	.endif

;	The DAC voices keep their own gate - a sample that ends in
;	hardware never says so, and $D720 does not read back.
	.if	DEF_DEV_DAC
		LDX	#$00

@gate3:
		LDA	flgSndGate0, X
		BEQ	@gate4

		LDY	valBenDChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@gate4

		LDA	#$A0
		STA	valDelGate0, Y

@gate4:
		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@gate3
	.endif

;	And the OPL, which had no pass here at all - an FM channel
;	looked silent however hard it was playing.
;
;	From the KEY and not from a gate flag, because the chip has
;	no such flag and neither does the driver: herbieVoiceOff
;	writes $FF into valHrbKey0 and that is the only "nothing is
;	sounding here" this device has.
	.if	DEF_DEV_OPL
		LDX	#$00

@gate5:
		LDA	valHrbKey0, X
		CMP	#$FF
		BEQ	@gate6

		LDY	valHrbChn0, X
		CPY	#VAL_BEN_NUMMCHN
		BCS	@gate6

		LDA	#$A0
		STA	valDelGate0, Y

@gate6:
		INX
		CPX	#VAL_BEN_NUMOVCE
		BNE	@gate5

;	The five drums as well, and they are NOT on the voices above
;	- a percussion voice is its own hardware and keeps its own
;	key.  The channel is reached through the melodic channel the
;	role borrows, which is what rhythm mode claimed for the kit
;	in the first pass of _benitoBindVoices.
		LDX	#$01

@gate7:
		LDA	valHrbDKey0, X
		CMP	#$FF
		BEQ	@gate8

		LDY	valHrbRChn, X
		LDA	valHrbChn0, Y
		CMP	#VAL_BEN_NUMMCHN
		BCS	@gate8

		TAY
		LDA	#$A0
		STA	valDelGate0, Y

@gate8:
		INX
		CPX	#$06
		BNE	@gate7
	.endif

		LDX	#$00

@chan0:
		PHX

;	What is driving this channel
		LDA	valBenChDev0, X
	.if	DEF_DEV_SID
		CMP	#VAL_BEN_DEV_SID
		BEQ	@sid0
	.endif
	.if	DEF_DEV_DAC
		CMP	#VAL_BEN_DEV_DAC
		BEQ	@dac0
	.endif
	.if	DEF_DEV_OPL
		CMP	#VAL_BEN_DEV_OPL
		BEQ	@opl0
	.endif

		LDA	#<strDelDevOff
		LDY	#>strDelDevOff
		BRA	@dev0

	.if	DEF_DEV_OPL
@opl0:
		LDA	#<strDelDevOPL
		LDY	#>strDelDevOPL
		BRA	@dev0
	.endif

	.if	DEF_DEV_SID
@sid0:
		LDA	#<strDelDevSID
		LDY	#>strDelDevSID
		BRA	@dev0
	.endif

	.if	DEF_DEV_DAC
@dac0:
		LDA	#<strDelDevDAC
		LDY	#>strDelDevDAC
	.endif

@dev0:
		STA	ptrTemp0
		STY	ptrTemp0 + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_CHNCDV
		JSR	_deliaSayRC

;	Which voice it holds
		PLX
		PHX

		LDA	valBenChVce0, X
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_CHNCVC
		JSR	_deliaAtRC

		JSR	numConvPRTINT

;	And how hard it is being asked to play
		PLX
		PHX

	.if	DEF_EFF_EXPR
		LDA	valBenExpr0, X
	.else
		LDA	#$7F
	.endif
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_CHNCEX
		JSR	_deliaAtRC

		JSR	numConvPRTINT

;	And whether anything is sounding on it.  Written straight
;	to the screen as a code rather than through a string,
;	because it is one character and half of them are reversed.
		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_CHNCGT
		JSR	_deliaAtRC

		PLX
		PHX

		LDA	valDelGate0, X
		LDY	#$00
		STA	(numConvHeapPtr), Y

		PLX
		INX
		CPX	#VAL_BEN_NUMMCHN
		LBNE	@chan0

	.if	DEF_DEV_DAC
;	falls into the rings
	.else
;	With no rings there is nothing to fall into, and this is the
;	end of the refresh.
		RTS
	.endif


;-----------------------------------------------------------
	.if	DEF_DEV_DAC
_deliaRingRefresh:
;-----------------------------------------------------------
;	What the four streaming rings are doing.
;
;	MODE is the one that matters while this is being brought
;	up.  RES means the whole sample is in the ring and the
;	hardware is playing it unaided - no refills, no poll, and
;	the same path samples took before any of this existed.
;	STRM means it is too big for that and is being fed.

		LDX	#$00

@ring0:
		PHX

		LDA	flgSndActv0, X
		BNE	@strm0

;	Not streaming - but is it sounding?
;
;	This used to ask $D720 for its enable bit.  The reason
;	recorded here for dropping it was WRONG, and is corrected
;	rather than deleted because it was believed for a while:
;	the control register DOES read back.  Measured on hardware
;	2026-09-04, cold boot and no note ever played, all four
;	read $0C where _benitoInitDACs wrote $08.  Bit 3 is there.
;	Bit 2 is set as well and we never wrote it, so the readback
;	is not purely the control byte - but it is not fiction.
;	The old "it reads 4" was taken while the register-offset
;	bug was live and scattering control bytes into $D722-$D726.
;
;	flgSndWhole0 stays regardless.  It is our own state and
;	answers the question actually being asked - the ring holds
;	one whole sample, which is only ever true when a resident
;	one was put there - and it does not depend on EN reading
;	back, which is the half still unmeasured.
		LDA	flgSndWhole0, X
		BEQ	@off0

		LDA	#<strDelModRes
		LDY	#>strDelModRes
		BRA	@mode0

@off0:
		LDA	#<strDelModOff
		LDY	#>strDelModOff
		BRA	@mode0

@strm0:
		LDA	#<strDelModStrm
		LDY	#>strDelModStrm

@mode0:
		STA	ptrTemp0
		STY	ptrTemp0 + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_RNGCMD
		JSR	_deliaSayRC

;	Which half the player is in
		PLX
		PHX

		LDA	valSndHalf0, X
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_RNGCHF
		JSR	_deliaAtRC

		JSR	numConvPRTINT

;	Refills done
		PLX
		PHX

		TXA
		ASL
		TAY

		LDA	cntSndFill0, Y
		STA	numConvVALUE
		LDA	cntSndFill0 + 1, Y
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_RNGCFL
		JSR	_deliaAtRC

		JSR	numConvPRTINT

;	And refills that came too late, which should be nought
		PLX
		PHX

		TXA
		ASL
		TAY

		LDA	cntSndUndr0, Y
		STA	numConvVALUE
		LDA	cntSndUndr0 + 1, Y
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	#VAL_DEL_CHNTOP
		LDX	#VAL_DEL_RNGCUN
		JSR	_deliaAtRC

		JSR	numConvPRTINT

		PLX
		INX
		CPX	#VAL_SND_NUMCHAN
		LBNE	@ring0

		RTS
	.endif


;-----------------------------------------------------------
_deliaShowBank:
;-----------------------------------------------------------
;	Which bank is loaded, if any.

		LDA	#$14
		LDX	#<strDelBlank
		LDY	#>strDelBlank
		JSR	_deliaSayVal

		LDA	flgDelBank
		BNE	@name0

		LDA	#$14
		LDX	#<strDelNoBank
		LDY	#>strDelNoBank
		JMP	_deliaSayVal

@name0:
		LDA	#$14
		LDX	#<strRenFNam
		LDY	#>strRenFNam
		JMP	_deliaSayVal


;-----------------------------------------------------------
_deliaShowTempo:
;-----------------------------------------------------------
;	What the wave and pulse tables are actually stepping at.
;
;	Without this there is no way to tell a DAW that is not sending
;	timing clock from a clock follower that is not working, and
;	the two want completely different responses.
;
;	A quarter note is thirty two 128th notes and valDelPulse holds
;	one in 8.8 milliseconds, so
;
;		bpm = 60000 / (pulse * 32 / 256) = 480000 / pulse
;
;	which at the 125bpm default is 480000 / 3840, exactly 125.

		LDA	valDelPulse
		CMP	valDelShown
		BNE	@draw0
		LDA	valDelPulse + 1
		CMP	valDelShown + 1
		BNE	@draw0

		RTS

@draw0:
		LDA	valDelPulse
		STA	valDelShown
		LDA	valDelPulse + 1
		STA	valDelShown + 1

		LDA	flgDelClk
		BNE	@bpm0

		LDA	#$0F
		LDX	#<strDelTNone
		LDY	#>strDelTNone
		JMP	_deliaSayVal

@bpm0:
		LDA	#$0F
		LDX	#<strDelTBpm
		LDY	#>strDelTBpm
		JSR	_deliaSayVal

		LDA	#<480000
		STA	valDelBpmD
		LDA	#>480000
		STA	valDelBpmD + 1
		LDA	#^480000
		STA	valDelBpmD + 2
		LDA	#$00
		STA	valDelBpmD + 3

		__REN_DIV_MEM32_MEM16	valDelBpmD, valDelPulse

		LDA	$D76C
		STA	numConvVALUE
		LDA	$D76D
		STA	numConvVALUE + 1

		LDA	#$0F
		JSR	_deliaValueAt

		JMP	numConvPRTINT


;-----------------------------------------------------------
_deliaShowSess:
;-----------------------------------------------------------
;	Where the session has got to, in words.

		LDA	valFoxState
		STA	valDelSess

		CMP	#VAL_FOX_CTRL
		BEQ	@ctrl0
		CMP	#VAL_FOX_UP
		BEQ	@up0

		LDX	#<strDelSIdle
		LDY	#>strDelSIdle
		JMP	@show0

@ctrl0:
		LDX	#<strDelSCtrl
		LDY	#>strDelSCtrl
		JMP	@show0

@up0:
		LDX	#<strDelSUp
		LDY	#>strDelSUp

@show0:
		LDA	#$10
		JMP	_deliaSayVal


;-----------------------------------------------------------
_deliaShowDHCP:
;-----------------------------------------------------------
;	The state, in words.  An address that came from a server and
;	one that came from the source read identically on the line
;	above, and they fail in completely different ways.

		LDA	valMusState
		STA	valDelDHCP

		CMP	#VAL_MUS_DISC
		BEQ	@disc0
		CMP	#VAL_MUS_REQ
		BEQ	@req0
		CMP	#VAL_MUS_BOUND
		BEQ	@bnd0
		CMP	#VAL_MUS_FAIL
		BEQ	@fai0

		LDX	#<strDelDOff
		LDY	#>strDelDOff
		JMP	@show0

@disc0:
		LDX	#<strDelDDis
		LDY	#>strDelDDis
		JMP	@show0

@req0:
		LDX	#<strDelDReq
		LDY	#>strDelDReq
		JMP	@show0

@bnd0:
		LDX	#<strDelDBnd
		LDY	#>strDelDBnd
		JMP	@show0

@fai0:
		LDX	#<strDelDFai
		LDY	#>strDelDFai

@show0:
		LDA	#$05
		JMP	_deliaSayVal


;-----------------------------------------------------------
felicityIdle:
;-----------------------------------------------------------
;	Called from the file name prompt while it waits for a key.
;
;	Answering the clock sync is the point.  A session times out
;	in well under the time it takes to type a file name, and
;	coming back from choosing an instrument to find the
;	connection gone would be a poor sort of instrument.

		JSR	nigelPoll

	.if	DEF_DEV_DAC
		JSR	sandyPoll
	.endif

	.if	DEF_DELIA_USEDHCP
		JSR	mustafaPoll
	.endif

		JMP	scottPoll


;-----------------------------------------------------------
_deliaLoadBank:
;-----------------------------------------------------------
;	The same .MMA file Rene reads, through the same loader in
;	felicity.s.  Only the song is left out - Delia has none.
;
;	The session is NOT torn down.  Reading a bank holds
;	interrupts off for a second or two, so the tick stops and
;	our clock falls behind real time for that long; the peer
;	sees it run slow and then normal again, and re-converges.
;	That is a good deal better than dropping the session every
;	time an instrument is changed.  A very long load may still
;	time it out, in which case reconnect.

;	Silence first.  The patches are about to be replaced under
;	whatever is sounding, and a note whose patch changes half
;	way through is not a sound anybody asked for.
		SEI
		JSR	benitoStop
		CLI

;	Anything arriving over the wire is abandoned first.
;	resetPatches is about to run either way, and letting it cut
;	a transaction in half would leave the synth holding half of
;	each.  It also stops Scott while the prompt is up, because
;	getFileName polls the network between key presses.
		JSR	scottBusyOn

		JSR	initScreen

		LDA	#$00
		LDX	#<strDelLoad
		LDY	#>strDelLoad
		JSR	_deliaSayAt

		JSR	getFileName

;	The device map has to come first - it is its own pass over
;	the file, because loadPatches reads records until the FILE
;	ends rather than until its chunk does.
		JSR	resetPatches
		JSR	loadDeviceMap
		JSR	loadPatches

		LDA	#$01
		STA	flgDelBank

		JSR	scottBusyOff

;	Whatever the loader had to say stays up until a key is
;	pressed.  It reports errors on row two, which the redraw
;	below would otherwise wipe a few microseconds later.
		LDA	#$04
		LDX	#<strDelAnyK
		LDY	#>strDelAnyK
		JSR	_deliaSayAt

@wait0:
		LDA	$D610
		BEQ	@wait0

		LDX	#$00
		STX	$D610

		JSR	initScreen

		JMP	_deliaRedraw


;-----------------------------------------------------------
deliaNOP:
;-----------------------------------------------------------
		RTI


;-----------------------------------------------------------
deliaIRQ:
;-----------------------------------------------------------
;	One millisecond.
;
;	Short on purpose.  The network is polled on the main loop
;	precisely so that this stays short, and this counter is what
;	the session's clock sync is built from - a tick lost here
;	shows up at the far end as drift, and then as a session that
;	drops for no visible reason.

		PHP
		PHA
		PHX
		PHY
		PHZ

		CLD

;	The audio DMA's alarm shares this line with the CIA, and it
;	must be acknowledged whether or not the CIA also fired -
;	an unacknowledged one re-enters for ever.  It is short: an
;	acknowledge, a flag, and the alarm moved on.
	.if	DEF_DEV_DAC
		JSR	sandyIRQ
	.endif

;	Reading the control register both tells us the source and
;	acknowledges it
		LDA	$DC0D
		AND	#$02
		LBEQ	@out0

;	The tick proper.  After the CIA test and not before it - the
;	audio DMA shares this line, and a sandyIRQ that fires without
;	the CIA is not a tick and should not be painted as one.
	__SYN_RASTER	VAL_SYN_RASTTICK

		JSR	benitoTimeIn

;	The carry chain needs a label of its OWN.  These used to
;	branch to @pulse0, which is past the drain below - so the
;	drain ran only when the low byte wrapped, once every two
;	hundred and fifty six ticks.  Notes would still have played,
;	in clumps, a quarter of a second late.
		INC	cntDelTick
		BNE	@tick0
		INC	cntDelTick + 1
		BNE	@tick0
		INC	cntDelTick + 2
		BNE	@tick0
		INC	cntDelTick + 3

@tick0:
;	The math unit belongs to whoever is using it, and the main
;	loop may be half way through a sum right now - the session
;	timestamp and the uptime both use it, and so does benitoEvent
;	just below, for an audio DMA rate.
;
;	Writing $D770 restarts the unit, so borrowing it without
;	putting it back does not perturb the interrupted answer, it
;	REPLACES it.  Saving the inputs here and restoring them on
;	the way out makes this interrupt invisible - which is much
;	the better place for the obligation to live than on every
;	future caller remembering to mask.
		LDX	#$07
@save0:
		LDA	$D770, X
		STA	valDelMath, X
		DEX
		BPL	@save0

;	Anything the network has parsed since the last tick, up to a
;	burst.  This is the only place benitoEvent is ever called, so
;	it cannot collide with the pulse below it.
	__SYN_RASTER	VAL_SYN_RASTMIDI

		LDX	#VAL_DEL_MBURST

@midi0:
		LDA	cntDelMHead
		CMP	cntDelMTail
		BEQ	@pulse0

		PHX

		LDX	cntDelMTail
		LDA	valDelMSt, X
		STA	valBenBuf0
		LDA	valDelMD1, X
		STA	valBenBuf0 + 1
		LDA	valDelMD2, X
		STA	valBenBuf0 + 2

		INX
		TXA
		AND	#(VAL_DEL_MRING - 1)
		STA	cntDelMTail

		JSR	benitoEvent

		PLX

		DEX
		BNE	@midi0

@pulse0:
	__SYN_RASTER	VAL_SYN_RASTTICK

;	The synth's own step.  Benito walks twelve voices here, so
;	it runs at a 128th note rather than every tick.
;	One millisecond off the countdown.  The borrow out of the top is
;	what says a 128th note has elapsed, and adding the period back
;	rather than reloading it is what carries the fraction forward.
		SEC
		LDA	cntDelPulse
		SBC	#$00
		STA	cntDelPulse
		LDA	cntDelPulse + 1
		SBC	#$01
		STA	cntDelPulse + 1
		BCS	@mod0

		CLC
		LDA	cntDelPulse
		ADC	valDelPulse
		STA	cntDelPulse
		LDA	cntDelPulse + 1
		ADC	valDelPulse + 1
		STA	cntDelPulse + 1

		JSR	benitoDrainEvents

		JSR	benitoPulse

@mod0:
;	Vibrato on its own clock rather than the tempo's - see
;	VAL_DEL_MODHZ.  EVERY tick reaches here, pulse or not, which
;	is the whole point: the label exists so the countdown above
;	can skip the pulse without skipping this.
;
;	Inside the math unit's save and restore below, because
;	_benitoApplyVib multiplies.
		DEC	cntDelMod
		BNE	@rest0

		LDA	#VAL_DEL_MODMS
		STA	cntDelMod

		JSR	benitoModulate

@rest0:
;	Put the math unit back exactly as it was found, lowest byte
;	first, which is the order the macros write in.  The last
;	write sets it going again, so the result the interrupted
;	code is waiting for regenerates itself.
		LDX	#$00
@loop1:
		LDA	valDelMath, X
		STA	$D770, X
		INX
		CPX	#$08
		BNE	@loop1

;	And let it settle before handing back, or the interrupted
;	code could read a result still being computed.
@wait0:
		BIT	$D70F
		BMI	@wait0

		JSR	benitoTimeOut

@out0:
;	Black between interrupts.  The width of the black is the
;	headroom, and it is the only number on this border that
;	actually matters - everything else is where the rest went.
;
;	Here rather than at the end of the tick, so that the audio
;	DMA's own interrupt - which shares this line and jumps
;	straight here - also leaves the border saying "not in a
;	tick" rather than whatever sandy last painted.
	__SYN_RASTER	VAL_SYN_RASTIDLE

		PLZ
		PLY
		PLX
		PLA
		PLP

		RTI


;-----------------------------------------------------------
deliaMIDIClock:
;-----------------------------------------------------------
;	.A	IN	a system real time status byte
;
;	The tempo, from the timing clock, so the wave and pulse
;	tables step at a real 128th note rather than at a 128th note
;	of 125bpm.
;
;	Twenty four clocks are a quarter note.  Time a whole one and
;	the 128th note is that over thirty two - which at 125bpm is
;	480 / 32, or the fifteen milliseconds that used to be
;	hard coded.
;
;	Note ons are NOT gated on this.  A DAW that sends no clock at
;	all, or a keyboard played with the transport stopped, still
;	plays; the tables simply keep the last tempo measured, or the
;	default if there has never been one.

		CMP	#$F8
		BEQ	@clk0

;	Start, continue and stop.  The window in progress is thrown
;	away because a transport jump makes its span meaningless, but
;	the TEMPO is kept - stopping is not a tempo change, and the
;	tables should carry on at the speed they were.
		CMP	#$FA
		BEQ	@rst0
		CMP	#$FB
		BEQ	@rst0
		CMP	#$FC
		BEQ	@rst0

		RTS

@rst0:
		LDA	#$00
		STA	cntDelClk

		RTS

@clk0:
		INC	cntDelClk

		LDA	cntDelClk
		CMP	#$01
		LBEQ	@mark0

;	A short window until there is a tempo at all, the full one from
;	then on.
		LDX	#(VAL_DEL_CLKWIN + 1)

		LDA	flgDelClk
		BNE	@wind0

		LDX	#(VAL_DEL_CLKFAST + 1)

@wind0:
		CPX	cntDelClk
		LBNE	@out0

;	A whole quarter note has passed.  Interrupts off across the
;	read: the tick is four bytes and is incremented by the IRQ, so
;	reading it in pieces can catch it half carried.
		SEI

		SEC
		LDA	cntDelTick
		SBC	valDelClkT
		STA	valDelClkD
		LDA	cntDelTick + 1
		SBC	valDelClkT + 1
		STA	valDelClkD + 1
		LDA	cntDelTick + 2
		SBC	valDelClkT + 2
		STA	valDelClkD + 2
		LDA	cntDelTick + 3
		SBC	valDelClkT + 3
		STA	valDelClkD + 3

;	Start the next window from the same reading, so the windows
;	abut exactly rather than losing whatever this takes.
		LDA	cntDelTick
		STA	valDelClkT
		LDA	cntDelTick + 1
		STA	valDelClkT + 1
		LDA	cntDelTick + 2
		STA	valDelClkT + 2
		LDA	cntDelTick + 3
		STA	valDelClkT + 3

		CLI

		LDA	#$01
		STA	cntDelClk

;	A short window timed a SIXTEENTH note, so scale it to the quarter
;	the arithmetic below expects rather than teaching that a second
;	case.
		LDA	flgDelClk
		BNE	@full0

		ASL	valDelClkD
		ROL	valDelClkD + 1
		ROL	valDelClkD + 2
		ROL	valDelClkD + 3
		ASL	valDelClkD
		ROL	valDelClkD + 1
		ROL	valDelClkD + 2
		ROL	valDelClkD + 3

@full0:
;	Anything past sixteen bits is a quarter note of over a minute,
;	which means the clock stopped and started rather than ran.
		LDA	valDelClkD + 2
		ORA	valDelClkD + 3
		LBNE	@out0

;	A 128th note is the quarter over thirty two, and 8.8 scales by
;	256 - so the period is the quarter note times eight, and the
;	shift goes the other way from the one you would expect.
;
;	Anything at or over 8192ms would overflow that, and is a
;	quarter note of eight seconds anyway.
		LDA	valDelClkD + 1
		CMP	#$20
		BCS	@max0

		LDX	#$03
@mul0:
		ASL	valDelClkD
		ROL	valDelClkD + 1
		DEX
		BNE	@mul0

		LDA	valDelClkD + 1
		CMP	#VAL_DEL_PULSMIN
		BCC	@min0
		CMP	#(VAL_DEL_PULSMAX + 1)
		BCS	@max0

		JMP	@set0

@min0:
		LDA	#$00
		STA	valDelClkD
		LDA	#VAL_DEL_PULSMIN
		STA	valDelClkD + 1
		JMP	@set0

@max0:
		LDA	#$00
		STA	valDelClkD
		LDA	#VAL_DEL_PULSMAX
		STA	valDelClkD + 1

@set0:
		LDA	valDelClkD
		STA	valDelPulse
		LDA	valDelClkD + 1
		STA	valDelPulse + 1

		LDA	#$01
		STA	flgDelClk

		RTS

@mark0:
		SEI

		LDA	cntDelTick
		STA	valDelClkT
		LDA	cntDelTick + 1
		STA	valDelClkT + 1
		LDA	cntDelTick + 2
		STA	valDelClkT + 2
		LDA	cntDelTick + 3
		STA	valDelClkT + 3

		CLI

@out0:
		RTS


;-----------------------------------------------------------
deliaMIDIPut:
;-----------------------------------------------------------
;	One message onto the queue, from the network poll.
;
;	valDelPutS / D1 / D2	IN
;
;	A full queue drops the message rather than waiting.  Waiting
;	here would mean spinning on the main loop for the tick to
;	catch up, which is how a network stack stops answering.

;	Nothing plays while the device is in pieces.  A bank upload
;	clears the patches and the map before it fills them in, and
;	a note landing in that window would be played against half
;	an instrument.  One compare, and the whole class of it is
;	gone.
		LDA	flgScoRdy
		BEQ	@out0

		LDA	cntDelMHead
		CLC
		ADC	#$01
		AND	#(VAL_DEL_MRING - 1)
		CMP	cntDelMTail
		BEQ	@full0

		LDX	cntDelMHead
		LDA	valDelPutS
		STA	valDelMSt, X
		LDA	valDelPutD1
		STA	valDelMD1, X
		LDA	valDelPutD2
		STA	valDelMD2, X

		LDA	cntDelMHead
		CLC
		ADC	#$01
		AND	#(VAL_DEL_MRING - 1)
		STA	cntDelMHead

		RTS

@full0:
		__NIG_INC16	cntDelMLost

@out0:
		RTS


;-----------------------------------------------------------
_deliaStartIRQ:
;-----------------------------------------------------------
;	Start the millisecond tick.
;
;	reneSetTimer does the arithmetic against the clock Quincy
;	measured, so a core whose CIA runs at a different rate still
;	gets a millisecond that is really a millisecond.  That
;	matters more here than it did in Rene: the session's clock
;	sync is derived from this count, and a peer notices drift
;	long before an ear would.

		SEI

		LDA	#<deliaIRQ
		STA	VEC_CPU_IRQ
		LDA	#>deliaIRQ
		STA	VEC_CPU_IRQ + 1

		LDA	#<VAL_DEL_TICKUS
		STA	valRenMSPP
		LDA	#>VAL_DEL_TICKUS
		STA	valRenMSPP + 1
		LDA	#$00
		STA	valRenMSPP + 2
		STA	valRenMSPP + 3

		LDA	#$00
		STA	cntDelTick
		STA	cntDelTick + 1
		STA	cntDelTick + 2
		STA	cntDelTick + 3

		LDA	#<(VAL_DEL_PULSE * 256)
		STA	cntDelPulse
		STA	valDelPulse
		LDA	#>(VAL_DEL_PULSE * 256)
		STA	cntDelPulse + 1
		STA	valDelPulse + 1

		LDA	#VAL_DEL_MODMS
		STA	cntDelMod

		LDA	#$00
		STA	cntDelClk
		STA	flgDelClk

;	Force the tempo line to draw itself the first time.
		LDA	#$FF
		STA	valDelShown
		STA	valDelShown + 1

		LDA	#%01111111
		STA	$DC0D
		LDA	#%10000010
		STA	$DC0D

		JSR	reneSetTimer

;	AFTER reneSetTimer, which ends by seeding the increment for
;	Rene in felicity.s.  That is the right answer for a program
;	whose pulse and whose timer are the same thing.  Delia's are
;	not, so it overwrites with its own.
	.if	DEF_EFF_VIB
		LDA	#<VAL_DEL_MODINC
		LDX	#>VAL_DEL_MODINC
		JSR	benitoSetLFOStep
	.endif

		CLI

		RTS


;-----------------------------------------------------------
_deliaSafeIRQ:
;-----------------------------------------------------------
;	Somewhere harmless for an interrupt to land, and nothing
;	left that can raise one.
;
;	Rene gets away without this because it installs a real
;	handler before it ever enables interrupts.  Delia has no
;	player IRQ until the session module brings its tick, but
;	quincyAutoCal still ends with CLI - so between here and
;	there, $FFFE has to point at something.
;
;	An RTI stub on its own is not enough.  An interrupt that is
;	never acknowledged simply fires again on the way out of the
;	handler, and the machine locks solid in a loop that looks
;	nothing like a missing vector.  So the sources are masked as
;	well as vectored.

		LDA	#<deliaNOP
		STA	VEC_CPU_IRQ
		STA	VEC_CPU_NMI
		STA	VEC_CPU_RESET
		LDA	#>deliaNOP
		STA	VEC_CPU_IRQ + 1
		STA	VEC_CPU_NMI + 1
		STA	VEC_CPU_RESET + 1

;	No raster or sprite interrupts, and acknowledge anything the
;	ROM left pending on the way in
		LDA	#$00
		STA	$D01A
		LDA	#$0F
		STA	$D019

;	Both CIAs quiet.  CIA#2 is the NMI source, and an NMI cannot
;	be masked at the CPU - only at the chip.
		LDA	#%01111111
		STA	$DC0D
		STA	$DD0D

		LDA	$DC0D
		LDA	$DD0D

		RTS


;-----------------------------------------------------------
_deliaBanner:
;-----------------------------------------------------------
;	The fixed furniture.  Everything that changes is written by
;	the routines below, at a fixed column, so nothing ever has to
;	clear a longer previous value.

		LDA	#$00
		LDX	#<strDelBanner
		LDY	#>strDelBanner
		JSR	_deliaSayAt

;	The version shares the banner's row.  _deliaSayAt is column
;	zero only, so this positions itself the way _deliaValueAt
;	does - a row, then an offset into it.
		LDA	#$00
		JSR	_deliaRow

		CLC
		LDA	numConvHeapPtr
		ADC	#VAL_DEL_VERCOL
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

;	strSynVersion lives in basil.s, shared with Rene - see the
;	comment there for why it is not two constants.
		LDA	#<strSynVersion
		STA	ptrTemp0
		LDA	#>strSynVersion
		STA	ptrTemp0 + 1

		JSR	_deliaSay

		LDA	#$02
		LDX	#<strDelLink
		LDY	#>strDelLink
		JSR	_deliaSayAt

		LDA	#$03
		LDX	#<strDelMAC
		LDY	#>strDelMAC
		JSR	_deliaSayAt

		LDA	#$04
		LDX	#<strDelIP
		LDY	#>strDelIP
		JSR	_deliaSayAt

		LDA	#$05
		LDX	#<strDelDHCP
		LDY	#>strDelDHCP
		JSR	_deliaSayAt

		LDA	#$10
		LDX	#<strDelSess
		LDY	#>strDelSess
		JSR	_deliaSayAt

		LDA	#$11
		LDX	#<strDelCK
		LDY	#>strDelCK
		JSR	_deliaSayAt

		LDA	#$12
		LDX	#<strDelUp2
		LDY	#>strDelUp2
		JSR	_deliaSayAt

		LDA	#$0F
		LDX	#<strDelTempo
		LDY	#>strDelTempo
		JSR	_deliaSayAt

		LDA	#$14
		LDX	#<strDelBank
		LDY	#>strDelBank
		JSR	_deliaSayAt

		LDA	#$16
		LDX	#<strDelKeys
		LDY	#>strDelKeys
		JSR	_deliaSayAt

		LDA	#$06
		LDX	#<strDelRX
		LDY	#>strDelRX
		JSR	_deliaSayAt

		LDA	#$07
		LDX	#<strDelTX
		LDY	#>strDelTX
		JSR	_deliaSayAt

		LDA	#$08
		LDX	#<strDelARP
		LDY	#>strDelARP
		JSR	_deliaSayAt

		LDA	#$09
		LDX	#<strDelICMP
		LDY	#>strDelICMP
		JSR	_deliaSayAt

		LDA	#$0A
		LDX	#<strDelUDP
		LDY	#>strDelUDP
		JSR	_deliaSayAt

		LDA	#$0B
		LDX	#<strDelDrop
		LDY	#>strDelDrop
		JSR	_deliaSayAt

		LDA	#$0C
		LDX	#<strDelFlip
		LDY	#>strDelFlip
		JSR	_deliaSayAt

		LDA	#$0D
		LDX	#<strDelEth
		LDY	#>strDelEth
		JSR	_deliaSayAt

		LDA	#$0E
		LDX	#<strDelLast
		LDY	#>strDelLast
		JSR	_deliaSayAt

;	The right hand column.  The screen is full downwards, so the
;	device rows sit beside the session block rather than under
;	it - that block ends by column thirty one and there are
;	eighty to play with.
		JMP	scottBanner


;-----------------------------------------------------------
_deliaSayAt:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X/.Y	IN	Pascal string address, low / high
;
;	At column zero, where the labels go.

		STX	ptrTemp0
		STY	ptrTemp0 + 1

		JSR	_deliaRow

		JMP	_deliaSay


;-----------------------------------------------------------
_deliaSayVal:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X/.Y	IN	Pascal string address, low / high
;
;	At the value column, beside a label rather than over it.

		STX	ptrTemp0
		STY	ptrTemp0 + 1

		JSR	_deliaValueAt

;	falls into _deliaSay


;-----------------------------------------------------------
_deliaSay:
;-----------------------------------------------------------
		LDA	numConvHeapPtr
		STA	ptrScreen
		LDA	numConvHeapPtr + 1
		STA	ptrScreen + 1

		JMP	displayPString


;-----------------------------------------------------------
_deliaRow:
;-----------------------------------------------------------
;	.A	IN	Row
;	numConvHeapPtr	OUT	Start of that row
;
;	Rows are eighty columns, and eighty is sixty four plus
;	sixteen - which is two shifted copies rather than a multiply,
;	and cheaper than waking the math unit for it.

		STA	valDelTmp

		LDA	#$00
		STA	numConvHeapPtr + 1
		LDA	valDelTmp
		STA	numConvHeapPtr

;	row * 16
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1

		LDA	numConvHeapPtr
		STA	valDelRowT
		LDA	numConvHeapPtr + 1
		STA	valDelRowT + 1

;	twice more makes it row * 64
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1

;	and the row * 16 back on top
		CLC
		LDA	numConvHeapPtr
		ADC	valDelRowT
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	valDelRowT + 1
		STA	numConvHeapPtr + 1

		CLC
		LDA	numConvHeapPtr
		ADC	#<ADDR_SCREEN
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#>ADDR_SCREEN
		STA	numConvHeapPtr + 1

		RTS


valDelRowT:
	.word		$0000


;-----------------------------------------------------------
_deliaValueAt:
;-----------------------------------------------------------
;	.A	IN	Row
;
;	Puts numConvHeapPtr at the value column of that row.

		JSR	_deliaRow

		CLC
		LDA	numConvHeapPtr
		ADC	#$0C
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		RTS


;-----------------------------------------------------------
_deliaShowMAC:
;-----------------------------------------------------------
;	The address the controller reports, as six hex pairs.  It is
;	here because it is the one thing on this screen that proves
;	the controller answered at all.

		LDA	#$03
		JSR	_deliaValueAt

		LDX	#$00
@loop0:
		LDA	valNigMAC, X
		LSR
		LSR
		LSR
		LSR
		JSR	_deliaHexN
		LDY	#$00
		STA	(numConvHeapPtr), Y

		LDA	valNigMAC, X
		AND	#$0F
		JSR	_deliaHexN
		LDY	#$01
		STA	(numConvHeapPtr), Y

		CPX	#$05
		BEQ	@done0

		LDA	#':'
		LDY	#$02
		STA	(numConvHeapPtr), Y

		CLC
		LDA	numConvHeapPtr
		ADC	#$03
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		INX
		JMP	@loop0

@done0:
		RTS


;-----------------------------------------------------------
_deliaHexN:
;-----------------------------------------------------------
;	.A	IN	Nibble
;	.A	OUT	Screen code
;
;	The screen is in the lower/upper character set, so ASCII
;	digits and ASCII CAPITALS both go straight down - which is
;	why every string in this program is upper case.

		CMP	#$0A
		BCC	@dig0

		CLC
		ADC	#$37
		RTS

@dig0:
		ORA	#$30
		RTS


;-----------------------------------------------------------
_deliaShowIP:
;-----------------------------------------------------------
;	Dotted quad, zero padded to three digits so the columns line
;	up and the field never has to be cleared.

		LDA	#$04
		JSR	_deliaValueAt

		LDX	#$00
@loop0:
		LDA	valNigIP, X
		PHX
		JSR	_deliaByte3
		PLX

		CPX	#$03
		BEQ	@done0

		LDA	#'.'
		LDY	#$03
		STA	(numConvHeapPtr), Y

		CLC
		LDA	numConvHeapPtr
		ADC	#$04
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		INX
		JMP	@loop0

@done0:
		RTS


;-----------------------------------------------------------
_deliaByte3:
;-----------------------------------------------------------
;	.A	IN	Value
;
;	Three digits at numConvHeapPtr, leading zeros kept.

		STA	valDelTmp

		LDX	#$00
@loop0:
		LDA	valDelTmp
		CMP	#100
		BCC	@hun0

		SEC
		SBC	#100
		STA	valDelTmp
		INX
		JMP	@loop0

@hun0:
		TXA
		ORA	#$30
		LDY	#$00
		STA	(numConvHeapPtr), Y

		LDX	#$00
@loop1:
		LDA	valDelTmp
		CMP	#10
		BCC	@ten0

		SEC
		SBC	#10
		STA	valDelTmp
		INX
		JMP	@loop1

@ten0:
		TXA
		ORA	#$30
		LDY	#$01
		STA	(numConvHeapPtr), Y

		LDA	valDelTmp
		ORA	#$30
		LDY	#$02
		STA	(numConvHeapPtr), Y

		RTS


;-----------------------------------------------------------
_deliaRefresh:
;-----------------------------------------------------------
;	The raw controller registers every lap, because they are two
;	loads and they move on their own.  The counters only when one
;	of them has actually shifted - five decimal conversions a lap
;	would be most of what this loop did.

		LDA	valDelPage
		CMP	#VAL_DEL_PGCHAN
		LBEQ	_deliaChanRefresh
		CMP	#VAL_DEL_PGOFF
		BEQ	@off0

		JSR	_deliaEthRegs

;	The address only moves once, when DHCP binds, so it is
;	watched rather than redrawn.
		LDA	valMusState
		CMP	valDelDHCP
		BEQ	@sess0

		JSR	_deliaShowIP
		JSR	_deliaShowDHCP

@sess0:
		LDA	valFoxState
		CMP	valDelSess
		BEQ	@count0

		JSR	_deliaShowSess

@count0:
		JSR	_deliaShowTempo

		JSR	scottShow

		JSR	frauShow

		JSR	_deliaSessCounts

		LDX	#(5 * 2) - 1
@loop0:
		LDA	cntNigRX, X
		CMP	valDelSeen, X
		BNE	@draw0
		DEX
		BPL	@loop0

@off0:
		RTS

@draw0:
		JMP	_deliaCounters


;-----------------------------------------------------------
_deliaCounters:
;-----------------------------------------------------------
;	The five counters, and a fresh shadow of them.
;
;	They are read as one contiguous block, which is only correct
;	because Nigel declares them adjacent and in this order.  The
;	UDP counter is not among them - it lives with the stub that
;	will become the session module - so it is drawn on its own.

		LDX	#(5 * 2) - 1
@loop0:
		LDA	cntNigRX, X
		STA	valDelSeen, X
		DEX
		BPL	@loop0

		LDA	#$06
		LDX	#$00
		JSR	_deliaCount

		LDA	#$07
		LDX	#$02
		JSR	_deliaCount

		LDA	#$08
		LDX	#$04
		JSR	_deliaCount

		LDA	#$09
		LDX	#$06
		JSR	_deliaCount

		LDA	#$0B
		LDX	#$08
		JSR	_deliaCount

		JSR	_deliaSessCounts

		LDA	#$0A
		JSR	_deliaValueAt

		LDA	cntNigUDP
		STA	numConvVALUE
		LDA	cntNigUDP + 1
		STA	numConvVALUE + 1

		JSR	numConvPRTINT

;	falls into the raw readings


;-----------------------------------------------------------
_deliaEthRegs:
;-----------------------------------------------------------
;	The two controller registers and the last frame seen, raw.
;
;	These are what tell the difference between "nothing is
;	arriving" and "everything is arriving and being thrown
;	away", which are the same reading on every counter above but
;	completely different faults.
;
;	$D6E1 bit 5 says a frame is waiting.  $D6E5 should read back
;	the filter we set - broadcast on, promiscuous off.  LAST
;	FRAME is the EtherType, then the receive metadata flags:
;	bit 7 CRC error, bit 6 unicast to us, bit 5 broadcast,
;	bit 4 multicast.

		LDA	#$0C
		JSR	_deliaValueAt

		LDA	cntNigFlip
		STA	numConvVALUE
		LDA	cntNigFlip + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$0C
		JSR	_deliaValueAt

		CLC
		LDA	numConvHeapPtr
		ADC	#$07
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	cntNigTXF
		STA	numConvVALUE
		LDA	cntNigTXF + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$0D
		JSR	_deliaValueAt

		LDA	NIG_ETH_CTRL2
		JSR	_deliaHex2

		LDA	#$20
		LDY	#$02
		STA	(numConvHeapPtr), Y

		CLC
		LDA	numConvHeapPtr
		ADC	#$03
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	NIG_ETH_CTRL3
		JSR	_deliaHex2

		LDA	#$0E
		JSR	_deliaValueAt

		LDA	valNigLastT
		JSR	_deliaHex2

		CLC
		LDA	numConvHeapPtr
		ADC	#$02
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	valNigLastT + 1
		JSR	_deliaHex2

		LDA	#$20
		LDY	#$02
		STA	(numConvHeapPtr), Y

		CLC
		LDA	numConvHeapPtr
		ADC	#$03
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		LDA	valNigLastM
		JMP	_deliaHex2


;-----------------------------------------------------------
_deliaHex2:
;-----------------------------------------------------------
;	.A	IN	Value
;
;	Two hex digits at numConvHeapPtr.

		PHA

		LSR
		LSR
		LSR
		LSR
		JSR	_deliaHexN
		LDY	#$00
		STA	(numConvHeapPtr), Y

		PLA
		AND	#$0F
		JSR	_deliaHexN
		LDY	#$01
		STA	(numConvHeapPtr), Y

		RTS


;-----------------------------------------------------------
_deliaSessCounts:
;-----------------------------------------------------------
;	Clock syncs answered, invitations accepted, and MIDI packets
;	seen.  Three separate readings on purpose: a session that
;	invites but never syncs, and one that syncs but carries no
;	notes, are completely different faults and look identical on
;	a single number.

		LDA	#$11
		JSR	_deliaValueAt

		LDA	cntFoxCK
		STA	numConvVALUE
		LDA	cntFoxCK + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$11
		JSR	_deliaValueAt
		JSR	_deliaBump7

		LDA	cntFoxIN
		STA	numConvVALUE
		LDA	cntFoxIN + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

		LDA	#$11
		JSR	_deliaValueAt
		JSR	_deliaBump7
		JSR	_deliaBump7

		LDA	cntFoxMIDI
		STA	numConvVALUE
		LDA	cntFoxMIDI + 1
		STA	numConvVALUE + 1
		JSR	numConvPRTINT

;	Uptime in whole seconds, straight off the tick.
;
;	This is the one number that says whether the millisecond is
;	really a millisecond.  Everything the session is timed by
;	hangs off it, and if it drifts against a watch then so do
;	the timestamps - which the far end would notice long before
;	an ear would.
		LDA	#$12
		JSR	_deliaValueAt

;	Only the COPY needs interrupts off, and only because the
;	count is four bytes and the tick is incrementing it.  The
;	arithmetic below needs no guard - deliaIRQ puts the math
;	unit back the way it found it.
		SEI
		__REN_MOV_MEM32_MEM32	numConvVAL32, cntDelTick
		CLI

		__BEN_DIV_MEM32_IMM32	numConvVAL32, 1000

		LDA	$D76C
		STA	numConvVAL32
		LDA	$D76D
		STA	numConvVAL32 + 1
		LDA	$D76E
		STA	numConvVAL32 + 2
		LDA	$D76F
		STA	numConvVAL32 + 3

		JSR	numConvPRT32

		LDA	#$12
		JSR	_deliaValueAt
		JSR	_deliaBump7
		JSR	_deliaBump7

		LDA	cntDelMLost
		STA	numConvVALUE
		LDA	cntDelMLost + 1
		STA	numConvVALUE + 1
		JMP	numConvPRTINT


;-----------------------------------------------------------
_deliaBump7:
;-----------------------------------------------------------
;	Seven columns along, which is five digits and a gap.

		CLC
		LDA	numConvHeapPtr
		ADC	#$07
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		RTS


;-----------------------------------------------------------
_deliaCount:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X	IN	Offset into the counter block

		PHX

		JSR	_deliaValueAt

		PLX

		LDA	cntNigRX, X
		STA	numConvVALUE
		LDA	cntNigRX + 1, X
		STA	numConvVALUE + 1

		JMP	numConvPRTINT


	.include	"basil.s"

	.include	"quincy.s"

	.include	"munch.s"


	.if	.not	DEF_RENE_USEMINI
	.include	"bigglesworth.s"
	.else
	.include	"minime.s"
	.endif


;-----------------------------------------------------------
;	One flat block from $0801, so anything it grows into, it
;	corrupts - silently, at run time, looking like a hardware
;	fault rather than a build problem.  Nigel's frame buffers
;	guard themselves at the top of nigel.s; these two guard the
;	program itself.
	.assert		* < ADDR_SCREEN, error, "Program has run into screen RAM"
	.assert		* < $D000, error, "Program has run into the I/O page"
