@echo off
rem Imports raw building pictures from assets\sprites\raw into assets\sprites.
rem Usage: drag your Godot "console" exe onto this file, or run:
rem   tools\import_sprites\import_sprites.bat "C:\path\to\Godot_v4.0-stable_win64_console.exe"
cd /d "%~dp0\..\.."
if "%~1"=="" (
  echo Please give the path to Godot_v4.0-stable_win64_console.exe
  pause
  exit /b 1
)
"%~1" --headless --path . -s res://tools/import_sprites/import_sprites.gd
pause
