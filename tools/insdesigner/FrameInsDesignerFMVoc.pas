unit FrameInsDesignerFMVoc;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ComCtrls,
    Spin, InsDesignerTypes, FrameInsDesignerPatch;

type

    { TInsDesignerFMVocFrame }

    TInsDesignerFMVocFrame = class(TInsDesignerPatchFrame)
        ButtonImport: TButton;
        ButtonInvert: TButton;
        CheckCarAM: TCheckBox;
        CheckCarKSR: TCheckBox;
        CheckCarSust: TCheckBox;
        CheckCarVib: TCheckBox;
        CheckModAM: TCheckBox;
        CheckModKSR: TCheckBox;
        CheckModSust: TCheckBox;
        CheckModVib: TCheckBox;
        ComboCarAtk: TComboBox;
        ComboCarDcy: TComboBox;
        ComboCarMult: TComboBox;
        ComboCarRel: TComboBox;
        ComboCarSus: TComboBox;
        ComboCarWave: TComboBox;
        ComboFeedback: TComboBox;
        ComboModAtk: TComboBox;
        ComboModDcy: TComboBox;
        ComboModMult: TComboBox;
        ComboModRel: TComboBox;
        ComboModSus: TComboBox;
        ComboModWave: TComboBox;
        ComboRole: TComboBox;
        EditMeta: TEdit;
        GroupCar: TGroupBox;
        GroupMod: TGroupBox;
        GroupPatch: TGroupBox;
        LabelCarAtk: TLabel;
        LabelCarAtkTx: TLabel;
        LabelCarDcy: TLabel;
        LabelCarDcyTx: TLabel;
        LabelCarLevel: TLabel;
        LabelCarLevelTx: TLabel;
        LabelCarMult: TLabel;
        LabelCarRel: TLabel;
        LabelCarRelTx: TLabel;
        LabelCarScale: TLabel;
        LabelCarScaleTx: TLabel;
        LabelCarSus: TLabel;
        LabelCarSusTx: TLabel;
        LabelCarWave: TLabel;
        LabelConn: TLabel;
        LabelFeedback: TLabel;
        LabelFine: TLabel;
        LabelFineTx: TLabel;
        LabelFixed: TLabel;
        LabelFixedTx: TLabel;
        LabelIndex: TLabel;
        LabelMeta: TLabel;
        LabelModAtk: TLabel;
        LabelModAtkTx: TLabel;
        LabelModDcy: TLabel;
        LabelModDcyTx: TLabel;
        LabelModLevel: TLabel;
        LabelModLevelTx: TLabel;
        LabelModMult: TLabel;
        LabelModRel: TLabel;
        LabelModRelTx: TLabel;
        LabelModScale: TLabel;
        LabelModScaleTx: TLabel;
        LabelModSus: TLabel;
        LabelModSusTx: TLabel;
        LabelModWave: TLabel;
        LabelOps: TLabel;
        LabelRole: TLabel;
        LabelRoleHint: TLabel;
        LabelTrans: TLabel;
        LabelTransTx: TLabel;
        RadioAdditive: TRadioButton;
        RadioFM: TRadioButton;
        SpinCarLevel: TSpinEdit;
        SpinFine: TSpinEdit;
        SpinFixed: TSpinEdit;
        SpinIndex: TSpinEdit;
        SpinModLevel: TSpinEdit;
        SpinTrans: TSpinEdit;
        TrackCarScale: TTrackBar;
        TrackModScale: TTrackBar;
        procedure ButtonImportClick(Sender: TObject);
        procedure ButtonInvertClick(Sender: TObject);
        procedure CheckAMChange(Sender: TObject);
        procedure CheckKSRChange(Sender: TObject);
        procedure CheckSustChange(Sender: TObject);
        procedure CheckVibChange(Sender: TObject);
        procedure ComboAtkChange(Sender: TObject);
        procedure ComboDcyChange(Sender: TObject);
        procedure ComboFeedbackChange(Sender: TObject);
        procedure ComboMultChange(Sender: TObject);
        procedure ComboRelChange(Sender: TObject);
        procedure ComboRoleChange(Sender: TObject);
        procedure ComboSusChange(Sender: TObject);
        procedure ComboWaveChange(Sender: TObject);
        procedure EditMetaChange(Sender: TObject);
        procedure RadioConnChange(Sender: TObject);
        procedure SpinFineChange(Sender: TObject);
        procedure SpinFixedChange(Sender: TObject);
        procedure SpinIndexChange(Sender: TObject);
        procedure SpinLevelChange(Sender: TObject);
        procedure SpinTransChange(Sender: TObject);
        procedure TrackScaleChange(Sender: TObject);
    private
        FChanging: Boolean;
        FFPatch: TFMVocPatch;

