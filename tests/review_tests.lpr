program review_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, LibraryCore, LibraryScanner, LibraryReview;
var Tracks: TTracks; T: TTrack; Checks, I: Integer; Root, Problem, S: string;
    F: TFileStream; Lines: TStringList; Worker: TLibraryScanner;
procedure Check(OK: Boolean; const Msg: string);
begin Inc(Checks); if not OK then raise Exception.Create(Msg); end;
procedure Fixture(const Name: string);
begin F := TFileStream.Create(Root+Name,fmCreate); F.Free; end;
procedure ResetTracks(Count: Integer);
var J: Integer;
begin
  Tracks := nil; SetLength(Tracks,Count);
  for J := 0 to Count-1 do begin
    Tracks[J].Path := Root+'original'+IntToStr(J)+'.mp3';
    Tracks[J].Selected := True;
    Tracks[J].SuggestedTitle := 'Título '+IntToStr(J);
  end;
end;
begin
  Root := GetTempFileName(GetTempDir,'rev'); DeleteFile(Root); CreateDir(Root);
  Root := IncludeTrailingPathDelimiter(Root);
  try
    T := Default(TTrack); T.Path := 'Artista - 03 - Titulo - Live.mp3'; Suggest(T);
    Check(T.SuggestedArtist='Artista','extrair artista');
    Check(T.SuggestedTrack='03','extrair faixa');
    Check(T.SuggestedTitle='Titulo - Live','preservar qualificador');
    T.TrackNumber := '9/12'; T.Title := 'Tag original'; Suggest(T);
    Check(T.SuggestedTrack='9/12','prioridade da tag de faixa');
    Check(T.SuggestedTitle='Tag original','prioridade da tag de título');
    Check(SafeName('CON')='_CON','nome reservado');
    Check(SafeName('com1.demo')='_com1.demo','reservado com extensão');
    Check(SafeName('final.  ')='final','pontos e espaços finais');
    Check(ValidateTemplate('{invalido} - {titulo}')<>'','token desconhecido');
    Check(ValidateTemplate('{titulo')<>'','chaves abertas');
    Check(ValidateTemplate('{titulo}}')<>'','chaves fechadas extras');
    Check(ValidateTemplate('../{titulo}')<>'','proibir pastas');
    Check(ValidateTemplate('{titulo}.mp3')<>'','evitar extensão dupla');
    Check(ValidateTemplate('{faixa:02} - {titulo}')='','modelo aceito');
    T := Default(TTrack); T.SuggestedTitle := 'Canção'; T.SuggestedTrack := '3/10';
    Check(ProposedName(T,DefaultTemplate,Problem)='Canção.mp3','fallback sem artista');
    Check(ProposedName(T,'{faixa} - {faixa:02} - {titulo}',Problem)='3 - 03 - Canção.mp3','formatos independentes');
    S := ProposedName(T,'{album} - {titulo}',Problem); Check((S='') and (Problem<>''),'álbum ausente bloqueado');
    T.SuggestedTrack := 'Inválida'; S := ProposedName(T,'{faixa:02} - {titulo}',Problem);
    Check((S='') and (Problem<>''),'faixa inválida bloqueada');
    T.SuggestedTitle := '{artista}'; T.SuggestedArtist := 'Não substituir';
    Check(ProposedName(T,'{titulo}',Problem)='{artista}.mp3','tokens em dados não são modelo');
    T.SuggestedTitle := StringOfChar('a',241); S := ProposedName(T,'{titulo}',Problem);
    Check((S='') and (Problem<>''),'nome longo bloqueado');
    ResetTracks(2); Tracks[0].SuggestedTitle := 'igual'; Tracks[1].SuggestedTitle := 'IGUAL';
    ValidatePlan(Tracks,'{titulo}');
    Check((Tracks[0].Conflict<>'') and (Tracks[1].Conflict<>''),'colisão entre propostas sem diferenciar caixa');
    Tracks[1].Selected := False; ValidatePlan(Tracks,'{titulo}');
    Check(Tracks[0].Conflict='','proposta desmarcada não colide');
    Tracks[1].Path := Root+'igual.mp3'; ValidatePlan(Tracks,'{titulo}');
    Check(Tracks[0].Conflict<>'','origem desmarcada continua ocupando destino');
    ResetTracks(2); Tracks[0].SuggestedTitle := 'Canção'; Tracks[1].SuggestedTitle := 'CANÇÃO';
    ValidatePlan(Tracks,'{titulo}'); Check(Tracks[0].Conflict<>'','colisão Unicode');
    Tracks[1].Path := Root+'outra/'+ExtractFileName(Tracks[1].Path);
    ValidatePlan(Tracks,'{titulo}'); Check(Tracks[0].Conflict='','mesmo nome em pastas distintas');
    ResetTracks(1); Fixture('ocupado.mp3'); Tracks[0].SuggestedTitle := 'ocupado';
    ValidatePlan(Tracks,'{titulo}'); Check(Tracks[0].Conflict<>'','arquivo preexistente');
    Tracks[0].Path := Root+'ocupado.mp3'; ValidatePlan(Tracks,'{titulo}');
    Check(Tracks[0].Conflict='','manter o próprio nome');
    ResetTracks(5); for I := 0 to 2 do Tracks[I].Artist := 'Artista';
    Tracks[4].ManuallyEdited := True;
    Check(SuggestFolderArtist(Tracks,Root)=4,'consenso aplica somente a propostas não editadas');
    Check(Tracks[4].SuggestedArtist='','respeitar edição manual');
    Tracks[3].SuggestedArtist := ''; Tracks[1].Artist := 'Outro';
    Check(SuggestFolderArtist(Tracks,Root)=0,'não inferir em coletânea');
    Tracks[1].Artist := ''; Tracks[2].Artist := '';
    Check(SuggestFolderArtist(Tracks,Root)=0,'não inferir com evidência insuficiente');
    ResetTracks(1); Tracks[0].SuggestedTitle := '=SUM(1;2)';
    ExportReview(Tracks,Root+'review.csv');
    Lines := TStringList.Create;
    try
      Lines.LoadFromFile(Root+'review.csv');
      Check(Pos('''=SUM',Lines.Text)>0,'neutralizar fórmula de planilha');
      Check(Pos('Selecionado;Arquivo',Lines.Text)>0,'cabeçalho da revisão');
    finally Lines.Free; end;
    try ExportReview(Tracks,Root+'ocupado.mp3'); Check(False,'exportar sobre MP3');
    except on E: Exception do Check(Pos('.csv',E.Message)>0,'proteger MP3 ao exportar'); end;
    Fixture('Artista - 01 - Musica.mp3'); Fixture('ignorar.txt');
    CreateDir(Root+'sub'); Fixture('sub/faixa.MP3');
    Worker := TLibraryScanner.Create(Root);
    try
      Worker.Start; Worker.WaitFor;
      Check(Worker.Done,'scanner finaliza');
      Check(Length(Worker.Tracks)=3,'scanner recursivo e extensão sem diferenciar caixa');
      Check(Worker.Found=3,'progresso corresponde aos resultados');
      Check(Worker.Tracks[0].Selected,'seleção inicial');
    finally Worker.Free; end;
    Worker := TLibraryScanner.Create(Root+'ausente');
    try Worker.Start; Worker.WaitFor; Check(Worker.ScanError<>'','pasta ausente sinalizada'); finally Worker.Free; end;
    Worker := TLibraryScanner.Create(Root);
    try
      Worker.Terminate; Worker.Start; Worker.WaitFor;
      Check(Worker.Done and (Length(Worker.Tracks)=0),'cancelamento antes da varredura');
    finally Worker.Free; end;
    WriteLn(Checks,' verificações de revisão passaram.');
  finally
    DeleteFile(Root+'ocupado.mp3'); DeleteFile(Root+'review.csv');
    DeleteFile(Root+'Artista - 01 - Musica.mp3'); DeleteFile(Root+'ignorar.txt');
    DeleteFile(Root+'sub/faixa.MP3'); RemoveDir(Root+'sub'); RemoveDir(Root);
  end;
end.
