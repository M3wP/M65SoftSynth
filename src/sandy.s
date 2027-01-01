;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Sandy
;===========================================================
;
;Sample streaming.  The audio DMA's address registers are 24
;bit and attic RAM starts at $08000000, so the hardware simply
;cannot see the sample data.  The only way to play out of
;attic is to keep copying it down into somewhere the DMA CAN
;see, which is what this module is.
;
;Each channel owns a RING of two $1000 chunks.  The channel is
;set to loop over the whole ring for ever and never stops of
;its own accord; the sample is fed through the ring underneath
;it, one half refilled while the other plays.  That is why the
;16 bit end address at $D727/$D728 stops mattering - it now
;describes the RING, which is 8K, and not the sample, which
;can be as long as attic RAM allows.
;
;The refill is done from the MAIN LOOP, in sandyPoll, and not
;from the interrupt.  Delia's millisecond tick is what the
;AppleMIDI session clock is built from and a 4K copy has no
;business happening underneath it.  The deadline is generous:
;worst case is 16 bit at 32kHz, 64K a second, so a chunk lasts
;64ms and the main loop turns over far faster than that.
;
;THE ALARM SAYS WHEN.  $D714 + channel interrupts the moment
;the player crosses a half boundary, so nothing has to watch
;the play pointer to find out - which is the entire reason the
;hardware has an alarm, and reading the pointer round and round
;the main loop instead would defeat it.
;
;The interrupt acknowledges, notes which half the player has
;moved into, re-arms for the next boundary and sets a flag.
;sandyPoll does the copy and touches no hardware at all.
;
;===========================================================


;SIZ_SND_CHUNK is in austin now, with the staging base it is
;an alignment within.  benito needs it to place samples on a
;chunk boundary and benito is included first.
VAL_SND_HALVES		=	2
VAL_SND_RING		=	SIZ_SND_CHUNK * VAL_SND_HALVES

;The four audio DMA channels, which are MIDI channels 12-15.
VAL_SND_NUMCHAN		=	4

;Where the rings live.  The BOTTOM half of bank 1.
;
;They started at $00050000, inside the patch bank, and the
;bank gave up its top 64K to them.  That was a bad trade made
;in the wrong order: sample payloads have not moved to attic
;RAM yet, so the bank still holds all of them, and taking 64K
;away turned 256K into 192K.  A 219K drum kit that had loaded
;for weeks started answering "bank full" - capacity got
;strictly worse in the gap between paying the cost and
;collecting the benefit.
;
;Bank 1 costs the bank nothing.  The C65 colour RAM mirror sits
;at $1F800, the TOP 2K of the bank, and everything below it is
;clear - so the rings sit at the bottom with room to spare.
;
;They need $2000 at the current chunk, not the $8000 they were
;sized at when a chunk was $1000.  See SIZ_SND_CHUNK in austin:
;a big DMA out of attic buys nothing, so the chunk shrank and
;took three quarters of this with it.
;
;All four rings are inside one 64K bank ON PURPOSE.  A
;channel's start and end must share one because the end
;register is 16 bit, and four rings of $2000 come to $8000.
VAL_SND_CHNKBAS		=	$00010000

;What silence is, for padding the tail of a sample that does
;not fill its last chunk.  Signed data is silent at zero and
;unsigned data at the middle of its range.
VAL_SND_SILSGN		=	$00
VAL_SND_SILUSG		=	$80

;Not draining.  Any other value is the ring half the player
;has to reach before the channel is stopped.
VAL_SND_NODRAIN		=	$FF

;Arm the audio DMA's alarm interrupt.  OFF, and deliberately.
;
;Arming raises a status bit in $D713 that something then has
;to acknowledge.  If the audio DMA asserts the CPU interrupt
;line - and nothing here has established whether it does -
;then an unacknowledged one does not merely go unnoticed, it
;re-enters for ever and the machine stops.
;
;sandyPoll reads the play pointer and does not need any of it,
;so there is nothing to win by finding out the hard way.  Turn
;this on in the same change that hooks sandyIRQ into a handler
;and tests the two together.
DEF_SND_USEALARM	=	1


;A 32 bit pointer of our own.  $88 to $8F sits between
;benito's A32/B32 pair and its patch bank pointers, and is
;unclaimed - see the equates in austin.s and benito.s.
ptrSndSrc			=	VAL_SYN_ZPBASE + $08
ptrSndDst			=	VAL_SYN_ZPBASE + $0C


;-----------------------------------------------------------
;State
;-----------------------------------------------------------

;Where each channel's ring starts.  A table rather than a
;shift, because the base is wanted as a full 32 bit address
;far more often than as a channel number.
valSndRingAdr0:
	.repeat	VAL_SND_NUMCHAN, I
	.dword	VAL_SND_CHNKBAS + (I * VAL_SND_RING)
	.endrepeat

;Each channel's bit in $D713.  The low nibble is the interrupt
;enables and the high nibble the status, channel zero at the
;top of each - so channel zero is bit 3 to enable and bit 7 to
;read back.
valSndIrqBit0:
	.byte	$08, $04, $02, $01

;The channel is streaming.  Note that the hardware channel can
;be enabled while this is clear - that is the moment between
;the last of the data and the poll noticing.
flgSndActv0:
	.res	VAL_SND_NUMCHAN, $00

;Which half of the ring the player was in when we last looked.
;A refill is due when this changes.
valSndHalf0:
	.res	VAL_SND_NUMCHAN, $00

;Set by the alarm interrupt to say "look at me".
;
;NOT advisory, whatever this used to say.  _sandyChan gates on
;it and returns immediately when it is clear, and reads no
;hardware at all - so if the alarm does not fire, the refill
;does not happen.  The poll used to read the play pointer and
;believe that instead, which is what made the flag advisory,
;and it does not any more.
flgSndNeed0:
	.res	VAL_SND_NUMCHAN, $00

;Half 1 has not been filled yet.
;
;sandyStart used to prime BOTH halves before enabling, and it
;runs inside the interrupt - benitoEvent is called from
;deliaIRQ - so every sample note on did two chunks of DMA with
;the tick held off.
;
;Now it primes half 0 and leaves this set, and the first pass
;of sandyPoll fills half 1 out on the main loop where it
;belongs.  There is no race worth the name: a chunk lasts 46ms
;at 22kHz and 23ms at 44.1kHz, and the poll runs thousands of
;times in that window before the player could reach half 1.
flgSndPrime0:
	.res	VAL_SND_NUMCHAN, $00

;A start that has been ASKED FOR but not yet done.
;
;Priming half 0 is a chunk of attic DMA - 435 CIA counts,
;measured, see quincyDMABench - and it used to happen inside
;sandyStart, which benito calls from the tick.  It was four
;times that when a chunk was $1000, and a hi-hat pattern pays
;it several times a bar, which is what was making Rene's player
;run late on a dense arrangement.
;
;So sandyStart now raises this and returns, and sandyPoll does
;the work on the main loop.  The note begins one poll later,
;which is nothing beside a tick that misses its deadline.
;
;UNLESS THE MAIN LOOP IS SLOW.  BASIC, through billy, polls tens
;of milliseconds apart: a hit a poll late drifts with what the
;program is doing, and a half that is not refilled before the
;player comes round again plays twice.  BEN_CFG_TICKPOLL has the
;tick call sandyTick instead, and pay the DMA there.
;Which channel the next poll will serve.
;
;ONE CHANNEL A PASS, because the poll holds interrupts off and four
;channels' worth of refill in one window is long enough to make the
;tick late - measured at 3.3ms against a tick of 4.7ms, which is
;what put rene's border red without the handler ever slowing down.
valSndPolC:
	.byte		$00

flgSndPend0:
	.res	VAL_SND_NUMCHAN, $00

;The parameter block as it stood when the start was asked for.
;
;It belongs to the CALLER and the next note on overwrites it -
;the same reason _sandyTakeParams copies what it copies, only
;now the window between asking and doing is a whole main loop
;pass rather than no time at all.
SIZ_SND_PARAMS		=	17
valSndPSav0:
	.res	SIZ_SND_PARAMS * VAL_SND_NUMCHAN, $00

;A note is gated on this channel.
;
;Not the same as "sound is coming out".  A resident sample runs
;to its end in hardware and tells nobody, and $D720 does not
;read back, so there is no way to ask.  This is the GATE - set
;at note on, cleared at note off - which is what a channel
;display is actually reporting.
;
;Since the start was deferred it is _sandyBegin that sets it and
;not sandyStart, which makes it the answer to "has this voice
;actually STARTED" as well.  benito's envelope reads it for
;exactly that, and clears it itself at note on so a retrigger
;cannot see the gate of the note it is replacing.
	.export	flgSndGate0
flgSndGate0:
	.res	VAL_SND_NUMCHAN, $00

;The ring half the player must reach before the channel stops,
;or VAL_SND_NODRAIN.  Set when silence has been written, so a
;one shot sample stops one chunk after its data ran out rather
;than cutting its own tail off.
valSndDrain0:
	.res	VAL_SND_NUMCHAN, VAL_SND_NODRAIN

;Where the next byte comes from, and how many are left before
;the end of the sample or the end of the loop.
valSndSrc0:
	.res	VAL_SND_NUMCHAN * 4, $00
valSndRem0:
	.res	VAL_SND_NUMCHAN * 4, $00

;One past the last byte of the sample, which is not the same as
;one past the last byte the FIRST run reads - a looping patch stops
;that run at the end of its loop.
;
;Kept so sandySuppress can put the difference back: suppression has
;to reach the tail after the loop, and the tail is exactly the part
;the run was capped to avoid.
valSndEnd0:
	.res	VAL_SND_NUMCHAN * 4, $00

