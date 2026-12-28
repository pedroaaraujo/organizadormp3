unit PreferencesForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Dialogs,
  Clipbrd, ReviewSession;

type
  TPreferencesForm = class(TForm)
    pcPrefs: TPageControl;
    tsGeneral: TTabSheet;
    lblNameTemplate: TLabel;
    cbNameTemplate: TComboBox;
    lblNameHint: TLabel;
    chkOrganizeFolders: TCheckBox;
    lblFolderTemplate: TLabel;
    cbFolderTemplate: TComboBox;
    lblFolderHint: TLabel;
    lblDeviceProfile: TLabel;
    cbDeviceProfile: TComboBox;
    lblSessionInfo: TLabel;
    edtSessionPath: TEdit;
    lblPrivacy: TLabel;
    tsOnline: TTabSheet;
    lblContact: TLabel;
    edtContact: TEdit;
    lblAcoustID: TLabel;
    edtAcoustIDKey: TEdit;
    chkShowKey: TCheckBox;
    lblFPCalc: TLabel;
    edtFPCalcPath: TEdit;
    btnBrowseFPCalc: TButton;
    lblRetry: TLabel;
    cbRetry: TComboBox;
    lblOnlineNote: TLabel;
    tsNetwork: TTabSheet;
    lblProxyHost: TLabel;
    edtProxyHost: TEdit;
    lblProxyPort: TLabel;
    edtProxyPort: TEdit;
    lblProxyNote: TLabel;
    tsMCP: TTabSheet;
    lblMcpIntro: TLabel;
    lblMcpBin: TLabel;
    edtMcpPath: TEdit;
    lblMcpJson: TLabel;
    memMcpConfig: TMemo;
    btnCopyMcp: TButton;
    lblMcpCopied: TLabel;
    pnlButtons: TPanel;
    btnSave: TButton;
    btnCancel: TButton;
    procedure chkShowKeyChange(Sender: TObject);
    procedure btnBrowseFPCalcClick(Sender: TObject);
    procedure btnCopyMcpClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
  private
    FPrefs: TPreferences;
    function DetectMcpExecutable: string;
    procedure LoadFromPrefs(const P: TPreferences);
  public
    function EditPrefs(var P: TPreferences; OpenMcpTab: Boolean = False): Boolean;
  end;

implementation

{$R *.lfm}

uses
  fpjson, LibraryCore, CatalogClient, LibraryReview, HTTPSProxy;

function TPreferencesForm.DetectMcpExecutable: string;
var
  ExeDir, Candidate: string;
begin
  ExeDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  Candidate := ExeDir + 'organizador_mp3_mcp'
    {$IFDEF WINDOWS} + '.exe'{$ENDIF};
  if FileExists(Candidate) then
    Exit(ExpandFileName(Candidate));
  Candidate := ExpandFileName(ExeDir + '..' + PathDelim + 'bin' + PathDelim + 'organizador_mp3_mcp'
    {$IFDEF WINDOWS} + '.exe'{$ENDIF});
  Result := Candidate;
end;

procedure TPreferencesForm.LoadFromPrefs(const P: TPreferences);
var
  McpBin, SessPath: string;
  RootObj, ServersObj, ServerObj: TJSONObject;
  ArgsArr: TJSONArray;
begin
  FPrefs := P;
  if P.NameTemplate <> '' then
    cbNameTemplate.Text := P.NameTemplate
  else
    cbNameTemplate.Text := DefaultTemplate;

  chkOrganizeFolders.Checked := P.OrganizeFolders;
  if P.FolderTemplate <> '' then
    cbFolderTemplate.Text := P.FolderTemplate
  else
    cbFolderTemplate.Text := DefaultFolderTemplate;
  if P.DeviceProfile = dpSnowSkyEchoMini then
    cbDeviceProfile.ItemIndex := 1
  else
    cbDeviceProfile.ItemIndex := 0;

  SessPath := SessionPath;
  edtSessionPath.Text := SessPath;

  edtContact.Text := P.Contact;
  edtAcoustIDKey.Text := P.AcoustIDKey;
  edtFPCalcPath.Text := P.FPCalcPath;
  if (P.RetryCount >= 0) and (P.RetryCount <= 2) then
    cbRetry.ItemIndex := P.RetryCount
  else
    cbRetry.ItemIndex := 1;

  edtProxyHost.Text := P.ProxyHost;
  if (P.ProxyPort >= 1) and (P.ProxyPort <= 65535) then
    edtProxyPort.Text := IntToStr(P.ProxyPort)
  else
    edtProxyPort.Text := '8080';

  McpBin := DetectMcpExecutable;
  edtMcpPath.Text := McpBin;
  lblMcpCopied.Caption := '';

  RootObj := TJSONObject.Create;
  try
    ServersObj := TJSONObject.Create;
    RootObj.Add('mcpServers', ServersObj);
    ServerObj := TJSONObject.Create;
    ServersObj.Add('organizador-mp3', ServerObj);
    ServerObj.Add('command', McpBin);
    ArgsArr := TJSONArray.Create;
    ArgsArr.Add('--session');
    ArgsArr.Add(SessPath);
    ServerObj.Add('args', ArgsArr);
    memMcpConfig.Lines.Text := RootObj.FormatJSON([], 2);
  finally
    RootObj.Free;
  end;
