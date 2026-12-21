@echo off
rem Startet das Spiel. Zweimal starten = zwei Fenster zum Testen (Host und Gast).
set "GODOT=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot wurde nicht gefunden: %GODOT%
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0."
