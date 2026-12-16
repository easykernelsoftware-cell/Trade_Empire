@echo off
setlocal
cd /d "%~dp0"
title Trade Empire - Play

rem Runs the game on this PC with Godot (no build needed).
rem   play.bat          windowed 1600x900
rem   play.bat full     fullscreen
rem   play.bat editor   opens the project in the Godot editor
rem Mouse: drag = rotate globe, wheel = zoom, double-click = zoom in. Save file: %APPDATA%\Godot\app_userdata\Trade Empire

set "GODOT="
rem The windowed exe (not *_console.exe), so no extra console window stays open while playing.
for /r "%LOCALAPPDATA%\Microsoft\WinGet\Packages" %%f in (Godot_v*_win64.exe) do set "GODOT=%%f"
if not defined GODOT (
    echo [ERROR] Godot not found. Install: winget install GodotEngine.GodotEngine
    pause
    exit /b 1
)

if /i "%~1"=="editor" (
    start "" "%GODOT%" --path "%~dp0." --editor
    exit /b 0
)

if not exist ".godot\imported" (
    echo First run: importing assets, please wait...
    "%GODOT%" --headless --path "%~dp0." --import
)

if /i "%~1"=="full" (
    start "" "%GODOT%" --path "%~dp0." --fullscreen
) else (
    start "" "%GODOT%" --path "%~dp0." --resolution 1600x900
)
exit /b 0
