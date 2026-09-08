unit InsDesignerTypes;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, Generics.Collections;

const
{   The M65D channel map's device byte, a class in the high nibble and an
    instance in the low.  Held here rather than in the frame because the
    writer and the editor both have to agree with src/benito.s. }
    DEV_NONE = $00;
    DEV_SID  = $10;
    DEV_DAC  = $20;
    DEV_OPL  = $30;

{   The voicing byte's flags.  POLY says the voice field is the FIRST
    voice and the channel spreads from it; PERKEY says the key selects
    the patch; WIDE lets a POLY spread cross SID chips. }
    FLG_POLY = $80;
    FLG_PKEY = $40;
    FLG_WIDE = $20;

    VAL_DEV_NUMCHAN = 16;
    VAL_DEV_NUMNOTE = 128;

{   The $50 chip global record - four bytes with one used, and EXACT.
    _scottSet NAKs any other size, and Rene's walk over M65D has no
    length to skip by, so a short one misaligns every record after it. }
    VAL_DEV_GLBLEN  = 4;

{   Its flag byte.  NOWSE reads backwards on purpose: waveform select is
    normally ON and the flag exists only to turn it off deliberately, so
    zero - which is what every bank without this record has - has to mean
    the ordinary state. }
    VAL_GLB_NOWSE   = $01;
    VAL_GLB_NOTESEL = $02;
    VAL_GLB_AMDEP   = $04;
    VAL_GLB_VIBDEP  = $08;
    VAL_DEV_NUMSVCE = 12;
    VAL_DEV_NUMDVCE = 4;

    VAL_DRUM_EMPTY  = $FF;

{   Eight characters of name, space padded, in both patch record types.
    The editor's name fields are capped at eight to match - see MaxLength in
    FrameInsDesignerVoice.lfm and FrameInsDesignerSample.lfm - so nothing is
    lost on a round trip through either file format. }
    VAL_META_LEN    = 8;

{   The whole of an OPL patch's page 0, meta INCLUDED - eight of name
    and sixteen of parameters.

    A fixed size, and the one number in this unit that must not be got
    wrong quietly.  benitoAcceptPBPage in src/benito.s compares the
    arriving length against .sizeof(BEN_OPCH_CORE) and DROPS the record
    on a mismatch, without a word - so a patch written one byte short
    simply never sounds and nothing anywhere says why. }
    VAL_FMV_CORELEN = 24;

{   Thirty two OPL patches, because _benitoNotePatch masks the program
    number with #$1F on its way into idxBenOPc0.  Voice patches are
    masked $3F and samples $1F; the three are not interchangeable and
    an editor that offers 64 here would be offering patches the engine
    folds back onto the first 32. }
    VAL_FMV_NUMPTCH = 32;

{   How much sample data goes in one record.

    The size field on the wire is sixteen bits, so no single record can
    carry more than 65,535 bytes however large the sample is.  A bigger one
    is split across consecutive page 1 records for the same patch, which the
    synth adds together rather than letting each replace the last.

    32K rather than the full 65,535 because a round number is easier to
    recognise in a hex dump, and nothing is gained by the last 32K. }
    VAL_INS_SPLIT   = $8000;

{   One place.  Shown in the title bar and in Help / About. }
    LIT_INS_VERSION = '0.02.00B';

type
    EInsFormat = class(Exception);

{   One M65B or M65D record: a type, an index, a page and its payload.

    The frame on the wire - type, index, page, size big endian, then the
    bytes - is IDENTICAL in an .mma chunk and in a .syx stream.  Only the
    wrapper differs.  So the model works in records and never learns which
    container they came from, which is what makes a second file format cost
    almost nothing. }
    TInsRecord = class(TObject)
    public
        RType,
        Index,
        Page: Byte;
        Data: TBytes;

        constructor Create(const ARType, AIndex, APage: Byte;
                const ASize: Integer);

        function  Clone: TInsRecord;
    end;

{   A named descendant, not a bare alias.

    An alias to a generic is re-specialised in every unit that mentions it,
    and on a partial rebuild - a .lfm edited without its .pas, say - the
    unit holding the body does not get recompiled and the specialisation's
    symbols go missing at link time.  Declaring a real class instantiates it
    once, here, under a name of its own. }
    TInsRecordList = class(TObjectList<TInsRecord>);

    TPatch = class(TObject)
    public
        Meta: string;
        Index: Byte;

        Dirty: Boolean;

