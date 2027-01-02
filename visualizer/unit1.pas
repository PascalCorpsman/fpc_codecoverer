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
Unit Unit1;

{$MODE objfpc}{$H+}

Interface

Uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, Grids, LCLType, TAGraph, TASeries, TATextElements, uprojectsettings;

Type

  TMethodStatistic = Record
    UnitName: String;
    MethodName: String;
    CallCount: Integer;
    TotalMicroseconds: Int64; // Including the called methods
  End;

  { TForm1 }

  TForm1 = Class(TForm)
    Button1: TButton;
    Button2: TButton;
    Button3: TButton;
    Chart1: TChart;
    ComboBox1: TComboBox;
    ComboBox2: TComboBox;
    Edit1: TEdit;
    FTraceSeries: TLineSeries;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    Memo1: TMemo;
    OpenDialog1: TOpenDialog;
    PageControl1: TPageControl;
    Panel1: TPanel;
    Panel2: TPanel;
    Panel3: TPanel;
    Panel4: TPanel;
    ProgressBar1: TProgressBar;
    Splitter1: TSplitter;
    StringGrid1: TStringGrid;
    StringGrid2: TStringGrid;
    TabSheet1: TTabSheet;
    TabSheet2: TTabSheet;
    TabSheet3: TTabSheet;
    Procedure Button1Click(Sender: TObject);
    Procedure Button2Click(Sender: TObject);
    Procedure Button3Click(Sender: TObject);
    Procedure Chart1AxisList0MarkToText(Var AText: String; AMark: Double);
    Procedure Chart1AxisList1MarkToText(Var AText: String; AMark: Double);
    Procedure ComboBox1Change(Sender: TObject);
    Procedure FilterChange(Sender: TObject);
    Procedure FormDropFiles(Sender: TObject; Const FileNames: Array Of String);
    Procedure FormKeyDown(Sender: TObject; Var Key: Word; Shift: TShiftState);
    Procedure FormShow(Sender: TObject);
    Procedure GridCompareCells(Sender: TObject; ACol, ARow, BCol, BRow: Integer;
      Var Result: Integer);
    Procedure GridPrepareCanvas(sender: TObject; aCol, aRow: Integer;
      aState: TGridDrawState);
    Procedure StringGrid1Selection(Sender: TObject; aCol, aRow: Integer);
  private
    FProjectSettings: TProjectSettings;
    FCurrentFileName: String;
    FStatistics: Array Of TMethodStatistic; // Same index as FProjectSettings.GetMethod
    FSelectedUnit: String; // '' = all
    FMethodNamesByLevel: TStringList;
    FMethodLevelLookup: TStringList; // Sorted, Object = Level
    FTraceMismatchCount: Integer;
    FTraceMismatchDetails: TStringList;

    Procedure PopulateMethodComboBox;
    Function GetSelectedRootMethod: String;
    Procedure LoadCVVFile(Const AFileName: String);
    Procedure ShowCoverage;
    Procedure ShowUnits;
    Procedure ShowMethods;
    Function GetOrAddMethodLevel(Const AFullName: String): Integer;
    Procedure PrepareMethodLevelMapping(Const ARootMethodFullName: String);
    Procedure BuildTraceChart(Const ARootMethodFullName: String);
    Procedure BuildStatistics;
  public
    Constructor Create(TheOwner: TComponent); override;
    Destructor Destroy; override;
  End;

Var
  Form1: TForm1;

Implementation

{$R *.lfm}

Const
  ROOT_METHOD = 'Application.Start';
  ALL_UNITS = '(all units)';
  STATUS_CALLED = 'called';
  STATUS_NOT_CALLED = 'not called';
  MAX_POINTS = 100000; // More points can not be drawn in a reasonable time

  FILTER_CALLED = 1; // Index in ComboBox2
  FILTER_NOT_CALLED = 2;

Function CountText(ACount: Integer; Const AName: String): String;
Begin
  Result := IntToStr(ACount) + ' ' + AName;
  If ACount <> 1 Then Result := Result + 's';
