program service_tests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, FPImage, FPWritePNG,
  LibraryCore, LibraryReview, LibraryOperations, LibraryService,
  FileSafety, TagWriter, ReviewWorkflow, CoverProcessor, CoverValidation;

var
  Root, SessionFile, CoverPath, Audio, OrigHash, ManifestPath, TargetPath, Err: string;
  Service: TLibraryService;
  Warnings: TStringArray;
  Report: TRehearsalReport;
  UndoReport: TUndoRehearsalReport;
  Op: TLibraryOperation;
  Histories: THistoryEntries;
  T: TTrack;
  Checks, Updated, Idx1: Integer;
  Desc: string;
  RawPNG, EchoCover, DirtyFrames, DirtyMP3, OutMP3, V22Frames, TxxxBody, StackedMP3: RawByteString;
  CW, CH: LongWord;
  OutMem: TMemoryStream;
  EchoTrack: TTrack;
  ReadBack: TTrack;

procedure Check(OK: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create('Falha: ' + Msg);
end;

function ReadBytes(const Path: string): RawByteString;
var
  S: TFileStream;
begin
  Result := '';
  S := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, S.Size);
    if S.Size > 0 then
      S.ReadBuffer(Result[1], S.Size);
  finally
    S.Free;
  end;
end;

procedure WriteBytes(const Path: string; const Data: RawByteString);
var
  S: TFileStream;
begin
  S := TFileStream.Create(Path, fmCreate);
  try
    if Data <> '' then
      S.WriteBuffer(Data[1], Length(Data));
  finally
    S.Free;
  end;
end;

function MakeFourSize(N: Integer; Sync: Boolean): RawByteString;
var
  I, Shift: Integer;
begin
  Result := '';
  SetLength(Result, 4);
  if Sync then Shift := 7 else Shift := 8;
  for I := 4 downto 1 do
  begin
    Result[I] := Chr(N and ((1 shl Shift) - 1));
    N := N shr Shift;
  end;
end;

procedure CreateSamplePNG(const Path: string);
var
  Img: TFPMemoryImage;
  Writer: TFPWriterPNG;
  X, Y: Integer;
  C: TFPColor;
begin
  Img := TFPMemoryImage.Create(64, 64);
  Writer := TFPWriterPNG.Create;
  try
    C.Alpha := 65535;
    for Y := 0 to 63 do
      for X := 0 to 63 do
      begin
        C.Red := X * 1000;
        C.Green := Y * 1000;
        C.Blue := 32000;
        Img.Colors[X, Y] := C;
      end;
    Img.SaveToFile(Path, Writer);
  finally
    Writer.Free;
    Img.Free;
  end;
end;

procedure CleanDir(const Folder: string);
var
  R: TSearchRec;
  P: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Folder) + '*', faAnyFile, R) <> 0 then
    Exit;
  try
    repeat
      if (R.Name = '.') or (R.Name = '..') then
        Continue;
      P := IncludeTrailingPathDelimiter(Folder) + R.Name;
      if (R.Attr and faDirectory) <> 0 then
      begin
        CleanDir(P);
        RemoveDir(P);
      end
      else
        DeleteFile(P);
    until FindNext(R) <> 0;
  finally
    FindClose(R);
  end;
end;

