unit LibraryCore;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils;
type
  TTrack = record
    Path, Title, Artist, Album, TrackNumber, DiscNumber, Year, Note: string;
    SourceHash, CoverSource, CoverDescription: string;
    ProposedCoverData: RawByteString;
    SuggestedTitle, SuggestedArtist, SuggestedName, Evidence: string;
    SuggestedAlbum, SuggestedTrack, PatternLabel, Conflict: string;
    SuggestedYear, SuggestedDisc, RecordingID, ReleaseID, SuggestedCoverURL: string;
    HasCover, Selected, ManuallyEdited: Boolean;
    Origins: array[0..6] of string; { título, artista, álbum, faixa, ano, disco, capa }
  end;
  TTracks = array of TTrack;
function NormalizeText(const S: string): string;
function SafeName(S: string): string;
procedure Suggest(var T: TTrack);
procedure ReadTags(var T: TTrack);
implementation
function NormalizeText(const S: string): string;
var I: Integer; Space: Boolean; C: Char;
begin
  Result := ''; Space := True;
  for I := 1 to Length(S) do begin
    C := S[I];
    if C in ['_', #9, #10, #13, ' '] then begin
      if not Space then Result := Result + ' ';
      Space := True;
    end else begin Result := Result + C; Space := False; end;
  end;
  Result := Trim(Result);
end;
function SafeName(S: string): string;
var I: Integer; Stem: string;
begin
  for I := 1 to Length(S) do
    if (Ord(S[I]) < 32) or (S[I] in ['<','>',':','"','/','\','|','?','*']) then S[I] := '-';
  S := Trim(S);
  while (Length(S)>0) and (S[Length(S)] in ['.', ' ']) do Delete(S, Length(S), 1);
  if S = '' then S := 'sem titulo';
  Stem := UpperCase(S);
  I := Pos('.', Stem); if I > 0 then Stem := Copy(Stem, 1, I-1);
  Stem := Trim(Stem);
  if (Stem='CON') or (Stem='PRN') or (Stem='AUX') or (Stem='NUL') or
    (Stem='CONIN$') or (Stem='CONOUT$') or
    ((Length(Stem)=4) and ((Copy(Stem,1,3)='COM') or (Copy(Stem,1,3)='LPT')) and (Stem[4] in ['1'..'9'])) then S := '_'+S;
  Result := S;
end;
procedure Suggest(var T: TTrack);
var Base, First, Second, Rest, FileArtist, FileTrack, FileTitle: string;
    P, N, O: Integer; Inferred: Boolean;
  function IsTrack(const Value: string): Boolean;
  begin Result := (Length(Value)<=3) and TryStrToInt(Value,N) and (N>0); end;
begin
  for O := 0 to 6 do T.Origins[O] := 'Tag existente';
  T.SuggestedTitle := NormalizeText(T.Title);
  T.SuggestedArtist := NormalizeText(T.Artist);
  T.SuggestedAlbum := NormalizeText(T.Album);
  T.SuggestedTrack := Trim(T.TrackNumber);
  T.SuggestedYear := Trim(T.Year);
  T.SuggestedDisc := Trim(T.DiscNumber);
  T.ManuallyEdited := False;
  T.Evidence := 'Normalização das tags existentes';
  Base := NormalizeText(ChangeFileExt(ExtractFileName(T.Path), ''));
  FileArtist := ''; FileTrack := ''; FileTitle := Base;
  T.PatternLabel := 'Nome simples';
  P := Pos(' - ', Base);
  if P>1 then begin
    First := Copy(Base,1,P-1); Rest := Copy(Base,P+3,MaxInt);
    P := Pos(' - ',Rest); Second := ''; if P>0 then Second := Copy(Rest,1,P-1);
    if IsTrack(First) then begin
      FileTrack := First; FileTitle := Rest; T.PatternLabel := 'Faixa - Título';
    end else begin
      FileArtist := First; FileTitle := Rest; T.PatternLabel := 'Artista - Título';
      if (P>0) and IsTrack(Second) then begin
        FileTrack := Second; FileTitle := Copy(Rest,P+3,MaxInt);
        T.PatternLabel := 'Artista - Faixa - Título';
      end;
    end;
  end;
  Inferred := False;
  if (T.SuggestedArtist='') and (FileArtist<>'') then begin T.SuggestedArtist := FileArtist; T.Origins[1] := 'Nome do arquivo — conferir'; Inferred := True; end;
  if (T.SuggestedTrack='') and (FileTrack<>'') then begin T.SuggestedTrack := FileTrack; T.Origins[3] := 'Nome do arquivo — conferir'; Inferred := True; end;
  if T.SuggestedTitle='' then begin T.SuggestedTitle := FileTitle; T.Origins[0] := 'Nome do arquivo — conferir'; Inferred := True; end;
  if Inferred then T.Evidence := 'Inferido do arquivo ('+T.PatternLabel+'); revisar';
  if T.SuggestedArtist<>'' then Base := T.SuggestedArtist+' - '+T.SuggestedTitle
  else Base := T.SuggestedTitle;
  T.SuggestedName := SafeName(Base)+'.mp3';
end;
function Number(const S: RawByteString; P, Count: Integer; Sync: Boolean): LongWord;
var I: Integer;
begin
  Result := 0;
  for I := P to P+Count-1 do
    if Sync then begin
      if Ord(S[I]) > 127 then raise Exception.Create('Tamanho ID3 inválido');
      Result := (Result shl 7) or Ord(S[I]);
    end else Result := (Result shl 8) or Ord(S[I]);
end;
function TextValue(const S: RawByteString): string;
var I, Enc, Start: Integer; W: UnicodeString; V: Word; LE: Boolean;
begin
  Result := ''; if S = '' then Exit;
  Enc := Ord(S[1]);
  if Enc = 3 then Result := Copy(S, 2, MaxInt)
  else if Enc = 0 then begin
    W := ''; for I := 2 to Length(S) do W := W + WideChar(Ord(S[I]));
    Result := UTF8Encode(W);
  end else if Enc in [1,2] then begin
    Start := 2; LE := False;
    if (Length(S)>=3) and (Copy(S,2,2)=#$FF#$FE) then begin LE := True; Start := 4; end
    else if (Length(S)>=3) and (Copy(S,2,2)=#$FE#$FF) then Start := 4;
    W := ''; I := Start;
    while I < Length(S) do begin
      if LE then V := Ord(S[I]) or (Ord(S[I+1]) shl 8)
      else V := (Ord(S[I]) shl 8) or Ord(S[I+1]);
      W := W + WideChar(V); Inc(I,2);
    end;
    Result := UTF8Encode(W);
  end;
  I := Pos(#0,Result); if I > 0 then SetLength(Result,I-1);
  Result := Trim(Result);
end;
procedure ReadTags(var T: TTrack);
var F: TFileStream; H, Data, ID, Value, V1: RawByteString;
    Size, FrameSize: LongWord; P, Version: Integer;
begin
  F := TFileStream.Create(T.Path, fmOpenRead or fmShareDenyNone);
  try
    if F.Size >= 128 then begin
      F.Position := F.Size-128; SetLength(V1,128); F.ReadBuffer(V1[1],128);
      if Copy(V1,1,3)='TAG' then begin
        T.Title := TextValue(#0+Copy(V1,4,30)); T.Artist := TextValue(#0+Copy(V1,34,30));
        T.Album := TextValue(#0+Copy(V1,64,30)); T.Year := TextValue(#0+Copy(V1,94,4));
        if (V1[126]=#0) and (V1[127]<>#0) then T.TrackNumber := IntToStr(Ord(V1[127]));
      end;
    end;
    F.Position := 0; if F.Size < 10 then Exit;
    SetLength(H,10); F.ReadBuffer(H[1],10); if Copy(H,1,3)<>'ID3' then Exit;
    Version := Ord(H[4]);
    if not (Version in [3,4]) then begin T.Note := 'ID3v2 não suportado nesta versão'; Exit; end;
    if (Ord(H[6]) and $C0)<>0 then begin T.Note := 'ID3 com extensão ou dessincronização: leitura parcial'; Exit; end;
    Size := Number(H,7,4,True);
    if (Size > 32*1024*1024) or (Size > F.Size-10) then raise Exception.Create('Tamanho ID3 fora do limite');
    SetLength(Data,Size); if Size>0 then F.ReadBuffer(Data[1],Size);
    P := 1;
    while P+9 <= Length(Data) do begin
      ID := Copy(Data,P,4); if ID[1]=#0 then Break;
      FrameSize := Number(Data,P+4,4,Version=4);
      if FrameSize > LongWord(Length(Data)-P-9) then raise Exception.Create('Quadro ID3 truncado');
      if (Data[P+9]=#0) and (FrameSize>0) then begin
        if ID='APIC' then T.HasCover := True
        else begin
          Value := TextValue(Copy(Data,P+10,FrameSize));
          if Value<>'' then begin
            if ID='TIT2' then T.Title := Value else if ID='TPE1' then T.Artist := Value
            else if ID='TALB' then T.Album := Value else if ID='TRCK' then T.TrackNumber := Value
            else if ID='TPOS' then T.DiscNumber := Value
            else if (ID='TYER') or (ID='TDRC') then T.Year := Value;
          end;
        end;
      end else T.Note := 'Alguns quadros especiais não foram lidos';
      Inc(P,10+FrameSize);
    end;
  finally F.Free; end;
end;
end.
