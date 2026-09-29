# Builds the distributable CarviGym apps into .\dist
#   dist\CarviGym-Windows\CarviGym.exe  (+ bundled server and Java runtime)
#   dist\CarviGym-Windows.zip
#   dist\CarviGym.apk                   (points to this PC's LAN IP by default)
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1 [-ApiHost 192.168.1.50:8080]
# Windows plugin builds need symlinks: enable Developer Mode, or run this script as administrator.
param([string]$ApiHost, [switch]$SkipWindowsBuild)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$flutter = if (Get-Command flutter -ErrorAction SilentlyContinue) { 'flutter' } else { 'C:\src\flutter\bin\flutter.bat' }

if (-not $ApiHost) {
    $ip = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } |
           Select-Object -First 1).IPv4Address.IPAddress
    $ApiHost = "${ip}:8080"
}
Write-Host "==> Servidor por defecto de la APK: $ApiHost"

# 1. Backend jar
Write-Host '==> Compilando backend'
Push-Location (Join-Path $root 'backend')
& .\mvnw.cmd -q -DskipTests package
if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar el backend' }
Pop-Location
$jar = Get-ChildItem (Join-Path $root 'backend\target') -Filter 'carvigym-api-*.jar' |
       Where-Object { $_.Name -notlike '*.original' } | Select-Object -First 1

# 2. Flutter Windows + Android
Push-Location (Join-Path $root 'frontend')
if (-not $SkipWindowsBuild) {
    Write-Host '==> Compilando app de Windows'
    & $flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar la app de Windows (activa el Modo de desarrollador o ejecuta como administrador)' }
}
Write-Host '==> Compilando APK de Android'
& $flutter build apk --release "--dart-define=API_HOST=$ApiHost"
if ($LASTEXITCODE -ne 0) { throw 'Fallo al compilar la APK' }
Pop-Location

# 3. Assemble dist
Write-Host '==> Empaquetando'
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
$win = Join-Path $dist 'CarviGym-Windows'
Copy-Item (Join-Path $root 'frontend\build\windows\x64\runner\Release') $win -Recurse
$server = New-Item -ItemType Directory (Join-Path $win 'server')
Copy-Item $jar.FullName (Join-Path $server 'carvigym-server.jar')

# Bundle a trimmed Java runtime so the exe works on PCs without Java
$javaHome = if ($env:JAVA_HOME) { $env:JAVA_HOME } else { Split-Path -Parent (Split-Path -Parent (Get-Command java).Source) }
$jlink = Join-Path $javaHome 'bin\jlink.exe'
if (Test-Path $jlink) {
    Write-Host '==> Generando Java runtime'
    $modules = 'java.base,java.compiler,java.desktop,java.instrument,java.logging,java.management,' +
               'java.naming,java.net.http,java.prefs,java.rmi,java.scripting,java.security.jgss,' +
               'java.security.sasl,java.sql,java.transaction.xa,java.xml,jdk.crypto.ec,jdk.management,' +
               'jdk.net,jdk.unsupported,jdk.zipfs'
    # Built outside the project: Windows "controlled folder access" may block java.exe from
    # writing DLLs under Desktop/Documents, while copying with PowerShell is allowed.
    $jreTmp = Join-Path $env:TEMP 'carvigym-jre'
    if (Test-Path $jreTmp) { Remove-Item $jreTmp -Recurse -Force }
    & $jlink --add-modules $modules --strip-debug --no-man-pages --no-header-files `
             --compress=zip-6 --output $jreTmp
    if ($LASTEXITCODE -ne 0) { throw 'Fallo al generar el Java runtime' }
    Copy-Item $jreTmp (Join-Path $server 'jre') -Recurse
    Remove-Item $jreTmp -Recurse -Force
} else {
    Write-Warning 'jlink no encontrado: el exe usará el Java instalado en el PC.'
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
