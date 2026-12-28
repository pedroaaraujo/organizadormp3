unit CoverPreview;

{$mode objfpc}{$H+}

interface

uses
  Classes;

function ConfirmCover(AOwner: TComponent; const Data: RawByteString; const Description: string): Boolean;

implementation

uses
  Controls, CoverPreviewForm;

function ConfirmCover(AOwner: TComponent; const Data: RawByteString; const Description: string): Boolean;
var
  Dialog: TCoverPreviewForm;
begin
  Result := False;
  if Data = '' then
    Exit;
  Dialog := TCoverPreviewForm.Create(AOwner);
  try
    Dialog.LoadCover(Data, Description);
    Result := Dialog.ShowModal = mrOK;
  finally
    Dialog.Free;
  end;
end;

end.
