(******************************************************************************)
(*                                                                            *)
(* Author      : Uwe Schächterle (Corpsman)                                   *)
(*                                                                            *)
(* This file is part of CodeCoverrer                                          *)
(*                                                                            *)
(*  See the file license.md, located under:                                   *)
(*  https://github.com/PascalCorpsman/Software_Licenses/blob/main/license.md  *)
(*  for details about the license.                                            *)
(*                                                                            *)
(*               It is not allowed to change or remove this text from any     *)
(*               source file of the project.                                  *)
(*                                                                            *)
(******************************************************************************)
Unit ucodecoverer;

{$MODE objfpc}{$H+}

Interface

Uses
  Classes, SysUtils, udomxml;

Type
  TCoverageAction = (caAddMeasurement, caDeleteMeasurement, caDeleteOldMeasurement);

  TCodeCoverer = Class
  private
    Function ActiveProjectFiles(Const AProjectFile: String): TStringList;
    Function ValidateFilesToProcess(AFilesToProcess: TStringList): Boolean;
    Function LoadSource(Const AFileName: String): String;
    Procedure SaveSource(Const AFileName, ASource: String);
    Procedure CheckUnitPath(Const AProjectFile: String; Const AFilesToProcess: TStringList);
    Function AddCoverageMeasurement(Const AProjectFile: String;
      Const AFilesToProcess: TStringList): Boolean;
    Function DelCoverageMeasurement(Const AFilesToProcess: TStringList;
      AOldMeasurement: Boolean): Boolean;
  public
    Function Execute(Const AProjectFile: String; AAction: TCoverageAction): Boolean;
  End;

Implementation

Uses
{$IFDEF Windows}
  Windows,
{$ENDIF}
{$IFDEF Unix}
  BaseUnix,
{$ENDIF}
  LazFileUtils, uprojectsettings, umeasurecode;

Function CountText(ACount: Integer; Const AName: String): String;
Begin
  Result := IntToStr(ACount) + ' ' + AName;
  If ACount <> 1 Then Result := Result + 's';
End;

// The units of the coverer itself can not be measured

Function IsCovererUnit(Const AFileName: String): Boolean;
Begin
  Result := SameText(ExtractFileName(AFileName), 'ucoverer.pas') Or
    SameText(ExtractFileName(AFileName), 'uprojectsettings.pas');
End;

Function IsProgramFile(Const AFileName: String): Boolean;
Begin
  Result := SameText(ExtractFileExt(AFileName), '.lpr') Or
    SameText(ExtractFileExt(AFileName), '.dpr');
End;

Function TCodeCoverer.ActiveProjectFiles(Const AProjectFile: String): TStringList;
Var
  Parser: TDomXML;
  UnitNode: TDomNode;
  Siblings: TDomNode;
  FileNode: TDomNode;
  PartOfNode: TDomNode;
  VersionNode: TDomNode;
  ProjectPath: String;
  FileValue: String;
  ResolvedFileName: String;
  LpiVersion: Integer;
  IsPartOfProject: Boolean;

  Function NormalizePathDelims(Const APath: String): String;
  Begin
{$IFDEF Unix}
    Result := StringReplace(APath, '\', PathDelim, [rfReplaceAll]);
{$ELSE}
    Result := StringReplace(APath, '/', PathDelim, [rfReplaceAll]);
{$ENDIF}
  End;

  Function ResolveLpiFileName(Const ARelativeOrAbsolutePath, ABasePath: String): String;
  Var
    LPath: String;
  Begin
    LPath := NormalizePathDelims(ARelativeOrAbsolutePath);

    If ExtractFileDrive(LPath) <> '' Then
      Result := ExpandFileName(LPath)
    Else If (LPath <> '') And (LPath[1] = PathDelim) Then
      Result := ExpandFileName(LPath)
    Else
      Result := ExpandFileName(ABasePath + LPath);
  End;

  Function IsRelevantSourceFile(Const AFileName: String): Boolean;
  Var
    Ext: String;
  Begin
    Ext := LowerCase(ExtractFileExt(AFileName));
    Result := (Ext = '.pas') Or (Ext = '.pp') Or IsProgramFile(AFileName);
  End;
Begin
  Result := TStringList.Create;
  Parser := TDomXML.Create;
  Try
    If Not Parser.LoadFromFile(AProjectFile) Then
      Exit;

    VersionNode := Parser.DocumentElement.FindNode('Version', False);
    If (Not Assigned(VersionNode)) Or (VersionNode.AttributeCount = 0) Then
      Exit;

    LpiVersion := StrToIntDef(VersionNode.AttributeValue['Value'], -1);
    If LpiVersion = -1 Then
      Exit;

    UnitNode := Parser.DocumentElement.FindNode('units', False);
    If Not Assigned(UnitNode) Then
      Exit;

    ProjectPath := IncludeTrailingPathDelimiter(ExtractFileDir(AProjectFile));
    Siblings := UnitNode.FirstChild;
    While Assigned(Siblings) Do Begin
      FileNode := Siblings.FindNode('Filename', False);
      If Assigned(FileNode) Then Begin
        FileValue := FileNode.AttributeValue['Value'];
        ResolvedFileName := ResolveLpiFileName(FileValue, ProjectPath);
        If Not FileExists(ResolvedFileName) Then
          ResolvedFileName := IncludeTrailingPathDelimiter(ExtractFilePath(AProjectFile)) +
            ExtractFileName(ResolvedFileName);

        If IsRelevantSourceFile(ResolvedFileName) Then Begin
          IsPartOfProject := False;
          PartOfNode := Siblings.FindNode('IsPartOfProject', False);
          If Assigned(PartOfNode) Then Begin
            If LowerCase(PartOfNode.AttributeValue['Value']) = 'true' Then
              IsPartOfProject := True;
          End
          Else Begin
            // Ab lpi version 13 bedeutet fehlendes IsPartOfProject = true.
            If LpiVersion >= 13 Then
              IsPartOfProject := True;
          End;

          If IsPartOfProject Then Begin
            If Result.IndexOf(ResolvedFileName) = -1 Then
              Result.Add(ResolvedFileName);
          End;
        End;
      End;

      Siblings := UnitNode.NextSibling;
    End;
  Finally
    Parser.Free;
  End;
End;

Function TCodeCoverer.ValidateFilesToProcess(AFilesToProcess: TStringList): Boolean;
Var
  i: Integer;
Begin
  Result := False;

  If Not Assigned(AFilesToProcess) Then Begin
    WriteLn('Error: no file list given.');
    Exit;
  End;

  If AFilesToProcess.Count = 0 Then Begin
    WriteLn('Error: no active project files found.');
    Exit;
  End;

  For i := AFilesToProcess.Count - 1 Downto 0 Do Begin
    If Not FileExists(AFilesToProcess[i]) Then Begin
      WriteLn('Warning: source file not found: ', AFilesToProcess[i]);
      AFilesToProcess.Delete(i);
    End;
  End;

  If AFilesToProcess.Count = 0 Then Begin
    WriteLn('Error: no existing source files left after validation.');
    Exit;
  End;

  Result := True;
End;

Function TCodeCoverer.LoadSource(Const AFileName: String): String;
Var
  Stream: TFileStream;
Begin
  Result := '';
  Stream := TFileStream.Create(AFileName, fmOpenRead Or fmShareDenyNone);
  Try
    SetLength(Result, Stream.Size);
    If Result <> '' Then
      Stream.ReadBuffer(Result[1], Length(Result));
  Finally
    Stream.Free;
  End;
End;

(*
 * Writes a new file and exchanges it with the old one afterwards. By this the
 * source is always complete, even if the application is interrupted while writing
 * or the disk is full.
 *)

Procedure TCodeCoverer.SaveSource(Const AFileName, ASource: String);
Var
  Stream: TFileStream;
  FileName, TempName: String;
  Exchanged: Boolean;
{$IFDEF Unix}
  Info: stat;
{$ENDIF}
Begin
  FileName := ReadAllLinks(AFileName, False); // Do not replace a symlink by a file
  If FileName = '' Then FileName := AFileName;
  TempName := FileName + '.cctmp';
  Try
    Stream := TFileStream.Create(TempName, fmCreate);
    Try
      If ASource <> '' Then
        Stream.WriteBuffer(ASource[1], Length(ASource));
      FileFlush(Stream.Handle);
    Finally
      Stream.Free;
    End;
{$IFDEF Windows}
    Exchanged := MoveFileExW(PWideChar(UTF8Decode(TempName)), PWideChar(UTF8Decode(FileName)),
      MOVEFILE_REPLACE_EXISTING);
{$ELSE}
{$IFDEF Unix}
    If fpStat(FileName, Info) = 0 Then
      fpChmod(TempName, Info.st_mode And &7777);
{$ENDIF}
    Exchanged := RenameFile(TempName, FileName);
{$ENDIF}
    If Not Exchanged Then
      Raise EInOutError.Create('could not write ' + FileName);
  Except
    SysUtils.DeleteFile(TempName);
    Raise;
  End;
End;

(*
 * The most common reason why a measured project does not compile: it does not
 * know where to find ucoverer.pas
 *)

Procedure TCodeCoverer.CheckUnitPath(Const AProjectFile: String;
  Const AFilesToProcess: TStringList);
Var
  Parser: TDomXML;
  Node: TDomNode;
  Paths: TStringList;
  i: Integer;
  Path: String;
Begin
  For i := 0 To AFilesToProcess.Count - 1 Do
    If SameText(ExtractFileName(AFilesToProcess[i]), 'ucoverer.pas') Then Exit;
  If FileExists(ExtractFilePath(AProjectFile) + 'ucoverer.pas') Then Exit;

  Parser := TDomXML.Create;
  Paths := TStringList.Create;
  Try
    If Not Parser.LoadFromFile(AProjectFile) Then Exit;
    // Build modes have their own paths, the one of the default mode is the last one
    Node := Parser.DocumentElement.FindPath('CONFIG.CompilerOptions.SearchPaths.OtherUnitFiles');
    Paths.StrictDelimiter := True;
    Paths.Delimiter := ';';
    If Assigned(Node) Then
      Paths.DelimitedText := Node.AttributeValue['Value'];
    For i := 0 To Paths.Count - 1 Do Begin
      Path := Trim(StringReplace(Paths[i], '\', '/', [rfReplaceAll]));
      If Path = '' Then Continue;
      If Pos('$', Path) <> 0 Then Exit; // Macros are only known by Lazarus
      If Not FilenameIsAbsolute(Path) Then
        Path := ExtractFilePath(AProjectFile) + Path;
      If FileExists(IncludeTrailingPathDelimiter(Path) + 'ucoverer.pas') Then Exit;
    End;
  Finally
    Paths.Free;
    Parser.Free;
  End;
  WriteLn('Hint: ucoverer.pas was not found in the search paths of the project. Add the folder "lib" of');
  WriteLn('      CodeCoverrer to: Project options -> Compiler options -> Paths -> Other unit files');
End;

Function TCodeCoverer.AddCoverageMeasurement(Const AProjectFile: String;
  Const AFilesToProcess: TStringList): Boolean;
Var
  i, j: Integer;
  Removed, Damaged: Integer;
  CurrentFile, Original, Source: String;
  aUnitName: String;
  NewSources: TStringList; // Filename, String in SourceTexts
  SourceTexts: Array Of String;
  MethodNames: TStringList;
  Coverer: TMeasureCode;
  ProjectSettings: TProjectSettings;
  ProjectSettingsFile: String;
  HasProgram: Boolean;
  MeasuredFiles: Integer;
Begin
  Result := False;
  ProjectSettingsFile := ChangeFileExt(AProjectFile, '.ccv');
  HasProgram := False;
  MeasuredFiles := 0;
  SourceTexts := Nil;
  ProjectSettings := TProjectSettings.Create;
  Coverer := TMeasureCode.Create;
  NewSources := TStringList.Create;
  MethodNames := TStringList.Create;
  Try
    // 1. Create all new sources, nothing is written until everything is known to be ok.
    For i := 0 To AFilesToProcess.Count - 1 Do Begin
      CurrentFile := AFilesToProcess[i];
      If IsCovererUnit(CurrentFile) Then
        Continue;

      Original := LoadSource(CurrentFile);
      If CountOldMeasuring(Original) > 0 Then Begin
        WriteLn('Error: ', CurrentFile);
        WriteLn('  contains measuring code of CodeCoverrer 0.01, remove it with the action "delold" first.');
        Exit;
      End;

      Source := RemoveMeasuring(Original, Removed, Damaged);
      If Damaged > 0 Then Begin
        WriteLn('Error: ', CurrentFile);
        WriteLn('  contains damaged measuring code, please search for ', MARK_START, ' or ', MARK_END, ' and remove it by hand.');
        Exit;
      End;

      aUnitName := ExtractFileNameOnly(CurrentFile);
      MethodNames.Clear;
      Source := Coverer.AddMeasuring(Source, aUnitName, ProjectSettingsFile, MethodNames);
      If Coverer.Error <> '' Then Begin
        If IsProgramFile(CurrentFile) Then Begin
          WriteLn('Error: ', CurrentFile);
          WriteLn('  could not add the measuring code: ', Coverer.Error);
          Exit;
        End;
        WriteLn('  ', ExtractFileName(CurrentFile), ': NOT measured, ', Coverer.Error);
      End
      Else Begin
        WriteLn('  ', ExtractFileName(CurrentFile), ': ', CountText(Coverer.MethodCount, 'method'));
        If Coverer.MethodCount > 0 Then Inc(MeasuredFiles);
      End;
      For j := 0 To Coverer.Skipped.Count - 1 Do
        WriteLn('    not measured: ', Coverer.Skipped[j]);
      For j := 0 To MethodNames.Count - 1 Do
        ProjectSettings.AddKnownMethod(aUnitName, MethodNames[j]);
      If IsProgramFile(CurrentFile) Then
        HasProgram := True;

      If Source <> Original Then Begin
        If Not FileIsWritable(CurrentFile) Then Begin
          WriteLn('Error: file is write protected: ', CurrentFile);
          Exit;
        End;
        NewSources.Add(CurrentFile);
        SetLength(SourceTexts, NewSources.Count);
        SourceTexts[NewSources.Count - 1] := Source;
      End;
    End;

    If ProjectSettings.GetMethodCount = 0 Then Begin
      WriteLn('Error: no methods found that could be measured.');
      Exit;
    End;

    // 2. Write
    ProjectSettings.SaveToFile(ProjectSettingsFile);
    For i := 0 To NewSources.Count - 1 Do
      SaveSource(NewSources[i], SourceTexts[i]);

    WriteLn('Measuring ', CountText(ProjectSettings.GetMethodCount, 'method'), ' in ', CountText(MeasuredFiles, 'file'), '.');
    WriteLn('Recording: ', ProjectSettingsFile);
    If Not HasProgram Then
      WriteLn('Hint: the project has no .lpr file, call InitProject of the unit ucoverer by yourself.');
    CheckUnitPath(AProjectFile, AFilesToProcess);
    WriteLn('Next: compile and run the project, then open the recording with CCV_Visualizer.');
    WriteLn('      The action "del" restores the sources.');
    Result := True;
  Finally
    MethodNames.Free;
    NewSources.Free;
    Coverer.Free;
    ProjectSettings.Free;
  End;
End;

Function TCodeCoverer.DelCoverageMeasurement(Const AFilesToProcess: TStringList;
  AOldMeasurement: Boolean): Boolean;
Var
  i: Integer;
  Removed, Damaged: Integer;
  RestoredCount: Integer;
  CurrentFile, Original, Source: String;
Begin
  Result := True;
  RestoredCount := 0;
  For i := 0 To AFilesToProcess.Count - 1 Do Begin
    CurrentFile := AFilesToProcess[i];
    If IsCovererUnit(CurrentFile) Then
      Continue;

    Original := LoadSource(CurrentFile);
    Source := RemoveMeasuring(Original, Removed, Damaged);
    If Damaged > 0 Then Begin
      WriteLn('  Warning: ', CurrentFile);
      WriteLn('    contains damaged measuring code, please search for ', MARK_START, ' or ', MARK_END, ' and remove it by hand.');
      Result := False;
    End;
    If AOldMeasurement Then
      Source := RemoveOldMeasuring(Source, Removed)
    Else If CountOldMeasuring(Source) > 0 Then Begin
      WriteLn('  Warning: ', CurrentFile);
      WriteLn('    contains measuring code of CodeCoverrer 0.01, use the action "delold" to remove it.');
      Result := False;
    End;

    If Source <> Original Then Begin
      SaveSource(CurrentFile, Source);
      If Damaged > 0 Then
        WriteLn('  ', ExtractFileName(CurrentFile), ': restored, except of the damaged part')
      Else
        WriteLn('  ', ExtractFileName(CurrentFile), ': restored');
      Inc(RestoredCount);
    End;
  End;

  If (RestoredCount = 0) And Result Then
    WriteLn('Nothing to remove, the sources contain no measuring code.');
  If RestoredCount > 0 Then
    WriteLn('Removed the measuring code from ', CountText(RestoredCount, 'file'), '.');
End;

Function TCodeCoverer.Execute(Const AProjectFile: String; AAction: TCoverageAction): Boolean;
Var
  FilesToProcess: TStringList;
  ProjectFile: String;
Begin
  Result := False;
  ProjectFile := ExpandFileName(AProjectFile);
  FilesToProcess := ActiveProjectFiles(ProjectFile);
  Try
    WriteLn('CodeCoverrer: ', ProjectFile);
    If Not ValidateFilesToProcess(FilesToProcess) Then
      Exit;

    Try
      Case AAction Of
        caAddMeasurement:
          Result := AddCoverageMeasurement(ProjectFile, FilesToProcess);
        caDeleteMeasurement, caDeleteOldMeasurement:
          Result := DelCoverageMeasurement(FilesToProcess, AAction = caDeleteOldMeasurement);
      End;
    Except
      On E: Exception Do
        WriteLn('Error: ', E.Message);
    End;
  Finally
    FilesToProcess.Free;
  End;
End;

End.

