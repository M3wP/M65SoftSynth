unit FormInsDesignerDrums;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Grids,
    InsDesignerTypes;

type

    { TInsDesignerDrumsForm }

    TInsDesignerDrumsForm = class(TForm)
        Button1: TButton;
        Button2: TButton;
        Button3: TButton;
        Button4: TButton;
        Label1: TLabel;
        StringGrid1: TStringGrid;
        procedure Button3Click(Sender: TObject);
        procedure Button4Click(Sender: TObject);
        procedure StringGrid1EditingDone(Sender: TObject);
    private
        FSid,
        FDac: Boolean;

        procedure SetRow(const ARow: Integer; const ANote, APatch: Byte);
        procedure RefreshNames;
    public
        procedure LoadMap(const AMap: TDeviceMap;
                const ASid, ADac: Boolean);
        procedure SaveMap(const AMap: TDeviceMap);

    end;

var
    InsDesignerDrumsForm: TInsDesignerDrumsForm;

implementation

{$R *.lfm}

uses
    DModInsDesignerMain;

const
    COL_NOTE  = 0;
    COL_NAME  = 1;
    COL_PATCH = 2;
    COL_WHAT  = 3;

{ TInsDesignerDrumsForm }

{   Look a patch number up in a bank.  Both banks are indexed separately,
    so patch 5 means voice patch 5 on a SID channel and sample patch 5 on
    a DAC one - which is why this reports whichever spaces the map's
    PERKEY channels actually use, and both when both. }
function PatchName(const ABank: TPatchBank; const AIndex: Byte): string;
    var
    i: Integer;

    begin
    Result:= '';

    if  not Assigned(ABank) then
        Exit;

    for i:= 0 to ABank.Count - 1 do
        if  ABank[i].Index = AIndex then
            begin
            Result:= Trim(ABank[i].Meta);
            Exit;
            end;

    Result:= '?';
    end;

procedure TInsDesignerDrumsForm.SetRow(const ARow: Integer;
        const ANote, APatch: Byte);
    begin
    StringGrid1.Cells[COL_NOTE, ARow]:= IntToStr(ANote);
    StringGrid1.Cells[COL_NAME, ARow]:= NoteName(ANote);
    StringGrid1.Cells[COL_PATCH, ARow]:= IntToStr(APatch);
    end;

procedure TInsDesignerDrumsForm.RefreshNames;
    var
    r, n, p: Integer;
    s: string;

    begin
    for r:= 1 to StringGrid1.RowCount - 1 do
        begin
        n:= StrToIntDef(StringGrid1.Cells[COL_NOTE, r], -1);
        p:= StrToIntDef(StringGrid1.Cells[COL_PATCH, r], -1);

        if  (n < 0) or (n > High(Byte)) then
            begin
            StringGrid1.Cells[COL_NAME, r]:= '';
            StringGrid1.Cells[COL_WHAT, r]:= '';
            Continue;
            end;

        StringGrid1.Cells[COL_NAME, r]:= NoteName(n and $7F);

        s:= '';

        if  p >= 0 then
            begin
            if  FSid then
                s:= 'SID: ' + PatchName(InsDesignerMainDMod.VoiceBank, p);

            if  FDac then
                begin
                if  Length(s) > 0 then
                    s:= s + '   ';

                s:= s + 'DAC: ' + PatchName(InsDesignerMainDMod.SampleBank, p);
                end;

            if  not (FSid or FDac) then
                s:= 'no PERKEY channel uses this map';
            end;

        StringGrid1.Cells[COL_WHAT, r]:= s;
        end;
    end;

procedure TInsDesignerDrumsForm.LoadMap(const AMap: TDeviceMap;
        const ASid, ADac: Boolean);
    var
    i: Integer;

    begin
    FSid:= ASid;
    FDac:= ADac;

    StringGrid1.RowCount:= Length(AMap.Drums) + 1;

    for i:= 0 to High(AMap.Drums) do
        SetRow(i + 1, AMap.Drums[i].Note, AMap.Drums[i].Patch);

    RefreshNames;
    end;

{   Read the grid back.  SetNote keeps the list sorted and collapses a
    duplicated note onto one entry, so a row that repeats a key simply
    wins rather than producing two entries the writer would then have to
    choose between. }
procedure TInsDesignerDrumsForm.SaveMap(const AMap: TDeviceMap);
    var
    r, n, p: Integer;

    begin
    SetLength(AMap.Drums, 0);

    for r:= 1 to StringGrid1.RowCount - 1 do
        begin
        n:= StrToIntDef(StringGrid1.Cells[COL_NOTE, r], -1);
        p:= StrToIntDef(StringGrid1.Cells[COL_PATCH, r], -1);

        if  (n < 0) or (n > 127)
        or  (p < 0) or (p > 127) then
            Continue;

        AMap.SetNote(n, p);
        end;
    end;

{   Append a key.  36 is the General MIDI kick, which is where a drum map
    almost always starts. }
procedure TInsDesignerDrumsForm.Button3Click(Sender: TObject);
    begin
    StringGrid1.RowCount:= StringGrid1.RowCount + 1;

    SetRow(StringGrid1.RowCount - 1, 36, 0);

    StringGrid1.Row:= StringGrid1.RowCount - 1;

    RefreshNames;
    end;

procedure TInsDesignerDrumsForm.Button4Click(Sender: TObject);
    begin
    if  StringGrid1.Row < 1 then
        Exit;

    StringGrid1.DeleteRow(StringGrid1.Row);

    RefreshNames;
    end;

procedure TInsDesignerDrumsForm.StringGrid1EditingDone(Sender: TObject);
    begin
    RefreshNames;
    end;

end.
