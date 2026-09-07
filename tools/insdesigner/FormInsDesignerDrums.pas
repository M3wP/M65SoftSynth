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
        FDac,
        FOpl: Boolean;

        procedure SetRow(const ARow: Integer; const ANote, APatch: Byte);
        procedure RefreshNames;

        function  DrumBank: TPatchBank;
        procedure BuildPatchList;
        procedure TakeKeyFromPatch(const ARow: Integer);

        function  NoteRow(const ANote: Integer): Integer;
        function  FreeNote: Integer;
    public
        procedure LoadMap(const AMap: TDeviceMap;
                const ASid, ADac, AOpl: Boolean);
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

{   Look a patch number up in a bank.  The banks are indexed separately,
    so patch 5 means voice patch 5 on a SID channel, sample patch 5 on a
    DAC one and FM patch 5 on the OPL - which is why this reports
    whichever spaces the map's PERKEY channels actually use, and all of
    them when all of them. }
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

{   Which bank a PERKEY channel on this map actually indexes.  A DAC
    channel takes sample patches, an OPL channel takes FM patches and a
    SID channel takes voice patches.

    Only one bank can fill the pick list, so when the map has more than
    one kind of kit the order here decides.  It is the order of how much
    the bank can tell us: a sample knows the key it was sampled at, an FM
    patch knows the key it is pinned to, and a voice patch knows no key
    at all.  Picking the keyless one to drive a note column would be the
    wrong way round.

    DAC ahead of OPL is not a judgement, it is just the order it was
    already in, and no file that has both has come up yet. }
function TInsDesignerDrumsForm.DrumBank: TPatchBank;
    begin
    if  FDac then
        Result:= InsDesignerMainDMod.SampleBank
    else if FOpl then
        Result:= InsDesignerMainDMod.FMVocBank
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

{   A sample knows the key it was sampled at and an FM patch knows the key
    it is pinned to, so choosing the patch is enough to place it.  Nothing
    else in the editor has that information and typing it by hand is the
    part everybody gets wrong.

    A voice patch has no key, so a SID drum map leaves the note alone
    rather than inventing one.  That is decided by the patch's CLASS and
    not by which flag is set, which is the change here: DrumBank has
    already picked one bank, and asking what came out of it is both
    shorter and right when a map has two kinds of kit on it. }
procedure TInsDesignerDrumsForm.TakeKeyFromPatch(const ARow: Integer);
    var
    i, p, k, r: Integer;
    b: TPatchBank;
    ok: Boolean;

    begin
    b:= DrumBank;

    if  not Assigned(b) then
        Exit;

    p:= CellPatch(StringGrid1.Cells[COL_PATCH, ARow]);

    for i:= 0 to b.Count - 1 do
        if  b[i].Index = p then
            begin
            k:= 0;
            ok:= False;

            if  b[i] is TSamplePatch then
                begin
                k:= TSamplePatch(b[i]).Key;
                ok:= True;
                end
            else if b[i] is TFMVocPatch then
                begin
                k:= TFMVocPatch(b[i]).FixedNote;

{   Zero is not note zero on an FM patch, it is "play the key you were
    given" - so it names no key and there is nothing here to copy.  Any
    other reading would drag the row down onto note 0 and look like the
    tool had lost it. }
                ok:= k > 0;
                end;

            if  not ok then
                Exit;

{   Only onto a key nothing else holds.  Landing this row on another row's
    note looks like a helpful auto-fill and then destroys that other entry
    the moment the map is saved - which is how re-picking a patch used to
    lose the kick.  Leaving the note alone is recoverable; moving it is
    not. }
            r:= NoteRow(k);

            if  (r < 0)
            or  (r = ARow) then
                StringGrid1.Cells[COL_NOTE, ARow]:= IntToStr(k);

            Exit;
            end;
    end;

{   The row currently showing a note, or -1.  The GRID rather than the map,
    because this is about what the user can see: the map has not been told
    anything yet while the form is open. }
