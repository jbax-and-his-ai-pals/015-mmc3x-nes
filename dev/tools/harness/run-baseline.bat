@echo off
rem Runs the 60 s baseline on every savestate present in savestates\ (see tools\harness\README.md for names).
rem Output: build\harness\<name>.csv and build\harness\summary.txt
setlocal enabledelayedexpansion
set "DEV=%~dp0..\.."
set "ROOT=%~dp0..\..\.."
set "H=%DEV%\tools\harness"
if not exist "%ROOT%\build\harness" mkdir "%ROOT%\build\harness"
del /q "%ROOT%\build\harness\summary.txt" 2>nul
for %%S in ("%DEV%\savestates\mm2_*.mss" "%DEV%\savestates\z2_*.mss") do (
  if exist "%%~S" (
    set "N=%%~nS"
    set "G=!N:~0,3!"
    if "!G:~0,2!"=="z2" set "G=z2"
    call "%H%\run.bat" !G! "%ROOT%\build\harness\!N!.csv" 3600 "%%~S" "%H%\input_run60.txt"
    python -I "%H%\summarize.py" "%ROOT%\build\harness\!N!.csv" >> "%ROOT%\build\harness\summary.txt"
  )
)
type "%ROOT%\build\harness\summary.txt"
