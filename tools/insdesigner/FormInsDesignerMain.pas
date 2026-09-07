unit FormInsDesignerMain;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, InsDesignerTypes, Forms, Controls, Graphics, Dialogs,
    ComCtrls, Menus, ExtCtrls;

const
{   The four tree roots, built in FormCreate rather than carried in the
    .lfm's Items.Data blob.  Named because TopLvlItems[1] meaning "the
    sample root" is exactly the kind of positional assumption that put
    sample patches under a voice patch the first time round. }
    IDX_ROOT_VOICES  = 0;
    IDX_ROOT_SAMPLES = 1;
    IDX_ROOT_FM      = 2;
    IDX_ROOT_DEVICES = 3;

type

    { TInsDesignerMainForm }

    TInsDesignerMainForm = class(TForm)
        Panel1: TPanel;
        Splitter1: TSplitter;
        ToolBar1: TToolBar;
        ToolButton1: TToolButton;
        ToolButton2: TToolButton;
        TreeView1: TTreeView;
        procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
        procedure FormCreate(Sender: TObject);
        procedure TreeView1SelectionChanged(Sender: TObject);
    private
        function  FindPatchNode(const APatch: TPatch): TTreeNode;

    public
    	procedure InitialiseVoiceBank(const ABank: TPatchBank);
        procedure AddVoicePatch(const APatch: TPatch);

        procedure InitialiseSampleBank(const ABank: TPatchBank);
        procedure AddSamplePatch(const APatch: TPatch);

        procedure InitialiseFMVocBank(const ABank: TPatchBank);
        procedure AddFMVocPatch(const APatch: TPatch);

        procedure AddDeviceMap(const APatch: TPatch);

        procedure SelectPatch(const APatch: TPatch);
        procedure UpdatePatchNode(const APatch: TPatch);
        procedure RefreshCaptions;
        procedure UpdateTitle;

    end;

var
    InsDesignerMainForm: TInsDesignerMainForm;

implementation

{$R *.lfm}

uses
    DModInsDesignerMain;

{	What a node says: the name, the index, and a star if it has been
    changed since the last save.

    The index is there because it is the thing that has to line up with the
    channel map - a patch called BASS is not useful when the map says voice
    patch 3 and you cannot see which one that is.

    Shown from ONE, matching the spinner in the editor beside it and the
    device grid.  The record on the wire is still numbered from zero; that
    is the format's business and not the reader's. }
function PatchCaption(const APatch: TPatch): string;
    begin
    if  APatch is TDeviceMap then
        Result:= APatch.Meta
    else
        Result:= Format('%s (%d)', [APatch.Meta, APatch.Index + 1]);

    if  APatch.Dirty then
        Result:= Result + ' *';
    end;

{ TInsDesignerMainForm }

{	The roots, and the one child that is not a patch bank entry.

    Devices holds a single Mapping node because the channel map and the
    drum map are one thing: the drum map is read only by a channel the
    channel map marks PERKEY, and which patch table an entry indexes is
    decided by that channel's device.  Two nodes could be defaulted
    apart; one cannot. }
procedure TInsDesignerMainForm.FormCreate(Sender: TObject);
    begin
    TreeView1.Items.Clear;

    TreeView1.Items.Add(nil, 'Voices');
    TreeView1.Items.Add(nil, 'Samples');
    TreeView1.Items.Add(nil, 'FM');
    TreeView1.Items.Add(nil, 'Devices');

    AddDeviceMap(InsDesignerMainDMod.DeviceMap);

    UpdateTitle;
    end;

{	Name, version, and the device that is open.

    Not decoration.  A window that says nothing is a window you cannot tell
    apart from the four other builds of this program sitting in other
    folders, which is exactly the confusion this is here to end. }
{   Every way out of the program comes through here - the X, Alt-F4,
    the task bar, and File > Exit, which closes the form rather than
    terminating for exactly that reason.

    It used to be only the menu item that asked, which is the way out
    nobody takes. }
procedure TInsDesignerMainForm.FormCloseQuery(Sender: TObject;
        var CanClose: Boolean);
    begin
    CanClose:= InsDesignerMainDMod.ConfirmDiscard;
    end;

procedure TInsDesignerMainForm.UpdateTitle;
    var
    s: string;

    begin
    s:= 'InsDesigner ' + LIT_INS_VERSION;

    if  InsDesignerMainDMod.FileName <> '' then
        s:= s + ' - ' + ExtractFileName(InsDesignerMainDMod.FileName)
    else
        s:= s + ' - untitled';

    if  InsDesignerMainDMod.Modified then
        s:= s + ' *';

    Caption:= s;
    end;

procedure TInsDesignerMainForm.AddDeviceMap(const APatch: TPatch);
    var
    tn: TTreeNode;

    begin
    tn:= TreeView1.Items.AddChild(
            TreeView1.Items.TopLvlItems[IDX_ROOT_DEVICES], APatch.Meta);
    tn.Data:= APatch;

    TreeView1.Items.TopLvlItems[IDX_ROOT_DEVICES].Expand(True);
    end;

