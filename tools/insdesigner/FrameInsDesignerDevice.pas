unit FrameInsDesignerDevice;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Grids,
    InsDesignerTypes, FrameInsDesignerPatch;

type
    TSidOwners = array[0..VAL_DEV_NUMSVCE - 1] of Integer;
    TDacOwners = array[0..VAL_DEV_NUMDVCE - 1] of Integer;
    TOplOwners = array[0..8] of Integer;

    { TInsDesignerDeviceFrame }

    TInsDesignerDeviceFrame = class(TInsDesignerPatchFrame)
        Button1: TButton;
        Button2: TButton;
        Button3: TButton;
        Label1: TLabel;
        Label2: TLabel;
        StringGrid1: TStringGrid;
        procedure Button1Click(Sender: TObject);
        procedure Button2Click(Sender: TObject);
        procedure Button3Click(Sender: TObject);
        procedure StringGrid1CheckboxToggled(Sender: TObject; aCol,
            aRow: Integer; aState: TCheckboxState);
        procedure StringGrid1EditingDone(Sender: TObject);
        procedure StringGrid1GetCellHint(Sender: TObject;
                ACol, ARow: Integer; var HintText: string);
    private
        FChanging: Boolean;
        FDMap: TDeviceMap;

        procedure MapToGrid;
        procedure GridToMap;
        function  BlockedBy(const AChan: Integer;
                const ASid: TSidOwners): Integer;
        function  BlockedByOpl(const AChan: Integer;
                const AOpl: TOplOwners): Integer;
        procedure RefreshOwners;

        function  PerKeyOn(const AClass: TDeviceClass): Boolean;
    public
        procedure Bind(out ASid: TSidOwners; out ADac: TDacOwners;
                out AOPL: TOPLOwners);

        procedure Unprepare; override;
        procedure Initialise; override;
    end;

implementation

{$R *.lfm}

uses
    DModInsDesignerMain, FormInsDesignerDrums, FormInsDesignerChip;

const
{   Column order in StringGrid1.  The grid has no fixed column, so these
    are Cells[] indices directly. }
    COL_CHAN   = 0;
    COL_DEV    = 1;
    COL_VOICE  = 2;
    COL_POLY   = 3;
    COL_WIDE   = 4;
    COL_PKEY   = 5;
    COL_OWNED  = 6;

{   The Device pick list, in the order it appears in the .lfm.  Index 0 is
    "none - the channel is ignored entirely".

    Numbered from one for the reader; Instance on the wire is still 0 to 3,
    which is what the subtraction in GridToMap is for. }
    LIT_DEVNAMES: array[0..6] of string =
            ('-', 'SID 1', 'SID 2', 'SID 3', 'SID 4', 'DAC', 'OPL');

{   The first OPL voice rhythm mode takes.  It and everything above it
    go to the five percussion sounds, chip wide, the moment any channel
    is a PERKEY OPL one. }
    VAL_DEV_OPLRHY = 6;

{ TInsDesignerDeviceFrame }

{   What _benitoBindVoices makes of the map: which channel, if any, owns
    each hardware voice.  Kept deliberately in step with the synth - being
    able to see which voices a POLY channel actually ends up with, before
    the file goes near the machine, is most of the value of editing the
    map in a tool at all. }
procedure TInsDesignerDeviceFrame.Bind(out ASid: TSidOwners;
        out ADac: TDacOwners; out AOPL: TOPLOwners);
    var
    ch, v, e: Integer;

    begin
    for v:= 0 to High(ASid) do
        ASid[v]:= -1;

    for v:= 0 to High(ADac) do
        ADac[v]:= -1;

    for v:= 0 to High(AOPL) do
        AOPL[v]:= -1;

    if  not Assigned(FDMap) then
        Exit;

{   Pass one - every channel claims the single voice it names, in channel
    order, so a later channel wins a collision. }
    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        v:= FDMap.Channels[ch].Voice;

        case FDMap.Channels[ch].DevClass of
            mdcSID:
                begin
                v:= v + FDMap.Channels[ch].Instance * 3;

                if  v <= High(ASid) then
                    ASid[v]:= ch;
                end;

            mdcDAC:
                if  v <= High(ADac) then
                    ADac[v]:= ch;

