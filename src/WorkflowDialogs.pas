unit WorkflowDialogs;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Dialogs,
  LibraryCore, ReviewSession, ReviewWorkflow, CatalogClient, MusicCatalog, AudioIdentity;
function EditPreferences(Owner: TComponent; var P: TPreferences): Boolean;
function ReviewAlbum(Owner: TComponent; var Tracks: TTracks; SourceIndex: Integer): Boolean;
function IdentifyAudio(Owner: TComponent; Client: TCatalogClient; const Track: TTrack;
  const P: TPreferences; out Records: TRecordings): Boolean;
implementation
uses HTTPSProxy;
type
  TAlbumDialog = class(TForm)
  public
    Original, Proposed: TTracks;
    SourceIndex: Integer;
    Options: array[0..3] of TCheckBox;
    OnlyEmpty, WholeFolder: TCheckBox;
    Preview: TMemo;
    Apply: TButton;
    procedure UpdatePreview(Sender: TObject);
  end;
  TAudioDialog = class(TForm)
  public
    Job: TAudioIdentityJob;
    Timer: TTimer;
    Status: TLabel;
    Stop: TButton;
    procedure Tick(Sender: TObject);
    procedure Cancel(Sender: TObject);
    procedure Closing(Sender: TObject; var CanClose: Boolean);
    destructor Destroy; override;
  end;
function EditPreferences(Owner: TComponent; var P: TPreferences): Boolean;
var F: TForm; Contact,Key,Executable,ProxyHost,ProxyPort: TEdit; Retry: TComboBox; L: TLabel; B: TButton;
  function Field(const Caption, Value: string; Y: Integer): TEdit;
  var Lab: TLabel;
  begin
    Lab := TLabel.Create(F); Lab.Parent := F; Lab.SetBounds(20,Y,620,22); Lab.Caption := Caption;
    Result := TEdit.Create(F); Result.Parent := F; Result.SetBounds(20,Y+24,620,28); Result.Text := Value;
  end;
begin
  F := TForm.CreateNew(Owner);
  try
    F.Caption := 'Preferências'; F.SetBounds(0,0,680,570); F.Position := poScreenCenter; F.BorderStyle := bsDialog;
    Contact := Field('Contato da aplicação (e-mail ou endereço HTTPS)',P.Contact,16);
    Key := Field('Chave de aplicação AcoustID (opcional, para identificar pelo áudio)',P.AcoustIDKey,86); Key.PasswordChar := '*';
    Executable := Field('Programa fpcalc (deixe vazio para procurar no PATH)',P.FPCalcPath,156);
    L := TLabel.Create(F); L.Parent := F; L.SetBounds(20,230,620,22); L.Caption := 'Novas tentativas quando o serviço estiver ocupado';
    Retry := TComboBox.Create(F); Retry.Parent := F; Retry.SetBounds(20,255,180,28); Retry.Style := csDropDownList;
    Retry.Items.Add('Nenhuma'); Retry.Items.Add('Uma tentativa'); Retry.Items.Add('Duas tentativas'); Retry.ItemIndex := P.RetryCount;
    ProxyHost := Field('Servidor proxy HTTP (opcional; sem autenticação)',P.ProxyHost,302);
    ProxyPort := Field('Porta do proxy',IntToStr(P.ProxyPort),367);
    L := TLabel.Create(F); L.Parent := F; L.SetBounds(20,433,630,64); L.AutoSize := False; L.WordWrap := True;
    L.Caption := 'Preferências e revisão são salvas neste computador. A chave AcoustID fica no arquivo local da sessão. A identificação envia impressão digital e duração, sem enviar o MP3.';
    B := TButton.Create(F); B.Parent := F; B.SetBounds(20,512,140,32); B.Caption := 'Salvar'; B.ModalResult := mrOK; B.Default := True;
    B := TButton.Create(F); B.Parent := F; B.SetBounds(170,512,140,32); B.Caption := 'Cancelar'; B.ModalResult := mrCancel; B.Cancel := True;
    Result := False;
    repeat
      if F.ShowModal<>mrOK then Exit;
      if (Trim(Contact.Text)<>'') and not ValidContact(Trim(Contact.Text)) then begin ShowMessage('Informe um e-mail ou endereço HTTPS válido.'); Continue; end;
      if not ValidProxyHost(Trim(ProxyHost.Text)) or (StrToIntDef(ProxyPort.Text,0)<1) or (StrToIntDef(ProxyPort.Text,0)>65535) then begin ShowMessage('Confira o servidor proxy (sem http://) e a porta de 1 a 65535.'); Continue; end;
      P.ProxyHost := Trim(ProxyHost.Text); P.ProxyPort := StrToInt(ProxyPort.Text);
      P.Contact := Trim(Contact.Text); P.AcoustIDKey := Trim(Key.Text); P.FPCalcPath := Trim(Executable.Text); P.RetryCount := Retry.ItemIndex;
      Result := True; Exit;
    until False;
  finally F.Free; end;
