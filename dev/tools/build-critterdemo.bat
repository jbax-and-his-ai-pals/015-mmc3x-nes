@echo off
setlocal
set "CC65=C:\tools\cc65\bin"
set "DEV=%~dp0.."
set "ROOT=%~dp0..\.."
if not exist "%DEV%\critterdemo\build" mkdir "%DEV%\critterdemo\build"
if not exist "%ROOT%\build" mkdir "%ROOT%\build"
if not exist "%ROOT%\play" mkdir "%ROOT%\play"
python "%DEV%\critterdemo\mkchr.py" || exit /b 1
"%CC65%\ca65.exe" -g "%DEV%\critterdemo\main.s" -o "%DEV%\critterdemo\build\main.o" || exit /b 1
"%CC65%\ld65.exe" -C "%DEV%\critterdemo\critter.cfg" --dbgfile "%ROOT%\build\critterdemo.dbg" "%DEV%\critterdemo\build\main.o" -o "%ROOT%\build\critterdemo.nes" || exit /b 1
copy /y "%ROOT%\build\critterdemo.nes" "%ROOT%\play\critterdemo.nes" >nul
echo built build\critterdemo.nes (copied to play\critterdemo.nes)
