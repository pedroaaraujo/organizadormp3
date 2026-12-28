unit FlacSupport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore, FileSafety;

function IsFlacFile(const Path: string): Boolean;
function IsFlacPathOrContent(const Path: string): Boolean;
function FlacAudioStart(const Path: string): Int64;
procedure ReadFlacTags(var T: TTrack);
function ReadFlacFrontCover(const Path: string): RawByteString;
procedure WriteFlacCopy(const Source: string; Output: TStream; const Proposal: TTrack;
  Fields: TTagFields; DeviceProfile: TDeviceProfile = dpStandard; Stop: TStopCheck = nil);

implementation

uses
  CoverValidation;

const
  BLOCK_STREAMINFO     = 0;
  BLOCK_PADDING        = 1;
  BLOCK_APPLICATION    = 2;
  BLOCK_SEEKTABLE      = 3;
  BLOCK_VORBIS_COMMENT = 4;
  BLOCK_CUESHEET       = 5;
  BLOCK_PICTURE        = 6;

function FindFlacMagic(Stream: TStream; out MagicOffset: Int64; out HadSpuriousID3: Boolean): Boolean; forward;

function IsFlacFile(const Path: string): Boolean;
begin
  Result := SameText(ExtractFileExt(Path), '.flac');
end;

function IsFlacPathOrContent(const Path: string): Boolean;
var
  S: TFileStream;
  Dummy: Int64;
  HadID3: Boolean;
begin
  if IsFlacFile(Path) then
    Exit(True);
  Result := False;
  if not FileExists(Path) then
    Exit;
  try
    S := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      Result := FindFlacMagic(S, Dummy, HadID3);
    finally
      S.Free;
    end;
  except
    Result := False;
  end;
end;

function ReadBE24(const S: RawByteString; P: Integer): LongWord;
begin
  Result := (LongWord(Ord(S[P])) shl 16) or
            (LongWord(Ord(S[P + 1])) shl 8) or
             LongWord(Ord(S[P + 2]));
end;

function ReadBE32(const S: RawByteString; P: Integer): LongWord;
begin
  Result := (LongWord(Ord(S[P])) shl 24) or
            (LongWord(Ord(S[P + 1])) shl 16) or
            (LongWord(Ord(S[P + 2])) shl 8) or
             LongWord(Ord(S[P + 3]));
end;

function ReadLE32(const S: RawByteString; P: Integer): LongWord;
begin
  Result :=  LongWord(Ord(S[P])) or
            (LongWord(Ord(S[P + 1])) shl 8) or
            (LongWord(Ord(S[P + 2])) shl 16) or
            (LongWord(Ord(S[P + 3])) shl 24);
end;

function WriteBE24(V: LongWord): RawByteString;
begin
  Result := '';
  SetLength(Result, 3);
  Result[1] := Chr((V shr 16) and $FF);
  Result[2] := Chr((V shr 8) and $FF);
  Result[3] := Chr(V and $FF);
end;

function WriteBE32(V: LongWord): RawByteString;
begin
  Result := '';
  SetLength(Result, 4);
  Result[1] := Chr((V shr 24) and $FF);
  Result[2] := Chr((V shr 16) and $FF);
  Result[3] := Chr((V shr 8) and $FF);
  Result[4] := Chr(V and $FF);
end;

function WriteLE32(V: LongWord): RawByteString;
begin
  Result := '';
  SetLength(Result, 4);
  Result[1] := Chr(V and $FF);
  Result[2] := Chr((V shr 8) and $FF);
  Result[3] := Chr((V shr 16) and $FF);
  Result[4] := Chr((V shr 24) and $FF);
end;

function FindFlacMagic(Stream: TStream; out MagicOffset: Int64; out HadSpuriousID3: Boolean): Boolean;
var
  Hdr: RawByteString;
  Id3Size: LongWord;
