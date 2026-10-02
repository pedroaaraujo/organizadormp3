program cover_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, FPImage, FPWritePNG, FPReadJPEG,
  CoverProcessor, CoverValidation, FileSafety, LibraryCore, LibraryOperations, TagWriter;
var Root, Description, Manifest, BeforeHash, RawAudio: string; PNG, JPEG, OldCover, BackCover, Tag, BackFrame: RawByteString;
    Checks: Integer; Tracks: TTracks; Op: TLibraryOperation; Input: TMemoryStream;
    Image: TFPMemoryImage; Reader: TFPReaderJPEG; C: TFPColor;
procedure Check(OK: Boolean; const Message: string);
begin Inc(Checks); if not OK then raise Exception.Create(Message); end;
function Bytes(const Path: string): RawByteString;
var F: TFileStream;
begin F := TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite); try SetLength(Result,F.Size); if F.Size>0 then F.ReadBuffer(Result[1],F.Size); finally F.Free; end; end;
procedure Save(const Path: string; const Data: RawByteString);
var F: TFileStream;
begin F := TFileStream.Create(Path,fmCreate); try if Data<>'' then F.WriteBuffer(Data[1],Length(Data)); finally F.Free; end; end;
procedure Clean(const Folder: string);
var R: TSearchRec; P: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Folder)+'*',faAnyFile,R)<>0 then Exit;
  try repeat
    if (R.Name='.') or (R.Name='..') then Continue; P := IncludeTrailingPathDelimiter(Folder)+R.Name;
    if (R.Attr and faDirectory)<>0 then begin Clean(P); RemoveDir(P); end else DeleteFile(P);
  until FindNext(R)<>0; finally FindClose(R); end;
end;
function MakePNG(W,H: Integer; const Color: TFPColor): RawByteString;
var Img: TFPMemoryImage; Writer: TFPWriterPNG; S: TMemoryStream; X,Y: Integer;
begin
  Img := TFPMemoryImage.Create(W,H); Writer := TFPWriterPNG.Create; S := TMemoryStream.Create;
  try
    Writer.UseAlpha := True;
    for Y := 0 to H-1 do for X := 0 to W-1 do Img.Colors[X,Y] := Color;
    Img.SaveToStream(S,Writer); SetLength(Result,S.Size); S.Position := 0; S.ReadBuffer(Result[1],S.Size);
  finally S.Free; Writer.Free; Img.Free; end;
end;
procedure DecodeJPEG(const Data: RawByteString);
begin
  Input.Clear; Input.WriteBuffer(Data[1],Length(Data)); Input.Position := 0;
  Image.LoadFromStream(Input,Reader);
