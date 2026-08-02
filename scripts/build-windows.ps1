[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$CrateRoot = Join-Path $RepoRoot "windows\ducp-windows"
$ReleaseRoot = Join-Path $CrateRoot "target\release"
$SourceBinary = Join-Path $ReleaseRoot "ducp.exe"
$DistRoot = Join-Path $RepoRoot "dist"
$DistBinary = Join-Path $DistRoot "ducp.exe"
$HashFile = Join-Path $DistRoot "ducp.exe.sha256"

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Command,
        [Parameter(Mandatory = $false)]
        [string[]]$Arguments = @()
    )

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command exited with code $LASTEXITCODE"
    }
}

Push-Location $CrateRoot
try {
    Invoke-Checked "cargo" @("fmt", "--", "--check")
    Invoke-Checked "cargo" @("test", "--all-targets")
    Invoke-Checked "cargo" @("build", "--release")
}
finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $SourceBinary -PathType Leaf)) {
    throw "Release executable was not produced: $SourceBinary"
}
if ([IO.Path]::GetExtension($SourceBinary) -ine ".exe") {
    throw "Release executable is not an .exe: $SourceBinary"
}

New-Item -ItemType Directory -Force -Path $DistRoot | Out-Null
Remove-Item -Force -ErrorAction SilentlyContinue $DistBinary, $HashFile
Copy-Item -LiteralPath $SourceBinary -Destination $DistBinary -Force

$Hash = Get-FileHash -LiteralPath $DistBinary -Algorithm SHA256
if ([string]::IsNullOrWhiteSpace($Hash.Hash)) {
    throw "SHA-256 output is empty for $DistBinary"
}
"$($Hash.Hash.ToLowerInvariant())  ducp.exe" | Set-Content -LiteralPath $HashFile -Encoding ascii

Write-Host "Executable: $DistBinary"
Write-Host "SHA-256: $($Hash.Hash.ToLowerInvariant())"