{       The two columns, gathered so that one handler can serve both.  A
        control's Tag says which operator it edits - 0 modulator, 1 carrier -
        and every array here is indexed by that same number, so nothing has
        to be written out twice and the two columns cannot drift apart. }
        FMult,
        FWave,
        FAtk,
        FDcy,
        FSus,
        FRel: array[0..1] of TComboBox;
        FLevel: array[0..1] of TSpinEdit;
        FScale: array[0..1] of TTrackBar;
        FLevelTx,
        FScaleTx,
        FAtkTx,
        FDcyTx,
        FSusTx,
        FRelTx: array[0..1] of TLabel;
        FSust,
        FKSR,
        FAM,
        FVib: array[0..1] of TCheckBox;
        FBox: array[0..1] of TGroupBox;

        procedure BuildMaps;
        procedure FillLists;

        function  IndexOf(Sender: TObject): Integer;
        function  OperOf(Sender: TObject): PFMOper;
        procedure Touch;

        function  PairPatch: TFMVocPatch;

        procedure ShowOper(const AIdx: Integer);
        procedure ShowRole;
        procedure ShowFixed;
        procedure ShowFine;
    public
        procedure Unprepare; override;

        procedure Initialise; override;
    end;

implementation

{$R *.lfm}

uses
    FormInsDesignerMain, DModInsDesignerMain;

const
{   Hex, F down to 0, so the fastest rate sits at the top of the list.  The
    stored value is 15 minus the index and there is deliberately no second
    table for that direction - one table cannot disagree with itself. }
    LIT_RATE: array[0..15] of string =
            ('F', 'E', 'D', 'C', 'B', 'A', '9', '8',
             '7', '6', '5', '4', '3', '2', '1', '0');