{   A PERKEY OPL channel is a drum kit, and rhythm mode takes the top
    three voices for its five percussion sounds.  Claim all three HERE,
    in the first pass, so that no POLY channel can spread into them
    afterwards - which is what _benitoBindVoices does at @opl, and for
    the same reason.

    Its mapped voice is not read at all in that case.  A drum kit does
    not sit anywhere in particular; rhythm mode is CHIP GLOBAL and costs
    the whole file three melodic voices, not just this channel. }
            mdcOPL:
                if  FDMap.Channels[ch].PerKey then
                    for e:= VAL_DEV_OPLRHY to High(AOPL) do
                        AOPL[e]:= ch
                else if v <= High(AOPL) then
                    AOPL[v]:= ch;
            end;
        end;

{   Pass two - a POLY channel then takes the voices after its own, up to
    the end of its own SID chip unless WIDE, stopping at the first one
    another channel already holds.  That is where the voice count comes
    from: there is none in the map, only whatever is left lying next to
    the channel. }
    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        if  (not FDMap.Channels[ch].Poly)
        or  (not (FDMap.Channels[ch].DevClass in [mdcSID, mdcOPL])) then
            Continue;


        if  FDMap.Channels[ch].DevClass = mdcSID then
            begin
	        v:= FDMap.Channels[ch].Voice + FDMap.Channels[ch].Instance * 3;

            if  v > High(ASid) then
                Continue;

            if  FDMap.Channels[ch].Wide then
                e:= High(ASid)
            else
                e:= v - (v mod 3) + 2;

            while v < e do
                begin
                Inc(v);

                if  ASid[v] >= 0 then
                    Break;

                ASid[v]:= ch;
                end;
            end
       	else
        	begin
            v:= FDMap.Channels[ch].Voice;

            if  v > High(AOPL) then
                Continue;

            e:= High(AOPL);

            while v < e do
                begin
                Inc(v);

                if  AOPL[v] >= 0 then
                    Break;

                AOPL[v]:= ch;
                end;
            end;
        end;
    end;

procedure TInsDesignerDeviceFrame.MapToGrid;
    var
    ch, i: Integer;
    e: TChannelEntry;

    begin
    FChanging:= True;
    try
        for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
            begin
            e:= FDMap.Channels[ch];

{   Channels 1 to 16, as every DAW shows them.  The column is read only
    and GridToMap walks the rows by position, so nothing reads this back. }
            StringGrid1.Cells[COL_CHAN, ch + 1]:= IntToStr(ch + 1);

            case e.DevClass of
                mdcSID: i:= 1 + e.Instance;
                mdcDAC: i:= 5;
                mdcOPL: i:= 6;
                else    i:= 0;
                end;

            if  i > High(LIT_DEVNAMES) then
                i:= 0;

            StringGrid1.Cells[COL_DEV, ch + 1]:= LIT_DEVNAMES[i];
            StringGrid1.Cells[COL_VOICE, ch + 1]:= IntToStr(e.Voice + 1);

            if  e.Poly then
                StringGrid1.Cells[COL_POLY, ch + 1]:= '1'
            else
                StringGrid1.Cells[COL_POLY, ch + 1]:= '0';

            if  e.Wide then
                StringGrid1.Cells[COL_WIDE, ch + 1]:= '1'
            else
                StringGrid1.Cells[COL_WIDE, ch + 1]:= '0';

            if  e.PerKey then
                StringGrid1.Cells[COL_PKEY, ch + 1]:= '1'
            else
                StringGrid1.Cells[COL_PKEY, ch + 1]:= '0';
            end;

        finally
        FChanging:= False;
        end;

    RefreshOwners;
    end;

{	The Selects column is a sentence and the column is not wide enough for
    one, which is the whole reason it needs a hint.  Answered here rather
    than left to goTruncCellHints because that only fires when the LCL
    measures the text as overflowing, and with AutoFillColumns the width it
    measures against is not the one on screen. }
procedure TInsDesignerDeviceFrame.StringGrid1GetCellHint(Sender: TObject;
        ACol, ARow: Integer; var HintText: string);
    begin
    if  (ACol = COL_OWNED)
    and (ARow >= 1) then
        HintText:= StringGrid1.Cells[ACol, ARow];