;Where a looping sample goes back to, and for how long.
	.export	flgSndLoop0
flgSndLoop0:
	.res	VAL_SND_NUMCHAN, $00
valSndLpSrc0:
	.res	VAL_SND_NUMCHAN * 4, $00
valSndLpLen0:
	.res	VAL_SND_NUMCHAN * 4, $00

;What silence is for this channel's data, which depends on
;whether the patch is signed.
valSndSil0:
	.res	VAL_SND_NUMCHAN, VAL_SND_SILSGN

;The ring holds one whole sample, and this is where it came
;from.  Together they are what lets a repeated note skip the
;copy: same source, still whole, nothing to do but rewind.
;
;Streaming clears the flag, because streaming is exactly the
;case where the ring stops holding one whole anything.
flgSndWhole0:
	.res	VAL_SND_NUMCHAN, $00
valSndHave0:
	.res	VAL_SND_NUMCHAN * 4, $00

;Refills done, and refills that arrived too late.  The second
;is the number that matters and the reason it is counted here
;rather than inferred from how it sounds.
cntSndFill0:
	.res	VAL_SND_NUMCHAN * 2, $00
cntSndUndr0:
	.res	VAL_SND_NUMCHAN * 2, $00


;-----------------------------------------------------------
;Parameters for sandyStart
;-----------------------------------------------------------
;
;Filled by the caller before the JSR.  A block rather than a
;pile of registers because there are five of them, and keeping
;it here means sandy never has to know the shape of a patch
;record - which is benito's business and changes more often
;than this does.

;Where the sample data starts, as a full 32 bit address.
valSndPSrc:
	.dword	$00000000

;How many bytes of it there are.  32 bit, which is the whole
;point of the exercise - ssiz in the patch record is a word
;and that is the cap being lifted.
valSndPLen:
	.dword	$00000000

;Loop start as an OFFSET from valSndPSrc, and loop length.
;Both ignored unless the control byte says the patch loops.
valSndPLStrt:
	.dword	$00000000
valSndPLLen:
	.dword	$00000000

;The $D720 control byte the caller worked out - bit depth and
;signedness.  The enable and loop bits are put in here; the
;ring always loops whatever the patch says.
valSndPCtl:
	.byte	$00

;The block is snapshot per channel BY SIZE, so a field added to
;it has to be counted.  This is what says so out loud.
	.assert	(valSndPCtl + 1 - valSndPSrc) = SIZ_SND_PARAMS, error, "SIZ_SND_PARAMS no longer matches the parameter block"


;-----------------------------------------------------------
;Scratch
;-----------------------------------------------------------

;How many bytes this pass of the fill still wants, and how
;many of them the current run of source data can supply.
valSndWant:
	.word	$0000
valSndTake:
	.word	$0000

valSndTmp0:
	.dword	$00000000
valSndTmp1:
	.dword	$00000000

;Replication state, live only inside one _sandyFill.
;
;A short loop used to be copied into the ring one loop length at
;a time - a sixteen byte loop filling the chunk meant one DMA job
;per iteration, where the transfers are nothing and the setup is
;everything.
;
;Instead the loop is written once and then the ring is copied onto
;ITSELF, doubling: 16, 32, 64 and so on to a chunk.  Seven jobs
;instead of sixty four, and it gets better as the loop gets
;shorter rather than worse.
;
;What it needs is a BASE sitting on a loop boundary, and that is
;not the same as the half beginning on one - which is what this
;used to say, and what made it miss a loop that does not divide
;the chunk and a sample with a lead-in.  The base is recorded at
;the first rewind instead, where a boundary has just been crossed
;by construction.  See @rewind0.
;
;flgSndPure is 0 before that rewind, 1 once the base is recorded,
;and 2 once doubling has actually happened and the phase needs
;fixing up at the end.
flgSndPure:
	.byte	$00
valSndRepB32:
	.dword	$00000000


;-----------------------------------------------------------
;The DMA list
;-----------------------------------------------------------
;
;F018B, because the megabyte options are wanted - the source
;is in attic RAM at MB $80 and the destination is in low
;memory at MB $00, and a 20 bit list address cannot say that
;on its own.

lstSndDMA:
	.byte	$0B				;Request format is F018B
adrSndSMB:
	.byte	$80, $00		;Source megabyte
adrSndDMB:
	.byte	$81, $00		;Destination megabyte
	.byte	$00				;End of options
cmdSndDMA:
	.byte	$00				;Copy, last request in the chain
sizSndDMA:
	.word	$0000
adrSndSrc:
	.word	$0000
bnkSndSrc:
	.byte	$00
adrSndDst:
	.word	$0000
bnkSndDst:
	.byte	$00
	.byte	$00				;Command MSB
	.word	$0000			;Modulo, unused


;-----------------------------------------------------------
sandyInit:
;-----------------------------------------------------------
;	Nothing is streaming and every ring is silent.
;
;	The rings are cleared rather than left as they were
;	because a channel is enabled before its first refill has
;	necessarily happened, and whatever the loader left in low
;	memory is not something anybody wants to hear.

		LDX	#$00

@loop0:
		LDA	#$00
		STA	flgSndActv0, X
		STA	valSndHalf0, X
		STA	flgSndNeed0, X
		STA	flgSndLoop0, X
		STA	flgSndWhole0, X
		STA	flgSndPrime0, X
		STA	flgSndPend0, X
		STA	flgSndGate0, X

		LDA	#VAL_SND_NODRAIN
		STA	valSndDrain0, X

		LDA	#VAL_SND_SILSGN
		STA	valSndSil0, X

		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@loop0

;	Counters are a separate loop because they are words.
		LDX	#((VAL_SND_NUMCHAN * 2) - 1)
		LDA	#$00

@loop1:
		STA	cntSndFill0, X
		STA	cntSndUndr0, X

		DEX
		BPL	@loop1

;	Silence every ring, and stop every channel while we are
;	here - benito's _benitoInitDACs has already put $08 in
;	the control registers, and this does not disturb that.
		LDX	#$00

@loop2:
		PHX

		LDA	#VAL_SND_SILSGN
		JSR	_sandySilence

		PLX
		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@loop2

		RTS


;-----------------------------------------------------------
sandyStart:
;-----------------------------------------------------------
;	Begin streaming on channel .X, from the parameter block
;	above.
;
;	The channel is set up while it is DISABLED and enabled
;	last, so there is no window in which the hardware is
;	playing a half described ring.  That also means the play
;	pointer can be written without the read back wait a
;	running channel needs.

		PHX
		PHY
		PHZ

		JSR	sandyStop

;	A sample with no bytes in it cannot be played, and must
;	not reach the DMA: F018 reads a count of zero as SIXTY
;	FOUR KILOBYTES, so an empty patch would not fail quietly -
;	it would spray 64K of attic RAM over low memory.
		LDA	valSndPLen
		ORA	valSndPLen + 1
		ORA	valSndPLen + 2
		ORA	valSndPLen + 3
		BNE	@take0

		PLZ
		PLY
		PLX

		RTS

@take0:
;	Take a copy of everything, because the parameter block
;	belongs to the caller and will be overwritten by the next
;	note on - which may well arrive before this channel has
;	streamed a single chunk.
		JSR	_sandyTakeParams

;	The player will start at the top of the ring, in half
;	zero.  This has to be said BEFORE the priming fills below
;	and not after: a sample too short to fill the ring makes
;	_sandyFill set the drain, and _sandyFill reads the drain
;	half from here.  Left until later it would be read as
;	whatever the last note on this channel finished in.
		LDA	#$00
		STA	valSndHalf0, X
		STA	flgSndNeed0, X

;	And stop here.  Everything below this is DMA, and DMA does
;	not belong in the tick - see flgSndPend0.  Snapshot the
;	parameters, raise the flag, and let sandyPoll do it.
		JSR	_sandySavParams

		LDA	#$01
		STA	flgSndPend0, X

		PLZ
		PLY
		PLX

		RTS


;-----------------------------------------------------------
_sandyBegin:
;-----------------------------------------------------------
;	The part of a start that costs DMA, for channel .X, run from
;	sandyPoll rather than from the tick.
;
;	The channel is set up while it is DISABLED and enabled last,
;	so there is no window in which the hardware is playing a half
;	described ring.  That also means the play pointer can be
;	written without the read back wait a running channel needs.

		PHX
		PHY
		PHZ

;	Put the caller's parameters back the way they were when the
;	note on happened.  Everything below reads them directly.
		JSR	_sandyLodParams

	.if	DEF_SYN_RASTDBG
;	Light green for as long as this takes.  The transfers moved out
;	of the tick rather than stopped existing, and something has to
;	say how big they still are.
;
;	Behind the flag because sandy is SHARED: unguarded, Delia paints
;	this too, and Delia never asked.
		LDA	$D020
		PHA
		LDA	#$0D
		STA	$D020
	.endif

;	Does the whole thing fit in the ring?  Then it is not a
;	streaming job at all - load it once, point the hardware
;	at it, and let the DMA loop or stop on its own exactly as
;	it did before any of this existed.
		JSR	_sandyIsWhole
		BCC	@stream0

		JSR	_sandyResident

	.if	DEF_SYN_RASTDBG
		PLA
		STA	$D020
	.endif

		PLZ
		PLY
		PLX

		RTS

