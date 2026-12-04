@echo off
pwsh -NoProfile -File "%~dp0scripts\start-ethernet-preview.ps1"
if errorlevel 1 pause