End;

Function DurationText(AMicroseconds: Int64): String;
Begin
  If AMicroseconds < 1000000 Then
    Result := FormatFloat('0.0', AMicroseconds / 1000) + ' ms'
  Else
    Result := FormatFloat('0.0', AMicroseconds / 1000000) + ' s';
End;

{ TForm1 }

Constructor TForm1.Create(TheOwner: TComponent);
Begin
  Inherited Create(TheOwner);
  FProjectSettings := TProjectSettings.Create;
  FCurrentFileName := '';
  FMethodNamesByLevel := TStringList.Create;
  FMethodLevelLookup := TStringList.Create;
  FMethodLevelLookup.Sorted := True;
  FTraceMismatchDetails := TStringList.Create;
  FTraceMismatchCount := 0;

  FTraceSeries.Title := 'Trace';
  FTraceSeries.ShowPoints := False;
  FTraceSeries.LinePen.Width := 3;
  FTraceSeries.LinePen.Color := $00B5702B;
  FTraceSeries.LineType := ltStepXY;

  If Chart1.AxisList.Count > 0 Then
    Chart1.AxisList[0].OnMarkToText := @Chart1AxisList0MarkToText;
  If Chart1.AxisList.Count > 1 Then Begin
    Chart1.AxisList[1].OnMarkToText := @Chart1AxisList1MarkToText;
    Chart1.AxisList[1].Marks.LabelFont.Orientation := 300;
  End;

  // Y axis represents discrete method levels, not continuous values.
  Chart1.LeftAxis.Marks.AtDataOnly := True;
  Chart1.LeftAxis.Marks.Format := '0';
  Chart1.LeftAxis.Marks.OverlapPolicy := opHideNeighbour;
  Chart1.LeftAxis.Grid.Visible := True;
  Chart1.LeftAxis.Minors.Clear;

  Label3.Font.Style := [fsBold];
  TabSheet3.TabVisible := False;
  ShowCoverage;
End;

Destructor TForm1.Destroy;
Begin
  FreeAndNil(FMethodLevelLookup);
  FreeAndNil(FMethodNamesByLevel);
  FreeAndNil(FTraceMismatchDetails);
  FreeAndNil(FProjectSettings);
  Inherited Destroy;
End;

Procedure TForm1.PopulateMethodComboBox;
Var
  i: Integer;
Begin
  ComboBox1.Items.BeginUpdate;
  Try
    ComboBox1.Items.Clear;
    ComboBox1.Items.Add(ROOT_METHOD);
    // A method that was not called has no timeline
    For i := 0 To High(FStatistics) Do
      If FStatistics[i].CallCount > 0 Then
        ComboBox1.Items.Add(FStatistics[i].UnitName + '.' + FStatistics[i].MethodName);
  Finally
    ComboBox1.Items.EndUpdate;
  End;
End;

Function TForm1.GetSelectedRootMethod: String;
Begin
  If (ComboBox1.ItemIndex >= 0) And (ComboBox1.ItemIndex < ComboBox1.Items.Count) Then
    Result := Trim(ComboBox1.Items[ComboBox1.ItemIndex])
  Else
    Result := Trim(ComboBox1.Text);

  If Result = '' Then
    Result := ROOT_METHOD;
End;

Procedure TForm1.Chart1AxisList0MarkToText(Var AText: String; AMark: Double);
Var
  LevelIndex: Integer;
Begin
  LevelIndex := Round(AMark);
  If (LevelIndex >= 0) And (LevelIndex < FMethodNamesByLevel.Count) And
    (Abs(AMark - LevelIndex) < 1E-9) Then
    AText := FMethodNamesByLevel[LevelIndex]
  Else
    AText := '';
End;

Procedure TForm1.Chart1AxisList1MarkToText(Var AText: String; AMark: Double);
Begin
  // Keep labels compact to reduce overlap on dense traces.
  AText := FormatFloat('0.###', AMark);
End;