@stream0:
;	Fill half 0 only.  A chunk is 435 CIA counts of DMA out of
;	attic - measured, see quincyDMABench - and doing both here
;	held the tick off for twice that on every sample note on.
;
;	Half 1 is left to the first pass of sandyPoll, out on the
;	main loop.  The player needs a whole chunk - 46ms at 22kHz,
;	23ms at 44.1kHz - to reach it, and the poll runs thousands
;	of times in that window.
		LDA	#$00
		JSR	_sandyFill

		LDA	valSndDrain0, X
		CMP	#VAL_SND_NODRAIN
		BNE	@ready

;	Short enough to have already ended inside half 0 sets the
;	drain above, and then half 1 is silence on purpose and
;	must NOT be primed.
		LDA	#$01
		STA	flgSndPrime0, X
		STA	flgSndNeed0, X

@ready:
;	Point the hardware at the ring.  .Y is the register
;	offset, the channel times sixteen, from here on.
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		JSR	_sandyRingBase

;	Start of the ring
		LDA	ptrSndDst
		STA	$D721, Y
		LDA	ptrSndDst + 1
		STA	$D722, Y
		LDA	ptrSndDst + 2
		STA	$D723, Y

;	Play from the top of it
		LDA	ptrSndDst
		STA	$D72A, Y
		LDA	ptrSndDst + 1
		STA	$D72B, Y
		LDA	ptrSndDst + 2
		STA	$D72C, Y

;	End of the ring.  Sixteen bits, which is why all four
;	rings live in one bank.
		CLC
		LDA	ptrSndDst
		ADC	#<VAL_SND_RING
		STA	$D727, Y
		LDA	ptrSndDst + 1
		ADC	#>VAL_SND_RING
		STA	$D728, Y

		LDA	#$01
		STA	flgSndActv0, X

		JSR	_sandyArm

;	Enabled last, and always looping - the RING loops even
;	when the sample does not.  The sample's own loop flag is
;	handled in the refill, by where the source goes back to.
		LDA	valSndPCtl
		AND	#(VAL_BEN_ADCTL_BITS | VAL_BEN_ADCTL_USGN)
		ORA	#(VAL_BEN_ADCTL_EN | VAL_BEN_ADCTL_LOOP)
		STA	$D720, Y

		LDA	#$01
		STA	flgSndGate0, X

	.if	DEF_SYN_RASTDBG
		PLA
		STA	$D020
	.endif

		PLZ
		PLY
		PLX

		RTS


;-----------------------------------------------------------
_sandySavParams:
;-----------------------------------------------------------
;	Keep channel .X's copy of the parameter block.

		JSR	_sandyPSavIdx

		PHX
		LDX	#$00

@loop0:
		LDA	valSndPSrc, X
		STA	valSndPSav0, Y

		INY
		INX
		CPX	#SIZ_SND_PARAMS
		BNE	@loop0

		PLX

		RTS


;-----------------------------------------------------------
_sandyLodParams:
;-----------------------------------------------------------
;	Put channel .X's copy back into the parameter block.

		JSR	_sandyPSavIdx

		PHX
		LDX	#$00

@loop0:
		LDA	valSndPSav0, Y
		STA	valSndPSrc, X

		INY
		INX
		CPX	#SIZ_SND_PARAMS
		BNE	@loop0

		PLX

		RTS


;-----------------------------------------------------------
_sandyPSavIdx:
;-----------------------------------------------------------
;	.Y = channel .X times SIZ_SND_PARAMS.  Seventeen is sixteen
;	and one, so this is four shifts and an add rather than the
;	math unit.

		TXA
		ASL
		ASL
		ASL
		ASL
		STA	valSndTmp0

		TXA
		CLC
		ADC	valSndTmp0
		TAY

		RTS


;-----------------------------------------------------------
sandyStop:
;-----------------------------------------------------------
;	Channel .X stops now.
;
;	The ring is deliberately left ALONE.  It would be tidier
;	to silence it, and it would also defeat the whole resident
;	path: a drum that is still sitting in the ring is exactly
;	what lets the next hit skip the copy, and note off happens
;	between every pair of hits.
;
;	Nothing can be heard out of a disabled channel, and
;	sandyStart overwrites or re-points the ring before it
;	enables anything, so there is no window where the leftovers
;	are audible.

		PHX
		PHY

;	Cancel a start that was asked for and has not happened yet.
;	Without this a note on and note off inside one poll would
;	leave the flag raised on a channel that has been silenced,
;	and the poll would start the note anyway.  The old code could
;	not have this problem: the start was finished before
;	sandyStart returned.
		LDA	#$00
		STA	flgSndPend0, X

		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

;	Disable, keeping the bit depth so the register is never
;	left describing something impossible.
		LDA	$D720, Y
		AND	#VAL_BEN_ADCTL_BITS
		STA	$D720, Y

		LDA	#$00
		STA	flgSndActv0, X
		STA	flgSndNeed0, X
		STA	flgSndPrime0, X
		STA	flgSndGate0, X

		LDA	#VAL_SND_NODRAIN
		STA	valSndDrain0, X

		JSR	_sandyDisarm

		PLY
		PLX

		RTS


;-----------------------------------------------------------
sandyIRQ:
;-----------------------------------------------------------
;	The audio DMA's alarm, from the interrupt.
;
;	Short on purpose.  It acknowledges the hardware, notes
;	that the player has crossed into the other half, re-arms
;	for the next crossing and sets a flag.  The COPY happens
;	later, out on the main loop - a 4K DMA has no business
;	under the millisecond tick.
;
;	Carry is returned SET if the interrupt was ours, so the
;	caller can tell an audio DMA alarm from the CIA.

		LDA	$D713
		AND	#$F0
		BNE	@ours

		CLC
		RTS

@ours:
		PHA

;	Acknowledge every channel that fired, in one write.
		LDA	#$F0
		TRB	$D713

;	Status is the top nibble, channel zero at bit 7.
		PLA
		LDX	#$00

@loop0:
		ASL
		BCC	@next0

		PHA

;	Still waiting to be served from LAST time?  Then a whole
;	half went by unrefilled and the player has been reading
;	bytes nobody wrote.  That is an underrun, and this is the
;	only place it can be known - no measuring, no threshold,
;	just the fact that the work did not get done in time.
		LDA	flgSndNeed0, X
		BEQ	@mark0

		PHX

		TXA
		ASL
		TAX

		INC	cntSndUndr0, X
		BNE	@undr0
		INC	cntSndUndr0 + 1, X

@undr0:
		PLX

@mark0:
		LDA	#$01
		STA	flgSndNeed0, X

;	The player is now in the other half.
		LDA	valSndHalf0, X
		EOR	#$01
		STA	valSndHalf0, X

;	And the next boundary is the other one again.
		JSR	_sandyArm

		PLA

@next0:
		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@loop0

		SEC
		RTS


;-----------------------------------------------------------
sandyPoll:
;-----------------------------------------------------------
;	Refill whatever needs refilling.  Called from the main
;	loop beside nigelPoll and scottPoll.
;
;	ONE channel a pass, taken in turn - see valSndPolC.  It used
;	to do all four in one go, and that is a long time to hold
;	interrupts off: measured at 3.3ms against a 4.7ms tick, which
;	made the tick arrive too late for the handler to finish
;	before the next one was due.  The handler was never slow; it
;	never got to run.
;
;	The channel served is looked at only if its alarm has fired.
;	This used to say the opposite - that the play pointer was
;	read because it cannot lie and the alarm might - and that
;	stopped being true when the pointer read came out: _sandyChan
;	gates on flgSndNeed0 and touches no hardware, so the alarm is
;	load bearing and its rate is a real cost, not an optimisation.
;
;	INTERRUPTS OFF across the whole of it, and not for the
;	usual reason.
;
;	benitoEvent runs in deliaIRQ - delia.s says as much, "the
;	only place benitoEvent is ever called" - and Rene's
;	handleEvent runs in plyrIRQ.  So a note on calls sandyStart
;	from INSIDE the interrupt while this is running outside it,
;	and the two share a DMA list, two zero page pointers and
;	the want/take scratch.  A note arriving mid refill rewrote
;	the request under this one, which then fired with somebody
;	else's source or length.
;
;	A refill is ONE DMA in the normal case, and its cost is the
;	chunk size and nothing else: 435 CIA counts at $400, against
;	a tick of 4726 - measured by quincyDMABench, not estimated.
;
;	That DMA stops the CPU while it runs, so it holds the tick
;	off whatever the I flag says.  The SEI above is for the
;	shared state, not for the transfer, and shrinking the chunk
;	is the only thing that shortens the window.
;
;	This used to warn that a sample whose loop is far shorter
;	than a chunk was the bad case, and wanted a staging buffer.
;	It does not any more: _sandyDouble fills a half by copying
;	what is already in it, so a sixteen byte loop in a 4K chunk
;	costs about nine DMAs rather than two hundred and fifty six.
;
;	That used to exclude a loop length which does not divide the
;	chunk, and a sample with a lead-in before its loop point.
;	It does not any more: the replication base is taken at the
;	first rewind rather than at the top of the half, so every
;	looping sample replicates whatever its phase.
;
;	PHP/PLP rather than SEI/CLI: a caller who already had them
;	off gets them back off.

		PHP
		SEI

		PHX
		PHY
		PHZ

		JSR	benitoPollIn

;	Whose turn it is.  .X serves this pass; the counter moves on
;	for the next one.
		LDX	valSndPolC

		INC	valSndPolC
		LDA	valSndPolC
		CMP	#VAL_SND_NUMCHAN
		BNE	@turn0

		LDA	#$00
		STA	valSndPolC

@turn0:
;	A start that the tick asked for and did not do.  This is the
;	DMA that used to sit inside the interrupt.
		LDA	flgSndPend0, X
		BEQ	@active0

		LDA	#$00
		STA	flgSndPend0, X

		JSR	_sandyBegin

		BRA	@next0

