unit TagWriter;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore, FileSafety;

type
  TTagField = LibraryCore.TTagField;
  TTagFields = LibraryCore.TTagFields;

const
  AllTagFields: TTagFields = [tfTitle, tfArtist, tfAlbum, tfTrack, tfDisc, tfYear, tfCover];

procedure WriteTagCopy(const Source: string; Output: TStream; const Proposal: TTrack;
  Fields: TTagFields; Stop: TStopCheck = nil; DeviceProfile: TDeviceProfile = dpStandard);
function AudioStart(const Path: string): Int64;
function ReadFrontCover(const Path: string): RawByteString;

implementation

uses
  CoverValidation, FlacSupport;

function SizeValue(const S: RawByteString; P: Integer; SynchSafe: Boolean): LongWord;
var
  I: Integer;
begin
  Result := 0;
  for I := P to P + 3 do
  begin
    if SynchSafe then
    begin
      if Ord(S[I]) > 127 then
        raise Exception.Create('Tamanho ID3 inválido.');
      Result := (Result shl 7) or Ord(S[I]);
    end
    else
      Result := (Result shl 8) or Ord(S[I]);
  end;
end;

function EncSize(Size: LongWord; SynchSafe: Boolean): RawByteString;
var
  I, Bits: Integer;
  Mask: LongWord;
begin
  Result := '';
  SetLength(Result, 4);
  if SynchSafe then
  begin
    Bits := 7;
    Mask := 127;
  end
  else
  begin
    Bits := 8;
    Mask := 255;
  end;
  for I := 4 downto 1 do
  begin
    Result[I] := Chr(Size and Mask);
    Size := Size shr Bits;
  end;
end;

procedure ReadLayout(Stream: TStream; out Version: Integer; out Data: RawByteString;
  out Offset: Int64; out TagUnsync, HadStacked: Boolean);
var
  Header: RawByteString;
  Size: LongWord;
  TagCount, V: Integer;
  OkSync: Boolean;
