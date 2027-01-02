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
Unit ucoverer;

{$MODE objfpc}{$H+}

Interface

Uses
  Classes, SysUtils;

(*
 * Projectsettings = the .ccv file which was created by "CodeCoverrer add"
 * The recording is written by FinalizeProject and once again when the
 * application is closed (if methods were called after FinalizeProject).
 *)
Function InitProject(Const Projectsettings: String): Boolean;
Procedure FinalizeProject();

// WARNING: This function is only meaningful/permitted for unit tests and must
// always be called in the very last test, otherwise the coverage is incorrect.
Function GetLiveCoverage: Single;

Function CurrentProjectsettings: String;

Procedure EnterMethod(Const aUnint, aName: String);
Procedure LeaveMethod(Const aUnint, aName: String);

Implementation

Uses
  uprojectsettings
{$IFDEF Windows}
  , Windows
{$ENDIF}
{$IFDEF Unix}
  , BaseUnix, Unix
{$ENDIF}
  ;

Const
  BLOCKSIZE = 1024;
  (*
   * A method that is called in a loop would fill the memory, so after this
   * number of events only methods that were not called before are recorded.
   *)
  MAX_CALLS = 1000000;

Type
  TCoverer = Class
  private
    FProjectsettings: String;
    FMethodCalls: TMethodCallArray;
    FCallCount: Integer;
    FStartMicroseconds: Int64;
    FThreads: Array Of TThreadID; // FMethodCalls[].Thread = Index of FThreads
    FCalledMethods: TStringList; // Only used if FCallCount >= MAX_CALLS
    FSavedCount: Integer; // Number of events that are already stored in the file, -1 = none
    FFinalized: Boolean;
    Function ThreadIndex: Integer;
    Procedure AddCall(Const aUnit, aName: String; aIsEnter: Boolean);
    Procedure AddCallTruncated(Const aUnit, aName: String);
    Function CurrentMicroseconds: Int64;
    Function ElapsedMicrosecondsSinceInit: Int64;
  public
    Constructor Create;
    Destructor Destroy; override;
    Function InitProject(Const Projectsettings: String): Boolean;
    Procedure FinalizeProject;
    Function GetLiveCoverage: Single;
    Procedure EnterMethod(Const aUnint, aName: String);
    Procedure LeaveMethod(Const aUnint, aName: String); overload;
    Property CurrentProjectsettings: String read FProjectsettings;
  End;

Var
  Coverer: TCoverer = Nil;
  CovererLock: TRTLCriticalSection; // The measured methods can be called by any thread

Constructor TCoverer.Create;
Begin
  Inherited Create;
  FCalledMethods := TStringList.Create;
  FCalledMethods.Sorted := True;
  FSavedCount := -1;
  FStartMicroseconds := CurrentMicroseconds;
  SetLength(FThreads, 1);
  FThreads[0] := GetCurrentThreadId;
End;

Destructor TCoverer.Destroy;
Begin
  FCalledMethods.Free;
  Inherited Destroy;
End;

Function TCoverer.ThreadIndex: Integer;
Var
  ID: TThreadID;
Begin
  ID := GetCurrentThreadId;
  For Result := High(FThreads) Downto 0 Do
    If FThreads[Result] = ID Then Exit;
  Result := Length(FThreads);
  SetLength(FThreads, Result + 1);
  FThreads[Result] := ID;
End;

Procedure TCoverer.AddCall(Const aUnit, aName: String; aIsEnter: Boolean);
Begin
  If FCallCount >= MAX_CALLS Then Begin
    If aIsEnter Then AddCallTruncated(aUnit, aName);
    Exit;
  End;
  If FCallCount >= Length(FMethodCalls) Then
    SetLength(FMethodCalls, Length(FMethodCalls) * 2 + BLOCKSIZE);

  FMethodCalls[FCallCount].UnitName := aUnit;
  FMethodCalls[FCallCount].MethodName := aName;
  FMethodCalls[FCallCount].ElapsedMicroseconds := ElapsedMicrosecondsSinceInit;
  FMethodCalls[FCallCount].IsEnter := aIsEnter;
  FMethodCalls[FCallCount].Thread := ThreadIndex;
  Inc(FCallCount);
End;

Procedure TCoverer.AddCallTruncated(Const aUnit, aName: String);
Var
  i: Integer;
