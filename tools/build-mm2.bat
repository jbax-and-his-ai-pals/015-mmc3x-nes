@echo off
rem Builds retrofit\mm2 with cc65 (no make needed). Output: out\mm2.nes (+ out\mm2.map)
setlocal
set "PATH=C:\tools\cc65\bin;%PATH%"
set "ROOT=%~dp0.."
pushd "%ROOT%\retrofit\mm2" || exit /b 1
rem 1) convert every "x.bmp x.chr" pair listed in the Makefile
python -I "%~dp0mm2-gfx.py" Makefile || (popd & exit /b 1)
rem 2) assemble + link, same as the Makefile
ca65 header.asm || (popd & exit /b 1)
ca65 main.asm || (popd & exit /b 1)
ld65 -C mm2.cfg header.o main.o -o "%ROOT%\out\mm2.nes" -m "%ROOT%\out\mm2.map" || (popd & exit /b 1)
del /q header.o main.o 2>nul
popd
