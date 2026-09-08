unit FrameInsDesignerVoice;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
    InsDesignerTypes, FrameInsDesignerPatch, Grids, ValEdit, ComCtrls, Buttons,
    Spin, VirtualTrees;

type

    { TInsDesignerVoiceFrame }

    TInsDesignerVoiceFrame = class(TInsDesignerPatchFrame)
        ComboBox1: TComboBox;
        ComboBox2: TComboBox;
        ComboBox3: TComboBox;
        ComboBox4: TComboBox;
        ComboBox5: TComboBox;
        ComboBox6: TComboBox;
        Edit1: TEdit;
        Label1: TLabel;
        Label10: TLabel;
        Label2: TLabel;
        Label3: TLabel;
        Label4: TLabel;
        Label5: TLabel;
        Label6: TLabel;
        Label7: TLabel;
        Label8: TLabel;
        Label9: TLabel;
        SpeedButton1: TSpeedButton;
        SpeedButton2: TSpeedButton;
        SpeedButton3: TSpeedButton;
        SpeedButton4: TSpeedButton;
        SpinEdit1: TSpinEdit;
        VirtualStringTree1: TVirtualStringTree;
        VirtualStringTree2: TVirtualStringTree;
        procedure ComboBox1Change(Sender: TObject);
        procedure ComboBox2Change(Sender: TObject);
        procedure ComboBox3Change(Sender: TObject);
        procedure ComboBox4Change(Sender: TObject);
        procedure ComboBox5Change(Sender: TObject);
        procedure ComboBox6Change(Sender: TObject);
        procedure Edit1Change(Sender: TObject);
        procedure SpeedButton1Click(Sender: TObject);
        procedure SpeedButton2Click(Sender: TObject);
        procedure SpeedButton3Click(Sender: TObject);
        procedure SpeedButton4Click(Sender: TObject);
        procedure VirtualStringTree1DblClick(Sender: TObject);
        procedure VirtualStringTree2DblClick(Sender: TObject);
        procedure VirtualStringTree2GetText(Sender: TBaseVirtualTree;
            Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType;
            var CellText: String);
        procedure SpinEdit1Change(Sender: TObject);
        procedure VirtualStringTree1AfterCellPaint(Sender: TBaseVirtualTree;
            TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
            const CellRect: TRect);
        procedure VirtualStringTree1GetHint(Sender: TBaseVirtualTree;
            Node: PVirtualNode; Column: TColumnIndex;
            var LineBreakStyle: TVTTooltipLineBreakStyle; var HintText: String);
        procedure VirtualStringTree1GetText(Sender: TBaseVirtualTree;
            Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType;
            var CellText: String);
    private
        FChanging: Boolean;
    	FVPatch: TVoicePatch;

        function  SelectedWaveEntry: Integer;
        procedure RefreshWaveTable;
        function  EditWaveEntry(var AEntry: TWaveEntry): Boolean;

        function  SelectedPulseEntry: Integer;
        procedure RefreshPulseTable;
        function  EditPulseEntry(var AEntry: TPulseEntry): Boolean;
    public
     	procedure Unprepare; override;

      	procedure Initialise; override;
    end;

implementation

{$R *.lfm}

uses
    FormInsDesignerMain, DModInsDesignerMain, FormInsDesignerWave, FormInsDesignerPulse;

{ TInsDesignerVoiceFrame }

{	Index of the focused wave table row, or -1. }
function TInsDesignerVoiceFrame.SelectedWaveEntry: Integer;
    var
    n: PVirtualNode;

    begin
    Result:= -1;

    if  not Assigned(FVPatch) then
        Exit;

    n:= VirtualStringTree1.FocusedNode;

    if  not Assigned(n) then
        Exit;

    if  Integer(n^.Index) <= High(FVPatch.WaveTable) then
        Result:= Integer(n^.Index);
    end;

procedure TInsDesignerVoiceFrame.RefreshWaveTable;
    begin
    VirtualStringTree1.RootNodeCount:= Length(FVPatch.WaveTable);
    VirtualStringTree1.Invalidate;
    end;