end;
procedure TAlbumDialog.UpdatePreview(Sender: TObject);
var Fields: TBatchFields; I,Count: Integer; Source,T: TTrack;
begin
  Fields := []; if Options[0].Checked then Include(Fields,bfArtist);
  if Options[1].Checked then Include(Fields,bfAlbum);
  if Options[2].Checked then Include(Fields,bfYear);
  if Options[3].Checked then Include(Fields,bfCover);
  Proposed := Copy(Original); Source := Original[SourceIndex]; Count := 0;
  Preview.Lines.BeginUpdate;
  try
    Preview.Clear;
    if WholeFolder.Checked then Preview.Lines.Add('Músicas selecionadas da mesma pasta, inclusive álbuns diferentes.')
    else Preview.Lines.Add('Somente músicas selecionadas da mesma pasta e do mesmo álbum proposto.');
    Preview.Lines.Add('Títulos, números de faixa e discos são preservados.');
    Preview.Lines.Add('');
    for I := 0 to High(Original) do
      if (I<>SourceIndex) and Original[I].Selected and ((AlbumKey(Original[I])=AlbumKey(Source)) or (WholeFolder.Checked and (ExtractFilePath(Original[I].Path)=ExtractFilePath(Source.Path)))) then begin
        T := Original[I];
        if CopyAlbumFields(Source,Proposed[I],Fields,OnlyEmpty.Checked) then begin
          Inc(Count); Preview.Lines.Add(ExtractFileName(T.Path));
          if T.SuggestedArtist<>Proposed[I].SuggestedArtist then Preview.Lines.Add('  Artista: '+T.SuggestedArtist+' → '+Proposed[I].SuggestedArtist);
          if T.SuggestedAlbum<>Proposed[I].SuggestedAlbum then Preview.Lines.Add('  Álbum: '+T.SuggestedAlbum+' → '+Proposed[I].SuggestedAlbum);
          if T.SuggestedYear<>Proposed[I].SuggestedYear then Preview.Lines.Add('  Ano: '+T.SuggestedYear+' → '+Proposed[I].SuggestedYear);
          if T.ProposedCoverData<>Proposed[I].ProposedCoverData then Preview.Lines.Add('  Capa: usar '+Source.CoverDescription);
        end;
      end;
    Apply.Enabled := Count>0; Apply.Caption := Format('Revisar %d propostas',[Count]);
    if Count=0 then Preview.Lines.Add('Nenhuma mudança com estas opções. Selecione outras músicas deste álbum ou permita substituir campos.');
  finally Preview.Lines.EndUpdate; end;
