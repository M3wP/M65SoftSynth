unit FormInsDesignerChip;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, StdCtrls, InsDesignerTypes;

type

    { TInsDesignerChipForm }

    TInsDesignerChipForm = class(TForm)
        ButtonCancel: TButton;
        ButtonOK: TButton;
        CheckAM: TCheckBox;
        CheckNoteSel: TCheckBox;
        CheckNoWSE: TCheckBox;
        CheckVIB: TCheckBox;
        GroupChip: TGroupBox;
        GroupDerived: TGroupBox;
        Label1: TLabel;
        LabelAM: TLabel;
        LabelNoteSel: TLabel;
        LabelNoWSE: TLabel;
        LabelRhythm: TLabel;
        LabelVIB: TLabel;
        LabelWave: TLabel;
    private
        FMap: TDeviceMap;

        procedure ShowDerived;
    public
        procedure LoadMap(const AMap: TDeviceMap);
        procedure SaveMap(const AMap: TDeviceMap);

    end;

var
    InsDesignerChipForm: TInsDesignerChipForm;

implementation

{$R *.lfm}

uses
    DModInsDesignerMain;

{ TInsDesignerChipForm }

{   Rhythm mode, derived the way the ENGINE derives it and not the way
    doc/OPL.md describes it.

    The document says to OR the role byte of every patch in the bank.
    _benitoBindVoices does not: flgBenRhy is set when any channel in the MAP
    is OPL with PERKEY, and a bank full of drum patches on a melodic channel
    never turns it on at all.  The implementation is the thing that plays, so
    it is the thing reported here. }
function RhythmOn(const AMap: TDeviceMap): Integer;
    var
    ch: Integer;

    begin
    Result:= -1;

    if  not Assigned(AMap) then
        Exit;

    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        if  (AMap.Channels[ch].DevClass = mdcOPL)
        and (AMap.Channels[ch].PerKey) then
            begin
            Result:= ch;
            Exit;
            end;
    end;

{   How many FM patches use a waveform other than the sine.

    This is what makes "Force waveform select off" answerable rather than
    mysterious: with the count at nought the setting changes nothing at all,
    and with it above nought it changes every one of them.  Reporting whether
    WSE is on would be circular - the checkbox above is the only thing that
    decides it. }
function NonSineCount(const ABank: TPatchBank): Integer;
    var
    i: Integer;
    p: TFMVocPatch;

    begin
    Result:= 0;

    if  not Assigned(ABank) then
        Exit;

    for i:= 0 to ABank.Count - 1 do
        if  ABank[i] is TFMVocPatch then
            begin
            p:= TFMVocPatch(ABank[i]);

            if  ((p.Modulator.Wave and $03) <> 0)
            or  ((p.Carrier.Wave and $03) <> 0) then
                Inc(Result);
            end;
    end;

procedure TInsDesignerChipForm.ShowDerived;
    var
    ch, n: Integer;

    begin
    ch:= RhythmOn(FMap);

    if  ch < 0 then
        LabelRhythm.Caption:= 'Rhythm mode:  off - no channel is OPL with '
                + 'PERKEY'
    else
        LabelRhythm.Caption:= Format('Rhythm mode:  ON, from channel %d - '
                + 'it takes OPL voices 7, 8 and 9 chip-wide', [ch + 1]);

    n:= NonSineCount(InsDesignerMainDMod.FMVocBank);

    if  n = 0 then
        LabelWave.Caption:= 'Waveforms:  every operator is already a sine, '
                + 'so forcing select off changes nothing'
    else
        LabelWave.Caption:= Format('Waveforms:  %d FM patch(es) use a '
                + 'non-sine wave, and forcing select off silences that '
                + 'choice', [n]);
    end;

procedure TInsDesignerChipForm.LoadMap(const AMap: TDeviceMap);
    begin
    FMap:= AMap;

    CheckAM.Checked:= (AMap.ChipFlags and VAL_GLB_AMDEP) <> 0;
    CheckVIB.Checked:= (AMap.ChipFlags and VAL_GLB_VIBDEP) <> 0;
    CheckNoteSel.Checked:= (AMap.ChipFlags and VAL_GLB_NOTESEL) <> 0;
    CheckNoWSE.Checked:= (AMap.ChipFlags and VAL_GLB_NOWSE) <> 0;

    ShowDerived;
    end;

{   HasChip is set only when something is actually on, or when it was
    already set because the file arrived with a record.

    Opening this dialog and pressing OK on four empty boxes must not add a
    record: an all-zero one configures the chip identically to no record at
    all, so it would be a file that changed for no reason - and a record
    appearing from nowhere is exactly what breaks open-and-save. }
procedure TInsDesignerChipForm.SaveMap(const AMap: TDeviceMap);
    var
    f: Byte;

    begin
    f:= 0;

    if  CheckAM.Checked then
        f:= f or VAL_GLB_AMDEP;

    if  CheckVIB.Checked then
        f:= f or VAL_GLB_VIBDEP;

    if  CheckNoteSel.Checked then
        f:= f or VAL_GLB_NOTESEL;

    if  CheckNoWSE.Checked then
        f:= f or VAL_GLB_NOWSE;

    AMap.ChipFlags:= f;
    AMap.HasChip:= AMap.HasChip or (f <> 0);
    end;

end.
