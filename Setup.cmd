@echo off
setlocal
title NAS Hopper Setup
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0Install.ps1" -Guided
if errorlevel 1 pause
endlocal
