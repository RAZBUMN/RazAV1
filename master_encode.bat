@echo off
REM RazAV1 - the engine's old entry point.
REM 1.2.0: the engine is PowerShell [av1_helper.ps1 -Mode engine, code in lib\engine.ps1] and the window
REM starts it directly. This file only forwards a job to it, so older shortcuts and scripts keep working.
REM Usage: master_encode.bat --job "<job.cmd written by the window>"
if /i not "%~1"=="--job" goto :no_job
if "%~2"=="" goto :no_job
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0av1_helper.ps1" -Mode engine -Job "%~2"
exit /b %errorlevel%

:no_job
echo RazAV1 runs from its window: open RazAV1.cmd next to this script.
pause
exit /b 1
