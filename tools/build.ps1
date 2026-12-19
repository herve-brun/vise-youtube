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

Push-Location $root
try {
    & cmd.exe /c "plugin\build.cmd"
    if ($LASTEXITCODE -ne 0) {
        throw "The VISE plugin build failed with exit code $LASTEXITCODE."
    }

    Push-Location (Join-Path $root "host")
    try {
        cargo build --release --locked
        if ($LASTEXITCODE -ne 0) {
            throw "The WebView2 host build failed with exit code $LASTEXITCODE."
        }
    } finally {
        Pop-Location
    }

    & (Join-Path $root "tools\package.ps1") -OutputDirectory $output
    if ($LASTEXITCODE -ne 0) {
        throw "Packaging failed with exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}
