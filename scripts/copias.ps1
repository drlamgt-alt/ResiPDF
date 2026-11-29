# Copias de BISTURÍ (antes ResiPDF) en DOS lugares, con la misma organización:
#   C:\Users\<tú>\Downloads\BISTURI
#   C:\Users\<tú>\Documents\Claude\BISTURI
#
# Dentro de cada una:
#   Base\       el código fuente actual (lo que está en GitHub), sin la carpeta .git
#   Versiones\  cada versión: .ipa, Swift Playgrounds .zip y novedades .txt
#   Subir Bisturi PDF\  lo último listo para subir y probar: .ipa, .zip de Playgrounds, textos de la App Store
#   Copias\     una foto del código por versión: <fecha>_<hora>_v<versión>_<descripción>
#   LEEME.md    qué es cada cosa
#
# Uso (desde la carpeta del proyecto):
#   powershell -ExecutionPolicy Bypass -File scripts\copias.ps1 -Descripcion "grupos-y-banco"

param([string]$Descripcion = "copia")

$ErrorActionPreference = "Stop"
$proyecto = Split-Path -Parent $PSScriptRoot
$destinos = @(
    (Join-Path $env:USERPROFILE "Downloads\BISTURI"),
    (Join-Path $env:USERPROFILE "Documents\Claude\BISTURI")
)

# Versión actual (formato V.AA.MM.DD.N), la escribe scripts\version.ps1.
$archivoVersion = Join-Path $proyecto "VERSION"
$version = if (Test-Path $archivoVersion) { ([IO.File]::ReadAllText($archivoVersion)).Trim() } else { "sin-version" }
$sello = Get-Date -Format "yyyy-MM-dd_HH-mm"
$limpia = ($Descripcion -replace '[^\w\-]+', '-').Trim('-')
$nombreCopia = "${sello}_${version}_$limpia"

$excluir = @(".git", "Versiones", "capturas", "ResiPDF.swiftpm", "build", "DerivedData")

foreach ($dest in $destinos) {
    Write-Host "→ $dest"
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    foreach ($sub in "Base", "Versiones", "Subir Bisturi PDF", "Copias") {
        New-Item -ItemType Directory -Force -Path (Join-Path $dest $sub) | Out-Null
    }

    # Base: espejo exacto del código actual.
    robocopy $proyecto (Join-Path $dest "Base") /MIR /XD $excluir /NFL /NDL /NJH /NJS /NP | Out-Null

    # Versiones: se añaden las nuevas (no se borra ninguna).
    robocopy (Join-Path $proyecto "Versiones") (Join-Path $dest "Versiones") /E /XO /NFL /NDL /NJH /NJS /NP | Out-Null

    # Copias: foto del código de esta versión.
    $copia = Join-Path $dest "Copias\$nombreCopia"
    robocopy $proyecto $copia /E /XD $excluir /NFL /NDL /NJH /NJS /NP | Out-Null

    # Subir: solo lo último.
    $subir = Join-Path $dest "Subir Bisturi PDF"
    $viejo = Join-Path $dest "Subir"
    if (Test-Path $viejo) { Remove-Item $viejo -Recurse -Force }
    Get-ChildItem $subir -File | Remove-Item -Force
    Get-ChildItem (Join-Path $proyecto "Versiones") | Where-Object { $_.Name -match ("^Bisturi PDF " + [regex]::Escape($version) + "[ .]") } | Copy-Item -Destination $subir
    foreach ($doc in "APP_STORE.md", "PRIVACIDAD.md", "README.md") {
        $p = Join-Path $proyecto $doc
        if (Test-Path $p) { Copy-Item $p $subir }
    }

    # LEEME
    $leeme = @"
# BISTURÍ (antes ResiPDF) — carpeta del proyecto

**B.I.S.T.U.R.Í.** = Biblioteca Inteligente de Subrayado, Tarjetas, Ubicación, Repaso e Investigación.
App para iPad (y iPhone para los cuadernos) para estudiar libros de medicina en PDF.

Hay DOS copias idénticas de esta carpeta:
- Descargas\BISTURI
- Documentos\Claude\BISTURI

## Qué hay aquí
- **Base/**: el código fuente actual (el mismo que está en GitHub: drlamgt-alt/ResiPDF).
- **Versiones/**: cada versión con fecha: ``Bisturi PDF V.AA.MM.DD.N.ipa`` (instalar; AA.MM.DD = fecha, N = número de entrega del día), ``… Swift Playgrounds.zip`` (abrir en Swift Playgrounds del iPad) y ``… novedades.txt``.
- **Subir Bisturi PDF/**: SOLO lo último (la versión para probar), listo para subir a Drive o a la App Store (``.ipa``, ``.zip``, textos de la tienda y política de privacidad).
- **Copias/**: una foto del código de cada versión (``fecha_hora_V.AA.MM.DD.N_descripción``), para volver atrás si algo falla.

## Versión para probar: **$version**
Está en la carpeta «Subir Bisturi PDF». La siguiente que te entregue será la que sigue en número
(el mismo día: último número + 1; otro día: V.AA.MM.DD.1 con la fecha nueva).

## Última actualización
- Versión: $version
- Fecha: $(Get-Date -Format "dd/MM/yyyy HH:mm")
- Copia: $nombreCopia

## Cómo se publica
1. GitHub compila solo cada cambio (Actions › Build IPA) y deja la .ipa y el .zip en la versión «latest».
2. TestFlight / App Store: ver ``APP_STORE.md`` (necesita la cuenta de Apple Developer).
"@
    [IO.File]::WriteAllText((Join-Path $dest "LEEME.md"), $leeme, (New-Object System.Text.UTF8Encoding $false))
}
Write-Host "Listo: $nombreCopia en las dos carpetas."