@active0:
		LDA	flgSndActv0, X
		BEQ	@next0

		JSR	_sandyChan

@next0:
		JSR	benitoPollOut

		PLZ
		PLY
		PLX

		PLP

		RTS


;-----------------------------------------------------------
sandyTick:
;-----------------------------------------------------------
;	sandyPoll's work, from the tick, on every channel: each
;	pending start, then each refill owed.  For an embedder
;	whose main loop is too slow for either - see flgSndPend0.
;	BILLY: BASIC polls a row of its work apart, and a channel
;	needs a refill every 46ms at 22kHz.
;
;	Costs the DMA inside the interrupt: a chunk, or a whole
;	sample that fits the ring, for each channel that hit, and a
;	chunk for each half the player finished.

		PHX

		LDX	#$00
@loop0:
		LDA	flgSndPend0, X
		BEQ	@chan0

		LDA	#$00
		STA	flgSndPend0, X

;	Not refilled in the same pass as its start, as in the poll.
		JSR	_sandyBegin
		BRA	@next0

@chan0:
		LDA	flgSndActv0, X
		BEQ	@next0

		JSR	_sandyChan

@next0:
		INX
		CPX	#VAL_SND_NUMCHAN
		BNE	@loop0

		PLX

		RTS


;-----------------------------------------------------------
_sandyChan:
;-----------------------------------------------------------
;	One channel of the poll.  .X is the channel.
;
;	Nothing here reads the hardware.  The alarm has already
;	said that a boundary went by and which half the player is
;	in; all that is left is the copy.

		LDA	flgSndNeed0, X
		LBEQ	@out0

		LDA	#$00
		STA	flgSndNeed0, X

;	Half 1 still owed its first fill?  Do that before anything
;	else - this is the work sandyStart deliberately did not do
;	inside the interrupt.
		LDA	flgSndPrime0, X
		BEQ	@drain0

		LDA	#$00
		STA	flgSndPrime0, X

		LDA	#$01
		JSR	_sandyFill

		RTS

@drain0:
;	Draining, and the player has reached the half that was
;	only ever silence?  Then the sample is genuinely over.
		LDA	valSndDrain0, X
		CMP	valSndHalf0, X
		BNE	@fill0

		JSR	sandyStop

		RTS

@fill0:
;	The half the player has just LEFT is the one to refill.
;	The interrupt has already moved valSndHalf0 on and re-armed
;	the alarm, so there is nothing to work out here and nothing
;	to read.
		LDA	valSndHalf0, X
		EOR	#$01

		JSR	_sandyFill

;	Count it.  .X is doubled for the word counters and put
;	back afterwards, because the caller's loop owns it.
		TXA
		ASL
		TAX

		INC	cntSndFill0, X
		BNE	@done0
		INC	cntSndFill0 + 1, X

@done0:
		TXA
		LSR
		TAX

@out0:
		RTS


;-----------------------------------------------------------
_sandyFill:
;-----------------------------------------------------------
;	Fill half .A of channel .X's ring from the sample.
;
;	The loop below is what makes a loop shorter than a chunk
;	work: it takes as much as the current run of source data
;	can give, goes back to the loop point, and takes more,
;	as many times as it needs to.  A sixteen byte loop in a
;	4K chunk goes round two hundred and fifty six times and
;	comes out right.

		PHX
		PHY
		PHZ

;	The half to fill is in .A and MUST be saved before anything
;	else touches the accumulator.  It was not, and the clear
;	below stood between them: half 1 was never written once,
;	so it played whatever sandyInit left there - silence - and
;	every refill rewrote half 0.  Sample, silence, sample,
;	silence, which does not sound like a half filled ring, it
;	sounds like the sample not playing.
		PHA

;	Whatever the ring held as one piece, it does not any more.
		LDA	#$00
		STA	flgSndWhole0, X

;	Destination is the ring base plus the half.

		JSR	_sandyRingBase

		PLA
		BEQ	@want0

		CLC
		LDA	ptrSndDst
		ADC	#<SIZ_SND_CHUNK
		STA	ptrSndDst
		LDA	ptrSndDst + 1
		ADC	#>SIZ_SND_CHUNK
		STA	ptrSndDst + 1
		LDA	ptrSndDst + 2
		ADC	#$00
		STA	ptrSndDst + 2

@want0:
		LDA	#<SIZ_SND_CHUNK
		STA	valSndWant
		LDA	#>SIZ_SND_CHUNK
		STA	valSndWant + 1

;	Not replicating yet.  Whether we can is not decided here any
;	more - see @rewind0, which is where the answer becomes true.
		LDA	#$00
		STA	flgSndPure


@loop0:
;	Nothing left to want - the half is full and we are done.
		LDA	valSndWant
		ORA	valSndWant + 1
		LBEQ	@out0

;	How much can the source give before it runs out?  Only
;	the low sixteen bits of what remains can matter, since
;	the most we can want is $1000.
		JSR	_sandySrcTake

		LDA	valSndTake
		ORA	valSndTake + 1
		BEQ	@empty0

;	Copy it, then walk everything on by what was copied.
		JSR	_sandyCopy
		JSR	_sandyAdvance

		BRA	@loop0

@empty0:
;	The source is exhausted.  A looping sample goes back to
;	its loop point and keeps giving; a one shot one does not.
;	A loop of no length would rewind to an empty run, find it
;	empty, and rewind again for ever.  benito only sets the
;	loop bit when llen is non zero so this should not arise -
;	but "should not" and "cannot" are different things, and the
;	difference here is a locked machine.
		LDA	flgSndLoop0, X
		BEQ	@silence0

		TXA
		ASL
		ASL
		TAY

		LDA	valSndLpLen0, Y
		ORA	valSndLpLen0 + 1, Y
		ORA	valSndLpLen0 + 2, Y
		ORA	valSndLpLen0 + 3, Y
		BEQ	@silence0

;	Everything written since the replication base is whole
;	iterations of the loop, so the rest of the half can be
;	copied from what is there rather than fetched from the
;	source again - and each pass doubles what there is to copy.
;
;	Since the BASE, not since the top of the half.  Whatever was
;	written before the first rewind is the tail of a run and is
;	not part of the pattern.
		LDA	flgSndPure
		BEQ	@rewind0

		JSR	_sandyDouble

		BRA	@loop0

@rewind0:
		JSR	_sandyRewind

;	The write cursor is now on a loop boundary.  Not because the
;	half began on one - it usually did not - but because we have
;	just exhausted a run and gone back to lpsrc, so everything
;	written from HERE is whole iterations of one pattern.  That
;	is the only property _sandyDouble ever needed, and this is
;	the moment it becomes true.
;
;	This used to be decided up front, by testing whether the
;	half started with src at lpsrc and a whole loop left.  That
;	asked about the HALF when the question is about the BASE, and
;	it failed two cases it did not have to: a loop length that
;	does not divide the chunk never passes again after the first
;	half, because the source lands at chunk MOD length and stays
;	off the boundary for the life of the note; and a sample with
;	a lead-in never passes at all, because rem is seeded with
;	lstrt + llen rather than llen.
;
;	Only ever reached once per fill: @empty0 takes the doubling
;	path as soon as flgSndPure is non zero.
		LDA	#$01
		STA	flgSndPure

		LDA	ptrSndDst
		STA	valSndRepB32
		LDA	ptrSndDst + 1
		STA	valSndRepB32 + 1
		LDA	ptrSndDst + 2
		STA	valSndRepB32 + 2
		LDA	ptrSndDst + 3
		STA	valSndRepB32 + 3

		BRA	@loop0

@silence0:
;	Pad the rest of the half with silence and arrange for the
;	channel to stop once the player has been through it.
;
;	The drain is set to the half the player is in NOW, so it
;	stops when the player comes back round to it - by which
;	time it has been through the tail and the silence after it.
;	Stopping on entry to the half being padded would cut the
;	end off the sample, because there is still real audio in
;	front of the silence.
;
;	ONLY IF IT IS NOT ALREADY SET.  Every refill after the data
;	runs out pads more silence and used to re-arm the drain to
;	the current half - so the test compared an old drain
;	against a new half, never matched, and the channel circled
;	the ring playing silence for ever while every counter said
;	it was fine.
		LDA	valSndSil0, X
		JSR	_sandyPad

		LDA	valSndDrain0, X
		CMP	#VAL_SND_NODRAIN
		BNE	@out0

		LDA	valSndHalf0, X
		STA	valSndDrain0, X

@out0:
;	Replication leaves the source where it started, so the
;	stream position has to be worked out rather than tracked.
;	It is measured from the replication base, which is the
;	only loop boundary this fill is known to have crossed.
		LDA	flgSndPure
		CMP	#$02
		BNE	@done0

		JSR	_sandyPhase

@done0:
		PLZ
		PLY
		PLX

		RTS


;-----------------------------------------------------------
_sandyDouble:
;-----------------------------------------------------------
;	Fill more of this half by copying what is already in it.
;
;	Written so far is the distance from the replication base
;	to the write cursor, so no counter is needed - and both
;	are inside one 64K ring, so sixteen bits of it is enough.

		LDA	#$02
		STA	flgSndPure

		SEC
		LDA	ptrSndDst
		SBC	valSndRepB32
		STA	valSndTake
		LDA	ptrSndDst + 1
		SBC	valSndRepB32 + 1
		STA	valSndTake + 1

;	Never more than is still wanted.
		LDA	valSndTake + 1
		CMP	valSndWant + 1
		BCC	@copy0
		BNE	@clip0
		LDA	valSndTake
		CMP	valSndWant
		BCC	@copy0
		BEQ	@copy0

