# Versiones de BISTURÍ con el formato V.AA.MM.DD.N
#   AA.MM.DD = fecha de la entrega · N = número de entrega de ese día (1, 2, 3…)
#   Ej.: V.26.11.28.4 = cuarta versión del 28 de noviembre de 2026.
#
# Antes de compilar una versión nueva:
#   powershell -ExecutionPolicy Bypass -File scripts\version.ps1 -Nueva
#   → escribe VERSION y ResiPDF/App/AppVersion.swift (la versión que se ve dentro de la app).
#
# Cuando GitHub terminó de compilar:
#   powershell -ExecutionPolicy Bypass -File scripts\version.ps1 -Publicar -Descripcion "lo-que-cambio"
#   → baja «Bisturi PDF V….ipa» y «Bisturi PDF V… Swift Playgrounds.zip» a Versiones\ y actualiza las DOS
#     carpetas (Descargas\BISTURI y Documentos\Claude\BISTURI) con scripts\copias.ps1.

param([switch]$Nueva, [switch]$Publicar, [string]$Descripcion = "version")

$ErrorActionPreference = "Stop"
$proyecto = Split-Path -Parent $PSScriptRoot
$versiones = Join-Path $proyecto "Versiones"
$archivoVersion = Join-Path $proyecto "VERSION"
$utf8 = New-Object System.Text.UTF8Encoding $false

if ($Nueva) {
    $hoy = Get-Date
    $prefijo = "V." + $hoy.ToString("yy.MM.dd")
    $n = 0
    Get-ChildItem $versiones -File -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Name -match ("^Bisturi PDF " + [regex]::Escape($prefijo) + "\.(\d+)[ .]")) { $n = [Math]::Max($n, [int]$Matches[1]) }
    }
    $version = "$prefijo.$($n + 1)"
    [IO.File]::WriteAllText($archivoVersion, $version, $utf8)
    $swift = @"
// Archivo generado por scripts/version.ps1 — no editar a mano.
/// Versión de la app con el formato V.AA.MM.DD.N (fecha + número de entrega del día).
enum AppVersion {
    static let current = "$version"
    static let date = "$($hoy.ToString("dd/MM/yyyy"))"
}
"@
    [IO.File]::WriteAllText((Join-Path $proyecto "ResiPDF\App\AppVersion.swift"), $swift, $utf8)
    Write-Host $version
}

if ($Publicar) {
    $version = ([IO.File]::ReadAllText($archivoVersion)).Trim()
    $rel = Invoke-RestMethod "https://api.github.com/repos/drlamgt-alt/ResiPDF/releases/tags/latest"
    foreach ($a in $rel.assets) {
        if ($a.name -like "*.ipa") {
            Invoke-WebRequest $a.browser_download_url -OutFile (Join-Path $versiones "Bisturi PDF $version.ipa")
        } elseif ($a.name -like "*swiftpm.zip") {
            Invoke-WebRequest $a.browser_download_url -OutFile (Join-Path $versiones "Bisturi PDF $version Swift Playgrounds.zip")
        }
    }
    & (Join-Path $PSScriptRoot "copias.ps1") -Descripcion $Descripcion
    Write-Host "Publicada $version"
}
