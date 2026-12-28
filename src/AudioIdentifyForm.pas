unit AudioIdentifyForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, ExtCtrls,
  LibraryCore, ReviewSession, CatalogClient, MusicCatalog, AudioIdentity;

type
  TAudioIdentifyForm = class(TForm)
    lblTitle: TLabel;
    lblStatus: TLabel;
    pbProgress: TProgressBar;
    btnCancel: TButton;
    tmrPoll: TTimer;
    procedure btnCancelClick(Sender: TObject);
    procedure tmrPollTimer(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
  private
    FJob: TAudioIdentityJob;
  public
    destructor Destroy; override;
    function ExecuteLookup(Client: TCatalogClient; const Track: TTrack;
      const Prefs: TPreferences; out Records: TRecordings): Boolean;
  end;

implementation

{$R *.lfm}

destructor TAudioIdentifyForm.Destroy;
begin
  if Assigned(tmrPoll) then
    tmrPoll.Enabled := False;
  if Assigned(FJob) then
  begin
    FJob.Terminate;
    FJob.WaitFor;
    FreeAndNil(FJob);
  end;
  inherited Destroy;
end;

function TAudioIdentifyForm.ExecuteLookup(Client: TCatalogClient; const Track: TTrack;
  const Prefs: TPreferences; out Records: TRecordings): Boolean;
begin
  Records := nil;
  lblTitle.Caption := 'Analisando: ' + ExtractFileName(Track.Path);
  lblStatus.Caption := 'Gerando impressão digital (fpcalc) e consultando AcoustID… O arquivo MP3 permanece no computador.';
  pbProgress.Style := pbstMarquee;
  btnCancel.Caption := 'Cancelar';
  btnCancel.Enabled := True;

  FJob := TAudioIdentityJob.Create(Client, Track.Path, Prefs.FPCalcPath, Prefs.AcoustIDKey, Prefs.Contact);
  tmrPoll.Enabled := True;
  FJob.Start;

  Result := ShowModal = mrOK;
  if Result and Assigned(FJob) then
    Records := FJob.Records;
end;

procedure TAudioIdentifyForm.tmrPollTimer(Sender: TObject);
begin
  if not Assigned(FJob) or not FJob.Done then
    Exit;

  tmrPoll.Enabled := False;
  FJob.WaitFor;
  pbProgress.Style := pbstNormal;
  pbProgress.Position := 0;

  if FJob.Cancelled then
    ModalResult := mrCancel
  else if FJob.ErrorText <> '' then
  begin
    lblTitle.Caption := 'Não foi possível identificar';
    lblStatus.Caption := FJob.ErrorText;
    btnCancel.Caption := 'Fechar';
    btnCancel.Enabled := True;
  end
  else
    ModalResult := mrOK;
end;

procedure TAudioIdentifyForm.btnCancelClick(Sender: TObject);
begin
  if not Assigned(FJob) or FJob.Done then
    ModalResult := mrCancel
  else
  begin
    FJob.Terminate;
    lblStatus.Caption := 'Cancelando identificação…';
    btnCancel.Enabled := False;
  end;
end;

procedure TAudioIdentifyForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not Assigned(FJob) or FJob.Done;
  if not CanClose then
    btnCancelClick(nil);
end;

end.