function TInsDesignerDrumsForm.NoteRow(const ANote: Integer): Integer;
    var
    r: Integer;

    begin
    for r:= 1 to StringGrid1.RowCount - 1 do
        if  StrToIntDef(StringGrid1.Cells[COL_NOTE, r], -1) = ANote then
            begin
            Result:= r;
            Exit;
            end;

    Result:= -1;
    end;

{   The lowest note no row has taken, from 36 upward and then wrapping to
    the notes below it.  36 if the grid somehow holds all 128, which keeps
    the function total rather than because it can happen. }
function TInsDesignerDrumsForm.FreeNote: Integer;
    var
    i: Integer;

    begin
    for i:= 36 to 127 do
        if  NoteRow(i) < 0 then
            begin
            Result:= i;
            Exit;
            end;

    for i:= 0 to 35 do
        if  NoteRow(i) < 0 then
            begin
            Result:= i;
            Exit;
            end;

    Result:= 36;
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

            if  FOpl then
                begin
                if  Length(s) > 0 then
                    s:= s + '   ';

                s:= s + 'OPL: '
                        + PatchName(InsDesignerMainDMod.FMVocBank, p);
                end;

            if  not (FSid or FDac or FOpl) then
                s:= 'no PERKEY channel uses this map';
            end;

        StringGrid1.Cells[COL_WHAT, r]:= s;
        end;
    end;

procedure TInsDesignerDrumsForm.LoadMap(const AMap: TDeviceMap;
        const ASid, ADac, AOpl: Boolean);
    var
    i: Integer;

    begin
    FSid:= ASid;
    FDac:= ADac;
    FOpl:= AOpl;

    BuildPatchList;

    StringGrid1.RowCount:= Length(AMap.Drums) + 1;

    for i:= 0 to High(AMap.Drums) do
        SetRow(i + 1, AMap.Drums[i].Note, AMap.Drums[i].Patch);

    RefreshNames;
    end;

{   Read the grid back.  SetNote keeps the list sorted, and a note is an
    IDENTITY in that list - one key selects one patch, so two rows naming
    the same key cannot both survive.

    It used to let SetNote resolve that, which meant the LAST row silently
    overwrote the earlier one.  That is the wrong way round and it was
    invisible: the row somebody had deliberately set lost to one they had
    not touched, and nothing said so.  First row wins now, and anything
    dropped is reported. }
procedure TInsDesignerDrumsForm.SaveMap(const AMap: TDeviceMap);
    var
    r, n, p, lost: Integer;

    begin
    SetLength(AMap.Drums, 0);

    lost:= 0;

    for r:= 1 to StringGrid1.RowCount - 1 do
        begin
        n:= StrToIntDef(StringGrid1.Cells[COL_NOTE, r], -1);
        p:= CellPatch(StringGrid1.Cells[COL_PATCH, r]);

        if  (n < 0) or (n > 127)
        or  (p < 0) or (p > 127) then
            Continue;

        if  AMap.IndexOfNote(n) >= 0 then
            begin
            Inc(lost);
            Continue;
            end;

        AMap.SetNote(n, p);
        end;

    if  lost > 0 then
        MessageDlg('Duplicate keys',
                IntToStr(lost) + ' row(s) named a key another row had '
                + 'already taken and were dropped.  One key selects one '
                + 'patch, so the first row naming it is the one that '
                + 'counts.',
                mtWarning, [mbOK], 0);
    end;

{   Append a key.  The lowest one no row has taken, counting from 36 - the
    General MIDI kick, which is where a drum map almost always starts.

    It used to seed 36 unconditionally, and that was the trap: on a GM kit
    36 is where the kick ALREADY is, so a row appended and left alone sat
    on top of it and destroyed it at save time.  A default that collides
    with real data is not a default. }
procedure TInsDesignerDrumsForm.Button3Click(Sender: TObject);
    var
    n: Integer;

    begin
    n:= FreeNote;

    StringGrid1.RowCount:= StringGrid1.RowCount + 1;

    SetRow(StringGrid1.RowCount - 1, n, 0);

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
