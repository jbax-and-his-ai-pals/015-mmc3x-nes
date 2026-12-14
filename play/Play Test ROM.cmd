@echo off
setlocal
set "ROOT=%~dp0.."
set "MESEN=%ROOT%\dev\mesen2\bin\win-x64\Release\Mesen.exe"
if not exist "%MESEN%" set "MESEN=%ROOT%\build\mesen-test\Mesen.exe"
if not exist "%MESEN%" (
  echo Mesen.exe not found. Run dev\tools\build-mesen.bat first.
  pause
  exit /b 1
)
if not exist "%~dp0mmc3xtest.nes" call "%ROOT%\dev\tools\build-testrom.bat" || exit /b 1
start "" "%MESEN%" "%~dp0mmc3xtest.nes"
