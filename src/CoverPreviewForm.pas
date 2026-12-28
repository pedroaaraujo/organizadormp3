unit CoverPreviewForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics;

type
  TCoverPreviewForm = class(TForm)
    pnlImage: TPanel;
    imgPreview: TImage;
    pnlBottom: TPanel;
    lblInfo: TLabel;
    btnAccept: TButton;
    btnCancel: TButton;
  public
    procedure LoadCover(const Data: RawByteString; const Description: string);
  end;

implementation

{$R *.lfm}

procedure TCoverPreviewForm.LoadCover(const Data: RawByteString; const Description: string);
var
  Stream: TMemoryStream;
begin
  lblInfo.Caption := Description;
  imgPreview.Picture.Clear;
  if Data = '' then
    Exit;

  Stream := TMemoryStream.Create;
  try
    Stream.WriteBuffer(Data[1], Length(Data));
    Stream.Position := 0;
    imgPreview.Picture.LoadFromStream(Stream);
  finally
    Stream.Free;
  end;
end;

end.