Procedure TForm1.ComboBox1Change(Sender: TObject);
Begin
  BuildTraceChart(GetSelectedRootMethod);
End;

Procedure TForm1.FilterChange(Sender: TObject);
Begin
  ShowMethods;
End;

Procedure TForm1.FormDropFiles(Sender: TObject; Const FileNames: Array Of String);
Begin
  If Length(FileNames) > 0 Then
    LoadCVVFile(FileNames[0]);
End;

Procedure TForm1.FormKeyDown(Sender: TObject; Var Key: Word; Shift: TShiftState);
Begin
  If (Key = VK_F5) And (Shift = []) Then Begin
    Key := 0;
    Button2.Click;
  End;
  If (Key = VK_O) And (Shift = [ssCtrl]) Then Begin
    Key := 0;
    Button1.Click;
  End;
End;

Var
  once: Boolean = true;

Procedure TForm1.FormShow(Sender: TObject);
Begin
  If once Then Begin
    once := false;
    If ParamCount >= 1 Then
      LoadCVVFile(ParamStr(1));
  End;
End;

Procedure TForm1.GridCompareCells(Sender: TObject; ACol, ARow, BCol,
  BRow: Integer; Var Result: Integer);
Var
  Grid: TStringGrid;
  a, b: String;
  aValue, bValue: Double;
Begin
  Grid := Sender As TStringGrid;
  a := Grid.Cells[ACol, ARow];
  b := Grid.Cells[BCol, BRow];
  If (Grid = StringGrid1) And ((ARow = 1) Or (BRow = 1)) Then Begin
    // "all units" stays always on top
    Result := ARow - BRow;
    If Grid.SortOrder = soDescending Then Result := -Result;
    Exit;
  End;
  // Compare "80 %", "4 / 5" and "1.086" as number
  If TryStrToFloat(Copy(a + ' ', 1, Pos(' ', a + ' ') - 1), aValue) And
    TryStrToFloat(Copy(b + ' ', 1, Pos(' ', b + ' ') - 1), bValue) Then
    Result := Ord(aValue > bValue) - Ord(aValue < bValue)
  Else
    Result := AnsiCompareText(a, b);
End;

Procedure TForm1.GridPrepareCanvas(sender: TObject; aCol, aRow: Integer;
  aState: TGridDrawState);
Var
  Grid: TStringGrid;
  s: String;
Begin
  Grid := Sender As TStringGrid;
  If aRow < Grid.FixedRows Then Exit;
  s := Grid.Cells[aCol, aRow];
  If ((Grid = StringGrid1) And (aCol = 2)) Or ((Grid = StringGrid2) And (aCol = 0)) Then Begin
    Grid.Canvas.Font.Color := clBlack;
    If (s = STATUS_CALLED) Or (s = '100 %') Then
      Grid.Canvas.Brush.Color := $00C8EEC8
    Else If (s = STATUS_NOT_CALLED) Or (s = '0 %') Then
      Grid.Canvas.Brush.Color := $00C8C8FF
    Else
      Grid.Canvas.Brush.Color := $00B0ECFF;
  End;
End;

Procedure TForm1.StringGrid1Selection(Sender: TObject; aCol, aRow: Integer);
Begin
  If aRow < 1 Then Exit;
  If StringGrid1.Cells[0, aRow] = ALL_UNITS Then
    FSelectedUnit := ''
  Else
    FSelectedUnit := StringGrid1.Cells[0, aRow];
  ShowMethods;
End;

Procedure TForm1.PrepareMethodLevelMapping(Const ARootMethodFullName: String);
Begin
  FMethodNamesByLevel.Clear;
  FMethodLevelLookup.Clear;

  // Der gewaehlte Root ist immer Level 0 der aktuellen Ansicht.
  GetOrAddMethodLevel(ARootMethodFullName);
End;

Function TForm1.GetOrAddMethodLevel(Const AFullName: String): Integer;
Var
  Index: Integer;
