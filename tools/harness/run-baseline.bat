@echo off
rem Runs the 60 s baseline on every savestate present in savestates\ (see tools\harness\README.md for names).
rem Output: out\harness\<name>.csv and out\harness\summary.txt
setlocal enabledelayedexpansion
set "ROOT=%~dp0..\.."
set "H=%ROOT%\tools\harness"
if not exist "%ROOT%\out\harness" mkdir "%ROOT%\out\harness"
del /q "%ROOT%\out\harness\summary.txt" 2>nul
for %%S in ("%ROOT%\savestates\mm2_*.mss" "%ROOT%\savestates\z2_*.mss") do (
  if exist "%%~S" (
    set "N=%%~nS"
    set "G=!N:~0,3!"
    if "!G:~0,2!"=="z2" set "G=z2"
    call "%H%\run.bat" !G! "%ROOT%\out\harness\!N!.csv" 3600 "%%~S" "%H%\input_run60.txt"
    python -I "%H%\summarize.py" "%ROOT%\out\harness\!N!.csv" >> "%ROOT%\out\harness\summary.txt"
  )
)
type "%ROOT%\out\harness\summary.txt"
