unit LibraryReview;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, LibraryCore;
const DefaultTemplate = '{artista} - {titulo}';
function ValidateTemplate(const Template: string): string;
function ProposedName(const T: TTrack; const Template: string; out Problem: string): string;
procedure ValidatePlan(var Tracks: TTracks; const Template: string);
function FolderSummary(const Tracks: TTracks; const Folder: string): string;
function SuggestFolderArtist(var Tracks: TTracks; const Folder: string): Integer;
procedure ExportReview(const Tracks: TTracks; const FileName: string);
implementation
uses {$IFDEF UNIX}cwstring,{$ENDIF} StrUtils;
function PathKey(const Value: string): string;
begin
  Result := UTF8Encode(UnicodeLowerCase(UTF8Decode(ExpandFileName(Value))));
end;
function ValidateTemplate(const Template: string): string;
var S, Token: string; P, Q, I: Integer;
begin
  Result := ''; S := Trim(Template);
  if S='' then Exit('Informe um modelo de nome.');
  for I := 1 to Length(S) do
    if (Ord(S[I])<32) or (S[I] in ['/','\','<','>','"','|','?','*']) then
      Exit('O modelo deve conter apenas um nome, sem pastas ou caracteres inválidos.');
  if not AnsiContainsStr(S,'{titulo}') then Exit('Inclua {titulo} no modelo.');
  while S<>'' do begin
    P := Pos('{',S); Q := Pos('}',S);
    if (P=0) and (Q=0) then Break;
    if (P=0) or (Q<P) then Exit('Chaves incompletas no modelo.');
    Token := Copy(S,P,Q-P+1);
    if (Token<>'{titulo}') and (Token<>'{artista}') and (Token<>'{album}') and
       (Token<>'{faixa}') and (Token<>'{faixa:02}') then Exit('Campo desconhecido: '+Token);
    Delete(S,P,Q-P+1);
  end;
  if Pos(':',S)>0 then Exit('Dois-pontos só são permitidos em {faixa:02}.');
  if AnsiEndsText('.mp3',Trim(Template)) then Exit('Não inclua .mp3; a extensão é adicionada automaticamente.');
end;
function ProposedName(const T: TTrack; const Template: string; out Problem: string): string;
var S, Track, Value, Token, LabelText: string; N, P, I, J: Integer;
begin
  Result := ''; Problem := ValidateTemplate(Template); if Problem<>'' then Exit;
  S := Trim(Template);
  { The default model falls back to title when artist is missing. }
  if (S=DefaultTemplate) and (Trim(T.SuggestedArtist)='') then S := '{titulo}';
  Track := Trim(T.SuggestedTrack); P := Pos('/',Track);
  if P>0 then Track := Copy(Track,1,P-1);
  I := 1;
  { Parse only the template, never reinterpret token-like text in metadata. }
  while I<=Length(S) do begin
    if S[I]<>'{' then begin Result := Result+S[I]; Inc(I); Continue; end;
    J := I+1; while (J<=Length(S)) and (S[J]<>'}') do Inc(J);
    Token := Copy(S,I,J-I+1); Value := ''; LabelText := '';
    if Token='{titulo}' then begin Value := T.SuggestedTitle; LabelText := 'título'; end
    else if Token='{artista}' then begin Value := T.SuggestedArtist; LabelText := 'artista'; end
    else if Token='{album}' then begin Value := T.SuggestedAlbum; LabelText := 'álbum'; end
    else if Token='{faixa}' then begin Value := Track; LabelText := 'faixa'; end
    else if Token='{faixa:02}' then begin
      LabelText := 'faixa válida';
      if TryStrToInt(Track,N) and (N>0) then Value := Format('%.2d',[N]);
    end;
    if Trim(Value)='' then begin
      if Problem<>'' then Problem := Problem+'; ';
      Problem := Problem+'Falta '+LabelText;
    end;
    Result := Result+Value; I := J+1;
  end;
  if Problem<>'' then begin Result := ''; Exit; end;
  Result := SafeName(Result)+'.mp3';
  if Length(Result)>240 then begin Problem := 'Nome excede 240 bytes; reduza os campos ou o modelo'; Result := ''; end;
end;
procedure AddConflict(var T: TTrack; const Msg: string);
begin
  if T.Conflict<>'' then T.Conflict := T.Conflict+'; ';
  T.Conflict := T.Conflict+Msg;
end;
procedure ValidatePlan(var Tracks: TTracks; const Template: string);
var Sources, Targets: TStringList; I, J, K, Index: Integer; Dest, Key, SourceKey: string;
begin
  Sources := TStringList.Create; Targets := TStringList.Create;
  try
    Sources.CaseSensitive := True; Sources.Sorted := True; Sources.Duplicates := dupAccept;
    Targets.CaseSensitive := True; Targets.Sorted := True; Targets.Duplicates := dupAccept;
    for I := 0 to High(Tracks) do Sources.AddObject(PathKey(Tracks[I].Path),TObject(PtrInt(I)));
    for I := 0 to High(Tracks) do begin
      Tracks[I].Conflict := '';
      Tracks[I].SuggestedName := ProposedName(Tracks[I],Template,Tracks[I].Conflict);
      if not Tracks[I].Selected or (Tracks[I].SuggestedName='') then Continue;
      Dest := ExtractFilePath(Tracks[I].Path)+Tracks[I].SuggestedName;
      Key := PathKey(Dest); SourceKey := PathKey(Tracks[I].Path);
      Targets.AddObject(Key,TObject(PtrInt(I)));
      if Sources.Find(Key,J) then begin
        while (J>0) and (Sources[J-1]=Key) do Dec(J);
        while (J<Sources.Count) and (Sources[J]=Key) do begin
          if PtrInt(Sources.Objects[J])<>I then begin
            AddConflict(Tracks[I],'Destino ocupado por outro arquivo da biblioteca'); Break;
          end;
          Inc(J);
        end;
      end;
      if (Key<>SourceKey) and (FileExists(Dest) or DirectoryExists(Dest)) then
        AddConflict(Tracks[I],'Destino já existe no disco');
      {$IFDEF UNIX}
      if (Key=SourceKey) and (Dest<>Tracks[I].Path) and (FileExists(Dest) or DirectoryExists(Dest)) then
        AddConflict(Tracks[I],'Destino com capitalização diferente já existe');
      {$ENDIF}
    end;
    I := 0;
    while I<Targets.Count do begin
      J := I+1;
      while (J<Targets.Count) and (Targets[J]=Targets[I]) do Inc(J);
      if J-I>1 then for K := I to J-1 do begin
        Index := PtrInt(Targets.Objects[K]); AddConflict(Tracks[Index],'Duas ou mais sugestões usam o mesmo destino');
      end;
      I := J;
    end;
  finally Targets.Free; Sources.Free; end;
end;
function FolderSummary(const Tracks: TTracks; const Folder: string): string;
var Counts: TStringList; I, J, N, Total: Integer; S: string;
begin
  Counts := TStringList.Create; Total := 0;
  try
    for I := 0 to High(Tracks) do if ExtractFilePath(Tracks[I].Path)=Folder then begin
      Inc(Total); S := Tracks[I].PatternLabel;
      J := Counts.IndexOfName(S);
      if J<0 then Counts.Add(S+'=1') else begin
        N := StrToIntDef(Counts.ValueFromIndex[J],0); Counts.ValueFromIndex[J] := IntToStr(N+1);
      end;
    end;
    Result := Format('Padrões nesta pasta (%d arquivos): ',[Total]);
    for I := 0 to Counts.Count-1 do begin
      if I>0 then Result := Result+' | ';
      Result := Result+Counts.Names[I]+' ('+Counts.ValueFromIndex[I]+')';
    end;
  finally Counts.Free; end;
end;
function SuggestFolderArtist(var Tracks: TTracks; const Folder: string): Integer;
var I, Count: Integer; Artist, Candidate: string;
begin
  Result := 0; Count := 0; Artist := '';
  { Evidence comes exclusively from existing tags, not earlier guesses. }
  for I := 0 to High(Tracks) do if ExtractFilePath(Tracks[I].Path)=Folder then begin
    Candidate := NormalizeText(Tracks[I].Artist);
    if Candidate='' then Continue;
    if Count=0 then Artist := Candidate else if Candidate<>Artist then Exit;
    Inc(Count);
  end;
  if Count<3 then Exit;
  for I := 0 to High(Tracks) do
    if (ExtractFilePath(Tracks[I].Path)=Folder) and Tracks[I].Selected and
      not Tracks[I].ManuallyEdited and (Tracks[I].SuggestedArtist='') then begin
      Tracks[I].SuggestedArtist := Artist; Tracks[I].Origins[1] := 'Padrão da pasta — conferir';
      Tracks[I].Evidence := Format('Artista inferido de %d tags concordantes da mesma pasta; revisar',[Count]);
      Inc(Result);
    end;
end;
function CSV(const S: string): string;
begin
  Result := S;
  { Prevent formula evaluation when the review is opened in a spreadsheet. }
  if (TrimLeft(Result)<>'') and (TrimLeft(Result)[1] in ['=','+','-','@',#9,#13,#10]) then Result := ''''+Result;
  Result := '"'+StringReplace(Result,'"','""',[rfReplaceAll])+'"';
end;
procedure ExportReview(const Tracks: TTracks; const FileName: string);
var Lines: TStringList; I: Integer; T: TTrack;
begin
  if not SameText(ExtractFileExt(FileName),'.csv') then
    raise Exception.Create('A revisão deve ser salva com extensão .csv.');
  Lines := TStringList.Create;
  try
    Lines.Add('Selecionado;Arquivo;Artista atual;Título atual;Álbum atual;Faixa atual;Artista proposto;Título proposto;Álbum proposto;Faixa proposta;Nome proposto;Origem;Conflitos;Leitura;Ano proposto;Disco proposto;Gravação MusicBrainz;Edição MusicBrainz;Capa proposta;Origem da capa;Formato da capa');
    for I := 0 to High(Tracks) do begin
      T := Tracks[I];
      Lines.Add(CSV(BoolToStr(T.Selected,True))+';'+CSV(T.Path)+';'+CSV(T.Artist)+';'+CSV(T.Title)+';'+CSV(T.Album)+';'+CSV(T.TrackNumber)+';'+
        CSV(T.SuggestedArtist)+';'+CSV(T.SuggestedTitle)+';'+CSV(T.SuggestedAlbum)+';'+CSV(T.SuggestedTrack)+';'+
        CSV(T.SuggestedName)+';'+CSV(T.Evidence)+';'+CSV(T.Conflict)+';'+CSV(T.Note)+';'+CSV(T.SuggestedYear)+';'+CSV(T.SuggestedDisc)+';'+CSV(T.RecordingID)+';'+CSV(T.ReleaseID)+';'+CSV(T.SuggestedCoverURL)+';'+CSV(T.CoverSource)+';'+CSV(T.CoverDescription));
    end;
    Lines.Text := #$EF#$BB#$BF+Lines.Text;
    Lines.SaveToFile(FileName);
  finally Lines.Free; end;
end;
end.
