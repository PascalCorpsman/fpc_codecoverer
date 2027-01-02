(******************************************************************************)
(* CodeCoverrer                                                    01.08.2026 *)
(*                                                                            *)
(* Version     : 0.02                                                         *)
(*                                                                            *)
(* Author      : Uwe Schächterle (Corpsman)                                   *)
(*                                                                            *)
(* Support     : www.Corpsman.de                                              *)
(*                                                                            *)
(* Description : Application to utilize usercode for codecoverage measuring.  *)
(*                                                                            *)
(* License     : See the file license.md, located under:                      *)
(*  https://github.com/PascalCorpsman/Software_Licenses/blob/main/license.md  *)
(*  for details about the license.                                            *)
(*                                                                            *)
(*               It is not allowed to change or remove this text from any     *)
(*               source file of the project.                                  *)
(*                                                                            *)
(* Warranty    : There is no warranty, neither in correctness of the          *)
(*               implementation, nor anything other that could happen         *)
(*               or go wrong, use at your own risk.                           *)
(*                                                                            *)
(* Known Issues: none                                                         *)
(*                                                                            *)
(* History     : 0.01 - Initial version                                       *)
(*               0.02 - ADD: umeasurecode, sources are restored byte exact    *)
(*                      ADD: measure console applications, .pp and .lpr files *)
(*                      FIX: "If a Then Exit;" changed the program flow       *)
(*                                                                            *)
(******************************************************************************)
Program CodeCoverrer;

{$MODE objfpc}{$H+}

Uses
  LazUTF8, SysUtils, ucodecoverer;

{$R *.res}

Const
  VERSION = '0.02';

Procedure PrintUsage;
Begin
  WriteLn('CodeCoverrer ', VERSION, ', measures which methods of a Lazarus project are called.');
  WriteLn('');
  WriteLn('Usage: CodeCoverrer <project.lpi> <action> [rulefile]');
  WriteLn('');
  WriteLn('Actions:');
  WriteLn('  add     Add the measuring code to all units that belong to the project. Can be called');
  WriteLn('          again at any time, e.g. after the sources were changed.');
  WriteLn('  del     Remove the measuring code, the sources are the same as before "add".');
  WriteLn('  delold  Remove the measuring code that was added by CodeCoverrer 0.01');
  WriteLn('');
  WriteLn('rulefile is reserved for a future version and ignored.');
  WriteLn('');
  WriteLn('Example:');
  WriteLn('  CodeCoverrer project1.lpi add');
  WriteLn('  - Compile and run project1, the recording is stored in project1.ccv');
  WriteLn('  - Open project1.ccv with CCV_Visualizer');
  WriteLn('  CodeCoverrer project1.lpi del');
  WriteLn('');
  WriteLn('Exit codes: 0 = ok, 1 = no parameters, 2 = no .lpi file, 3 = .lpi file not found,');
  WriteLn('            4 = unknown action, 5 = unknown parameter, 6 = rule file not found,');
  WriteLn('            7 = error, see output');
End;

Function ParseAction(Const ARawAction: String; Out AAction: TCoverageAction): Boolean;
Var
  LAction: String;
Begin
  LAction := LowerCase(Trim(ARawAction));
  Result := True;

  If LAction = 'add' Then
    AAction := caAddMeasurement
  Else If (LAction = 'del') Or (LAction = 'delete') Or (LAction = 'dell') Then
    AAction := caDeleteMeasurement
  Else If LAction = 'delold' Then
    AAction := caDeleteOldMeasurement
  Else
    Result := False;
End;

Function IsHelp(Const AParam: String): Boolean;
Begin
  Result := (AParam = '-h') Or (AParam = '--help') Or (AParam = '/?') Or (AParam = 'help');
End;

Var
  Coverer: TCodeCoverer;
  ProjectFile: String;
  RuleFile: String;
  ExtraParam: String;
  Success: Boolean;
  i: Integer;
  Action: TCoverageAction;
Begin
  If (ParamCount >= 1) And IsHelp(LowerCase(ParamStr(1))) Then Begin
    PrintUsage;
    Halt(0);
  End;

  If ParamCount < 2 Then Begin
    PrintUsage;
    Halt(1);
  End;

  ProjectFile := ParamStrUTF8(1);
  If Not SameText(ExtractFileExt(ProjectFile), '.lpi') Then Begin
    WriteLn('Error: first parameter must be a .lpi file, but is: ', ProjectFile);
    WriteLn('Start CodeCoverrer without parameters to get help.');
    Halt(2);
  End;

  If Not FileExists(ProjectFile) Then Begin
    WriteLn('Error: project file not found: ', ProjectFile);
    Halt(3);
  End;

  If Not ParseAction(ParamStr(2), Action) Then Begin
    WriteLn('Error: unknown action: ', ParamStr(2));
    WriteLn('Start CodeCoverrer without parameters to get help.');
    Halt(4);
  End;

  RuleFile := '';
  For i := 3 To ParamCount Do Begin
    ExtraParam := Trim(ParamStrUTF8(i));
    // "unittestproject" was needed by version 0.01, now test projects are measured like all others.
    If SameText(ExtraParam, 'unittestproject') Then
      Continue
    Else If RuleFile = '' Then
      RuleFile := ExtraParam
    Else Begin
      WriteLn('Error: unknown parameter: ', ExtraParam);
      Halt(5);
    End;
  End;

  If RuleFile <> '' Then Begin
    If Not FileExists(RuleFile) Then Begin
      WriteLn('Error: rule file not found: ', RuleFile);
      Halt(6);
    End;
    WriteLn('Warning: rule files are not supported yet, ignored: ', RuleFile);
  End;

  Coverer := TCodeCoverer.Create;
  Try
    Success := Coverer.Execute(ProjectFile, Action);
  Finally
    Coverer.Free;
  End;
  If Not Success Then
    Halt(7);
End.

