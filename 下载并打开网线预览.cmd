@echo off
pwsh -NoProfile -File "%~dp0scripts\start-ethernet-preview.ps1" -LoadBoard
if errorlevel 1 pause
