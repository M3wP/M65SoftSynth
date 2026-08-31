unit FrameInsDesignerPatch;

{$mode objfpc}{$H+}

interface

uses
    Classes, SysUtils, InsDesignerTypes, Forms, Controls;

type

    { TInsDesignerPatchFrame }

    TInsDesignerPatchFrame = class(TFrame)
    protected
    	FPatch: TPatch;

    public
    	procedure Prepare(const APatch: TPatch); virtual;
        procedure Unprepare; virtual; abstract;

        procedure Initialise; virtual; abstract;
    end;

implementation

{$R *.lfm}

{ TInsDesignerPatchFrame }

procedure TInsDesignerPatchFrame.Prepare(const APatch: TPatch);
	begin
    FPatch:= APatch;
	end;

end.