{   Sixteen entries and only thirteen ratios.  0 is x0.5 rather than x0, and
    11, 13 and 15 duplicate 10, 12 and 14 - the chip has no x11, x13 or x15.

    All sixteen are offered anyway, because the record stores the raw nibble:
    a patch that arrived having chosen 11 has to leave having chosen 11, and
    collapsing the duplicates here would rewrite somebody's file. }
    LIT_MULT: array[0..15] of string =
            ('x0.5', 'x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7',
             'x8', 'x9', 'x10', 'x10 dup', 'x12', 'x12 dup',
             'x15', 'x15 dup');

    LIT_WAVE: array[0..3] of string =
            ('Sine', 'Half sine', 'Abs sine', 'Quarter sine');

{   KSL in dB per octave, BY TRACKBAR POSITION - so that dragging right is
    always more attenuation.

    THE CHIP DOES NOT STORE THEM IN THAT ORDER.  The raw field is
    0 = none, 1 = 3dB, 2 = 1.5dB, 3 = 6dB: one and two are swapped against
    magnitude.  A slider whose travel went 0, 3, 1.5, 6 would be lying
    about what a slider is, so the position carries the musical order and
    VAL_KSLSWAP converts on the way to and from the record.

    Confirmed by M3wP from the chip documentation, 2026-09-07.  An earlier
    version of this array had the raw field in magnitude order and cited
    doc/OPL.md for it; the document gave no values at all, and now does. }
    LIT_KSL: array[0..3] of string =
            ('0 dB/oct', '1.5 dB/oct', '3 dB/oct', '6 dB/oct');

{   Position to raw KSL, and raw KSL back to position.  ONE table, because
    swapping one and two is its own inverse - 0, 2, 1, 3 read either way
    round gives the other direction.  It looks like a copy and paste slip
    and is not. }
    VAL_KSLSWAP: array[0..3] of Byte = (0, 2, 1, 3);

    LIT_ROLEOPS: array[TFMRole] of string =
            ('Two operators', 'Two operators',
             'One operator (carrier)', 'One operator (carrier)',
             'One operator (carrier)', 'One operator (carrier)');

{   The hint under the role, and for a drum it is the one that ruins a kit
    quietly: SD and HH share channel 7's F-number, TOM and TC share channel
    8's, so the pair cannot be tuned apart.  Melodic is filled in by
    ShowRole, because it depends on the connection. }
    LIT_ROLEHINT: array[TFMRole] of string =
            ('', 'the only two-operator drum',
             'shares its pitch with the hi-hat',
             'shares its pitch with the cymbal',
             'shares its pitch with the tom',
             'shares its pitch with the snare');

{   The role each role shares its OPL channel with, or -1 for one that
    has its channel to itself.

    valHrbRChn in src/herbie.s is $00, $06, $07, $08, $08, $07 by role,
    so SD and HH are both on channel 7 and TOM and TC are both on
    channel 8.  A channel has ONE F-number and herbieDrumOn writes it
    before every hit, so a pair cannot be tuned apart - whichever was
    struck last re-pitches the one still ringing. }
    VAL_ROLEPAIR: array[TFMRole] of Integer =
            (-1, -1, Ord(morHH), Ord(morTC), Ord(morTOM), Ord(morSD));

{   valHrbRChn itself, so the channel named in the hint comes from the
    engine's own table and not from arithmetic on the role. }
    VAL_ROLECHAN: array[TFMRole] of Integer = (0, 6, 7, 8, 8, 7);

{   Short enough to sit inside a sentence, and the same words
    LIT_ROLEHINT uses. }
    LIT_ROLESHORT: array[TFMRole] of string =
            ('melodic', 'kick', 'snare', 'tom', 'cymbal', 'hi-hat');

{   Total level is 0.75dB a step and sustain level is 3dB a step, both of
    them attenuations with 0 loudest. }
    VAL_DB_LEVEL = 0.75;
    VAL_DB_SUS = 3.0;


{   The bracket beside a rate.

    There is no envelope timing table in this project.  quincy measures fs,
    the OPL's sample rate - 49,124Hz, by timing OPL timer 1 at fs/4 - and
    says nothing about the envelope generator, so a millisecond figure here
    would be recited rather than measured.  The value and the two ends are
    what can be said honestly.

    MIN and MAX are the resulting TIME and not the rate: 15 is the fastest
    rate and therefore the shortest envelope, 0 the slowest and longest.
    When the envelope IS timed on the machine, this is the one function that
    changes. }
function RateText(const AValue: Integer): string;
    begin
    if  AValue >= 15 then
        Result:= '(15 min)'
    else if AValue <= 0 then
        Result:= '(0 max)'
    else
        Result:= Format('(%d)', [AValue]);
    end;


{   Which operator a control edits.  Two operators, two columns, one set of
    handlers - the Tag is what tells them apart. }
function OperIndex(Sender: TObject): Integer;
    begin
    Result:= 0;

    if  (Sender is TComponent)
    and (TComponent(Sender).Tag <> 0) then
        Result:= 1;
    end;

{   Melodic and the bass drum take the pair.  The other four percussion
    voices are ONE operator, and it lives in the carrier slot - _setup_rhythm
    offsets by +8 - so the modulator half of their record is never written to
    the chip at all. }
function TwoOperators(const ARole: TFMRole): Boolean;
    begin
    Result:= (ARole = morMelodic) or (ARole = morBD);
    end;

{   What mkoplkit.py's MUTE holds: attenuated to nothing and released as fast
    as the chip can.  A single operator voice's modulator is never sent, so
    the bytes only matter if the patch is later loaded onto a melodic
    channel by mistake - and then it should be quiet, not loud. }
procedure MuteOper(var AOp: TFMOper);
    begin
    FillChar(AOp, SizeOf(AOp), 0);

    AOp.Mult:= 1;
    AOp.Level:= 63;
    AOp.Attack:= 15;
    AOp.Decay:= 15;
    AOp.Release:= 15;
    end;

{   Count five of the fields the other way round.

    Most OPL editors show AR, DR, SL, RR and TL inverted, so that a
    bigger number reads as a slower envelope and a louder operator.
    This tool shows the register the chip is actually given, which is
    why a patch copied off one of those screens arrives inside out.
    Type it in as it was shown, press Invert, and it is right.

    15 - x and 63 - x are their own inverses, so the button undoes
    itself and pressing it on a patch that did not need it costs
    nothing but a second press.

    MULT, KSL, WS and feedback are NOT touched.  Nothing shows those
    backwards, and folding them in would be a second operation hiding
    under the same button.  KSL in particular is not a magnitude at
    all - see VAL_KSLSWAP. }
procedure InvertOper(var AOp: TFMOper);
    begin
    AOp.Attack:= 15 - (AOp.Attack and $0F);
    AOp.Decay:= 15 - (AOp.Decay and $0F);
    AOp.Sustain:= 15 - (AOp.Sustain and $0F);
    AOp.Release:= 15 - (AOp.Release and $0F);

    AOp.Level:= 63 - (AOp.Level and $3F);
    end;

{   What a fixed note byte means, in words.  Zero is not note zero, it is
    "play the key you were given" - herbieDrumOn falls back to
    valBenBuf0 + 1 when it reads a zero here. }
function NoteText(const AKey: Byte): string;
    begin
    if  AKey = 0 then
        Result:= 'the key'
    else
        Result:= NoteName(AKey);
    end;

{ TInsDesignerFMVocFrame }

procedure TInsDesignerFMVocFrame.BuildMaps;
    begin
    FBox[0]:= GroupMod;         FBox[1]:= GroupCar;

    FMult[0]:= ComboModMult;    FMult[1]:= ComboCarMult;
    FWave[0]:= ComboModWave;    FWave[1]:= ComboCarWave;

    FLevel[0]:= SpinModLevel;   FLevel[1]:= SpinCarLevel;
    FLevelTx[0]:= LabelModLevelTx;
    FLevelTx[1]:= LabelCarLevelTx;

    FScale[0]:= TrackModScale;  FScale[1]:= TrackCarScale;
    FScaleTx[0]:= LabelModScaleTx;
    FScaleTx[1]:= LabelCarScaleTx;

    FAtk[0]:= ComboModAtk;      FAtk[1]:= ComboCarAtk;
    FAtkTx[0]:= LabelModAtkTx;  FAtkTx[1]:= LabelCarAtkTx;

    FDcy[0]:= ComboModDcy;      FDcy[1]:= ComboCarDcy;
    FDcyTx[0]:= LabelModDcyTx;  FDcyTx[1]:= LabelCarDcyTx;

    FSus[0]:= ComboModSus;      FSus[1]:= ComboCarSus;
    FSusTx[0]:= LabelModSusTx;  FSusTx[1]:= LabelCarSusTx;

    FRel[0]:= ComboModRel;      FRel[1]:= ComboCarRel;
    FRelTx[0]:= LabelModRelTx;  FRelTx[1]:= LabelCarRelTx;

    FSust[0]:= CheckModSust;    FSust[1]:= CheckCarSust;
    FKSR[0]:= CheckModKSR;      FKSR[1]:= CheckCarKSR;
    FAM[0]:= CheckModAM;        FAM[1]:= CheckCarAM;
    FVib[0]:= CheckModVib;      FVib[1]:= CheckCarVib;
    end;

{   The lists live here rather than in the .lfm so that the tables above are
    the only place the encoding is written down.  A duplicated list in the
    form file is a list that stops matching. }
procedure TInsDesignerFMVocFrame.FillLists;
    var
    i, j: Integer;

    begin
    for i:= 0 to 1 do
        begin
        FMult[i].Items.Clear;
        for j:= 0 to High(LIT_MULT) do
            FMult[i].Items.Add(LIT_MULT[j]);

        FWave[i].Items.Clear;
        for j:= 0 to High(LIT_WAVE) do
            FWave[i].Items.Add(LIT_WAVE[j]);

        FAtk[i].Items.Clear;
        FDcy[i].Items.Clear;
        FSus[i].Items.Clear;
        FRel[i].Items.Clear;

        for j:= 0 to High(LIT_RATE) do
            begin
            FAtk[i].Items.Add(LIT_RATE[j]);
            FDcy[i].Items.Add(LIT_RATE[j]);
            FSus[i].Items.Add(LIT_RATE[j]);
            FRel[i].Items.Add(LIT_RATE[j]);
            end;
        end;
    end;

function TInsDesignerFMVocFrame.IndexOf(Sender: TObject): Integer;
    begin
    Result:= OperIndex(Sender);
    end;

function TInsDesignerFMVocFrame.OperOf(Sender: TObject): PFMOper;
    begin
    if  OperIndex(Sender) = 0 then
        Result:= @FFPatch.Modulator
    else
        Result:= @FFPatch.Carrier;
    end;

procedure TInsDesignerFMVocFrame.Touch;
    begin
    FFPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FFPatch);
    end;

{   One column's controls from the patch.  Everything the operator holds,
    every bracket beside it, in one place - so a value can never be shown by
    one path and stored by another. }
procedure TInsDesignerFMVocFrame.ShowOper(const AIdx: Integer);
    var
    op: PFMOper;
    was: Boolean;

    begin
    if  AIdx = 0 then
        op:= @FFPatch.Modulator
    else
        op:= @FFPatch.Carrier;

    was:= FChanging;
    FChanging:= True;
    try
        FMult[AIdx].ItemIndex:= op^.Mult and $0F;
        FWave[AIdx].ItemIndex:= op^.Wave and $03;

        FLevel[AIdx].Value:= op^.Level;
        FLevelTx[AIdx].Caption:= Format('(%.2f dB)',
                [-VAL_DB_LEVEL * op^.Level]);

        FScale[AIdx].Position:= VAL_KSLSWAP[op^.KSL and $03];
        FScaleTx[AIdx].Caption:= '('
                + LIT_KSL[VAL_KSLSWAP[op^.KSL and $03]] + ')';

{       Descending, so the index is 15 minus the value. }
        FAtk[AIdx].ItemIndex:= 15 - (op^.Attack and $0F);
        FAtkTx[AIdx].Caption:= RateText(op^.Attack and $0F);

        FDcy[AIdx].ItemIndex:= 15 - (op^.Decay and $0F);
        FDcyTx[AIdx].Caption:= RateText(op^.Decay and $0F);

{       Sustain is an ATTENUATION and 3dB a step, so its bracket is a real
        quantity - unlike the three rates beside it, which have no measured
        timing to show.  See RateText. }
        FSus[AIdx].ItemIndex:= 15 - (op^.Sustain and $0F);
        FSusTx[AIdx].Caption:= Format('(%.0f dB)',
                [-VAL_DB_SUS * (op^.Sustain and $0F)]);

        FRel[AIdx].ItemIndex:= 15 - (op^.Release and $0F);
        FRelTx[AIdx].Caption:= RateText(op^.Release and $0F);

        FSust[AIdx].Checked:= op^.Sustaining;
        FKSR[AIdx].Checked:= op^.KSR;
        FAM[AIdx].Checked:= op^.Tremolo;
        FVib[AIdx].Checked:= op^.Vibrato;

        finally
        FChanging:= was;
        end;
    end;

{   What the role means, said on the frame rather than left to a manual.

    The operator count is NOT an editable choice: melodic and BD take the
    pair, the other four percussion voices are one operator in the carrier,
    and the record has no way to say anything else.  So it is stated, and the
    modulator column is disabled when it would not be written to the chip. }
procedure TInsDesignerFMVocFrame.ShowRole;
    var
    two: Boolean;
    pair: TFMVocPatch;

    begin
    two:= TwoOperators(FFPatch.Role);

    LabelOps.Caption:= LIT_ROLEOPS[FFPatch.Role];

    if  FFPatch.Role = morMelodic then
        begin
        if  FFPatch.Additive then
            LabelRoleHint.Caption:= 'both straight to the output'
        else
            LabelRoleHint.Caption:= 'modulator into carrier';
        end
    else
        LabelRoleHint.Caption:= LIT_ROLEHINT[FFPatch.Role];

{   LIT_ROLEHINT says the pair share a pitch.  It cannot say whether THIS
    bank's pair actually disagree, which is the only part that is a bug -
    so when they do, the live line takes the standing one's place.  A
    clash between two records outranks a sentence already read a hundred
    times, and this only appears when it is true. }
    pair:= PairPatch;

    if  Assigned(pair) then
        LabelRoleHint.Caption:= Format('clash with the %s: %s',
                [LIT_ROLESHORT[pair.Role], NoteText(pair.FixedNote)]);

{   A drum reaches the chip through _herbieDrumPrg, which writes no shadows
    and never calls _herbieVApply - so CC 71, 72, 73, 74 and 75 do not touch
    it.  There is no room on the frame for that sentence and it is exactly
    the kind of thing somebody spends an afternoon on, so it is a hint. }
    if  two and (FFPatch.Role = morMelodic) then
        ComboRole.Hint:= 'Feedback, brightness and the envelope controllers'
                + ' all reach this patch.'
    else
        ComboRole.Hint:= 'A percussion voice hears velocity,'
                + ' expression and channel volume.  Feedback,'
                + ' brightness and the envelope controllers do'
                + ' not reach it.';

{   And the why, where there is room for it.  Not a warning to be
    dismissed: the two are meant to share, and the kit is only wrong if
    somebody expected to tune them apart. }
    if  Assigned(pair) then
        ComboRole.Hint:= Format('This and the %s are both on OPL channel'
                + ' %d, which has one F-number.  Whichever is struck last'
                + ' re-pitches the other while it is still ringing.',
                [LIT_ROLESHORT[pair.Role],
                 VAL_ROLECHAN[FFPatch.Role]]);

    ComboRole.ShowHint:= True;

{   Disabled rather than hidden.  The bytes are still in the record and still
    written back out; they are simply never sent to the chip, and a control
    that vanishes suggests the data went with it. }
    GroupMod.Enabled:= two;
    end;

{   A patch in the bank holding this one's partner role and DISAGREEING
    with it about the note, or nil.

    Bank wide, and it has to be: the frame does not know which patches
    the drum map points at, and a kit is usually authored before the map
    that uses it exists.  A bank with two snares in it could name a pair
    that never sound together - but the ordinary kit has one of each, and
    silence would be the worse answer.

    The first that disagrees, because the message has room for one. }
function TInsDesignerFMVocFrame.PairPatch: TFMVocPatch;
    var
    i, r: Integer;
    b: TPatchBank;

    begin
    Result:= nil;

    r:= VAL_ROLEPAIR[FFPatch.Role];

    if  r < 0 then
        Exit;

    b:= InsDesignerMainDMod.FMVocBank;

    if  not Assigned(b) then
        Exit;

    for i:= 0 to b.Count - 1 do
        if  (b[i] <> FFPatch)
        and (b[i] is TFMVocPatch)
        and (Ord(TFMVocPatch(b[i]).Role) = r)
        and (TFMVocPatch(b[i]).FixedNote <> FFPatch.FixedNote) then
            begin
            Result:= TFMVocPatch(b[i]);
            Exit;
            end;
    end;

procedure TInsDesignerFMVocFrame.ShowFixed;
    begin
    LabelFixedTx.Caption:= '(' + NoteText(FFPatch.FixedNote) + ')';
    end;

{   256ths of a semitone, which is the engine's own unit - it adds straight
    into valBenPBOf0 beside bend, vibrato and portamento.  Cents is what a
    musician reads. }
procedure TInsDesignerFMVocFrame.ShowFine;
    begin
    LabelFineTx.Caption:= Format('(%d cents)',
            [Round(FFPatch.FineTune * 100 / 256)]);
    end;

procedure TInsDesignerFMVocFrame.EditMetaChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.Meta:= EditMeta.Text;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.SpinIndexChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.Index:= SpinIndex.Value - 1;
    Touch;
    end;

{   Changing to a single operator role fills the modulator with MUTE rather
    than leaving whatever was there.  The bytes go out either way, so they
    may as well be the harmless ones. }
procedure TInsDesignerFMVocFrame.ComboRoleChange(Sender: TObject);
    var
    wastwo: Boolean;

    begin
    if  FChanging then
        Exit;

    wastwo:= TwoOperators(FFPatch.Role);
    FFPatch.Role:= TFMRole(ComboRole.ItemIndex);

    if  wastwo
    and (not TwoOperators(FFPatch.Role)) then
        begin
        MuteOper(FFPatch.Modulator);
        ShowOper(0);
        end;

    ShowRole;
    Touch;
    end;

{   The carrier always; the modulator only when the chip is going to be
    sent it.

    On a single operator drum the modulator half holds MUTE, and MUTE
    inverted is a loud, slow operator sitting exactly where a deliberate
    silence was - which would then sound the moment the patch was loaded
    onto a melodic channel, the one case MUTE exists to cover.  Leaving
    it alone is also what keeps the button its own inverse. }
{   An SBI is 52 bytes: a four byte signature, a 32 byte name, eleven
    register bytes and five extended ones.  See doc/OPL.md, "The
    record", and tools/sbiimport.py, which reads them the same way. }
const
    LIT_SBI_SIG     = 'SBI'#$1A;
    VAL_SBI_LEN     = 52;

{   The eleven registers, INTERLEAVED - modulator, carrier, modulator,
    carrier.  Our record groups each operator's five together, so the
    de-interleave happens here and ReadOper still does the unpacking. }
    VAL_SBI_MOD     = 36;
    VAL_SBI_CAR     = 37;
    VAL_SBI_C0      = 46;

{   The extended five.  Present in the AdLib bank variant, absent or
    junk in plenty of files that still call themselves SBI. }
    VAL_SBI_PERC    = 47;
    VAL_SBI_TRANS   = 48;
    VAL_SBI_PNOTE   = 49;

{   The AdLib bank numbers percussion by hardware channel rather than
    by our role byte, so it is translated rather than copied. }
function RoleFromSBI(const AByte: Byte; out ARole: TFMRole): Boolean;
    begin
    Result:= True;

    case AByte of
         6: ARole:= morBD;
         7: ARole:= morSD;
         8: ARole:= morTOM;
         9: ARole:= morTC;
        10: ARole:= morHH;
        else
            Result:= False;
        end;
    end;

{   Five consecutive bytes is what ReadOper wants and five alternate
    bytes is what an SBI has. }
procedure ReadSBIOper(var AOp: TFMOper; const ARaw: TBytes;
        const AStart: Integer);
    var
    five: TBytes;
    i: Integer;

    begin
    SetLength(five, 5);

    for i:= 0 to 4 do
        five[i]:= ARaw[AStart + (i * 2)];

    ReadOper(AOp, five, 0);
    end;

procedure TInsDesignerFMVocFrame.ButtonImportClick(Sender: TObject);
    var
    m: TMemoryStream;
    raw: TBytes;
    notes: string;
    nm: string;
    role: TFMRole;
    t: ShortInt;
    i: Integer;

    begin
    if  FChanging or (not Assigned(FFPatch)) then
        Exit;

    if  not InsDesignerMainDMod.OpenDialog4.Execute then
        Exit;

    m:= TMemoryStream.Create;
    try
        m.LoadFromFile(InsDesignerMainDMod.OpenDialog4.FileName);

        if  m.Size < VAL_SBI_LEN then
            begin
            ShowMessage(Format('That file is %d bytes.  An SBI'
                    + ' instrument is %d.', [m.Size, VAL_SBI_LEN]));
            Exit;
            end;

        SetLength(raw, m.Size);
        Move(PByte(m.Memory)[0], raw[0], m.Size);

        finally
        m.Free;
        end;

    if  (Chr(raw[0]) + Chr(raw[1]) + Chr(raw[2]) + Chr(raw[3]))
            <> LIT_SBI_SIG then
        begin
        ShowMessage('That file does not start with the SBI'
                + ' signature.');
        Exit;
        end;

    notes:= '';

{   The name, to the first NUL, then trimmed to what our meta holds. }
    nm:= '';
    for i:= 4 to 35 do
        begin
        if  raw[i] = 0 then
            Break;
        nm:= nm + Chr(raw[i]);
        end;

    nm:= Trim(nm);
    if  nm = '' then
        nm:= ChangeFileExt(ExtractFileName(
                InsDesignerMainDMod.OpenDialog4.FileName), '');

    if  Length(nm) > VAL_META_LEN then
        begin
        notes:= notes + Format('  Name "%s" trimmed to %d characters.'
                + LineEnding, [nm, VAL_META_LEN]);
        nm:= Copy(nm, 1, VAL_META_LEN);
        end;

    ReadSBIOper(FFPatch.Modulator, raw, VAL_SBI_MOD);
    ReadSBIOper(FFPatch.Carrier, raw, VAL_SBI_CAR);

    FFPatch.Feedback:= (raw[VAL_SBI_C0] shr 1) and $07;
    FFPatch.Additive:= (raw[VAL_SBI_C0] and $01) <> 0;

    if  (raw[VAL_SBI_C0] and $F0) <> 0 then
        notes:= notes + Format('  $C0 high nibble is $%X - OPL3 output'
                + ' enables, which this core ignores.' + LineEnding,
                [raw[VAL_SBI_C0] shr 4]);

    if  (FFPatch.Modulator.WaveSpare <> 0)
            or (FFPatch.Carrier.WaveSpare <> 0) then
        notes:= notes + '  A waveform byte has bits above the low two.'
                + '  Those are OPL3 and truncate here, so the shape'
                + ' will not be the one drawn.' + LineEnding;

{   The extended five, believed only where they look sane. }
    FFPatch.Role:= morMelodic;
    FFPatch.FixedNote:= 0;
    FFPatch.Transpose:= 0;

    if  RoleFromSBI(raw[VAL_SBI_PERC], role) then
        FFPatch.Role:= role
    else if raw[VAL_SBI_PERC] <> 0 then
        notes:= notes + Format('  Extended byte 47 is %d, which is not'
                + ' a percussion voice - ignored, imported as melodic.'
                + LineEnding, [raw[VAL_SBI_PERC]]);

    t:= ShortInt(raw[VAL_SBI_TRANS]);
    if  (t >= -36) and (t <= 36) then
        FFPatch.Transpose:= t
    else
        notes:= notes + Format('  Extended transpose %d is outside any'
                + ' plausible range - ignored.' + LineEnding, [t]);

    if  (FFPatch.Role <> morMelodic) and (raw[VAL_SBI_PNOTE] > 0)
            and (raw[VAL_SBI_PNOTE] < 128) then
        FFPatch.FixedNote:= raw[VAL_SBI_PNOTE];

    FFPatch.Meta:= nm;

    Initialise;
    Touch;

{   Said on every success rather than once in a document.  A rule
    nobody sees at the moment it matters is not a rule. }
    ShowMessage(Format('Imported "%s".' + LineEnding + LineEnding
            + '%sThis project distributes no patch it did not build,'
            + ' so an imported instrument is for your own work and'
            + ' must not be shipped in a bank.', [nm, notes]));
    end;

procedure TInsDesignerFMVocFrame.ButtonInvertClick(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    InvertOper(FFPatch.Carrier);

    if  TwoOperators(FFPatch.Role) then
        InvertOper(FFPatch.Modulator);

    ShowOper(0);
    ShowOper(1);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.SpinFixedChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.FixedNote:= SpinFixed.Value and $7F;
    ShowFixed;

{   The clash is between this note and the partner's, so moving it is
    what makes the message appear and go away again. }
    ShowRole;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.SpinTransChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.Transpose:= SpinTrans.Value;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.SpinFineChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.FineTune:= SpinFine.Value;
    ShowFine;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboFeedbackChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.Feedback:= ComboFeedback.ItemIndex and $07;
    Touch;
    end;

{   Both radios fire, so the state is read rather than inferred from which
    one called. }
procedure TInsDesignerFMVocFrame.RadioConnChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    FFPatch.Additive:= RadioAdditive.Checked;

{   The melodic hint says which way the operators are wired, so it changes
    with this. }
    ShowRole;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboMultChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.Mult:= TComboBox(Sender).ItemIndex;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboWaveChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.Wave:= TComboBox(Sender).ItemIndex;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.SpinLevelChange(Sender: TObject);
    var
    i: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);

    OperOf(Sender)^.Level:= FLevel[i].Value and $3F;
    FLevelTx[i].Caption:= Format('(%.2f dB)',
            [-VAL_DB_LEVEL * (FLevel[i].Value and $3F)]);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.TrackScaleChange(Sender: TObject);
    var
    i: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);

{   The position is the musical order; the record wants the chip's, which
    has 1 and 2 swapped.  See VAL_KSLSWAP. }
    OperOf(Sender)^.KSL:= VAL_KSLSWAP[FScale[i].Position and $03];
    FScaleTx[i].Caption:= '('
            + LIT_KSL[FScale[i].Position and $03] + ')';

    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboAtkChange(Sender: TObject);
    var
    i, v: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);
    v:= 15 - FAtk[i].ItemIndex;

    OperOf(Sender)^.Attack:= v;
    FAtkTx[i].Caption:= RateText(v);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboDcyChange(Sender: TObject);
    var
    i, v: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);
    v:= 15 - FDcy[i].ItemIndex;

    OperOf(Sender)^.Decay:= v;
    FDcyTx[i].Caption:= RateText(v);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboSusChange(Sender: TObject);
    var
    i, v: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);
    v:= 15 - FSus[i].ItemIndex;

    OperOf(Sender)^.Sustain:= v;
    FSusTx[i].Caption:= Format('(%.0f dB)', [-VAL_DB_SUS * v]);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.ComboRelChange(Sender: TObject);
    var
    i, v: Integer;

    begin
    if  FChanging then
        Exit;

    i:= IndexOf(Sender);
    v:= 15 - FRel[i].ItemIndex;

    OperOf(Sender)^.Release:= v;
    FRelTx[i].Caption:= RateText(v);

    Touch;
    end;

