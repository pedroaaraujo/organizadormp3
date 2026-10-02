program workflow_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, DateUtils, LibraryCore, LibraryReview,
  ReviewSession, ReviewWorkflow, AudioIdentity, CatalogClient, MusicCatalog;
type
  TFake = class(TCatalogTransport)
    Calls: Integer;
    function Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; override;
  end;
var Count,I: Integer; Tracks,Restored: TTracks; P,Q: TPreferences; Path: string;
    A,B: TTrack; F: TFingerprint; R: TRecordings; Fake: TFake; Client: TCatalogClient;
    Stream: TStringStream; Failed: Boolean; Started: QWord; Problem: string;
procedure Check(OK: Boolean; const Msg: string);
begin Inc(Count); if not OK then raise Exception.Create(Msg); end;
function TFake.Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
begin
  Inc(Calls); Result := Default(TCatalogResponse); Result.Status := 503; Result.RetryAfter := '0';
  if Calls=2 then begin Result.Status := 200; Result.Body := '{}'; end;
end;
begin
  Path := GetTempFileName(GetTempDir,'sess'); DeleteFile(Path);
  try
    SetLength(Tracks,2); Tracks[0].Path := '/music/Álbum/a.mp3'; Tracks[0].Title := 'Canção'; Tracks[0].Artist := 'Artista';
    Suggest(Tracks[0]); Tracks[0].Selected := True; Tracks[0].ProposedCoverData := 'abc'+#0+'def'; Tracks[0].SourceHash := 'original';
    Tracks[0].Origins[0] := 'Editado por você'; Tracks[1] := Tracks[0]; Tracks[1].Path := '/music/Álbum/b.mp3'; Tracks[1].Selected := False;
    P := Default(TPreferences); P.Contact := 'test@example.org'; P.NameTemplate := DefaultTemplate; P.RetryCount := 2; P.ProxyPort := 8080; P.AcoustIDKey := 'test-only';
    SaveSession(Path,Tracks,P); LoadSession(Path,Restored,Q);
    Check(Length(Restored)=2,'quantidade da sessão'); Check(Restored[0].Title='Canção','Unicode');
    Check(Restored[0].ProposedCoverData='abc'+#0+'def','capa binária'); Check(Restored[1].ProposedCoverData=Restored[0].ProposedCoverData,'capa compartilhada');
    Check(Restored[0].Selected and not Restored[1].Selected,'seleções'); Check(Restored[0].SourceHash='original','hash anterior preservado');
    Check(Restored[0].Origins[0]='Editado por você','origem por campo'); Check(Q.AcoustIDKey=P.AcoustIDKey,'preferências');
    Tracks[0].SuggestedTitle := 'Revisada'; SaveSession(Path,Tracks,P); LoadSession(Path,Restored,Q); Check(Restored[0].SuggestedTitle='Revisada','substituição atômica');
    Stream := TStringStream.Create('{"version":999}'); try Stream.SaveToFile(Path); finally Stream.Free; end;
    Failed := False; try LoadSession(Path,Restored,Q); except on E: Exception do Failed := True; end;
    Check(Failed and (Length(Restored)=0),'sessão inválida não carrega parcialmente');
    A := Tracks[0]; A.SuggestedAlbum := 'Álbum'; A.SuggestedYear := '2020'; A.ProposedCoverData := 'capa';
    B := Default(TTrack); B.Path := '/music/Álbum/b.mp3'; B.SuggestedTitle := 'Outra'; B.SuggestedTrack := '2';
    Check(CopyAlbumFields(A,B,[bfArtist,bfAlbum,bfYear,bfCover],True),'preenchimento em lote');
    Check((B.SuggestedTitle='Outra') and (B.SuggestedTrack='2'),'título e faixa preservados');
    Check((B.SuggestedArtist=A.SuggestedArtist) and (B.ProposedCoverData='capa'),'dados comuns e capa');
    Check(not CopyAlbumFields(A,B,[bfArtist,bfAlbum,bfYear,bfCover],True),'nenhuma mudança repetida');
    B.SuggestedArtist := 'Outro'; Check(not CopyAlbumFields(A,B,[bfArtist],True),'não substitui preenchidos');
    Check(CopyAlbumFields(A,B,[bfArtist],False),'substituição explícita');
    B.HasCover := True; B.ProposedCoverData := ''; Check(not CopyAlbumFields(A,B,[bfCover],True),'preserva capa incorporada');
    Check(AlbumKey(A)=AlbumKey(B),'agrupamento mesma pasta e álbum'); B.Path := '/outra/b.mp3'; Check(AlbumKey(A)<>AlbumKey(B),'pastas distintas');
    Check(MatchesFilter(A,'Canção','',0),'busca'); Check(not MatchesFilter(A,'inexistente','',0),'busca sem resultado');
    A.Conflict := 'colisão'; Check(MatchesFilter(A,'','',3),'filtro de conflito');
    A.Selected := False; Check(not MatchesFilter(A,'','',2),'filtro selecionados');
    Check(FieldOrigin(A,0,'')='Sem informação','campo ausente');
    F := ParseFingerprint('{"duration":120.5,"fingerprint":"ABCDEFG_h-12"}');
    Check((F.Duration>=120) and (F.Value='ABCDEFG_h-12'),'fpcalc JSON');
    Check(Pos('client=a%26b',AudioLookupBody(F,'a&b'))>0,'chave codificada');
    Failed := False; try ParseFingerprint('{"duration":0,"fingerprint":"abc"}'); except on E: Exception do Failed := True; end; Check(Failed,'fingerprint inválido');
    R := ParseAudioMatches('{"status":"ok","results":[{"score":0.9,"recordings":[{"id":"11111111-1111-4111-8111-111111111111","title":"Song","artists":[{"name":"Artist"}]}]}]}');
    Check((Length(R)=1) and (R[0].Score=90) and (R[0].Artist='Artist'),'candidato AcoustID');
    R := ParseAudioMatches('{"status":"ok","results":[]}'); Check(Length(R)=0,'áudio sem correspondência');
    Failed := False; try ParseAudioMatches('{"status":"error"}'); except on E: Exception do Failed := True; end; Check(Failed,'erro AcoustID');
    Check(RetryDelay('3',0,Now)=3,'Retry-After segundos'); Check(RetryDelay('120',0,Now)=-1,'não antecipa espera longa');
    Check(RetryDelay('invalid',0,Now)=-1,'não ignora cabeçalho inválido');
    Check(RetryDelay('',1,Now)=2,'backoff limitado');
    Check(RetryDelay('Thu, 01 Oct 2026 12:00:10 GMT',0,EncodeDateTime(2026,10,1,12,0,0,0))=10,'Retry-After data UTC');
    Fake := TFake.Create; Client := TCatalogClient.Create(Fake);
    try Client.RetryCount := 1; Client.Get('https://musicbrainz.org/ws/2/recording/','test@example.org',nil);
      Check(Fake.Calls=2,'serviço ocupado repetido'); Client.Get('https://musicbrainz.org/ws/2/recording/','test@example.org',nil); Check(Fake.Calls=2,'sucesso após repetição armazenado em cache');
    finally Client.Free; end;
    SetLength(Tracks,10000); Started := GetTickCount64;
    for I := 0 to High(Tracks) do begin Tracks[I] := Default(TTrack); Tracks[I].Path := '/nonexistent/album/'+IntToStr(I)+'.mp3'; Tracks[I].Title := 'Music '+IntToStr(I); Tracks[I].Artist := 'Artist'; Suggest(Tracks[I]); Tracks[I].Selected := True; end;
    ValidatePlan(Tracks,DefaultTemplate); Check(Tracks[9999].Conflict='','10 mil propostas sem colisão');
    Problem := Tracks[9999].SuggestedName; Check(Problem<>'','nome da última proposta');
    WriteLn('10 mil propostas: ',GetTickCount64-Started,' ms (dados sintéticos).');
    if ParamCount=2 then begin F := CalculateFingerprint(ParamStr(1),ParamStr(2),nil); Check((F.Duration>=14) and (Length(F.Value)>8),'fpcalc real em áudio sintético'); end;
    WriteLn(Count,' verificações de fluxo passaram.');
  finally DeleteFile(Path); end;
end.