begin
  Result := False;
  MagicOffset := 0;
  HadSpuriousID3 := False;
  Hdr := '';
  Stream.Position := 0;
  if Stream.Size < 4 then
    Exit;

  SetLength(Hdr, 4);
  Stream.ReadBuffer(Hdr[1], 4);
  if Hdr = 'fLaC' then
    Exit(True);

  { Handle spurious ID3v2 header prepended to FLAC }
  if (Copy(Hdr, 1, 3) = 'ID3') and (Stream.Size >= 14) then
  begin
    Stream.Position := 0;
    SetLength(Hdr, 10);
    Stream.ReadBuffer(Hdr[1], 10);
    if (Ord(Hdr[7]) <= 127) and (Ord(Hdr[8]) <= 127) and
       (Ord(Hdr[9]) <= 127) and (Ord(Hdr[10]) <= 127) then
    begin
      Id3Size := (LongWord(Ord(Hdr[7])) shl 21) or
                 (LongWord(Ord(Hdr[8])) shl 14) or
                 (LongWord(Ord(Hdr[9])) shl 7) or
                  LongWord(Ord(Hdr[10]));
      if Int64(10) + Int64(Id3Size) + 4 <= Stream.Size then
      begin
        Stream.Position := 10 + Int64(Id3Size);
        SetLength(Hdr, 4);
        Stream.ReadBuffer(Hdr[1], 4);
        if Hdr = 'fLaC' then
        begin
          MagicOffset := 10 + Int64(Id3Size);
          HadSpuriousID3 := True;
          Exit(True);
        end;
      end;
    end;
  end;
end;

function FlacAudioStart(const Path: string): Int64;
var
  Stream: TFileStream;
  MagicOff: Int64;
  HadID3, IsLast: Boolean;
  BlockHdr: RawByteString;
  BlockType: Byte;
  BlockLen: LongWord;
  Sync: array[0..1] of Byte;
begin
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    if not FindFlacMagic(Stream, MagicOff, HadID3) then
      raise Exception.Create('Assinatura fLaC não encontrada.');

    Stream.Position := MagicOff + 4;
    BlockHdr := '';
    SetLength(BlockHdr, 4);
    repeat
      if Stream.Position + 4 > Stream.Size then
        raise Exception.Create('Bloco de metadados FLAC truncado.');
      Stream.ReadBuffer(BlockHdr[1], 4);
      IsLast := (Ord(BlockHdr[1]) and $80) <> 0;
      BlockType := Ord(BlockHdr[1]) and $7F;
      BlockLen := ReadBE24(BlockHdr, 2);
      if BlockType = 127 then
        raise Exception.Create('Tipo de bloco FLAC inválido.');
      if Stream.Position + Int64(BlockLen) > Stream.Size then
        raise Exception.Create('Corpo de bloco FLAC truncado.');
      Stream.Seek(BlockLen, soFromCurrent);
    until IsLast;

    Result := Stream.Position;
    if Result + 2 <= Stream.Size then
    begin
      Sync[0] := 0;
      Sync[1] := 0;
      Stream.ReadBuffer(Sync[0], 2);
      if not ((Sync[0] = $FF) and ((Sync[1] = $F8) or (Sync[1] = $F9))) then
        raise Exception.Create('Quadro de áudio FLAC inválido após metadados.');
    end;
  finally
    Stream.Free;
  end;
end;

procedure ParseVorbisComment(const Body: RawByteString; out Vendor: string; Comments: TStringList);
var
  P, VendorLen, Count, ItemLen, I: LongWord;
begin
  Vendor := '';
  Comments.Clear;
  if Length(Body) < 8 then
    Exit;
  VendorLen := ReadLE32(Body, 1);
  P := 5;
  if P + VendorLen > LongWord(Length(Body)) + 1 then
    Exit;
  Vendor := Copy(Body, P, VendorLen);
  Inc(P, VendorLen);
  if P + 3 > LongWord(Length(Body)) then
    Exit;
  Count := ReadLE32(Body, P);
  Inc(P, 4);
  if Count > 10000 then
    Count := 10000;
  for I := 1 to Count do
  begin
    if P + 3 > LongWord(Length(Body)) then
      Break;
    ItemLen := ReadLE32(Body, P);
    Inc(P, 4);
    if (ItemLen > 4 * 1024 * 1024) or (P + ItemLen - 1 > LongWord(Length(Body))) then
      Break;
    Comments.Add(Copy(Body, P, ItemLen));
    Inc(P, ItemLen);
  end;
