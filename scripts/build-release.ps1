# Builds the distributable CarviGym apps into .\dist
#   dist\CarviGym-Windows\CarviGym.exe  (+ bundled server, Java runtime & VC++ DLLs)
#   dist\CarviGym-Windows.zip
#   dist\CarviGym.apk                   (points to this PC's LAN IP by default)
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1 [-ApiHost 192.168.1.50:8080]
# Windows plugin builds need symlinks: enable Developer Mode, or run this script as administrator.
param([string]$ApiHost, [switch]$SkipWindowsBuild)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$flutter = if (Get-Command flutter -ErrorAction SilentlyContinue) {
    'flutter'
} elseif (Test-Path (Join-Path $env:USERPROFILE 'flutter\bin\flutter.bat')) {
    Join-Path $env:USERPROFILE 'flutter\bin\flutter.bat'
} else {
    'C:\src\flutter\bin\flutter.bat'
}

if (-not $ApiHost) {
    $virtualPattern = 'NordLynx|Tailscale|WireGuard|OpenVPN|ZeroTier|vEthernet|VMware|VirtualBox|WSL|Virtual|Hyper-V|Docker|Default Switch|TAP-Windows|WinTun|Loopback|Hamachi|Radmin|Proton|Mullvad|Cloudflare|WARP|\btun\d*\b|\btap\d*\b|\bwg\d*\b'
    $configs = Get-NetIPConfiguration | Where-Object {
        $_.IPv4Address -and
        $_.InterfaceAlias -notmatch $virtualPattern -and
        $_.InterfaceDescription -notmatch $virtualPattern -and
        $_.NetAdapter.Status -eq 'Up'
    }
    # Prefer adapters with an IPv4 default gateway; fall back to any active LAN adapter (e.g. under full-tunnel VPN or local hotspot).
    $preferred = $configs | Where-Object { $_.IPv4DefaultGateway -ne $null }
    $candidates = if ($preferred) { $preferred } else { $configs }
    $ip = $candidates |
          ForEach-Object { $_.IPv4Address } |
          Select-Object -ExpandProperty IPAddress |
          Where-Object {
              $_ -notlike '127.*' -and
              $_ -notlike '169.254.*' -and
              $_ -notlike '192.168.56.*' -and
              $_ -notmatch '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.' -and
              $_ -notmatch '^172\.(1[7-9]|2\d|3[01])\.'
          } |
          Select-Object -First 1
    if (-not $ip) { throw 'No se pudo detectar la IP LAN; pásala con -ApiHost <ip:puerto>' }
    $ApiHost = "${ip}:8080"
}
Write-Host "==> Servidor por defecto de la APK: $ApiHost"

# 1. Backend jar
Write-Host '==> Compilando backend'
Push-Location (Join-Path $root 'backend')
try {
    & .\mvnw.cmd -q clean package -DskipTests
    if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar el backend' }
} finally {
    Pop-Location
}
$jar = Get-ChildItem (Join-Path $root 'backend\target') -Filter 'carvigym-api-*.jar' |
       Where-Object { $_.Name -notlike '*.original' } |
       Sort-Object LastWriteTime -Descending |
       Select-Object -First 1
if (-not $jar) { throw 'No se encontró el JAR compilado en backend\target' }

# 2. Flutter Windows + Android
Push-Location (Join-Path $root 'frontend')
try {
    if (-not $SkipWindowsBuild) {
        Write-Host '==> Compilando app de Windows'
        & $flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar la app de Windows (activa el Modo de desarrollador o ejecuta como administrador)' }
    }
    Write-Host '==> Compilando APK de Android (arm64 + armv7)'
    & $flutter build apk --release --target-platform android-arm64,android-arm "--dart-define=API_HOST=$ApiHost"
    if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar la APK' }
} finally {
    Pop-Location
}

