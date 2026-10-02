program core_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, LibraryCore, LibraryScanner;
var T: TTrack; F: TFileStream; Data, Frame, P: RawByteString; Checks: Integer; Worker: TLibraryScanner;
procedure Check(OK: Boolean; const Msg: string);
begin Inc(Checks); if not OK then raise Exception.Create(Msg); end;
procedure WriteFixture(const S: RawByteString);
begin
  F := TFileStream.Create(P,fmCreate);
  try if S<>'' then F.WriteBuffer(S[1],Length(S)); finally F.Free; end;
end;
function SyncSize(N: Integer): RawByteString;
begin Result := Chr((N shr 21) and 127)+Chr((N shr 14) and 127)+Chr((N shr 7) and 127)+Chr(N and 127); end;
begin
  P := GetTempFileName(GetTempDir,'mp3');
  try
    Check(NormalizeText('  AC_DC   Live  ')='AC DC Live','normalização');
    T := Default(TTrack); T.Path := 'Artista - Minha_musica (Live).mp3'; Suggest(T);
    Check(T.SuggestedArtist='Artista','artista inferido');
    Check(T.SuggestedTitle='Minha musica (Live)','preservar versão');
    T := Default(TTrack); T.Path := '03 - Minha musica.mp3'; Suggest(T);
    Check(T.SuggestedArtist='','não confundir faixa com artista');
    Check(T.SuggestedTitle='Minha musica','remover prefixo da faixa');
    T.Title := 'Título correto'; T.Artist := 'AC/DC'; Suggest(T);
    Check(T.SuggestedTitle='Título correto','preservar tag');
    Check(Pos('/',T.SuggestedName)=0,'nome portátil');
    WriteFixture('sem tags'); T := Default(TTrack); T.Path := P; ReadTags(T);
    Check(T.Title='','arquivo sem tag');
    Data := 'TAG'+Copy('Titulo'+StringOfChar(#0,30),1,30)+Copy('Artista'+StringOfChar(#0,30),1,30)+StringOfChar(#0,65);
    WriteFixture(Data); T := Default(TTrack); T.Path := P; ReadTags(T);
    Check(T.Title='Titulo','ID3v1 título'); Check(T.Artist='Artista','ID3v1 artista');
    Frame := 'TIT2'+#0#0#0#6+#0#0+#3+'Teste';
    WriteFixture('ID3'+#3#0#0+SyncSize(Length(Frame))+Frame);
    T := Default(TTrack); T.Path := P; ReadTags(T); Check(T.Title='Teste','ID3v2.3 UTF8');
    Frame := 'TIT2'+SyncSize(7)+#0#0+#1+#$FF#$FE+'O'+#0+'i'+#0;
    WriteFixture('ID3'+#4#0#0+SyncSize(Length(Frame))+Frame);
    T := Default(TTrack); T.Path := P; ReadTags(T); Check(T.Title='Oi','ID3v2.4 UTF16');
    WriteFixture('ID3'+#3#0#0+SyncSize(100));
    T := Default(TTrack); T.Path := P;
    try ReadTags(T); Check(False,'aceitou truncamento'); except on E: Exception do Check(Pos('limite',E.Message)>0,'rejeitar truncamento'); end;
    Worker := TLibraryScanner.Create(ExtractFilePath(P)+'pasta-inexistente-mp3-tests');
    try Worker.Start; Worker.WaitFor; Check(Worker.Done,'finalização da thread'); finally Worker.Free; end;
    WriteLn(Checks,' verificações passaram.');
  finally DeleteFile(P); end;
end.
