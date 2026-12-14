@echo off
rem Builds the Mmc3x test ROM: build\mmc3xtest.nes (and copies to play\mmc3xtest.nes)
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
ld65 -C mmc3xtest.cfg -o "%ROOT%\build\mmc3xtest.nes" --dbgfile "%ROOT%\build\mmc3xtest.dbg" build\main.o || (popd & exit /b 1)
popd
copy /y "%ROOT%\build\mmc3xtest.nes" "%ROOT%\play\mmc3xtest.nes" >nul
echo built build\mmc3xtest.nes (copied to play\mmc3xtest.nes)
