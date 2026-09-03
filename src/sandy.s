;	SPDX-License-Identifier: LicenseRef-M65-SoftSynth-Dual
;	Copyright (c) 2026 M3wP
;
;	All rights reserved pending commercial terms.  Intended to be
;	dual licensed - free for non-commercial use, separate terms
;	for commercial.  See LICENSE.  Ask; for anything
;	non-commercial the answer is very likely yes.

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
;THE PLAY POINTER IS THE SOURCE OF TRUTH.  sandyPoll works out
;which half needs filling by reading $D72A/$D72B, not by being
;told.  The audio DMA's alarm interrupt is an optimisation on
;top of that - it saves the poll from having to look every
;pass - and if it fires late, early, or never, the streamer
;still runs correctly.  That is deliberate: see _sandyArm.
;
;===========================================================


;Half the ring.  Big enough that refills are rare - 64ms at
;the worst sample rate we support - and small enough that four
;channels of double buffer still fit in one 64K bank, which
;they must, because $D727/$D728 is 16 bits.
SIZ_SND_CHUNK		=	$1000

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
;Bank 1 costs the bank nothing.  The rings need $8000 and the
;C65 colour RAM mirror sits at $1F800, the TOP 2K of the bank,
;so $10000 to $17FFF is clear with 32K to spare below it - and
;no colour RAM has to move to make room.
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
DEF_SND_USEALARM	=	0


;A 32 bit pointer of our own.  $88 to $8F sits between
;benito's A32/B32 pair and its patch bank pointers, and is
;unclaimed - see the equates in austin.s and benito.s.
ptrSndSrc			=	$88
ptrSndDst			=	$8C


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

;Set by the alarm interrupt to say "look at me".  Advisory
;only: sandyPoll looks at every active channel regardless, and
;this exists so it can stop doing that later if the packet
;rate ever makes the poll worth shortening.
flgSndNeed0:
	.res	VAL_SND_NUMCHAN, $00

;Half 1 has not been filled yet.
;
;sandyStart used to prime BOTH halves before enabling, and it
;runs inside the interrupt - benitoEvent is called from
;deliaIRQ - so every sample note on did two chunks of DMA with
;the millisecond tick held off.  At roughly 260us a chunk that
;is half a tick, per note.
;
;Now it primes half 0 and leaves this set, and the first pass
;of sandyPoll fills half 1 out on the main loop where it
;belongs.  There is no race worth the name: at 22kHz a chunk
;lasts 186ms and the poll runs thousands of times in that
;window before the player could reach half 1.
flgSndPrime0:
	.res	VAL_SND_NUMCHAN, $00

;A note is gated on this channel.
;
;Not the same as "sound is coming out".  A resident sample runs
;to its end in hardware and tells nobody, and $D720 does not
;read back, so there is no way to ask.  This is the GATE - set
;at note on, cleared at note off - which is what a channel
;display is actually reporting.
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

;Where a looping sample goes back to, and for how long.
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

;Where the play pointer was at the last poll, low sixteen bits.
;An underrun is not visible in valSndHalf0 - that is one bit and
;cannot tell one crossing from three - but it is plain in how
;far the pointer has moved since we last looked.
valSndSeen0:
	.res	VAL_SND_NUMCHAN * 2, $00

;The furthest the play pointer has moved between two polls,
;masked to the ring.  This is what UNDER is thresholding, so
;when UNDER climbs and nothing sounds wrong, this says whether
;the gaps are real - a value near or above SIZ_SND_CHUNK means
;the poll is genuinely being starved, and a small one means the
;detector is at fault rather than the timing.
valSndMaxD0:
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
;A short loop used to be copied into the ring one loop length
;at a time - a sixteen byte loop filling a 4K chunk meant 256
;separate DMA jobs, where the transfers are nothing and the
;setup is everything.
;
;Instead the loop is written once and then the ring is copied
;onto ITSELF, doubling: 16, 32, 64 and so on to 4096.  Eight
;jobs instead of 256, and it gets better as the loop gets
;shorter rather than worse.
;
;It is only valid when the half BEGINS on a loop boundary,
;because only then is everything in it whole iterations - so
;flgSndPure is 0 for not eligible, 1 for eligible and 2 once
;doubling has actually happened and the phase needs fixing up
;at the end.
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

;	Does the whole thing fit in the ring?  Then it is not a
;	streaming job at all - load it once, point the hardware
;	at it, and let the DMA loop or stop on its own exactly as
;	it did before any of this existed.
		JSR	_sandyIsWhole
		BCC	@stream0

		JSR	_sandyResident

		PLZ
		PLY
		PLX

		RTS

