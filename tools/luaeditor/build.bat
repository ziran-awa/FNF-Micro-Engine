@echo off
rem ===================================================================
rem  Compile the Lua editor (C# WinForms, .NET Framework 4.x).
rem
rem  Double-click this file. Or, from the game, the "External editor"
rem  button runs:  build.bat quiet
rem
rem  IMPORTANT: this file MUST keep CRLF line endings. cmd.exe parses
rem  LF-only batch files badly - multi-line blocks break and the window
rem  closes before reaching "pause", which looks like nothing happened.
rem  Keep it ASCII-only too, so no code page can mangle it.
rem
rem  Output: LuaEditor.exe next to this file, compiler log in build.log.
rem ===================================================================
setlocal EnableExtensions
cd /d "%~dp0"

set "QUIET="
if /i "%~1"=="quiet" set "QUIET=1"

set "LOG=%~dp0build.log"
if exist "%LOG%" del /q "%LOG%" >nul 2>nul

rem v4.0.30319 is the fixed folder for every .NET Framework 4.x.
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if exist "%CSC%" goto have_csc
set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if exist "%CSC%" goto have_csc
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v3.5\csc.exe"
if exist "%CSC%" goto have_csc
set "CSC=%WINDIR%\Microsoft.NET\Framework\v3.5\csc.exe"
if exist "%CSC%" goto have_csc

echo [X] csc.exe not found. .NET Framework 4.x is required.
echo [X] csc.exe not found> "%LOG%"
set "CODE=1"
goto failed

:have_csc
if defined QUIET goto compile
echo [1/3] compiler: %CSC%
echo [2/3] compiling LuaEditor.cs ...

:compile
rem No line continuation carets here on purpose: they are the first thing
rem cmd.exe mis-reads in a file with wrong line endings.
"%CSC%" /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 /out:LuaEditor.exe /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll LuaEditor.cs > "%LOG%" 2>&1
set "CODE=%ERRORLEVEL%"
if not "%CODE%"=="0" goto failed

if exist "%~dp0LuaEditor.exe" goto ok

rem Compiler said 0 but produced nothing: treat as a failure, do not
rem report success for an exe that cannot be started.
set "CODE=1"
echo [X] compiler reported success but LuaEditor.exe is missing.> "%LOG%"
goto failed

:ok
if defined QUIET exit /b 0

echo.
echo [3/3] OK: %~dp0LuaEditor.exe
echo.
echo In game: Debug menu -^> Lua script editor -^> External editor (F9)
echo Launching it once as a smoke test. Close the window when done.
start "" "%~dp0LuaEditor.exe"
echo.
pause
exit /b 0

:failed
if defined QUIET exit /b %CODE%
echo.
echo [X] Build failed (exit %CODE%).
echo ---- compiler output ------------------------------
type "%LOG%"
echo ----------------------------------------------------
echo Full log: %LOG%
echo.
echo Nothing was changed. Fix the error above and run this file again.
pause
exit /b %CODE%
