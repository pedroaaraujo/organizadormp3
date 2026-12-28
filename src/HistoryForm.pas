unit HistoryForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Grids, Dialogs,
  LibraryService;

type
  THistoryForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblRoot: TLabel;
    gridHistory: TStringGrid;
    pnlBottom: TPanel;
    btnOpenSelected: TButton;
    btnBrowse: TButton;
    btnClose: TButton;
    procedure btnOpenSelectedClick(Sender: TObject);
    procedure btnBrowseClick(Sender: TObject);
    procedure gridHistorySelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
    procedure gridHistoryDblClick(Sender: TObject);
  private
    FEntries: THistoryEntries;
    FSelectedManifest: string;
    procedure LoadEntries(const RootPath, LastManifest: string);
  public
    function PickManifest(const RootPath, LastManifest: string; out ManifestPath: string): Boolean;
  end;

implementation

{$R *.lfm}

procedure THistoryForm.LoadEntries(const RootPath, LastManifest: string);
var
  Service: TLibraryService;
  I: Integer;
begin
  lblRoot.Caption := 'Pasta: ' + RootPath;
  gridHistory.Cells[0, 0] := 'Data / hora';
  gridHistory.Cells[1, 0] := 'ID da operação';
  gridHistory.Cells[2, 0] := 'Arquivos';
  gridHistory.Cells[3, 0] := 'Aplicados';
  gridHistory.Cells[4, 0] := 'Restaurados';
  gridHistory.Cells[5, 0] := 'Falhas';

  gridHistory.ColWidths[0] := 160;
  gridHistory.ColWidths[1] := 280;
  gridHistory.ColWidths[2] := 85;
  gridHistory.ColWidths[3] := 90;
  gridHistory.ColWidths[4] := 100;
  gridHistory.ColWidths[5] := 75;

  FEntries := nil;
  FSelectedManifest := '';
  if RootPath <> '' then
  begin
    Service := TLibraryService.Create('');
    try
      FEntries := Service.ListHistories(RootPath);
    finally
      Service.Free;
    end;
  end;

  if Length(FEntries) = 0 then
  begin
    gridHistory.RowCount := 2;
    gridHistory.Rows[1].Clear;
    gridHistory.Cells[1, 1] := '(nenhum histórico encontrado nesta pasta)';
    btnOpenSelected.Enabled := False;
    Exit;
  end;

  gridHistory.RowCount := Length(FEntries) + 1;
  for I := 0 to High(FEntries) do
  begin
    gridHistory.Cells[0, I + 1] := FormatDateTime('dd/mm/yyyy hh:nn:ss', FEntries[I].ModifiedAt);
    gridHistory.Cells[1, I + 1] := FEntries[I].OperationID;
    gridHistory.Cells[2, I + 1] := IntToStr(FEntries[I].FileCount);
    gridHistory.Cells[3, I + 1] := IntToStr(FEntries[I].AppliedCount);
    gridHistory.Cells[4, I + 1] := IntToStr(FEntries[I].RestoredCount);
    gridHistory.Cells[5, I + 1] := IntToStr(FEntries[I].FailedCount);
    if (LastManifest <> '') and (FEntries[I].ManifestPath = LastManifest) then
      gridHistory.Row := I + 1;
  end;
  if gridHistory.Row < 1 then
    gridHistory.Row := 1;
  FSelectedManifest := FEntries[gridHistory.Row - 1].ManifestPath;
  btnOpenSelected.Enabled := True;
end;

procedure THistoryForm.gridHistorySelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow <= Length(FEntries)) then
  begin
    FSelectedManifest := FEntries[ARow - 1].ManifestPath;
    btnOpenSelected.Enabled := True;
  end
  else
  begin
    FSelectedManifest := '';
    btnOpenSelected.Enabled := False;
  end;
end;

procedure THistoryForm.gridHistoryDblClick(Sender: TObject);
begin
  if FSelectedManifest <> '' then
    ModalResult := mrOK;
end;

procedure THistoryForm.btnOpenSelectedClick(Sender: TObject);
begin
  if FSelectedManifest <> '' then
    ModalResult := mrOK;
end;

procedure THistoryForm.btnBrowseClick(Sender: TObject);
var
  Picker: TOpenDialog;
begin
  Picker := TOpenDialog.Create(Self);
  try
    Picker.Title := 'Escolher histórico operation.json';
    Picker.Filter := 'Histórico da operação|operation.json';
    Picker.FileName := FSelectedManifest;
    if Picker.Execute then
    begin
      FSelectedManifest := Picker.FileName;
      ModalResult := mrOK;
    end;
  finally
    Picker.Free;
  end;
end;

function THistoryForm.PickManifest(const RootPath, LastManifest: string; out ManifestPath: string): Boolean;
begin
  ManifestPath := '';
  LoadEntries(RootPath, LastManifest);
  Result := ShowModal = mrOK;
  if Result then
    ManifestPath := FSelectedManifest;
end;

end.
