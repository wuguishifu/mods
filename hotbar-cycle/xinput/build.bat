@echo off
rem Builds bin\xinput1_3.dll. /MD shares the UCRT with UE4SS so Lua sees HOTBARCYCLE_TAPS.
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cd /d "%~dp0.."
if not exist bin mkdir bin
cl /nologo /O2 /W4 /MD /LD xinput\xinput1_3.c /Fobin\ /Febin\xinput1_3.dll /link /DEF:xinput\xinput1_3.def || exit /b 1
del /q bin\xinput1_3.obj bin\xinput1_3.exp bin\xinput1_3.lib 2>nul
