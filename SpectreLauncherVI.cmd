@echo off
if exist "%~dp0SpectreLauncherVI.exe" (
  start "" "%~dp0SpectreLauncherVI.exe"
) else (
  powershell -Sta -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Spectre-Launcher-VI-v2.ps1"
)