procedure TInsDesignerFMVocFrame.CheckSustChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.Sustaining:= TCheckBox(Sender).Checked;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.CheckKSRChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.KSR:= TCheckBox(Sender).Checked;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.CheckAMChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.Tremolo:= TCheckBox(Sender).Checked;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.CheckVibChange(Sender: TObject);
    begin
    if  FChanging then
        Exit;

    OperOf(Sender)^.Vibrato:= TCheckBox(Sender).Checked;
    Touch;
    end;

procedure TInsDesignerFMVocFrame.Unprepare;
    begin

    end;

procedure TInsDesignerFMVocFrame.Initialise;
    begin
    FChanging:= True;
    try
        BuildMaps;
        FillLists;

        EditMeta.Text:= Copy(FPatch.Meta, 1, VAL_META_LEN);
        SpinIndex.Value:= FPatch.Index + 1;

        if  not (FPatch is TFMVocPatch) then
            begin
            FFPatch:= nil;
            Exit;
            end;

        FFPatch:= FPatch as TFMVocPatch;

        ComboRole.ItemIndex:= Ord(FFPatch.Role);

        SpinFixed.Value:= FFPatch.FixedNote;
        SpinTrans.Value:= FFPatch.Transpose;
        SpinFine.Value:= FFPatch.FineTune;

        ComboFeedback.ItemIndex:= FFPatch.Feedback and $07;

        RadioAdditive.Checked:= FFPatch.Additive;
        RadioFM.Checked:= not FFPatch.Additive;

        ShowFixed;
        ShowFine;
        ShowOper(0);
        ShowOper(1);
        ShowRole;

        finally
        FChanging:= False;
        end;
    end;

end.
