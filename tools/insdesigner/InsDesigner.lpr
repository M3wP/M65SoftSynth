program InsDesigner;

{$mode objfpc}{$H+}

uses
    {$IFDEF UNIX}{$IFDEF UseCThreads}
    cthreads,
    {$ENDIF}{$ENDIF}
    Interfaces, // this includes the LCL widgetset
    Forms, FormInsDesignerMain, DModInsDesignerMain, FormInsDesignerWave,
    FormInsDesignerAbsNote, FormInsDesignerRelNote, FrameInsDesignerPatch,
    FrameInsDesignerSample, InsDesignerTypes, FrameInsDesignerVoice,
    FrameInsDesignerDevice, FormInsDesignerDrums, FormInsDesignerPulse,
    FrameInsDesignerFMVoc, FormInsDesignerChip;

{$R *.res}

begin
    RequireDerivedFormResource:=True;
    Application.Scaled:=True;
    Application.Initialize;
    Application.CreateForm(TInsDesignerMainDMod, InsDesignerMainDMod);
    Application.CreateForm(TInsDesignerMainForm, InsDesignerMainForm);
    Application.Run;
end.