end;

function BuildVorbisComment(const Vendor: string; Comments: TStringList): RawByteString;
var
  I: Integer;
  Item: RawByteString;
begin
  Result := WriteLE32(Length(Vendor)) + Vendor + WriteLE32(Comments.Count);
  for I := 0 to Comments.Count - 1 do
  begin
    Item := Comments[I];
    Result := Result + WriteLE32(Length(Item)) + Item;
  end;
end;

function ParsePictureBlock(const Body: RawByteString; out PicType: LongWord;
  out Mime: string; out ImageData: RawByteString): Boolean;
var
  P, MimeLen, DescLen, DataLen: LongWord;
begin
  Result := False;
  PicType := 0;
  Mime := '';
  ImageData := '';
  if Length(Body) < 32 then
    Exit;
  PicType := ReadBE32(Body, 1);
  MimeLen := ReadBE32(Body, 5);
  P := 9;
  if P + MimeLen + 3 > LongWord(Length(Body)) then
    Exit;
  Mime := Copy(Body, P, MimeLen);
  Inc(P, MimeLen);
  DescLen := ReadBE32(Body, P);
  Inc(P, 4 + DescLen);
  { Skip width, height, color depth, colors }
  Inc(P, 16);
  if P + 3 > LongWord(Length(Body)) then
    Exit;
  DataLen := ReadBE32(Body, P);
  Inc(P, 4);
  if (DataLen = 0) or (P + DataLen - 1 > LongWord(Length(Body))) then
    Exit;
  ImageData := Copy(Body, P, DataLen);
  Result := True;
end;

function BuildPictureBlock(const JpegData: RawByteString): RawByteString;
var
  W, H: LongWord;
  Mime, Desc: string;
begin
  W := 0;
  H := 0;
  GetImageDimensions(JpegData, W, H);
  Mime := 'image/jpeg';
  Desc := 'Front cover';
  Result := WriteBE32(3) +
            WriteBE32(Length(Mime)) + Mime +
            WriteBE32(Length(Desc)) + Desc +
            WriteBE32(W) +
            WriteBE32(H) +
            WriteBE32(24) +
            WriteBE32(0) +
            WriteBE32(Length(JpegData)) + JpegData;
end;

procedure ReadFlacTags(var T: TTrack);
var
  Stream: TFileStream;
  MagicOff: Int64;
  HadID3, IsLast: Boolean;
  BlockHdr, Body: RawByteString;
  BlockType: Byte;
  BlockLen: LongWord;
  Vendor, Line, Key, Val: string;
  Comments: TStringList;
  I, Eq: Integer;
