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
Unit uprojectsettings;

{$MODE objfpc}{$H+}

Interface

Uses
  Classes, SysUtils;

Type
  TKnownMethod = Record
    UnitName: String;
    MethodName: String;
  End;

  TKnownMethodArray = Array Of TKnownMethod;

  TMethodCall = Record
    UnitName: String;
    MethodName: String;
    ElapsedMicroseconds: Int64;
    IsEnter: Boolean;
    Thread: Integer; // 0 = Thread that started the measuring, 1.. = others
  End;

  TMethodCallArray = Array Of TMethodCall;

  TProjectSettings = Class
  private
    FMethods: TKnownMethodArray;
    FMethodIndex: TStringList; // Sorted names, to find the methods fast
    FCalls: TMethodCallArray;
    FTruncated: Boolean;
    Function MethodKey(Const AUnitName, AMethodName: String): String;
  public
    Property Calls: TMethodCallArray read FCalls;
    Property Truncated: Boolean read FTruncated; // True = not all calls were recorded
    Constructor Create;
    Destructor Destroy; Override;
    Procedure LoadFromFile(Const AFileName: String; AWithCalls: Boolean = False);
    Procedure SaveToFile(Const AFileName: String);
    Class Procedure SaveCalls(Const AFileName: String; Const ACalls: TMethodCallArray;
      ACount: Integer; ATruncated: Boolean);
    Procedure ClearKnownMethods;
    Procedure AddKnownMethod(Const AUnitName, AMethodName: String);
    Function GetMethodCount: Integer;
    Function GetMethod(AIndex: Integer): TKnownMethod;
    Function FindMethod(Const AUnitName, AMethodName: String): Integer;
  End;

Implementation

(*
 * The .ccv file is an ini file. It is read and written directly, because TIniFile
 * searches each key from the beginning, that takes minutes for long recordings.
 *)

Const
  SECTION_METHODS = 'KnownMetods';
  SECTION_CALLS = 'MethodCalls';
  BUFFER_SIZE = 65536;

Type
  TWriteSection = Procedure(Var AFile: Text) Of Object;

  { TSectionWriter }

  TSectionWriter = Class
    Methods: TKnownMethodArray;
    Calls: TMethodCallArray;
    Count: Integer;
    Truncated: Boolean;
    Procedure WriteMethods(Var AFile: Text);
    Procedure WriteCalls(Var AFile: Text);
    // Replaces one section of the file, all others are kept
    Procedure SaveSection(Const AFileName, ASection: String; AWriter: TWriteSection);
  End;

Procedure TSectionWriter.WriteMethods(Var AFile: Text);
Var
  i: Integer;
Begin
  WriteLn(AFile, 'Count=', Length(Methods));
  For i := 0 To High(Methods) Do Begin
    WriteLn(AFile, 'Method', i, 'Name=', Methods[i].MethodName);
    WriteLn(AFile, 'Method', i, 'Unit=', Methods[i].UnitName);
  End;
End;

Procedure TSectionWriter.WriteCalls(Var AFile: Text);
Var
  i: Integer;
Begin
  WriteLn(AFile, 'Count=', Count);
  If Truncated Then
    WriteLn(AFile, 'Truncated=1');
  For i := 0 To Count - 1 Do Begin
    WriteLn(AFile, 'Call', i, 'Unit=', Calls[i].UnitName);
    WriteLn(AFile, 'Call', i, 'Name=', Calls[i].MethodName);
    WriteLn(AFile, 'Call', i, 'TimeMicroseconds=', Calls[i].ElapsedMicroseconds);
    WriteLn(AFile, 'Call', i, 'IsEnter=', Ord(Calls[i].IsEnter));
    If Calls[i].Thread <> 0 Then
      WriteLn(AFile, 'Call', i, 'Thread=', Calls[i].Thread);
  End;
End;

Procedure TSectionWriter.SaveSection(Const AFileName, ASection: String;
  AWriter: TWriteSection);
Var
  Source, Dest: Text;
  SourceBuffer, DestBuffer: Array Of Byte;
  TempName, Line: String;
  Skip: Boolean;
