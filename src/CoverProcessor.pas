unit CoverProcessor;

{$mode objfpc}{$H+}

interface

uses
  LibraryCore;

function NormalizeCover(const Data: RawByteString; out Description: string;
  Profile: TDeviceProfile = dpStandard): RawByteString;
function LoadCoverFile(const Path: string; out Description: string;
  Profile: TDeviceProfile = dpStandard): RawByteString;

implementation

uses
  Classes, SysUtils, Math, FPImage, FPReadJPEG, FPReadPNG, FPWriteJPEG, CoverValidation;

function NormalizeCover(const Data: RawByteString; out Description: string;
  Profile: TDeviceProfile = dpStandard): RawByteString;
var
  Input, Output: TMemoryStream;
  Source, Target: TFPMemoryImage;
  Reader: TFPCustomImageReader;
  Writer: TFPWriterJPEG;
  Width, Height, CanvasW, CanvasH, OffsetX, OffsetY: Integer;
  X, Y, X0, Y0, X1, Y1, Quality, MaxBytes: Integer;
  Scale, Ratio, SX, SY, AX, AY: Double;
  C00, C10, C01, C11, C, Black: TFPColor;
  SquareMode: Boolean;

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

  SquareMode := Profile = dpSnowSkyEchoMini;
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

    if SquareMode then
    begin
      CanvasW := 500;
      CanvasH := 500;
      Ratio := Source.Width / Source.Height;
      if (Ratio >= 0.95) and (Ratio <= 1.05) then
      begin
        Width := 500;
        Height := 500;
        OffsetX := 0;
        OffsetY := 0;
      end
      else
      begin
        Scale := Min(500.0 / Source.Width, 500.0 / Source.Height);
        Width := Max(1, Round(Source.Width * Scale));
        Height := Max(1, Round(Source.Height * Scale));
        OffsetX := (500 - Width) div 2;
        OffsetY := (500 - Height) div 2;
      end;
      MaxBytes := 280 * 1024;
      Quality := 88;
    end
    else
    begin
      Scale := Min(1.0, Min(600.0 / Source.Width, 600.0 / Source.Height));
      Width := Max(1, Round(Source.Width * Scale));
      Height := Max(1, Round(Source.Height * Scale));
      CanvasW := Width;
      CanvasH := Height;
      OffsetX := 0;
      OffsetY := 0;
      MaxBytes := 4 * 1024 * 1024;
      Quality := 90;
    end;

    Target := TFPMemoryImage.Create(CanvasW, CanvasH);
    Black.Red := 0;
    Black.Green := 0;
    Black.Blue := 0;
    Black.Alpha := 65535;
    if SquareMode and ((OffsetX > 0) or (OffsetY > 0)) then
    begin
      for Y := 0 to CanvasH - 1 do
        for X := 0 to CanvasW - 1 do
          Target.Colors[X, Y] := Black;
    end;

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
        Target.Colors[OffsetX + X, OffsetY + Y] := C;
      end;
    end;

    Writer := TFPWriterJPEG.Create;
    Writer.ProgressiveEncoding := False;
    repeat
      Output.Clear;
      Writer.CompressionQuality := Quality;
      Target.SaveToStream(Output, Writer);
      if (Output.Size <= MaxBytes) or (Quality <= 55) then
        Break;
      Dec(Quality, 8);
    until False;

    if Output.Size > 4 * 1024 * 1024 then
      raise Exception.Create('Capa resultante excede o limite.');

    SetLength(Result, Output.Size);
    Output.Position := 0;
    Output.ReadBuffer(Result[1], Output.Size);

    if SquareMode then
      Description := Format('JPEG Baseline %d × %d, %d KiB (Echo Mini)',
        [CanvasW, CanvasH, (Length(Result) + 1023) div 1024])
    else
      Description := Format('JPEG %d × %d, %d KiB; proporção preservada',
        [CanvasW, CanvasH, (Length(Result) + 1023) div 1024]);
  finally
    Writer.Free;
    Reader.Free;
    Target.Free;
    Source.Free;
    Output.Free;
    Input.Free;
  end;
end;

function LoadCoverFile(const Path: string; out Description: string;
  Profile: TDeviceProfile = dpStandard): RawByteString;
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
  Result := NormalizeCover(Data, Description, Profile);
end;

end.