end;
function ReviewAlbum(Owner: TComponent; var Tracks: TTracks; SourceIndex: Integer): Boolean;
var F: TAlbumDialog; I: Integer; B: TButton;
const Names: array[0..3] of string = ('Artista','Álbum','Ano','Capa proposta');
begin
  Result := False; if (SourceIndex<0) or (SourceIndex>=Length(Tracks)) then Exit;
  F := TAlbumDialog.CreateNew(Owner);
  try
    F.Caption := 'Revisar álbum a partir de '+ExtractFileName(Tracks[SourceIndex].Path);
    F.SetBounds(0,0,850,600); F.Position := poScreenCenter;
    F.Original := Copy(Tracks); F.SourceIndex := SourceIndex;
    for I := 0 to 3 do begin
      F.Options[I] := TCheckBox.Create(F); F.Options[I].Parent := F;
      F.Options[I].SetBounds(16+I*180,16,180,28); F.Options[I].Caption := Names[I];
      F.Options[I].Checked := I>0; F.Options[I].OnChange := @F.UpdatePreview;
    end;
    F.OnlyEmpty := TCheckBox.Create(F); F.OnlyEmpty.Parent := F; F.OnlyEmpty.SetBounds(16,52,780,28);
    F.OnlyEmpty.Caption := 'Preencher apenas campos vazios e músicas sem capa'; F.OnlyEmpty.Checked := True; F.OnlyEmpty.OnChange := @F.UpdatePreview;
    F.WholeFolder := TCheckBox.Create(F); F.WholeFolder.Parent := F; F.WholeFolder.SetBounds(16,82,780,28);
    F.WholeFolder.Caption := 'Incluir selecionadas da mesma pasta, mesmo com álbum diferente ou vazio'; F.WholeFolder.OnChange := @F.UpdatePreview;
    F.Preview := TMemo.Create(F); F.Preview.Parent := F; F.Preview.SetBounds(16,120,810,400);
    F.Preview.Anchors := [akLeft,akTop,akRight,akBottom]; F.Preview.ReadOnly := True; F.Preview.ScrollBars := ssAutoBoth;
    F.Apply := TButton.Create(F); F.Apply.Parent := F; F.Apply.SetBounds(16,540,250,34); F.Apply.Anchors := [akLeft,akBottom]; F.Apply.ModalResult := mrOK;
    B := TButton.Create(F); B.Parent := F; B.SetBounds(280,540,130,34); B.Anchors := [akLeft,akBottom]; B.Caption := 'Cancelar'; B.ModalResult := mrCancel; B.Cancel := True;
    F.UpdatePreview(nil); Result := F.ShowModal=mrOK; if Result then Tracks := F.Proposed;
  finally F.Free; end;
end;
procedure TAudioDialog.Tick(Sender: TObject);
begin
  if Job.Done then begin Timer.Enabled := False; Job.WaitFor;
    if Job.Cancelled then ModalResult := mrCancel
    else if Job.ErrorText<>'' then begin Status.Caption := Job.ErrorText; Stop.Caption := 'Fechar'; Stop.Enabled := True; end
    else ModalResult := mrOK;
  end;
end;
procedure TAudioDialog.Cancel(Sender: TObject);
begin
  if Job.Done then ModalResult := mrCancel
  else begin Job.Terminate; Status.Caption := 'Cancelando identificação…'; Stop.Enabled := False; end;
end;
procedure TAudioDialog.Closing(Sender: TObject; var CanClose: Boolean);
begin CanClose := Job.Done; if not CanClose then Cancel(nil); end;
destructor TAudioDialog.Destroy;
begin if Assigned(Timer) then Timer.Enabled := False; if Assigned(Job) then begin Job.Terminate; Job.WaitFor; Job.Free; end; inherited Destroy; end;
function IdentifyAudio(Owner: TComponent; Client: TCatalogClient; const Track: TTrack;
  const P: TPreferences; out Records: TRecordings): Boolean;
var F: TAudioDialog;
begin
  Records := nil; F := TAudioDialog.CreateNew(Owner);
  try
    F.Caption := 'Identificar pelo áudio'; F.SetBounds(0,0,640,210); F.Position := poScreenCenter; F.BorderStyle := bsDialog;
    F.Status := TLabel.Create(F); F.Status.Parent := F; F.Status.SetBounds(20,20,600,110); F.Status.AutoSize := False; F.Status.WordWrap := True;
    F.Status.Caption := 'Analisando o áudio e consultando AcoustID… O MP3 permanece no computador; somente impressão digital e duração são enviadas.';
    F.Stop := TButton.Create(F); F.Stop.Parent := F; F.Stop.SetBounds(20,150,180,32); F.Stop.Caption := 'Cancelar'; F.Stop.OnClick := @F.Cancel;
    F.Job := TAudioIdentityJob.Create(Client,Track.Path,P.FPCalcPath,P.AcoustIDKey,P.Contact);
    F.Timer := TTimer.Create(F); F.Timer.Interval := 100; F.Timer.OnTimer := @F.Tick; F.Timer.Enabled := True;
    F.OnCloseQuery := @F.Closing; F.Job.Start;
    Result := F.ShowModal=mrOK; if Result then Records := F.Job.Records;
  finally F.Free; end;
end;
end.