@clip0:
		LDA	valSndWant
		STA	valSndTake
		LDA	valSndWant + 1
		STA	valSndTake + 1

@copy0:
		LDA	valSndRepB32
		STA	ptrSndSrc
		LDA	valSndRepB32 + 1
		STA	ptrSndSrc + 1
		LDA	valSndRepB32 + 2
		STA	ptrSndSrc + 2
		LDA	valSndRepB32 + 3
		STA	ptrSndSrc + 3

		JSR	_sandyCopyFrom

;	Only the destination and the want move.  The source is
;	untouched on purpose - _sandyPhase settles it at the end.
		CLC
		LDA	ptrSndDst
		ADC	valSndTake
		STA	ptrSndDst
		LDA	ptrSndDst + 1
		ADC	valSndTake + 1
		STA	ptrSndDst + 1
		LDA	ptrSndDst + 2
		ADC	#$00
		STA	ptrSndDst + 2

		SEC
		LDA	valSndWant
		SBC	valSndTake
		STA	valSndWant
		LDA	valSndWant + 1
		SBC	valSndTake + 1
		STA	valSndWant + 1

		RTS


;-----------------------------------------------------------
_sandyPhase:
;-----------------------------------------------------------
;	Where the stream stands after a half filled by
;	replication.
;
;	Everything written from the replication base is periodic
;	with the loop length, so the phase is however much was
;	written from that base, modulo the loop.
;
;	MEASURED, not assumed.  It used to take SIZ_SND_CHUNK as
;	the distance, which was only right while the base was
;	forced to the top of the half - the base moves now, so the
;	distance is read from the pointers.  Sixteen bits of it is
;	enough for the same reason _sandyDouble needs no more: both
;	are inside one ring and the true difference is at most a
;	chunk.
;
;	By subtraction rather than the math unit: it runs written /
;	loop times, which is the count doubling just saved, but at a
;	dozen cycles a turn instead of a DMA setup.

		TXA
		ASL
		ASL
		TAY

		SEC
		LDA	ptrSndDst
		SBC	valSndRepB32
		STA	valSndTmp0
		LDA	ptrSndDst + 1
		SBC	valSndRepB32 + 1
		STA	valSndTmp0 + 1

@mod0:
		LDA	valSndTmp0 + 1
		CMP	valSndLpLen0 + 1, Y
		BCC	@got0
		BNE	@sub0
		LDA	valSndTmp0
		CMP	valSndLpLen0, Y
		BCC	@got0

@sub0:
		SEC
		LDA	valSndTmp0
		SBC	valSndLpLen0, Y
		STA	valSndTmp0
		LDA	valSndTmp0 + 1
		SBC	valSndLpLen0 + 1, Y
		STA	valSndTmp0 + 1

		BRA	@mod0

@got0:
;	source = loop start + phase
		CLC
		LDA	valSndLpSrc0, Y
		ADC	valSndTmp0
		STA	valSndSrc0, Y
		LDA	valSndLpSrc0 + 1, Y
		ADC	valSndTmp0 + 1
		STA	valSndSrc0 + 1, Y
		LDA	valSndLpSrc0 + 2, Y
		ADC	#$00
		STA	valSndSrc0 + 2, Y
		LDA	valSndLpSrc0 + 3, Y
		ADC	#$00
		STA	valSndSrc0 + 3, Y

;	remaining = loop length - phase
		SEC
		LDA	valSndLpLen0, Y
		SBC	valSndTmp0
		STA	valSndRem0, Y
		LDA	valSndLpLen0 + 1, Y
		SBC	valSndTmp0 + 1
		STA	valSndRem0 + 1, Y
		LDA	valSndLpLen0 + 2, Y
		SBC	#$00
		STA	valSndRem0 + 2, Y
		LDA	valSndLpLen0 + 3, Y
		SBC	#$00
		STA	valSndRem0 + 3, Y

		RTS


;-----------------------------------------------------------
_sandyIsWhole:
;-----------------------------------------------------------
;	Carry set if the sample fits inside the ring entire.
;
;	Exactly the ring counts as fitting - the last byte lands
;	on the last byte of the ring, which is fine, because
;	nothing after it is ever read.

		LDA	valSndPLen + 2
		ORA	valSndPLen + 3
		BNE	@no0

		LDA	valSndPLen + 1
		CMP	#>VAL_SND_RING
		BCC	@yes0
		BNE	@no0

		LDA	valSndPLen
		CMP	#<VAL_SND_RING
		BEQ	@yes0
		BCS	@no0

@yes0:
		SEC
		RTS

@no0:
		CLC
		RTS


;-----------------------------------------------------------
_sandySameSrc:
;-----------------------------------------------------------
;	Carry set if channel .X's ring already holds this very
;	sample, whole.

		LDA	flgSndWhole0, X
		BEQ	@no0

		TXA
		ASL
		ASL
		TAY

		LDA	valSndHave0, Y
		CMP	valSndPSrc
		BNE	@no0
		LDA	valSndHave0 + 1, Y
		CMP	valSndPSrc + 1
		BNE	@no0
		LDA	valSndHave0 + 2, Y
		CMP	valSndPSrc + 2
		BNE	@no0
		LDA	valSndHave0 + 3, Y
		CMP	valSndPSrc + 3
		BNE	@no0

		SEC
		RTS

@no0:
		CLC
		RTS


;-----------------------------------------------------------
_sandyResident:
;-----------------------------------------------------------
;	Play channel .X's sample straight out of the ring.
;
;	No refills, so flgSndActv0 stays clear and sandyPoll
;	never looks at this channel again.  That is the whole
;	prize: a drum kit costs four copies at the top of a song
;	and nothing at all after it.

		JSR	_sandySameSrc
		BCS	@point0

		JSR	_sandyLoadWhole

@point0:
		JSR	_sandyRingBase

		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

;	Play from the top of the sample, always.
		LDA	ptrSndDst
		STA	$D72A, Y
		LDA	ptrSndDst + 1
		STA	$D72B, Y
		LDA	ptrSndDst + 2
		STA	$D72C, Y

		JSR	_sandyResRegs

;	Not streaming.  Nothing to poll, nothing to refill and no
;	drain to wait for - the hardware finishes this one.
		LDA	#$00
		STA	flgSndActv0, X
		STA	flgSndNeed0, X

		LDA	#VAL_SND_NODRAIN
		STA	valSndDrain0, X

;	The patch's own loop bit is honoured here, unlike the
;	streaming path where the RING loops regardless.
		LDA	valSndPCtl
		AND	#(VAL_BEN_ADCTL_BITS | VAL_BEN_ADCTL_USGN | VAL_BEN_ADCTL_LOOP)
		ORA	#VAL_BEN_ADCTL_EN
		STA	$D720, Y

		LDA	#$01
		STA	flgSndGate0, X

		RTS


;-----------------------------------------------------------
_sandyResRegs:
;-----------------------------------------------------------
;	A resident sample's restart and end, into the registers at
;	.Y, the channel times sixteen, from the ring base in ptrSndDst
;	and the parameter block: its loop if it loops, else the whole
;	of it.  The restart is left in valSndTmp0, the end in
;	valSndTmp1.

		LDA	valSndPCtl
		AND	#VAL_BEN_ADCTL_LOOP
		BEQ	@flat0

;	start = base + lstrt,  end = start + llen
		CLC
		LDA	ptrSndDst
		ADC	valSndPLStrt
		STA	valSndTmp0
		LDA	ptrSndDst + 1
		ADC	valSndPLStrt + 1
		STA	valSndTmp0 + 1
		LDA	ptrSndDst + 2
		ADC	#$00
		STA	valSndTmp0 + 2

		CLC
		LDA	valSndTmp0
		ADC	valSndPLLen
		STA	valSndTmp1
		LDA	valSndTmp0 + 1
		ADC	valSndPLLen + 1
		STA	valSndTmp1 + 1

		BRA	@set0

@flat0:
;	start = base,  end = base + len
		LDA	ptrSndDst
		STA	valSndTmp0
		LDA	ptrSndDst + 1
		STA	valSndTmp0 + 1
		LDA	ptrSndDst + 2
		STA	valSndTmp0 + 2

		CLC
		LDA	ptrSndDst
		ADC	valSndPLen
		STA	valSndTmp1
		LDA	ptrSndDst + 1
		ADC	valSndPLen + 1
		STA	valSndTmp1 + 1

@set0:
		LDA	valSndTmp0
		STA	$D721, Y
		LDA	valSndTmp0 + 1
		STA	$D722, Y
		LDA	valSndTmp0 + 2
		STA	$D723, Y

		LDA	valSndTmp1
		STA	$D727, Y
		LDA	valSndTmp1 + 1
		STA	$D728, Y

		RTS


;-----------------------------------------------------------
_sandyLoadWhole:
;-----------------------------------------------------------
;	Copy the whole sample to the top of channel .X's ring and
;	remember where it came from.

		JSR	_sandyRingBase

		LDA	valSndPLen
		STA	valSndTake
		LDA	valSndPLen + 1
		STA	valSndTake + 1

		JSR	_sandyCopy

		TXA
		ASL
		ASL
		TAY

		LDA	valSndPSrc
		STA	valSndHave0, Y
		LDA	valSndPSrc + 1
		STA	valSndHave0 + 1, Y
		LDA	valSndPSrc + 2
		STA	valSndHave0 + 2, Y
		LDA	valSndPSrc + 3
		STA	valSndHave0 + 3, Y

		LDA	#$01
		STA	flgSndWhole0, X

		RTS


