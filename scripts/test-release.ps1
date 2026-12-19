# Filesystem integration tests only. Never invoke Maven, Gradle or an executable.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'CarviGym.Package.ps1')
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1') {
    $null = [scriptblock]::Create((Get-Content -LiteralPath $file.FullName -Raw))
}

function Assert-TestCondition {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-TestFailure {
    param([scriptblock]$Operation, [string]$Expected)
    try { & $Operation } catch {
        if ($_.Exception.Message -like "*$Expected*") { return }
        throw
    }
    throw "Faltaba el error esperado: $Expected"
}

function New-TestRelease {
    param([string]$Id, [string]$Version)
    $stage = Join-Path $workspace ".dist-stage-$Id"
    $app = Join-Path $stage 'CarviGym-Windows'
    $symbols = Join-Path $stage 'debug-symbols\android'
    foreach ($subdir in @('data', 'server\jre\bin')) {
        $null = New-Item -ItemType Directory -Path (Join-Path $app $subdir) -Force
    }
    $null = New-Item -ItemType Directory -Path $symbols -Force
    foreach ($file in @('CarviGym.exe', 'flutter_windows.dll', 'msvcp140.dll',
        'vcruntime140.dll', 'vcruntime140_1.dll', 'data\app.so', 'data\icudtl.dat',
        'server\carvigym-server.jar', 'server\carvigym.apk', 'server\jre\bin\javaw.exe')) {
        Set-Content -LiteralPath (Join-Path $app $file) -Value $Version
    }
    foreach ($file in @('Install-CarviGym.ps1', 'CarviGym.Package.ps1')) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $app
    }
    foreach ($file in @('app.android-arm.symbols', 'app.android-arm64.symbols', 'mapping.txt')) {
        Set-Content -LiteralPath (Join-Path $symbols $file) -Value $Version
    }
    Get-CarviHashes $app | Set-Content -LiteralPath (Join-Path $app 'SHA256SUMS.txt') -Encoding UTF8
    Copy-Item -LiteralPath (Join-Path $app 'server\carvigym.apk') -Destination (Join-Path $stage 'CarviGym.apk')
    [IO.Compression.ZipFile]::CreateFromDirectory(
        $app, (Join-Path $stage 'CarviGym-Windows.zip'), [IO.Compression.CompressionLevel]::Optimal, $true)
}

$tmp = Assert-CarviDirectory $env:TEMP
$workspace = Join-Path $tmp ("CarviGym test " + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $workspace
try {
    $programs = Join-Path $workspace 'My programs'
    $installer = Join-Path $workspace 'dist\CarviGym-Windows\Install-CarviGym.ps1'
    $installed = Join-Path $programs 'CarviGym\CarviGym.exe'
    $symbols = Join-Path $workspace 'dist\debug-symbols\android\app.android-arm64.symbols'
    $v1 = [Guid]::NewGuid().ToString('N')
    New-TestRelease $v1 'version 1'
    Publish-CarviPackage -Parent $workspace -Name dist -StageId $v1
    $extracted = Join-Path $workspace 'Extracted'
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $workspace 'dist\CarviGym-Windows.zip'), $extracted)
    & (Join-Path $extracted 'CarviGym-Windows\Install-CarviGym.ps1') -InstallParent $programs -NoShortcut
    Assert-TestCondition ((Get-Content -LiteralPath $installed) -eq 'version 1') 'Fallo la instalacion'
    Assert-TestFailure { & $installer -InstallParent $programs -NoShortcut -RestorePrevious } 'No hay una version'

    $bad = [Guid]::NewGuid().ToString('N')
    New-TestRelease $bad 'bad'
    $broken = Join-Path $workspace ".dist-stage-$bad"
    Clear-Content -LiteralPath (Join-Path $broken 'debug-symbols\android\mapping.txt')
    $before = (Get-FileHash -LiteralPath $symbols).Hash
    $original = @(Get-CarviHashes (Join-Path $workspace 'dist'))
    Assert-TestFailure { Publish-CarviPackage -Parent $workspace -Name dist -StageId $bad } 'mapping.txt'
    Assert-TestCondition ((Get-FileHash -LiteralPath $symbols).Hash -eq $before) 'Se alteraron los simbolos'
    $after = @(Get-CarviHashes (Join-Path $workspace 'dist'))
    Assert-TestCondition (-not (Compare-Object $original $after)) 'Se cambio la entrega valida'
    Set-Content -LiteralPath (Join-Path $broken 'CarviGym-Windows\CarviGym.exe') -Value 'corrupto'
    Assert-TestFailure {
        & (Join-Path $broken 'CarviGym-Windows\Install-CarviGym.ps1') -InstallParent $programs -NoShortcut
    } 'integridad'
    Assert-TestCondition ((Get-Content -LiteralPath $installed) -eq 'version 1') 'Se instalo una copia corrupta'
    Remove-CarviScratch -Parent $workspace -Path $broken

    $v2 = [Guid]::NewGuid().ToString('N')
    New-TestRelease $v2 'version 2'
    Publish-CarviPackage -Parent $workspace -Name dist -StageId $v2
    & $installer -InstallParent $programs -NoShortcut
    Assert-TestCondition ((Get-Content -LiteralPath $installed) -eq 'version 2') 'Fallo la actualizacion'
    Assert-TestCondition ((Get-Content -LiteralPath $symbols) -eq 'version 2') 'Faltan nuevos simbolos'
    & $installer -InstallParent $programs -NoShortcut -RestorePrevious
    Publish-CarviPackage -Parent $workspace -Name dist -RestorePrevious
    Assert-TestCondition ((Get-Content -LiteralPath $installed) -eq 'version 1') 'Fallo la recuperacion'
    Assert-TestCondition ((Get-FileHash -LiteralPath $symbols).Hash -eq $before) 'Fallo la recuperacion de simbolos'
    $restored = @(Get-CarviHashes (Join-Path $workspace 'dist'))
    Assert-TestCondition (-not (Compare-Object $original $restored)) 'Fallo la recuperacion de la entrega completa'

    $backup = Get-ChildItem -LiteralPath (Join-Path $workspace '.dist-history') -Directory |
        Sort-Object Name -Descending | Select-Object -First 1
    Set-Content -LiteralPath (Join-Path $backup.FullName 'debug-symbols\android\mapping.txt') -Value 'version X'
    Assert-TestFailure { Publish-CarviPackage -Parent $workspace -Name dist -RestorePrevious } 'ha cambiado'
    Assert-TestCondition ((Get-FileHash -LiteralPath $symbols).Hash -eq $before) 'Se activo una copia alterada'
    Write-Host 'OK: distribucion, rechazo de paquetes incompletos, instalacion, actualizacion y recuperacion.'
} finally {
    $resolved = Assert-CarviDirectory $workspace
    if ((Split-Path -Parent $resolved) -eq $tmp -and
        (Split-Path -Leaf $resolved) -match '^CarviGym test [0-9a-f]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
