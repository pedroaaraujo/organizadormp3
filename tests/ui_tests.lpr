program ui_tests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, Classes, SysUtils, StdCtrls, Grids, Graphics,
  MainForm, PreferencesForm, AlbumReviewForm, CoverPreviewForm,
  AudioIdentifyForm, HistoryForm, CatalogForm, OperationForm,
  LibraryCore, CatalogClient;

var
  Form, Restored: TLibraryForm;
  Root: string;
  F: TFileStream;
  Start: QWord;
  Checks, I: Integer;
  Grid: TStringGrid;
  TitleEdit, ArtistEdit, Search: TEdit;
  Model: TComboBox;
  Selected: TCheckBox;
  Bitmap: TBitmap;
  PNG: TPortableNetworkGraphic;

  PrefsDlg: TPreferencesForm;
  AlbumDlg: TAlbumReviewForm;
  CoverDlg: TCoverPreviewForm;
  AudioDlg: TAudioIdentifyForm;
  HistDlg: THistoryForm;
  CatDlg: TCatalogForm;
  OpDlg: TOperationForm;
  DummyTrack: TTrack;
  DummyTracks: TTracks;
  DummyClient: TCatalogClient;

procedure Pump(Milliseconds: Integer);
var
  Tick: QWord;
begin
  Tick := GetTickCount64;
  while GetTickCount64 - Tick < QWord(Milliseconds) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
end;

