unit FormInsDesignerMain;

{$MODE DELPHI}
{$H+}

interface

uses
    Classes, SysUtils, InsDesignerTypes, Forms, Controls, Graphics, Dialogs,
    ComCtrls, Menus, ExtCtrls;

const
{   The three tree roots, built in FormCreate rather than carried in the
    .lfm's Items.Data blob.  Named because TopLvlItems[1] meaning "the
    sample root" is exactly the kind of positional assumption that put
    sample patches under a voice patch the first time round. }
    IDX_ROOT_VOICES  = 0;
    IDX_ROOT_SAMPLES = 1;
    IDX_ROOT_DEVICES = 2;

type

    { TInsDesignerMainForm }

    TInsDesignerMainForm = class(TForm)
        Panel1: TPanel;
        Splitter1: TSplitter;
        ToolBar1: TToolBar;
        ToolButton1: TToolButton;
        ToolButton2: TToolButton;
        TreeView1: TTreeView;
        procedure FormCreate(Sender: TObject);
        procedure TreeView1SelectionChanged(Sender: TObject);
    private
        function  FindPatchNode(const APatch: TPatch): TTreeNode;

    public
    	procedure InitialiseVoiceBank(const ABank: TPatchBank);
        procedure AddVoicePatch(const APatch: TPatch);

        procedure InitialiseSampleBank(const ABank: TPatchBank);
        procedure AddSamplePatch(const APatch: TPatch);

        procedure AddDeviceMap(const APatch: TPatch);

        procedure SelectPatch(const APatch: TPatch);

    end;

var
    InsDesignerMainForm: TInsDesignerMainForm;

implementation

{$R *.lfm}

uses
    DModInsDesignerMain;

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
    TreeView1.Items.Add(nil, 'Devices');

    AddDeviceMap(InsDesignerMainDMod.DeviceMap);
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
    if APatch.Dirty then
    	s:= APatch.Meta + ' *'
    else
      	s:= APatch.Meta;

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
    if APatch.Dirty then
    	s:= APatch.Meta + ' *'
    else
      	s:= APatch.Meta;

    tn:= TreeView1.Items.AddChild(
            TreeView1.Items.TopLvlItems[IDX_ROOT_SAMPLES], s);
    tn.ImageIndex:= 5;
    tn.SelectedIndex:= 5;
    tn.Data:= APatch;

    TreeView1.Items.TopLvlItems[IDX_ROOT_SAMPLES].Expand(True);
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

end.

