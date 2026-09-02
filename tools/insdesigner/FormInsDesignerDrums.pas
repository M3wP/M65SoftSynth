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
        procedure StringGrid1GetCellHint(Sender: TObject;
                ACol, ARow: Integer; var HintText: string);
    private
        FSid,
        FDac: Boolean;

        procedure SetRow(const ARow: Integer; const ANote, APatch: Byte);
        procedure RefreshNames;

        function  DrumBank: TPatchBank;
        procedure BuildPatchList;
        procedure TakeKeyFromPatch(const ARow: Integer);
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

{   The patch cell reads "3  SNARE" once it has been picked from the list,
    and a bare number if it was typed straight in.  Either way the index is
    the leading run of digits, shown from one. }
function CellPatch(const AText: string): Integer;
    var
    i: Integer;
    s: string;

    begin
    s:= Trim(AText);
    i:= 1;

    while (i <= Length(s))
    and   (s[i] >= '0')
    and   (s[i] <= '9') do
        Inc(i);

    Result:= StrToIntDef(Copy(s, 1, i - 1), 0) - 1;
    end;

{   Which bank a PERKEY channel on this map actually indexes.  A DAC channel
    takes sample patches and a SID channel takes voice patches; when the map
    has both, the samples win here because they are the ones that carry a
    key worth copying. }
function TInsDesignerDrumsForm.DrumBank: TPatchBank;
    begin
    if  FDac then
        Result:= InsDesignerMainDMod.SampleBank
    else if FSid then
        Result:= InsDesignerMainDMod.VoiceBank
    else
        Result:= nil;
    end;

function PatchLabel(const ABank: TPatchBank; const AIndex: Integer): string;
    begin
    Result:= IntToStr(AIndex + 1);

    if  Assigned(ABank)
    and (PatchName(ABank, AIndex) <> '?') then
        Result:= Result + '  ' + PatchName(ABank, AIndex);
    end;

{   The pick list, from the bank rather than from a range of numbers.  This
    is the whole point: a drum map is built by choosing KICK, not by
    remembering that the kick is patch 3. }
procedure TInsDesignerDrumsForm.BuildPatchList;
    var
    i: Integer;
    b: TPatchBank;

    begin
    if  StringGrid1.Columns.Count <= COL_PATCH then
        Exit;

    StringGrid1.Columns[COL_PATCH].PickList.Clear;

    b:= DrumBank;

    if  not Assigned(b) then
        Exit;

    for i:= 0 to b.Count - 1 do
        StringGrid1.Columns[COL_PATCH].PickList.Add(
                PatchLabel(b, b[i].Index));
    end;

{   A sample knows the key it was sampled at, so choosing the patch is
    enough to place it.  Nothing else in the editor has that information and
    typing it by hand is the part everybody gets wrong.

    A voice patch has no key, so a SID drum map leaves the note alone rather
    than inventing one. }
procedure TInsDesignerDrumsForm.TakeKeyFromPatch(const ARow: Integer);
    var
    i, p: Integer;
    b: TPatchBank;

    begin
    b:= DrumBank;

    if  (not Assigned(b))
    or  (not FDac) then
        Exit;

    p:= CellPatch(StringGrid1.Cells[COL_PATCH, ARow]);

    for i:= 0 to b.Count - 1 do
        if  (b[i].Index = p)
        and (b[i] is TSamplePatch) then
            begin
            StringGrid1.Cells[COL_NOTE, ARow]:=
                    IntToStr(TSamplePatch(b[i]).Key);
            Exit;
            end;
    end;

procedure TInsDesignerDrumsForm.SetRow(const ARow: Integer;
        const ANote, APatch: Byte);
    begin
    StringGrid1.Cells[COL_NOTE, ARow]:= IntToStr(ANote);
    StringGrid1.Cells[COL_NAME, ARow]:= NoteName(ANote);
    StringGrid1.Cells[COL_PATCH, ARow]:= PatchLabel(DrumBank, APatch);
    end;

procedure TInsDesignerDrumsForm.RefreshNames;
    var
    r, n, p: Integer;
    s: string;

    begin
    for r:= 1 to StringGrid1.RowCount - 1 do
        begin
        n:= StrToIntDef(StringGrid1.Cells[COL_NOTE, r], -1);
        p:= CellPatch(StringGrid1.Cells[COL_PATCH, r]);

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

    BuildPatchList;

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
        p:= CellPatch(StringGrid1.Cells[COL_PATCH, r]);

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

{	Same as the device grid: the Selects column carries two bank names and
    the column cannot hold them. }
procedure TInsDesignerDrumsForm.StringGrid1GetCellHint(Sender: TObject;
        ACol, ARow: Integer; var HintText: string);
    begin
    if  (ACol = COL_WHAT)
    and (ARow >= 1) then
        HintText:= StringGrid1.Cells[ACol, ARow];
    end;

procedure TInsDesignerDrumsForm.StringGrid1EditingDone(Sender: TObject);
    begin
{   Choosing the patch is what places the key, so the copy happens here and
    only when the patch column was the one being edited - otherwise typing a
    note by hand would be undone the instant you left the cell. }
    if  (StringGrid1.Col = COL_PATCH)
    and (StringGrid1.Row >= 1) then
        TakeKeyFromPatch(StringGrid1.Row);

    RefreshNames;
    end;

end.
