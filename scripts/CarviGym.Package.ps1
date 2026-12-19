# Shared by the build and the per-user installer. Compatible with Windows PowerShell 5.1.
function Assert-CarviFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or
        (Get-Item -LiteralPath $Path).Length -eq 0) {
        throw "Fichero ausente o vacio: $Path"
    }
}

function Get-CarviHashes {
    param([string]$Directory)
    $base = (Get-Item -LiteralPath $Directory).FullName
    $files = Get-ChildItem -LiteralPath $base -Recurse -Force -File |
        Sort-Object FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($base.Length + 1)
        if ($relative -ne 'SHA256SUMS.txt') {
            $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
            "$hash  $relative"
        }
    }
}

function Assert-CarviApp {
    param([string]$Directory)
    foreach ($path in @(
        'CarviGym.exe', 'flutter_windows.dll', 'data\app.so', 'data\icudtl.dat',
        'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll',
        'server\carvigym-server.jar', 'server\jre\bin\javaw.exe', 'server\carvigym.apk',
        'Install-CarviGym.ps1', 'CarviGym.Package.ps1', 'SHA256SUMS.txt'
    )) {
        Assert-CarviFile (Join-Path $Directory $path)
    }
    $expected = Get-Content -LiteralPath (Join-Path $Directory 'SHA256SUMS.txt') -Encoding UTF8
    $actual = Get-CarviHashes $Directory
    if (Compare-Object -ReferenceObject $expected -DifferenceObject $actual -CaseSensitive) {
        throw "La integridad de la aplicacion no coincide con SHA256SUMS.txt en $Directory"
    }
}

function Assert-CarviDistribution {
    param([string]$Directory)
    Assert-CarviApp (Join-Path $Directory 'CarviGym-Windows')
    foreach ($path in @(
        'CarviGym.apk', 'CarviGym-Windows.zip',
        'debug-symbols\android\app.android-arm.symbols',
        'debug-symbols\android\app.android-arm64.symbols',
        'debug-symbols\android\mapping.txt'
    )) {
        Assert-CarviFile (Join-Path $Directory $path)
    }
    $apk = Get-FileHash -LiteralPath (Join-Path $Directory 'CarviGym.apk')
    $included = Get-FileHash -LiteralPath (Join-Path $Directory 'CarviGym-Windows\server\carvigym.apk')
    if ($apk.Hash -ne $included.Hash) { throw 'Las APK de escritorio y Android difieren.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $Directory 'CarviGym-Windows.zip'))
    try {
        $entries = @{}
        foreach ($entry in $zip.Entries) {
            $entries[$entry.FullName.Replace('/', '\')] = $entry.Length
        }
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Directory 'CarviGym-Windows') -File -Recurse -Force) {
            $relative = $file.FullName.Substring($Directory.Length + 1)
            if ($entries[$relative] -ne $file.Length) { throw "ZIP incompleto: $relative" }
        }
    } finally {
        $zip.Dispose()
    }
}

function Assert-CarviDirectory {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Se esperaba una carpeta local sin enlaces: $Path"
    }
    $item.FullName
}

function Remove-CarviScratch {
    param([string]$Parent, [string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $root = Assert-CarviDirectory $Parent
    $folder = Assert-CarviDirectory $Path
    if ((Split-Path -Parent $folder) -ne $root -or
        (Split-Path -Leaf $folder) -notmatch '^(\.(CarviGym|dist)-stage|carvigym-jre)-[0-9a-f]{32}$') {
        throw "Carpeta temporal inesperada: $folder"
    }
    Remove-Item -LiteralPath $folder -Recurse -Force
}

function Publish-CarviPackage {
    param(
        [Parameter(Mandatory)][string]$Parent,
        [Parameter(Mandatory)][ValidateSet('dist','CarviGym')][string]$Name,
        [switch]$RestorePrevious,
        [ValidatePattern('^[0-9a-f]{32}$')][string]$StageId
    )
    $root = Assert-CarviDirectory $Parent
    $live = Join-Path $root $Name
    $history = Join-Path $root ".$Name-history"
    if (Test-Path -LiteralPath $history) {
        $null = Assert-CarviDirectory $history
    } else {
        $null = New-Item -ItemType Directory -Path $history
    }
    if ($RestorePrevious) {
        $last = Get-ChildItem -LiteralPath $history -Directory |
            Where-Object { $_.Name -match '^\d{17}-[0-9a-f]{32}$' } |
            Sort-Object Name -Descending | Select-Object -First 1
        if (-not $last) { throw 'No hay una version anterior disponible.' }
        $candidate = Assert-CarviDirectory $last.FullName
    } else {
        if (-not $StageId) { throw 'Falta el identificador de la entrega.' }
        $candidate = Assert-CarviDirectory (Join-Path $root ".$Name-stage-$StageId")
    }
    if ($Name -eq 'dist' -and $RestorePrevious) {
        # Older packages predate the installer and R8 maps. Check the full
        # snapshot taken on rotation instead of imposing a newer file layout.
        Assert-CarviFile (Join-Path $candidate 'CarviGym-Windows\CarviGym.exe')
        Assert-CarviFile (Join-Path $candidate 'CarviGym-Windows.zip')
        Assert-CarviFile (Join-Path $candidate 'CarviGym.apk')
        Assert-CarviFile "$candidate.sha256"
        $original = Get-Content -LiteralPath "$candidate.sha256" -Encoding UTF8
        $current = Get-CarviHashes $candidate
        if (Compare-Object -ReferenceObject $original -DifferenceObject $current -CaseSensitive) {
            throw 'La copia de la entrega ha cambiado desde que se guardo.'
        }
    } elseif ($Name -eq 'dist') {
        Assert-CarviDistribution $candidate
    } else {
        Assert-CarviApp $candidate
    }
    $saved = $null
    if (Test-Path -LiteralPath $live) {
        $null = Assert-CarviDirectory $live
        if ($Name -eq 'CarviGym') {
            # Never replace an unrelated folder, even when its name matches.
            Assert-CarviFile (Join-Path $live 'CarviGym.exe')
            Assert-CarviFile (Join-Path $live 'SHA256SUMS.txt')
        }
        $id = [DateTime]::UtcNow.ToString('yyyyMMddHHmmssfff') + '-' + [Guid]::NewGuid().ToString('N')
        $saved = Join-Path $history $id
        if ($Name -eq 'dist') {
            Get-CarviHashes $live | Set-Content -LiteralPath "$saved.sha256" -Encoding UTF8
        }
        [IO.Directory]::Move($live, $saved)
        Write-Host "Version anterior guardada en $saved"
    }
    try {
        [IO.Directory]::Move($candidate, $live)
    } catch {
        if ($saved) { [IO.Directory]::Move($saved, $live) }
        throw
    }
    if ($Name -eq 'dist' -and $RestorePrevious) {
        Remove-Item -LiteralPath "$candidate.sha256" -ErrorAction SilentlyContinue
    }
}
