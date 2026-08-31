unit InsDesignerTypes;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, Generics.Collections, Controls;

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


implementation

const
	VAL_BENO_VTYP = $10;
    VAL_BENO_STYP = $20;


procedure EnableControls(const AEnable: Boolean;
    	const AControls: array of TControl);
    var
    i: Integer;

    begin
    for i:= 0 to High(AControls) do
    	AControls[i].Enabled:= AEnable;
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