Begin
  If FCalledMethods.Count = 0 Then
    For i := 0 To FCallCount - 1 Do
      FCalledMethods.Add(FMethodCalls[i].UnitName + '.' + FMethodCalls[i].MethodName);
  If FCalledMethods.Find(aUnit + '.' + aName, i) Then Exit;
  FCalledMethods.Add(aUnit + '.' + aName);

  SetLength(FMethodCalls, FCallCount + 2);
  FMethodCalls[FCallCount].UnitName := aUnit;
  FMethodCalls[FCallCount].MethodName := aName;
  FMethodCalls[FCallCount].ElapsedMicroseconds := ElapsedMicrosecondsSinceInit;
  FMethodCalls[FCallCount].IsEnter := True;
  FMethodCalls[FCallCount].Thread := ThreadIndex;
  FMethodCalls[FCallCount + 1] := FMethodCalls[FCallCount];
  FMethodCalls[FCallCount + 1].IsEnter := False;
  Inc(FCallCount, 2);
End;

Function TCoverer.ElapsedMicrosecondsSinceInit: Int64;
Var
  CurrentMicros: Int64;
Begin
  CurrentMicros := CurrentMicroseconds;
  If CurrentMicros >= FStartMicroseconds Then
    Result := CurrentMicros - FStartMicroseconds
  Else
    Result := 0;
End;

Function TCoverer.CurrentMicroseconds: Int64;
Var
{$IFDEF Windows}
  Counter: Int64;
  Frequency: Int64;
{$ENDIF}
{$IFDEF Unix}
  NowTimeVal: TTimeVal;
{$ENDIF}
Begin
{$IFDEF Windows}
  If QueryPerformanceFrequency(Frequency) And (Frequency > 0) And
    QueryPerformanceCounter(Counter) Then Begin
    Result := (Counter * 1000000) Div Frequency;
    Exit;
  End;
{$ENDIF}

{$IFDEF Unix}
  // FPC/Linux-kompatibler Mikrosekunden-Zeitstempel.
  If fpgettimeofday(@NowTimeVal, Nil) = 0 Then Begin
    Result := (Int64(NowTimeVal.tv_sec) * 1000000) +
      Int64(NowTimeVal.tv_usec);
    Exit;
  End;
{$ENDIF}

  // Letzter Fallback mit Millisekundenauflosung.
  Result := Int64(GetTickCount64) * 1000;
End;

Function TCoverer.InitProject(Const Projectsettings: String): Boolean;
Var
  FileName: String;
Begin
  Result := False;
  If Trim(Projectsettings) = '' Then Begin
    If IsConsole Then
      WriteLn('Error: Projectsettings file is empty.');
    Exit;
  End;

  // If the application was copied to somewhere else, search the file by its name
  FileName := ExpandFileName(Projectsettings);
  If Not FileExists(FileName) Then Begin
    If FileExists(ExtractFileName(Projectsettings)) Then
      FileName := ExpandFileName(ExtractFileName(Projectsettings))
    Else If FileExists(ExtractFilePath(ParamStr(0)) + ExtractFileName(Projectsettings)) Then
      FileName := ExtractFilePath(ParamStr(0)) + ExtractFileName(Projectsettings)
    Else If Not DirectoryExists(ExtractFileDir(FileName)) Then
      FileName := ExpandFileName(ExtractFileName(Projectsettings));
  End;
  Result := True;

  // Second call for the running measurement -> nothing to do
  If (FProjectsettings = FileName) And (Not FFinalized) Then
    Exit;

  // Complete reset for a new measurement run, but keep the calls that were made
  // in the initialization sections, before the first InitProject.
  If FProjectsettings <> '' Then Begin
    SetLength(FMethodCalls, 0);
    FCallCount := 0;
    FCalledMethods.Clear;
    FStartMicroseconds := CurrentMicroseconds;
  End;
  FProjectsettings := FileName;
  FSavedCount := -1;
  FFinalized := False;
End;

Procedure TCoverer.EnterMethod(Const aUnint, aName: String);
Begin
  AddCall(aUnint, aName, True);
End;

Procedure TCoverer.LeaveMethod(Const aUnint, aName: String);
Begin
  AddCall(aUnint, aName, False);
End;

Procedure TCoverer.FinalizeProject;
Var
  Calls: TMethodCallArray;
  i: Integer;
