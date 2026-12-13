@echo off
rem Builds the Mmc6x test ROM: build\mmc6test.nes (and copies to play\mmc6test.nes)
setlocal
set "DEV=%~dp0.."
set "ROOT=%~dp0..\.."
set "PATH=C:\tools\cc65\bin;%PATH%"
if not exist "%DEV%\testrom\build" mkdir "%DEV%\testrom\build"
if not exist "%ROOT%\build" mkdir "%ROOT%\build"
if not exist "%ROOT%\play" mkdir "%ROOT%\play"
python "%DEV%\testrom\mkchr.py" "%DEV%\testrom\build\chr.bin" || exit /b 1
pushd "%DEV%\testrom"
ca65 -g -o build\main.o main.s || (popd & exit /b 1)
ld65 -C mmc6test.cfg -o "%ROOT%\build\mmc6test.nes" --dbgfile "%ROOT%\build\mmc6test.dbg" build\main.o || (popd & exit /b 1)
popd
copy /y "%ROOT%\build\mmc6test.nes" "%ROOT%\play\mmc6test.nes" >nul
echo built build\mmc6test.nes (copied to play\mmc6test.nes)
