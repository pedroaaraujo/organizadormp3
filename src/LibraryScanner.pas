unit LibraryScanner;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore;

type
  TLibraryScanner = class(TThread)
  private
    FRoot: string;
    FDone: LongInt;
    FFound: LongInt;
    FCount: Integer;
    procedure Scan(const Folder: string);
    function Stopped: Boolean;
  protected
    procedure Execute; override;
    procedure DoTerminate; override;
  public
    Tracks: TTracks;
    ScanError: string;
    Warnings: TStringList;
    constructor Create(const Root: string);
    destructor Destroy; override;
    function Done: Boolean;
    function Found: Integer;
  end;

implementation

uses
  FileSafety;

constructor TLibraryScanner.Create(const Root: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FRoot := Root;
  Warnings := TStringList.Create;
end;

destructor TLibraryScanner.Destroy;
begin
  Warnings.Free;
  inherited Destroy;
end;

function TLibraryScanner.Done: Boolean;
begin
  Result := InterlockedCompareExchange(FDone, 0, 0) = 1;
end;

function TLibraryScanner.Stopped: Boolean;
begin
  Result := Terminated;
end;

function TLibraryScanner.Found: Integer;
begin
  Result := InterlockedCompareExchange(FFound, 0, 0);
end;

procedure TLibraryScanner.Scan(const Folder: string);
var
  Rec: TSearchRec;
  Path: string;
  T: TTrack;
  SearchResult: Integer;
begin
  if Terminated then
    Exit;

  SearchResult := FindFirst(IncludeTrailingPathDelimiter(Folder) + '*', faAnyFile, Rec);
  if SearchResult <> 0 then
  begin
    Warnings.Add('Não foi possível enumerar (ou pasta vazia): ' + Folder);
    Exit;
  end;

  try
    repeat
      if Terminated then
        Exit;

      if (Rec.Name = '.') or (Rec.Name = '..') or
         (Rec.Name = '.organizador-mp3') or
         ((Rec.Attr and faSymLink) <> 0) then
        Continue;

      Path := IncludeTrailingPathDelimiter(Folder) + Rec.Name;
      if (Rec.Attr and faDirectory) <> 0 then
        Scan(Path)
      else if SameText(ExtractFileExt(Rec.Name), '.mp3') then
      begin
        T := Default(TTrack);
        T.Path := Path;
        try
          T.SourceHash := FileDigest(T.Path, @Stopped);
          ReadTags(T);
          if FileDigest(T.Path, @Stopped) <> T.SourceHash then
            raise Exception.Create('Arquivo mudou durante a análise.');
        except
          on E: EOperationCancelled do
            Exit;
          on E: Exception do
          begin
            T.SourceHash := '';
            T.Note := 'Falha na leitura: ' + E.Message;
          end;
        end;

        Suggest(T);
        T.Selected := True;
        if FCount = Length(Tracks) then
          SetLength(Tracks, FCount * 2 + 256);
        Tracks[FCount] := T;
        Inc(FCount);
        InterlockedExchange(FFound, FCount);
      end;
    until FindNext(Rec) <> 0;
  finally
    FindClose(Rec);
  end;
end;

procedure TLibraryScanner.Execute;
begin
  try
    try
      if not DirectoryExists(FRoot) then
        raise Exception.Create('Pasta não encontrada: ' + FRoot);
      Scan(FRoot);
    except
      on E: Exception do
        ScanError := E.Message;
    end;
  finally
    SetLength(Tracks, FCount);
  end;
end;

procedure TLibraryScanner.DoTerminate;
begin
  { The RTL may skip Execute if cancellation precedes the first run. }
  InterlockedExchange(FDone, 1);
  inherited DoTerminate;
end;

end.