{   The device cell on an OPL row answers the two things the grid has no
    room to say and which are true of every such row, so cell text would
    only be the same sentence written out sixteen times.  Both are the
    same fact underneath: there is one OPL. }
    if  (ACol = COL_DEV)
    and (ARow >= 1)
    and Assigned(FDMap)
    and (FDMap.Channels[ARow - 1].DevClass = mdcOPL) then
        HintText:= 'The OPL is one chip of nine voices.  WIDE has'
                + ' nothing to reach past, and CC 10 has nothing to'
                + ' pan - OPL2 is mono and the mixer takes it as one'
                + ' signal.';
    end;

procedure TInsDesignerDeviceFrame.GridToMap;
    var
    ch, i, v: Integer;

    begin
    if  FChanging
    or  (not Assigned(FDMap)) then
        Exit;

    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        i:= 0;

        while (i <= High(LIT_DEVNAMES))
        and   (LIT_DEVNAMES[i] <> StringGrid1.Cells[COL_DEV, ch + 1]) do
            Inc(i);

        if  i > High(LIT_DEVNAMES) then
            i:= 0;

        FDMap.Channels[ch].Instance:= 0;

        case i of
            0:  FDMap.Channels[ch].DevClass:= mdcNone;

            5:  FDMap.Channels[ch].DevClass:= mdcDAC;
            6:  FDMap.Channels[ch].DevClass:= mdcOPL;

            else
                begin
                FDMap.Channels[ch].DevClass:= mdcSID;
                FDMap.Channels[ch].Instance:= i - 1;
                end;
            end;

{   Back to zero based for the map byte.  Defaulting to 1 means an empty
    or unparseable cell lands on voice 0 rather than wrapping to 15, which
    is what a bare "and $0F" on -1 would have done. }
        v:= StrToIntDef(StringGrid1.Cells[COL_VOICE, ch + 1], 1) - 1;

        if  v < 0 then
            v:= 0;

        FDMap.Channels[ch].Voice:= v and $0F;

        FDMap.Channels[ch].Poly:= StringGrid1.Cells[COL_POLY, ch + 1] = '1';
        FDMap.Channels[ch].Wide:= StringGrid1.Cells[COL_WIDE, ch + 1] = '1';
        FDMap.Channels[ch].PerKey:= StringGrid1.Cells[COL_PKEY, ch + 1] = '1';
        end;

    FDMap.Dirty:= True;
    end;

{   The last column, and the reason the grid is worth having: what each
    channel actually ends up owning once the POLY spread and the
    collisions have been resolved. }
procedure TInsDesignerDeviceFrame.RefreshOwners;
    var
    sid: TSidOwners;
    dac: TDacOwners;
    opl: TOPLOwners;
    ch, v, b: Integer;
    s: string;
    n: Integer;

    begin
    Bind(sid, dac, opl);

    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        begin
        s:= '';
        n:= 0;

        case FDMap.Channels[ch].DevClass of
            mdcSID:
                for v:= 0 to High(sid) do
                    if  sid[v] = ch then
                        begin
                        if  n > 0 then
                            s:= s + ',';

                        s:= s + IntToStr(v + 1);
                        Inc(n);
                        end;

            mdcDAC:
                for v:= 0 to High(dac) do
                    if  dac[v] = ch then
                        begin
                        if  n > 0 then
                            s:= s + ',';

                        s:= s + IntToStr(v + 1);
                        Inc(n);
                        end;

            mdcOPL:
                for v:= 0 to High(opl) do
                    if  opl[v] = ch then
                        begin
                        if  n > 0 then
                            s:= s + ',';

                        s:= s + IntToStr(v + 1);
                        Inc(n);
                        end;
        	end;

        if  FDMap.Channels[ch].DevClass = mdcNone then
            s:= 'ignored'
        else if n = 0 then
            s:= 'NOTHING - the map has it taken'
        else if n = 1 then
            s:= 'voice ' + s
        else
            s:= 'voices ' + s;

{   A POLY channel that stopped short, and who stopped it.

    Without this the row just reads "voice 1" and looks like POLY did
    nothing - so the natural move is to fiddle with THIS channel, when the
    fix is always to repoint the one named here at a chip nobody is using.
    Four channels can drive all twelve voices; the default map is what
    makes that look impossible. }
        if  (n > 0)
        and (FDMap.Channels[ch].Poly)
        and (FDMap.Channels[ch].DevClass = mdcSID) then
            begin
            b:= BlockedBy(ch, sid);

            if  b >= 0 then
                s:= s + '  - blocked by channel ' + IntToStr(b + 1);
            end;