Begin
  If FMethodLevelLookup.Find(LowerCase(AFullName), Index) Then Begin
    Result := Integer(PtrInt(FMethodLevelLookup.Objects[Index]));
    Exit;
  End;

  Result := FMethodNamesByLevel.Count;
  FMethodNamesByLevel.Add(AFullName);
  FMethodLevelLookup.AddObject(LowerCase(AFullName), TObject(PtrInt(Result)));
End;

Procedure TForm1.BuildTraceChart(Const ARootMethodFullName: String);
Var
  Calls: TMethodCallArray;
  i: Integer;
  EventTime: Double;
  CallFullName: String;
  LevelStack: Array Of Integer;
  StackCount: Integer;
  LastTime: Double;
  TraceActive: Boolean;
  TraceThread: Integer;
  HasThreads: Boolean;
Begin
  FTraceSeries.Clear;
  Chart1.ZoomFull;
  PrepareMethodLevelMapping(ARootMethodFullName);

  Calls := FProjectSettings.Calls;
  LastTime := 0;
  StackCount := 0;
  LevelStack := Nil;
  TraceActive := False;
  TraceThread := 0;
  HasThreads := False;
  FTraceSeries.BeginUpdate;
  Try
    For i := 0 To High(Calls) Do Begin
      HasThreads := HasThreads Or (Calls[i].Thread <> 0);
      If FTraceSeries.Count >= MAX_POINTS Then Break;
      // Each thread has its own call stack, show the one that calls the root.
      If TraceActive And (Calls[i].Thread <> TraceThread) Then Continue;

      CallFullName := Calls[i].UnitName + '.' + Calls[i].MethodName;
      If Not TraceActive Then Begin
        If (Not Calls[i].IsEnter) Or (CompareText(CallFullName, ARootMethodFullName) <> 0) Then
          Continue;
        TraceActive := True;
        TraceThread := Calls[i].Thread;
      End;

      // Fuer die Visualisierung brauchen wir strikt steigende X-Werte,
      // sonst entstehen nur senkrechte Spikes bei gleichen Zeitstempeln.
      EventTime := Calls[i].ElapsedMicroseconds / 1000.0;
      If (EventTime <= LastTime) And (FTraceSeries.Count > 0) Then
        EventTime := LastTime + 0.001;
      LastTime := EventTime;

      If Calls[i].IsEnter Then Begin
        If StackCount >= Length(LevelStack) Then
          SetLength(LevelStack, StackCount * 2 + 16);
        LevelStack[StackCount] := GetOrAddMethodLevel(CallFullName);
        Inc(StackCount);
      End
      Else
        Dec(StackCount); // Bei Leave immer den aktuellen Frame entfernen.

      // Im StepXY-Modus erzeugt dieser eine Punkt den gewuenschten
      // horizontalen Verlauf bis EventTime plus vertikalen Levelwechsel.
      If StackCount > 0 Then
        FTraceSeries.AddXY(EventTime, LevelStack[StackCount - 1])
      Else Begin
        FTraceSeries.AddXY(EventTime, 0);
        TraceActive := False;
      End;
    End;
  Finally
    FTraceSeries.EndUpdate;
  End;

  Label6.Caption := 'Drag a rectangle from top left to bottom right to zoom in, drag to top left to zoom out.';
  If FTraceSeries.Count >= MAX_POINTS Then
    Label6.Caption := 'Only the first ' + IntToStr(MAX_POINTS) + ' calls are shown, select another start method to see others.'
  Else If HasThreads And (TraceThread = 0) Then
    Label6.Caption := 'Only the main thread is shown, select a method of another thread as start method to see that thread.';

  Chart1.LeftAxis.Range.UseMin := True;
  Chart1.LeftAxis.Range.UseMax := True;
  Chart1.LeftAxis.Range.Min := 0;
  Chart1.LeftAxis.Range.Max := FMethodNamesByLevel.Count - 1;
  If FMethodNamesByLevel.Count <= 1 Then
    Chart1.LeftAxis.Range.Max := 1;
  Chart1.Invalidate;
End;