;-----------------------------------------------------------
_sandySrcTake:
;-----------------------------------------------------------
;	How many bytes to move this time round: the smaller of
;	what is wanted and what is left.  Channel in .X, answer
;	in valSndTake.

		TXA
		ASL
		ASL
		TAY

;	Anything in the top two bytes of the remainder means it
;	is bigger than anything we could want, so take the lot.
		LDA	valSndRem0 + 2, Y
		ORA	valSndRem0 + 3, Y
		BNE	@want0

;	Sixteen bit compare: is what remains below what is
;	wanted?
		LDA	valSndRem0 + 1, Y
		CMP	valSndWant + 1
		BCC	@rem0
		BNE	@want0

		LDA	valSndRem0, Y
		CMP	valSndWant
		BCS	@want0

@rem0:
		LDA	valSndRem0, Y
		STA	valSndTake
		LDA	valSndRem0 + 1, Y
		STA	valSndTake + 1

		RTS

@want0:
		LDA	valSndWant
		STA	valSndTake
		LDA	valSndWant + 1
		STA	valSndTake + 1

		RTS


;-----------------------------------------------------------
_sandyAdvance:
;-----------------------------------------------------------
;	valSndTake bytes have been moved.  Walk the source on,
;	the remainder down, the destination on and the want down.

		TXA
		ASL
		ASL
		TAY

		CLC
		LDA	valSndSrc0, Y
		ADC	valSndTake
		STA	valSndSrc0, Y
		LDA	valSndSrc0 + 1, Y
		ADC	valSndTake + 1
		STA	valSndSrc0 + 1, Y
		LDA	valSndSrc0 + 2, Y
		ADC	#$00
		STA	valSndSrc0 + 2, Y
		LDA	valSndSrc0 + 3, Y
		ADC	#$00
		STA	valSndSrc0 + 3, Y

		SEC
		LDA	valSndRem0, Y
		SBC	valSndTake
		STA	valSndRem0, Y
		LDA	valSndRem0 + 1, Y
		SBC	valSndTake + 1
		STA	valSndRem0 + 1, Y
		LDA	valSndRem0 + 2, Y
		SBC	#$00
		STA	valSndRem0 + 2, Y
		LDA	valSndRem0 + 3, Y
		SBC	#$00
		STA	valSndRem0 + 3, Y

		CLC
		LDA	ptrSndDst
		ADC	valSndTake
		STA	ptrSndDst
		LDA	ptrSndDst + 1
		ADC	valSndTake + 1
		STA	ptrSndDst + 1
		LDA	ptrSndDst + 2
		ADC	#$00
		STA	ptrSndDst + 2

		SEC
		LDA	valSndWant
		SBC	valSndTake
		STA	valSndWant
		LDA	valSndWant + 1
		SBC	valSndTake + 1
		STA	valSndWant + 1

		RTS


;-----------------------------------------------------------
_sandyRewind:
;-----------------------------------------------------------
;	Back to the loop point, for channel .X.

		TXA
		ASL
		ASL
		TAY

		LDZ	#$00

@loop0:
		LDA	valSndLpSrc0, Y
		STA	valSndSrc0, Y
		LDA	valSndLpLen0, Y
		STA	valSndRem0, Y

		INY
		INZ
		CPZ	#$04
		BNE	@loop0

		RTS


;-----------------------------------------------------------
_sandyCopy:
;-----------------------------------------------------------
;	valSndTake bytes from valSndSrc0[.X] to ptrSndDst.

		TXA
		ASL
		ASL
		TAY

		LDA	valSndSrc0, Y
		STA	ptrSndSrc
		LDA	valSndSrc0 + 1, Y
		STA	ptrSndSrc + 1
		LDA	valSndSrc0 + 2, Y
		STA	ptrSndSrc + 2
		LDA	valSndSrc0 + 3, Y
		STA	ptrSndSrc + 3

;	falls into _sandyCopyFrom


;-----------------------------------------------------------
_sandyCopyFrom:
;-----------------------------------------------------------
;	valSndTake bytes from ptrSndSrc to ptrSndDst, wherever
;	ptrSndSrc happens to point - the sample, or the ring
;	itself when a short loop is being replicated.

		LDA	#$00
		STA	cmdSndDMA

		LDA	valSndTake
		STA	sizSndDMA
		LDA	valSndTake + 1
		STA	sizSndDMA + 1

;	Source, split into a megabyte, a bank and an offset.  The
;	megabyte is bits 20 and up, the bank is bits 16 to 19.
		LDA	ptrSndSrc
		STA	adrSndSrc
		LDA	ptrSndSrc + 1
		STA	adrSndSrc + 1

		LDA	ptrSndSrc + 2
		AND	#$0F
		STA	bnkSndSrc

		JSR	_sandySrcMB

		JSR	_sandyDstFields

		JMP	_sandyRunDMA


;-----------------------------------------------------------
_sandyPad:
;-----------------------------------------------------------
;	Fill what is left of the half with .A.

		STA	valSndTmp0

		LDA	#$03				;FILL
		STA	cmdSndDMA

		LDA	valSndWant
		STA	sizSndDMA
		LDA	valSndWant + 1
		STA	sizSndDMA + 1

;	In a fill the source address low byte IS the value.
		LDA	valSndTmp0
		STA	adrSndSrc
		LDA	#$00
		STA	adrSndSrc + 1
		STA	bnkSndSrc
		STA	adrSndSMB + 1

		JSR	_sandyDstFields

		JMP	_sandyRunDMA


;-----------------------------------------------------------
_sandySrcMB:
;-----------------------------------------------------------
;	The source megabyte, which is bits 20 and up of the
;	source address.  Attic RAM at $08000000 comes out as $80,
;	which is what makes this whole module possible.

		LDA	ptrSndSrc + 3
		ASL
		ASL
		ASL
		ASL
		STA	adrSndSMB + 1

		LDA	ptrSndSrc + 2
		LSR
		LSR
		LSR
		LSR
		ORA	adrSndSMB + 1
		STA	adrSndSMB + 1

		RTS


;-----------------------------------------------------------
_sandyDstFields:
;-----------------------------------------------------------
;	The destination is always a ring, so always in low memory
;	and always megabyte zero - but it is written out in full
;	rather than assumed, because the day the rings move is
;	not the day to discover an assumption.

		LDA	ptrSndDst
		STA	adrSndDst
		LDA	ptrSndDst + 1
		STA	adrSndDst + 1

		LDA	ptrSndDst + 2
		AND	#$0F
		STA	bnkSndDst

		LDA	ptrSndDst + 3
		ASL
		ASL
		ASL
		ASL
		STA	adrSndDMB + 1

		LDA	ptrSndDst + 2
		LSR
		LSR
		LSR
		LSR
		ORA	adrSndDMB + 1
		STA	adrSndDMB + 1

		RTS


;-----------------------------------------------------------
_sandyRunDMA:
;-----------------------------------------------------------
;	Fire the list.  Same sequence bigglesworth.s uses for the
;	sector buffer, which is the one known good example of an
;	F018B request in this program.

		LDA	#$00
		STA	$D702
		STA	$D704
		LDA	#>lstSndDMA
		STA	$D701

;	$D706, NOT $D705.  The list is inside the engine, and a
;	banked engine is only at $2000 through the CPU's MAP -
;	which the DMA does not follow.  $D705 would fetch the job
;	list from flat $0002xxx, whatever the caller happens to
;	have there.  $D706 is ETRIGMAPD: same trigger, but the
;	list is read through the current CPU map, so it finds the
;	engine wherever the shim put it.
		LDA	#<lstSndDMA
		STA	$D706

		RTS


;-----------------------------------------------------------
_sandySilence:
;-----------------------------------------------------------
;	The whole of channel .X's ring becomes .A.

		PHA

		JSR	_sandyRingBase

		LDA	#<VAL_SND_RING
		STA	valSndWant
		LDA	#>VAL_SND_RING
		STA	valSndWant + 1

		PLA

		JMP	_sandyPad


;-----------------------------------------------------------
_sandyRingBase:
;-----------------------------------------------------------
;	Channel .X's ring base, into ptrSndDst.

		PHY

		TXA
		ASL
		ASL
		TAY

		LDA	valSndRingAdr0, Y
		STA	ptrSndDst
		LDA	valSndRingAdr0 + 1, Y
		STA	ptrSndDst + 1
		LDA	valSndRingAdr0 + 2, Y
		STA	ptrSndDst + 2
		LDA	valSndRingAdr0 + 3, Y
		STA	ptrSndDst + 3

		PLY

		RTS


;-----------------------------------------------------------
sandySuppress:
;-----------------------------------------------------------
;	Stop channel .X looping, NOW, on the note it is sounding.
;
;	It only goes one way.  A loop that has been left cannot be
;	rejoined, so there is no matching un-suppress and the control
;	above this is named for that.
;
;	The two kinds of channel need opposite treatment, which is the
;	one thing to get right here:
;
;	A STREAMING channel's $D720 loop bit makes the RING wrap and is
;	set whether the sample loops or not - so touching it would stop
;	the channel playing at all.  Its loop lives in flgSndLoop0, and
;	the refill reads that when the source runs out.
;
;	A RESIDENT one has its whole sample in the ring with the
;	hardware looping it, and nothing polls it ever again - so
;	$D720 is the only place its loop exists.
;
;	.A, .X and .Y survive.

		PHA
		PHY

		LDA	flgSndGate0, X
		BEQ	@exit

		LDA	flgSndLoop0, X
		BEQ	@exit

		LDA	#$00
		STA	flgSndLoop0, X

		LDA	flgSndActv0, X
		BEQ	@resident