end;
function SyncSize(N: Integer): RawByteString;
var I: Integer;
begin SetLength(Result,4); for I := 4 downto 1 do begin Result[I] := Chr(N and 127); N := N shr 7; end; end;
function APIC(const Data: RawByteString; Kind: Char): RawByteString;
var Payload: RawByteString;
begin Payload := #0+'image/jpeg'+#0+Kind+'cover'+#0+Data; Result := 'APIC'+SyncSize(Length(Payload))+#0#0+Payload; end;
begin
  Input := TMemoryStream.Create; Image := TFPMemoryImage.Create(0,0); Reader := TFPReaderJPEG.Create;
  Root := GetTempFileName(GetTempDir,'cover'); DeleteFile(Root); CreateDir(Root); Root := IncludeTrailingPathDelimiter(Root);
  try
    if ParamCount>0 then RawAudio := Bytes(ParamStr(1)) else RawAudio := Bytes('tests/fixtures/silence.mp3');
    C := colRed; PNG := MakePNG(1200,800,C); JPEG := NormalizeCover(PNG,Description); DecodeJPEG(JPEG);
    Check(Copy(JPEG,1,2)=#$FF#$D8,'normalizar para JPEG');
    Check((Image.Width=600) and (Image.Height=400),'reduzir sem alterar proporção');
    Check(Pos('600',Description)>0,'descrição de dimensões');
    Check(ValidCoverThumbnail(JPEG,600),'JPEG resultante dentro do limite');
    Check(Image.Colors[100,100].Red>60000,'cor preservada');
    OldCover := NormalizeCover(MakePNG(80,40,colBlue),Description); DecodeJPEG(OldCover);
    Check((Image.Width=80) and (Image.Height=40),'não ampliar imagem pequena');
    C := colRed; C.Alpha := 0; PNG := NormalizeCover(MakePNG(2,2,C),Description); DecodeJPEG(PNG);
    Check((Image.Colors[0,0].Red>64000) and (Image.Colors[0,0].Blue>64000),'transparência sobre branco');
    try NormalizeCover('arquivo inválido',Description); Check(False,'imagem inválida'); except on E: Exception do Check(Pos('JPEG',E.Message)>0,'rejeitar arquivo não-imagem'); end;
    Save(Root+'local.png',MakePNG(80,40,colBlue));
    Check(LoadCoverFile(Root+'local.png',Description)=OldCover,'importação local usa padronização');
    BackCover := NormalizeCover(MakePNG(32,32,colGreen),Description); BackFrame := APIC(BackCover,#4);
    Tag := APIC(OldCover,#3)+BackFrame;
    SetLength(Tracks,1); Tracks[0].Path := Root+'music.mp3';
    Save(Tracks[0].Path,'ID3'+#4#0#0+SyncSize(Length(Tag))+Tag+RawAudio);
    Tracks[0].SourceHash := FileDigest(Tracks[0].Path); BeforeHash := Tracks[0].SourceHash;
    ReadTags(Tracks[0]); Suggest(Tracks[0]); Tracks[0].Selected := True; Tracks[0].ProposedCoverData := JPEG;
    Check(ReadFrontCover(Tracks[0].Path)=OldCover,'ler capa frontal existente');
    Op := TLibraryOperation.CreatePlan(Tracks,Root,'{titulo}',[tfCover],False);
    try Op.Apply; Manifest := Op.Manifest; Check(Op.Items[0].State='applied','incorporar capa padronizada: '+Op.Summary); finally Op.Free; end;
    Check(ReadFrontCover(Tracks[0].Path)=JPEG,'releitura confirma bytes da capa nova');
    Check(Pos(BackFrame,Bytes(Tracks[0].Path))>0,'preservar contracapa byte a byte');
    Check(Pos(APIC(OldCover,#3),Bytes(Tracks[0].Path))=0,'remover capa frontal anterior');
    Tag := Bytes(Tracks[0].Path);
    Check(Copy(Tag,AudioStart(Tracks[0].Path)+1,MaxInt)=RawAudio,'áudio preservado após incorporar capa');
    if ParamCount>1 then CopyExclusive(Tracks[0].Path,ParamStr(2));
    Op := TLibraryOperation.Load(Manifest);
    try Op.Undo; Check(Op.Items[0].State='restored','desfazer substituição da capa'); finally Op.Free; end;
    Check(FileDigest(Tracks[0].Path)=BeforeHash,'restaurar arquivo completo e capa original');
    Check(ReadFrontCover(Tracks[0].Path)=OldCover,'capa original recuperada');
    Tracks[0].SourceHash := FileDigest(Tracks[0].Path); Tracks[0].ProposedCoverData := JPEG; Tracks[0].SuggestedTitle := '';
    Op := TLibraryOperation.CreatePlan(Tracks,Root,'{titulo}',[tfTitle],False);
    try Op.Apply; Check(Op.Items[0].State='unchanged','capa desmarcada não é aplicada'); finally Op.Free; end;
    Check(ReadFrontCover(Tracks[0].Path)=OldCover,'preservar capa desmarcada');
    Tracks[0].ProposedCoverData := 'JPEG inválido';
    Op := TLibraryOperation.CreatePlan(Tracks,Root,'{titulo}',[tfCover],False);
    try Op.Apply; Check(Op.Items[0].State='failed','bloquear proposta de capa inválida'); finally Op.Free; end;
    Check(FileDigest(Tracks[0].Path)=BeforeHash,'proposta inválida não modifica original');
    WriteLn(Checks,' verificações de capas passaram.');
  finally Reader.Free; Image.Free; Input.Free; Clean(Root); RemoveDir(Root); end;
end.
