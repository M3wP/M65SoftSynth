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
    VAL_DEV_NUMSVCE = 12;
    VAL_DEV_NUMDVCE = 4;

    VAL_DRUM_EMPTY  = $FF;

{   Eight characters of name, space padded, in both patch record types.
    The editor's name fields are capped at eight to match - see MaxLength in
    FrameInsDesignerVoice.lfm and FrameInsDesignerSample.lfm - so nothing is
    lost on a round trip through either file format. }
    VAL_META_LEN    = 8;

{   How much sample data goes in one record.

    The size field on the wire is sixteen bits, so no single record can
    carry more than 65,535 bytes however large the sample is.  A bigger one
    is split across consecutive page 1 records for the same patch, which the
    synth adds together rather than letting each replace the last.

    32K rather than the full 65,535 because a round number is easier to
    recognise in a hex dump, and nothing is gained by the last 32K. }
    VAL_INS_SPLIT   = $8000;

{   One place.  Shown in the title bar and in Help / About. }
    LIT_INS_VERSION = '0.00.76B';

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

function  DeviceClassCode(const AClass: TDeviceClass): Byte;
function  ChannelDevByte(const AEntry: TChannelEntry): Byte;
function  ChannelVoiByte(const AEntry: TChannelEntry): Byte;
function  NoteName(const ANote: Byte): string;

procedure ReadChannel(var AEntry: TChannelEntry; const ADev, AVoi: Byte);

procedure WriteMeta(var AData: TBytes; const AOffset: Integer;
        const AMeta: string);
function  ReadMeta(const AData: TBytes; const AOffset: Integer): string;


implementation

const
	VAL_BENO_VTYP = $10;
    VAL_BENO_STYP = $20;
    VAL_BENO_DTYP = $40;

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
    HRPulse:= 4;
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

end.