{       Out and back.  Declared next to each other on purpose: every field
        that leaves through the first has to return through the second, and
        a reader written somewhere else is a reader that quietly stops
        agreeing with its writer.

        ReadRecord returns False for a page it does not know, which is not
        an error - it is how a record meant for something else, or written
        by a later version, gets carried rather than dropped. }
        procedure AddRecords(const AList: TInsRecordList); virtual; abstract;
        function  ReadRecord(const ARec: TInsRecord): Boolean; virtual;
                abstract;
    end;

    TPatchBank = class(TList<TPatch>);

    PWaveEntry = ^TWaveEntry;
    TWaveEntry = record
    	Left,
        Right: Byte;
    end;

    PPulseEntry = ^TPulseEntry;
    TPulseEntry = record
        Left,
        Right: Byte;
    end;

    { TVoicePatch }

	TVoicePatch = class(TPatch)
	public
        Attack,
        Decay,
        Sustain,
        Release: Byte;
        HRType: Byte;
        HRPulse: Byte;
        WaveTable: array of TWaveEntry;
        PulseTable: array of TPulseEntry;

        constructor Create;

        procedure AddRecords(const AList: TInsRecordList); override;
        function  ReadRecord(const ARec: TInsRecord): Boolean;
                override;
    end;

    TVoicePatchClass = class of TVoicePatch;

    TSampleDepth = (msd4bLo, msd4bHi, msd8b, msd16b);

    TDeviceClass = (mdcNone, mdcSID, mdcDAC, mdcOPL);

    { A single MIDI channel's routing.  Kept as fields rather than the two
      packed bytes the chunk carries - the whole point of the tool is that
      nobody has to think in nibbles. }
    TChannelEntry = record
        DevClass: TDeviceClass;
        Instance: Byte;                 // SID 0..3, else 0
        Voice: Byte;                    // 0..15 within that device
        Poly,
        PerKey,
        Wide: Boolean;
    end;

    { One assigned drum key.  The map is 128 bytes on the wire but almost
      all of it is empty, so it is held sparse and expanded on write. }
    TDrumEntry = record
        Note: Byte;                     // 0..127
        Patch: Byte;
    end;

    { TDeviceMap }

    TDeviceMap = class(TPatch)
    public
        Channels: array[0..VAL_DEV_NUMCHAN - 1] of TChannelEntry;
        Drums: array of TDrumEntry;

{       The $50 record, which shares the M65D chunk with the map above.

        HasChip remembers that the file HAD one, separately from whether
        anything in it is set - so a record that arrived holding nothing
        is still written back, and a file that never had one does not
        grow a record it does not need. }
        ChipFlags: Byte;
        ChipSpare: array[0..VAL_DEV_GLBLEN - 2] of Byte;
        HasChip: Boolean;

        constructor Create;

        procedure Reset;

        function  IndexOfNote(const ANote: Byte): Integer;
        function  SetNote(const ANote, APatch: Byte): Integer;
        procedure DeleteNote(const ANote: Byte);

        procedure AddRecords(const AList: TInsRecordList); override;
        function  ReadRecord(const ARec: TInsRecord): Boolean;
                override;
    end;

    { TSamplePatch }

 	TSamplePatch = class(TPatch)
    public
        Key: Byte;
        Rate: Word;
        Depth: TSampleDepth;
        Signed: Boolean;
        LoopStart: Word;
        LoopLen: Word;

        Data: array of Byte;

    	constructor Create;

        procedure AddRecords(const AList: TInsRecordList); override;
        function  ReadRecord(const ARec: TInsRecord): Boolean;
                override;
    end;

{   The OPL's six roles.  0 is melodic; 1 to 5 are the rhythm mode
    percussion voices.

    Numbered as the driver has them and deliberately NOT renumbered -
    valHrbRBit, valHrbRChn and valHrbROp in src/herbie.s are three
    six entry tables indexed by this byte directly, so the order here
    is not a naming choice. }
    TFMRole = (morMelodic, morBD, morSD, morTOM, morTC, morHH);

{   One FM operator, as fields rather than as the five packed registers
    the record carries.  Same reasoning as TChannelEntry above.

    THREE OF THESE INVERT AGAINST THE SID, and every one of them still
    assembles and still makes a sound when it is wrong, which is what
    makes them worth a comment rather than a lookup:

      Attack, Decay and Release are RATES, and 15 is FASTEST.  The SID's
      nibbles are also 0..15 and there a higher number is LONGER.

      Sustain is an ATTENUATION, and 0 is LOUDEST.  The SID's sustain is
      a level with $F loudest.  It also shares its byte with Release.

      Level is an attenuation too - 0 loudest, 63 silent, 0.75dB a step.

    And two have no SID equivalent at all.  Sustaining clear means the
    note keeps decaying to silence WHILE IT IS HELD; KSR shortens the
    envelope higher up the keyboard. }
    PFMOper = ^TFMOper;
    TFMOper = record
        Mult: Byte;             //  0..15   $20 bits 3-0, 0 means x0.5
        KSR,                    //          $20 bit 4
        Sustaining,             //          $20 bit 5, EG-type
        Vibrato,                //          $20 bit 6
        Tremolo: Boolean;       //          $20 bit 7, AM

        KSL: Byte;              //  0..3    $40 bits 7-6
        Level: Byte;            //  0..63   $40 bits 5-0, 0 loudest

        Attack,                 //  0..15   $60 bits 7-4, 15 fastest
        Decay,                  //  0..15   $60 bits 3-0
        Sustain,                //  0..15   $80 bits 7-4, 0 loudest
        Release: Byte;          //  0..15   $80 bits 3-0

        Wave: Byte;             //  0..3    $E0 bits 1-0

