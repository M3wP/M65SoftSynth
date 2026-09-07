unit FormInsDesignerPulse;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Spin,
    InsDesignerTypes;

type

    { TInsDesignerPulseForm }

    TInsDesignerPulseForm = class(TForm)
        Button1: TButton;
        Button2: TButton;
        Edit1: TEdit;
        Label1: TLabel;
        Label2: TLabel;
        Label3: TLabel;
        Label4: TLabel;
        RadioButton1: TRadioButton;
        RadioButton2: TRadioButton;
        RadioButton3: TRadioButton;
        RadioButton4: TRadioButton;
        RadioButton5: TRadioButton;
        SpinEdit1: TSpinEdit;
        SpinEdit2: TSpinEdit;
        SpinEdit3: TSpinEdit;
        procedure RadioButton1Change(Sender: TObject);
    private

    public
        procedure LoadEntry(const AEntry: TPulseEntry);
        procedure SaveEntry(var AEntry: TPulseEntry);

    end;

function PulseText(const AEntry: TPulseEntry): string;

var
    InsDesignerPulseForm: TInsDesignerPulseForm;

implementation

{$R *.lfm}

{   Parse a hex width.  Same trap as the wave dialog had: an inline
    parser that maps 'A' to 0 rather than 10 gets every letter wrong. }
function HexWord(const AText: string): Word;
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

        Result:= ((Result shl 4) or v) and $FFF;
        end;
    end;

{   Describe an entry the way the tree column shows it.  Text, not the
    icon strip the wave table gets - a pulse command has no bit field
    worth drawing, and "Sweep -50" says more than any glyph could. }
function PulseText(const AEntry: TPulseEntry): string;
    begin
    if  AEntry.Left = $00 then
        Result:= 'No-op'
    else if AEntry.Left <= $0F then
        Result:= 'Delay ' + IntToStr(AEntry.Left)
    else if AEntry.Left <= $1F then
        Result:= 'Set $' + IntToHex(((AEntry.Left and $0F) shl 8)
                or AEntry.Right, 3)
    else if AEntry.Left <= $2F then
        begin
        if  AEntry.Right > 127 then
            Result:= 'Sweep ' + IntToStr(Integer(AEntry.Right) - 256)
        else
            Result:= 'Sweep +' + IntToStr(AEntry.Right);
        end
    else if AEntry.Left = $FF then
        Result:= 'Jump -> ' + IntToStr(AEntry.Right + 1)
    else
        Result:= 'Reserved $' + IntToHex(AEntry.Left, 2);
    end;

{ TInsDesignerPulseForm }

procedure TInsDesignerPulseForm.LoadEntry(const AEntry: TPulseEntry);
    begin
    SpinEdit1.Value:= 1;
    SpinEdit2.Value:= 0;
    SpinEdit3.Value:= 1;
    Edit1.Text:= '800';

    if  AEntry.Left = $00 then
        RadioButton1.Checked:= True

    else if AEntry.Left <= $0F then
        begin
        RadioButton2.Checked:= True;
        SpinEdit1.Value:= AEntry.Left;
        end

    else if AEntry.Left <= $1F then
        begin
        RadioButton3.Checked:= True;
        Edit1.Text:= IntToHex(((AEntry.Left and $0F) shl 8)
                or AEntry.Right, 3);
        end

    else if AEntry.Left <= $2F then
        begin
        RadioButton4.Checked:= True;

        if  AEntry.Right > 127 then
            SpinEdit2.Value:= Integer(AEntry.Right) - 256
        else
            SpinEdit2.Value:= AEntry.Right;
        end

    else if AEntry.Left = $FF then
        begin
        RadioButton5.Checked:= True;

{       1 based on screen, 0 based in the record - see the wave
        table's jump, which has the same two edges. }
        SpinEdit3.Value:= AEntry.Right + 1;
        end

    else
        RadioButton1.Checked:= True;

    RadioButton1Change(nil);
    end;

procedure TInsDesignerPulseForm.SaveEntry(var AEntry: TPulseEntry);
    var
    w: Word;

    begin
    AEntry.Left:= $00;
    AEntry.Right:= $00;

    if  RadioButton2.Checked then
        AEntry.Left:= SpinEdit1.Value and $0F

    else if RadioButton3.Checked then
        begin
        w:= HexWord(Edit1.Text);
        AEntry.Left:= $10 or ((w shr 8) and $0F);
        AEntry.Right:= w and $FF;
        end

    else if RadioButton4.Checked then
        begin
        AEntry.Left:= $20;
        AEntry.Right:= SpinEdit2.Value and $FF;
        end

    else if RadioButton5.Checked then
        begin
        AEntry.Left:= $FF;
        AEntry.Right:= (SpinEdit3.Value - 1) and $FF;
        end;
    end;

procedure TInsDesignerPulseForm.RadioButton1Change(Sender: TObject);
    begin
    SpinEdit1.Enabled:= RadioButton2.Checked;
    Edit1.Enabled:= RadioButton3.Checked;
    SpinEdit2.Enabled:= RadioButton4.Checked;
    SpinEdit3.Enabled:= RadioButton5.Checked;
    end;

end.
