unit InsDesignerTypes;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, Generics.Collections, Controls;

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

type
    TPatch = class(TObject)
    public
        Meta: string;
        Index: Byte;

        Dirty: Boolean;

        procedure WriteDataAdd(const AStream: TStream); virtual; abstract;
    end;

    TPatchBank = TList<TPatch>;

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

        procedure WriteDataAdd(const AStream: TStream); override;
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

        procedure WriteDataAdd(const AStream: TStream); override;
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

    	procedure WriteDataAdd(const AStream: TStream); override;
    end;

procedure EnableControls(const AEnable: Boolean; const AControls: array of TControl);

function  DeviceClassCode(const AClass: TDeviceClass): Byte;
function  ChannelDevByte(const AEntry: TChannelEntry): Byte;
function  ChannelVoiByte(const AEntry: TChannelEntry): Byte;
function  NoteName(const ANote: Byte): string;


implementation

const
	VAL_BENO_VTYP = $10;
    VAL_BENO_STYP = $20;
    VAL_BENO_DTYP = $40;

    LIT_NOTENAMES: array[0..11] of string =
            ('C ', 'C#', 'D ', 'D#', 'E ', 'F ',
             'F#', 'G ', 'G#', 'A ', 'A#', 'B ');


procedure EnableControls(const AEnable: Boolean;
    	const AControls: array of TControl);
    var
    i: Integer;

    begin
    for i:= 0 to High(AControls) do
    	AControls[i].Enabled:= AEnable;
	end;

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

{   Both M65D records, back to back.  They are always written together:
    the loader in src/rene.s reads exactly 32 and exactly 128 bytes and
    ignores the declared lengths, so a short record would desynchronise
    everything after it. }
procedure TDeviceMap.WriteDataAdd(const AStream: TStream);
    var
    i: Integer;
    dm: array[0..VAL_DEV_NUMNOTE - 1] of Byte;

    begin
    AStream.WriteByte(VAL_BENO_DTYP);
    AStream.WriteByte(0);
    AStream.WriteByte(0);
    AStream.WriteByte(0);
    AStream.WriteByte(VAL_DEV_NUMCHAN * 2);

    for i:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        AStream.WriteByte(ChannelDevByte(Channels[i]));
        AStream.WriteByte(ChannelVoiByte(Channels[i]));
        end;

    for i:= 0 to High(dm) do
        dm[i]:= VAL_DRUM_EMPTY;

    for i:= 0 to High(Drums) do
        if  Drums[i].Note <= High(dm) then
            dm[Drums[i].Note]:= Drums[i].Patch;

    AStream.WriteByte(VAL_BENO_DTYP);
    AStream.WriteByte(0);
    AStream.WriteByte(1);
    AStream.WriteByte(0);
    AStream.WriteByte(VAL_DEV_NUMNOTE and $FF);

    AStream.WriteBuffer(dm[0], Length(dm));
    end;

{ TSamplePatch }

constructor TSamplePatch.Create;
	begin
    Rate:= 44100;
    Depth:= msd8b;
    Signed:= True;
	end;

procedure TSamplePatch.WriteDataAdd(const AStream: TStream);
    var
    i: Integer;
    b: byte;
    ms: array[0..7] of AnsiChar;

    begin
    AStream.WriteByte(VAL_BENO_STYP);
    AStream.WriteByte(Index);
    AStream.WriteByte(0);
    AStream.WriteByte(0);
    AStream.WriteByte(16);

    for i:= 0 to High(ms) do
        if  Length(Meta) > i then
        	ms[i]:= AnsiChar(Meta[Low(string) + i])
        else
          	ms[i]:= ' ';

    AStream.WriteBuffer(ms[0], Length(ms));

    AStream.WriteByte(Key);
    AStream.WriteByte((Rate and $FF00) shr 8);
    AStream.WriteByte(Rate and $FF);

    b:= Ord(Depth);

    if  Signed then
        b:= b or $80;

    AStream.WriteByte(b);

    AStream.WriteByte((LoopStart and $FF00) shr 8);
    AStream.WriteByte(LoopStart and $FF);
    AStream.WriteByte((LoopLen and $FF00) shr 8);
    AStream.WriteByte(LoopLen and $FF);

    if  Length(Data) > 0 then
       	begin
        AStream.WriteByte(VAL_BENO_STYP);
        AStream.WriteByte(Index);
        AStream.WriteByte(1);
        AStream.WriteByte((Length(Data) and $FF00) shr 8);
        AStream.WriteByte(Length(Data) and $FF);

        AStream.WriteBuffer(Data[0], Length(Data));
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

procedure TVoicePatch.WriteDataAdd(const AStream: TStream);
    var
    i: Integer;
    ms: array[0..7] of AnsiChar;

    begin
    AStream.WriteByte(VAL_BENO_VTYP);
    AStream.WriteByte(Index);
    AStream.WriteByte(0);
    AStream.WriteByte(0);
    AStream.WriteByte(14);

    for i:= 0 to High(ms) do
        if  Length(Meta) > i then
        	ms[i]:= AnsiChar(Meta[Low(string) + i])
        else
          	ms[i]:= ' ';

    AStream.WriteBuffer(ms[0], Length(ms));

    AStream.WriteByte(Attack);
    AStream.WriteByte(Decay);
    AStream.WriteByte(Sustain);
    AStream.WriteByte(Release);
    AStream.WriteByte(HRType);
    AStream.WriteByte(HRPulse);

	if  Length(WaveTable) > 0 then
        begin
        AStream.WriteByte(VAL_BENO_VTYP);
        AStream.WriteByte(Index);
        AStream.WriteByte(1);
        AStream.WriteByte(((Length(WaveTable) * 2) and $FF00) shr 8);
        AStream.WriteByte((Length(WaveTable) * 2) and $FF);

        for i:= 0 to High(WaveTable) do
            begin
            AStream.WriteByte(WaveTable[i].Left);
            AStream.WriteByte(WaveTable[i].Right);
            end;
        end;

    if  Length(PulseTable) > 0 then
        begin
        AStream.WriteByte(VAL_BENO_VTYP);
        AStream.WriteByte(Index);
        AStream.WriteByte(2);
        AStream.WriteByte(((Length(PulseTable) * 2) and $FF00) shr 8);
        AStream.WriteByte((Length(PulseTable) * 2) and $FF);

        for i:= 0 to High(PulseTable) do
            begin
            AStream.WriteByte(PulseTable[i].Left);
            AStream.WriteByte(PulseTable[i].Right);
            end;
        end;
	end;

end.

