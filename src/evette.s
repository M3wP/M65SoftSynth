;	SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 OR LicenseRef-M65-SoftSynth-Commercial
;	Copyright (c) 2026 Daniel England (M3wP)
;
;	Free for non-commercial use under PolyForm Noncommercial
;	1.0.0.  Commercial use needs a licence from the copyright
;	holder.  See LICENSE.

;===========================================================
;Evette
;===========================================================
;
;A "file" that is an image already in memory - attic, usually
;- answering to minime's names, so felicity and gerald read it
;with DEF_RENE_USEMINI and not a line of either changes.
;
;Whoever loaded the image says where it is and how long, with
;evetteSetSource.  Opening rewinds to its first byte; there is
;one file and the name and type are ignored.
;
;The blob's, for an embedder who keeps the KERNAL: the disk is
;the KERNAL's, so the embedder loads the image and the engine
;never touches a drive.
;===========================================================


;minime's, which felicity passes to miniSetFileType.
	.ifndef	VAL_DOSFTYPE_SEQ
VAL_DOSFTYPE_SEQ	=	1
	.endif

;The read cursor.  Its own, because a bank can be loaded while
;a song plays and gerald's cursor is ptrRenSong32.  $A0 is
;nigel's in Delia, which never links this.
ptrEveSrc32		=	$A0


;The image, and what is left of it.
valEveBase:
	.dword		$00000000
valEveSize:
	.dword		$00000000
valEveLeft:
	.dword		$00000000


;-----------------------------------------------------------
evetteSetSource:
;-----------------------------------------------------------
;	.A .X	IN	a BEN_SOURCE - base, then size, both 32
;			bit.  Read where the CALLER can see it,
;			before anything else is mapped.
;	.ST_C	OUT	Set if the size is zero
;
;	Self modifying, like INIT's config read: the struct is
;	outside the engine and needs no pointer of ours.

		STA	@rd0 + 1
		STX	@rd0 + 2

		LDY	#$07
@loop0:
@rd0:
		LDA	$FFFF, Y
		STA	valEveBase, Y
		DEY
		BPL	@loop0

		LDA	valEveSize
		ORA	valEveSize + 1
		ORA	valEveSize + 2
		ORA	valEveSize + 3
		BEQ	@fail0

		CLC
		RTS

@fail0:
		SEC
		RTS

	.assert	valEveSize = valEveBase + 4, error, "evetteSetSource reads base and size as one"


;-----------------------------------------------------------
miniSetFileName:
miniSetFileType:
miniCloseFile:
;-----------------------------------------------------------
;	One file, already open in all but name.

		CLC
		RTS


;-----------------------------------------------------------
miniOpenFile:
;-----------------------------------------------------------
;	Back to the first byte.
;
;	.ST_C	OUT	Set if no image has been given

		LDA	valEveSize
		ORA	valEveSize + 1
		ORA	valEveSize + 2
		ORA	valEveSize + 3
		BEQ	@fail0

		LDX	#$03
@loop0:
		LDA	valEveBase, X
		STA	ptrEveSrc32, X
		LDA	valEveSize, X
		STA	valEveLeft, X
		DEX
		BPL	@loop0

		CLC
		RTS

@fail0:
		SEC
		RTS


;-----------------------------------------------------------
miniReadByte:
;-----------------------------------------------------------
;	The next byte in .A, carry SET at the end - minime's
;	answer.  .X, .Y and .Z survive, because felicity holds
;	counters in them across this.

		LDA	valEveLeft
		ORA	valEveLeft + 1
		ORA	valEveLeft + 2
		ORA	valEveLeft + 3
		BEQ	@out0

		LDA	valEveLeft
		BNE	@dec0
		LDA	valEveLeft + 1
		BNE	@dec1
		LDA	valEveLeft + 2
		BNE	@dec2
		DEC	valEveLeft + 3
@dec2:
		DEC	valEveLeft + 2
@dec1:
		DEC	valEveLeft + 1
@dec0:
		DEC	valEveLeft

;	The byte LAST, because everything above uses .A and INC on
;	memory below does not.
		PHZ
		LDZ	#$00
		NOP
		LDA	(ptrEveSrc32), Z
		PLZ

		INC	ptrEveSrc32
		BNE	@done0
		INC	ptrEveSrc32 + 1
		BNE	@done0
		INC	ptrEveSrc32 + 2
		BNE	@done0
		INC	ptrEveSrc32 + 3

@done0:
		CLC
		RTS

@out0:
		SEC
		RTS