@stream0:
;	Fill half 0 only.  This runs in the interrupt, and a chunk
;	is about 260us of DMA - doing both here held the tick off
;	for half a millisecond on every sample note on.
;
;	Half 1 is left to the first pass of sandyPoll, out on the
;	main loop.  The player needs a whole chunk - 186ms at
;	22kHz - to reach it, and the poll runs thousands of times
;	in that window.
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

;	Seed the underrun watch with where the player is about to
;	start, or the first poll measures the distance from zero
;	and reports a stutter that never happened.
;
;	.Y is the REGISTER offset either side of this - the channel
;	times sixteen - and the seed wants the channel times two.
;	Put it back afterwards.  It was not, and the enable below
;	then went to $D720 + channel * 2: channel 0 by luck, then
;	channel 0's own start address, then its rate.  Three
;	channels never enabled and the one that was had its rate
;	overwritten by a control byte.
		PHY

		TXA
		ASL
		TAY

		LDA	ptrSndDst
		STA	valSndSeen0, Y
		LDA	ptrSndDst + 1
		STA	valSndSeen0 + 1, Y

		PLY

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

		PLZ
		PLY
		PLX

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
;	This is as short as it is on purpose.  It acknowledges
;	the hardware and sets a flag, and the copy happens later
;	on the main loop - see the note at the top of the file
;	about the millisecond tick.
;
;	Carry is returned SET if this interrupt was ours, so the
;	caller can tell an audio DMA alarm from the CIA and stop
;	looking.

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

		LDA	#$01
		STA	flgSndNeed0, X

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
;	Every active channel is looked at, whether or not its
;	alarm has fired.  The play pointer cannot lie and the
;	alarm might, and four sixteen bit compares is a trivial
;	price for not depending on it.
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
;	A refill is one 4K DMA in the normal case, a few hundred
;	microseconds, well inside a tick.  A sample whose loop is
;	far shorter than a chunk is the bad case, because the fill
;	goes round once per loop, and that wants a staging buffer
;	rather than a longer mask - see the note in _sandyFill.
;
;	PHP/PLP rather than SEI/CLI: a caller who already had them
;	off gets them back off.

		PHP
		SEI

		PHX
		PHY
		PHZ

		LDX	#$00

@loop0:
		LDA	flgSndActv0, X
		BEQ	@next0

		JSR	_sandyChan

@next0:
		INX
		CPX	#VAL_SND_NUMCHAN
		LBNE	@loop0

		PLZ
		PLY
		PLX

		PLP

		RTS


;-----------------------------------------------------------
_sandyChan:
;-----------------------------------------------------------
;	One channel of the poll.  .X is the channel.

		TXA
		ASL
		ASL
		ASL
		ASL
		TAY

;	Half 1 still owed its first fill?  Do that before anything
;	else and come back next pass - this is the work sandyStart
;	deliberately did not do inside the interrupt.
		LDA	flgSndPrime0, X
		BEQ	@under0

		LDA	#$00
		STA	flgSndPrime0, X

		LDA	#$01
		JSR	_sandyFill

		RTS

@under0:
;	How far has the player moved since the last look?  A whole
;	chunk or more means a boundary went by without a refill
;	behind it, and everything between was data nobody wrote.
;
;	valSndHalf0 cannot answer this.  It is one bit, so one
;	crossing and three crossings both read as "changed".
		JSR	_sandyUnder

;	Which half is the player in?  The ring is $2000 and the
;	halves are $1000, so bit 12 of the play pointer against
;	bit 12 of the ring base answers it.
		LDA	$D72B, Y
		STA	valSndTmp0

		JSR	_sandyRingBase

		SEC
		LDA	valSndTmp0
		SBC	ptrSndDst + 1
		AND	#>SIZ_SND_CHUNK
		BEQ	@low0

		LDA	#$01
		BRA	@test0

@low0:
		LDA	#$00

@test0:
		CMP	valSndHalf0, X
		BEQ	@out0

;	It has moved.  Whatever half it is in now, the other one
;	is finished with and is what gets refilled.
		STA	valSndHalf0, X

		LDA	#$00
		STA	flgSndNeed0, X

;	Draining, and the player has reached the half that was
;	only ever silence?  Then the sample is genuinely over.
		LDA	valSndDrain0, X
		CMP	valSndHalf0, X
		BNE	@fill0

		JSR	sandyStop

		RTS