end;

procedure TPreferencesForm.chkShowKeyChange(Sender: TObject);
begin
  if chkShowKey.Checked then
    edtAcoustIDKey.PasswordChar := #0
  else
    edtAcoustIDKey.PasswordChar := '*';
end;

procedure TPreferencesForm.btnBrowseFPCalcClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := 'Localizar executável fpcalc (Chromaprint)';
    if Dlg.Execute then
      edtFPCalcPath.Text := Dlg.FileName;
  finally
    Dlg.Free;
  end;
end;

procedure TPreferencesForm.btnCopyMcpClick(Sender: TObject);
begin
  Clipboard.AsText := memMcpConfig.Lines.Text;
  lblMcpCopied.Caption := 'Copiado para a área de transferência!';
end;

procedure TPreferencesForm.btnSaveClick(Sender: TObject);
var
  Err, CleanContact, CleanProxy, CleanFolder: string;
  Port: Integer;
begin
  Err := ValidateTemplate(cbNameTemplate.Text);
  if Err <> '' then
  begin
    pcPrefs.ActivePage := tsGeneral;
    ShowMessage(Err);
    Exit;
  end;

  CleanFolder := Trim(cbFolderTemplate.Text);
  if CleanFolder <> '' then
  begin
    Err := ValidateFolderTemplate(CleanFolder);
    if Err <> '' then
    begin
      pcPrefs.ActivePage := tsGeneral;
      ShowMessage(Err);
      Exit;
    end;
  end;

  CleanContact := Trim(edtContact.Text);
  if (CleanContact <> '') and not ValidContact(CleanContact) then
  begin
    pcPrefs.ActivePage := tsOnline;
    ShowMessage('Informe um e-mail ou endereço HTTPS válido.');
    Exit;
  end;

  CleanProxy := Trim(edtProxyHost.Text);
  Port := StrToIntDef(Trim(edtProxyPort.Text), 0);
  if not ValidProxyHost(CleanProxy) or (Port < 1) or (Port > 65535) then
  begin
    pcPrefs.ActivePage := tsNetwork;
    ShowMessage('Confira o servidor proxy (sem http://) e a porta entre 1 e 65535.');
    Exit;
  end;

  FPrefs.NameTemplate := Trim(cbNameTemplate.Text);
  FPrefs.FolderTemplate := CleanFolder;
  FPrefs.OrganizeFolders := chkOrganizeFolders.Checked and (CleanFolder <> '');
  if cbDeviceProfile.ItemIndex = 1 then
    FPrefs.DeviceProfile := dpSnowSkyEchoMini
  else
    FPrefs.DeviceProfile := dpStandard;
  FPrefs.Contact := CleanContact;
  FPrefs.AcoustIDKey := Trim(edtAcoustIDKey.Text);
  FPrefs.FPCalcPath := Trim(edtFPCalcPath.Text);
  FPrefs.RetryCount := cbRetry.ItemIndex;
  FPrefs.ProxyHost := CleanProxy;
  FPrefs.ProxyPort := Port;
  ModalResult := mrOK;
end;

function TPreferencesForm.EditPrefs(var P: TPreferences; OpenMcpTab: Boolean = False): Boolean;
begin
  LoadFromPrefs(P);
  if OpenMcpTab then
    pcPrefs.ActivePage := tsMCP
  else
    pcPrefs.ActivePage := tsGeneral;
  Result := ShowModal = mrOK;
  if Result then
    P := FPrefs;
end;

end.
