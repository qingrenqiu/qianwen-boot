@echo off
rem 恢复被千问开屏动画启动器替换的快捷方式（仅恢复仍与安装记录相符的入口）。
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\integrate-entrypoints2.ps1" -Action Restore -AppRoot "%~dp0."
echo.
pause