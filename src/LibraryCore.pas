unit LibraryCore;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TDeviceProfile = (dpStandard, dpSnowSkyEchoMini);
  TTagField = (tfTitle, tfArtist, tfAlbum, tfTrack, tfDisc, tfYear, tfCover);
  TTagFields = set of TTagField;

const
  AllTagFields: TTagFields = [tfTitle, tfArtist, tfAlbum, tfTrack, tfDisc, tfYear, tfCover];

type
  TTrack = record
    Path: string;
    Title: string;
    Artist: string;
    Album: string;
    TrackNumber: string;
    DiscNumber: string;
    Year: string;
    Note: string;
    SourceHash: string;
    CoverSource: string;
    CoverDescription: string;
    ProposedCoverData: RawByteString;
    SuggestedTitle: string;
    SuggestedArtist: string;
    SuggestedName: string;
    SuggestedTargetPath: string;
    Evidence: string;
    SuggestedAlbum: string;
    SuggestedTrack: string;
    PatternLabel: string;
    Conflict: string;
    SuggestedYear: string;
    SuggestedDisc: string;
    RecordingID: string;
    ReleaseID: string;
    SuggestedCoverURL: string;
    HasCover: Boolean;
    Selected: Boolean;
    ManuallyEdited: Boolean;
    FlacMaxBlockSize: Word;
    Origins: array[0..6] of string; { título, artista, álbum, faixa, ano, disco, capa }
  end;

  TTracks = array of TTrack;

function IsSupportedAudioExt(const Path: string): Boolean;
function NormalizeText(const S: string): string;
function SafeName(S: string): string;
procedure Suggest(var T: TTrack);
procedure ReadTags(var T: TTrack);
function DeviceProfileToStr(Profile: TDeviceProfile): string;
function StrToDeviceProfile(const S: string): TDeviceProfile;
function DeUnsyncID3(const S: RawByteString): RawByteString;

implementation

uses
  FlacSupport;

function IsSupportedAudioExt(const Path: string): Boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(Path));
  Result := (Ext = '.mp3') or (Ext = '.flac');
end;

function DeviceProfileToStr(Profile: TDeviceProfile): string;
begin
  case Profile of
    dpSnowSkyEchoMini: Result := 'snowsky_echo_mini';
  else
    Result := 'standard';
  end;
end;

function StrToDeviceProfile(const S: string): TDeviceProfile;
var
  Key: string;
begin
  Key := LowerCase(Trim(S));
  if (Key = 'snowsky_echo_mini') or (Key = 'echo_mini') or (Key = 'echomini') then
    Result := dpSnowSkyEchoMini
  else
    Result := dpStandard;
end;

function NormalizeText(const S: string): string;
var
  I: Integer;
  InSpace: Boolean;
  C: Char;
