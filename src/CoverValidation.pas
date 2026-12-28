unit CoverValidation;

{$mode objfpc}{$H+}

interface

function ValidCoverThumbnail(const Data: RawByteString; MaxDimension: LongWord = 1600): Boolean;

implementation

function ValidCoverThumbnail(const Data: RawByteString; MaxDimension: LongWord): Boolean;
var
  P, SegmentLength, Marker, W, H: LongWord;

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

  function SafeDimensions: Boolean;
  begin
    Result := (W > 0) and (H > 0) and (W <= MaxDimension) and (H <= MaxDimension);
  end;

begin
  Result := False;
  if (Length(Data) < 24) or (Length(Data) > 4 * 1024 * 1024) then
    Exit;

  if Copy(Data, 1, 8) = #137'PNG'#13#10#26#10 then
  begin
    if (BE32(9) <> 13) or (Copy(Data, 13, 4) <> 'IHDR') then
      Exit;
    W := BE32(17);
    H := BE32(21);
    Exit(SafeDimensions);
  end;

  if Copy(Data, 1, 2) <> #$FF#$D8 then
    Exit;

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
      H := BE16(P + 3);
      W := BE16(P + 5);
      Exit(SafeDimensions);
    end;

    Inc(P, SegmentLength);
  end;
end;

end.
