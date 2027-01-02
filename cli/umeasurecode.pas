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
Unit umeasurecode;

{$MODE objfpc}{$H+}

Interface

Uses
  Classes, SysUtils;

Const
  (*
   * Everything that is inserted into a source is enclosed by these two comments
   * and stays on the line where it is inserted. By this the removing is exact to
   * the byte and all line numbers stay valid.
   * (written in two parts, so that this unit could be measured itself)
   *)
  MARK_START = '{CCV' + '+}';
  MARK_END = '{CCV' + '-}';

Type

  { TMeasureCode }

  TMeasureCode = Class
  private
    fSource: String;
    // Scanner
    fPos: Integer; // First char after the actual token
    fTokenStart: Integer;
    fToken: String; // Lowercase, except strings; '' = end of file
    fTokenText: String; // As written in the source
    fIsDirective: Boolean;
    fNestedComments: Boolean;
    fInAsm: Boolean;

    Procedure NextToken;
  private
    fUnitName: String;
    fMethods: TStrings;
    fMethodCount: Integer;
    fSkipped: TStringList;
    fError: String;
    Function ScanSource(Const aSettingsFile: String): String;
  public
    Property MethodCount: Integer read fMethodCount; // Methods that are measured
    Property Skipped: TStringList read fSkipped; // Methods that can not be measured
    Property Error: String read fError; // <> '' = Source can not be measured at all

    Constructor Create;
    Destructor Destroy; override;

    (*
     * Adds the measuring code to aSource, the source must not contain any
     * measuring code (see RemoveMeasuring).
     * The names of the measured methods are appended to aMethods.
     * If the source can not be measured, result = aSource and Error is set.
     *)
    Function AddMeasuring(Const aSource, aUnitName, aSettingsFile: String; aMethods: TStrings): String;
  End;

  (*
   * Removes the measuring code between MARK_START and MARK_END.
   * aDamaged = Number of marks that have no counterpart or that enclose something
   *            else than measuring code (by manual editing), these are not touched
   *)
Function RemoveMeasuring(Const aSource: String; Out aRemoved, aDamaged: Integer): String;

(*
 * Version 0.01 inserted lines without marks, these can only be recognized by
 * their look.
 *)
Function CountOldMeasuring(Const aSource: String): Integer;
Function RemoveOldMeasuring(Const aSource: String; Out aRemoved: Integer): String;

Implementation

Type
  TFrameKind = (
    fkBase, // Declarations of the unit / program, also initialization / finalization
    fkHeader, // Between "procedure" and ";"
    fkMethod, // Header is finished, waiting for the "begin" of the method
    fkBody, // Between "begin" and "end" of the method
    fkMain, // Between "begin" and "end." of the program
    fkBlock, // begin, case, try, asm
    fkRecord // record, class, object, interface
    );

  TFrame = Record
    Kind: TFrameKind;
    Method: Integer; // Index in Methods, -1 if none
    Parens: Integer;
    Generics: Integer; // Only fkHeader: depth of <>
    NameDone: Boolean; // Only fkHeader
    IsOperator: Boolean; // Only fkHeader
    Open: Boolean; // fkMethod: directives still possible, fkRecord: not sure if there is a "end"
    NoBody: Boolean; // Only fkHeader, fkMethod: forward or external
  End;

  TFrames = Array Of TFrame;

  TMethod = Record
    Name: String;
    Params: String;
    Parent: Integer;
    Bodies: Integer;
    IsAsm: Boolean;
    Invalid: Boolean;
  End;

  TCondition = Record // An open {$IFDEF}
    Start: TFrames; // State at {$IFDEF}
    StartPrev: String;
    First: TFrames; // State at the end of the first branch
    FirstPrev: String;
    HasElse: Boolean;
  End;

  TInsertion = Record
    Position: Integer; // Insert in front of this char
    Text: String;
    Method: Integer;
  End;

(*
 * aCode = Text between two marks.
 * Result = True, if this is measuring code. aRest is the part that does not belong
 * to it: Lazarus adds new units behind "ucoverer" if this is the last used unit.
 *)