{	Run the entry dialog over AEntry.  True if it was accepted. }
function TInsDesignerVoiceFrame.EditWaveEntry(var AEntry: TWaveEntry): Boolean;
    begin
    if  not Assigned(InsDesignerWaveForm) then
        Application.CreateForm(TInsDesignerWaveForm, InsDesignerWaveForm);

    InsDesignerWaveForm.LoadEntry(AEntry);

    Result:= InsDesignerWaveForm.ShowModal = mrOk;

    if  Result then
        InsDesignerWaveForm.SaveEntry(AEntry);
    end;

{	Edit the focused entry. }
procedure TInsDesignerVoiceFrame.VirtualStringTree1DblClick(Sender: TObject);
    var
    i: Integer;

    begin
    i:= SelectedWaveEntry;

    if  i < 0 then
        Exit;

    if  EditWaveEntry(FVPatch.WaveTable[i]) then
        RefreshWaveTable;
    end;

{	Delete the focused entry, and move any jump that pointed past it.

    Jump ($FF) targets are absolute indices, so deleting an entry above
    which a jump lands silently retargets it one entry late - which in a
    looping patch means the loop drifts every time you edit.  A jump that
    pointed AT the deleted entry is left where it is, and so now points at
    whatever moved up into that slot, which is the sane reading. }
procedure TInsDesignerVoiceFrame.SpeedButton1Click(Sender: TObject);
    var
    i, j: Integer;

    begin
    i:= SelectedWaveEntry;

    if  i < 0 then
        Exit;

    for j:= i to High(FVPatch.WaveTable) - 1 do
        FVPatch.WaveTable[j]:= FVPatch.WaveTable[j + 1];

    SetLength(FVPatch.WaveTable, Length(FVPatch.WaveTable) - 1);
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    for j:= 0 to High(FVPatch.WaveTable) do
        if  (FVPatch.WaveTable[j].Left = $FF)
        and (FVPatch.WaveTable[j].Right > i) then
            Dec(FVPatch.WaveTable[j].Right);

    RefreshWaveTable;
    end;

{	Append a new entry.  It defaults to Saw + Gate, which matches what the
    synth falls back to when a patch has no wave table at all - leaving GATE
    clear is the classic way to end up with a silent voice. }
procedure TInsDesignerVoiceFrame.SpeedButton2Click(Sender: TObject);
    var
    we: TWaveEntry;

    begin
    if  not Assigned(FVPatch) then
        Exit;

    we.Left:= $21;
    we.Right:= $00;

    if  EditWaveEntry(we) then
        begin
        SetLength(FVPatch.WaveTable, Length(FVPatch.WaveTable) + 1);
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);
        FVPatch.WaveTable[High(FVPatch.WaveTable)]:= we;

        RefreshWaveTable;
        end;
    end;

{	The pulse table, in the same idiom as the wave table beside it -
    double click a row to edit, the right hand buttons to add and
    delete. }
function TInsDesignerVoiceFrame.SelectedPulseEntry: Integer;
    var
    n: PVirtualNode;

    begin
    Result:= -1;

    if  not Assigned(FVPatch) then
        Exit;

    n:= VirtualStringTree2.FocusedNode;

    if  not Assigned(n) then
        Exit;

    if  Integer(n^.Index) <= High(FVPatch.PulseTable) then
        Result:= Integer(n^.Index);
    end;

procedure TInsDesignerVoiceFrame.RefreshPulseTable;
    begin
    VirtualStringTree2.RootNodeCount:= Length(FVPatch.PulseTable);
    VirtualStringTree2.Invalidate;
    end;

function TInsDesignerVoiceFrame.EditPulseEntry(
        var AEntry: TPulseEntry): Boolean;
    begin
    if  not Assigned(InsDesignerPulseForm) then
        Application.CreateForm(TInsDesignerPulseForm, InsDesignerPulseForm);

    InsDesignerPulseForm.LoadEntry(AEntry);

    Result:= InsDesignerPulseForm.ShowModal = mrOk;

    if  Result then
        InsDesignerPulseForm.SaveEntry(AEntry);
    end;

procedure TInsDesignerVoiceFrame.VirtualStringTree2DblClick(Sender: TObject);
    var
    i: Integer;

    begin
    i:= SelectedPulseEntry;

    if  i < 0 then
        Exit;

    if  EditPulseEntry(FVPatch.PulseTable[i]) then
        RefreshPulseTable;
    end;

{	Append.  A new entry defaults to Set $800 - a square, which is what
    the synth seats when a patch has no pulse table at all, so adding a
    first entry changes nothing until you say what it should be. }