Begin
  TempName := AFileName + '.tmp';
  SetLength(SourceBuffer, BUFFER_SIZE);
  SetLength(DestBuffer, BUFFER_SIZE);
  AssignFile(Dest, TempName);
  SetTextBuf(Dest, DestBuffer[0], BUFFER_SIZE);
  Rewrite(Dest);
  Try
    WriteLn(Dest, '[', ASection, ']');
    AWriter(Dest);
    If FileExists(AFileName) Then Begin
      AssignFile(Source, AFileName);
      SetTextBuf(Source, SourceBuffer[0], BUFFER_SIZE);
      Reset(Source);
      Try
        Skip := False;
        While Not Eof(Source) Do Begin
          ReadLn(Source, Line);
          If Copy(Line, 1, 1) = '[' Then
            Skip := SameText(Trim(Line), '[' + ASection + ']');
          If (Not Skip) And (Line <> '') Then
            WriteLn(Dest, Line);
        End;
      Finally
        CloseFile(Source);
      End;
    End;
  Finally
    CloseFile(Dest);
  End;
  If FileExists(AFileName) And (Not SysUtils.DeleteFile(AFileName)) Then Begin
    SysUtils.DeleteFile(TempName);
    Raise EInOutError.Create('Can not write ' + AFileName);
  End;
  If Not RenameFile(TempName, AFileName) Then
    Raise EInOutError.Create('Can not write ' + AFileName);
End;

{ TProjectSettings }

Constructor TProjectSettings.Create;
Begin
  Inherited Create;
  SetLength(FMethods, 0);
  FMethodIndex := TStringList.Create;
  FMethodIndex.CaseSensitive := True; // MethodKey is already lowercase
  FMethodIndex.UseLocale := False;
  FMethodIndex.Sorted := True;
End;

Destructor TProjectSettings.Destroy;
Begin
  SetLength(FMethods, 0);
  FMethodIndex.Free;
  Inherited Destroy;
End;

Function TProjectSettings.MethodKey(Const AUnitName, AMethodName: String): String;
Begin
  Result := LowerCase(AUnitName + '.' + AMethodName);
End;

Function TProjectSettings.FindMethod(Const AUnitName, AMethodName: String): Integer;
Var
  i: Integer;
Begin
  Result := -1;
  If FMethodIndex.Find(MethodKey(AUnitName, AMethodName), i) Then
    Result := Integer(PtrInt(FMethodIndex.Objects[i]));
End;

Procedure TProjectSettings.LoadFromFile(Const AFileName: String; AWithCalls: Boolean);
Var
  Source: Text;
  Buffer: Array Of Byte;
  Line, Key, Value: String;
  Names, Units: Array Of String;
  InMethods, InCalls: Boolean;
  Count: Integer;

  // Call12Unit -> Index 12, Key Unit
  Function SplitKey(Const APrefix: String; Out AIndex: Integer): Boolean;
  Var
    p, Start: Integer;
  Begin
    Result := False;
    AIndex := 0;
    If Not SameText(Copy(Key, 1, Length(APrefix)), APrefix) Then Exit;
    Start := Length(APrefix) + 1;
    p := Start;
    While (p <= Length(Key)) And (Key[p] In ['0'..'9']) Do Inc(p);
    // The entries are numbered in the order of the file, everything else would be a broken file
    // (a too big number is not an error for TryStrToInt, it gets negative)
    If (Not TryStrToInt(Copy(Key, Start, p - Start), AIndex)) Or (AIndex < 0) Or (AIndex > Count) Then Exit;
    Key := LowerCase(Copy(Key, p, Length(Key)));
    Result := True;
  End;

Var
  i, p: Integer;