procedure Check(OK: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create(Msg);
end;

begin
  try
    if GetEnvironmentVariable('MP3ORG_SESSION') = '' then
      raise Exception.Create('Defina MP3ORG_SESSION para um arquivo temporário antes de executar o teste.');

    Root := GetTempFileName(GetTempDir, 'gui');
    DeleteFile(Root);
    CreateDir(Root);
    Root := IncludeTrailingPathDelimiter(Root);

    F := TFileStream.Create(Root + 'Artista - 03 - Música ao vivo.mp3', fmCreate);
    F.Free;
    F := TFileStream.Create(Root + '04 - Outra música.mp3', fmCreate);
    F.Free;

    WriteLn('Inicializando interface');
    Flush(Output);
    Application.Initialize;

    WriteLn('Testando carregamento de todos os formulários .lfm');
    Flush(Output);
    PrefsDlg := TPreferencesForm.Create(nil);
    try Check(PrefsDlg.FindComponent('memMcpConfig') <> nil, 'PreferencesForm .lfm'); finally PrefsDlg.Free; end;

    AlbumDlg := TAlbumReviewForm.Create(nil);
    try Check(AlbumDlg.FindComponent('memPreview') <> nil, 'AlbumReviewForm .lfm'); finally AlbumDlg.Free; end;

    CoverDlg := TCoverPreviewForm.Create(nil);
    try Check(CoverDlg.FindComponent('imgPreview') <> nil, 'CoverPreviewForm .lfm'); finally CoverDlg.Free; end;

    AudioDlg := TAudioIdentifyForm.Create(nil);
    try Check(AudioDlg.FindComponent('pbProgress') <> nil, 'AudioIdentifyForm .lfm'); finally AudioDlg.Free; end;

    HistDlg := THistoryForm.Create(nil);
    try Check(HistDlg.FindComponent('gridHistory') <> nil, 'HistoryForm .lfm'); finally HistDlg.Free; end;

    DummyTrack := Default(TTrack);
    DummyTrack.Path := Root + 'Artista - 03 - Música ao vivo.mp3';
    DummyClient := TCatalogClient.Create;
    try
      CatDlg := TCatalogForm.CreateForTrack(nil, DummyTrack, DummyClient, 'test@example.org');
      try Check(CatDlg.FindComponent('imgCover') <> nil, 'CatalogForm .lfm'); finally CatDlg.Free; end;
    finally
      DummyClient.Free;
    end;

    SetLength(DummyTracks, 1);
    DummyTracks[0] := DummyTrack;
    DummyTracks[0].Selected := True;
    OpDlg := TOperationForm.CreateApply(nil, DummyTracks, Root, '{artista} - {titulo}', '{artista}/{album}', False);
    try Check(OpDlg.FindComponent('gridItems') <> nil, 'OperationForm .lfm'); finally OpDlg.Free; end;

    WriteLn('Criando janela principal');
    Flush(Output);
    Form := TLibraryForm.Create(nil);
    try
      WriteLn('Exibindo janela');
      Flush(Output);
      Form.Show;
      Application.ProcessMessages;

      WriteLn('Analisando pasta');
      Flush(Output);
      Form.AnalyzeFolder(Root);
      Start := GetTickCount64;
      while Form.IsScanning and (GetTickCount64 - Start < 10000) do
      begin
        Application.ProcessMessages;
        Sleep(20);
      end;
      Check(not Form.IsScanning, 'análise terminou na interface');

      Grid := TStringGrid(Form.FindComponent('LibraryGrid'));
      Check(Grid.RowCount = 3, 'duas músicas visíveis');

      TitleEdit := TEdit(Form.FindComponent('ProposedTitle'));
      ArtistEdit := TEdit(Form.FindComponent('ProposedArtist'));
      Model := TComboBox(Form.FindComponent('NameTemplate'));
      Selected := TCheckBox(Form.FindComponent('ReviewSelected'));
      Check(TitleEdit.Enabled, 'editor disponível');

      Grid.Row := 1;
      TitleEdit.Text := 'Título revisado';
      ArtistEdit.Text := 'Artista revisado';
      Pump(400);
      Check(Grid.Cells[5, 1] = 'Artista revisado - Título revisado.mp3', 'prévia acompanha edição');

      Grid.Row := 2;
      Grid.Row := 1;
      Check(TitleEdit.Text = 'Título revisado', 'edição preservada entre linhas');

      Selected.Checked := False;
      Pump(400);
      Check(Grid.Cells[0, 1] = 'Não', 'desmarcar arquivo');

      Model.Text := '{titulo}';
      TButton(Form.FindComponent('ApplyTemplate')).Click;
      Check(Grid.Cells[5, 1] = 'Título revisado.mp3', 'modelo atualiza prévia');
      Check(ArtistEdit.Text = 'Artista revisado', 'modelo preserva metadados editados');
      Check(FileExists(Root + 'Artista - 03 - Música ao vivo.mp3'), 'arquivo original preservado');

      if ParamCount > 1 then
      begin
        Pump(150);
        Bitmap := Form.GetFormImage;
        PNG := TPortableNetworkGraphic.Create;
        try
          PNG.Assign(Bitmap);
          PNG.SaveToFile(ParamStr(2));
        finally
          PNG.Free;
          Bitmap.Free;
        end;
      end;

      Search := TEdit(Form.FindComponent('SearchLibrary'));
      Search.Text := 'nenhuma correspondência';
      Pump(400);
      Check(Grid.Cells[1, 1] = '', 'filtro sem resultado');
      Check(not TitleEdit.Parent.Enabled, 'editor desabilitado sem resultado');

      Search.Text := '';
      Pump(400);
      Check(Grid.RowCount = 3, 'limpar filtro');

      Pump(1500);
      Restored := TLibraryForm.Create(nil);
      try
        Check(TEdit(Restored.FindComponent('ProposedTitle')).Text = 'Título revisado', 'retomar edição após salvar');
        Check(not TCheckBox(Restored.FindComponent('ReviewSelected')).Checked, 'retomar seleção');
      finally
        Restored.Free;
      end;

      for I := 1 to 208 do
      begin
        F := TFileStream.Create(Root + 'Faixa ' + IntToStr(I) + '.mp3', fmCreate);
        F.Free;
      end;
      Form.AnalyzeFolder(Root);
      Start := GetTickCount64;
      while Form.IsScanning and (GetTickCount64 - Start < 10000) do
        Pump(20);

      Check(not Form.IsScanning, 'biblioteca maior analisada');
      Check(Grid.RowCount = 201, 'página limitada a 200 músicas');

      TButton(Form.FindComponent('UnselectPage')).Click;
      TButton(Form.FindComponent('NextPage')).Click;
      Check(Grid.RowCount = 11, 'segunda página tem dez músicas');
      Check(Grid.Cells[0, 1] = 'Sim', 'desmarcar página preserva outras páginas');

      TButton(Form.FindComponent('PreviousPage')).Click;
      Check(Grid.Cells[0, 1] = 'Não', 'seleção da primeira página preservada');

      WriteLn(Checks, ' verificações de interface passaram.');
      Flush(Output);
      if (ParamCount > 0) and (ParamStr(1) = '--capture') then
        Pump(4000);
    finally
      Form.Free;
      for I := 1 to 208 do
        DeleteFile(Root + 'Faixa ' + IntToStr(I) + '.mp3');
      DeleteFile(Root + 'Artista - 03 - Música ao vivo.mp3');
      DeleteFile(Root + '04 - Outra música.mp3');
      RemoveDir(Root);
    end;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'Falha no teste de interface: ', E.Message);
      Halt(1);
    end;
  end;
end.