;	Streaming.  The rewind is off now, so all that is left is to
;	let the run reach the end of the DATA rather than the end of
;	the loop - finish the iteration it is in, then play the tail.
;
;	src is always inside the sample while a loop is running, so
;	the subtraction cannot go negative.
		TXA
		ASL
		ASL
		TAY

		SEC
		LDA	valSndEnd0, Y
		SBC	valSndSrc0, Y
		STA	valSndRem0, Y
		LDA	valSndEnd0 + 1, Y
		SBC	valSndSrc0 + 1, Y
		STA	valSndRem0 + 1, Y
		LDA	valSndEnd0 + 2, Y
		SBC	valSndSrc0 + 2, Y
		STA	valSndRem0 + 2, Y
		LDA	valSndEnd0 + 3, Y
		SBC	valSndSrc0 + 3, Y
		STA	valSndRem0 + 3, Y

		BRA	@exit

@resident:
;	The hardware is doing the looping and nothing will poll this
;	channel again, so the bit in $D720 IS the loop.  Read, modify,
;	write - the same shape sandyStop uses on the same register.
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	$D720, Y
		AND	#(VAL_BEN_ADCTL_LOOP ^ $FF)
		STA	$D720, Y

@exit:
		PLY
		PLA

		RTS


;-----------------------------------------------------------
sandyLoop:
;-----------------------------------------------------------
;	Channel .X's loop from the parameter block, on the note it
;	sounds, if that note is of the block's sample: a PATCH of the
;	sample's head, heard as it plays.  The block is the sample's
;	as a note on gives it.
;
;	A start not yet begun takes the block whole.  A resident
;	voice has its restart, end and $D720's loop bit again, and a
;	play point at or past a new loop's end goes to its start.  A
;	streamed one has the refill's loop and where its run ends
;	again, the source back to the loop point if it is past that
;	end; what is in the ring plays out first.  A one shot that has
;	run out is left to stop.
;
;	.A, .X and .Y survive.

		PHP
		SEI
		PHA
		PHY
		PHZ

		LDA	flgSndGate0, X
		ORA	flgSndPend0, X
		BEQ	@exit0

;	The same sample: the source its note on was given.
		JSR	_sandyPSavIdx
		LDA	valSndPSav0, Y
		CMP	valSndPSrc
		BNE	@exit0
		LDA	valSndPSav0 + 1, Y
		CMP	valSndPSrc + 1
		BNE	@exit0
		LDA	valSndPSav0 + 2, Y
		CMP	valSndPSrc + 2
		BNE	@exit0
		LDA	valSndPSav0 + 3, Y
		CMP	valSndPSrc + 3
		BNE	@exit0

		LDA	flgSndPend0, X
		BEQ	@begun0

		JSR	_sandySavParams
		BRA	@exit0

@begun0:
		LDA	flgSndActv0, X
		BNE	@stream0

		JSR	_sandyLoopRes
		BRA	@exit0

@stream0:
		JSR	_sandyLoopStr

@exit0:
		PLZ
		PLY
		PLA
		PLP

		RTS


;-----------------------------------------------------------
_sandyLoopRes:
;-----------------------------------------------------------
;	Channel .X, resident: the registers as _sandyResident sets
;	them.  The ring still holds the sample.

		JSR	_sandyRingBase

		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		JSR	_sandyResRegs

		LDA	valSndPCtl
		AND	#VAL_BEN_ADCTL_LOOP
		BNE	@loop0

;	No loop: the bit off, as sandySuppress has it, and the sample
;	plays to its end.
		LDA	$D720, Y
		AND	#(VAL_BEN_ADCTL_LOOP ^ $FF)
		STA	$D720, Y

		RTS

@loop0:
;	Where it plays, the low two bytes, as the rings are in one
;	bank; the high one read twice, as it runs.
		LDA	$D72B, Y
		STA	valSndTmp1 + 3
		LDA	$D72A, Y
		STA	valSndTmp1 + 2
		LDA	$D72B, Y
		CMP	valSndTmp1 + 3
		BNE	@loop0

;	Before the end: it reaches it, and goes to the restart.
		LDA	valSndTmp1 + 2
		CMP	valSndTmp1
		LDA	valSndTmp1 + 3
		SBC	valSndTmp1 + 1
		BCS	@past0

		LDA	$D720, Y
		ORA	#VAL_BEN_ADCTL_LOOP
		STA	$D720, Y

		RTS

@past0:
;	At or past it, which the hardware would not stop for: to the
;	restart, the channel off for the move as in sandyStart.  A one
;	shot that had stopped plays the loop.
		LDA	$D720, Y
		AND	#VAL_BEN_ADCTL_BITS
		STA	$D720, Y

		LDA	valSndTmp0
		STA	$D72A, Y
		LDA	valSndTmp0 + 1
		STA	$D72B, Y
		LDA	valSndTmp0 + 2
		STA	$D72C, Y

		LDA	valSndPCtl
		AND	#(VAL_BEN_ADCTL_BITS | VAL_BEN_ADCTL_USGN | VAL_BEN_ADCTL_LOOP)
		ORA	#VAL_BEN_ADCTL_EN
		STA	$D720, Y

		RTS


;-----------------------------------------------------------
_sandyLoopStr:
;-----------------------------------------------------------
;	Channel .X, streamed: its state from the block again, but for
;	where the source is.  The run ends where a new one would, at
;	the loop's end or the data's, less what is behind it, and
;	past that end the source goes back to the loop point.

		LDA	valSndDrain0, X
		CMP	#VAL_SND_NODRAIN
		LBNE	@exit0

		TXA
		ASL
		ASL
		TAY

		LDA	valSndSrc0, Y
		STA	valSndTmp1
		LDA	valSndSrc0 + 1, Y
		STA	valSndTmp1 + 1
		LDA	valSndSrc0 + 2, Y
		STA	valSndTmp1 + 2
		LDA	valSndSrc0 + 3, Y
		STA	valSndTmp1 + 3

		JSR	_sandyTakeParams

		TXA
		ASL
		ASL
		TAY

;	The run's end: its start and its length
		CLC
		LDA	valSndPSrc
		ADC	valSndRem0, Y
		STA	valSndTmp0
		LDA	valSndPSrc + 1
		ADC	valSndRem0 + 1, Y
		STA	valSndTmp0 + 1
		LDA	valSndPSrc + 2
		ADC	valSndRem0 + 2, Y
		STA	valSndTmp0 + 2
		LDA	valSndPSrc + 3
		ADC	valSndRem0 + 3, Y
		STA	valSndTmp0 + 3

;	Less where the source is, and the source put back
		SEC
		LDA	valSndTmp0
		SBC	valSndTmp1
		STA	valSndRem0, Y
		LDA	valSndTmp0 + 1
		SBC	valSndTmp1 + 1
		STA	valSndRem0 + 1, Y
		LDA	valSndTmp0 + 2
		SBC	valSndTmp1 + 2
		STA	valSndRem0 + 2, Y
		LDA	valSndTmp0 + 3
		SBC	valSndTmp1 + 3
		STA	valSndRem0 + 3, Y

		LDA	valSndTmp1
		STA	valSndSrc0, Y
		LDA	valSndTmp1 + 1
		STA	valSndSrc0 + 1, Y
		LDA	valSndTmp1 + 2
		STA	valSndSrc0 + 2, Y
		LDA	valSndTmp1 + 3
		STA	valSndSrc0 + 3, Y

		BCS	@exit0

;	Past it, which only a loop can be
		JSR	_sandyRewind

@exit0:
		RTS


;-----------------------------------------------------------
_sandyTakeParams:
;-----------------------------------------------------------
;	Copy the parameter block into channel .X's state.

		TXA
		ASL
		ASL
		TAY

		LDA	valSndPSrc
		STA	valSndSrc0, Y
		LDA	valSndPSrc + 1
		STA	valSndSrc0 + 1, Y
		LDA	valSndPSrc + 2
		STA	valSndSrc0 + 2, Y
		LDA	valSndPSrc + 3
		STA	valSndSrc0 + 3, Y

		LDA	valSndPLen
		STA	valSndRem0, Y
		LDA	valSndPLen + 1
		STA	valSndRem0 + 1, Y
		LDA	valSndPLen + 2
		STA	valSndRem0 + 2, Y
		LDA	valSndPLen + 3
		STA	valSndRem0 + 3, Y

;	And where the data actually stops, which the loop clamp below
;	is about to hide from valSndRem0.
		CLC
		LDA	valSndPSrc
		ADC	valSndPLen
		STA	valSndEnd0, Y
		LDA	valSndPSrc + 1
		ADC	valSndPLen + 1
		STA	valSndEnd0 + 1, Y
		LDA	valSndPSrc + 2
		ADC	valSndPLen + 2
		STA	valSndEnd0 + 2, Y
		LDA	valSndPSrc + 3
		ADC	valSndPLen + 3
		STA	valSndEnd0 + 3, Y

;	Silence for this patch depends on whether its data is
;	signed, which the control byte says.
		LDA	valSndPCtl
		AND	#VAL_BEN_ADCTL_USGN
		BEQ	@sign0

		LDA	#VAL_SND_SILUSG
		BRA	@sign1

@sign0:
		LDA	#VAL_SND_SILSGN

@sign1:
		STA	valSndSil0, X

		LDA	#VAL_SND_NODRAIN
		STA	valSndDrain0, X

;	Does it loop?
		LDA	valSndPCtl
		AND	#VAL_BEN_ADCTL_LOOP
		BNE	@loop1

		LDA	#$00
		STA	flgSndLoop0, X

		RTS

@loop1:
		LDA	#$01
		STA	flgSndLoop0, X

