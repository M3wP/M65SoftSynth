unit FrameInsDesignerSample;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Spin,
    Buttons, FrameInsDesignerPatch, InsDesignerTypes;

type

    { TInsDesignerSampleFrame }

    TInsDesignerSampleFrame = class(TInsDesignerPatchFrame)
        CheckBox1: TCheckBox;
        ComboBox5: TComboBox;
        Edit1: TEdit;
        Edit2: TEdit;
        Label1: TLabel;
        Label10: TLabel;
        Label2: TLabel;
        Label3: TLabel;
        Label4: TLabel;
        Label5: TLabel;
        Label6: TLabel;
        Label7: TLabel;
        Label9: TLabel;
        SpeedButton1: TSpeedButton;
        SpeedButton2: TSpeedButton;
        SpinEdit1: TSpinEdit;
        SpinEdit2: TSpinEdit;
        SpinEdit3: TSpinEdit;
        SpinEdit4: TSpinEdit;
        SpinEdit5: TSpinEdit;
        procedure CheckBox1Change(Sender: TObject);
        procedure ComboBox5Change(Sender: TObject);
        procedure Edit1Change(Sender: TObject);
        procedure SpeedButton1Click(Sender: TObject);
        procedure SpeedButton2Click(Sender: TObject);
        procedure SpinEdit1Change(Sender: TObject);
        procedure SpinEdit2Change(Sender: TObject);
        procedure SpinEdit3Change(Sender: TObject);
        procedure SpinEdit4Change(Sender: TObject);
        procedure SpinEdit5Change(Sender: TObject);
    private
     	FChanging: Boolean;
  		FSPatch: TSamplePatch;

  	public
   		procedure Unprepare; override;

    	procedure Initialise; override;
    end;

implementation

{$R *.lfm}

uses
    FormInsDesignerMain, DModInsDesignerMain;


{ TInsDesignerSampleFrame }

procedure TInsDesignerSampleFrame.SpeedButton2Click(Sender: TObject);
    var
    m: TMemoryStream;

    begin
    if  InsDesignerMainDMod.OpenDialog2.Execute then
    	begin
        m:= TMemoryStream.Create;
        try
           	m.LoadFromFile(InsDesignerMainDMod.OpenDialog2.FileName);

{           There used to be a 65,535 byte limit here, and worse than the
            limit was that it failed SILENTLY - the file was chosen, nothing
            happened, and nothing said why.

            The limit came from the record size field being sixteen bits.
            That is still true of one RECORD, but a sample is now split
            across as many as it needs, so it no longer binds the sample. }
            if  m.Size > 0 then
                begin
            	SetLength(FSPatch.Data, m.Size);
            	Move(PByte(m.Memory)[0], FSPatch.Data[0], m.Size);

                Edit2.Text:= IntToStr(m.Size);

                FSPatch.Dirty:= True;
                end;

        	finally
            m.Free;
            end;
        end;
    end;

procedure TInsDesignerSampleFrame.SpinEdit1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.Index:= SpinEdit1.Value - 1;
    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    InsDesignerMainForm.UpdatePatchNode(FSPatch);
	end;

procedure TInsDesignerSampleFrame.SpinEdit2Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.Key:= SpinEdit2.Value;
	end;

procedure TInsDesignerSampleFrame.SpinEdit3Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.Rate:= SpinEdit3.Value;
	end;

procedure TInsDesignerSampleFrame.SpinEdit4Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

   	FSPatch.LoopStart:= SpinEdit4.Value;
	end;

procedure TInsDesignerSampleFrame.SpinEdit5Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.LoopLen:= SpinEdit5.Value;
	end;

procedure TInsDesignerSampleFrame.SpeedButton1Click(Sender: TObject);
	begin
    SetLength(FSPatch.Data, 0);
    Edit2.Text:= IntToStr(0);
	end;

procedure TInsDesignerSampleFrame.Edit1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.Meta:= Edit1.Text;
    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    InsDesignerMainForm.UpdatePatchNode(FSPatch);
	end;

procedure TInsDesignerSampleFrame.ComboBox5Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

    FSPatch.Depth:= TSampleDepth(ComboBox5.ItemIndex);
	end;

procedure TInsDesignerSampleFrame.CheckBox1Change(Sender: TObject);
	begin
    if  FChanging then
        Exit;

    FSPatch.Dirty:= True;
    InsDesignerMainForm.UpdatePatchNode(FSPatch);

	FSPatch.Signed:= CheckBox1.Checked;
	end;

procedure TInsDesignerSampleFrame.Unprepare;
	begin

	end;

procedure TInsDesignerSampleFrame.Initialise;
	begin
    FChanging:= True;
    try
        Edit1.Text:= Copy(FPatch.Meta, 1, 8);
        SpinEdit1.Value:= FPatch.Index + 1;

        if  not (FPatch is TSamplePatch) then
            begin
            FSPatch:= nil;
    	    Exit;
            end;

        FSPatch:= FPatch as TSamplePatch;

        SpinEdit2.Value:= FSPatch.Key;
        SpinEdit3.Value:= FSPatch.Rate;
        ComboBox5.ItemIndex:= Ord(FSPatch.Depth);
        SpinEdit4.Value:= FSPatch.LoopStart;
        SpinEdit5.Value:= FSPatch.LoopLen;
        CheckBox1.Checked:= FSPatch.Signed;

        Edit2.Text:= IntToStr(Length(FSPatch.Data));

    	finally
        Fchanging:= False;
        end;
    end;

end.

