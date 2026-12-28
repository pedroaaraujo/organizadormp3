program flac_tests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, Process, FPImage, FPWritePNG,
  LibraryCore, LibraryReview, LibraryOperations, LibraryService,
  FlacSupport, FileSafety, TagWriter, CoverProcessor, CoverValidation;

var
  Root, SessionFile, CoverPath, FlacPath, SpuriousPath, BigBlockPath, ManifestPath: string;
  Audio, CoverData, FlacBytes, SpuriousBytes, OrigAudioHash, AfterAudioHash, Desc: string;
  OutMem: TMemoryStream;
  T: TTrack;
  Service: TLibraryService;
  Warnings: TStringArray;
  Report: TRehearsalReport;
  Op: TLibraryOperation;
  Checks: Integer;
  OrigHash: string;

procedure Check(OK: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create('Falha FLAC: ' + Msg);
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

procedure CreateSamplePNG(const Path: string);
var
  Img: TFPMemoryImage;
  Writer: TFPWriterPNG;
  X, Y: Integer;
  C: TFPColor;
begin
  Img := TFPMemoryImage.Create(48, 48);
  Writer := TFPWriterPNG.Create;
  try
    C.Alpha := 65535;
    for Y := 0 to 47 do
      for X := 0 to 47 do
      begin
        C.Red := X * 1200;
        C.Green := 40000;
        C.Blue := Y * 1200;
        Img.Colors[X, Y] := C;
      end;
    Img.SaveToFile(Path, Writer);
  finally
    Writer.Free;
    Img.Free;
  end;
end;

function TailHash(const Path: string): string;
var
  S: TFileStream;
begin
  S := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    Result := StreamDigest(S, AudioStart(Path));
  finally
    S.Free;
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

function MakeSpuriousID3: RawByteString;
begin
  { Minimal 20-byte empty ID3v2.3 header }
  Result := 'ID3' + #3#0#0 + #0#0#0#10 + StringOfChar(#0, 10);
end;

begin
  Audio := ReadBytes('tests/fixtures/silence.flac');
  Root := GetTempFileName(GetTempDir, 'flac');
  DeleteFile(Root);
  CreateDir(Root);
  Root := IncludeTrailingPathDelimiter(Root);
  SessionFile := Root + 'session.json';
  CoverPath := Root + 'cover.png';
  FlacPath := Root + 'Artista Teste - 01 - Canção FLAC.flac';
  SpuriousPath := Root + 'spurious.flac';
  BigBlockPath := Root + 'bigblock.flac';

  try
    CreateSamplePNG(CoverPath);
    CoverData := LoadCoverFile(CoverPath, Desc, dpSnowSkyEchoMini);
    Check(IsBaselineJPEG(CoverData), 'capa Echo Mini Baseline JPEG');

    WriteBytes(FlacPath, Audio);
    OrigHash := FileDigest(FlacPath);
    OrigAudioHash := TailHash(FlacPath);

    { 1. Read/Suggest preserves .flac extension }
    Check(IsSupportedAudioExt(FlacPath), 'extensão .flac reconhecida');
    Check(ValidateTemplate('{faixa:02} - {titulo}') = '', 'modelo válido');
    Check(ValidateTemplate('{titulo}.flac') <> '', 'bloqueia .flac no modelo');

    T := Default(TTrack);
    T.Path := FlacPath;
    ReadTags(T);
    Suggest(T);
    Check(ExtractFileExt(T.SuggestedName) = '.flac', 'SuggestedName preserva .flac');
    Check((T.FlacMaxBlockSize > 0) and (T.FlacMaxBlockSize <= 4096), 'STREAMINFO max_block_size lido');

    { 2. Write Vorbis Comments UTF-8 + Baseline JPEG cover, verify audio preserved byte-for-byte }
    T.SuggestedTitle := 'Canção FLAC Revisada';
    T.SuggestedArtist := 'Artista Ácido';
    T.SuggestedAlbum := 'Álbum Sem Perdas';
    T.SuggestedTrack := '2';
    T.SuggestedDisc := '1';
    T.SuggestedYear := '2025';
    T.ProposedCoverData := CoverData;
    OutMem := TMemoryStream.Create;
    try
      WriteTagCopy(FlacPath, OutMem, T, AllTagFields, nil, dpSnowSkyEchoMini);
      WriteBytes(Root + 'out.flac', '');
      OutMem.Position := 0;
      OutMem.SaveToFile(Root + 'out.flac');
    finally
      OutMem.Free;
    end;

    AfterAudioHash := TailHash(Root + 'out.flac');
    Check(AfterAudioHash = OrigAudioHash, 'quadros de áudio FLAC preservados byte a byte');

    T := Default(TTrack);
    T.Path := Root + 'out.flac';
    ReadTags(T);
    Check(T.Title = 'Canção FLAC Revisada', 'TITLE Vorbis UTF-8 lido');
    Check(T.Artist = 'Artista Ácido', 'ARTIST Vorbis UTF-8 lido');
    Check(T.Album = 'Álbum Sem Perdas', 'ALBUM Vorbis UTF-8 lido');
    Check(T.TrackNumber = '2', 'TRACKNUMBER Vorbis lido');
    Check(T.DiscNumber = '1', 'DISCNUMBER Vorbis lido');
    Check(T.Year = '2025', 'DATE Vorbis lido');
    Check(T.HasCover, 'PICTURE FLAC detectado');
    Check(ReadFrontCover(Root + 'out.flac') = CoverData, 'capa FLAC relida exatamente igual');

    { 3. Spurious ID3v2 header before fLaC is detected and stripped on write }
    WriteBytes(SpuriousPath, MakeSpuriousID3 + Audio);
    T := Default(TTrack);
    T.Path := SpuriousPath;
    ReadTags(T);
    Check(Pos('ID3v2', T.Note) > 0, 'detecta cabeçalho ID3v2 espúrio em FLAC');
    T.SuggestedTitle := 'Limpo';
    OutMem := TMemoryStream.Create;
    try
      WriteTagCopy(SpuriousPath, OutMem, T, [tfTitle], nil, dpSnowSkyEchoMini);
      SetLength(SpuriousBytes, OutMem.Size);
      OutMem.Position := 0;
      OutMem.ReadBuffer(SpuriousBytes[1], OutMem.Size);
      Check(Copy(SpuriousBytes, 1, 4) = 'fLaC', 'ID3v2 espúrio removido ao gravar FLAC');
    finally
      OutMem.Free;
    end;

    { 4. Detect max_block_size > 4096 }
    FlacBytes := Audio;
    { Patch bytes 7..8 of STREAMINFO (offset: 4 magic + 4 block hdr + 2 min_block = 10 -> 1-based 11..12) }
    FlacBytes[11] := #$20;
    FlacBytes[12] := #$00; { 8192 }
    WriteBytes(BigBlockPath, FlacBytes);
    T := Default(TTrack);
    T.Path := BigBlockPath;
    ReadTags(T);
    Check(T.FlacMaxBlockSize = 8192, 'detecta max_block_size=8192');
    Check(Pos('4096', T.Note) > 0, 'alerta sobre bloco > 4096 para Echo Mini');

    { 5. End-to-end LibraryService scan + rehearse + apply into subfolders + undo }
    DeleteFile(Root + 'out.flac');
    DeleteFile(SpuriousPath);
    DeleteFile(BigBlockPath);

    Service := TLibraryService.Create(SessionFile);
    try
      Service.Preferences.DeviceProfile := dpSnowSkyEchoMini;
      Service.ScanLibrary(Root, Warnings);
      Check(Length(Service.Tracks) = 1, 'scan detectou FLAC');
      Service.UpdateTrackProposal(0,
        True, 'Canção FLAC', True, 'Artista FLAC', True, 'Disco FLAC',
        True, '1', True, '1', True, '2025', True, True);
      Service.AttachLocalCover(0, CoverPath, Desc);
      Service.ConfigureOrganization('{faixa:02} - {titulo}', '{artista}/{album}', True);

      Report := Service.RehearseApply(AllTagFields, True, True, True, '', '', 'snowsky_echo_mini');
      Check(Report.ReadyCount = 1, 'ensaio FLAC pronto');
      Check(Report.BlockedCount = 0, 'ensaio FLAC sem bloqueios');

      Op := Service.ApplyChanges(AllTagFields, True, True, '', '', 'snowsky_echo_mini');
      try
        ManifestPath := Op.Manifest;
        Check(Op.Items[0].State = 'applied', 'FLAC aplicado: ' + Op.Summary);
        Check(FileExists(Root + 'Artista FLAC' + PathDelim + 'Disco FLAC' + PathDelim + '01 - Canção FLAC.flac'),
          'FLAC movido para subpasta com extensão preservada');
      finally
        Op.Free;
      end;

      Op := Service.UndoChanges(ManifestPath);
      try
        Check(Op.Items[0].State = 'restored', 'desfazer FLAC');
        Check(FileDigest(FlacPath) = OrigHash, 'FLAC restaurado byte a byte');
      finally
        Op.Free;
      end;
    finally
      Service.Free;
    end;

    WriteLn(Checks, ' verificações FLAC passaram.');
  finally
    CleanDir(Root);
    RemoveDir(Root);
  end;
end.
