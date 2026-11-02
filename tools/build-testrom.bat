@echo off
rem Builds the Mmc6x test ROM: out\mmc6test.nes (and out\mmc6test.dbg for Mesen's debugger)
setlocal
set "ROOT=%~dp0.."
set "PATH=C:\tools\cc65\bin;%PATH%"
if not exist "%ROOT%\testrom\build" mkdir "%ROOT%\testrom\build"
python "%ROOT%\testrom\mkchr.py" "%ROOT%\testrom\build\chr.bin" || exit /b 1
pushd "%ROOT%\testrom"
ca65 -g -o build\main.o main.s || (popd & exit /b 1)
ld65 -C mmc6test.cfg -o "%ROOT%\out\mmc6test.nes" --dbgfile "%ROOT%\out\mmc6test.dbg" build\main.o || (popd & exit /b 1)
popd
echo built out\mmc6test.nes
