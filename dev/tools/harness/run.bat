@echo off
rem Usage: run.bat <game: mm2|z2> <out.csv> [frames] [savestate.mss] [input.txt]
rem Runs tools\harness\baseline.lua headless in the stock Mesen snapshot (emu-stock\).
setlocal
set "ROOT=%~dp0..\.."
set "HARNESS_OUT=%~2"
set "HARNESS_FRAMES=%~3"
if "%HARNESS_FRAMES%"=="" set "HARNESS_FRAMES=3600"
set "HARNESS_STATE=%~4"
set "HARNESS_INPUT=%~5"
"%ROOT%\emu-stock\Mesen.exe" --testRunner --doNotSaveSettings --debug.scriptWindow.allowIoOsAccess=true --timeout=600 "%ROOT%\tools\harness\baseline.lua" "%ROOT%\roms\%~1.nes"
