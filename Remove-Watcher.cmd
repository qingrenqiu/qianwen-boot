@echo off
rem 停止当前监听器，并移除登录时自动启动的监听快捷方式。
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0QianwenBoot.ps1" -StopWatching
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-watcher2.ps1" -Action Restore -AppRoot "%~dp0."
echo.
pause