(*
 * Calculates number of calls and duration of each method.
 *)

Procedure TForm1.BuildStatistics;
Type
  TStackEntry = Record
    Method: Integer; // Index in FStatistics, -1 = unknown
    FullName: String;
    Start: Int64;
  End;
Var
  Stacks: Array Of Record // One for each thread
    Entries: Array Of TStackEntry;
    Count: Integer;
    Running: Array Of Integer; // How often is the method on the stack (recursion)
  End;
  Calls: TMethodCallArray;
  i, j: Integer;
  CallFullName, Expected: String;

  Procedure AddTraceMismatch(Const AMsg: String);
  Begin
    Inc(FTraceMismatchCount);
    If FTraceMismatchCount <= 1000 Then
      FTraceMismatchDetails.Add(AMsg);
  End;

Begin
  FTraceMismatchCount := 0;
  FTraceMismatchDetails.Clear;
  SetLength(FStatistics, FProjectSettings.GetMethodCount);
  For i := 0 To High(FStatistics) Do Begin
    FStatistics[i].UnitName := FProjectSettings.GetMethod(i).UnitName;
    FStatistics[i].MethodName := FProjectSettings.GetMethod(i).MethodName;
    FStatistics[i].CallCount := 0;
    FStatistics[i].TotalMicroseconds := 0;
  End;

  Stacks := Nil;
  Calls := FProjectSettings.Calls;
  For i := 0 To High(Calls) Do Begin
    If (Calls[i].Thread < 0) Or (Calls[i].Thread > i) Then Continue; // Broken file
    If Calls[i].Thread > High(Stacks) Then
      SetLength(Stacks, Calls[i].Thread + 1);
    If Length(Stacks[Calls[i].Thread].Running) = 0 Then
      SetLength(Stacks[Calls[i].Thread].Running, Length(FStatistics));
    CallFullName := Calls[i].UnitName + '.' + Calls[i].MethodName;

    With Stacks[Calls[i].Thread] Do
      If Calls[i].IsEnter Then Begin
        If Count >= Length(Entries) Then
          SetLength(Entries, Count * 2 + 16);
        j := FProjectSettings.FindMethod(Calls[i].UnitName, Calls[i].MethodName);
        Entries[Count].Method := j;
        Entries[Count].FullName := CallFullName;
        Entries[Count].Start := Calls[i].ElapsedMicroseconds;
        Inc(Count);
        If j >= 0 Then Begin
          Inc(FStatistics[j].CallCount);
          Inc(Running[j]);
        End;
      End
      Else If Count = 0 Then
        AddTraceMismatch('Event ' + IntToStr(i) + ': ' + CallFullName + ' was left, but never entered')
      Else Begin
        Dec(Count);
        Expected := Entries[Count].FullName;
        If CompareText(CallFullName, Expected) <> 0 Then
          AddTraceMismatch('Event ' + IntToStr(i) + ': ' + CallFullName + ' was left, expected ' + Expected);
        j := Entries[Count].Method;
        If j >= 0 Then Begin
          // A recursive method is only measured from the first call to the last return
          Dec(Running[j]);
          If Running[j] = 0 Then
            Inc(FStatistics[j].TotalMicroseconds, Calls[i].ElapsedMicroseconds - Entries[Count].Start);
        End;
      End;
  End;
  For i := 0 To High(Stacks) Do
    If (Stacks[i].Count > 0) And Not FProjectSettings.Truncated Then
      AddTraceMismatch('Thread ' + IntToStr(i) + ': recording ended inside of ' +
        Stacks[i].Entries[Stacks[i].Count - 1].FullName);
End;

Procedure TForm1.ShowUnits;
Var
  Units: TStringList;
  Called, Total: Array Of Integer;
  i, Index: Integer;

  Procedure SetRow(aRow: Integer; Const aName: String; aCalled, aTotal: Integer);
  Var
    Percent: Integer;
  Begin
    Percent := 0;
    // Do not round up, 100 % means that really everything was called
    If aTotal > 0 Then Percent := (aCalled * 100) Div aTotal;
    StringGrid1.Cells[0, aRow] := aName;
    StringGrid1.Cells[1, aRow] := IntToStr(aCalled) + ' / ' + IntToStr(aTotal);
    StringGrid1.Cells[2, aRow] := IntToStr(Percent) + ' %';
  End;