# 3. Assemble dist
Write-Host '==> Empaquetando'
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
$win = Join-Path $dist 'CarviGym-Windows'
$winRelease = Join-Path $root 'frontend\build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $winRelease 'flutter_windows.dll'))) {
    throw "Falta flutter_windows.dll en $winRelease (borra frontend\build\windows y vuelve a compilar sin -SkipWindowsBuild)."
}
Copy-Item $winRelease $win -Recurse
$server = New-Item -ItemType Directory (Join-Path $win 'server')
Copy-Item $jar.FullName (Join-Path $server 'carvigym-server.jar')

# Bundle a trimmed Java runtime (uncompressed for faster Windows cold boot, with en/es locales)
$javaHome = if ($env:JAVA_HOME) {
    $env:JAVA_HOME
} else {
    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if ($javaCmd) { Split-Path -Parent (Split-Path -Parent $javaCmd.Source) } else { $null }
}
$jlink = if ($javaHome) { Join-Path $javaHome 'bin\jlink.exe' } else { $null }
if ($jlink -and (Test-Path $jlink)) {
    Write-Host '==> Generando Java runtime'
    $modules = 'java.base,java.compiler,java.desktop,java.instrument,java.logging,java.management,' +
               'java.naming,java.net.http,java.prefs,java.rmi,java.scripting,java.security.jgss,' +
               'java.security.sasl,java.sql,java.sql.rowset,java.transaction.xa,java.xml,' +
               'jdk.crypto.ec,jdk.jfr,jdk.localedata,jdk.management,jdk.net,jdk.unsupported,jdk.zipfs'
    # Built outside the project: Windows "controlled folder access" may block java.exe from
    # writing DLLs under Desktop/Documents, while copying with PowerShell is allowed.
    $jreTmp = Join-Path $env:TEMP 'carvigym-jre'
    if (Test-Path $jreTmp) { Remove-Item $jreTmp -Recurse -Force }
    try {
        & $jlink --add-modules $modules --include-locales=en,es --strip-debug --no-man-pages `
                 --no-header-files --output $jreTmp
        if ($LASTEXITCODE -ne 0) { throw 'Fallo al generar el Java runtime' }
        Copy-Item $jreTmp (Join-Path $server 'jre') -Recurse
    } finally {
        if (Test-Path $jreTmp) { Remove-Item $jreTmp -Recurse -Force }
    }
} else {
    Write-Warning 'jlink no encontrado: el exe usará el Java instalado en el PC.'
}

# Bundle VC++ Runtime DLLs alongside CarviGym.exe so clean Windows PCs launch cleanly
$vcSearchDirs = @((Join-Path $server 'jre\bin'))
if ($javaHome) { $vcSearchDirs += (Join-Path $javaHome 'bin') }
$vcSearchDirs += (Join-Path $env:SystemRoot 'System32')

foreach ($dll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
    $dest = Join-Path $win $dll
    if (Test-Path $dest) { continue }
    $copied = $false
    foreach ($dir in $vcSearchDirs) {
        $src = Join-Path $dir $dll
        if (Test-Path $src) {
            Copy-Item $src $dest -Force
            $copied = $true
            break
        }
    }
    if (-not $copied) {
        Write-Warning "No se encontró $dll para empaquetar junto a CarviGym.exe."
    }
}

$apk = Join-Path $root 'frontend\build\app\outputs\flutter-apk\app-release.apk'
Copy-Item $apk (Join-Path $dist 'CarviGym.apk')
# Served by the desktop server at /download/android (QR in "Conectar el móvil")
Copy-Item $apk (Join-Path $server 'carvigym.apk')
Compress-Archive -Path $win -DestinationPath (Join-Path $dist 'CarviGym-Windows.zip')

Write-Host ''
Write-Host "Listo:"
Write-Host "  $win\CarviGym.exe"
Write-Host "  $dist\CarviGym-Windows.zip"
Write-Host "  $dist\CarviGym.apk  (servidor: $ApiHost)"