begin
  T.FlacMaxBlockSize := 0;
  Stream := TFileStream.Create(T.Path, fmOpenRead or fmShareDenyWrite);
  try
    if not FindFlacMagic(Stream, MagicOff, HadID3) then
    begin
      T.Note := 'Arquivo FLAC inválido (assinatura fLaC ausente)';
      Exit;
    end;
    if HadID3 then
      T.Note := 'FLAC com cabeçalho ID3v2 espúrio (será removido ao aplicar)';

    Stream.Position := MagicOff + 4;
    BlockHdr := '';
    SetLength(BlockHdr, 4);
    Comments := TStringList.Create;
    try
      repeat
        if Stream.Position + 4 > Stream.Size then
          Break;
        Stream.ReadBuffer(BlockHdr[1], 4);
        IsLast := (Ord(BlockHdr[1]) and $80) <> 0;
        BlockType := Ord(BlockHdr[1]) and $7F;
        BlockLen := ReadBE24(BlockHdr, 2);
        if Stream.Position + Int64(BlockLen) > Stream.Size then
          Break;

        if (BlockType = BLOCK_STREAMINFO) and (BlockLen >= 4) then
        begin
          Body := '';
          SetLength(Body, BlockLen);
          Stream.ReadBuffer(Body[1], BlockLen);
          T.FlacMaxBlockSize := (Word(Ord(Body[3])) shl 8) or Word(Ord(Body[4]));
          if T.FlacMaxBlockSize > 4096 then
          begin
            if T.Note <> '' then
              T.Note := T.Note + '; ';
            T.Note := T.Note + Format('FLAC max_block_size=%d (>4096 pode falhar no SnowSky Echo Mini)', [T.FlacMaxBlockSize]);
          end;
        end
        else if (BlockType = BLOCK_VORBIS_COMMENT) and (BlockLen <= 16 * 1024 * 1024) then
        begin
          Body := '';
          SetLength(Body, BlockLen);
          if BlockLen > 0 then
            Stream.ReadBuffer(Body[1], BlockLen);
          ParseVorbisComment(Body, Vendor, Comments);
          for I := 0 to Comments.Count - 1 do
          begin
            Line := Comments[I];
            Eq := Pos('=', Line);
            if Eq <= 1 then
              Continue;
            Key := UpperCase(Copy(Line, 1, Eq - 1));
            Val := Trim(Copy(Line, Eq + 1, MaxInt));
            if Val = '' then
              Continue;
            if Key = 'TITLE' then
              T.Title := Val
            else if Key = 'ARTIST' then
              T.Artist := Val
            else if Key = 'ALBUM' then
              T.Album := Val
            else if Key = 'TRACKNUMBER' then
              T.TrackNumber := Val
            else if Key = 'DISCNUMBER' then
              T.DiscNumber := Val
            else if (Key = 'DATE') or (Key = 'YEAR') then
              T.Year := Val;
          end;
        end
        else if BlockType = BLOCK_PICTURE then
        begin
          T.HasCover := True;
          Stream.Seek(BlockLen, soFromCurrent);
        end
        else
          Stream.Seek(BlockLen, soFromCurrent);
      until IsLast;
    finally
      Comments.Free;
    end;
  finally
    Stream.Free;
  end;
end;

function ReadFlacFrontCover(const Path: string): RawByteString;
var
  Stream: TFileStream;
  MagicOff: Int64;
  HadID3, IsLast: Boolean;
  BlockHdr, Body, Img, FallbackImg: RawByteString;
  Mime: string;
  BlockType: Byte;
  BlockLen, PicType: LongWord;
begin
  Result := '';
  FallbackImg := '';
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    if not FindFlacMagic(Stream, MagicOff, HadID3) then
      Exit;

    Stream.Position := MagicOff + 4;
    BlockHdr := '';
    SetLength(BlockHdr, 4);
    repeat
      if Stream.Position + 4 > Stream.Size then
        Break;
      Stream.ReadBuffer(BlockHdr[1], 4);
      IsLast := (Ord(BlockHdr[1]) and $80) <> 0;
      BlockType := Ord(BlockHdr[1]) and $7F;
      BlockLen := ReadBE24(BlockHdr, 2);
      if Stream.Position + Int64(BlockLen) > Stream.Size then
        Break;

      if (BlockType = BLOCK_PICTURE) and (BlockLen <= 16 * 1024 * 1024) then
      begin
        Body := '';
        SetLength(Body, BlockLen);
        Stream.ReadBuffer(Body[1], BlockLen);
        if ParsePictureBlock(Body, PicType, Mime, Img) then
        begin
          if PicType = 3 then
            Exit(Img);
          if FallbackImg = '' then
            FallbackImg := Img;
        end;
      end
      else
        Stream.Seek(BlockLen, soFromCurrent);
    until IsLast;
    Result := FallbackImg;
  finally
    Stream.Free;
  end;
end;

procedure WriteBlock(Output: TStream; BlockType: Byte; IsLast: Boolean; const Body: RawByteString);
var
  Hdr: RawByteString;
  B: Byte;
begin
  B := BlockType and $7F;
  if IsLast then
    B := B or $80;
  Hdr := Chr(B) + WriteBE24(Length(Body));
  Output.WriteBuffer(Hdr[1], 4);
  if Body <> '' then
    Output.WriteBuffer(Body[1], Length(Body));
end;

procedure WriteFlacCopy(const Source: string; Output: TStream; const Proposal: TTrack;
  Fields: TTagFields; DeviceProfile: TDeviceProfile; Stop: TStopCheck);