begin
  Audio := ReadBytes('tests/fixtures/silence.mp3');
  Root := GetTempFileName(GetTempDir, 'srv');
  DeleteFile(Root);
  CreateDir(Root);
  Root := IncludeTrailingPathDelimiter(Root);
  SessionFile := Root + 'session.json';
  CoverPath := Root + 'capa.png';

  try
    { Folder template validation }
    Check(ValidateFolderTemplate('') = '', 'modelo de pasta vazio permitido');
    Check(ValidateFolderTemplate('{artista}/{album}') = '', 'modelo de pasta artista/album válido');
    Check(ValidateFolderTemplate('{artista}/{ano} - {album}') = '', 'modelo de pasta com ano válido');
    Check(ValidateFolderTemplate('../{artista}') <> '', 'bloqueia path traversal ..');
    Check(ValidateFolderTemplate('/{artista}') <> '', 'bloqueia barra inicial');
    Check(ValidateFolderTemplate('{artista}/') <> '', 'bloqueia barra final');
    Check(ValidateFolderTemplate('{artista}//{album}') <> '', 'bloqueia segmento vazio');
    Check(ValidateFolderTemplate('{invalido}/{album}') <> '', 'bloqueia token desconhecido');
    Check(ValidateFolderTemplate('.organizador-mp3/{album}') <> '', 'bloqueia pasta reservada');

    { Create 3 MP3 files in root }
    WriteBytes(Root + 'BandaX - 01 - Faixa Um.mp3', Audio);
    WriteBytes(Root + 'BandaX - 02 - Faixa Dois.mp3', Audio);
    WriteBytes(Root + 'BandaX - 03 - Faixa Tres.mp3', Audio);
    CreateSamplePNG(CoverPath);
    OrigHash := FileDigest(Root + 'BandaX - 01 - Faixa Um.mp3');

    Service := TLibraryService.Create(SessionFile);
    try
      Service.ScanLibrary(Root, Warnings);
      Check(Length(Service.Tracks) = 3, 'scan detectou 3 faixas');
      Check(FileExists(SessionFile), 'sessão foi salva após scan');

      { Set album & year on track 1, batch propagate to others }
      Idx1 := Service.FindTrackIndex(-1, Root + 'BandaX - 01 - Faixa Um.mp3');
      Check(Idx1 >= 0, 'encontrou Faixa Um');
      Service.UpdateTrackProposal(Idx1,
        False, '', True, 'Banda X', True, 'Primeiro Álbum',
        False, '', True, '1', True, '2024', True, True);
      Service.AttachLocalCover(Idx1, CoverPath, Desc);
      Check(Service.Tracks[Idx1].ProposedCoverData <> '', 'capa local anexada à faixa 1');

      { Batch copy album/year/cover to other tracks in same folder (unify artist) }
      Updated := Service.BatchUpdateAlbum(Idx1, [bfArtist, bfAlbum, bfYear, bfCover], False, True);
      Check(Updated = 2, 'batch atualizou 2 faixas restantes');
      Check(Service.Tracks[0].SuggestedAlbum = 'Primeiro Álbum', 'álbum propagado');
      Check(Service.Tracks[2].ProposedCoverData <> '', 'capa propagada');

      { Configure folder organization }
      Service.ConfigureOrganization('{faixa:02} - {titulo}', '{artista}/{album}', True);
      Check(Service.Preferences.OrganizeFolders, 'organização em pastas habilitada');
      Check(Service.Tracks[Idx1].Conflict = '', 'sem conflito com modelo de pasta');

      TargetPath := Service.Tracks[Idx1].SuggestedTargetPath;
      Check(Pos('Banda X' + PathDelim + 'Primeiro Álbum' + PathDelim + '01 - Faixa Um.mp3', TargetPath) > 0,
        'destino proposto dentro da subpasta esperada: ' + TargetPath);

      { Rehearsal (dry-run) must NOT modify anything on disk }
      Report := Service.RehearseApply(AllTagFields, True, True, True);
      Check(Report.TotalSelected = 3, 'ensaio cobriu 3 faixas');
      Check(Report.ReadyCount = 3, 'ensaio aprovou 3 faixas');
      Check(Report.BlockedCount = 0, 'nenhuma faixa bloqueada');
      Check(Length(Report.DirectoriesToCreate) = 2, 'relata criação de Banda X e Banda X/Primeiro Álbum');
      Check(FileExists(Root + 'BandaX - 01 - Faixa Um.mp3'), 'ensaio não moveu arquivo');
      Check(FileDigest(Root + 'BandaX - 01 - Faixa Um.mp3') = OrigHash, 'ensaio não alterou bytes');
      Check(not DirectoryExists(Root + 'Banda X'), 'ensaio não criou subpastas');
      Check(Length(Report.Items[0].FieldDiffs) >= 4, 'ensaio gerou diffs de campos');
      Check(Report.Items[0].WillUpdateCover, 'ensaio detectou capa nova');
      Check(Report.RehearsalID <> '', 'ensaio gerou ID');

      { Rehearsal detects invalid ID3/audio corruption in memory }
      WriteBytes(Root + 'corrupt.mp3', 'nao eh mp3');
      Service.ScanLibrary(Root, Warnings);
      Service.UpdateTrackProposal(Service.FindTrackIndex(-1, Root + 'corrupt.mp3'),
        False, '', True, 'X', True, 'Y', False, '', False, '', False, '', True, True);
      Report := Service.RehearseApply([tfTitle], True, True, True);
      Check(Report.BlockedCount >= 1, 'ensaio bloqueia MP3 inválido na verificação em memória');

      { Unselect corrupt file and re-setup clean 3 tracks }
      DeleteFile(Root + 'corrupt.mp3');
      Service.ScanLibrary(Root, Warnings);
      Check(Length(Service.Tracks) = 3, 'rescan limpo com 3 faixas');
      Idx1 := Service.FindTrackIndex(-1, Root + 'BandaX - 01 - Faixa Um.mp3');
      Service.UpdateTrackProposal(Idx1,
        False, '', True, 'Banda X', True, 'Primeiro Álbum',
        False, '', True, '1', True, '2024', True, True);
      Service.AttachLocalCover(Idx1, CoverPath, Desc);
      Service.BatchUpdateAlbum(Idx1, [bfArtist, bfAlbum, bfYear, bfCover], False, True);
      Service.ConfigureOrganization('{faixa:02} - {titulo}', '{artista}/{album}', True);

      { Apply external modification to track 0 and verify rehearsal catches it }
      WriteBytes(Root + 'BandaX - 01 - Faixa Um.mp3', Audio + 'mudanca');
      Report := Service.RehearseApply(AllTagFields, True, True, True);
      Check(Report.BlockedCount = 1, 'ensaio detectou arquivo alterado após análise');
      WriteBytes(Root + 'BandaX - 01 - Faixa Um.mp3', Audio);

      { Apply for real into subfolders }
      Op := Service.ApplyChanges(AllTagFields, True, True);
      try
        ManifestPath := Op.Manifest;
        Check(FileExists(ManifestPath), 'manifesto salvo');
        Check(Op.Items[0].State = 'applied', 'faixa 0 aplicada: ' + Op.Summary);
        Check(FileExists(Root + 'Banda X' + PathDelim + 'Primeiro Álbum' + PathDelim + '01 - Faixa Um.mp3'),
          'arquivo movido para subpasta');
        Check(not FileExists(Root + 'BandaX - 01 - Faixa Um.mp3'), 'origem removida');

        T := Default(TTrack);
        T.Path := Root + 'Banda X' + PathDelim + 'Primeiro Álbum' + PathDelim + '01 - Faixa Um.mp3';
        ReadTags(T);
        Check(T.Artist = 'Banda X', 'tag artista gravada');
        Check(T.Album = 'Primeiro Álbum', 'tag álbum gravada');
        Check(T.Year = '2024', 'tag ano gravada');
        Check(T.HasCover, 'capa incorporada');
      finally
        Op.Free;
      end;

      { ListHistories }
      Histories := Service.ListHistories(Root);
      Check(Length(Histories) = 1, 'histórico listado');
      Check(Histories[0].AppliedCount = 3, '3 aplicados no histórico');

      { RehearseUndo (dry-run) }
      UndoReport := Service.RehearseUndo(ManifestPath);
      Check(UndoReport.RestorableCount = 3, 'ensaio de desfazer encontrou 3 restauráveis');
      Check(UndoReport.BlockedCount = 0, 'nenhum item bloqueado no desfazer');
      Check(FileExists(Root + 'Banda X' + PathDelim + 'Primeiro Álbum' + PathDelim + '01 - Faixa Um.mp3'),
        'ensaio de desfazer não moveu arquivo');

      { Undo for real — verify original restored and empty subfolders removed }
      Op := Service.UndoChanges(ManifestPath);
      try
        Check(Op.Items[0].State = 'restored', 'desfazer restaurou item 0');
        Check(FileExists(Root + 'BandaX - 01 - Faixa Um.mp3'), 'arquivo original restaurado');
        Check(FileDigest(Root + 'BandaX - 01 - Faixa Um.mp3') = OrigHash, 'bytes originais exatos após desfazer');
        Check(not DirectoryExists(Root + 'Banda X' + PathDelim + 'Primeiro Álbum'),
          'subpasta vazia removida após desfazer');
        Check(not DirectoryExists(Root + 'Banda X'), 'pasta artista vazia removida após desfazer');
      finally
        Op.Free;
      end;

      { Infer folder artists }
      Err := '';
      Service.Tracks[0].Artist := 'Artista Consenso';
      Service.Tracks[1].Artist := 'Artista Consenso';
      Service.Tracks[2].Artist := 'Artista Consenso';
      Service.Tracks[0].SuggestedArtist := '';
      Service.Tracks[0].ManuallyEdited := False;
      Service.Tracks[0].Selected := True;
      Check(Service.InferFolderArtists('', True) = 1, 'inferiu artista por consenso em todas as pastas');
      Check(Service.Tracks[0].SuggestedArtist = 'Artista Consenso', 'artista inferido corretamente');

      { Echo Mini cover + real MP3 compatibility fixes }
      RawPNG := ReadBytes(CoverPath);
      EchoCover := NormalizeCover(RawPNG, Desc, dpSnowSkyEchoMini);
      Check(IsBaselineJPEG(EchoCover), 'capa Echo Mini é Baseline JPEG (SOF0)');
      Check(GetImageDimensions(EchoCover, CW, CH) and (CW = 500) and (CH = 500), 'capa Echo Mini é 500x500');
      Check(Length(EchoCover) <= 280 * 1024, 'capa Echo Mini dentro do limite de tamanho');

      { MP3 with TLEN status flag 0x40, empty WOAF (0 bytes), PRIV frame, and ID3v2.4 }
      DirtyFrames := 'TLEN' + MakeFourSize(4, True) + #$40#$00 + #3'123' +
                     'WOAF' + MakeFourSize(0, True) + #0#0 +
                     'PRIV' + MakeFourSize(8, True) + #0#0 + 'WM/Test!' +
                     'TIT2' + MakeFourSize(6, True) + #0#0 + #3'Teste';
      DirtyMP3 := 'ID3' + #4#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'dirty.mp3', DirtyMP3);
      EchoTrack := Default(TTrack);
      EchoTrack.Path := Root + 'dirty.mp3';
      EchoTrack.SuggestedTitle := 'Teste';
      EchoTrack.SuggestedArtist := 'Artista Echo';
      EchoTrack.ProposedCoverData := EchoCover;
      OutMem := TMemoryStream.Create;
      try
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle, tfArtist, tfCover], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Copy(OutMP3, 1, 4) = 'ID3'#3, 'Echo Mini converteu ID3v2.4 -> ID3v2.3');
        Check(Pos('PRIV', OutMP3) = 0, 'Echo Mini removeu quadro PRIV');
        Check(Pos('WOAF', OutMP3) = 0, 'Echo Mini removeu quadro vazio WOAF');
        Check(Pos('APIC', OutMP3) > 0, 'Echo Mini gravou capa APIC');
      finally
        OutMem.Free;
      end;

      { MP3 with leading null padding (626 bytes) before MPEG sync }
      WriteBytes(Root + 'nullpad.mp3', StringOfChar(#0, 626) + Audio);
      Check(AudioStart(Root + 'nullpad.mp3') = 0, 'AudioStart aceita padding nulo antes do primeiro quadro MPEG');
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'nullpad.mp3';
        EchoTrack.SuggestedTitle := 'Com Padding';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpSnowSkyEchoMini);
        Check(OutMem.Size > Length(Audio) + 626, 'gravação com padding nulo preservou áudio');
      finally
        OutMem.Free;
      end;

      { Dirty year cleanup & new filename patterns }
      EchoTrack := Default(TTrack);
      EchoTrack.Path := Root + '01. O Sequestro.mp3';
      EchoTrack.Year := '1974/15º';
      EchoTrack.Title := 'Track 16';
      Suggest(EchoTrack);
      Check(EchoTrack.SuggestedYear = '1974', 'limpou ano 1974/15º -> 1974');
      Check(EchoTrack.SuggestedTrack = '01', 'extraiu faixa de "01. Título"');
      Check(EchoTrack.SuggestedTitle = 'O Sequestro', 'substituiu placeholder Track 16');

      EchoTrack := Default(TTrack);
      EchoTrack.Path := Root + '02-Marcas De Um Amor-Goiano & Paranaense.mp3';
      Suggest(EchoTrack);
      Check(EchoTrack.SuggestedTrack = '02', 'extraiu faixa de NN-Título-Artista');
      Check(EchoTrack.SuggestedTitle = 'Marcas De Um Amor', 'extraiu título de NN-Título-Artista');
      Check(EchoTrack.SuggestedArtist = 'Goiano & Paranaense', 'extraiu artista de NN-Título-Artista');

      EchoTrack := Default(TTrack);
      EchoTrack.Path := Root + '1  Cavalo Preto.mp3';
      Suggest(EchoTrack);
      Check(EchoTrack.SuggestedTrack = '1', 'extraiu faixa de "1  Cavalo Preto"');
      Check(EchoTrack.SuggestedTitle = 'Cavalo Preto', 'extraiu título de "1  Cavalo Preto"');

      { Folder cover auto-detection ignores (Verso).jpg }
      CreateSamplePNG(Root + 'Album(Verso).png');
      CreateSamplePNG(Root + 'folder.png');
      Check(ExtractFileName(FindFolderCoverImage(Root)) = 'folder.png', 'prioriza folder.png e ignora (Verso)');
      Service.Tracks[0].HasCover := False;
      Service.Tracks[0].ProposedCoverData := '';
      Service.Tracks[0].Selected := True;
      Service.Tracks[1].ProposedCoverData := '';
      Service.Tracks[2].ProposedCoverData := '';
      Service.Preferences.DeviceProfile := dpSnowSkyEchoMini;
      Check(Service.AttachFolderCovers(True) >= 1, 'AttachFolderCovers anexou capa local');
      Check(IsBaselineJPEG(Service.Tracks[0].ProposedCoverData), 'AttachFolderCovers gerou Baseline JPEG Echo Mini');

      { 1) ID3v2.4 with TXXX containing NUL + CRLF JSON }
      TxxxBody := #3 + 'TIDAL_DATA' + #0 + '{"id":1}' + #13#10 + 'ok';
      DirtyFrames := 'TIT2' + MakeFourSize(6, True) + #0#0 + #3 + 'Tidal' +
                     'TXXX' + MakeFourSize(Length(TxxxBody), True) + #0#0 + TxxxBody;
      DirtyMP3 := 'ID3' + #4#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'txxx.mp3', DirtyMP3);
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'txxx.mp3';
        EchoTrack.SuggestedTitle := 'Tidal Novo';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpStandard);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Pos('TXXX', OutMP3) > 0, 'modo standard preserva TXXX sem falhar em controle/NUL');
      finally
        OutMem.Free;
      end;
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'txxx.mp3';
        EchoTrack.SuggestedTitle := 'Tidal Echo';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Pos('TXXX', OutMP3) = 0, 'modo Echo Mini remove TXXX');
      finally
        OutMem.Free;
      end;

      { 2) ID3v2.4 with tag-level unsync flag ($80) }
      DirtyFrames := 'TIT2' + MakeFourSize(7, True) + #0#0 + #3 + 'Unsync';
      DirtyMP3 := 'ID3' + #4#0#$80 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'v24_unsync.mp3', DirtyMP3);
      ReadBack := Default(TTrack);
      ReadBack.Path := Root + 'v24_unsync.mp3';
      ReadTags(ReadBack);
      Check(ReadBack.Title = 'Unsync', 'ReadTags leu ID3v2.4 com flags=$80');
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'v24_unsync.mp3';
        EchoTrack.SuggestedArtist := 'Artista Unsync';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfArtist], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check((Copy(OutMP3, 1, 5) = 'ID3'#3#0) and (OutMP3[6] = #0), 'v2.4 unsync gravado como ID3v2.3 limpo');
      finally
        OutMem.Free;
      end;

      { 3) ID3v2.2 read & upgrade to ID3v2.3 }
      V22Frames := 'TT2' + #0#0#7 + #0 + 'Antiga' +
                   'TP1' + #0#0#6 + #0 + 'Banda' +
                   'TYE' + #0#0#5 + #0 + '1999';
      DirtyMP3 := 'ID3' + #2#0#0 + MakeFourSize(Length(V22Frames), True) + V22Frames + Audio;
      WriteBytes(Root + 'v22.mp3', DirtyMP3);
      ReadBack := Default(TTrack);
      ReadBack.Path := Root + 'v22.mp3';
      ReadTags(ReadBack);
      Check((ReadBack.Title = 'Antiga') and (ReadBack.Artist = 'Banda') and (ReadBack.Year = '1999'),
            'ReadTags leu ID3v2.2 corretamente');
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'v22.mp3';
        EchoTrack.SuggestedAlbum := 'Disco 22';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfAlbum], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Copy(OutMP3, 1, 5) = 'ID3'#3#0, 'ID3v2.2 promovido para ID3v2.3');
        WriteBytes(Root + 'v22_out.mp3', OutMP3);
        ReadBack := Default(TTrack);
        ReadBack.Path := Root + 'v22_out.mp3';
        ReadTags(ReadBack);
        Check((ReadBack.Title = 'Antiga') and (ReadBack.Album = 'Disco 22') and (ReadBack.Year = '1999'),
              'ID3v2.2 preservou campos após upgrade para v2.3');
      finally
        OutMem.Free;
      end;

      { 4) Stacked/duplicate ID3v2 headers }
      DirtyFrames := 'TIT2' + MakeFourSize(5, True) + #0#0 + #3 + 'UmUm';
      StackedMP3 := 'ID3' + #3#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames +
                    'ID3' + #4#0#$80 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames +
                    Audio;
      WriteBytes(Root + 'stacked.mp3', StackedMP3);
      Check(AudioStart(Root + 'stacked.mp3') = 2 * (10 + Length(DirtyFrames)),
            'AudioStart pulou cabeçalhos ID3v2 empilhados');
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'stacked.mp3';
        EchoTrack.SuggestedTitle := 'Limpo';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpSnowSkyEchoMini);
        WriteBytes(Root + 'stacked_out.mp3', '');
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        WriteBytes(Root + 'stacked_out.mp3', OutMP3);
        Check(AudioStart(Root + 'stacked_out.mp3') > 0, 'stacked_out.mp3 tem áudio válido após remover ID3 duplicado');
      finally
        OutMem.Free;
      end;

      { 5) Orphan Info VBR marker before valid MPEG frames }
      WriteBytes(Root + 'orphan_info.mp3', StringOfChar(#0, 27) + 'Info' + #0#0#0#$0F + StringOfChar(#0, 100) + Audio);
      Check(AudioStart(Root + 'orphan_info.mp3') = 0, 'AudioStart aceita Info órfão seguido de MPEG válido');

      { 7) ID3v2.4 UTF-8 T* with trailing NUL and multi-value NUL downgraded to v2.3 }
      DirtyFrames := 'TCON' + MakeFourSize(5, True) + #0#0 + #3 + 'Pop' + #0 +
                     'TPUB' + MakeFourSize(17, True) + #0#0 + #3 + 'Label A' + #0 + 'Label B' + #0;
      DirtyMP3 := 'ID3' + #4#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'v24_nul.mp3', DirtyMP3);
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'v24_nul.mp3';
        EchoTrack.SuggestedTitle := 'Nul Ok';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Copy(OutMP3, 1, 5) = 'ID3'#3#0, 'v2.4 NUL gravado como ID3v2.3');
        Check(Pos('L'#0'a'#0'b'#0'e'#0'l'#0' '#0'A'#0' '#0'/'#0' '#0'L'#0'a'#0'b'#0'e'#0'l'#0' '#0'B'#0, OutMP3) > 0,
              'v2.4 multi-valor TPUB convertido para "Label A / Label B" em UTF-16LE');
      finally
        OutMem.Free;
      end;

      { 8) ID3v2.4 frame with DLI + unsync flag ($03) downgraded cleanly to v2.3 }
      DirtyFrames := 'TIT2' + MakeFourSize(11, True) + #0#3 + #0#0#0#6 + #3 + 'DliOk' + #0;
      DirtyMP3 := 'ID3' + #4#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'v24_dli.mp3', DirtyMP3);
      ReadBack := Default(TTrack);
      ReadBack.Path := Root + 'v24_dli.mp3';
      ReadTags(ReadBack);
      Check(ReadBack.Title = 'DliOk', 'ReadTags leu ID3v2.4 com DLI+unsync ($03)');
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'v24_dli.mp3';
        EchoTrack.SuggestedArtist := 'Artista DLI';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfArtist], nil, dpSnowSkyEchoMini);
        SetLength(OutMP3, OutMem.Size);
        OutMem.Position := 0;
        OutMem.ReadBuffer(OutMP3[1], OutMem.Size);
        Check(Copy(OutMP3, 1, 5) = 'ID3'#3#0, 'v2.4 DLI ($03) gravado como ID3v2.3');
      finally
        OutMem.Free;
      end;

      { 9) ID3v2.3 with non-zero trailing garbage after null padding terminator }
      DirtyFrames := 'TIT2' + MakeFourSize(7, False) + #0#0 + #0 + 'PadOk' + #0 +
                     #0#0#0#0 + 'GARBAGE';
      DirtyMP3 := 'ID3' + #3#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'bad_pad.mp3', DirtyMP3);
      OutMem := TMemoryStream.Create;
      try
        EchoTrack := Default(TTrack);
        EchoTrack.Path := Root + 'bad_pad.mp3';
        EchoTrack.SuggestedTitle := 'Pad Limpo';
        WriteTagCopy(EchoTrack.Path, OutMem, EchoTrack, [tfTitle], nil, dpSnowSkyEchoMini);
        Check(OutMem.Size > Length(Audio), 'padding com lixo após #0 tolerado na gravação');
      finally
        OutMem.Free;
      end;

      { 10) RIFF-wrapped MP3 accepted; MZP, %PDF, and MP4 ftyp rejected }
      WriteBytes(Root + 'riff.mp3', 'RIFF' + StringOfChar(#0, 68) + Audio);
      Check(AudioStart(Root + 'riff.mp3') = 0, 'AudioStart aceita MP3 encapsulado em RIFF');
      WriteBytes(Root + 'mzp.mp3', 'MZP' + #0 + StringOfChar(#0, 200));
      WriteBytes(Root + 'pdf.mp3', '%PDF-1.5' + StringOfChar(#0, 200));
      WriteBytes(Root + 'mp4.mp3', #0#0#0#$1C + 'ftypM4A ' + StringOfChar(#0, 200));
      Err := '';
      try AudioStart(Root + 'mzp.mp3'); except on E: Exception do Err := E.Message; end;
      Check(Err <> '', 'AudioStart rejeita MZP');
      Err := '';
      try AudioStart(Root + 'pdf.mp3'); except on E: Exception do Err := E.Message; end;
      Check(Err <> '', 'AudioStart rejeita %PDF');
      Err := '';
      try AudioStart(Root + 'mp4.mp3'); except on E: Exception do Err := E.Message; end;
      Check(Err <> '', 'AudioStart rejeita MP4 ftyp');

      { 6) NormalizeEmbeddedCovers (embedded PNG -> 500x500 Baseline JPEG) }
      RawPNG := ReadBytes(Root + 'folder.png');
      DirtyFrames := 'APIC' + MakeFourSize(1 + 9 + 1 + 1 + 1 + Length(RawPNG), False) + #0#0 +
                     #0 + 'image/png' + #0#3#0 + RawPNG;
      DirtyMP3 := 'ID3' + #3#0#0 + MakeFourSize(Length(DirtyFrames), True) + DirtyFrames + Audio;
      WriteBytes(Root + 'embed_png.mp3', DirtyMP3);
      Service.Tracks[0].Path := Root + 'embed_png.mp3';
      Service.Tracks[0].HasCover := True;
      Service.Tracks[0].ProposedCoverData := '';
      Service.Tracks[0].Selected := True;
      Service.Tracks[1].Selected := False;
      Service.Tracks[2].Selected := False;
      Service.Preferences.DeviceProfile := dpSnowSkyEchoMini;
      Check(Service.NormalizeEmbeddedCovers(True) = 1, 'NormalizeEmbeddedCovers converteu PNG embutido');
      Check(IsBaselineJPEG(Service.Tracks[0].ProposedCoverData) and
            GetImageDimensions(Service.Tracks[0].ProposedCoverData, CW, CH) and
            (CW = 500) and (CH = 500),
            'NormalizeEmbeddedCovers gerou Baseline JPEG 500x500');
    finally
      Service.Free;
    end;

    WriteLn(Checks, ' verificações de serviço e organização passaram.');
  finally
    CleanDir(Root);
    RemoveDir(Root);
  end;
end.
