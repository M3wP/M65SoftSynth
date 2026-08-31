unit DModInsDesignerMain;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, InsDesignerTypes, Controls, Menus, ActnList, Dialogs,
    FrameInsDesignerPatch;

type
    { TInsDesignerMainDMod }

    TInsDesignerMainDMod = class(TDataModule)
        ActEditVoiceNew: TAction;
        ActFileAttchMID: TAction;
        ActEditSampleNew: TAction;
        ActionList1: TActionList;
        ImgLstItems: TImageList;
        ImgLstWave: TImageList;
        MainMenu1: TMainMenu;
        MenuItem1: TMenuItem;
        MenuItem2: TMenuItem;
        MenuItem3: TMenuItem;
        MenuItem4: TMenuItem;
        MenuItem5: TMenuItem;
        MenuItem6: TMenuItem;
        MenuItem7: TMenuItem;
        OpenDialog1: TOpenDialog;
        OpenDialog2: TOpenDialog;
        procedure ActEditSampleNewExecute(Sender: TObject);
        procedure ActEditVoiceNewExecute(Sender: TObject);
        procedure ActFileAttchMIDExecute(Sender: TObject);
        procedure ActFileAttchMIDUpdate(Sender: TObject);
        procedure DataModuleCreate(Sender: TObject);
    private
    	FVoiceBank: TPatchBank;
    	FSampleBank: TPatchBank;
        FActiveFrame: TInsDesignerPatchFrame;
        FActivePatch: TPatch;

    protected
        procedure ReleaseActiveFrame;
        procedure InitialiseActiveFrame;

        procedure CreateNewVoicePatch;
        procedure CreateNewSamplePatch;

    public
        procedure OpenPatch(const APatch: TPatch);

    end;

var
    InsDesignerMainDMod: TInsDesignerMainDMod;

implementation

{$R *.lfm}

uses
   	Forms, FrameInsDesignerVoice, FrameInsDesignerSample, FormInsDesignerMain;


const
  	LIT_TOK_M65B_ID: AnsiString = 'M65B';

{ TInsDesignerMainDMod }

procedure TInsDesignerMainDMod.DataModuleCreate(Sender: TObject);
	begin
    FVoiceBank:= TPatchBank.Create;
    FSampleBank:= TPatchBank.Create;
	end;

procedure TInsDesignerMainDMod.ReleaseActiveFrame;
	begin
    if  Assigned(FActiveFrame) then
    	begin
        FActiveFrame.Unprepare;
        FActiveFrame.Visible:= False;
        FActiveFrame.Parent:= nil;
        FActiveFrame.Free;

        FActiveFrame:= nil;
        end;

    FActivePatch:= nil;
    end;

{	Open a patch for editing.  Called from the tree selection, so it is
    also how a newly created patch gets its editor. }
procedure TInsDesignerMainDMod.OpenPatch(const APatch: TPatch);
	begin
    if  (not Assigned(APatch))
    or  (APatch = FActivePatch) then
        Exit;

    ReleaseActiveFrame;

    if  APatch is TVoicePatch then
    	Application.CreateForm(TInsDesignerVoiceFrame, FActiveFrame)
    else if APatch is TSamplePatch then
    	Application.CreateForm(TInsDesignerSampleFrame, FActiveFrame)
    else
        Exit;

    FActivePatch:= APatch;
    FActiveFrame.Prepare(APatch);

    InitialiseActiveFrame;
    end;

procedure TInsDesignerMainDMod.InitialiseActiveFrame;
	begin
    if  Assigned(FActiveFrame) then
        begin
    	FActiveFrame.Initialise;
        FActiveFrame.Align:= alClient;
        FActiveFrame.Parent:= InsDesignerMainForm.Panel1;
        FActiveFrame.Visible:= True;
        end;
    end;

procedure TInsDesignerMainDMod.CreateNewVoicePatch;
    var
    vp: TVoicePatch;

    begin
    vp:= TVoicePatch.Create;
    vp.Index:= FVoiceBank.Count;
    vp.Meta:= 'Patch ' + IntToStr(FVoiceBank.Count + 1);

    FVoiceBank.Add(vp);

    InsDesignerMainForm.AddVoicePatch(vp);
    InsDesignerMainForm.SelectPatch(vp);
	end;

procedure TInsDesignerMainDMod.CreateNewSamplePatch;
    var
    sp: TSamplePatch;

    begin
    sp:= TSamplePatch.Create;
    sp.Index:= FSampleBank.Count;
    sp.Meta:= 'Patch ' + IntToStr(FSampleBank.Count + 1);

    FSampleBank.Add(sp);

    InsDesignerMainForm.AddSamplePatch(sp);
    InsDesignerMainForm.SelectPatch(sp);
	end;

procedure TInsDesignerMainDMod.ActEditVoiceNewExecute(Sender: TObject);
	begin
    CreateNewVoicePatch;
	end;

procedure TInsDesignerMainDMod.ActEditSampleNewExecute(Sender: TObject);
	begin
    CreateNewSamplePatch;
	end;

procedure TInsDesignerMainDMod.ActFileAttchMIDExecute(Sender: TObject);
    var
    i: Integer;
    f,
    s: TMemoryStream;

    begin
    if  OpenDialog1.Execute then
        begin
        f:= TMemoryStream.Create;
        try
            f.LoadFromFile(OpenDialog1.FileName);
            f.Position:= f.Size;

            s:= TMemoryStream.Create;
            try
                for i:= 0 to FVoiceBank.Count - 1 do
                	FVoiceBank[i].WriteDataAdd(s);

                for i:= 0 to FSampleBank.Count - 1 do
                	FSampleBank[i].WriteDataAdd(s);

                s.Position:= 0;

                f.Write(LIT_TOK_M65B_ID[1], 4);

                f.WriteByte((s.Size and $FF000000) shr 24);
                f.WriteByte((s.Size and $FF0000) shr 16);
                f.WriteByte((s.Size and $FF00) shr 8);
                f.WriteByte(s.Size and $FF);

                f.CopyFrom(s, s.Size);

             	finally
                s.Free;
                end;

         	f.SaveToFile(ChangeFileExt(OpenDialog1.FileName, '.mma'));

        	finally
            f.Free;
            end;
        end;
    end;

procedure TInsDesignerMainDMod.ActFileAttchMIDUpdate(Sender: TObject);
	begin
    ActFileAttchMID.Enabled:= (FVoiceBank.Count > 0) or (FSampleBank.Count > 0);
	end;

end.