@fill0:
;	Move the alarm on to the next boundary before the copy,
;	so a slow refill cannot make us miss the crossing that
;	comes after it.
		JSR	_sandyArm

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

;	Can this half be filled by replication?  Only if it starts
;	exactly on a loop boundary - source sitting at the loop
;	point with a whole loop left - because only then is
;	everything written into it whole iterations of one pattern.
		LDA	#$00
		STA	flgSndPure

		LDA	flgSndLoop0, X
		BEQ	@pure0

		TXA
		ASL
		ASL
		TAY

		LDZ	#$00

@same0:
		LDA	valSndSrc0, Y
		CMP	valSndLpSrc0, Y
		BNE	@pure0
		LDA	valSndRem0, Y
		CMP	valSndLpLen0, Y
		BNE	@pure0

		INY
		INZ
		CPZ	#$04
		BNE	@same0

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

@pure0:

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

;	Everything already in this half is whole iterations of the
;	loop, so the rest of it can be copied from what is there
;	rather than fetched from the source again - and each pass
;	doubles what there is to copy.
		LDA	flgSndPure
		BEQ	@rewind0

		JSR	_sandyDouble

		BRA	@loop0

@rewind0:
		JSR	_sandyRewind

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
;	stream position has to be worked out rather than tracked -
;	the half is SIZ_SND_CHUNK bytes and it began on a loop
;	boundary, so the phase is simply that modulo the loop.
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
;	The half is SIZ_SND_CHUNK bytes and began on a loop
;	boundary, so the phase is SIZ_SND_CHUNK modulo the loop
;	length.  By subtraction rather than the math unit: it runs
;	chunk/loop times, which is the count doubling just saved,
;	but at a dozen cycles a turn instead of a DMA setup.

		TXA
		ASL
		ASL
		TAY

		LDA	#<SIZ_SND_CHUNK
		STA	valSndTmp0
		LDA	#>SIZ_SND_CHUNK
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
_sandyUnder:
;-----------------------------------------------------------
;	Count an underrun if the player has run more than a chunk
;	since the last poll.  .X is the channel and .Y the register
;	offset.
;
;	The subtraction is modulo the RING, not modulo 65536, and
;	that distinction is the whole routine.
;
;	It was 65536, on the reasoning that a wrap comes out as the
;	small forward step it really is.  True of a pointer that
;	wraps at 65536.  This one wraps at $2000, so every single
;	ring wrap read as a jump of $E001 and counted an underrun -
;	about ten a second at 44.1kHz, climbing steadily, on a
;	channel doing nothing wrong at all.
;
;	Masking to the ring size gives the real distance travelled.

		PHY

		TXA
		ASL
		TAX

		SEC
		LDA	$D72A, Y
		SBC	valSndSeen0, X
		STA	valSndTmp0
		LDA	$D72B, Y
		SBC	valSndSeen0 + 1, X
		STA	valSndTmp0 + 1

;	Remember where it is now, whatever we conclude.
		LDA	$D72A, Y
		STA	valSndSeen0, X
		LDA	$D72B, Y
		STA	valSndSeen0 + 1, X

;	Under a chunk is the normal case and by far the common one.
		LDA	valSndTmp0 + 1
		AND	#>(VAL_SND_RING - 1)
		STA	valSndTmp0 + 1

;	Keep the worst gap seen, so the threshold can be judged
;	against the thing it is thresholding.
		CMP	valSndMaxD0 + 1, X
		BCC	@thr0
		BNE	@max0
		LDA	valSndTmp0
		CMP	valSndMaxD0, X
		BCC	@thr0

@max0:
		LDA	valSndTmp0
		STA	valSndMaxD0, X
		LDA	valSndTmp0 + 1
		STA	valSndMaxD0 + 1, X

@thr0:
		LDA	valSndTmp0 + 1
		CMP	#>SIZ_SND_CHUNK
		BCC	@out0

		INC	cntSndUndr0, X
		BNE	@out0
		INC	cntSndUndr0 + 1, X

@out0:
		TXA
		LSR
		TAX

		PLY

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
		LDA	#<lstSndDMA
		STA	$D705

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
;	CTL used to be the first column and was worse than
;	useless.  $D720 does not read back what is written to it -
;	_benitoInitDACs writes $08 and it reads 4 and 0 - so it
;	reports status, not the control byte, and reading it told
;	us nothing while looking like it did.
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
