[CmdletBinding()]
param([ValidateSet('Install','Verify','Restore')][string]$Action='Install',[string]$AppRoot)
$ErrorActionPreference='Stop'
if (!$AppRoot) { $AppRoot=Split-Path -Parent $PSScriptRoot }
$AppRoot=[IO.Path]::GetFullPath($AppRoot)
$ps1=Join-Path $AppRoot 'QianwenBoot.ps1'
$vbs=Join-Path $AppRoot 'run-hidden.vbs'
$wscript=Join-Path $env:WINDIR 'System32\wscript.exe'
$config=Get-Content -LiteralPath (Join-Path $AppRoot 'launcher.json') -Encoding UTF8 -Raw | ConvertFrom-Json
$stateRoot=Join-Path $AppRoot '.integration'
$backupRoot=Join-Path $stateRoot 'backups'
$statePath=Join-Path $stateRoot 'entrypoints-state.json'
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
$official=Ensure-AppLaunch
$dirs=@(
    [Environment]::GetFolderPath('Desktop'),
    [Environment]::GetFolderPath('CommonDesktopDirectory'),
    [Environment]::GetFolderPath('Programs'),
    [Environment]::GetFolderPath('CommonPrograms'),
    (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch'),
    (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
function Get-Entries {
    $entries=@()
    foreach ($d in $dirs) {
        Get-ChildItem -LiteralPath $d -Filter *.lnk -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $sc=$shell.CreateShortcut($_.FullName)
                $target=$sc.TargetPath
                $isOfficial=$target -and [string]::Equals($target,$official,[StringComparison]::OrdinalIgnoreCase)
                $isLauncher=$target -and ([string]::Equals($target,$ps1,[StringComparison]::OrdinalIgnoreCase) -or
                    $target -match 'QianwenBoot\.exe$' -or
                    ($target -match 'wscript\.exe$' -and $sc.Arguments -match 'run-hidden\.vbs') -or
                    ($target -match 'powershell\.exe$' -and $sc.Arguments -match 'QianwenBoot\.ps1'))
                if ($isOfficial -or $isLauncher) {
                    $entries += [pscustomobject]@{Path=$_.FullName;Target=$target;Args=$sc.Arguments;Icon=$sc.IconLocation;IsOfficial=$isOfficial;IsLauncher=$isLauncher}
                }
            } catch {}
        }
    }
    return $entries
}
if ($Action -eq 'Verify') {
    Get-Entries | ForEach-Object { [pscustomobject]@{Shortcut=$_.Path;Target=$_.Target;Args=$_.Args;Mode=$(if($_.IsLauncher){'Launcher'}else{'Official'})} }
    return
}
$state=$null
if (Test-Path -LiteralPath $statePath) { $state=Get-Content -LiteralPath $statePath -Encoding UTF8 -Raw | ConvertFrom-Json }
if (!$state) { $state=[pscustomobject]@{Entries=@();Restored=$false} }
if ($Action -eq 'Restore') {
    $results=@()
    foreach ($e in @($state.Entries)) {
        if ($e.Restored) { continue }
        if (!(Test-Path -LiteralPath $e.Path)) { $e.Restored=$true; $results += [pscustomobject]@{Shortcut=$e.Path;Result='AlreadyRemoved'}; continue }
        if ((Hash $e.Path) -ne $e.InstalledSHA256) { $results += [pscustomobject]@{Shortcut=$e.Path;Result='ChangedByUserPreserved'}; continue }
        if ($e.OriginalExists) {
            if (!(Test-Path -LiteralPath $e.Backup) -or (Hash $e.Backup) -ne $e.OriginalSHA256) { $results += [pscustomobject]@{Shortcut=$e.Path;Result='BackupMismatchPreserved'}; continue }
            Copy-Item -LiteralPath $e.Backup -Destination $e.Path -Force
            if ((Hash $e.Path) -ne $e.OriginalSHA256) { throw "Restore verification failed: $($e.Path)" }
            $results += [pscustomobject]@{Shortcut=$e.Path;Result='Restored'}
        } else {
            Remove-Item -LiteralPath $e.Path
            $results += [pscustomobject]@{Shortcut=$e.Path;Result='CreatedEntryRemoved'}
        }
        $e.Restored=$true
    }
    $state.Restored=$true
    $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statePath -Encoding UTF8
    $results
    return
}
if (!(Test-Path -LiteralPath $ps1 -PathType Leaf)) { throw 'QianwenBoot.ps1 missing.' }
New-Item -ItemType Directory -Path $stateRoot,$backupRoot -Force | Out-Null
$entries=Get-Entries
$results=@()
foreach ($entry in $entries) {
    if ($entry.IsLauncher) {
        # 旧 exe / powershell / 脚本宿主入口：统一改指无控制台窗口的 wscript + vbs
        $link=$shell.CreateShortcut($entry.Path)
        $link.TargetPath=$wscript
        $link.Arguments='"'+$vbs+'"'
        $link.WorkingDirectory=$AppRoot
        $link.IconLocation=$official+',0'
        try { $link.Save() } catch {
            $results += [pscustomobject]@{Shortcut=$entry.Path;Result='SaveFailedSkipped';Error=$_.Exception.Message}
            continue
        }
        $existing=@($state.Entries | Where-Object { [string]::Equals($_.Path,$entry.Path,[StringComparison]::OrdinalIgnoreCase) })
        if ($existing.Count -gt 0) {
            $existing[0].InstalledSHA256=(Hash $entry.Path)
            $existing[0].Restored=$false
        } else {
            $state.Entries=@($state.Entries)+[pscustomobject]@{Path=$entry.Path;OriginalExists=$false;Backup=$null;OriginalSHA256=$null;InstalledSHA256=(Hash $entry.Path);Restored=$false}
        }
        $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statePath -Encoding UTF8
        $results += [pscustomobject]@{Shortcut=$entry.Path;Result='Normalized'}
        continue
    }
    $existing=@($state.Entries | Where-Object { [string]::Equals($_.Path,$entry.Path,[StringComparison]::OrdinalIgnoreCase) })
    if ($existing.Count -gt 0 -and !$existing[0].Restored -and (Test-Path -LiteralPath $entry.Path) -and (Hash $entry.Path) -eq $existing[0].InstalledSHA256) {
        $results += [pscustomobject]@{Shortcut=$entry.Path;Result='AlreadyInstalled'}; continue
    }
    $originalHash=Hash $entry.Path
    $backup=Join-Path $backupRoot ([Guid]::NewGuid().ToString('N')+'.lnk')
    Copy-Item -LiteralPath $entry.Path -Destination $backup
    if ((Hash $backup) -ne $originalHash) { throw "Backup mismatch: $($entry.Path)" }
    $icon=$entry.Icon
    if ([string]::IsNullOrWhiteSpace($icon) -or $icon -eq ',0') { $icon=$official+',0' }
    $link=$shell.CreateShortcut($entry.Path)
    $link.TargetPath=$wscript
    $link.Arguments='"'+$vbs+'"'
    $link.WorkingDirectory=$AppRoot;$link.IconLocation=$icon
    $link.Description='千问开屏动画启动器：冷启动时播放动画，然后进入千问。'
    try { $link.Save() } catch {
        $results += [pscustomobject]@{Shortcut=$entry.Path;Result='SaveFailedSkipped';Error=$_.Exception.Message}
        continue
    }
    $record=[pscustomobject]@{Path=$entry.Path;OriginalExists=$true;Backup=$backup;OriginalSHA256=$originalHash;InstalledSHA256=(Hash $entry.Path);Restored=$false}
    $state.Entries=@($state.Entries | Where-Object { ![string]::Equals($_.Path,$entry.Path,[StringComparison]::OrdinalIgnoreCase) }) + $record
    $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statePath -Encoding UTF8
    $results += [pscustomobject]@{Shortcut=$entry.Path;Result='Replaced';Icon=$icon}
}
$state.Restored=$false
$state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statePath -Encoding UTF8
$results