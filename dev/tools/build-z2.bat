@echo off
rem Builds retrofit\z2 with cc65 via Git Bash. Needs the user's Zelda II ROM as roms\z2.nes (or roms\*elda*.nes).
rem Output: build\Zelda2Reassembled.nes
setlocal enabledelayedexpansion
set "PATH=C:\tools\cc65\bin;C:\Program Files\Git\bin;%PATH%"
set "DEV=%~dp0.."
set "ROOT=%~dp0..\.."
set "SRC="
for %%f in ("%DEV%\roms\z2.nes" "%DEV%\roms\*elda*.nes") do if not defined SRC if exist "%%~f" set "SRC=%%~f"
if not defined SRC (echo No Zelda II ROM found in dev\roms\ & exit /b 1)
pushd "%DEV%\retrofit\z2" || exit /b 1
copy /y "!SRC!" Zelda2.nes >nul
bash rip-chr.sh || (popd & exit /b 1)
bash build.sh || (popd & exit /b 1)
move /y Zelda2Reassembled.nes "%ROOT%\build\" >nul
del /q Zelda2.nes Zelda2Unheadered.nes 2>nul
popd
