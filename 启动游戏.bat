@echo off
setlocal
set "GAME_DIR=%~dp0"
set "GODOT_EXE=G:\tools\godot-4.8-stable\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT_EXE%" (
    echo [Love Royale] Godot not found: %GODOT_EXE%
    pause
    exit /b 1
)
start "" "%GODOT_EXE%" --path "%GAME_DIR%."
exit /b 0