Begin
  ClearKnownMethods;
  SetLength(FCalls, 0);
  FTruncated := False;

  If Not FileExists(AFileName) Then
    Exit;

  Names := Nil;
  Units := Nil;
  Count := 0; // Number of entries in the actual section
  InMethods := False;
  InCalls := False;
  SetLength(Buffer, BUFFER_SIZE);
  AssignFile(Source, AFileName);
  SetTextBuf(Source, Buffer[0], BUFFER_SIZE);
  Reset(Source);
  Try
    While Not Eof(Source) Do Begin
      ReadLn(Source, Line);
      If Copy(Line, 1, 1) = '[' Then Begin
        If InCalls Then SetLength(FCalls, Count);
        InMethods := SameText(Trim(Line), '[' + SECTION_METHODS + ']');
        InCalls := AWithCalls And SameText(Trim(Line), '[' + SECTION_CALLS + ']');
        Count := 0;
        Continue;
      End;
      If Not (InMethods Or InCalls) Then Continue;
      p := Pos('=', Line);
      If p = 0 Then Continue;
      Key := Trim(Copy(Line, 1, p - 1));
      Value := Trim(Copy(Line, p + 1, Length(Line)));
      If InMethods Then Begin
        If Not SplitKey('Method', i) Then Continue;
        If i = Count Then Begin
          Inc(Count);
          If Count > Length(Names) Then Begin
            SetLength(Names, Count * 2);
            SetLength(Units, Count * 2);
          End;
        End;
        If Key = 'name' Then Names[i] := Value;
        If Key = 'unit' Then Units[i] := Value;
      End
      Else Begin
        If SameText(Key, 'Truncated') Then FTruncated := Value = '1';
        If Not SplitKey('Call', i) Then Continue;
        If i = Count Then Begin
          Inc(Count);
          If Count > Length(FCalls) Then SetLength(FCalls, Count * 2);
        End;
        Case Key Of
          'unit': FCalls[i].UnitName := Value;
          'name': FCalls[i].MethodName := Value;
          'timemicroseconds': FCalls[i].ElapsedMicroseconds := StrToInt64Def(Value, 0);
          'isenter': FCalls[i].IsEnter := Value = '1';
          'thread': FCalls[i].Thread := StrToIntDef(Value, 0);
        End;
      End;
    End;
    If InCalls Then SetLength(FCalls, Count);
  Finally
    CloseFile(Source);
  End;

  For i := 0 To High(Names) Do
    If (Names[i] <> '') And (Units[i] <> '') Then
      AddKnownMethod(Units[i], Names[i]);
End;

Procedure TProjectSettings.SaveToFile(Const AFileName: String);
Var
  Writer: TSectionWriter;
Begin
  Writer := TSectionWriter.Create;
  Try
    Writer.Methods := FMethods;
    Writer.SaveSection(AFileName, SECTION_METHODS, @Writer.WriteMethods);
  Finally
    Writer.Free;
  End;
End;

Class Procedure TProjectSettings.SaveCalls(Const AFileName: String;
  Const ACalls: TMethodCallArray; ACount: Integer; ATruncated: Boolean);
Var
  Writer: TSectionWriter;
Begin
  Writer := TSectionWriter.Create;
  Try
    Writer.Calls := ACalls;
    Writer.Count := ACount;
    Writer.Truncated := ATruncated;
    Writer.SaveSection(AFileName, SECTION_CALLS, @Writer.WriteCalls);
  Finally
    Writer.Free;
  End;
End;

Procedure TProjectSettings.ClearKnownMethods;
Begin
  SetLength(FMethods, 0);
  FMethodIndex.Clear;
End;

Procedure TProjectSettings.AddKnownMethod(Const AUnitName, AMethodName: String);
Begin
  If FindMethod(AUnitName, AMethodName) = -1 Then Begin
    SetLength(FMethods, Length(FMethods) + 1);
    FMethods[Length(FMethods) - 1].UnitName := AUnitName;
    FMethods[Length(FMethods) - 1].MethodName := AMethodName;
    FMethodIndex.AddObject(MethodKey(AUnitName, AMethodName), TObject(PtrInt(High(FMethods))));
  End;
End;

Function TProjectSettings.GetMethodCount: Integer;
Begin
  Result := Length(FMethods);
End;

Function TProjectSettings.GetMethod(AIndex: Integer): TKnownMethod;
Begin
  If (AIndex >= 0) And (AIndex < Length(FMethods)) Then
    Result := FMethods[AIndex]
  Else Begin
    Result.UnitName := '';
    Result.MethodName := '';
  End;
End;

End.