{       $E0 bits 7-2, carried back out exactly as they came in.
        mkbank.py never sets them and this build has no use for them,
        but sbiimport.py reads $E0 raw and OPL3 widens the field.  A
        byte is a cheap price for opening somebody's bank not being a
        way of altering it. }
        WaveSpare: Byte;
    end;

    { TFMVocPatch }

    TFMVocPatch = class(TPatch)
    public
        FixedNote: Byte;        //  +8,  $00 means play the key given
        FineTune: ShortInt;     //  +9,  256ths of a semitone

        Feedback: Byte;         //  0..7,  +10 bits 3-1
        Additive: Boolean;      //         +10 bit 0, CNT

        Role: TFMRole;          //  +21
        Transpose: ShortInt;    //  +22, semitones
        Reserved: Byte;         //  +23, carried through unchanged

        Modulator,
        Carrier: TFMOper;

        constructor Create;

        procedure AddRecords(const AList: TInsRecordList); override;
        function  ReadRecord(const ARec: TInsRecord): Boolean;
                override;
    end;

function  DeviceClassCode(const AClass: TDeviceClass): Byte;
function  ChannelDevByte(const AEntry: TChannelEntry): Byte;
function  ChannelVoiByte(const AEntry: TChannelEntry): Byte;
function  NoteName(const ANote: Byte): string;

procedure ReadChannel(var AEntry: TChannelEntry; const ADev, AVoi: Byte);

procedure WriteMeta(var AData: TBytes; const AOffset: Integer;
        const AMeta: string);
function  ReadMeta(const AData: TBytes; const AOffset: Integer): string;

procedure WriteOper(var AData: TBytes; const AOffset: Integer;
        const AOp: TFMOper);
procedure ReadOper(var AOp: TFMOper; const AData: TBytes;
        const AOffset: Integer);


implementation

const
	VAL_BENO_VTYP = $10;
    VAL_BENO_STYP = $20;
    VAL_BENO_OTYP = $30;
    VAL_BENO_DTYP = $40;
    VAL_BENO_GTYP = $50;

    LIT_NOTENAMES: array[0..11] of string =
            ('C ', 'C#', 'D ', 'D#', 'E ', 'F ',
             'F#', 'G ', 'G#', 'A ', 'A#', 'B ');


function DeviceClassCode(const AClass: TDeviceClass): Byte;
    begin
    case AClass of
        mdcSID: Result:= DEV_SID;
        mdcDAC: Result:= DEV_DAC;
        mdcOPL: Result:= DEV_OPL;
        else    Result:= DEV_NONE;
        end;
    end;

{   Byte 0 of a channel map entry.  Only a SID carries an instance - the
    DAC and the OPL are one chip each, so their low nibble is zero. }
function ChannelDevByte(const AEntry: TChannelEntry): Byte;
    begin
    Result:= DeviceClassCode(AEntry.DevClass);

    if  AEntry.DevClass = mdcSID then
        Result:= Result or (AEntry.Instance and $0F);
    end;

{   Byte 1 - the flags and the voice within the device. }
function ChannelVoiByte(const AEntry: TChannelEntry): Byte;
    begin
    Result:= AEntry.Voice and $0F;

    if  AEntry.Poly then
        Result:= Result or FLG_POLY;

    if  AEntry.PerKey then
        Result:= Result or FLG_PKEY;

    if  AEntry.Wide then
        Result:= Result or FLG_WIDE;
    end;