procedure TInsDesignerMainForm.InitialiseVoiceBank(const ABank: TPatchBank);
    var
    i: Integer;

	begin
    TreeView1.BeginUpdate;
    try
    	TreeView1.Items.TopLvlItems[IDX_ROOT_VOICES].DeleteChildren;

        for i:= 0 to ABank.Count - 1 do
        	AddVoicePatch(ABank[i]);

        finally
        TreeView1.EndUpdate;
        end;
    end;

procedure TInsDesignerMainForm.AddVoicePatch(const APatch: TPatch);
    var
    tn: TTreeNode;
    s: string;

    begin
    s:= PatchCaption(APatch);

    tn:= TreeView1.Items.AddChild(
            TreeView1.Items.TopLvlItems[IDX_ROOT_VOICES], s);
    tn.ImageIndex:= 2;
    tn.SelectedIndex:= 2;
    tn.Data:= APatch;

    TreeView1.Items.TopLvlItems[IDX_ROOT_VOICES].Expand(True);
	end;

procedure TInsDesignerMainForm.InitialiseSampleBank(const ABank: TPatchBank);
    var
    i: Integer;

	begin
    TreeView1.BeginUpdate;
    try
    	TreeView1.Items.TopLvlItems[IDX_ROOT_SAMPLES].DeleteChildren;

        for i:= 0 to ABank.Count - 1 do
        	AddSamplePatch(ABank[i]);

        finally
        TreeView1.EndUpdate;
        end;
	end;

procedure TInsDesignerMainForm.AddSamplePatch(const APatch: TPatch);
    var
    tn: TTreeNode;
    s: string;

    begin
    s:= PatchCaption(APatch);

    tn:= TreeView1.Items.AddChild(
            TreeView1.Items.TopLvlItems[IDX_ROOT_SAMPLES], s);
    tn.ImageIndex:= 5;
    tn.SelectedIndex:= 5;
    tn.Data:= APatch;

    TreeView1.Items.TopLvlItems[IDX_ROOT_SAMPLES].Expand(True);
	end;

procedure TInsDesignerMainForm.InitialiseFMVocBank(
        const ABank: TPatchBank);
    var
    i: Integer;

    begin
    TreeView1.BeginUpdate;
    try
        TreeView1.Items.TopLvlItems[IDX_ROOT_FM].DeleteChildren;

        for i:= 0 to ABank.Count - 1 do
            AddFMVocPatch(ABank[i]);

        finally
        TreeView1.EndUpdate;
        end;
    end;

{   The voice icon for now.  M3wP has an FM one prepared and it is not
    in res/ yet; when it arrives this is the one number to change, and
    2 is deliberately not left looking like a considered choice. }
procedure TInsDesignerMainForm.AddFMVocPatch(const APatch: TPatch);
    var
    tn: TTreeNode;
    s: string;

    begin
    s:= PatchCaption(APatch);

    tn:= TreeView1.Items.AddChild(
            TreeView1.Items.TopLvlItems[IDX_ROOT_FM], s);
    tn.ImageIndex:= 2;
    tn.SelectedIndex:= 2;
    tn.Data:= APatch;

    TreeView1.Items.TopLvlItems[IDX_ROOT_FM].Expand(True);
    end;

{	Selecting a patch in the tree is what opens it for editing.  The
    root nodes carry no patch, so they simply do nothing. }
procedure TInsDesignerMainForm.TreeView1SelectionChanged(Sender: TObject);
    var
    tn: TTreeNode;

    begin
    tn:= TreeView1.Selected;

    if  (not Assigned(tn))
    or  (not Assigned(tn.Data)) then
        Exit;

    InsDesignerMainDMod.OpenPatch(TPatch(tn.Data));
    end;

function TInsDesignerMainForm.FindPatchNode(const APatch: TPatch): TTreeNode;
    var
    i: Integer;

    begin
    for i:= 0 to TreeView1.Items.Count - 1 do
        if  TreeView1.Items[i].Data = Pointer(APatch) then
            begin
            Result:= TreeView1.Items[i];
            Exit;
            end;

    Result:= nil;
    end;

procedure TInsDesignerMainForm.SelectPatch(const APatch: TPatch);
    var
    tn: TTreeNode;

    begin
    tn:= FindPatchNode(APatch);

    if  Assigned(tn) then
        TreeView1.Selected:= tn;
    end;

{	Called from the frames as the name or the index is typed, so the tree
    says what the editor says rather than what it said when the patch was
    created. }
procedure TInsDesignerMainForm.UpdatePatchNode(const APatch: TPatch);
    var
    tn: TTreeNode;
    s: string;

    begin
    tn:= FindPatchNode(APatch);

    if  not Assigned(tn) then
        Exit;

    s:= PatchCaption(APatch);

{   Assigning the same text still repaints and still fires the tree's own
    notifications, and this runs on every keystroke. }
    if  tn.Text <> s then
        tn.Text:= s;
    end;

{	Every node at once - after a load, or after a save has cleared the
    stars. }
procedure TInsDesignerMainForm.RefreshCaptions;
    var
    i: Integer;

    begin
    TreeView1.BeginUpdate;
    try
        for i:= 0 to TreeView1.Items.Count - 1 do
            if  Assigned(TreeView1.Items[i].Data) then
                TreeView1.Items[i].Text:=
                        PatchCaption(TPatch(TreeView1.Items[i].Data));

        finally
        TreeView1.EndUpdate;
        end;
    end;

end.

