unit CoverPreview;
{$mode objfpc}{$H+}
interface
uses Classes;
function ConfirmCover(AOwner: TComponent; const Data: RawByteString; const Description: string): Boolean;
implementation
uses Forms, Controls, StdCtrls, ExtCtrls;
function ConfirmCover(AOwner: TComponent; const Data: RawByteString; const Description: string): Boolean;
var Dialog: TForm; Preview: TImage; Info: TLabel; Actions: TPanel; Accept, Cancel: TButton; Stream: TMemoryStream;
begin
  Result := False; Dialog := TForm.CreateNew(AOwner,1);
  try
    Dialog.Caption := 'Revisar capa proposta'; Dialog.Width := 720; Dialog.Height := 730; Dialog.Position := poScreenCenter;
    Actions := TPanel.Create(Dialog); Actions.Parent := Dialog; Actions.Align := alBottom; Actions.Height := 92;
    Info := TLabel.Create(Dialog); Info.Parent := Actions; Info.SetBounds(12,8,680,28); Info.Caption := Description;
    Accept := TButton.Create(Dialog); Accept.Parent := Actions; Accept.SetBounds(12,44,240,32);
    Accept.Caption := 'Usar na proposta'; Accept.ModalResult := mrOK;
    Cancel := TButton.Create(Dialog); Cancel.Parent := Actions; Cancel.SetBounds(266,44,150,32);
    Cancel.Caption := 'Cancelar'; Cancel.ModalResult := mrCancel; Cancel.Cancel := True;
    Preview := TImage.Create(Dialog); Preview.Parent := Dialog; Preview.Align := alClient;
    Preview.Proportional := True; Preview.Stretch := True; Preview.Center := True;
    Stream := TMemoryStream.Create;
    try
      if Data='' then Exit;
      Stream.WriteBuffer(Data[1],Length(Data)); Stream.Position := 0; Preview.Picture.LoadFromStream(Stream);
    finally Stream.Free; end;
    Result := Dialog.ShowModal=mrOK;
  finally Dialog.Free; end;
end;
end.