{   MIDI note 60 is C4 here, which is the convention the synth's own note
    table uses - it runs C-1 to A#7. }
function NoteName(const ANote: Byte): string;
    begin
    Result:= LIT_NOTENAMES[ANote mod 12] + IntToStr((ANote div 12) - 1);
    end;

{   The inverse of ChannelDevByte and ChannelVoiByte, and kept beside them
    so the packing cannot be changed in one direction only. }
procedure ReadChannel(var AEntry: TChannelEntry; const ADev, AVoi: Byte);
    begin
    case ADev and $F0 of
        DEV_SID: AEntry.DevClass:= mdcSID;
        DEV_DAC: AEntry.DevClass:= mdcDAC;
        DEV_OPL: AEntry.DevClass:= mdcOPL;
        else     AEntry.DevClass:= mdcNone;
        end;

{   Only a SID carries an instance.  The DAC and the OPL are one chip each,
    so a stray low nibble on those is discarded rather than believed. }
    if  AEntry.DevClass = mdcSID then
        AEntry.Instance:= ADev and $0F
    else
        AEntry.Instance:= 0;

    AEntry.Voice:= AVoi and $0F;

    AEntry.Poly:= (AVoi and FLG_POLY) <> 0;
    AEntry.PerKey:= (AVoi and FLG_PKEY) <> 0;
    AEntry.Wide:= (AVoi and FLG_WIDE) <> 0;
    end;

procedure WriteMeta(var AData: TBytes; const AOffset: Integer;
        const AMeta: string);
    var
    i: Integer;

    begin
    for i:= 0 to VAL_META_LEN - 1 do
        if  Length(AMeta) > i then
            AData[AOffset + i]:= Byte(AnsiChar(AMeta[Low(string) + i]))
        else
            AData[AOffset + i]:= Byte(' ');
    end;

function ReadMeta(const AData: TBytes; const AOffset: Integer): string;
    var
    i: Integer;

    begin
    Result:= '';

    for i:= 0 to VAL_META_LEN - 1 do
        Result:= Result + Char(AData[AOffset + i]);

    Result:= TrimRight(Result);
    end;

{ TInsRecord }

constructor TInsRecord.Create(const ARType, AIndex, APage: Byte;
        const ASize: Integer);
    begin
{   The size field on the wire is sixteen bits.  Silently writing the low
    half of a larger number is how you get a record that reads back as
    plausible garbage, so it is refused here instead. }
    if  (ASize < 0)
    or  (ASize > $FFFF) then
        raise EInsFormat.CreateFmt(
                'record %.2x/%d/%d is %d bytes and the size field is 16 bit',
                [ARType, AIndex, APage, ASize]);

    RType:= ARType;
    Index:= AIndex;
    Page:= APage;

    SetLength(Data, ASize);

    if  ASize > 0 then
        FillChar(Data[0], ASize, 0);
    end;

function TInsRecord.Clone: TInsRecord;
    begin
    Result:= TInsRecord.Create(RType, Index, Page, Length(Data));

    if  Length(Data) > 0 then
        Move(Data[0], Result.Data[0], Length(Data));
    end;

{ TDeviceMap }

constructor TDeviceMap.Create;
    begin
    Meta:= 'Mapping';
    Reset;
    end;

{   The mapping the synth powers up with, mirroring benitoResetChanMap in
    src/benito.s: channels 0-11 are the twelve SID voices in order, 12-15
    the four audio DMA channels, everything MONO and SINGLE.

    The drum map is emptied at the same time and by the same call, which
    is the whole reason the two live on one object - a channel marked
    PERKEY reads the drum map, so the two must never disagree about what
    "default" means. }
procedure TDeviceMap.Reset;
    var
    i: Integer;

    begin
    for i:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        Channels[i].Poly:= False;
        Channels[i].PerKey:= False;
        Channels[i].Wide:= False;
        Channels[i].Instance:= 0;

        if  i < VAL_DEV_NUMSVCE then
            begin
            Channels[i].DevClass:= mdcSID;
            Channels[i].Instance:= i div 3;
            Channels[i].Voice:= i mod 3;
            end
        else
            begin
            Channels[i].DevClass:= mdcDAC;
            Channels[i].Voice:= i - VAL_DEV_NUMSVCE;
            end;
        end;

    SetLength(Drums, 0);
    end;

function TDeviceMap.IndexOfNote(const ANote: Byte): Integer;
    var
    i: Integer;

    begin
    for i:= 0 to High(Drums) do
        if  Drums[i].Note = ANote then
            begin
            Result:= i;
            Exit;
            end;

    Result:= -1;
    end;

{   Assign a key, keeping the list sorted by note so the editor never has
    to.  Returns the index the entry ended up at. }
function TDeviceMap.SetNote(const ANote, APatch: Byte): Integer;
    var
    i, j: Integer;

    begin
    Result:= IndexOfNote(ANote);

    if  Result >= 0 then
        begin
        Drums[Result].Patch:= APatch;
        Exit;
        end;

    i:= 0;
    while (i <= High(Drums)) and (Drums[i].Note < ANote) do
        Inc(i);

    SetLength(Drums, Length(Drums) + 1);

    for j:= High(Drums) downto i + 1 do
        Drums[j]:= Drums[j - 1];

    Drums[i].Note:= ANote;
    Drums[i].Patch:= APatch;

    Result:= i;
    end;

procedure TDeviceMap.DeleteNote(const ANote: Byte);
    var
    i, j: Integer;

    begin
    i:= IndexOfNote(ANote);

    if  i < 0 then
        Exit;

    for j:= i to High(Drums) - 1 do
        Drums[j]:= Drums[j + 1];

    SetLength(Drums, Length(Drums) - 1);
    end;

{   Both M65D records, always together.  The loader in src/rene.s reads
    exactly 32 and exactly 128 bytes and ignores the declared lengths, so a
    short record would desynchronise everything after it. }
procedure TDeviceMap.AddRecords(const AList: TInsRecordList);
    var
    i: Integer;
    r: TInsRecord;

    begin
{   The chip settings, ahead of the channel map.  The map is what brings
    rhythm mode up, and although herbieGlobals is a read-modify-write on
    the $BD shadow and does not actually care which order they arrive in,
    somebody reading the file should not have to know that.

    Written only when there is something to say - the file arrived with
    one, or a setting has since been turned on.  A record appearing from
    nowhere breaks open-and-save, which is the rule the drum page below
    follows for the same reason. }
    if  HasChip
    or  (ChipFlags <> 0) then
        begin
        r:= TInsRecord.Create(VAL_BENO_GTYP, 0, 0, VAL_DEV_GLBLEN);

        r.Data[0]:= ChipFlags;

        for i:= 0 to High(ChipSpare) do
            r.Data[i + 1]:= ChipSpare[i];

        AList.Add(r);
        end;

    r:= TInsRecord.Create(VAL_BENO_DTYP, 0, 0, VAL_DEV_NUMCHAN * 2);

    for i:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        r.Data[i * 2]:= ChannelDevByte(Channels[i]);
        r.Data[i * 2 + 1]:= ChannelVoiByte(Channels[i]);
        end;

    AList.Add(r);

{   No drums, no record.  Every other tool in the project omits it - see
    test/pulse1.mma, which has a page 0 and nothing else - and the engine
    empties the drum map in resetPatches regardless, so an all-$FF page says
    exactly what saying nothing says.

    It matters because a file has to survive being opened and saved
    unchanged, and a record that appears from nowhere breaks that.

    The one case this gives up is an EDIT BEGIN that means "and now there
    are no drums", which would need the empty page sent explicitly.  Nothing
    builds that transaction yet; when something does, it wants a flag here
    rather than a change of rule.

    When it IS written, all 128 bytes go: the map is held sparse and
    expanded here, and the loader in src/rene.s counts bytes rather than
    trusting the declared length. }
    if  Length(Drums) > 0 then
        begin
        r:= TInsRecord.Create(VAL_BENO_DTYP, 0, 1, VAL_DEV_NUMNOTE);

        for i:= 0 to VAL_DEV_NUMNOTE - 1 do
            r.Data[i]:= VAL_DRUM_EMPTY;

        for i:= 0 to High(Drums) do
            if  Drums[i].Note < VAL_DEV_NUMNOTE then
                r.Data[Drums[i].Note]:= Drums[i].Patch;

        AList.Add(r);
        end;
    end;

function TDeviceMap.ReadRecord(const ARec: TInsRecord): Boolean;
    var
    i: Integer;

    begin
    Result:= True;

{   The settings record first, because it is the one that is told apart
    by its TYPE rather than by its page.  Everything below is $40.

    Exact size, and it raises rather than returning False: _scottSet NAKs
    a record of any other length and Delia then sits NOT READY, so the
    tool has to be the one that notices.  Returning False would be worse
    than useless here - the record would be carried through as unknown
    AND the fields would keep whatever they held. }
    if  ARec.RType = VAL_BENO_GTYP then
        begin
        if  ARec.Page <> 0 then
            begin
            Result:= False;
            Exit;
            end;

        if  Length(ARec.Data) <> VAL_DEV_GLBLEN then
            raise EInsFormat.CreateFmt(
                    'chip settings record is %d bytes and must be %d - '
                    + 'the engine refuses any other size',
                    [Length(ARec.Data), VAL_DEV_GLBLEN]);

        ChipFlags:= ARec.Data[0];

        for i:= 0 to High(ChipSpare) do
            ChipSpare[i]:= ARec.Data[i + 1];

        HasChip:= True;
        Exit;
        end;

    case ARec.Page of
        0:  begin
            if  Length(ARec.Data) < VAL_DEV_NUMCHAN * 2 then
                raise EInsFormat.CreateFmt(
                        'channel map is %d bytes, not %d',
                        [Length(ARec.Data), VAL_DEV_NUMCHAN * 2]);

            for i:= 0 to VAL_DEV_NUMCHAN - 1 do
                ReadChannel(Channels[i], ARec.Data[i * 2],
                        ARec.Data[i * 2 + 1]);
            end;

        1:  begin
            if  Length(ARec.Data) < VAL_DEV_NUMNOTE then
                raise EInsFormat.CreateFmt(
                        'drum map is %d bytes, not %d',
                        [Length(ARec.Data), VAL_DEV_NUMNOTE]);

            SetLength(Drums, 0);

            for i:= 0 to VAL_DEV_NUMNOTE - 1 do
                if  ARec.Data[i] <> VAL_DRUM_EMPTY then
                    SetNote(i, ARec.Data[i]);
            end;

        else
            Result:= False;
        end;
    end;

{ TSamplePatch }

constructor TSamplePatch.Create;
	begin
    Rate:= 44100;
    Depth:= msd8b;
    Signed:= True;
	end;

procedure TSamplePatch.AddRecords(const AList: TInsRecordList);
    var
    r: TInsRecord;
    o, n: Integer;

    begin
    r:= TInsRecord.Create(VAL_BENO_STYP, Index, 0, 16);

    WriteMeta(r.Data, 0, Meta);

    r.Data[8]:= Key;
    r.Data[9]:= (Rate and $FF00) shr 8;
    r.Data[10]:= Rate and $FF;

    r.Data[11]:= Ord(Depth);

    if  Signed then
        r.Data[11]:= r.Data[11] or $80;

    r.Data[12]:= (LoopStart and $FF00) shr 8;
    r.Data[13]:= LoopStart and $FF;
    r.Data[14]:= (LoopLen and $FF00) shr 8;
    r.Data[15]:= LoopLen and $FF;

    AList.Add(r);

{   Split across as many records as it takes.  One record cannot hold more
    than the sixteen bit size field allows, and a sample can. }
    o:= 0;

    while o < Length(Data) do
        begin
        n:= Length(Data) - o;

        if  n > VAL_INS_SPLIT then
            n:= VAL_INS_SPLIT;

        r:= TInsRecord.Create(VAL_BENO_STYP, Index, 1, n);

        Move(Data[o], r.Data[0], n);

        AList.Add(r);

        Inc(o, n);
        end;
    end;

function TSamplePatch.ReadRecord(const ARec: TInsRecord): Boolean;
    var
    o: Integer;

    begin
    Result:= True;

    case ARec.Page of
        0:  begin
            if  Length(ARec.Data) < 16 then
                raise EInsFormat.CreateFmt(
                        'sample patch core is %d bytes, not 16',
                        [Length(ARec.Data)]);

            Meta:= ReadMeta(ARec.Data, 0);

            Key:= ARec.Data[8];
            Rate:= (ARec.Data[9] shl 8) or ARec.Data[10];

            Depth:= TSampleDepth(ARec.Data[11] and $03);
            Signed:= (ARec.Data[11] and $80) <> 0;

            LoopStart:= (ARec.Data[12] shl 8) or ARec.Data[13];
            LoopLen:= (ARec.Data[14] shl 8) or ARec.Data[15];

{           A core record starts the sample afresh.  Data records APPEND
            now, so without this a second read would add to whatever the
            first one left behind. }
            SetLength(Data, 0);
            end;

        1:  begin
{           Append rather than replace.  A sample larger than the sixteen
            bit size field arrives as several of these and they have to add
            up - see VAL_INS_SPLIT. }
            o:= Length(Data);

            SetLength(Data, o + Length(ARec.Data));

            if  Length(ARec.Data) > 0 then
                Move(ARec.Data[0], Data[o], Length(ARec.Data));
            end;

        else
            Result:= False;
        end;
    end;

{ TVoicePatch }

constructor TVoicePatch.Create;
	begin
    Attack:= 8;
    Decay:= 8;
    Sustain:= 8;
    Release:= 8;
    HRType:= 0;

{   0, a square.  It was 4, from when nothing read this field - and 4's
    low nibble is now a reserved note-on width, which the engine takes
    as a square only because reserved values fall that way. }
    HRPulse:= 0;
	end;

procedure TVoicePatch.AddRecords(const AList: TInsRecordList);
    var
    i: Integer;
    r: TInsRecord;

    begin
    r:= TInsRecord.Create(VAL_BENO_VTYP, Index, 0, 14);

    WriteMeta(r.Data, 0, Meta);

    r.Data[8]:= Attack;
    r.Data[9]:= Decay;
    r.Data[10]:= Sustain;
    r.Data[11]:= Release;
    r.Data[12]:= HRType;
    r.Data[13]:= HRPulse;

    AList.Add(r);

{   An absent table is an absent RECORD, not an empty one.  A patch with no
    wave table plays $21 with ADSR 8/8/8/8 in the engine's own defaults, and
    writing a zero length page would say something different. }
    if  Length(WaveTable) > 0 then
        begin
        r:= TInsRecord.Create(VAL_BENO_VTYP, Index, 1,
                Length(WaveTable) * 2);

        for i:= 0 to High(WaveTable) do
            begin
            r.Data[i * 2]:= WaveTable[i].Left;
            r.Data[i * 2 + 1]:= WaveTable[i].Right;
            end;

        AList.Add(r);
        end;

    if  Length(PulseTable) > 0 then
        begin
        r:= TInsRecord.Create(VAL_BENO_VTYP, Index, 2,
                Length(PulseTable) * 2);

        for i:= 0 to High(PulseTable) do
            begin
            r.Data[i * 2]:= PulseTable[i].Left;
            r.Data[i * 2 + 1]:= PulseTable[i].Right;
            end;

        AList.Add(r);
        end;
    end;

function TVoicePatch.ReadRecord(const ARec: TInsRecord): Boolean;
    var
    i, n: Integer;

    begin
    Result:= True;

    case ARec.Page of
        0:  begin
            if  Length(ARec.Data) < 14 then
                raise EInsFormat.CreateFmt(
                        'voice patch core is %d bytes, not 14',
                        [Length(ARec.Data)]);

            Meta:= ReadMeta(ARec.Data, 0);

            Attack:= ARec.Data[8];
            Decay:= ARec.Data[9];
            Sustain:= ARec.Data[10];
            Release:= ARec.Data[11];
            HRType:= ARec.Data[12];
            HRPulse:= ARec.Data[13];
            end;

        1:  begin
            n:= Length(ARec.Data) div 2;
            SetLength(WaveTable, n);

            for i:= 0 to n - 1 do
                begin
                WaveTable[i].Left:= ARec.Data[i * 2];
                WaveTable[i].Right:= ARec.Data[i * 2 + 1];
                end;
            end;

        2:  begin
            n:= Length(ARec.Data) div 2;
            SetLength(PulseTable, n);

            for i:= 0 to n - 1 do
                begin
                PulseTable[i].Left:= ARec.Data[i * 2];
                PulseTable[i].Right:= ARec.Data[i * 2 + 1];
                end;
            end;

        else
            Result:= False;
        end;
    end;

{ TFMVocPatch }

{   An operator out to its five registers, in the $20 $40 $60 $80 $E0
    order the record uses.

    That is NOT the order an SBI stores them in - SBI interleaves the
    two operators, and tools/sbiimport.py de-interleaves on the way in
    so that nothing downstream ever sees the interleaved form.

    Written next to ReadOper for the same reason ChannelDevByte sits
    next to ReadChannel: a packing changed in one direction only is a
    file that reads back as something else. }
procedure WriteOper(var AData: TBytes; const AOffset: Integer;
        const AOp: TFMOper);
    var
    b: Byte;

    begin
    b:= AOp.Mult and $0F;

    if  AOp.KSR then
        b:= b or $10;

    if  AOp.Sustaining then
        b:= b or $20;

    if  AOp.Vibrato then
        b:= b or $40;

    if  AOp.Tremolo then
        b:= b or $80;

    AData[AOffset]:= b;

    AData[AOffset + 1]:= ((AOp.KSL and $03) shl 6)
            or (AOp.Level and $3F);
    AData[AOffset + 2]:= ((AOp.Attack and $0F) shl 4)
            or (AOp.Decay and $0F);
    AData[AOffset + 3]:= ((AOp.Sustain and $0F) shl 4)
            or (AOp.Release and $0F);

{   The spare bits go back exactly as they arrived - see WaveSpare. }
    AData[AOffset + 4]:= (AOp.WaveSpare and $FC) or (AOp.Wave and $03);
    end;

procedure ReadOper(var AOp: TFMOper; const AData: TBytes;
        const AOffset: Integer);
    var
    b: Byte;

    begin
    b:= AData[AOffset];

    AOp.Mult:= b and $0F;
    AOp.KSR:= (b and $10) <> 0;
    AOp.Sustaining:= (b and $20) <> 0;
    AOp.Vibrato:= (b and $40) <> 0;
    AOp.Tremolo:= (b and $80) <> 0;

    b:= AData[AOffset + 1];
    AOp.KSL:= (b shr 6) and $03;
    AOp.Level:= b and $3F;

    b:= AData[AOffset + 2];
    AOp.Attack:= (b shr 4) and $0F;
    AOp.Decay:= b and $0F;

    b:= AData[AOffset + 3];
    AOp.Sustain:= (b shr 4) and $0F;
    AOp.Release:= b and $0F;

    b:= AData[AOffset + 4];
    AOp.Wave:= b and $03;
    AOp.WaveSpare:= b and $FC;
    end;

{   A new patch, close to the defaults op() carries in tools/mkoplkit.py
    so that one built by hand here is comparable with one built by
    script there - mult 1, attack 15, decay 8, release 8, and the rest
    clear.

    Two deliberate departures, both because the alternative reads as a
    broken tool rather than as a flat patch:

      Sustaining is SET on both operators.  Clear means percussive, and
      a percussive patch keeps decaying to silence while the key is
      still down - so the first note anybody played would fade out
      under their finger.

      The modulator's Level is 24, about -18dB, rather than 0.  At 0
      with Additive clear the modulation index is at maximum and a new
      patch screams. }
constructor TFMVocPatch.Create;
    begin
    Role:= morMelodic;

    Modulator.Mult:= 1;
    Modulator.Sustaining:= True;
    Modulator.Level:= 24;
    Modulator.Attack:= 15;
    Modulator.Decay:= 8;
    Modulator.Release:= 8;

{   The carrier is the same envelope at full level.  Copied rather than
    written out twice, so the two cannot drift apart as the defaults
    are tuned. }
    Carrier:= Modulator;
    Carrier.Level:= 0;
    end;

{   One record, one page.  Unlike a voice patch there is no table to
    follow it, and unlike a sample there is nothing large enough to
    split.

    The length comes from VAL_FMV_CORELEN and not from counting the
    stores below - see the constant for what the engine does with a
    record of the wrong size, which is to drop it without a word. }
procedure TFMVocPatch.AddRecords(const AList: TInsRecordList);
    var
    r: TInsRecord;
    b: Byte;

    begin
    r:= TInsRecord.Create(VAL_BENO_OTYP, Index, 0, VAL_FMV_CORELEN);

    WriteMeta(r.Data, 0, Meta);

    r.Data[8]:= FixedNote and $7F;
    r.Data[9]:= Byte(FineTune);

{   The LOW NIBBLE of $C0 and nothing else.  The high nibble is OPL3's
    output enables, which this core ties off, and the driver ORs $F0
    back on for itself - so writing anything there would be writing a
    number nobody reads. }
    b:= (Feedback and $07) shl 1;

    if  Additive then
        b:= b or $01;

    r.Data[10]:= b;

    WriteOper(r.Data, 11, Modulator);
    WriteOper(r.Data, 16, Carrier);

    r.Data[21]:= Ord(Role);
    r.Data[22]:= Byte(Transpose);
    r.Data[23]:= Reserved;

    AList.Add(r);
    end;

function TFMVocPatch.ReadRecord(const ARec: TInsRecord): Boolean;
    begin
    Result:= True;

    case ARec.Page of
        0:  begin
{           EXACTLY, and not at least.  benitoAcceptPBPage compares
            against .sizeof(BEN_OPCH_CORE) and drops anything else in
            silence, so a record one byte long or one byte over is a
            patch that will never sound - and reading the first 24 of a
            25 byte record would quietly rewrite the file as though it
            had been right all along.

            test/opl1.mma carries such a record on purpose; see
            opl_fixture in tools/scottcheck.py. }
            if  Length(ARec.Data) <> VAL_FMV_CORELEN then
                raise EInsFormat.CreateFmt(
                        'FM patch %d core is %d bytes and must be %d - '
                        + 'the engine drops any other size',
                        [ARec.Index + 1, Length(ARec.Data),
                         VAL_FMV_CORELEN]);

            Meta:= ReadMeta(ARec.Data, 0);

            FixedNote:= ARec.Data[8] and $7F;
            FineTune:= ShortInt(ARec.Data[9]);

            Feedback:= (ARec.Data[10] shr 1) and $07;
            Additive:= (ARec.Data[10] and $01) <> 0;

            ReadOper(Modulator, ARec.Data, 11);
            ReadOper(Carrier, ARec.Data, 16);

{           A role above HH would index valHrbRBit and its two
            companions off the end of a six entry table.  The engine
            refuses it outright - CMP #$06 / BCS @drop - so a patch
            carrying one is already silent on the machine, and this is
            the only place anybody gets told about it. }
            if  ARec.Data[21] > Ord(morHH) then
                raise EInsFormat.CreateFmt(
                        'FM patch %d has role %d and there are only %d',
                        [Index + 1, ARec.Data[21], Ord(morHH) + 1]);

            Role:= TFMRole(ARec.Data[21]);
            Transpose:= ShortInt(ARec.Data[22]);
            Reserved:= ARec.Data[23];
            end;

        else
            Result:= False;
        end;
    end;

end.

