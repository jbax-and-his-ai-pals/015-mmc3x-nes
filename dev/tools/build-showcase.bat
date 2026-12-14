@echo off
setlocal
set "CC65=C:\tools\cc65\bin"
set "DEV=%~dp0.."
set "ROOT=%~dp0..\.."
if not exist "%DEV%\showcase\build" mkdir "%DEV%\showcase\build"
if not exist "%ROOT%\build" mkdir "%ROOT%\build"
if not exist "%ROOT%\play" mkdir "%ROOT%\play"
python "%DEV%\showcase\mkchr.py" || exit /b 1
"%CC65%\ca65.exe" -g "%DEV%\showcase\main.s" -o "%DEV%\showcase\build\main.o" || exit /b 1
"%CC65%\ld65.exe" -C "%DEV%\showcase\showcase.cfg" --dbgfile "%ROOT%\build\showcase.dbg" "%DEV%\showcase\build\main.o" -o "%ROOT%\build\showcase.nes" || exit /b 1
copy /y "%ROOT%\build\showcase.nes" "%ROOT%\play\showcase.nes" >nul
echo built build\showcase.nes (copied to play\showcase.nes)