{   The same for the OPL, which needs its own because the spread has no
    chip boundary - see BlockedByOpl.

    Nearly always the blocker is a drum kit and the real answer is that
    rhythm mode has the top three, so say which it was.  Otherwise the
    row reads "voices 1,2,3 - blocked by channel 10" and sends you to
    channel 10 looking for a voice number that is not written there. }
        if  (n > 0)
        and (FDMap.Channels[ch].Poly)
        and (FDMap.Channels[ch].DevClass = mdcOPL) then
            begin
            b:= BlockedByOpl(ch, opl);

            if  b >= 0 then
                begin
                s:= s + '  - blocked by channel ' + IntToStr(b + 1);

                if  FDMap.Channels[b].PerKey then
                    s:= s + '''s rhythm mode';
                end;
            end;

{   A melodic OPL channel pointed into the top three while something
    else has turned rhythm mode on.

    Both ways round are wrong and only one of them looks it.  If the
    kit is on a lower channel this row reads "NOTHING - the map has it
    taken", which is true and unhelpful.  If the kit is on a HIGHER
    channel this row wins the binding and reads "voice 7" - and the
    voice still will not sound, because herbieRhythm has dropped KEY-ON
    on it and the percussion writes go to the same registers.  So this
    is said whatever the row otherwise says. }
        if  (FDMap.Channels[ch].DevClass = mdcOPL)
        and (not FDMap.Channels[ch].PerKey)
        and (FDMap.Channels[ch].Voice >= VAL_DEV_OPLRHY)
        and (FDMap.Channels[ch].Voice <= High(opl))
        and (PerKeyOn(mdcOPL)) then
            s:= s + '  - rhythm mode has OPL voices '
                    + IntToStr(VAL_DEV_OPLRHY + 1) + ' to '
                    + IntToStr(High(opl) + 1);

{   WIDE lifts a SID channel past the end of its own chip.  The OPL is
    one chip, so there is nothing on the far side of it to reach. }
        if  (FDMap.Channels[ch].DevClass = mdcOPL)
        and (FDMap.Channels[ch].Wide) then
            s:= s + '  (WIDE does nothing here - the OPL is one chip)';

        if  (n > 0)
        and (FDMap.Channels[ch].PerKey)
        and (Length(FDMap.Drums) = 0) then
            s:= s + '  (PERKEY, drum map is empty)';

        StringGrid1.Cells[COL_OWNED, ch + 1]:= s;
        end;
    end;

{   The channel holding the voice a POLY spread ran into, or -1 if it
    stopped for an honest reason - the end of its own chip, or the end of
    the bank when WIDE.

    Mirrors pass two of _benitoBindVoices exactly: the spread walks upward
    from its own voice and halts at the first one already claimed. }
function TInsDesignerDeviceFrame.BlockedBy(const AChan: Integer;
        const ASid: TSidOwners): Integer;
    var
    v, e: Integer;

    begin
    Result:= -1;

    v:= FDMap.Channels[AChan].Voice + FDMap.Channels[AChan].Instance * 3;

    if  v > High(ASid) then
        Exit;

    if  FDMap.Channels[AChan].Wide then
        e:= High(ASid)
    else
        e:= v - (v mod 3) + 2;

    while v < e do
        begin
        Inc(v);

{   A free voice means the spread was not stopped by anybody. }
        if  ASid[v] < 0 then
            Exit;

{   Voices this same channel owns are its own footprint, so walk THROUGH
    them.  Stopping at the first claimed voice would report nothing at all
    for a channel that spread one voice and was then blocked at the next -
    which is the most common case there is. }
        if  ASid[v] <> AChan then
            begin
            Result:= ASid[v];
            Exit;
            end;
        end;
    end;

{   The channel holding the voice an OPL POLY spread ran into, or -1.

    Its own function rather than a flag on BlockedBy, because the two
    spreads differ in what the limit IS.  A SID channel stops at the end
    of its own chip because the filter and the master volume are shared
    per chip and WIDE is what lifts that; the OPL is one chip of nine,
    so the limit is simply the last voice and WIDE means nothing.

    Mirrors the second OPL pass of _benitoBindVoices. }
function TInsDesignerDeviceFrame.BlockedByOpl(const AChan: Integer;
        const AOpl: TOplOwners): Integer;
    var
    v: Integer;

    begin
    Result:= -1;

    v:= FDMap.Channels[AChan].Voice;

    if  v > High(AOpl) then
        Exit;

    while v < High(AOpl) do
        begin
        Inc(v);

        if  AOpl[v] < 0 then
            Exit;

{   Walk THROUGH this channel's own footprint - same reason BlockedBy
    does, which is written out there. }
        if  AOpl[v] <> AChan then
            begin
            Result:= AOpl[v];
            Exit;
            end;
        end;
    end;

function TInsDesignerDeviceFrame.PerKeyOn(const AClass: TDeviceClass): Boolean;
    var
    ch: Integer;

    begin
    Result:= False;

    for ch:= 0 to VAL_DEV_NUMCHAN - 1 do
        if  (FDMap.Channels[ch].PerKey)
        and (FDMap.Channels[ch].DevClass = AClass) then
            begin
            Result:= True;
            Exit;
            end;
    end;

procedure TInsDesignerDeviceFrame.StringGrid1EditingDone(Sender: TObject);
    begin
    GridToMap;
    RefreshOwners;
    end;

procedure TInsDesignerDeviceFrame.StringGrid1CheckboxToggled(Sender: TObject;
        aCol, aRow: Integer; aState: TCheckboxState);
    begin
    GridToMap;
    RefreshOwners;
    end;

{   The drum map, reached from the channel map rather than sitting beside
    it, because that is the actual relationship: it is read only by a
    channel this grid marks PERKEY, and which patch table an entry indexes
    is decided by that channel's device. }
procedure TInsDesignerDeviceFrame.Button1Click(Sender: TObject);
    begin
    if  not Assigned(InsDesignerDrumsForm) then
        Application.CreateForm(TInsDesignerDrumsForm, InsDesignerDrumsForm);

    InsDesignerDrumsForm.LoadMap(FDMap, PerKeyOn(mdcSID),
            PerKeyOn(mdcDAC), PerKeyOn(mdcOPL));

    if  InsDesignerDrumsForm.ShowModal = mrOk then
        begin
        InsDesignerDrumsForm.SaveMap(FDMap);
        FDMap.Dirty:= True;

        RefreshOwners;
        end;
    end;

{   Back to the arrangement the synth powers up with.  Both maps at once -
    a channel marked PERKEY reads the drum map, so resetting one without
    the other leaves a map that contradicts itself. }
procedure TInsDesignerDeviceFrame.Button2Click(Sender: TObject);
    begin
    if  MessageDlg('Reset mapping',
            'Put the channel map back to the default arrangement and empty '
            + 'the drum map?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
        Exit;

    FDMap.Reset;
    FDMap.Dirty:= True;

    MapToGrid;
    end;

{   The chip settings, reached from the channel map for the same reason
    the drum map is - rhythm mode is derived from THIS grid, and the
    dialog says so, so the two belong within one click of each other.

    RefreshOwners afterwards because the settings can change what the
    owner column ought to say: nothing in the $50 record moves a voice,
    but a reader who has just been told rhythm mode is on will look
    straight back at the grid to see what it cost. }
procedure TInsDesignerDeviceFrame.Button3Click(Sender: TObject);
    begin
    if  not Assigned(InsDesignerChipForm) then
        Application.CreateForm(TInsDesignerChipForm,
                InsDesignerChipForm);

    InsDesignerChipForm.LoadMap(FDMap);

    if  InsDesignerChipForm.ShowModal = mrOk then
        begin
        InsDesignerChipForm.SaveMap(FDMap);
        FDMap.Dirty:= True;

        RefreshOwners;
        end;
    end;

procedure TInsDesignerDeviceFrame.Unprepare;
    begin
    GridToMap;
    end;

procedure TInsDesignerDeviceFrame.Initialise;
    begin
    if  not (FPatch is TDeviceMap) then
        begin
        FDMap:= nil;
        Exit;
        end;

    FDMap:= FPatch as TDeviceMap;

    StringGrid1.RowCount:= VAL_DEV_NUMCHAN + 1;

    MapToGrid;
    end;

end.