;	The FIRST run stops at the end of the loop, not at the end
;	of the sample.
;
;	Seeded with the whole length it played anything sitting
;	after lstrt + llen before it ever looped - audible as the
;	tail of the sample sounding once, at the start of a note
;	that should have gone straight into its loop.  Harmless on
;	an Amiga style patch where the loop runs to the end, which
;	is why it survived the first tests, and wrong the moment a
;	loop sits anywhere else.
		TXA
		ASL
		ASL
		TAY

		CLC
		LDA	valSndPLStrt
		ADC	valSndPLLen
		STA	valSndTmp0
		LDA	valSndPLStrt + 1
		ADC	valSndPLLen + 1
		STA	valSndTmp0 + 1
		LDA	valSndPLStrt + 2
		ADC	valSndPLLen + 2
		STA	valSndTmp0 + 2
		LDA	valSndPLStrt + 3
		ADC	valSndPLLen + 3
		STA	valSndTmp0 + 3

;	A patch claiming a loop that ends past its own data would
;	have us reading whatever follows it, so take the shorter
;	of the two.
		LDA	valSndPLen + 3
		CMP	valSndTmp0 + 3
		BCC	@clamp0
		BNE	@keep0
		LDA	valSndPLen + 2
		CMP	valSndTmp0 + 2
		BCC	@clamp0
		BNE	@keep0
		LDA	valSndPLen + 1
		CMP	valSndTmp0 + 1
		BCC	@clamp0
		BNE	@keep0
		LDA	valSndPLen
		CMP	valSndTmp0
		BCS	@keep0

@clamp0:
		LDA	valSndPLen
		STA	valSndTmp0
		LDA	valSndPLen + 1
		STA	valSndTmp0 + 1
		LDA	valSndPLen + 2
		STA	valSndTmp0 + 2
		LDA	valSndPLen + 3
		STA	valSndTmp0 + 3

@keep0:
		LDA	valSndTmp0
		STA	valSndRem0, Y
		LDA	valSndTmp0 + 1
		STA	valSndRem0 + 1, Y
		LDA	valSndTmp0 + 2
		STA	valSndRem0 + 2, Y
		LDA	valSndTmp0 + 3
		STA	valSndRem0 + 3, Y

;	The loop point is an offset from the sample, so it has to
;	be added to the base to become an address.
		TXA
		ASL
		ASL
		TAY

		CLC
		LDA	valSndPSrc
		ADC	valSndPLStrt
		STA	valSndLpSrc0, Y
		LDA	valSndPSrc + 1
		ADC	valSndPLStrt + 1
		STA	valSndLpSrc0 + 1, Y
		LDA	valSndPSrc + 2
		ADC	valSndPLStrt + 2
		STA	valSndLpSrc0 + 2, Y
		LDA	valSndPSrc + 3
		ADC	valSndPLStrt + 3
		STA	valSndLpSrc0 + 3, Y

		LDA	valSndPLLen
		STA	valSndLpLen0, Y
		LDA	valSndPLLen + 1
		STA	valSndLpLen0 + 1, Y
		LDA	valSndPLLen + 2
		STA	valSndLpLen0 + 2, Y
		LDA	valSndPLLen + 3
		STA	valSndLpLen0 + 3, Y

		RTS


;-----------------------------------------------------------
sandyShow:
;-----------------------------------------------------------
	.if	DEF_SYN_SHOW
;	Four rows of raw state, one per channel, from .A down.
;
;	Diagnostic, and deliberately raw.  The question it exists
;	to answer is which half of the streamer is broken when no
;	sound comes out, and the answer is in the third column:
;
;	  RAT	 the play RATE, low sixteen bits of $D724
;	  DAT	 the first byte sitting in the ring
;	  FIL	 refills done
;	  PLY	 the play pointer, low sixteen bits
;
;	CTL used to be the first column, and the reason recorded
;	for dropping it was WRONG: $D720 DOES read back, all of it.
;	Measured on hardware 2026-09-04 - $0C at a cold boot where
;	_benitoInitDACs wrote $08, and $C6 on a sounding channel,
;	which is EN + LOOP + 8BIT + a bit 2 we never write.  The old
;	"reads 4 and 0" was taken while the register-offset bug was
;	live and scattering control bytes into $D722-$D726 - one
;	anomaly through a machine that was corrupting those very
;	registers.
;
;	Bit 2 reads set in every sample taken, idle or playing, and
;	is unused in the hardware documentation.  Mask it off rather
;	than wonder about it.
;
;	CTL could come back.  RAT keeps the column on its own merits
;	rather than because CTL was useless:
;
;	RAT replaces it because a play pointer that never advances
;	has one obvious cause, and this is it: the audio DMA steps
;	the pointer by rate/2^24 per clock, so a rate of zero is a
;	channel that is enabled, fed, and standing still.
;
;	If DAT is silence - 0, or 128 for unsigned - the DMA copy
;	never landed and the fault is upstream of the hardware.
;	If DAT holds sample data and CTL says enabled, the bytes
;	are there and the audio DMA is being pointed somewhere
;	wrong.  Those two want completely different fixes and
;	guessing between them has already cost a session.

		STA	valSndTmp1

		PHX
		PHY
		PHZ

		LDX	#$00

@loop0:
		PHX

;	$D720 for this channel
		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	$D724, Y
		STA	numConvVALUE
		LDA	$D725, Y
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	valSndTmp1
		LDX	#$00
		JSR	_deliaRow0

		JSR	numConvPRTINT

;	The first byte in the ring
		PLX
		PHX

		JSR	_sandyRingBase

		LDZ	#$00
		NOP
		LDA	(ptrSndDst), Z
		STA	numConvVALUE
		LDA	#$00
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	valSndTmp1
		LDX	#$06
		JSR	_deliaRow0

		JSR	numConvPRTINT

;	Refills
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
		ADC	valSndTmp1
		LDX	#$0C
		JSR	_deliaRow0

		JSR	numConvPRTINT

;	Where the player actually is.  The fork showed this and I
;	dropped it as debug, then spent an hour wanting it - it is
;	the one value that says whether the channel is ADVANCING,
;	which no amount of looking at CTL and DAT will tell you.
		PLX
		PHX

		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

		LDA	$D72A, Y
		STA	numConvVALUE
		LDA	$D72B, Y
		STA	numConvVALUE + 1

		PLX
		PHX

		TXA
		CLC
		ADC	valSndTmp1
		LDX	#$12
		JSR	_deliaRow0

		JSR	numConvPRTINT

		PLX
		INX
		CPX	#VAL_SND_NUMCHAN
		LBNE	@loop0

		PLZ
		PLY
		PLX

		RTS


;-----------------------------------------------------------
_deliaRow0:
;-----------------------------------------------------------
;	.A	IN	Row
;	.X	IN	Column
;
;	Local copy of the row arithmetic, because sandy is built
;	into Rene too and Rene has none of delia's screen code.

		PHX

		STA	valSndTmp0

		LDA	#$00
		STA	numConvHeapPtr + 1
		LDA	valSndTmp0
		STA	numConvHeapPtr

		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1

		LDA	numConvHeapPtr
		STA	valSndTmp0
		LDA	numConvHeapPtr + 1
		STA	valSndTmp0 + 1

		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1
		ASL	numConvHeapPtr
		ROL	numConvHeapPtr + 1

		CLC
		LDA	numConvHeapPtr
		ADC	valSndTmp0
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	valSndTmp0 + 1
		STA	numConvHeapPtr + 1

		CLC
		LDA	numConvHeapPtr
		ADC	#<ADDR_SCREEN
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#>ADDR_SCREEN
		STA	numConvHeapPtr + 1

		PLX

		TXA
		CLC
		ADC	numConvHeapPtr
		STA	numConvHeapPtr
		LDA	numConvHeapPtr + 1
		ADC	#$00
		STA	numConvHeapPtr + 1

		RTS


	.endif


;-----------------------------------------------------------
_sandyArm:
;-----------------------------------------------------------
;	Interrupt when the player next crosses a half boundary,
;	for channel .X.
;
;	$D714 + channel is an offset BACK FROM THE END of the
;	buffer, counted in pages.  That it is relative is the
;	whole reason one pair of values works for all four
;	channels whose rings all start somewhere different - and
;	it is why the fork writes #>SIZ_SND_CHUNK rather than a
;	computed address.  The > is the tell: it is passing a
;	page count.
;
;	There is only ONE alarm per channel, so it cannot sit on
;	both boundaries at once and has to alternate:
;
;		in half 0, next crossing is the MIDPOINT
;			$1000 back from the end	->	$10
;		in half 1, next crossing is the ring END
;			$0000 back from the end	->	$00
;
;	If this is ever wrong the streamer still works, because
;	sandyPoll reads the play pointer and believes that
;	instead.  All the alarm buys is the poll not having to
;	look - so a mistake here costs cycles, never audio.

	.if	DEF_SND_USEALARM
		PHY

		LDA	valSndHalf0, X
		BNE	@end0

		LDA	#>SIZ_SND_CHUNK
		BRA	@set0

@end0:
		LDA	#$00

@set0:
		STA	$D714, X

;	Enable this channel's interrupt.  The low nibble of $D713
;	is the enables, channel zero at bit 3.
		LDA	valSndIrqBit0, X
		TSB	$D713

		PLY
	.endif

		RTS


;-----------------------------------------------------------
_sandyDisarm:
;-----------------------------------------------------------
;	Stop channel .X's alarm.

	.if	DEF_SND_USEALARM
		LDA	valSndIrqBit0, X
		TRB	$D713

		LDA	#$00
		STA	$D714, X
	.endif

		RTS