procedure TInsDesignerVoiceFrame.SpeedButton4Click(Sender: TObject);
    var
    pe: TPulseEntry;

    begin
    if  not Assigned(FVPatch) then
        Exit;

    pe.Left:= $18;
    pe.Right:= $00;

    if  EditPulseEntry(pe) then
        begin
        SetLength(FVPatch.PulseTable, Length(FVPatch.PulseTable) + 1);
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);
        FVPatch.PulseTable[High(FVPatch.PulseTable)]:= pe;

        RefreshPulseTable;
        end;
    end;

{	Delete, moving any jump that pointed past it - same reasoning as the
    wave table's. }
procedure TInsDesignerVoiceFrame.SpeedButton3Click(Sender: TObject);
    var
    i, j: Integer;

    begin
    i:= SelectedPulseEntry;

    if  i < 0 then
        Exit;

    for j:= i to High(FVPatch.PulseTable) - 1 do
        FVPatch.PulseTable[j]:= FVPatch.PulseTable[j + 1];

    SetLength(FVPatch.PulseTable, Length(FVPatch.PulseTable) - 1);
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    for j:= 0 to High(FVPatch.PulseTable) do
        if  (FVPatch.PulseTable[j].Left = $FF)
        and (FVPatch.PulseTable[j].Right > i) then
            Dec(FVPatch.PulseTable[j].Right);

    RefreshPulseTable;
    end;

procedure TInsDesignerVoiceFrame.VirtualStringTree2GetText(
    	Sender: TBaseVirtualTree; Node: PVirtualNode; Column: TColumnIndex;
    	TextType: TVSTTextType; var CellText: String);
    var
    pe: PPulseEntry;

	begin
    if  TextType = ttStatic then
        begin
        CellText:= '';
        Exit;
        end;

    pe:= @FVPatch.PulseTable[Node^.Index];

	if  Column = 0 then
        CellText:= Format('%3.3d', [Node^.Index + 1])
    else if Column = 1 then
        CellText:= PulseText(pe^)
    else if Column = 2 then
        CellText:= IntToHex(pe^.Right, 2)
	else
        CellText:= '';
	end;

procedure TInsDesignerVoiceFrame.SpinEdit1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Index:= SpinEdit1.Value - 1;
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    InsDesignerMainForm.UpdatePatchNode(FVPatch);
	end;

procedure TInsDesignerVoiceFrame.ComboBox1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Attack:= ComboBox1.ItemIndex;
	end;

procedure TInsDesignerVoiceFrame.ComboBox2Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Decay:= ComboBox2.ItemIndex;
	end;

procedure TInsDesignerVoiceFrame.ComboBox3Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Sustain:= ComboBox3.ItemIndex;
	end;

procedure TInsDesignerVoiceFrame.ComboBox4Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Release:= ComboBox4.ItemIndex;
	end;

{   Disabled in the .lfm, so this cannot fire.  Kept, with the control,
    because hrt is RESERVED rather than gone - the MEGA65's SIDs may not
    need a hard restart at all, but the byte stays put against some core
    or some chip that does, and re-enabling should be one property. }
procedure TInsDesignerVoiceFrame.ComboBox5Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.HRType:= ComboBox5.ItemIndex;
	end;

procedure TInsDesignerVoiceFrame.ComboBox6Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

{   The low nibble only.  The high one is reserved and belongs to
    whoever spends it, not to this control. }
    FVPatch.HRPulse:= (FVPatch.HRPulse and $F0)
            or (ComboBox6.ItemIndex and $0F);
	end;

procedure TInsDesignerVoiceFrame.Edit1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    FVPatch.Meta:= Edit1.Text;
    FVPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FVPatch);

    InsDesignerMainForm.UpdatePatchNode(FVPatch);
	end;