begin
  Result := '';
  InSpace := True;
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if C in ['_', #9, #10, #13, ' '] then
    begin
      if not InSpace then
        Result := Result + ' ';
      InSpace := True;
    end
    else
    begin
      Result := Result + C;
      InSpace := False;
    end;
  end;
  Result := Trim(Result);
end;

function SafeName(S: string): string;
var
  I: Integer;
  Stem: string;
begin
  for I := 1 to Length(S) do
  begin
    if (Ord(S[I]) < 32) or (S[I] in ['<', '>', ':', '"', '/', '\', '|', '?', '*']) then
      S[I] := '-';
  end;

  S := Trim(S);
  while (Length(S) > 0) and (S[Length(S)] in ['.', ' ']) do
    Delete(S, Length(S), 1);

  if S = '' then
    S := 'sem titulo';

  Stem := UpperCase(S);
  I := Pos('.', Stem);
  if I > 0 then
    Stem := Copy(Stem, 1, I - 1);
  Stem := Trim(Stem);

  if (Stem = 'CON') or (Stem = 'PRN') or (Stem = 'AUX') or (Stem = 'NUL') or
     (Stem = 'CONIN$') or (Stem = 'CONOUT$') or
     ((Length(Stem) = 4) and ((Copy(Stem, 1, 3) = 'COM') or (Copy(Stem, 1, 3) = 'LPT')) and
      (Stem[4] in ['1'..'9'])) then
    S := '_' + S;

  Result := S;
end;

function CleanYear(const RawYear: string): string;
var
  S: string;
  Y, I: Integer;
begin
  Result := '';
  S := Trim(RawYear);
  if Length(S) < 4 then
    Exit;
  for I := 1 to 4 do
    if not (S[I] in ['0'..'9']) then
      Exit(S);
  if TryStrToInt(Copy(S, 1, 4), Y) and (Y >= 1900) and (Y <= 2100) then
    Result := Copy(S, 1, 4)
  else
    Result := S;
end;

function IsPlaceholderTitle(const S: string): Boolean;
var
  L, Rest: string;
  N: Integer;
begin
  L := LowerCase(Trim(S));
  Result := False;
  if Copy(L, 1, 6) = 'track ' then
  begin
    Rest := Trim(Copy(L, 7, MaxInt));
    Result := TryStrToInt(Rest, N);
  end
  else if Copy(L, 1, 6) = 'faixa ' then
  begin
    Rest := Trim(Copy(L, 7, MaxInt));
    Result := TryStrToInt(Rest, N);
  end
  else if Copy(L, 1, 6) = 'audio ' then
  begin
    Rest := Trim(Copy(L, 7, MaxInt));
    Result := TryStrToInt(Rest, N);
  end;
end;

procedure Suggest(var T: TTrack);
var
  Base, First, Second, Third, Rest, Prefix: string;
  FileArtist, FileTrack, FileTitle: string;
  P, P2, N, O, Sp: Integer;
  Inferred: Boolean;

  function IsTrackNumber(const Value: string): Boolean;
  begin
    Result := (Length(Value) >= 1) and (Length(Value) <= 3) and TryStrToInt(Value, N) and (N > 0);
  end;

  function StripLeadingDotNumber(const S: string; out Num, Tail: string): Boolean;
  var
    Idx: Integer;
  begin
    Result := False;
    Num := '';
    Tail := '';
    Idx := 1;
    while (Idx <= Length(S)) and (S[Idx] in ['0'..'9']) do
      Inc(Idx);
    if (Idx > 1) and (Idx <= 4) and (Idx < Length(S)) and (S[Idx] = '.') then
    begin
      Num := Copy(S, 1, Idx - 1);
      Tail := Trim(Copy(S, Idx + 1, MaxInt));
      Result := Tail <> '';
    end;
  end;

begin
  for O := 0 to 6 do
    T.Origins[O] := 'Tag existente';

  T.SuggestedTitle := NormalizeText(T.Title);
  T.SuggestedArtist := NormalizeText(T.Artist);
  T.SuggestedAlbum := NormalizeText(T.Album);
  T.SuggestedTrack := Trim(T.TrackNumber);
  T.SuggestedYear := CleanYear(T.Year);
  T.SuggestedDisc := Trim(T.DiscNumber);
  T.ManuallyEdited := False;
  T.Evidence := 'Normalização das tags existentes';

  if (T.SuggestedYear <> Trim(T.Year)) and (T.SuggestedYear <> '') then
    T.Origins[4] := 'Ano normalizado (4 dígitos)';

  Base := NormalizeText(ChangeFileExt(ExtractFileName(T.Path), ''));
  FileArtist := '';
  FileTrack := '';
  FileTitle := Base;
  T.PatternLabel := 'Nome simples';

  P := Pos(' - ', Base);
  if P > 1 then
  begin
    First := Copy(Base, 1, P - 1);
    Rest := Copy(Base, P + 3, MaxInt);
    P := Pos(' - ', Rest);
    Second := '';
    if P > 0 then
      Second := Copy(Rest, 1, P - 1);

    if IsTrackNumber(First) then
    begin
      FileTrack := First;
      FileTitle := Rest;
      T.PatternLabel := 'Faixa - Título';
    end
    else
    begin
      FileArtist := First;
      FileTitle := Rest;
      T.PatternLabel := 'Artista - Título';
      if (P > 0) and IsTrackNumber(Second) then
      begin
        FileTrack := Second;
        FileTitle := Copy(Rest, P + 3, MaxInt);
        T.PatternLabel := 'Artista - Faixa - Título';
      end;
    end;
  end
  else if StripLeadingDotNumber(Base, First, Rest) then
  begin
    FileTrack := First;
    FileTitle := Rest;
    T.PatternLabel := 'Faixa. Título';
  end
  else
  begin
    { Try NN-Title-Artist (tight hyphens) }
    P := Pos('-', Base);
    if P > 1 then
    begin
      First := Trim(Copy(Base, 1, P - 1));
      Rest := Trim(Copy(Base, P + 1, MaxInt));
      P2 := Pos('-', Rest);
      if IsTrackNumber(First) and (P2 > 1) then
      begin
        Second := Trim(Copy(Rest, 1, P2 - 1));
        Third := Trim(Copy(Rest, P2 + 1, MaxInt));
        if (Second <> '') and (Third <> '') then
        begin
          FileTrack := First;
          FileTitle := Second;
          FileArtist := Third;
          T.PatternLabel := 'Faixa-Título-Artista';
        end;
      end
      else if (T.SuggestedArtist <> '') and (Rest <> '') and
              (LowerCase(NormalizeText(Rest)) = LowerCase(T.SuggestedArtist)) then
      begin
        FileTitle := First;
        FileArtist := Rest;
        T.PatternLabel := 'Título-Artista';
      end;
    end;

    { Try NN Title (1-2 digits followed by space and title) }
    if T.PatternLabel = 'Nome simples' then
    begin
      Sp := Pos(' ', Base);
      if (Sp >= 2) and (Sp <= 3) then
      begin
        Prefix := Copy(Base, 1, Sp - 1);
        Rest := Trim(Copy(Base, Sp + 1, MaxInt));
        if IsTrackNumber(Prefix) and (Rest <> '') then
        begin
          FileTrack := Prefix;
          FileTitle := Rest;
          T.PatternLabel := 'Faixa Título';
        end;
      end;
    end;
  end;

  Inferred := False;
  if (T.SuggestedArtist = '') and (FileArtist <> '') then
  begin
    T.SuggestedArtist := FileArtist;
    T.Origins[1] := 'Nome do arquivo — conferir';
    Inferred := True;
  end;
  if (T.SuggestedTrack = '') and (FileTrack <> '') then
  begin
    T.SuggestedTrack := FileTrack;
    T.Origins[3] := 'Nome do arquivo — conferir';
    Inferred := True;
  end;
  if (T.SuggestedTitle = '') or IsPlaceholderTitle(T.SuggestedTitle) then
  begin
    if FileTitle <> '' then
    begin
      T.SuggestedTitle := FileTitle;
      T.Origins[0] := 'Nome do arquivo — conferir';
      Inferred := True;
    end;
  end;

  if Inferred then
    T.Evidence := 'Inferido do arquivo (' + T.PatternLabel + '); revisar';

  if T.SuggestedArtist <> '' then
    Base := T.SuggestedArtist + ' - ' + T.SuggestedTitle
  else
    Base := T.SuggestedTitle;

  if SameText(ExtractFileExt(T.Path), '.flac') then
    T.SuggestedName := SafeName(Base) + '.flac'
  else
    T.SuggestedName := SafeName(Base) + '.mp3';
  if T.Path <> '' then
    T.SuggestedTargetPath := ExtractFilePath(T.Path) + T.SuggestedName
  else
    T.SuggestedTargetPath := '';
end;

function ReadSynchOrBigEndian(const S: RawByteString; P, Count: Integer; SynchSafe: Boolean): LongWord;
var
  I: Integer;
begin
  Result := 0;
  for I := P to P + Count - 1 do
  begin
    if SynchSafe then
    begin
      if Ord(S[I]) > 127 then
        raise Exception.Create('Tamanho ID3 inválido');
      Result := (Result shl 7) or Ord(S[I]);
    end
    else
      Result := (Result shl 8) or Ord(S[I]);
  end;
end;

function DecodeTextFrame(const S: RawByteString): string;
var
  I, Enc, Start: Integer;
  W: UnicodeString;
  V: Word;
  LittleEndian: Boolean;
begin
  Result := '';
  if S = '' then
    Exit;

  Enc := Ord(S[1]);
  if Enc = 3 then
    Result := Copy(S, 2, MaxInt)
  else if Enc = 0 then
  begin
    W := '';
    for I := 2 to Length(S) do
      W := W + WideChar(Ord(S[I]));
    Result := UTF8Encode(W);
  end
  else if Enc in [1, 2] then
  begin
    Start := 2;
    LittleEndian := False;
    if (Length(S) >= 3) and (Copy(S, 2, 2) = #$FF#$FE) then
    begin
      LittleEndian := True;
      Start := 4;
    end
    else if (Length(S) >= 3) and (Copy(S, 2, 2) = #$FE#$FF) then
      Start := 4;

    W := '';
    I := Start;
    while I < Length(S) do
    begin
      if LittleEndian then
        V := Ord(S[I]) or (Ord(S[I + 1]) shl 8)
      else
        V := (Ord(S[I]) shl 8) or Ord(S[I + 1]);
      W := W + WideChar(V);
      Inc(I, 2);
    end;
    Result := UTF8Encode(W);
  end;

  I := Pos(#0, Result);
  if I > 0 then
    SetLength(Result, I - 1);
  Result := Trim(Result);
end;

function DeUnsyncID3(const S: RawByteString): RawByteString;
var
  I, N: Integer;
begin
  Result := '';
  N := Length(S);
  if N = 0 then
    Exit;
  SetLength(Result, N);
  I := 1;
  N := 0;
  while I <= Length(S) do
  begin
    Inc(N);
    Result[N] := S[I];
    if (S[I] = #$FF) and (I < Length(S)) and (S[I + 1] = #0) then
      Inc(I, 2)
    else
      Inc(I);
  end;
  SetLength(Result, N);
end;

procedure ReadTags(var T: TTrack);
var
  Stream: TFileStream;
  Header, Data, FrameID, Value, V1, FrameBody: RawByteString;
  Size, FrameSize: LongWord;
  P, Version: Integer;
  TagUnsync, FrameUnsync, FrameHasDLI: Boolean;
  BodyOff: Integer;
begin
  if IsFlacPathOrContent(T.Path) then
  begin
    ReadFlacTags(T);
    Exit;
  end;
  Header := '';
  Data := '';
  V1 := '';
  Stream := TFileStream.Create(T.Path, fmOpenRead or fmShareDenyNone);
  try
    { ID3v1 tail tags }
    if Stream.Size >= 128 then
    begin
      Stream.Position := Stream.Size - 128;
      SetLength(V1, 128);
      Stream.ReadBuffer(V1[1], 128);
      if Copy(V1, 1, 3) = 'TAG' then
      begin
        T.Title := DecodeTextFrame(#0 + Copy(V1, 4, 30));
        T.Artist := DecodeTextFrame(#0 + Copy(V1, 34, 30));
        T.Album := DecodeTextFrame(#0 + Copy(V1, 64, 30));
        T.Year := DecodeTextFrame(#0 + Copy(V1, 94, 4));
        if (V1[126] = #0) and (V1[127] <> #0) then
          T.TrackNumber := IntToStr(Ord(V1[127]));
      end;
    end;

    { ID3v2 header }
    Stream.Position := 0;
    if Stream.Size < 10 then
      Exit;

    SetLength(Header, 10);
    Stream.ReadBuffer(Header[1], 10);
    if Copy(Header, 1, 3) <> 'ID3' then
      Exit;

    Version := Ord(Header[4]);
    if not (Version in [2, 3, 4]) then
    begin
      T.Note := 'ID3v2 não suportado nesta versão';
      Exit;
    end;

    TagUnsync := (Version = 4) and ((Ord(Header[6]) and $80) <> 0);
    if (Version = 4) then
    begin
      if (Ord(Header[6]) and $40) <> 0 then
      begin
        T.Note := 'ID3 com extensão: leitura parcial';
        Exit;
      end;
    end
    else if (Ord(Header[6]) and $C0) <> 0 then
    begin
      T.Note := 'ID3 com extensão ou dessincronização: leitura parcial';
      Exit;
    end;

    Size := ReadSynchOrBigEndian(Header, 7, 4, True);
    if (Size > 32 * 1024 * 1024) or (Size > Stream.Size - 10) then
      raise Exception.Create('Tamanho ID3 fora do limite');

    SetLength(Data, Size);
    if Size > 0 then
      Stream.ReadBuffer(Data[1], Size);

    if Version = 2 then
    begin
      P := 1;
      while P + 5 <= Length(Data) do
      begin
        FrameID := Copy(Data, P, 3);
        if FrameID[1] = #0 then
          Break;
        FrameSize := (LongWord(Ord(Data[P + 3])) shl 16) or
                     (LongWord(Ord(Data[P + 4])) shl 8) or
                     LongWord(Ord(Data[P + 5]));
        if FrameSize > LongWord(Length(Data) - P - 5) then
          raise Exception.Create('Quadro ID3v2.2 truncado');
        if FrameSize > 0 then
        begin
          if FrameID = 'PIC' then
            T.HasCover := True
          else
          begin
            Value := DecodeTextFrame(Copy(Data, P + 6, FrameSize));
            if Value <> '' then
            begin
              if FrameID = 'TT2' then
                T.Title := Value
              else if FrameID = 'TP1' then
                T.Artist := Value
              else if FrameID = 'TAL' then
                T.Album := Value
              else if FrameID = 'TRK' then
                T.TrackNumber := Value
              else if FrameID = 'TPA' then
                T.DiscNumber := Value
              else if FrameID = 'TYE' then
                T.Year := Value;
            end;
          end;
        end;
        Inc(P, 6 + FrameSize);
      end;
      Exit;
    end;

    P := 1;
    while P + 9 <= Length(Data) do
    begin
      FrameID := Copy(Data, P, 4);
      if FrameID[1] = #0 then
        Break;

      FrameSize := ReadSynchOrBigEndian(Data, P + 4, 4, Version = 4);
      if FrameSize > LongWord(Length(Data) - P - 9) then
        raise Exception.Create('Quadro ID3 truncado');

      FrameUnsync := (Version = 4) and ((Ord(Data[P + 9]) and $02) <> 0);
      FrameHasDLI := (Version = 4) and ((Ord(Data[P + 9]) and $01) <> 0);
      if (((Version = 4) and ((Ord(Data[P + 9]) and not $03) = 0)) or
          ((Version = 3) and (Data[P + 9] = #0))) and (FrameSize > 0) then
      begin
        if FrameID = 'APIC' then
          T.HasCover := True
        else
        begin
          BodyOff := 10;
          if FrameHasDLI then
          begin
            if FrameSize < 4 then
              raise Exception.Create('Quadro ID3v2.4 com DLI truncado');
            BodyOff := 14;
            Dec(FrameSize, 4);
          end;
          FrameBody := Copy(Data, P + BodyOff, FrameSize);
          if TagUnsync or FrameUnsync then
            FrameBody := DeUnsyncID3(FrameBody);
          Value := DecodeTextFrame(FrameBody);
          if Value <> '' then
          begin
            if FrameID = 'TIT2' then
              T.Title := Value
            else if FrameID = 'TPE1' then
              T.Artist := Value
            else if FrameID = 'TALB' then
              T.Album := Value
            else if FrameID = 'TRCK' then
              T.TrackNumber := Value
            else if FrameID = 'TPOS' then
              T.DiscNumber := Value
            else if (FrameID = 'TYER') or (FrameID = 'TDRC') then
              T.Year := Value;
          end;
          if FrameHasDLI then
            Inc(FrameSize, 4);
        end;
      end
      else if FrameSize > 0 then
        T.Note := 'Alguns quadros especiais não foram lidos';

      Inc(P, 10 + FrameSize);
    end;
  finally
    Stream.Free;
  end;
end;

end.
