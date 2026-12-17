unit DModInsDesignerMain;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, InsDesignerTypes, InsDesignerRecords, Controls, Menus,
    ActnList, Dialogs, FrameInsDesignerPatch;

type
    { TInsDesignerMainDMod }

    TInsDesignerMainDMod = class(TDataModule)
        ActEditVoiceNew: TAction;
        ActFileAttchMID: TAction;
        ActEditSampleNew: TAction;
        ActEditFMVocNew: TAction;
        ActFileNew: TAction;
        ActFileOpen: TAction;
        ActFileSave: TAction;
        ActFileSaveAs: TAction;
        ActFileExit: TAction;
        ActHelpAbout: TAction;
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
        MenuItem8: TMenuItem;
        MenuItem9: TMenuItem;
        MenuItem10: TMenuItem;
        MenuItem11: TMenuItem;
        MenuItem12: TMenuItem;
        MenuItem13: TMenuItem;
        MenuItem14: TMenuItem;
        MenuItem15: TMenuItem;
        OpenDialog1: TOpenDialog;
        OpenDialog2: TOpenDialog;
        OpenDialog3: TOpenDialog;
        OpenDialog4: TOpenDialog;
        SaveDialog1: TSaveDialog;
        procedure ActEditFMVocNewExecute(Sender: TObject);
        procedure ActEditSampleNewExecute(Sender: TObject);
        procedure ActEditVoiceNewExecute(Sender: TObject);
        procedure ActFileAttchMIDExecute(Sender: TObject);
        procedure ActFileAttchMIDUpdate(Sender: TObject);
        procedure ActFileExitExecute(Sender: TObject);
        procedure ActFileNewExecute(Sender: TObject);
        procedure ActFileOpenExecute(Sender: TObject);
        procedure ActFileSaveAsExecute(Sender: TObject);
        procedure ActFileSaveExecute(Sender: TObject);
        procedure ActFileSaveUpdate(Sender: TObject);
        procedure ActHelpAboutExecute(Sender: TObject);
        procedure DataModuleCreate(Sender: TObject);
        procedure DataModuleDestroy(Sender: TObject);
    private
    	FVoiceBank: TPatchBank;
    	FSampleBank: TPatchBank;
        FFMVocBank: TPatchBank;
        FDeviceMap: TDeviceMap;
        FActiveFrame: TInsDesignerPatchFrame;
        FActivePatch: TPatch;

        FFileName: string;

{       Records this build does not understand - a reserved $50 chip
        global, or a page a later version added.  Kept verbatim from the
        file that was opened and written back out, so that opening and
        saving is never a way of losing somebody's data.

        $30 used to be the example here and no longer is; FM patches
        have a bank of their own above. }
        FUnknown: TInsRecordList;

    protected
        procedure ReleaseActiveFrame;
        procedure InitialiseActiveFrame;

        procedure CreateNewVoicePatch;
        procedure CreateNewSamplePatch;
        procedure CreateNewFMVocPatch;

        procedure BuildRecords(const AList: TInsRecordList);
        procedure FreeBanks;
        procedure Rebuild;

        function  SaveNow: Boolean;

    public
        procedure OpenPatch(const APatch: TPatch);

        function  Modified: Boolean;

