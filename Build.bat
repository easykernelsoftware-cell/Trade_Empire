@echo off
setlocal
set "GODOT="
for /r "%LOCALAPPDATA%\Microsoft\WinGet\Packages" %%f in (Godot_v*_win64_console.exe) do set "GODOT=%%f"
if not defined GODOT (
  echo Godot not found. Install: winget install GodotEngine.GodotEngine
  pause
  exit /b 1
)
echo [1/2] Importing project...
"%GODOT%" --headless --path "%~dp0." --import > "%TEMP%\te_import.txt" 2>&1
set RC=%ERRORLEVEL%
findstr /c:"SCRIPT ERROR" /c:"ERROR: Failed" /c:"Parse Error" "%TEMP%\te_import.txt" >nul && set RC=1
if not "%RC%"=="0" (
  type "%TEMP%\te_import.txt"
  echo.
  echo Import FAILED ^(log: %TEMP%\te_import.txt^). Fix the errors above, then run Build.bat again.
  if /i not "%~1"=="nopause" pause
  exit /b 1
)
echo [2/2] Validating config and running smoke test...
"%GODOT%" --headless --path "%~dp0." res://tools/BuildCheck.tscn > "%TEMP%\te_build.txt" 2>&1
set RC=%ERRORLEVEL%
findstr /c:"SCRIPT ERROR" "%TEMP%\te_build.txt" >nul && set RC=1
type "%TEMP%\te_build.txt"
if not "%RC%"=="0" (
  echo.
  echo Build FAILED. Fix config\game_settings.json, data\*.json or scripts, then run Build.bat again.
  pause
  exit /b 1
)
echo.
echo Build OK.
if /i not "%~1"=="nopause" pause