Begin
  Units := TStringList.Create;
  Try
    Called := Nil;
    Total := Nil;
    SetLength(Called, Length(FStatistics) + 1); // Last one = all units
    SetLength(Total, Length(FStatistics) + 1);
    For i := 0 To High(FStatistics) Do Begin
      Index := Units.IndexOf(FStatistics[i].UnitName);
      If Index = -1 Then Index := Units.Add(FStatistics[i].UnitName);
      Inc(Total[Index]);
      Inc(Total[High(Total)]);
      If FStatistics[i].CallCount > 0 Then Begin
        Inc(Called[Index]);
        Inc(Called[High(Called)]);
      End;
    End;

    StringGrid1.BeginUpdate;
    Try
      StringGrid1.RowCount := Units.Count + 2;
      SetRow(1, ALL_UNITS, Called[High(Called)], Total[High(Total)]);
      For i := 0 To Units.Count - 1 Do
        SetRow(i + 2, Units[i], Called[i], Total[i]);
      If StringGrid1.SortColumn >= 0 Then
        StringGrid1.SortColRow(True, StringGrid1.SortColumn);
    Finally
      StringGrid1.EndUpdate;
    End;

    // Keep the selection on reload
    Index := 1;
    For i := 2 To StringGrid1.RowCount - 1 Do
      If (FSelectedUnit <> '') And (StringGrid1.Cells[0, i] = FSelectedUnit) Then Index := i;
    If Index = 1 Then FSelectedUnit := '';
    StringGrid1.Row := Index;
  Finally
    Units.Free;
  End;
End;

Procedure TForm1.ShowMethods;
Var
  i, Row: Integer;
  Filter: String;
  Match: Boolean;
Begin
  Filter := LowerCase(Trim(Edit1.Text));
  StringGrid2.BeginUpdate;
  Try
    StringGrid2.RowCount := Length(FStatistics) + 1;
    Row := 0;
    For i := 0 To High(FStatistics) Do
      With FStatistics[i] Do Begin
        Match := (FSelectedUnit = '') Or (UnitName = FSelectedUnit);
        If (ComboBox2.ItemIndex = FILTER_CALLED) And (CallCount = 0) Then Match := False;
        If (ComboBox2.ItemIndex = FILTER_NOT_CALLED) And (CallCount > 0) Then Match := False;
        If (Filter <> '') And (Pos(Filter, LowerCase(UnitName + '.' + MethodName)) = 0) Then Match := False;
        If Not Match Then Continue;
        Inc(Row);
        If CallCount > 0 Then Begin
          StringGrid2.Cells[0, Row] := STATUS_CALLED;
          StringGrid2.Cells[4, Row] := FormatFloat('0.000', TotalMicroseconds / 1000);
          StringGrid2.Cells[5, Row] := FormatFloat('0.000', TotalMicroseconds / 1000 / CallCount);
        End
        Else Begin
          StringGrid2.Cells[0, Row] := STATUS_NOT_CALLED;
          StringGrid2.Cells[4, Row] := '';
          StringGrid2.Cells[5, Row] := '';
        End;
        StringGrid2.Cells[1, Row] := UnitName;
        StringGrid2.Cells[2, Row] := MethodName;
        StringGrid2.Cells[3, Row] := IntToStr(CallCount);
      End;
    StringGrid2.RowCount := Row + 1;
    If StringGrid2.SortColumn >= 0 Then
      StringGrid2.SortColRow(True, StringGrid2.SortColumn);
  Finally
    StringGrid2.EndUpdate;
  End;
  Label5.Caption := CountText(Row, 'method');
End;

Procedure TForm1.ShowCoverage;
Var
  i, Covered, Total: Integer;
  Calls: TMethodCallArray;
