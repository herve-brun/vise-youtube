param(
    [string]$OutputDirectory = "out"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$output = if ([IO.Path]::IsPathRooted($OutputDirectory)) {
    $OutputDirectory
} else {
    Join-Path $root $OutputDirectory
}
$modSource = Join-Path $root "mod\herve-brun.vise-youtube"
$plugin = Join-Path $root "plugin\out\vise-youtube.asi"
$hostExe = Join-Path $root "host\target\release\vise-youtube-host.exe"
$required = @($modSource, $plugin, $hostExe)
foreach ($path in $required) {
    if (!(Test-Path -LiteralPath $path)) {
        throw "Required build input is missing: $path"
    }
}

$manifest = Get-Content -LiteralPath (Join-Path $modSource "mod.json") -Raw | ConvertFrom-Json
$version = [string]$manifest.version
if ($version -notmatch "^[0-9]+\.[0-9]+\.[0-9]+$") {
    throw "Invalid mod version: $version"
}

$packageParent = Join-Path $output "package"
$archiveRoot = Join-Path $packageParent "vise-youtube-$version"
$modDestination = Join-Path $archiveRoot "herve-brun.vise-youtube"
if (Test-Path -LiteralPath $packageParent) {
    Remove-Item -LiteralPath $packageParent -Recurse -Force
}
New-Item -ItemType Directory -Path $archiveRoot -Force | Out-Null
Copy-Item -LiteralPath $modSource -Destination $archiveRoot -Recurse -Force

$hostDestination = Join-Path $modDestination "plugins\ViseYoutube"
New-Item -ItemType Directory -Path $hostDestination -Force | Out-Null
Copy-Item -LiteralPath $plugin -Destination (Join-Path $modDestination "plugins\vise-youtube.asi") -Force
Copy-Item -LiteralPath $hostExe -Destination (Join-Path $hostDestination "vise-youtube-host.exe") -Force

foreach ($name in @("LICENSE", "LICENSE-MIT", "LICENSE-APACHE", "NOTICE.md", "NOTICE-phone-kit.md")) {
    $sourceFile = Join-Path $root $name
    if (Test-Path -LiteralPath $sourceFile) {
        Copy-Item -LiteralPath $sourceFile -Destination $modDestination -Force
    }
}
foreach ($name in @("install.ps1", "Install.cmd", "LISEZ-MOI.txt")) {
    Copy-Item -LiteralPath (Join-Path $root "installer\$name") -Destination $archiveRoot -Force
}
Copy-Item -LiteralPath (Join-Path $root "README.md") -Destination $archiveRoot -Force

$zipPath = Join-Path $output "vise-youtube-$version-windows-x64.zip"
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory(
    $packageParent,
    $zipPath,
    [IO.Compression.CompressionLevel]::Optimal,
    $true
)
$hash = Get-FileHash -LiteralPath $zipPath -Algorithm SHA256
$checksum = "$($hash.Hash)  $(Split-Path -LiteralPath $zipPath -Leaf)"
Set-Content -LiteralPath (Join-Path $output "SHA256SUMS.txt") -Value $checksum -Encoding ASCII
Write-Host "Created $zipPath"
Write-Host $checksum