var
  Input: TFileStream;
  MagicOff, AudioOff: Int64;
  HadID3, IsLast, EchoMini, ReplaceCover, KeptFrontPic: Boolean;
  BlockHdr, Body, StreamInfoBody, VorbisBody, NewPicBody, PicImg, PadBody: RawByteString;
  Vendor, Mime: string;
  BlockType: Byte;
  BlockLen, PicType: LongWord;
  Comments, KeptComments: TStringList;
  PreservedTypes: array of Byte;
  PreservedBodies: array of RawByteString;
  I, N, Eq: Integer;
  Key, Val: string;
  Buffer: array[0..65535] of Byte;
  BytesRead: Integer;
  Changed: TTagFields;
  Current: TTrack;

  procedure SetTag(const TagName, Value: string);
  var
    J: Integer;
    NewComments: TStringList;
    Line, K: string;
  begin
    NewComments := TStringList.Create;
    try
      for J := 0 to KeptComments.Count - 1 do
      begin
        Line := KeptComments[J];
        Eq := Pos('=', Line);
        if Eq > 1 then
        begin
          K := UpperCase(Copy(Line, 1, Eq - 1));
          if (K = TagName) or ((TagName = 'DATE') and (K = 'YEAR')) then
            Continue;
        end;
        NewComments.Add(Line);
      end;
      if Value <> '' then
        NewComments.Add(TagName + '=' + Value);
      KeptComments.Assign(NewComments);
    finally
      NewComments.Free;
    end;
  end;

  procedure KeepBlock(AType: Byte; const ABody: RawByteString);
  var
    Idx: Integer;
  begin
    Idx := Length(PreservedTypes);
    SetLength(PreservedTypes, Idx + 1);
    SetLength(PreservedBodies, Idx + 1);
    PreservedTypes[Idx] := AType;
    PreservedBodies[Idx] := ABody;
  end;