Begin
  If Trim(FProjectsettings) = '' Then
    Exit;
  FFinalized := True;
  If FSavedCount = FCallCount Then
    Exit;

  // Emulate a global application start as first enter and last leave marker.
  SetLength(Calls, FCallCount + 2);
  Calls[0].UnitName := 'Application';
  Calls[0].MethodName := 'Start';
  Calls[0].IsEnter := True;
  For i := 0 To FCallCount - 1 Do
    Calls[i + 1] := FMethodCalls[i];
  Calls[FCallCount + 1] := Calls[0];
  Calls[FCallCount + 1].IsEnter := False;
  Calls[FCallCount + 1].ElapsedMicroseconds := ElapsedMicrosecondsSinceInit;

  Try
    TProjectSettings.SaveCalls(FProjectsettings, Calls, Length(Calls), FCallCount >= MAX_CALLS);
    FSavedCount := FCallCount;
  Except
    // The measured application must not crash because of the measurement
    On E: Exception Do
      If IsConsole Then
        WriteLn('Error: could not save the code coverage: ', E.Message);
  End;
End;

Function TCoverer.GetLiveCoverage: Single;
Var
  ProjectSettings: TProjectSettings;
  KnownCount: Integer;
  CoveredCount: Integer;
  i, j: Integer;
  Covered: Array Of Boolean;
Begin
  Result := 0.0;

  If (Trim(FProjectsettings) = '') Or (Not FileExists(FProjectsettings)) Then
    Exit;

  ProjectSettings := TProjectSettings.Create;
  Try
    ProjectSettings.LoadFromFile(FProjectsettings);
    KnownCount := ProjectSettings.GetMethodCount;
    If KnownCount <= 0 Then
      Exit;

    SetLength(Covered, KnownCount);
    CoveredCount := 0;

    For i := 0 To FCallCount - 1 Do Begin
      If Not FMethodCalls[i].IsEnter Then
        Continue;

      j := ProjectSettings.FindMethod(FMethodCalls[i].UnitName, FMethodCalls[i].MethodName);
      If (j >= 0) And (Not Covered[j]) Then Begin
        Covered[j] := True;
        Inc(CoveredCount);
      End;

      If CoveredCount >= KnownCount Then
        Break;
    End;

    Result := CoveredCount / KnownCount;
  Finally
    SetLength(Covered, 0);
    ProjectSettings.Free;
  End;
End;

Function InitProject(Const Projectsettings: String): Boolean;
Begin
  Result := False;
  If Not Assigned(Coverer) Then Exit;
  EnterCriticalSection(CovererLock);
  Try
    Result := Coverer.InitProject(Projectsettings);
  Finally
    LeaveCriticalSection(CovererLock);
  End;
End;

Procedure FinalizeProject();
Begin
  If Not Assigned(Coverer) Then Exit;
  EnterCriticalSection(CovererLock);
  Try
    Coverer.FinalizeProject();
  Finally
    LeaveCriticalSection(CovererLock);
  End;
End;

Function GetLiveCoverage: Single;
Begin
  Result := 0.0;
  If Not Assigned(Coverer) Then Exit;
  EnterCriticalSection(CovererLock);
  Try
    Result := Coverer.GetLiveCoverage;
  Finally
    LeaveCriticalSection(CovererLock);
  End;
End;

Function CurrentProjectsettings: String;
Begin
  If Assigned(Coverer) Then
    Result := Coverer.CurrentProjectsettings
  Else
    Result := '';
End;

// Not Assigned(Coverer) = called before the initialization or after the finalization of this unit

Procedure EnterMethod(Const aUnint, aName: String);
Begin
  If Not Assigned(Coverer) Then Exit;
  EnterCriticalSection(CovererLock);
  Try
    If Assigned(Coverer) Then
      Coverer.EnterMethod(aUnint, aName);
  Finally
    LeaveCriticalSection(CovererLock);
  End;
End;

Procedure LeaveMethod(Const aUnint, aName: String);
Begin
  If Not Assigned(Coverer) Then Exit;
  EnterCriticalSection(CovererLock);
  Try
    If Assigned(Coverer) Then
      Coverer.LeaveMethod(aUnint, aName);
  Finally
    LeaveCriticalSection(CovererLock);
  End;
End;

Initialization
  InitCriticalSection(CovererLock);
  Coverer := TCoverer.Create;

Finalization
  // Also reached by Halt, saves everything that happened after the last FinalizeProject.
  FinalizeProject();
  EnterCriticalSection(CovererLock);
  FreeAndNil(Coverer);
  // CovererLock is not freed, a still running thread could wait for it
  LeaveCriticalSection(CovererLock);

End.

