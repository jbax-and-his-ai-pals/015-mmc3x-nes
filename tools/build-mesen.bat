@echo off
rem Builds Mesen2 Release x64 with VS 2026 Build Tools, without editing project files:
rem  - native projects: MSBuild from VS with PlatformToolset=v145 override (the sln's UI project is skipped here,
rem    because VS Build Tools' MSBuild has no .NET SDK resolver)
rem  - UI (C#): `dotnet build` from the .NET 8 SDK
setlocal
set "MSB=C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\MSBuild\Current\Bin\MSBuild.exe"
set "ROOT=%~dp0.."
set "SLN=%ROOT%\mesen2\"
rem Connector rule (spec v0.2 section 1): the Mmc6x mapper may only forward ReadRam/WriteRam/PeekRam to the PPU
python "%ROOT%\tools\check-connector.py" || exit /b 1
set "NATIVE=/m /nologo /v:m /p:Configuration=Release /p:Platform=x64 /p:PlatformToolset=v145 /p:WindowsTargetPlatformVersion=10.0.26100.0 /p:SolutionDir=%SLN%"
"%MSB%" "%SLN%InteropDLL\InteropDLL.vcxproj" %NATIVE% || exit /b 1
"%MSB%" "%SLN%Windows\Windows.vcxproj" %NATIVE% || exit /b 1
dotnet build "%SLN%UI\UI.csproj" -c Release -p:Platform=x64 -p:SolutionDir=%SLN% -nologo -v:m || exit /b 1