procedure TInsDesignerVoiceFrame.VirtualStringTree1AfterCellPaint(
    	Sender: TBaseVirtualTree; TargetCanvas: TCanvas; Node: PVirtualNode;
    	Column: TColumnIndex; const CellRect: TRect);
    var
    we: PWaveEntry;
    icns: array[0..8] of Integer;
    i: Integer;
    s: string;
	x: Integer;

    begin
    if  Column = 1 then
        begin
        we:= @FVPatch.WaveTable[Node^.Index];

        for i:= 0 to High(icns) do
        	icns[i]:= -1;

        i:= 0;
        s:= '';

        if  we^.Left in [$00..$0F] then
        	begin
            icns[i]:= 9;
            Inc(i);

            s:= IntToHex(we^.Left, 2);
            end
       	else if we^.Left = $FF then
            begin
            icns[i]:= 8;
            Inc(i);
            end
        else
        	begin
            if 	(we^.Left and $01) <> 0 then
                begin
                icns[i]:= 0;
                Inc(i);
                end;

            if 	(we^.Left and $02) <> 0 then
                begin
                icns[i]:= 1;
                Inc(i);
                end;

            if 	(we^.Left and $04) <> 0 then
                begin
                icns[i]:= 2;
                Inc(i);
                end;

            if 	(we^.Left and $08) <> 0 then
                begin
                icns[i]:= 3;
                Inc(i);
                end;

            if  i > 0 then
                Inc(i);

            if 	(we^.Left and $10) <> 0 then
                begin
                icns[i]:= 6;
                Inc(i);
                end;

            if 	(we^.Left and $20) <> 0 then
                begin
                icns[i]:= 5;
                Inc(i);
                end;

            if 	(we^.Left and $40) <> 0 then
                begin
                icns[i]:= 4;
                Inc(i);
                end;

            if 	(we^.Left and $80) <> 0 then
                begin
                icns[i]:= 7;
                Inc(i);
                end;
            end;

		x:= VirtualStringTree1.Header.Columns[Column].GetRect.Left + 2;
        for i:= 0 to High(icns) do
			begin
            if  icns[i] > -1 then
                InsDesignerMainDMod.ImgLstWave.Draw(TargetCanvas, x, 2, icns[i]);

            Inc(x, 16);
            end;

    	if  Length(s) > 0 then
            begin
            TargetCanvas.TextOut(96, 2, s);
            end;
        end;
	end;

procedure TInsDesignerVoiceFrame.VirtualStringTree1GetHint(
		Sender: TBaseVirtualTree; Node: PVirtualNode; Column: TColumnIndex;
    	var LineBreakStyle: TVTTooltipLineBreakStyle; var HintText: String);
	begin
    HintText:= '';
	end;

procedure TInsDesignerVoiceFrame.VirtualStringTree1GetText(
    	Sender: TBaseVirtualTree; Node: PVirtualNode; Column: TColumnIndex;
    	TextType: TVSTTextType; var CellText: String);
    var
    we: PWaveEntry;

	begin
    if  TextType = ttStatic then
        begin
        CellText:= '';
        Exit;
        end;

    we:= @FVPatch.WaveTable[Node^.Index];

	if  Column = 0 then
        CellText:= Format('%3.3d', [Node^.Index + 1])
    else if Column = 2 then
        CellText:= IntToHex(we^.Right, 2)
	else
        CellText:= '';
	end;

procedure TInsDesignerVoiceFrame.Unprepare;
	begin

	end;

procedure TInsDesignerVoiceFrame.Initialise;
    var
    i: Integer;

    begin
    FChanging:= True;
    try
        Edit1.Text:= Copy(FPatch.Meta, 1, 8);
        SpinEdit1.Value:= FPatch.Index + 1;

        if  not (FPatch is TVoicePatch) then
            begin
            FVPatch:= nil;
    	    Exit;
            end;

        FVPatch:= FPatch as TVoicePatch;

        RefreshWaveTable;
        RefreshPulseTable;

        ComboBox1.ItemIndex:= FVPatch.Attack;
        ComboBox2.ItemIndex:= FVPatch.Decay;
        ComboBox3.ItemIndex:= FVPatch.Sustain;
        ComboBox4.ItemIndex:= FVPatch.Release;

        if  FVPatch.HRType > 0 then
            ComboBox5.ItemIndex:= 1
        else
      	    ComboBox5.ItemIndex:= 0;

{       Reserved values read back as Square, which is what the engine
        does with them - so a patch written before this field meant
        anything shows the behaviour it will actually get. }
        i:= FVPatch.HRPulse and $0F;

        if  i > 2 then
            i:= 0;

        ComboBox6.ItemIndex:= i;

    	finally
        FChanging:= False;
        end;
    end;

end.

