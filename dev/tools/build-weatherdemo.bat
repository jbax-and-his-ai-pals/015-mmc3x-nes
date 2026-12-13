@echo off
setlocal
set "CC65=C:\tools\cc65\bin"
set "DEV=%~dp0.."
set "ROOT=%~dp0..\.."
if not exist "%DEV%\weatherdemo\build" mkdir "%DEV%\weatherdemo\build"
if not exist "%ROOT%\build" mkdir "%ROOT%\build"
if not exist "%ROOT%\play" mkdir "%ROOT%\play"
python "%DEV%\weatherdemo\mkchr.py" || exit /b 1
"%CC65%\ca65.exe" -g "%DEV%\weatherdemo\main.s" -o "%DEV%\weatherdemo\build\main.o" || exit /b 1
"%CC65%\ld65.exe" -C "%DEV%\weatherdemo\weather.cfg" --dbgfile "%ROOT%\build\weatherdemo.dbg" "%DEV%\weatherdemo\build\main.o" -o "%ROOT%\build\weatherdemo.nes" || exit /b 1
copy /y "%ROOT%\build\weatherdemo.nes" "%ROOT%\play\weatherdemo.nes" >nul
echo built build\weatherdemo.nes (copied to play\weatherdemo.nes)