Function IsMeasuringCode(Const aCode: String; Out aRest: String): Boolean;
Var
  s: String;
  i: Integer;

  Function IsCall(Const aStart, aStop: String): Boolean;
  Begin
    Result := (Copy(s, 1, Length(aStart)) = aStart) And
      (Pos(');', s) = Length(s) - Length(aStop) + 1) And
      (Copy(s, Length(s) - Length(aStop) + 1, Length(aStop)) = aStop);
  End;

Begin
  aRest := '';
  // Ignore everything that could be changed by a source formatter
  s := '';
  For i := 1 To Length(aCode) Do
    If aCode[i] > ' ' Then s := s + LowerCase(aCode[i]);
  Result := (s = 'usesucoverer;') Or (s = 'ucoverer,') Or (s = ',ucoverer') Or
    (s = ';ucoverer.finalizeproject();') Or IsCall('ucoverer.initproject(', ');') Or
    IsCall('beginucoverer.initproject(', ');') Or IsCall('ucoverer.entermethod(', ');try') Or
    IsCall(';finallyucoverer.leavemethod(', ');end;');
  If Result Or (Pos('(', s) <> 0) Then Exit;

  i := Pos('ucoverer,', LowerCase(aCode));
  If i = 0 Then Exit;
  Result := True;
  aRest := aCode;
  Delete(aRest, i, Length('ucoverer,'));
  If Copy(aRest, i, 1) = ' ' Then Delete(aRest, i, 1);
End;

Function RemoveMeasuring(Const aSource: String; Out aRemoved,
  aDamaged: Integer): String;
Var
  Start, Stop, Next, Copied: Integer;
  Rest: String;
Begin
  Result := '';
  aRemoved := 0;
  aDamaged := 0;
  Copied := 1;
  Start := Pos(MARK_START, aSource);
  While Start <> 0 Do Begin
    Stop := Pos(MARK_END, aSource, Start);
    Next := Pos(MARK_START, aSource, Start + 1);
    If (Stop <> 0) And ((Next = 0) Or (Next > Stop)) And
      IsMeasuringCode(Copy(aSource, Start + Length(MARK_START), Stop - Start - Length(MARK_START)), Rest) Then Begin
      Result := Result + Copy(aSource, Copied, Start - Copied) + Rest;
      Copied := Stop + Length(MARK_END);
      Inc(aRemoved);
    End
    Else
      Inc(aDamaged);
    Start := Next;
  End;
  Result := Result + Copy(aSource, Copied, Length(aSource));

  // Ends without start
  Start := Pos(MARK_END, Result);
  While Start <> 0 Do Begin
    Inc(aDamaged);
    Start := Pos(MARK_END, Result, Start + 1);
  End;
End;

Function IsOldMeasuringLine(Const aLine: String): Boolean;
Var
  s: String;
Begin
  s := LowerCase(Trim(aLine));
  Result := (((Pos('entermethod(''', s) = 1) Or (Pos('leavemethod(''', s) = 1)) And
    (Copy(s, Length(s) - 2, 3) = ''');')) Or
    ((Pos('initproject(''', s) = 1) And (Copy(s, Length(s) - 6, 7) = '.ccv'');')) Or
    (s = 'finalizeproject();');
End;

Function CountOldMeasuring(Const aSource: String): Integer;
Var
  Lines: TStringList;
  i: Integer;
  s: String;
Begin
  Result := 0;
  Lines := TStringList.Create;
  Try
    Lines.Text := aSource;
    For i := 0 To Lines.Count - 1 Do Begin
      s := LowerCase(Trim(Lines[i]));
      If IsOldMeasuringLine(s) And (Pos('project(', s) = 0) Then
        Inc(Result);
    End;
  Finally
    Lines.Free;
  End;
End;

Function RemoveOldMeasuring(Const aSource: String; Out aRemoved: Integer): String;
Var
  Start, Stop: Integer;
  Line: String;
