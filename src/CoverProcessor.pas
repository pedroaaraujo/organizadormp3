unit CoverProcessor;

{$mode objfpc}{$H+}

interface

function NormalizeCover(const Data: RawByteString; out Description: string): RawByteString;
function LoadCoverFile(const Path: string; out Description: string): RawByteString;

implementation

uses
  Classes, SysUtils, Math, FPImage, FPReadJPEG, FPReadPNG, FPWriteJPEG, CoverValidation;

function NormalizeCover(const Data: RawByteString; out Description: string): RawByteString;
var
  Input, Output: TMemoryStream;
  Source, Target: TFPMemoryImage;
  Reader: TFPCustomImageReader;
  Writer: TFPWriterJPEG;
  Width, Height, X, Y, X0, Y0, X1, Y1: Integer;
  Scale, SX, SY, AX, AY: Double;
  C00, C10, C01, C11, C: TFPColor;

  function Flatten(const Color: TFPColor): TFPColor;
    function Channel(Value: Word): Word;
    begin
      Result := (QWord(Value) * Color.Alpha + QWord(65535) * (65535 - Color.Alpha)) div 65535;
    end;
  begin
    Result.Red := Channel(Color.Red);
    Result.Green := Channel(Color.Green);
    Result.Blue := Channel(Color.Blue);
    Result.Alpha := 65535;
  end;

  function Blend(A, B, D, E: Word): Word;
  begin
    Result := Round((A * (1 - AX) + B * AX) * (1 - AY) + (D * (1 - AX) + E * AX) * AY);
  end;

begin
  Result := '';
  Description := '';
  if not ValidCoverThumbnail(Data, 4096) then
    raise Exception.Create('Selecione JPEG ou PNG de até 4 MiB e 4096 × 4096 pixels.');

  Input := TMemoryStream.Create;
  Output := TMemoryStream.Create;
  Source := TFPMemoryImage.Create(0, 0);
  Target := nil;
  Reader := nil;
  Writer := nil;
  try
    Input.WriteBuffer(Data[1], Length(Data));
    Input.Position := 0;

    if Copy(Data, 1, 2) = #$FF#$D8 then
      Reader := TFPReaderJPEG.Create
    else
      Reader := TFPReaderPNG.Create;

    Source.LoadFromStream(Input, Reader);
    if (Source.Width <= 0) or (Source.Height <= 0) or
       (Source.Width > 4096) or (Source.Height > 4096) then
      raise Exception.Create('Dimensões da capa inválidas.');

    Scale := Min(1.0, Min(600.0 / Source.Width, 600.0 / Source.Height));
    Width := Max(1, Round(Source.Width * Scale));
    Height := Max(1, Round(Source.Height * Scale));

    Target := TFPMemoryImage.Create(Width, Height);
    for Y := 0 to Height - 1 do
    begin
      SY := Max(0.0, (Y + 0.5) * Source.Height / Height - 0.5);
      Y0 := Floor(SY);
      Y1 := Min(Y0 + 1, Source.Height - 1);
      AY := SY - Y0;
      for X := 0 to Width - 1 do
      begin
        SX := Max(0.0, (X + 0.5) * Source.Width / Width - 0.5);
        X0 := Floor(SX);
        X1 := Min(X0 + 1, Source.Width - 1);
        AX := SX - X0;

        C00 := Flatten(Source.Colors[X0, Y0]);
        C10 := Flatten(Source.Colors[X1, Y0]);
        C01 := Flatten(Source.Colors[X0, Y1]);
        C11 := Flatten(Source.Colors[X1, Y1]);

        C.Red := Blend(C00.Red, C10.Red, C01.Red, C11.Red);
        C.Green := Blend(C00.Green, C10.Green, C01.Green, C11.Green);
        C.Blue := Blend(C00.Blue, C10.Blue, C01.Blue, C11.Blue);
        C.Alpha := 65535;
        Target.Colors[X, Y] := C;
      end;
    end;

    Writer := TFPWriterJPEG.Create;
    Writer.CompressionQuality := 90;
    Target.SaveToStream(Output, Writer);
    if Output.Size > 4 * 1024 * 1024 then
      raise Exception.Create('Capa resultante excede o limite.');

    SetLength(Result, Output.Size);
    Output.Position := 0;
    Output.ReadBuffer(Result[1], Output.Size);
    Description := Format('JPEG %d × %d, %d KiB; proporção preservada',
      [Width, Height, (Length(Result) + 1023) div 1024]);
  finally
    Writer.Free;
    Reader.Free;
    Target.Free;
    Source.Free;
    Output.Free;
    Input.Free;
  end;
end;

function LoadCoverFile(const Path: string; out Description: string): RawByteString;
var
  Stream: TFileStream;
  Data: RawByteString;
begin
  Data := '';
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    if (Stream.Size <= 0) or (Stream.Size > 4 * 1024 * 1024) then
      raise Exception.Create('Imagem deve ter entre 1 byte e 4 MiB.');
    SetLength(Data, Stream.Size);
    Stream.ReadBuffer(Data[1], Stream.Size);
  finally
    Stream.Free;
  end;
  Result := NormalizeCover(Data, Description);
end;

end.
