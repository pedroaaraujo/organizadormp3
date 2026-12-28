unit CoverValidation;

{$mode objfpc}{$H+}

interface

function ValidCoverThumbnail(const Data: RawByteString; MaxDimension: LongWord = 1600): Boolean;
function GetImageDimensions(const Data: RawByteString; out Width, Height: LongWord): Boolean;
function IsBaselineJPEG(const Data: RawByteString): Boolean;

implementation

function ParseImageHeader(const Data: RawByteString; out Width, Height: LongWord;
  out IsJPEG, IsProgressive: Boolean): Boolean;
var
  P, SegmentLength, Marker: LongWord;

  function ByteAt(Index: LongWord): LongWord;
  begin
    Result := Ord(Data[Index]);
  end;

  function BE16(Index: LongWord): LongWord;
  begin
    Result := (ByteAt(Index) shl 8) or ByteAt(Index + 1);
  end;

  function BE32(Index: LongWord): LongWord;
  begin
    Result := (ByteAt(Index) shl 24) or (ByteAt(Index + 1) shl 16) or
              (ByteAt(Index + 2) shl 8) or ByteAt(Index + 3);
  end;

begin
  Result := False;
  Width := 0;
  Height := 0;
  IsJPEG := False;
  IsProgressive := False;

  if (Length(Data) < 24) or (Length(Data) > 4 * 1024 * 1024) then
    Exit;

  if Copy(Data, 1, 8) = #137'PNG'#13#10#26#10 then
  begin
    if (BE32(9) <> 13) or (Copy(Data, 13, 4) <> 'IHDR') then
      Exit;
    Width := BE32(17);
    Height := BE32(21);
    Exit((Width > 0) and (Height > 0));
  end;

  if Copy(Data, 1, 2) <> #$FF#$D8 then
    Exit;

  IsJPEG := True;
  P := 3;
  while P < LongWord(Length(Data)) do
  begin
    if ByteAt(P) <> $FF then
      Exit;
    while (P <= LongWord(Length(Data))) and (ByteAt(P) = $FF) do
      Inc(P);
    if P > LongWord(Length(Data)) then
      Exit;

    Marker := ByteAt(P);
    Inc(P);

    if (Marker = $D9) or (Marker = $DA) then
      Exit;
    if (Marker = $01) or ((Marker >= $D0) and (Marker <= $D8)) then
      Continue;

    if P + 1 > LongWord(Length(Data)) then
      Exit;
    SegmentLength := BE16(P);
    if (SegmentLength < 2) or (P + SegmentLength - 1 > LongWord(Length(Data))) then
      Exit;

    if Marker in [$C0, $C1, $C2, $C3, $C5, $C6, $C7, $C9, $CA, $CB, $CD, $CE, $CF] then
    begin
      if SegmentLength < 8 then
        Exit;
      Height := BE16(P + 3);
      Width := BE16(P + 5);
      IsProgressive := Marker = $C2;
      Exit((Width > 0) and (Height > 0));
    end;

    Inc(P, SegmentLength);
  end;
end;

function ValidCoverThumbnail(const Data: RawByteString; MaxDimension: LongWord): Boolean;
var
  W, H: LongWord;
  IsJPEG, IsProg: Boolean;
begin
  Result := ParseImageHeader(Data, W, H, IsJPEG, IsProg) and
            (W > 0) and (H > 0) and (W <= MaxDimension) and (H <= MaxDimension);
end;

function GetImageDimensions(const Data: RawByteString; out Width, Height: LongWord): Boolean;
var
  IsJPEG, IsProg: Boolean;
begin
  Result := ParseImageHeader(Data, Width, Height, IsJPEG, IsProg);
end;

function IsBaselineJPEG(const Data: RawByteString): Boolean;
var
  W, H: LongWord;
  IsJPEG, IsProg: Boolean;
begin
  Result := ParseImageHeader(Data, W, H, IsJPEG, IsProg) and IsJPEG and not IsProg;
end;

end.