Begin
  Result := '';
  aRemoved := 0;
  Start := 1;
  While Start <= Length(aSource) Do Begin
    Stop := Pos(#10, aSource, Start);
    If Stop = 0 Then Stop := Length(aSource);
    Line := Copy(aSource, Start, Stop - Start + 1);
    Start := Stop + 1;
    If IsOldMeasuringLine(Line) Or (LowerCase(Trim(Line)) = 'uses ucoverer;') Then Begin
      Inc(aRemoved);
      Continue;
    End;
    // "ucoverer" was always added as last unit of the uses clause
    Stop := Pos(', ucoverer;', LowerCase(Line));
    If Stop <> 0 Then Begin
      Delete(Line, Stop, Length(', ucoverer'));
      Inc(aRemoved);
    End;
    Result := Result + Line;
  End;
End;

{ TMeasureCode }

Constructor TMeasureCode.Create;
Begin
  Inherited Create;
  fSkipped := TStringList.Create;
End;

Destructor TMeasureCode.Destroy;
Begin
  fSkipped.Free;
  Inherited Destroy;
End;

(*
 * Reads the next token, spaces and comments are skipped. Compiler directives are
 * reported as one token (without the braces).
 *)

Procedure TMeasureCode.NextToken;
Var
  Len, Depth, Content: Integer;
  c: Char;

  Function CharAt(aIndex: Integer): Char;
  Begin
    If aIndex <= Len Then
      Result := fSource[aIndex]
    Else
      Result := #0;
  End;

Begin
  Len := Length(fSource);
  fToken := '';
  fTokenText := '';
  fIsDirective := False;
  While fPos <= Len Do Begin
    c := fSource[fPos];
    fTokenStart := fPos;
    If c <= ' ' Then Begin
      Inc(fPos);
      Continue;
    End;

    If (c = '/') And (CharAt(fPos + 1) = '/') Then Begin
      While (fPos <= Len) And Not (fSource[fPos] In [#10, #13]) Do
        Inc(fPos);
      Continue;
    End;

    If (c = '{') Or ((c = '(') And (CharAt(fPos + 1) = '*')) Then Begin
      Depth := 1;
      If c = '{' Then Begin
        Inc(fPos);
        Content := fPos;
        While (fPos <= Len) And (Depth > 0) Do Begin
          If (fSource[fPos] = '{') And fNestedComments Then Inc(Depth);
          If fSource[fPos] = '}' Then Dec(Depth);
          Inc(fPos);
        End;
        fTokenText := Copy(fSource, Content, fPos - 1 - Content);
      End
      Else Begin
        Inc(fPos, 2);
        Content := fPos;
        While (fPos <= Len) And (Depth > 0) Do Begin
          If (fSource[fPos] = '(') And (CharAt(fPos + 1) = '*') And fNestedComments Then Begin
            Inc(Depth);
            Inc(fPos);
          End
          Else If (fSource[fPos] = '*') And (CharAt(fPos + 1) = ')') Then Begin
            Dec(Depth);
            Inc(fPos);
          End;
          Inc(fPos);
        End;
        fTokenText := Copy(fSource, Content, fPos - 2 - Content);
      End;
      If Copy(fTokenText, 1, 1) = '$' Then Begin
        fIsDirective := True;
        fToken := LowerCase(fTokenText);
        Exit;
      End;
      fTokenText := '';
      Continue;
    End;

    Case c Of
      '''': Begin // The closing ' of 'don''t' only starts the next part of the string
          Inc(fPos);
          While (fPos <= Len) And Not (fSource[fPos] In ['''', #10, #13]) Do
            Inc(fPos);
          If CharAt(fPos) = '''' Then Inc(fPos);
        End;
      'a'..'z', 'A'..'Z', '_', '0'..'9', '&', '$', '@', #128..#255: Begin
          Inc(fPos);
          // In assembler blocks @@end or @begin are labels
          If fInAsm And (c = '@') And (CharAt(fPos) = '@') Then Inc(fPos);
          If (c <> '@') Or fInAsm Then
            While CharAt(fPos) In ['a'..'z', 'A'..'Z', '_', '0'..'9', #128..#255] Do
              Inc(fPos);
        End;
      ':', '<', '>': Begin
          Inc(fPos);
          If (CharAt(fPos) = '=') Or ((c = '<') And (CharAt(fPos) = '>')) Then Inc(fPos);
        End;
    Else
      Inc(fPos);
    End;
    fTokenText := Copy(fSource, fTokenStart, fPos - fTokenStart);
    If c = '''' Then
      fToken := fTokenText
    Else
      fToken := LowerCase(fTokenText);
    Exit;
  End;
  fTokenStart := Len + 1;
End;

Function TMeasureCode.ScanSource(Const aSettingsFile: String): String;
Var
  Frames: TFrames;
  Conditions: Array Of TCondition;
  Methods: Array Of TMethod;
  Insertions: Array Of TInsertion;
  Prev: String; // The token before the actual one

  Function Top: Integer;
  Begin
    Result := High(Frames);
  End;

  Procedure Push(aKind: TFrameKind; aMethod: Integer);
  Begin
    SetLength(Frames, Length(Frames) + 1);
    FillChar(Frames[Top], SizeOf(TFrame), 0);
    Frames[Top].Kind := aKind;
    Frames[Top].Method := aMethod;
    Frames[Top].Open := aKind In [fkMethod, fkRecord];
  End;

  Procedure Pop;
  Begin
    SetLength(Frames, Length(Frames) - 1);
  End;

  Function IsToken(Const aTokens: Array Of String): Boolean;
  Var
    k: Integer;
  Begin
    Result := False;
    For k := 0 To High(aTokens) Do
      If fToken = aTokens[k] Then Exit(True);
  End;

  Procedure Insert(aPosition: Integer; Const aText: String; aMethod: Integer);
  Var
    k: Integer;
  Begin
    k := Length(Insertions);
    SetLength(Insertions, k + 1);
    While (k > 0) And (Insertions[k - 1].Position > aPosition) Do Begin
      Insertions[k] := Insertions[k - 1];
      Dec(k);
    End;
    Insertions[k].Position := aPosition;
    Insertions[k].Text := MARK_START + aText + MARK_END;
    Insertions[k].Method := aMethod;
  End;

  Function PascalString(Const aValue: String): String;
  Var
    k: Integer;
    w: UnicodeString;
    InString: Boolean;
  Begin
    // Everything except ASCII is written as #$xxxx, so the encoding of the source does not matter
    Result := '';
    InString := False;
    w := UTF8Decode(aValue);
    For k := 1 To Length(w) Do Begin
      If (Ord(w[k]) < 128) <> InString Then Begin
        Result := Result + '''';
        InString := Not InString;
      End;
      If Not InString Then
        Result := Result + '#$' + IntToHex(Ord(w[k]), 4)
      Else If w[k] = '''' Then
        Result := Result + ''''''
      Else
        Result := Result + Char(Ord(w[k]));
    End;
    If InString Or (Result = '') Then Result := Result + '''';
    If Result = '''' Then Result := '''''';
  End;

  Procedure InvalidateMethods(Const aFrames: TFrames);
  Var
    k: Integer;
  Begin
    For k := 0 To High(aFrames) Do
      If aFrames[k].Method >= 0 Then
        Methods[aFrames[k].Method].Invalid := True;
  End;

  // The branches of an {$IFDEF} exclude each other, each one starts with the same state.
  Procedure HandleDirective;
  Var
    s: String;
    k: Integer;
    Equal: Boolean;
  Begin
    s := Trim(Copy(fToken, 2, Length(fToken))); // Without $
    If (Pos('ifdef', s) = 1) Or (Pos('ifndef', s) = 1) Or (Pos('ifopt', s) = 1) Or
      (Pos('ifc ', s) = 1) Or (Pos('if ', s) = 1) Or (Pos('if(', s) = 1) Then Begin
      SetLength(Conditions, Length(Conditions) + 1);
      With Conditions[High(Conditions)] Do Begin
        Start := Copy(Frames);
        StartPrev := Prev;
        HasElse := False;
      End;
    End
    Else If (Pos('else', s) = 1) Or (Pos('elif', s) = 1) Then Begin
      If Length(Conditions) = 0 Then Exit;
      With Conditions[High(Conditions)] Do Begin
        If Not HasElse Then Begin
          First := Copy(Frames);
          FirstPrev := Prev;
          HasElse := True;
        End;
        Frames := Copy(Start);
        Prev := StartPrev;
      End;
    End
    Else If (Pos('endif', s) = 1) Or (Pos('endc', s) = 1) Or (Pos('ifend', s) = 1) Then Begin
      If Length(Conditions) = 0 Then Exit;
      With Conditions[High(Conditions)] Do
        If HasElse Then Begin
          Equal := Length(First) = Length(Frames);
          If Equal Then
            For k := 0 To High(First) Do
              If First[k].Kind <> Frames[k].Kind Then Equal := False;
          If Not Equal Then Begin
            InvalidateMethods(First);
            InvalidateMethods(Frames);
          End;
          Frames := Copy(First);
          Prev := FirstPrev;
        End;
      SetLength(Conditions, Length(Conditions) - 1);
    End
    Else If Pos('mode ', s) = 1 Then Begin
      s := Trim(Copy(s, 6, Length(s)));
      fNestedComments := (s = 'objfpc') Or (s = 'fpc') Or (s = 'default');
      If (s <> 'objfpc') And (Pos('delphi', s) <> 1) And (s <> 'default') Then
        fError := 'needs {$MODE objfpc} or {$MODE delphi}';
    End
    Else If Pos('modeswitch nestedcomments', s) = 1 Then
      fNestedComments := Pos('-', s) = 0;
  End;

  Procedure StartMethod;
  Var
    k: Integer;
    Parent: Integer;
  Begin
    Parent := Frames[Top].Method;
    k := Length(Methods);
    SetLength(Methods, k + 1);
    Methods[k].Name := '';
    Methods[k].Params := '';
    Methods[k].Parent := Parent;
    Methods[k].Bodies := 0;
    Methods[k].IsAsm := False;
    Methods[k].Invalid := False;
    Push(fkHeader, k);
    If fToken = 'operator' Then Begin
      Methods[k].Name := 'operator ';
      Frames[Top].IsOperator := True;
    End;
  End;

  // Overloaded methods have the same name but different parameters
  Procedure FinishHeader;
  Var
    k, Number: Integer;
    Method: Integer;
    BaseName: String;
  Begin
    Method := Frames[Top].Method;
    If Methods[Method].Parent >= 0 Then
      Methods[Method].Name := Methods[Methods[Method].Parent].Name + '.' + Methods[Method].Name;
    BaseName := Methods[Method].Name;
    Number := 1;
    k := 0;
    While k < Method Do Begin
      If (Methods[k].Bodies > 0) And SameText(Methods[k].Name, Methods[Method].Name) Then Begin
        If Methods[k].Params = Methods[Method].Params Then Break;
        Inc(Number);
        Methods[Method].Name := BaseName + '#' + IntToStr(Number);
        k := 0;
        Continue;
      End;
      Inc(k);
    End;
    Frames[Top].Kind := fkMethod;
    Frames[Top].Open := True;
  End;

  Procedure HandleHeader;
  Var
    Method: Integer;
  Begin
    Method := Frames[Top].Method;
    With Frames[Top] Do Begin
      If Not NameDone Then Begin
        // class operator TFoo.<(a, b: TFoo) or procedure TFoo<T>.Bar;
        If (fToken = '<') And Not IsOperator Then Inc(Generics);
        If (fToken = '(') Or (fToken = ';') Or ((fToken = ':') And (Generics = 0)) Then
          NameDone := True
        Else Begin
          Methods[Method].Name := Methods[Method].Name + fTokenText;
          If (fToken = '>') And (Generics > 0) Then Dec(Generics);
          Exit;
        End;
      End;
      If (fToken = ';') And (Parens = 0) Then Begin
        FinishHeader;
        Exit;
      End;
      If (fToken = '(') Or (fToken = '[') Then Inc(Parens);
      If (fToken = ')') Or (fToken = ']') Then Dec(Parens);
      If Parens = 0 Then
        NoBody := NoBody Or (fToken = 'external')
      Else
        Methods[Method].Params := Methods[Method].Params + ' ' + fToken;
    End;
  End;

  Procedure StartBody;
  Var
    Method: Integer;
  Begin
    Method := Frames[Top].Method;
    Inc(Methods[Method].Bodies);
    If fToken = 'asm' Then Begin
      Methods[Method].IsAsm := True;
      Frames[Top].Kind := fkBody;
    End
    Else Begin
      Frames[Top].Kind := fkBody;
      Insert(fPos, 'ucoverer.EnterMethod(' + PascalString(fUnitName) + ', ' +
        PascalString(Methods[Method].Name) + ');Try', Method);
    End;
  End;

  Procedure FinishBody;
  Var
    Method: Integer;
  Begin
    Method := Frames[Top].Method;
    If Not Methods[Method].IsAsm Then // The ; is needed for "if a then b else end;"
      Insert(fTokenStart, ';Finally ucoverer.LeaveMethod(' + PascalString(fUnitName) + ', ' +
        PascalString(Methods[Method].Name) + ');End;', Method);
    Pop;
  End;

Var
  IsProgram, Finished, UsesDone, HasCoverer, InUses, ImplementationUses, HasInit: Boolean;
  Section: (secNone, secHeader, secUses, secCode);
  UsesPos: Integer; // Where to insert "ucoverer", 0 = not possible, because the uses clause is conditional
  UsesText, InitCode: String;
  k, Copied: Integer;
Begin
  Result := fSource;
  fPos := 1;
  If Copy(fSource, 1, 3) = #$EF#$BB#$BF Then fPos := 4; // UTF-8 BOM
  fNestedComments := True;
  fInAsm := False;
  Frames := Nil;
  Conditions := Nil;
  Methods := Nil;
  Insertions := Nil;
  Prev := '';
  Push(fkBase, -1);
  IsProgram := True;
  Finished := False;
  UsesDone := False;
  HasCoverer := False;
  InUses := False;
  ImplementationUses := False;
  HasInit := False;
  InitCode := 'ucoverer.InitProject(' + PascalString(aSettingsFile) + ');';
  Section := secNone;
  UsesPos := 0;
  UsesText := '';

  Repeat
    NextToken;
    If fToken = '' Then Break;
    If fIsDirective Then Begin
      HandleDirective;
      If fError <> '' Then Exit;
      Continue;
    End;

    // Everything until the uses clause of the program or the implementation of a unit
    If InUses Then Begin
      If fToken = 'ucoverer' Then HasCoverer := True;
      If IsProgram And Not UsesDone And (Length(Conditions) = 0) And
        (IsToken(['interfaces', 'forms', ';'])) Then Begin
        // In front of the LCL, so that ucoverer is still alive when the LCL frees the forms
        UsesDone := True;
        UsesPos := fTokenStart;
        If fToken = ';' Then
          UsesText := ', ucoverer'
        Else
          UsesText := 'ucoverer, ';
      End;
      If fToken = ';' Then Begin
        InUses := False;
        If IsProgram Then Begin
          If Not HasCoverer Then Begin
            If Not UsesDone Then Begin
              fError := 'conditional uses clause';
              Exit;
            End;
            Insert(UsesPos, UsesText, -1);
          End;
          Section := secCode;
        End;
      End;
      Prev := fToken;
      Continue;
    End;

    Case Section Of
      secNone: Begin // First token of the file
          Section := secUses;
          If IsToken(['program', 'library', 'unit', 'package']) Then Begin
            If fToken = 'package' Then Break;
            IsProgram := fToken <> 'unit';
            Section := secHeader;
            Continue;
          End;
        End;
      secHeader: Begin
          If fToken = ';' Then Section := secUses;
          Continue;
        End;
    Else
    End;

    If Section = secUses Then Begin
      If IsProgram Then Begin
        If Length(Conditions) <> 0 Then Begin
          fError := 'conditional uses clause';
          Exit;
        End;
        If fToken = 'uses' Then Begin
          InUses := True;
          Continue;
        End;
        Insert(fTokenStart, 'uses ucoverer; ', -1);
        Section := secCode;
      End
      Else Begin
        // Interface of the unit
        // Methods of generic types can only use units of the interface, so prefer this
        If fToken = 'implementation' Then
          ImplementationUses := UsesPos = 0;
        If ((fToken = 'interface') And (Prev <> '=')) Or
          ((fToken = 'implementation') And ImplementationUses) Then Begin
          UsesPos := fPos;
          UsesText := ' uses ucoverer;';
          If Length(Conditions) <> 0 Then UsesPos := 0;
        End;
        If fToken = 'uses' Then Begin
          InUses := True;
          UsesPos := fPos;
          UsesText := ' ucoverer, ';
          If Length(Conditions) <> 0 Then UsesPos := 0;
        End;
        If fToken = 'implementation' Then
          Section := secCode;
        Prev := fToken;
        Continue;
      End;
    End;

    If (fToken = 'uses') And (Prev = 'implementation') Then Begin
      InUses := True;
      If ImplementationUses Then Begin
        UsesPos := fPos;
        UsesText := ' ucoverer, ';
        If Length(Conditions) <> 0 Then UsesPos := 0;
      End;
      Prev := fToken;
      Continue;
    End;

    Case Frames[Top].Kind Of
      fkHeader: HandleHeader;

      fkBase, fkMethod: Begin
          If (Frames[Top].Kind = fkMethod) And Frames[Top].Open Then Begin
            // ; overload; cdecl; external 'lib' name 'method';
            If IsToken(['var', 'const', 'type', 'label', 'threadvar', 'resourcestring', 'begin',
              'asm', 'procedure', 'function', 'constructor', 'destructor', 'operator', 'class',
                'generic', 'exports', 'initialization', 'finalization', 'end']) Then
              Frames[Top].Open := False
            Else If IsToken(['external', 'forward']) Then
              Frames[Top].NoBody := True;
            If Frames[Top].NoBody And ((fToken = ';') Or Not Frames[Top].Open) Then
              Pop;
            If (Frames[Top].Kind = fkMethod) And Frames[Top].Open Then Begin
              Prev := fToken;
              Continue;
            End;
          End;

          If IsToken(['initialization', 'finalization', 'end']) Then
            While Frames[Top].Kind = fkMethod Do Pop; // Methods without body

          If IsToken(['procedure', 'function', 'constructor', 'destructor', 'operator']) Then Begin
            // Not for "p: procedure", "t = function", "reference to procedure", "array of procedure"
            If (Prev <> ':') And (Prev <> '=') And (Prev <> 'to') And (Prev <> 'of') And
              (Prev <> '(') And (Prev <> ',') And (Prev <> ':=') And
              ((fToken <> 'operator') Or fNestedComments Or (Prev = 'class')) Then
              StartMethod;
          End
          Else If (fToken = 'record') Or ((fToken = 'helper') And (Prev = '= type')) Or
            (((Prev = '=') Or (Prev = 'packed') Or (Prev = 'bitpacked')) And
            IsToken(['class', 'object', 'interface', 'dispinterface', 'objcclass', 'objcprotocol', 'objccategory'])) Then
            Push(fkRecord, Frames[Top].Method)
          Else If IsToken(['begin', 'asm']) Then Begin
            If Frames[Top].Kind = fkMethod Then
              StartBody
            Else If IsProgram Then Begin
              Push(fkMain, -1);
              If fToken = 'begin' Then
                Insert(fPos, InitCode, -1);
            End
            Else
              Push(fkBlock, -1);
            fInAsm := fToken = 'asm';
          End
          Else If IsToken(['case', 'try']) Then
            Push(fkBlock, -1)
          Else If fToken = 'end' Then Begin
            // Only "end." is the end, everything else was not understood
            k := fTokenStart;
            NextToken;
            Finished := (Frames[Top].Kind = fkBase) And (fToken = '.');
            If IsProgram And Not HasInit Then // A library does not need a "begin"
              Insert(k, 'Begin ' + InitCode, -1);
            Break;
          End
          Else If IsProgram And (fToken = 'initialization') Then Begin
            Insert(fPos, InitCode, -1);
            HasInit := True;
          End;
        End;

      fkRecord: Begin
          If Frames[Top].Open Then Begin
            // class of TFoo; class; class(TFoo); generic T<A: record>
            If (fToken = '(') Then Inc(Frames[Top].Parens);
            If (fToken = ')') Then Dec(Frames[Top].Parens);
            If ((fToken = 'of') And (Prev = 'class')) Or
              ((Frames[Top].Parens = 0) And (fToken = ';')) Or
              ((Prev = 'record') And IsToken(['>', ','])) Or
              (Frames[Top].Parens < 0) Then Begin
              Pop;
              Prev := fToken;
              Continue;
            End;
            If (Frames[Top].Parens = 0) And (fToken[1] In ['a'..'z', '_', '&']) And
              Not IsToken(['abstract', 'sealed', 'external', 'name', 'helper', 'for']) Then
              Frames[Top].Open := False;
          End;
          If fToken = 'end' Then
            Pop
          Else If (fToken = 'record') Or ((fToken = 'helper') And (Prev = '= type')) Or
            (((Prev = '=') Or (Prev = 'packed') Or (Prev = 'bitpacked')) And
            IsToken(['class', 'object', 'interface'])) Then
            Push(fkRecord, Frames[Top].Method);
        End;

      fkBody, fkBlock, fkMain: Begin
          If IsToken(['begin', 'case', 'try', 'asm']) Then Begin
            Push(fkBlock, Frames[Top].Method);
            fInAsm := fToken = 'asm';
          End
          Else If (fToken = 'record') Then
            Push(fkRecord, Frames[Top].Method)
          Else If fToken = 'end' Then Begin
            fInAsm := False;
            Case Frames[Top].Kind Of
              fkBody: FinishBody;
              fkBlock: Begin
                  Pop;
                  // "begin .. end." is allowed instead of "initialization .. end."
                  If (Top = 0) And (Copy(fSource, fPos, 1) = '.') Then Begin
                    Finished := True;
                    Break;
                  End;
                End;
              fkMain: Begin
                  Insert(fTokenStart, ';ucoverer.FinalizeProject();', -1);
                  Pop;
                  NextToken;
                  Finished := fToken = '.';
                  Break;
                End;
            End;
          End;
        End;
    End;
    If (fToken = 'type') And (Prev = '=') Then
      Prev := '= type' // "= type helper for" is like a record
    Else
      Prev := fToken;
  Until False;

  If Not Finished Then Begin
    fError := 'begin / end do not match, maybe a part of the source is in an include file';
    Exit;
  End;

  For k := 0 To High(Methods) Do
    If Methods[k].Bodies > 0 Then Begin
      If Methods[k].IsAsm Then
        fSkipped.Add(Methods[k].Name + ' (assembler)')
      Else If Methods[k].Invalid Then
        fSkipped.Add(Methods[k].Name + ' (begin / end depends on {$IFDEF})')
      Else If fMethods.IndexOf(Methods[k].Name) = -1 Then Begin
        fMethods.Add(Methods[k].Name);
        Inc(fMethodCount);
      End;
    End;

  If Not IsProgram Then Begin
    If fMethodCount = 0 Then Exit; // Nothing to measure
    If Not HasCoverer Then Begin
      If UsesPos = 0 Then Begin
        fError := 'conditional uses clause';
        Exit;
      End;
      Insert(UsesPos, UsesText, -1);
    End;
  End;

  Result := '';
  Copied := 1;
  For k := 0 To High(Insertions) Do Begin
    If (Insertions[k].Method >= 0) And (Methods[Insertions[k].Method].Invalid Or
      Methods[Insertions[k].Method].IsAsm) Then Continue;
    Result := Result + Copy(fSource, Copied, Insertions[k].Position - Copied) + Insertions[k].Text;
    Copied := Insertions[k].Position;
  End;
  Result := Result + Copy(fSource, Copied, Length(fSource));
End;

Function TMeasureCode.AddMeasuring(Const aSource, aUnitName,
  aSettingsFile: String; aMethods: TStrings): String;
Var
  Removed, Damaged: Integer;
  Names: TStringList;
Begin
  fSource := aSource;
  fUnitName := aUnitName;
  fMethodCount := 0;
  fSkipped.Clear;
  fError := '';
  Names := TStringList.Create;
  Try
    fMethods := Names;
    Result := ScanSource(aSettingsFile);
    // The most important property: Removing has to give exactly the original source
    If (fError = '') And (RemoveMeasuring(Result, Removed, Damaged) <> aSource) Then
      fError := 'measuring code could not be removed again';
    If fError = '' Then
      aMethods.AddStrings(Names)
    Else Begin
      Result := aSource;
      fMethodCount := 0;
      fSkipped.Clear;
    End;
  Finally
    fMethods := Nil;
    Names.Free;
  End;
End;

End.
