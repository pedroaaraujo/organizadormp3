program organizador_mp3;
{$mode objfpc}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, MainForm;
begin
  Application.Initialize;
  Application.Title := 'Organizador MP3';
  Application.CreateForm(TLibraryForm, LibraryForm);
  Application.Run;
end.
