@echo off
rem One-click installer: detect Qianwen, install login watcher, take over Qianwen shortcuts.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-watcher2.ps1" -AppRoot "%~dp0."
if errorlevel 1 goto fail
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\integrate-entrypoints2.ps1" -AppRoot "%~dp0."
if errorlevel 1 goto fail
echo.
echo Install finished. Fully quit Qianwen (including tray), then open it again to see the boot animation.
pause
exit /b 0
:fail
echo.
echo Install failed. See the message above. Common cause: Qianwen desktop client is not installed.
pause
exit /b 1