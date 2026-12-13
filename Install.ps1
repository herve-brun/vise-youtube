#Requires -Version 5.1
# Install.ps1 — installe vise-youtube dans un dossier de runner VISE.
#
# Usage :
#   .\Install.ps1 -GameDir "C:\Jeux\Larp\bin"
# Sans -GameDir, le dossier courant est utilisé (il doit contenir vise_core.dll
# ou les dossiers plugins/ et scripts/ d'une installation VISE).

param(
    [string]$GameDir
)

$ErrorActionPreference = "Stop"
$src = $PSScriptRoot

if (-not $GameDir) { $GameDir = (Get-Location).Path }
$GameDir = $GameDir.TrimEnd('\', '/')

if (-not ((Test-Path "$GameDir\vise_core.dll") -or ((Test-Path "$GameDir\plugins") -and (Test-Path "$GameDir\scripts")))) {
    Write-Host "ERREUR : '$GameDir' ne ressemble pas au dossier d'un runner VISE." -ForegroundColor Red
    Write-Host "Passe le dossier contenant vise_core.dll (ex: Larp\bin, LARPSLOP) :" -ForegroundColor Yellow
    Write-Host '  .\Install.ps1 -GameDir "C:\Jeux\Larp\bin"'
    exit 1
}

New-Item -ItemType Directory -Force "$GameDir\scripts", "$GameDir\plugins" | Out-Null

Write-Host "Installation dans $GameDir ..."
Copy-Item "$src\scripts\*.luau"          "$GameDir\scripts\"  -Force
Copy-Item "$src\plugins\vise_youtube_web.asi" "$GameDir\plugins\" -Force
Copy-Item "$src\plugins\ViseYouTubePlayer"  "$GameDir\plugins\" -Recurse -Force

Write-Host ""
Write-Host "OK — fichiers copiés :" -ForegroundColor Green
Get-ChildItem "$GameDir\scripts\youtube_phone*.luau" | ForEach-Object { Write-Host "  scripts\$($_.Name)" }
Write-Host "  plugins\vise_youtube_web.asi"
Write-Host "  plugins\ViseYouTubePlayer\"
Write-Host ""
Write-Host "Lance le jeu, puis : F9 (ou téléphone -> app YouTube) pour activer la version web," -ForegroundColor Cyan
Write-Host "téléphone -> app YouTube (version simulée) avec youtube_phone.luau. Prérequis version web : runtime WebView2." -ForegroundColor Cyan
