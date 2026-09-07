unit FormInsDesignerWave;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Buttons,
    Spin, InsDesignerTypes;

type

    { TInsDesignerWaveForm }

    TInsDesignerWaveForm = class(TForm)
        Button1: TButton;
        Button2: TButton;
        Button3: TButton;
        Button4: TButton;
        Button5: TButton;
        CheckBox1: TCheckBox;
        CheckBox2: TCheckBox;
        CheckBox3: TCheckBox;
        CheckBox4: TCheckBox;
        CheckBox5: TCheckBox;
        CheckBox6: TCheckBox;
        CheckBox7: TCheckBox;
        CheckBox8: TCheckBox;
        ComboBox1: TComboBox;
        Edit1: TEdit;
        Label1: TLabel;
        Label2: TLabel;
        Label3: TLabel;
        Label4: TLabel;
        Label5: TLabel;
        Label6: TLabel;
        Label7: TLabel;
        RadioButton1: TRadioButton;
        RadioButton2: TRadioButton;
        RadioButton3: TRadioButton;
        SpinEdit1: TSpinEdit;
        procedure Button3Click(Sender: TObject);
        procedure Button4Click(Sender: TObject);
        procedure RadioButton1Change(Sender: TObject);
    private

    public
        procedure LoadEntry(const AEntry: TWaveEntry);
        procedure SaveEntry(var AEntry: TWaveEntry);

    end;

var
    InsDesignerWaveForm: TInsDesignerWaveForm;

implementation

{$R *.lfm}

uses
	FormInsDesignerAbsNote, FormInsDesignerRelNote;

{	Was in InsDesignerTypes, which meant the model unit pulled in the whole
    LCL for one widget helper called from this file alone - and a model that
    cannot compile without a GUI cannot be tested without one either. }
procedure EnableControls(const AEnable: Boolean;
    	const AControls: array of TControl);
    var
    i: Integer;

    begin
    for i:= 0 to High(AControls) do
    	AControls[i].Enabled:= AEnable;
	end;

{	Parse a hex byte.  The original inline version mapped 'A' to 0 rather
    than 10, so any entry with a hex letter in it came out wrong. }
function HexByte(const AText: string): Byte;
    var
    i, v: Integer;
    c: Char;

    begin
    Result:= 0;

    for i:= 1 to Length(AText) do
        begin
        c:= UpCase(AText[i]);

        if  (c >= '0') and (c <= '9') then
            v:= Ord(c) - Ord('0')
        else if (c >= 'A') and (c <= 'F') then
            v:= Ord(c) - Ord('A') + 10
        else
            Continue;

        Result:= (Result shl 4) or v;
        end;
    end;

{	Populate the dialog from an existing entry. }
procedure TInsDesignerWaveForm.LoadEntry(const AEntry: TWaveEntry);
    var
    b: Byte;

    begin
    Edit1.Text:= IntToHex(AEntry.Right, 2);
    SpinEdit1.Value:= 1;
    ComboBox1.ItemIndex:= 0;
    b:= 0;

    if  AEntry.Left = $FF then
        begin
        RadioButton2.Checked:= True;

{       Shown 1 based, to match the row numbers in the list.  The
        stored byte is the engine's index and stays 0 based. }
        SpinEdit1.Value:= AEntry.Right + 1;
        end
    else if AEntry.Left <= $0F then
        begin
        RadioButton1.Checked:= True;

        if  AEntry.Left < ComboBox1.Items.Count then
            ComboBox1.ItemIndex:= AEntry.Left;
        end
    else
        begin
        RadioButton3.Checked:= True;
        b:= AEntry.Left;
        end;

    CheckBox1.Checked:= (b and $01) <> 0;
    CheckBox2.Checked:= (b and $02) <> 0;
    CheckBox3.Checked:= (b and $04) <> 0;
    CheckBox4.Checked:= (b and $08) <> 0;
    CheckBox5.Checked:= (b and $80) <> 0;
    CheckBox6.Checked:= (b and $40) <> 0;
    CheckBox7.Checked:= (b and $20) <> 0;
    CheckBox8.Checked:= (b and $10) <> 0;

    RadioButton1Change(nil);
    end;

{	Read the dialog back into an entry.  The Left byte of a wave entry goes
    straight to the SID control register, so GATE must be included or the
    note never sounds. }
procedure TInsDesignerWaveForm.SaveEntry(var AEntry: TWaveEntry);
    var
    b: Byte;

    begin
    if  RadioButton2.Checked then
        begin
        AEntry.Left:= $FF;
        AEntry.Right:= SpinEdit1.Value - 1;
        Exit;
        end;

    if  RadioButton1.Checked then
        AEntry.Left:= ComboBox1.ItemIndex
    else
        begin
        b:= 0;

        if  CheckBox5.Checked then
            b:= $80
        else
            begin
            if  CheckBox8.Checked then
                b:= $10;

            if  CheckBox7.Checked then
                b:= b or $20;

            if  CheckBox6.Checked then
                b:= b or $40;
            end;

        if  CheckBox1.Checked then
            b:= b or $01;

        if  CheckBox2.Checked then
            b:= b or $02;

        if  CheckBox3.Checked then
            b:= b or $04;

        if  CheckBox4.Checked then
            b:= b or $08;

        AEntry.Left:= b;
        end;

    AEntry.Right:= HexByte(Edit1.Text);
    end;

{ TInsDesignerWaveForm }

procedure TInsDesignerWaveForm.RadioButton1Change(Sender: TObject);
	begin
 	EnableControls(RadioButton3.Checked, [CheckBox1, CheckBox2, CheckBox3,
    		CheckBox4, CheckBox5, CheckBox6, CheckBox7, CheckBox8]);

    EnableControls(RadioButton3.Checked or RadioButton1.Checked,
            [Button3, Button4, Button5]);

    ComboBox1.Enabled:= RadioButton1.Checked;
    SpinEdit1.Enabled:= RadioButton2.Checked;
	end;

procedure TInsDesignerWaveForm.Button3Click(Sender: TObject);
	begin
    if  not Assigned(InsDesignerAbsNoteForm) then
    	Application.CreateForm(TInsDesignerAbsNoteForm, InsDesignerAbsNoteForm);

    if  InsDesignerAbsNoteForm.ShowModal = mrOk then
        begin

        end;
    end;

procedure TInsDesignerWaveForm.Button4Click(Sender: TObject);
	begin
    if  not Assigned(InsDesignerRelNoteForm) then
    	Application.CreateForm(TInsDesignerRelNoteForm, InsDesignerRelNoteForm);

    if  InsDesignerRelNoteForm.ShowModal = mrOk then
        begin

        end;
	end;

end.

