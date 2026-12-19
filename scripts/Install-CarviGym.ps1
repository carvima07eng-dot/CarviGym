# Run from the extracted CarviGym-Windows folder, with CarviGym closed.
[CmdletBinding()]
param(
    [switch]$RestorePrevious,
    [switch]$NoShortcut,
    [string]$InstallParent = (Join-Path $env:LOCALAPPDATA 'Programs')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CarviGym.Package.ps1')

if (-not (Test-Path -LiteralPath $InstallParent)) {
    $null = New-Item -ItemType Directory -Path $InstallParent -Force
}
$root = Assert-CarviDirectory $InstallParent
$target = Join-Path $root 'CarviGym'
if ($RestorePrevious) {
    Publish-CarviPackage -Parent $root -Name CarviGym -RestorePrevious
} else {
    if ($PSScriptRoot -eq $target) {
        throw 'Ejecuta el instalador desde el ZIP extraido.'
    }
    $stageId = [Guid]::NewGuid().ToString('N')
    $stage = Join-Path $root ".CarviGym-stage-$stageId"
    if ($stage.StartsWith("$PSScriptRoot\", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'El destino debe estar fuera de la carpeta de origen.'
    }
    Assert-CarviApp $PSScriptRoot
    $null = New-Item -ItemType Directory -Path $stage
    try {
        Get-ChildItem -LiteralPath $PSScriptRoot -Force |
            Copy-Item -Destination $stage -Recurse -Force
        Publish-CarviPackage -Parent $root -Name CarviGym -StageId $stageId
    } finally {
        Remove-CarviScratch -Parent $root -Path $stage
    }
}
$exe = Join-Path $target 'CarviGym.exe'
if (-not $NoShortcut) {
    $menu = [Environment]::GetFolderPath('Programs')
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut((Join-Path $menu 'CarviGym.lnk'))
    $link.TargetPath = $exe
    $link.WorkingDirectory = $target
    $link.Save()
}
Write-Host "CarviGym disponible en $exe"
