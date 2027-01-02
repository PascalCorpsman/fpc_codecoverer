# FPC CodeCoverer

There are multiple reasons to measure how much code was executed during a specific application run; the most important one is unit testing. As I was not able to find an application for measuring code coverage, I gave it a try and implemented this one.

> ! Attention ! <br>
> This project is in a prototype state, which means that large parts of the codebase are currently "vibe coded" to test the principles and feasibility. The plan is to rework the complete codebase after its usefulness has been proven.


The FPCUnit demo's `CoverTest` fails when `Test3` leaves `TDut.Method3` uncalled:
![FPCUnit: five tests run, one failure with 92% method coverage](doc/unittest_fail.png)

Uncomment the assertion in `Test3` in [testcase1.pas](demos/unittest/testcase1.pas) and rebuild the demo to reach 100% method coverage and pass all tests:
![FPCUnit: all five tests pass, including CoverTest](doc/unittest_pass.png)

To measure code coverage, you need multiple steps:

1. automatically instrument the codebase to be measured with special measuring code
2. run the code that needs to be measured and record data
3. analyze the measured data
4. repeat steps 1-3 until goals are reached

This repository contains everything needed to fulfill these steps.

## Step by step

1. Compile [cli/CodeCoverrer.lpi](cli) and [visualizer/CCV_Visualizer.lpi](visualizer) with Lazarus (or `lazbuild`).
2. Prepare your own project `myproject.lpi` (only once):
   - add the folder [lib](lib) of this repository to *Project options -> Compiler options -> Paths -> Other unit files*
   - all units that should be measured have to be part of the project (*Project -> Project Inspector*)
   - commit or save your sources, just to be on the safe side
3. Add the measuring code to the sources:
   ```
   CodeCoverrer myproject.lpi add
   ```
4. Compile and run your project, use the functions that should be measured and close it. When the application is closed, the recording is stored in `myproject.ccv` (next to `myproject.lpi`).
5. Open `myproject.ccv` with the [CCV_Visualizer](visualizer). It shows which methods were called, how often and how long.
6. Remove the measuring code, the sources are byte for byte the same as before:
   ```
   CodeCoverrer myproject.lpi del
   ```

### Let Lazarus do steps 3 and 6

Enter the two calls in *Project options -> Compiler options -> Compiler commands*, then the measuring code is only in the sources while they are compiled. This works on Linux and Windows:

| | Command |
| --- | --- |
| Execute before | `../../cli/CodeCoverrer$(ExeExt) myproject.lpi add` |
| Execute after | `../../cli/CodeCoverrer$(ExeExt) myproject.lpi del` |

The path is relative to the project. If the compiler stops with an error, "Execute after" is not called and the measuring code stays in the sources until the next successful compile or until you call `del`.

Both [demos](demos) are configured like this, compile the cli first and then a demo:

| Demo | content |
| --- | --- |
| [demos/guitest](demos/guitest) | application with two buttons, press them, close the application and open `project1.ccv` with the visualizer |
| [demos/unittest](demos/unittest) | FPCUnit project with a test that fails as long as not all methods are called (see `CoverTest` in `testcase1.pas`) |

The same steps for the command line (Linux) are in the `*.sh` files of the demos.

## What is measured, and what not

`CodeCoverrer add` inserts the calls between the comments `{CCV+}` and `{CCV-}` without adding a line, so line numbers and breakpoints stay valid:

```pascal
Procedure Methode1;
Begin{CCV+}ucoverer.EnterMethod('unit1', 'Methode1');Try{CCV-}
  sleep(5);
{CCV+};Finally ucoverer.LeaveMethod('unit1', 'Methode1');End;{CCV-}End;
```

- Measured is if a method is called, not which lines of it. `exit`, exceptions, recursion and multiple threads are supported.
- Overloaded methods are counted separately (`Name`, `Name#2`, ..).
- Not measured are assembler methods, code in include files (`{$I ...}`) and units that are not compiled with `{$MODE objfpc}` or `{$MODE delphi}`. `CodeCoverrer add` lists what it could not measure.
- A method that is inside of an `{$IFDEF}` which is not active is counted as "not called".
- The recording is written when the application is closed. If it is killed (e.g. *Run -> Stop* in Lazarus) there is no recording.
- After 1,000,000 events only methods that were not called before are recorded, this keeps the coverage correct and the file small.
- Sources with measuring code of version 0.01 can be cleaned with `CodeCoverrer myproject.lpi delold`.

## Folders in this repository

| Folder | content |
| --- | --- |
| [cli](cli) | tool used to automatically add or remove the measuring code from the codebase |
| [demos](demos) | demos that show integration and usage |
| [doc](doc) | folder for storing documentation images |
| [lib](lib) | library that is included in the application to measure during runtime |
| [visualizer](visualizer) | application to visualize a recorded trace |