begin
  Version := 4;
  Data := '';
  Header := '';
  Offset := 0;
  TagUnsync := False;
  HadStacked := False;
  TagCount := 0;
  Stream.Position := 0;
  if Stream.Size < 10 then
    raise Exception.Create('Arquivo curto demais para MP3.');

  SetLength(Header, 10);
  while Offset + 10 <= Stream.Size do
  begin
    Stream.Position := Offset;
    Stream.ReadBuffer(Header[1], 10);
    if Copy(Header, 1, 3) <> 'ID3' then
      Break;

    if TagCount = 0 then
    begin
      Version := Ord(Header[4]);
      if Version = 4 then
      begin
        if (Header[5] <> #0) or not (Header[6] in [#0, #$80]) then
          raise Exception.Create('Gravação aceita apenas ID3v2.3/2.4 sem extensões, rodapé ou dessincronização.');
        TagUnsync := Header[6] = #$80;
      end
      else if Version in [2, 3] then
      begin
        if (Header[5] <> #0) or (Header[6] <> #0) then
          raise Exception.Create('Gravação aceita apenas ID3v2.3/2.4 sem extensões, rodapé ou dessincronização.');
      end
      else
        raise Exception.Create('Gravação aceita apenas ID3v2.3/2.4 sem extensões, rodapé ou dessincronização.');

      Size := SizeValue(Header, 7, True);
      if (Size > 32 * 1024 * 1024) or (Int64(Size) > Stream.Size - Offset - 10) then
        raise Exception.Create('Tag ID3 truncada ou muito grande.');

      SetLength(Data, Size);
      if Size > 0 then
        Stream.ReadBuffer(Data[1], Size);
      Offset := Offset + 10 + Int64(Size);
      Inc(TagCount);
    end
    else
    begin
      { Skip stacked/duplicate ID3v2 headers immediately following the first tag. }
      V := Ord(Header[4]);
      OkSync := (V in [2, 3, 4]) and (Header[5] = #0) and
                (Ord(Header[7]) <= 127) and (Ord(Header[8]) <= 127) and
                (Ord(Header[9]) <= 127) and (Ord(Header[10]) <= 127);
      if not OkSync then
        Break;
      Size := SizeValue(Header, 7, True);
      if (Size > 32 * 1024 * 1024) or (Int64(Size) > Stream.Size - Offset - 10) then
        Break;
      HadStacked := True;
      Offset := Offset + 10 + Int64(Size);
      Inc(TagCount);
    end;
  end;
end;

function MPEGFrameLength(const Header: RawByteString): Integer;
const
  Rate1: array[0..14] of Integer = (0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320);
  Rate2: array[0..14] of Integer = (0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160);
  Sample: array[0..2] of Integer = (44100, 48000, 32000);
var
  V, B, S, Padding, Rate: Integer;
begin
  Result := 0;
  if Length(Header) <> 4 then
    Exit;
  if (Ord(Header[1]) <> 255) or ((Ord(Header[2]) and $E0) <> $E0) then
    Exit;

  V := (Ord(Header[2]) shr 3) and 3;
  if (V = 1) or (((Ord(Header[2]) shr 1) and 3) <> 1) then
    Exit;

  B := Ord(Header[3]) shr 4;
  S := (Ord(Header[3]) shr 2) and 3;
  if (B = 0) or (B = 15) or (S = 3) then
    Exit;

  Padding := (Ord(Header[3]) shr 1) and 1;
  Rate := Sample[S];
  if V = 3 then
    Result := 144000 * Rate1[B] div Rate + Padding
  else
  begin
    if V = 2 then
      Rate := Rate div 2
    else
      Rate := Rate div 4;
    Result := 72000 * Rate2[B] div Rate + Padding;
  end;
end;

function HasTwoMPEGFrames(Stream: TStream; StartOff: Int64): Boolean;
var
  Header: RawByteString;
  I, FrameLength: Integer;
  PosOff: Int64;
begin
  Result := False;
  PosOff := StartOff;
  Header := '';
  SetLength(Header, 4);
  for I := 1 to 2 do
  begin
    if PosOff + 4 > Stream.Size then
      Exit;
    Stream.Position := PosOff;
    Stream.ReadBuffer(Header[1], 4);
    FrameLength := MPEGFrameLength(Header);
    if (FrameLength = 0) or (PosOff + FrameLength > Stream.Size) then
      Exit;
    Inc(PosOff, FrameLength);
  end;
  Result := True;
end;

procedure RequireMPEG(Stream: TStream; Offset: Int64);
var
  Marker: RawByteString;
  B: Byte;
  Skipped: Integer;
  Scan, Limit: Int64;
begin
  { Allow up to 65536 bytes of contiguous null padding ($00) before the first MPEG frame. }
  Skipped := 0;
  B := 0;
  while (Skipped < 65536) and (Offset < Stream.Size) do
  begin
    Stream.Position := Offset;
    if Stream.Read(B, 1) <> 1 then
      Break;
    if B <> 0 then
      Break;
    Inc(Offset);
    Inc(Skipped);
  end;

  if Offset + 4 > Stream.Size then
    raise Exception.Create('Não foram encontrados quadros MP3 completos.');

  if HasTwoMPEGFrames(Stream, Offset) then
    Exit;

  { Allow orphan Xing/Info VBR header or RIFF-wrapped MP3 header before MPEG frames. }
  Marker := '';
  SetLength(Marker, 4);
  Stream.Position := Offset;
  Stream.ReadBuffer(Marker[1], 4);
  if (Marker = 'Info') or (Marker = 'Xing') or (Marker = 'RIFF') then
  begin
    Limit := Offset + 4096;
    if Limit > Stream.Size - 4 then
      Limit := Stream.Size - 4;
    Scan := Offset + 4;
    while Scan <= Limit do
    begin
      if HasTwoMPEGFrames(Stream, Scan) then
        Exit;
      Inc(Scan);
    end;
  end;

  raise Exception.Create('Áudio MP3 não reconhecido; arquivo preservado.');
end;

function AudioStart(const Path: string): Int64;
var
  Stream: TFileStream;
  Version: Integer;
  Data: RawByteString;
  TagUnsync, HadStacked: Boolean;
begin
  if IsFlacPathOrContent(Path) then
    Exit(FlacAudioStart(Path));
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    ReadLayout(Stream, Version, Data, Result, TagUnsync, HadStacked);
    RequireMPEG(Stream, Result);
  finally
    Stream.Free;
  end;
end;

function TextFrame(const FrameID, Text: string; Version: Integer): RawByteString;
var
  Payload: RawByteString;
  U: UnicodeString;
  I, P, Number, Total: Integer;
  First, Last: string;
begin
  if Length(Text) > 65536 then
    raise Exception.Create('Campo de texto muito longo.');
  for I := 1 to Length(Text) do
    if Ord(Text[I]) < 32 then
      raise Exception.Create('Tags não podem conter caracteres de controle.');

  if (FrameID = 'TRCK') or (FrameID = 'TPOS') then
  begin
    P := Pos('/', Text);
    First := Text;
    Last := '';
    if P > 0 then
    begin
      First := Copy(Text, 1, P - 1);
      Last := Copy(Text, P + 1, MaxInt);
    end;
    if not TryStrToInt(First, Number) or (Number < 1) then
      raise Exception.Create('Faixa/disco deve ser um número positivo ou número/total.');
    for I := 1 to Length(Text) do
      if not (Text[I] in ['0'..'9', '/']) then
        raise Exception.Create('Faixa/disco contém caracteres inválidos.');
    if (P > 0) and (not TryStrToInt(Last, Total) or (Total < Number)) then
      raise Exception.Create('Total de faixas/discos inválido.');
  end;

  if (FrameID = 'TYER') or (FrameID = 'TDRC') then
  begin
    if (Length(Text) <> 4) or not TryStrToInt(Text, Number) or (Number < 1) then
      raise Exception.Create('Informe o novo ano com quatro dígitos.');
    for I := 1 to 4 do
      if not (Text[I] in ['0'..'9']) then
        raise Exception.Create('Ano inválido.');
  end;

  U := UTF8Decode(Text);
  if UTF8Encode(U) <> Text then
    raise Exception.Create('Texto de tag não está em UTF-8 válido.');

  if Version = 4 then
    Payload := #3 + Text
  else
  begin
    Payload := #1#$FF#$FE;
    for I := 1 to Length(U) do
      Payload := Payload + Chr(Ord(U[I]) and 255) + Chr(Ord(U[I]) shr 8);
  end;

  Result := FrameID + EncSize(Length(Payload), Version = 4) + #0#0 + Payload;
end;

function PictureType(const Payload: RawByteString; out DescriptionStart: Integer): Integer;
var
  P: Integer;
begin
  Result := -1;
  DescriptionStart := 0;
  if (Length(Payload) < 4) or not (Ord(Payload[1]) in [0, 1, 2, 3]) then
    Exit;
  P := 2;
  while (P <= Length(Payload)) and (Payload[P] <> #0) do
    Inc(P);
  if P + 1 > Length(Payload) then
    Exit;
  Result := Ord(Payload[P + 1]);
  DescriptionStart := P + 2;
end;

function PictureData(const Payload: RawByteString): RawByteString;
var
  P, Kind, Step: Integer;
begin
  Result := '';
  Kind := PictureType(Payload, P);
  if Kind <> 3 then
    Exit;
  if Ord(Payload[1]) in [1, 2] then
    Step := 2
  else
    Step := 1;
  while P <= Length(Payload) do
  begin
    if (Payload[P] = #0) and ((Step = 1) or ((P < Length(Payload)) and (Payload[P + 1] = #0))) then
      Exit(Copy(Payload, P + Step, MaxInt));
    Inc(P, Step);
  end;
end;

function ReadFrontCover(const Path: string): RawByteString;
var
  Stream: TFileStream;
  Version, P: Integer;
  Data, Body, DeU: RawByteString;
  Offset: Int64;
  Size: LongWord;
  TagUnsync, HadStacked, FrameUnsync, FrameHasDLI: Boolean;
  BodyOff: Integer;
  BodySize: LongWord;
begin
  if IsFlacPathOrContent(Path) then
    Exit(ReadFlacFrontCover(Path));
  Result := '';
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    ReadLayout(Stream, Version, Data, Offset, TagUnsync, HadStacked);
    if Version = 2 then
      Exit;
    P := 1;
    while P + 9 <= Length(Data) do
    begin
      if Data[P] = #0 then
        Break;
      Size := SizeValue(Data, P + 4, Version = 4);
      if Size = 0 then
      begin
        Inc(P, 10);
        Continue;
      end;
      if Size > LongWord(Length(Data) - P - 9) then
        raise Exception.Create('Quadro de capa truncado.');
      FrameUnsync := (Version = 4) and ((Ord(Data[P + 9]) and $02) <> 0);
      FrameHasDLI := (Version = 4) and ((Ord(Data[P + 9]) and $01) <> 0);
      if (Copy(Data, P, 4) = 'APIC') and
         (((Version = 4) and ((Ord(Data[P + 9]) and not $03) = 0)) or
          ((Version = 3) and (Data[P + 9] = #0))) then
      begin
        BodyOff := 10;
        BodySize := Size;
        if FrameHasDLI then
        begin
          if BodySize < 4 then
            raise Exception.Create('Quadro de capa com DLI truncado.');
          BodyOff := 14;
          Dec(BodySize, 4);
        end;
        Body := Copy(Data, P + BodyOff, BodySize);
        if FrameUnsync then
          Result := PictureData(DeUnsyncID3(Body))
        else
        begin
          Result := PictureData(Body);
          if TagUnsync and not ValidCoverThumbnail(Result, 4096) then
          begin
            DeU := PictureData(DeUnsyncID3(Body));
            if ValidCoverThumbnail(DeU, 4096) then
              Result := DeU;
          end;
        end;
        if Result <> '' then
          Exit;
      end;
      Inc(P, 10 + Size);
    end;
  finally
    Stream.Free;
  end;
end;

function IsEchoMiniStrippedFrame(const ID: string): Boolean;
begin
  Result := (ID = 'PRIV') or (ID = 'GEOB') or (ID = 'COMM') or
            (ID = 'WXXX') or (ID = 'TXXX') or (ID = 'WOAF') or
            (ID = 'WOAR') or (ID = 'WOAS') or (ID = 'MCDI') or
            (ID = 'UFID');
end;

function CleanV24TextForV23(const FrameID: string; const RawUTF8: RawByteString): string;
var
  S, Part: string;
  I, N: Integer;
begin
  S := RawUTF8;
  while (Length(S) > 0) and (S[Length(S)] = #0) do
    Delete(S, Length(S), 1);

  if (FrameID = 'TRCK') or (FrameID = 'TPOS') or (FrameID = 'TYER') or (FrameID = 'TDRC') then
  begin
    I := Pos(#0, S);
    if I > 0 then
      SetLength(S, I - 1);
    Result := Trim(S);
  end
  else
  begin
    Result := '';
    Part := '';
    N := Length(S);
    for I := 1 to N do
    begin
      if S[I] = #0 then
      begin
        Part := Trim(Part);
        if Part <> '' then
        begin
          if Result <> '' then
            Result := Result + ' / ';
          Result := Result + Part;
        end;
        Part := '';
      end
      else if Ord(S[I]) < 32 then
        Part := Part + ' '
      else
        Part := Part + S[I];
    end;
    Part := Trim(Part);
    if Part <> '' then
    begin
      if Result <> '' then
        Result := Result + ' / ';
      Result := Result + Part;
    end;
    Result := Trim(Result);
  end;
  for I := 1 to Length(Result) do
    if Ord(Result[I]) < 32 then
      Result[I] := ' ';
  Result := Trim(Result);
end;

procedure WriteTagCopy(const Source: string; Output: TStream; const Proposal: TTrack;
  Fields: TTagFields; Stop: TStopCheck; DeviceProfile: TDeviceProfile);
var
  Input: TFileStream;
  Data, Frames, FrameID, Header, Payload, FrameBody, DeU: RawByteString;
  CleanVal: string;
  Current: TTrack;
  Offset: Int64;
  OrigVersion, OutVersion, P, J, N, DescriptionStart, Kind, ApicCount, BodyOff: Integer;
  Size, BodySize: LongWord;
  Changed: TTagFields;
  Drop, ForceSanitizeRewrite, EchoMini, TagUnsync, HadStacked, FrameUnsync, FrameHasDLI: Boolean;
  Buffer: array[0..65535] of Byte;

  function Replaced(const ID: string): Boolean;
  begin
    Result := ((ID = 'TIT2') and (tfTitle in Changed)) or
              ((ID = 'TPE1') and (tfArtist in Changed)) or
              ((ID = 'TALB') and (tfAlbum in Changed)) or
              ((ID = 'TRCK') and (tfTrack in Changed)) or
              ((ID = 'TPOS') and (tfDisc in Changed)) or
              (((ID = 'TYER') or (ID = 'TDRC')) and (tfYear in Changed));
  end;

  procedure AddFrame(Field: TTagField; const ID, Value: string);
  begin
    if Field in Changed then
      Frames := Frames + TextFrame(ID, Value, OutVersion);
  end;

  procedure PromoteFromCurrent;
    procedure Preserve(Field: TTagField; const ID, Value: string);
    begin
      if not (Field in Changed) and (Value <> '') then
        Frames := Frames + TextFrame(ID, Value, OutVersion);
    end;
  begin
    Preserve(tfTitle, 'TIT2', Current.Title);
    Preserve(tfArtist, 'TPE1', Current.Artist);
    Preserve(tfAlbum, 'TALB', Current.Album);
    Preserve(tfTrack, 'TRCK', Current.TrackNumber);
    Preserve(tfDisc, 'TPOS', Current.DiscNumber);
    if OutVersion = 3 then
      Preserve(tfYear, 'TYER', Current.Year)
    else
      Preserve(tfYear, 'TDRC', Current.Year);
  end;

  procedure PromoteLegacy;
  var
    Legacy, Comment, Content: RawByteString;
    U: UnicodeString;
    K, CommentLength: Integer;

    procedure Preserve(Field: TTagField; const ID, Value: string);
    begin
      if not (Field in Changed) and (Value <> '') then
        Frames := Frames + TextFrame(ID, Value, OutVersion);
    end;

  begin
    if Offset <> 0 then
      Exit;
    Preserve(tfTitle, 'TIT2', Current.Title);
    Preserve(tfArtist, 'TPE1', Current.Artist);
    Preserve(tfAlbum, 'TALB', Current.Album);
    Preserve(tfTrack, 'TRCK', Current.TrackNumber);
    if OutVersion = 3 then
      Preserve(tfYear, 'TYER', Current.Year)
    else
      Preserve(tfYear, 'TDRC', Current.Year);
    if Input.Size < 128 then
      Exit;

    Legacy := '';
    Input.Position := Input.Size - 128;
    SetLength(Legacy, 128);
    Input.ReadBuffer(Legacy[1], 128);
    if Copy(Legacy, 1, 3) <> 'TAG' then
      Exit;

    if not EchoMini then
    begin
      CommentLength := 30;
      if (Legacy[126] = #0) and (Legacy[127] <> #0) then
        CommentLength := 28;
      Comment := Copy(Legacy, 98, CommentLength);
      K := Pos(#0, Comment);
      if K > 0 then
        SetLength(Comment, K - 1);
      Comment := Trim(Comment);
      U := '';
      for K := 1 to Length(Comment) do
        U := U + WideChar(Ord(Comment[K]));
      if U <> '' then
      begin
        Content := #3 + 'eng' + #0 + UTF8Encode(U);
        Frames := Frames + 'COMM' + EncSize(Length(Content), OutVersion = 4) + #0#0 + Content;
      end;
    end;

    if Ord(Legacy[128]) <> 255 then
      Frames := Frames + TextFrame('TCON', IntToStr(Ord(Legacy[128])), OutVersion);
  end;

begin
  Buffer[0] := 0;
  CheckStop(Stop);
  if IsFlacPathOrContent(Source) then
  begin
    WriteFlacCopy(Source, Output, Proposal, Fields, DeviceProfile, Stop);
    Exit;
  end;
  EchoMini := DeviceProfile = dpSnowSkyEchoMini;
  Current := Default(TTrack);
  Current.Path := Source;
  ReadTags(Current);

  Changed := [];
  if (tfTitle in Fields) and (Proposal.SuggestedTitle <> '') and (Proposal.SuggestedTitle <> Current.Title) then
    Include(Changed, tfTitle);
  if (tfArtist in Fields) and (Proposal.SuggestedArtist <> '') and (Proposal.SuggestedArtist <> Current.Artist) then
    Include(Changed, tfArtist);
  if (tfAlbum in Fields) and (Proposal.SuggestedAlbum <> '') and (Proposal.SuggestedAlbum <> Current.Album) then
    Include(Changed, tfAlbum);
  if (tfTrack in Fields) and (Proposal.SuggestedTrack <> '') and (Proposal.SuggestedTrack <> Current.TrackNumber) then
    Include(Changed, tfTrack);
  if (tfDisc in Fields) and (Proposal.SuggestedDisc <> '') and (Proposal.SuggestedDisc <> Current.DiscNumber) then
    Include(Changed, tfDisc);
  if (tfYear in Fields) and (Proposal.SuggestedYear <> '') and (Proposal.SuggestedYear <> Current.Year) then
    Include(Changed, tfYear);
  if (tfCover in Fields) and (Proposal.ProposedCoverData <> '') then
  begin
    if (Copy(Proposal.ProposedCoverData, 1, 2) <> #$FF#$D8) or
       not ValidCoverThumbnail(Proposal.ProposedCoverData, 600) then
      raise Exception.Create('A capa proposta precisa ser um JPEG padronizado de até 600 pixels.');
    if EchoMini and not IsBaselineJPEG(Proposal.ProposedCoverData) then
      raise Exception.Create('SnowSky Echo Mini exige capa em JPEG Baseline (não progressivo).');
    Include(Changed, tfCover);
  end;

  Input := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  try
    ReadLayout(Input, OrigVersion, Data, Offset, TagUnsync, HadStacked);
    RequireMPEG(Input, Offset);

    if EchoMini or (OrigVersion = 2) then
      OutVersion := 3
    else
      OutVersion := OrigVersion;

    ForceSanitizeRewrite := (EchoMini and (Offset > 0) and (OrigVersion <> 3)) or
                            (EchoMini and (HadStacked or TagUnsync));
    ApicCount := 0;
    P := 1;
    Frames := '';

    if OrigVersion = 2 then
      PromoteFromCurrent
    else
    while P <= Length(Data) do
    begin
      CheckStop(Stop);
      if Data[P] = #0 then
        Break;
      if P + 9 > Length(Data) then
        raise Exception.Create('Cabeçalho de quadro ID3 truncado.');

      FrameID := Copy(Data, P, 4);
      for J := 1 to 4 do
        if not (FrameID[J] in ['A'..'Z', '0'..'9']) then
          raise Exception.Create('Identificador de quadro inválido.');

      Size := SizeValue(Data, P + 4, OrigVersion = 4);
      if Size = 0 then
      begin
        if EchoMini then
          ForceSanitizeRewrite := True;
        Inc(P, 10);
        Continue;
      end;

      if Size > LongWord(Length(Data) - P - 9) then
        raise Exception.Create('Quadro ID3 truncado.');

      { Allow benign status flags in byte 1 (Data[P+8], e.g. TLEN 0x40), and DLI/unsync ($01/$02) on v2.4. }
      FrameUnsync := (OrigVersion = 4) and ((Ord(Data[P + 9]) and $02) <> 0);
      FrameHasDLI := (OrigVersion = 4) and ((Ord(Data[P + 9]) and $01) <> 0);
      if not (((OrigVersion = 4) and ((Ord(Data[P + 9]) and not $03) = 0)) or
              ((OrigVersion = 3) and (Data[P + 9] = #0))) then
        raise Exception.Create('Quadro ID3 com flags especiais: gravação bloqueada.');

      if (FrameID = 'SEEK') or (FrameID = 'ASPI') or (FrameID = 'MLLT') or
         (FrameID = 'RBUF') or (FrameID = 'SIGN') or (FrameID = 'ENCR') or
         (FrameID = 'AENC') or (FrameID = 'GRID') then
        raise Exception.Create('Quadro ID3 dependente de estrutura: ' + FrameID);

      BodyOff := 10;
      BodySize := Size;
      if FrameHasDLI then
      begin
        if BodySize < 4 then
          raise Exception.Create('Quadro ID3v2.4 com DLI truncado.');
        BodyOff := 14;
        Dec(BodySize, 4);
      end;
      FrameBody := Copy(Data, P + BodyOff, BodySize);
      if FrameUnsync then
        FrameBody := DeUnsyncID3(FrameBody)
      else if TagUnsync then
      begin
        if FrameID = 'APIC' then
        begin
          if not ValidCoverThumbnail(PictureData(FrameBody), 4096) then
          begin
            DeU := DeUnsyncID3(FrameBody);
            if ValidCoverThumbnail(PictureData(DeU), 4096) then
              FrameBody := DeU;
          end;
        end
        else
          FrameBody := DeUnsyncID3(FrameBody);
      end;

      Drop := Replaced(FrameID);
      if EchoMini and IsEchoMiniStrippedFrame(FrameID) then
      begin
        Drop := True;
        ForceSanitizeRewrite := True;
      end;

      if EchoMini and (OrigVersion = 4) and (FrameID = 'TDRC') and not (tfYear in Changed) then
      begin
        { Convert TDRC -> TYER if possible when downgrading v2.4 -> v2.3 }
        Drop := True;
        if Length(Current.Year) = 4 then
          Frames := Frames + TextFrame('TYER', Current.Year, 3);
      end;

      if FrameID = 'APIC' then
      begin
        if EchoMini then
        begin
          if tfCover in Changed then
          begin
            Drop := True;
            ForceSanitizeRewrite := True;
          end
          else
          begin
            Kind := PictureType(FrameBody, DescriptionStart);
            Inc(ApicCount);
            if (ApicCount > 1) or (Kind <> 3) then
            begin
              Drop := True;
              ForceSanitizeRewrite := True;
            end;
          end;
        end
        else if tfCover in Changed then
        begin
          Kind := PictureType(FrameBody, DescriptionStart);
          if Kind < 0 then
            raise Exception.Create('Quadro de capa existente inválido; substituição bloqueada.');
          Drop := Kind = 3;
        end;
      end;

      if not Drop then
      begin
        if (OrigVersion <> OutVersion) or (Data[P + 8] <> #0) or TagUnsync or FrameUnsync or FrameHasDLI then
        begin
          if (FrameID <> 'TXXX') and (OrigVersion = 4) and (OutVersion = 3) and
             (FrameID[1] = 'T') and (Length(FrameBody) >= 1) and (FrameBody[1] = #3) then
          begin
            CleanVal := CleanV24TextForV23(FrameID, Copy(FrameBody, 2, MaxInt));
            if CleanVal <> '' then
              Frames := Frames + TextFrame(FrameID, CleanVal, 3);
          end
          else
            Frames := Frames + FrameID + EncSize(Length(FrameBody), OutVersion = 4) + #0#0 + FrameBody;
        end
        else
          Frames := Frames + Copy(Data, P, 10 + Size);
      end;
      Inc(P, 10 + Size);
    end;

    if (Changed = []) and not ForceSanitizeRewrite then
      Input.Position := 0
    else
    begin
      AddFrame(tfTitle, 'TIT2', Proposal.SuggestedTitle);
      AddFrame(tfArtist, 'TPE1', Proposal.SuggestedArtist);
      AddFrame(tfAlbum, 'TALB', Proposal.SuggestedAlbum);
      AddFrame(tfTrack, 'TRCK', Proposal.SuggestedTrack);
      AddFrame(tfDisc, 'TPOS', Proposal.SuggestedDisc);
      if OutVersion = 3 then
        AddFrame(tfYear, 'TYER', Proposal.SuggestedYear)
      else
        AddFrame(tfYear, 'TDRC', Proposal.SuggestedYear);

      PromoteLegacy;

      if tfCover in Changed then
      begin
        Payload := #0 + 'image/jpeg' + #0#3 + 'Front cover' + #0 + Proposal.ProposedCoverData;
        Frames := 'APIC' + EncSize(Length(Payload), OutVersion = 4) + #0#0 + Payload + Frames;
      end;

      Frames := Frames + StringOfChar(#0, 1024);
      if Length(Frames) > 32 * 1024 * 1024 then
        raise Exception.Create('Tag resultante muito grande.');

      Header := 'ID3' + Chr(OutVersion) + #0#0 + EncSize(Length(Frames), True);
      Output.WriteBuffer(Header[1], Length(Header));
      Output.WriteBuffer(Frames[1], Length(Frames));
      Input.Position := Offset;
    end;

    repeat
      CheckStop(Stop);
      N := Input.Read(Buffer, SizeOf(Buffer));
      if N > 0 then
        Output.WriteBuffer(Buffer, N);
    until N = 0;
  finally
    Input.Free;
  end;
end;

end.