begin
  Buffer[0] := 0;
  CheckStop(Stop);
  EchoMini := DeviceProfile = dpSnowSkyEchoMini;
  Current := Default(TTrack);
  Current.Path := Source;
  ReadFlacTags(Current);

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

  ReplaceCover := (tfCover in Fields) and (Proposal.ProposedCoverData <> '');
  if ReplaceCover then
  begin
    if (Copy(Proposal.ProposedCoverData, 1, 2) <> #$FF#$D8) or
       not ValidCoverThumbnail(Proposal.ProposedCoverData, 600) then
      raise Exception.Create('A capa proposta precisa ser um JPEG padronizado de até 600 pixels.');
    if EchoMini and not IsBaselineJPEG(Proposal.ProposedCoverData) then
      raise Exception.Create('SnowSky Echo Mini exige capa em JPEG Baseline (não progressivo).');
    Include(Changed, tfCover);
  end;

  { Validate audio framing first }
  AudioOff := FlacAudioStart(Source);

  Input := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  Comments := TStringList.Create;
  KeptComments := TStringList.Create;
  try
    if not FindFlacMagic(Input, MagicOff, HadID3) then
      raise Exception.Create('Assinatura fLaC não encontrada.');

    if (Changed = []) and not HadID3 and not EchoMini then
    begin
      { Fast byte-identical copy }
      Input.Position := 0;
      repeat
        CheckStop(Stop);
        BytesRead := Input.Read(Buffer, SizeOf(Buffer));
        if BytesRead > 0 then
          Output.WriteBuffer(Buffer, BytesRead);
      until BytesRead = 0;
      Exit;
    end;

    StreamInfoBody := '';
    Vendor := 'OrganizadorMP3';
    PreservedTypes := nil;
    PreservedBodies := nil;
    KeptFrontPic := False;

    Input.Position := MagicOff + 4;
    BlockHdr := '';
    SetLength(BlockHdr, 4);
    repeat
      CheckStop(Stop);
      if Input.Position + 4 > Input.Size then
        raise Exception.Create('Bloco FLAC truncado.');
      Input.ReadBuffer(BlockHdr[1], 4);
      IsLast := (Ord(BlockHdr[1]) and $80) <> 0;
      BlockType := Ord(BlockHdr[1]) and $7F;
      BlockLen := ReadBE24(BlockHdr, 2);
      if Input.Position + Int64(BlockLen) > Input.Size then
        raise Exception.Create('Corpo FLAC truncado.');

      Body := '';
      if BlockLen > 0 then
      begin
        SetLength(Body, BlockLen);
        Input.ReadBuffer(Body[1], BlockLen);
      end;

      case BlockType of
        BLOCK_STREAMINFO:
          StreamInfoBody := Body;
        BLOCK_VORBIS_COMMENT:
          ParseVorbisComment(Body, Vendor, Comments);
        BLOCK_SEEKTABLE:
          KeepBlock(BLOCK_SEEKTABLE, Body);
        BLOCK_APPLICATION, BLOCK_CUESHEET:
          if not EchoMini then
            KeepBlock(BlockType, Body);
        BLOCK_PICTURE:
          begin
            if ReplaceCover then
            begin
              if not EchoMini and ParsePictureBlock(Body, PicType, Mime, PicImg) and (PicType <> 3) then
                KeepBlock(BLOCK_PICTURE, Body);
            end
            else
            begin
              if EchoMini then
              begin
                { Keep at most one front cover in Echo Mini mode }
                if not KeptFrontPic and ParsePictureBlock(Body, PicType, Mime, PicImg) and (PicType = 3) then
                begin
                  KeepBlock(BLOCK_PICTURE, Body);
                  KeptFrontPic := True;
                end;
              end
              else
                KeepBlock(BLOCK_PICTURE, Body);
            end;
          end;
        BLOCK_PADDING:
          ; { Rebuilt cleanly below }
      end;
    until IsLast;

    if StreamInfoBody = '' then
      raise Exception.Create('Bloco STREAMINFO ausente no arquivo FLAC.');

    { Build updated Vorbis comments }
    for I := 0 to Comments.Count - 1 do
    begin
      Key := '';
      Eq := Pos('=', Comments[I]);
      if Eq > 1 then
        Key := UpperCase(Copy(Comments[I], 1, Eq - 1));
      if EchoMini and ((Key = 'COMMENT') or (Key = 'DESCRIPTION')) then
        Continue;
      KeptComments.Add(Comments[I]);
    end;

    if tfTitle in Changed then SetTag('TITLE', Proposal.SuggestedTitle);
    if tfArtist in Changed then SetTag('ARTIST', Proposal.SuggestedArtist);
    if tfAlbum in Changed then SetTag('ALBUM', Proposal.SuggestedAlbum);
    if tfTrack in Changed then SetTag('TRACKNUMBER', Proposal.SuggestedTrack);
    if tfDisc in Changed then SetTag('DISCNUMBER', Proposal.SuggestedDisc);
    if tfYear in Changed then
    begin
      Val := Proposal.SuggestedYear;
      if (Length(Val) <> 4) or (StrToIntDef(Val, 0) < 1) then
        raise Exception.Create('Informe o novo ano com quatro dígitos.');
      SetTag('DATE', Val);
    end;

    VorbisBody := BuildVorbisComment(Vendor, KeptComments);

    { Write FLAC stream }
    Output.WriteBuffer('fLaC'[1], 4);
    WriteBlock(Output, BLOCK_STREAMINFO, False, StreamInfoBody);
    WriteBlock(Output, BLOCK_VORBIS_COMMENT, False, VorbisBody);

    for I := 0 to High(PreservedTypes) do
      WriteBlock(Output, PreservedTypes[I], False, PreservedBodies[I]);

    if ReplaceCover then
    begin
      NewPicBody := BuildPictureBlock(Proposal.ProposedCoverData);
      WriteBlock(Output, BLOCK_PICTURE, False, NewPicBody);
    end;

    { Write 4096-byte padding as last metadata block }
    PadBody := StringOfChar(#0, 4096);
    WriteBlock(Output, BLOCK_PADDING, True, PadBody);

    { Copy raw audio frames byte-for-byte }
    Input.Position := AudioOff;
    repeat
      CheckStop(Stop);
      BytesRead := Input.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
        Output.WriteBuffer(Buffer, BytesRead);
    until BytesRead = 0;

    N := Length(PreservedTypes);
    if N >= 0 then ;
  finally
    KeptComments.Free;
    Comments.Free;
    Input.Free;
  end;
end;

end.
