[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$VideoPath)
$ErrorActionPreference = 'Stop'
if (!(Test-Path -LiteralPath $VideoPath -PathType Leaf)) { throw "Video not found: $VideoPath" }
$root = Split-Path -Parent $PSScriptRoot
$media = Join-Path $root 'media'
New-Item -ItemType Directory -Path $media -Force | Out-Null
$dest = Join-Path $media 'startup.mp4'
if (Test-Path -LiteralPath $dest) {
    $backup = Join-Path $media ('startup.backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.mp4')
    Copy-Item -LiteralPath $dest -Destination $backup
    Write-Output "Existing video backed up: $backup"
}
Copy-Item -LiteralPath $VideoPath -Destination $dest -Force
$srcHash = (Get-FileHash -LiteralPath $VideoPath -Algorithm SHA256).Hash
$dstHash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
if ($srcHash -ne $dstHash) { throw 'Copy verification failed.' }
Write-Output "Imported: $dest (SHA256 $dstHash)"
Write-Output 'Reminder: adjust HoldAt in launcher.json if the new video has a different ending.'