{       Public because the main form's OnCloseQuery asks it.  Every
        way out of the program goes through there, so the question
        cannot live entirely inside the data module's own actions. }
        function  ConfirmDiscard: Boolean;

        procedure NewDevice;
        procedure LoadDevice(const AFileName: string);
        procedure SaveDevice(const AFileName: string);

        property  FileName: string read FFileName;

        property  DeviceMap: TDeviceMap read FDeviceMap;
        property  VoiceBank: TPatchBank read FVoiceBank;
        property  SampleBank: TPatchBank read FSampleBank;
        property  FMVocBank: TPatchBank read FFMVocBank;

    end;

var
    InsDesignerMainDMod: TInsDesignerMainDMod;

implementation

{$R *.lfm}

uses
   	Forms, FrameInsDesignerVoice, FrameInsDesignerSample,
    FrameInsDesignerDevice, FrameInsDesignerFMVoc, FormInsDesignerMain;


{ TInsDesignerMainDMod }

procedure TInsDesignerMainDMod.DataModuleCreate(Sender: TObject);
	begin
    FVoiceBank:= TPatchBank.Create;
    FSampleBank:= TPatchBank.Create;
    FFMVocBank:= TPatchBank.Create;

{   There is exactly one device map per file, so it exists from the start
    rather than being created on demand.  The data module is built before
    the main form, so this must not touch the tree - the form asks for it
    in its own FormCreate. }
    FDeviceMap:= TDeviceMap.Create;

    FUnknown:= TInsRecordList.Create(True);
	end;

procedure TInsDesignerMainDMod.DataModuleDestroy(Sender: TObject);
	begin
    FreeBanks;

    FUnknown.Free;
    FDeviceMap.Free;
    FFMVocBank.Free;
    FSampleBank.Free;
    FVoiceBank.Free;
	end;

{	Everything the editor holds, as one record list, in the order both
    file formats want it: the device map first, then the voices, then the
    samples, then the FM patches.

    The order is not cosmetic.  M65D must precede M65B because loadPatches
    in src/rene.s reads records until the FILE runs out rather than until
    its own chunk does, so anything after M65B is swallowed as patch data.
    It is also what makes this tool's .syx byte-identical to the one
    mkbank.py builds from the same .mma, which is how the two
    implementations check each other. }
procedure TInsDesignerMainDMod.BuildRecords(const AList: TInsRecordList);
    var
    i: Integer;

    begin
    FDeviceMap.AddRecords(AList);

    for i:= 0 to FVoiceBank.Count - 1 do
        FVoiceBank[i].AddRecords(AList);

    for i:= 0 to FSampleBank.Count - 1 do
        FSampleBank[i].AddRecords(AList);

    for i:= 0 to FFMVocBank.Count - 1 do
        FFMVocBank[i].AddRecords(AList);

{   Last, and untouched.  Cloned because the list being built owns what goes
    into it and these have to survive being saved more than once. }
    for i:= 0 to FUnknown.Count - 1 do
        AList.Add(FUnknown[i].Clone);
    end;

{	The banks hold their patches but do not own them - TPatchBank is a plain
    list - so clearing one is not enough. }
procedure TInsDesignerMainDMod.FreeBanks;
    var
    i: Integer;

    begin
    for i:= 0 to FVoiceBank.Count - 1 do
        FVoiceBank[i].Free;

    for i:= 0 to FSampleBank.Count - 1 do
        FSampleBank[i].Free;

    for i:= 0 to FFMVocBank.Count - 1 do
        FFMVocBank[i].Free;

    FVoiceBank.Clear;
    FSampleBank.Clear;
    FFMVocBank.Clear;
    end;

procedure TInsDesignerMainDMod.Rebuild;
	begin
    InsDesignerMainForm.InitialiseVoiceBank(FVoiceBank);
    InsDesignerMainForm.InitialiseSampleBank(FSampleBank);
    InsDesignerMainForm.InitialiseFMVocBank(FFMVocBank);
    InsDesignerMainForm.RefreshCaptions;
    InsDesignerMainForm.UpdateTitle;
	end;

{	Anything changed since the last save.  Dirty is set by the editing
    frames and cleared by SaveDevice, so this is the same question the
    asterisks in the tree are answering. }
function TInsDesignerMainDMod.Modified: Boolean;
    var
    i: Integer;

    begin
    Result:= True;

    if  FDeviceMap.Dirty then
        Exit;

    for i:= 0 to FVoiceBank.Count - 1 do
        if  FVoiceBank[i].Dirty then
            Exit;

    for i:= 0 to FSampleBank.Count - 1 do
        if  FSampleBank[i].Dirty then
            Exit;

    for i:= 0 to FFMVocBank.Count - 1 do
        if  FFMVocBank[i].Dirty then
            Exit;

    Result:= False;
    end;

{   Save to the file we have, or ask for one.  Returns False when the
    work is still unsaved afterwards - which is what a cancelled Save
    As means, and the caller has to treat that as "do not proceed"
    rather than as a save. }
function TInsDesignerMainDMod.SaveNow: Boolean;
	begin
    if  FFileName = '' then
        ActFileSaveAs.Execute
    else
        SaveDevice(FFileName);

    Result:= not Modified;
	end;

{   Asked before anything that would lose the configuration - New,
    Open, and leaving.  True means go ahead.

    Three answers rather than two.  The old question was "discard
    those changes?" with Yes and No, which offers to throw the work
    away or to stay put and never offers the thing somebody standing
    in this dialog almost always wants. }
function TInsDesignerMainDMod.ConfirmDiscard: Boolean;
	begin
    Result:= True;

    if  not Modified then
        Exit;

    case MessageDlg('Unsaved changes',
            'This configuration has been changed since it was last'
            + ' saved.' + LineEnding
            + 'Save it before continuing?',
            mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
        mrYes:
{           A cancelled Save As leaves the work unsaved, and going on
            regardless would discard it after being asked to keep it -
            the one outcome nobody chose. }
            Result:= SaveNow;

        mrNo:
            Result:= True;

        else
            Result:= False;
        end;
	end;

procedure TInsDesignerMainDMod.NewDevice;
	begin
    ReleaseActiveFrame;
    FreeBanks;

    FDeviceMap.Reset;
    FDeviceMap.Dirty:= False;

    FUnknown.Clear;
    FFileName:= '';

    Rebuild;
	end;

{	Open a device, from either container.

    WHICH container is decided by the first byte and not by the extension.
    A system exclusive stream begins $F0 and nothing else does; a name is a
    hint and the bytes are the fact.  It matters because a .syx renamed by
    somebody's mail client should still open. }
procedure TInsDesignerMainDMod.LoadDevice(const AFileName: string);
    var
    f: TMemoryStream;
    recs: TInsRecordList;

    begin
    f:= TMemoryStream.Create;
    try
        f.LoadFromFile(AFileName);

        if  (f.Size > 0)
        and (PByte(f.Memory)^ = $F0) then
            recs:= ReadSysEx(f)
        else
            recs:= ReadMMA(f);

        try
            ReleaseActiveFrame;
            FreeBanks;

            FDeviceMap.Reset;
            FUnknown.Clear;

            ApplyRecords(recs, FDeviceMap, FVoiceBank, FSampleBank,
                    FFMVocBank, FUnknown);

{   Freshly read is not changed. }
            FDeviceMap.Dirty:= False;

            FFileName:= AFileName;

            Rebuild;

            finally
            recs.Free;
            end;

        finally
        f.Free;
        end;
    end;

{	Save as system exclusive - the container that carries a device and
    nothing else, which is why it is the one the editor saves in.  An .mma
    would need a song to staple the chunks to, and a bank has no song. }
procedure TInsDesignerMainDMod.SaveDevice(const AFileName: string);
    var
    i: Integer;
    recs: TInsRecordList;
    f: TMemoryStream;

    begin
    recs:= TInsRecordList.Create(True);
    try
        BuildRecords(recs);

        f:= TMemoryStream.Create;
        try
            WriteSysEx(recs, f, False);
            f.SaveToFile(AFileName);

            finally
            f.Free;
            end;

        finally
        recs.Free;
        end;

    FFileName:= AFileName;

    FDeviceMap.Dirty:= False;

    for i:= 0 to FVoiceBank.Count - 1 do
        FVoiceBank[i].Dirty:= False;

    for i:= 0 to FSampleBank.Count - 1 do
        FSampleBank[i].Dirty:= False;

    for i:= 0 to FFMVocBank.Count - 1 do
        FFMVocBank[i].Dirty:= False;

    InsDesignerMainForm.RefreshCaptions;
    InsDesignerMainForm.UpdateTitle;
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
    else if APatch is TFMVocPatch then
    	Application.CreateForm(TInsDesignerFMVocFrame, FActiveFrame)
    else if APatch is TDeviceMap then
    	Application.CreateForm(TInsDesignerDeviceFrame, FActiveFrame)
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
    vp.Dirty:= True;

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
    sp.Dirty:= True;

    FSampleBank.Add(sp);

    InsDesignerMainForm.AddSamplePatch(sp);
    InsDesignerMainForm.SelectPatch(sp);
	end;

{   A new FM patch.  Thirty two is the ceiling and not a guess -
    _benitoNotePatch masks the program number with #$1F, so a thirty
    third patch would be loaded and then indexed as the first.

    The bank is refused rather than silently wrapped, because a patch
    that overwrites another one is far harder to notice than a patch
    that was never created. }
procedure TInsDesignerMainDMod.CreateNewFMVocPatch;
    var
    fp: TFMVocPatch;

    begin
    if  FFMVocBank.Count >= VAL_FMV_NUMPTCH then
        begin
        MessageDlg('No room for another FM patch',
                'The OPL takes ' + IntToStr(VAL_FMV_NUMPTCH)
                + ' patches, and this configuration already has them all.',
                mtInformation, [mbOK], 0);

        Exit;
        end;

    fp:= TFMVocPatch.Create;
    fp.Index:= FFMVocBank.Count;
    fp.Meta:= 'Patch ' + IntToStr(FFMVocBank.Count + 1);
    fp.Dirty:= True;

    FFMVocBank.Add(fp);

    InsDesignerMainForm.AddFMVocPatch(fp);
    InsDesignerMainForm.SelectPatch(fp);
    end;

procedure TInsDesignerMainDMod.ActEditFMVocNewExecute(Sender: TObject);
    begin
    CreateNewFMVocPatch;
    end;

procedure TInsDesignerMainDMod.ActEditVoiceNewExecute(Sender: TObject);
	begin
    CreateNewVoicePatch;
	end;

procedure TInsDesignerMainDMod.ActEditSampleNewExecute(Sender: TObject);
	begin
    CreateNewSamplePatch;
	end;

{	Append both chunks to a copy of the MIDI file. }
procedure TInsDesignerMainDMod.ActFileAttchMIDExecute(Sender: TObject);
    var
    src,
    dst: TMemoryStream;
    recs: TInsRecordList;

    begin
    if  not OpenDialog1.Execute then
        Exit;

    recs:= TInsRecordList.Create(True);
    try
        BuildRecords(recs);

        src:= TMemoryStream.Create;
        try
            src.LoadFromFile(OpenDialog1.FileName);

            dst:= TMemoryStream.Create;
            try
                WriteMMA(recs, src, dst);

                dst.SaveToFile(
                        ChangeFileExt(OpenDialog1.FileName, '.mma'));

                finally
                dst.Free;
                end;

            finally
            src.Free;
            end;

        finally
        recs.Free;
        end;
    end;

{	Always available now - there is always a device map to write, even
    when no patch has been created. }
procedure TInsDesignerMainDMod.ActFileAttchMIDUpdate(Sender: TObject);
	begin
    ActFileAttchMID.Enabled:= True;
	end;

procedure TInsDesignerMainDMod.ActFileNewExecute(Sender: TObject);
	begin
    if  ConfirmDiscard then
        NewDevice;
	end;

procedure TInsDesignerMainDMod.ActFileOpenExecute(Sender: TObject);
	begin
    if  not ConfirmDiscard then
        Exit;

    if  not OpenDialog3.Execute then
        Exit;

    try
        LoadDevice(OpenDialog3.FileName);

        except
        on E: Exception do
            begin
{   A load that threw part way through leaves half a device in the banks,
    which would be a far worse thing to hand back than an empty one. }
            NewDevice;

            MessageDlg('Cannot open this file', E.Message, mtError,
                    [mbOK], 0);
            end;
        end;
	end;

procedure TInsDesignerMainDMod.ActFileSaveExecute(Sender: TObject);
	begin
    if  FFileName = '' then
        ActFileSaveAs.Execute
    else
        SaveDevice(FFileName);
	end;

procedure TInsDesignerMainDMod.ActFileSaveUpdate(Sender: TObject);
	begin
    ActFileSave.Enabled:= Modified;

{   The star in the title tracks the same answer, and this is the one thing
    that runs whenever the action list is idle. }
    InsDesignerMainForm.UpdateTitle;
	end;

procedure TInsDesignerMainDMod.ActHelpAboutExecute(Sender: TObject);
	begin
    MessageDlg('About InsDesigner',
            'InsDesigner ' + LIT_INS_VERSION + LineEnding
            + 'Instrument and device designer for Rene and Delia,'
            + LineEnding + 'the MEGA65 network MIDI synthesiser.'
            + LineEnding + LineEnding
            + 'Copyright (c) 2026 Daniel England (M3wP).'
            + LineEnding + 'Free for non-commercial use; commercial use'
            + LineEnding + 'needs a licence - see LICENSE.',
            mtInformation, [mbOK], 0);
	end;

procedure TInsDesignerMainDMod.ActFileSaveAsExecute(Sender: TObject);
	begin
    if  FFileName <> '' then
        SaveDialog1.FileName:= ChangeFileExt(FFileName, '.syx');

    if  SaveDialog1.Execute then
        SaveDevice(SaveDialog1.FileName);
	end;

{   Close the window rather than terminating, so the question lives in
    exactly one place however somebody leaves - the menu, the X, or
    Alt-F4.  Application.Terminate skips CloseQuery, so asking here as
    well would have asked twice. }
procedure TInsDesignerMainDMod.ActFileExitExecute(Sender: TObject);
	begin
    InsDesignerMainForm.Close;
	end;

end.