Begin
  Total := Length(FStatistics);
  Covered := 0;
  For i := 0 To Total - 1 Do
    If FStatistics[i].CallCount > 0 Then Inc(Covered);
  Calls := FProjectSettings.Calls;

  ProgressBar1.Max := 100;
  ProgressBar1.Position := 0;
  Label4.Caption := '';
  PageControl1.Visible := Total > 0;
  Panel2.Visible := Total = 0;
  Button2.Enabled := FCurrentFileName <> '';
  Button3.Enabled := Total > 0;

  If FCurrentFileName = '' Then Begin
    Caption := 'CCV Visualizer';
    Label3.Caption := 'No recording loaded';
    Exit;
  End;
  Caption := ExtractFileName(FCurrentFileName) + ' - CCV Visualizer';
  If Total = 0 Then Begin
    Label3.Caption := 'This file contains no methods';
    Label4.Caption := FCurrentFileName;
    Exit;
  End;

  ProgressBar1.Position := (Covered * 100) Div Total;
  Label3.Caption := 'Coverage: ' + FormatFloat('0.0', Trunc(Covered * 1000.0 / Total) / 10) + ' %, ' +
    IntToStr(Covered) + ' of ' + IntToStr(Total) + ' methods were called';
  If Length(Calls) = 0 Then
    Label4.Caption := 'Nothing recorded yet, compile and run the project, then press "Reload".'
  Else Begin
    Label4.Caption := CountText(Total - Covered, 'method') + ' not called, ' +
      CountText(Length(Calls), 'event') + ' in ' +
      DurationText(Calls[High(Calls)].ElapsedMicroseconds) + ', file date ' +
      DateTimeToStr(FileDateToDateTime(FileAge(FCurrentFileName)));
    If FProjectSettings.Truncated Then
      Label4.Caption := 'Too many calls, the recording was limited: number of calls and times are not complete, the coverage is.';
  End;

  TabSheet3.TabVisible := FTraceMismatchCount > 0;
  TabSheet3.Caption := 'Problems (' + IntToStr(FTraceMismatchCount) + ')';
  Memo1.Lines.Assign(FTraceMismatchDetails);
End;

Procedure TForm1.LoadCVVFile(Const AFileName: String);
Var
  RootMethod: String;
Begin
  If Not FileExists(AFileName) Then Begin
    ShowMessage('File not found: ' + AFileName);
    Exit;
  End;

  Screen.Cursor := crHourGlass;
  Try
    // Keep the selected start method on reload
    RootMethod := ROOT_METHOD;
    If FCurrentFileName = AFileName Then
      RootMethod := GetSelectedRootMethod
    Else
      FSelectedUnit := '';
    FCurrentFileName := AFileName;
    FProjectSettings.LoadFromFile(AFileName, True);

    BuildStatistics;
    PopulateMethodComboBox;
    ComboBox1.ItemIndex := ComboBox1.Items.IndexOf(RootMethod);
    If ComboBox1.ItemIndex < 0 Then ComboBox1.ItemIndex := 0;
    BuildTraceChart(GetSelectedRootMethod);
    ShowUnits;
    ShowMethods;
    ShowCoverage;
  Finally
    Screen.Cursor := crDefault;
  End;
End;

Procedure TForm1.Button1Click(Sender: TObject);
Begin
  If OpenDialog1.Execute Then Begin
    LoadCVVFile(OpenDialog1.FileName);
  End;
End;

Procedure TForm1.Button2Click(Sender: TObject);
Begin
  If FCurrentFileName <> '' Then
    LoadCVVFile(FCurrentFileName);
End;

Procedure TForm1.Button3Click(Sender: TObject);
Begin
  PageControl1.ActivePage := TabSheet1;
  StringGrid1.Row := 1; // All units
  FSelectedUnit := '';
  Edit1.Text := '';
  ComboBox2.ItemIndex := FILTER_NOT_CALLED;
  ShowMethods;
End;

End.
