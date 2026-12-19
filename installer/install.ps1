[CmdletBinding(DefaultParameterSetName = "Runner")]
param(
    [Parameter(ParameterSetName = "Runner")]
    [string]$RunnerPath,

    [Parameter(ParameterSetName = "Mods")]
    [string]$ModsPath,

    [string]$SourcePath
)

$ErrorActionPreference = "Stop"

if ($env:OS -ne "Windows_NT") {
    throw "This installer must be run on Windows."
}

function Resolve-SourceMod {
    param([string]$ExplicitPath)

    $candidates = @()
    if ($ExplicitPath) {
        $candidates += $ExplicitPath
    }
    $candidates += @(
        (Join-Path $PSScriptRoot "herve-brun.vise-youtube"),
        (Join-Path $PSScriptRoot "..\dist\herve-brun.vise-youtube"),
        (Join-Path $PSScriptRoot "..\mod\herve-brun.vise-youtube")
    )
    $required = @(
        "mod.json",
        "plugins\vise-youtube.asi",
        "plugins\ViseYoutube\vise-youtube-host.exe",
        "scripts\vise_youtube_runtime.luau",
        "scripts\vise_youtube\apps\youtube\app.json"
    )
    foreach ($candidate in $candidates) {
        if (!(Test-Path -LiteralPath $candidate -PathType Container)) {
            continue
        }
        $resolved = (Resolve-Path -LiteralPath $candidate).Path
        $valid = $true
        foreach ($relative in $required) {
            if (!(Test-Path -LiteralPath (Join-Path $resolved $relative) -PathType Leaf)) {
                $valid = $false
                break
            }
        }
        if ($valid) {
            return $resolved
        }
    }
    throw "The vise-youtube payload was not found. Extract the complete ZIP before running the installer."
}

function Find-VodkaRunner {
    $roots = @(
        (Join-Path $env:LOCALAPPDATA "VODKA"),
        (Join-Path $env:LOCALAPPDATA "VODKA Launcher"),
        (Join-Path $env:LOCALAPPDATA "AmericasLauncher")
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    $found = @()
    foreach ($root in $roots) {
        $found += @(Get-ChildItem -LiteralPath $root -Filter "vodka.exe" -File -Recurse -Depth 5 -ErrorAction SilentlyContinue)
    }
    $found = @($found | Sort-Object -Property FullName -Unique)
    if ($found.Count -eq 0) {
        throw "vodka.exe was not found. Pass its folder explicitly: .\install.ps1 -RunnerPath 'D:\Games\VODKA'"
    }
    if ($found.Count -gt 1) {
        $paths = $found | ForEach-Object { $_.Directory.FullName }
        throw "Several VODKA installations were found. Choose one with -RunnerPath: $($paths -join ', ')"
    }
    return $found[0].Directory.FullName
}

$source = Resolve-SourceMod $SourcePath
$running = @(Get-Process -Name @("vodka", "game_scarlett_master") -ErrorAction SilentlyContinue)
if ($running.Count -gt 0) {
    throw "Close VODKA and GTA VI before installing or upgrading vise-youtube."
}

if ($PSCmdlet.ParameterSetName -eq "Mods") {
    if (!$ModsPath) {
        throw "Pass the Keystone mods folder with -ModsPath."
    }
    New-Item -ItemType Directory -Path $ModsPath -Force | Out-Null
    $modsRoot = (Resolve-Path -LiteralPath $ModsPath).Path
    $destination = Join-Path $modsRoot "herve-brun.vise-youtube"
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Copy-Item -Path (Join-Path $source "*") -Destination $destination -Recurse -Force
    Write-Host "Installed vise-youtube in $destination"
    Write-Host "Run keystone check and keystone play from your Keystone installation."
    return
}

$runner = if ($RunnerPath) {
    (Resolve-Path -LiteralPath $RunnerPath).Path
} else {
    Find-VodkaRunner
}
if (!(Test-Path -LiteralPath (Join-Path $runner "vodka.exe") -PathType Leaf)) {
    throw "The selected folder does not contain vodka.exe: $runner"
}
$plugins = Join-Path $runner "plugins"
if (!(Test-Path -LiteralPath (Join-Path $runner "vise.ini") -PathType Leaf) -or
    !(Test-Path -LiteralPath $plugins -PathType Container)) {
    throw "VISE was not detected beside vodka.exe. Install VISE first, then rerun this installer."
}
$scripts = Join-Path $runner "scripts"
$uiKit = Join-Path $scripts "lib\ui_kit_draw.luau"
if (!(Test-Path -LiteralPath $uiKit -PathType Leaf)) {
    throw "The VISE UI kit is missing: $uiKit. Install the full VISE runner bundle, then rerun this installer."
}
New-Item -ItemType Directory -Path $plugins -Force | Out-Null
New-Item -ItemType Directory -Path $scripts -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $plugins "ViseYoutube") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $scripts "vise_youtube") -Force | Out-Null

Copy-Item -LiteralPath (Join-Path $source "plugins\vise-youtube.asi") -Destination (Join-Path $plugins "vise-youtube.asi") -Force
Copy-Item -LiteralPath (Join-Path $source "plugins\ViseYoutube\vise-youtube-host.exe") -Destination (Join-Path $plugins "ViseYoutube\vise-youtube-host.exe") -Force
Copy-Item -LiteralPath (Join-Path $source "scripts\vise_youtube_runtime.luau") -Destination (Join-Path $scripts "vise_youtube_runtime.luau") -Force
Copy-Item -Path (Join-Path $source "scripts\vise_youtube\*") -Destination (Join-Path $scripts "vise_youtube") -Recurse -Force

Write-Host "Installed vise-youtube beside $runner\vodka.exe"
Write-Host "Start VODKA, open the in-game phone, then choose YouTube."
Write-Host "Logs: $runner\vise.log and $runner\vise_youtube_host.log"
