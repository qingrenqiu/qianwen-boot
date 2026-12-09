[CmdletBinding()]
param([ValidateSet('Install','Verify','Restore')][string]$Action='Install',[string]$AppRoot)
$ErrorActionPreference='Stop'
if (!$AppRoot) { $AppRoot=Split-Path -Parent $PSScriptRoot }
$AppRoot=[IO.Path]::GetFullPath($AppRoot)
$vbs=Join-Path $AppRoot 'run-hidden.vbs'
$startup=[Environment]::GetFolderPath('Startup')
if ([string]::IsNullOrWhiteSpace($startup)) { throw 'User startup folder unavailable.' }
$shortcutPath=Join-Path $startup '千问开屏动画.lnk'
$stateRoot=Join-Path $AppRoot '.integration'
$statePath=Join-Path $stateRoot 'watcher-state.json'
$shell=New-Object -ComObject WScript.Shell
function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
function Resolve-QianwenExe {
    $cands=@()
    if ($env:LOCALAPPDATA) { $cands+=(Join-Path $env:LOCALAPPDATA 'Programs\QianwenApp\qianwen.exe') }
    if ($env:ProgramFiles) { $cands+=(Join-Path $env:ProgramFiles 'QianwenApp\qianwen.exe') }
    if (${env:ProgramFiles(x86)}) { $cands+=(Join-Path ${env:ProgramFiles(x86)} 'QianwenApp\qianwen.exe') }
    foreach ($hive in @('HKCU:\','HKLM:\')) {
        foreach ($sub in @('Software\Microsoft\Windows\CurrentVersion\Uninstall\*','Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
            Get-ItemProperty ($hive+$sub) -ErrorAction SilentlyContinue | ForEach-Object {
                $loc=$_.InstallLocation
                if ($loc) { $cands+=(Join-Path $loc 'qianwen.exe') }
            }
        }
    }
    foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return (Resolve-Path -LiteralPath $c).Path } }
    return $null
}
function Ensure-AppLaunch {
    $cfgPath=Join-Path $AppRoot 'launcher.json'
    $cfg=Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $cur=[string]$cfg.AppLaunch
    if ($cur -and $cur -notlike 'shell:*' -and (Test-Path -LiteralPath $cur -PathType Leaf)) { return $cur }
    $found=Resolve-QianwenExe
    if (!$found) { throw 'Qianwen install not found. Install the Qianwen desktop client first, or set AppLaunch in launcher.json manually.' }
    $cfg.AppLaunch=$found
    $cfg | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cfgPath -Encoding UTF8
    Write-Output ('app-launch-detected=' + $found)
    return $found
}
function Verify {
    if (!(Test-Path -LiteralPath $shortcutPath -PathType Leaf)) { throw 'Startup shortcut missing.' }
    $link=$shell.CreateShortcut($shortcutPath)
    if (![string]::Equals($link.TargetPath,$vbs,[StringComparison]::OrdinalIgnoreCase) -or $link.Arguments -ne '-Watch') { throw 'Startup shortcut properties differ.' }
    [pscustomobject]@{Shortcut=$shortcutPath;Target=$link.TargetPath;Arguments=$link.Arguments;Verified=$true}
}
if ($Action -eq 'Verify') { Verify; return }
$previous=$null
if (Test-Path -LiteralPath $statePath) { $previous=Get-Content -LiteralPath $statePath -Encoding UTF8 -Raw | ConvertFrom-Json }
if ($Action -eq 'Restore') {
    if (!$previous -or $previous.Restored) { Write-Output 'Nothing to restore.'; return }
    if ((Test-Path -LiteralPath $shortcutPath) -and (Hash $shortcutPath) -ne $previous.InstalledSHA256) { throw 'Shortcut changed by user; preserved.' }
    if ($previous.OriginalExists) {
        if (!(Test-Path -LiteralPath $previous.OriginalBackup) -or (Hash $previous.OriginalBackup) -ne $previous.OriginalSHA256) { throw 'Backup verification failed.' }
        Copy-Item -LiteralPath $previous.OriginalBackup -Destination $shortcutPath -Force
        if ((Hash $shortcutPath) -ne $previous.OriginalSHA256) { throw 'Restore verification failed.' }
    } elseif (Test-Path -LiteralPath $shortcutPath) {
        Remove-Item -LiteralPath $shortcutPath
    }
    $previous.Restored=$true
    $previous | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statePath -Encoding UTF8
    Write-Output 'Startup watcher shortcut restored.'
    return
}
if (!(Test-Path -LiteralPath $vbs -PathType Leaf)) { throw 'run-hidden.vbs missing.' }
Ensure-AppLaunch | Out-Null
New-Item -ItemType Directory -Path $stateRoot,$startup -Force | Out-Null
$owned=$previous -and !$previous.Restored -and (Test-Path -LiteralPath $shortcutPath) -and (Hash $shortcutPath) -eq $previous.InstalledSHA256
if (!$owned -and (Test-Path -LiteralPath $shortcutPath)) {
    $cur=$shell.CreateShortcut($shortcutPath)
    if ($cur.TargetPath -match 'QianwenBoot\.exe$' -or $cur.TargetPath -match 'run-hidden\.vbs$') { $owned=$true; $previous=$null }
}
$originalExists=$false;$originalBackup=$null;$originalHash=$null
if ($owned -and $previous) {
    $originalExists=$previous.OriginalExists;$originalBackup=$previous.OriginalBackup;$originalHash=$previous.OriginalSHA256
} elseif (!$owned -and (Test-Path -LiteralPath $shortcutPath)) {
    $originalExists=$true
    $originalBackup=Join-Path $stateRoot ('backup-watcher-'+[Guid]::NewGuid().ToString('N')+'.lnk')
    Copy-Item -LiteralPath $shortcutPath -Destination $originalBackup
    $originalHash=Hash $shortcutPath
    if ((Hash $originalBackup) -ne $originalHash) { throw 'Backup mismatch.' }
}
$link=$shell.CreateShortcut($shortcutPath)
$link.TargetPath=$vbs;$link.Arguments='-Watch';$link.WorkingDirectory=$AppRoot
$link.IconLocation=(Join-Path $env:WINDIR 'System32\shell32.dll')+',24'
$link.Description='千问冷启动开屏动画监听器：仅在千问进程未运行时首次打开播放动画。'
$link.WindowStyle=7
$link.Save()
$report=Verify
@{Shortcut=$shortcutPath;InstalledSHA256=(Hash $shortcutPath);OriginalExists=$originalExists;OriginalBackup=$originalBackup;OriginalSHA256=$originalHash;Restored=$false} |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statePath -Encoding UTF8
$report