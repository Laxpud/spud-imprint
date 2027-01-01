<#
.SYNOPSIS
    Build, package, checksum, and smoke-test Windows x64 release artifacts
    for Laxpud Colophon (native CLI + Flutter desktop app).

.DESCRIPTION
    Windows PowerShell 5.1 compatible release packaging script.
    Builds:
      - target\release\colophon.exe (colophon-cli)
      - app\build\windows\x64\runner\Release\* (Flutter Windows desktop app)
    Packages portable ZIP archives into dist\ (gitignored), writes
    dist\SHA256SUMS.txt, extracts the packaged archives into a temp directory,
    and runs CLI + bundle smoke tests.

.PARAMETER Version
    Optional version string override (without leading 'v'). Defaults to the
    workspace version reported by scripts\sync-version.py --print (or Cargo.toml).

.PARAMETER OutputDir
    Optional output directory path. Defaults to <repo-root>\dist.
#>
param(
    [string]$Version = "",
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $RepoRoot "dist"
}

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $RepoRoot
    )

    Write-Host ">>> $FilePath $($Arguments -join ' ')"
    Push-Location $WorkingDirectory
    try {
        & $FilePath @Arguments
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            throw "Command failed with exit code ${code}: $FilePath $($Arguments -join ' ')"
        }
    }
    finally {
        Pop-Location
    }
}

function Invoke-CaptureOutput {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $RepoRoot
    )

    Push-Location $WorkingDirectory
    try {
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $output = & $FilePath @Arguments 2>&1
            $code = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $prevPref
        }
        $text = ($output | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
        if ($code -ne 0) {
            throw "Command failed with exit code ${code}: $FilePath $($Arguments -join ' ')`n$text"
        }
        return $text
    }
    finally {
        Pop-Location
    }
}

function Get-WorkspaceVersion {
    param([string]$CargoTomlPath)

    $lines = Get-Content -Path $CargoTomlPath -Encoding UTF8
    $inWorkspacePackage = $false
    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\[(.+)\]$') {
            $inWorkspacePackage = ($Matches[1] -eq 'workspace.package')
            continue
        }
        if ($inWorkspacePackage -and $trimmed -match '^version\s*=\s*"([^"]+)"') {
            return $Matches[1]
        }
    }
    throw "Could not determine [workspace.package] version from $CargoTomlPath"
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Test-CommandExists {
    param([string]$Name)
    return ($null -ne (Get-Command $Name -ErrorAction SilentlyContinue))
}

function Get-FreeDriveLetter {
    $used = [System.IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpperInvariant() }
    foreach ($letter in @('Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R', 'Q', 'P', 'O', 'N', 'M')) {
        if ($used -notcontains $letter) {
            return "${letter}:"
        }
    }
    throw "No free drive letter available for subst short-path mapping."
}

function Remove-DirectoryOrJunction {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        & cmd /c rmdir "`"$Path`""
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to remove junction: $Path"
        }
    }
    else {
        & cmd /c rmdir /s /q "`"\\?\$Path`""
        if ($LASTEXITCODE -ne 0) {
            Remove-Item -LiteralPath $Path -Recurse -Force
        }
    }
}

if (-not (Test-CommandExists "cargo")) {
    throw "cargo was not found in PATH."
}
if (-not (Test-CommandExists "flutter")) {
    throw "flutter was not found in PATH."
}

$SyncVersionScript = Join-Path $RepoRoot "scripts\sync-version.py"
$CargoToml = Join-Path $RepoRoot "Cargo.toml"

if ((Test-Path $SyncVersionScript) -and (Test-CommandExists "python")) {
    Invoke-Checked -FilePath "python" -Arguments @($SyncVersionScript, "--check") -WorkingDirectory $RepoRoot
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $Version = (Invoke-CaptureOutput -FilePath "python" -Arguments @($SyncVersionScript, "--print") -WorkingDirectory $RepoRoot).Trim()
    }
}

if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = Get-WorkspaceVersion -CargoTomlPath $CargoToml
}
$Version = $Version.TrimStart('v')

$AppDir = Join-Path $RepoRoot "app"
$AppBuildDir = Join-Path $AppDir "build"
$FixtureImage = Join-Path $RepoRoot "tests\fixtures\sample_exif.jpg"
if (-not (Test-Path $FixtureImage)) {
    throw "Required test fixture not found: $FixtureImage"
}

Write-Host "Packaging Laxpud Colophon v$Version for Windows x64..."

# 1. Build native Rust CLI (release)
Invoke-Checked -FilePath "cargo" -Arguments @("build", "--release", "-p", "colophon-cli") -WorkingDirectory $RepoRoot
$CliExe = Join-Path $RepoRoot "target\release\colophon.exe"
if (-not (Test-Path $CliExe)) {
    throw "Built CLI binary not found: $CliExe"
}

# 2. Build Flutter Windows desktop application (release) and package artifacts
# Guard against Windows MAX_PATH (260 chars) in MSVC cl.exe/link.exe and Cargo
# canonicalized paths when the repository sits in a deep directory (e.g. git worktrees):
# - NTFS junction on app\build -> short %TEMP%\cb_xxxxxxxx keeps canonicalized Cargo paths short;
# - subst drive -> repo root keeps non-canonicalized CMake/MSBuild paths short.
$ShortBuildDir = $null
$CreatedBuildJunction = $false
$SubstDrive = $null
$FlutterBuildAppDir = $AppDir
$StagingRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("colophon_pkg_stage_" + [Guid]::NewGuid().ToString("N"))
$SmokeRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("colophon_pkg_smoke_" + [Guid]::NewGuid().ToString("N"))

try {
    if ($RepoRoot.Length -gt 75) {
        $ShortBuildDir = Join-Path ([System.IO.Path]::GetTempPath()) ("cb_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
        $SubstDrive = Get-FreeDriveLetter
        Write-Host "Repository path length ($($RepoRoot.Length)) exceeds 75 chars; using $SubstDrive + NTFS junction app\build -> $ShortBuildDir."
        Remove-DirectoryOrJunction -Path $AppBuildDir
        New-Item -ItemType Directory -Path $ShortBuildDir -Force | Out-Null
        & cmd /c mklink /J "`"$AppBuildDir`"" "`"$ShortBuildDir`"" | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create NTFS junction $AppBuildDir -> $ShortBuildDir"
        }
        $CreatedBuildJunction = $true

        & subst $SubstDrive $RepoRoot
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to map short path drive $SubstDrive -> $RepoRoot"
        }
        $FlutterBuildAppDir = "$SubstDrive\app"
    }

    Invoke-Checked -FilePath "flutter" -Arguments @("pub", "get") -WorkingDirectory $FlutterBuildAppDir
    Invoke-Checked -FilePath "flutter" -Arguments @("build", "windows", "--release") -WorkingDirectory $FlutterBuildAppDir

    $FlutterReleaseDir = Join-Path $AppBuildDir "windows\x64\runner\Release"
    if (-not (Test-Path $FlutterReleaseDir)) {
        throw "Flutter Windows release directory not found: $FlutterReleaseDir"
    }

    # 3. Stage and zip portable release artifacts into dist\
    if (-not (Test-Path $OutputDir)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }

    New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null

    $CliPackageName = "colophon-cli-v$Version-windows-x64"
    $CliStageDir = Join-Path $StagingRoot $CliPackageName
    $CliZipPath = Join-Path $OutputDir "$CliPackageName.zip"

    New-Item -ItemType Directory -Path $CliStageDir -Force | Out-Null
    Copy-Item -Path $CliExe -Destination (Join-Path $CliStageDir "colophon.exe") -Force

    $PresetsDir = Join-Path $RepoRoot "presets"
    if (Test-Path $PresetsDir) {
        Copy-Item -Path $PresetsDir -Destination (Join-Path $CliStageDir "presets") -Recurse -Force
    }
    foreach ($DocName in @("README.md", "README.zh-CN.md", "CHANGELOG.md", "LICENSE")) {
        $DocPath = Join-Path $RepoRoot $DocName
        if (Test-Path $DocPath) {
            Copy-Item -Path $DocPath -Destination (Join-Path $CliStageDir $DocName) -Force
        }
    }

    if (Test-Path $CliZipPath) {
        Remove-Item -Path $CliZipPath -Force
    }
    Compress-Archive -Path $CliStageDir -DestinationPath $CliZipPath -CompressionLevel Optimal
    Write-Host "Created CLI archive: $CliZipPath"

    $DesktopPackageName = "colophon-desktop-v$Version-windows-x64"
    $DesktopStageDir = Join-Path $StagingRoot $DesktopPackageName
    $DesktopZipPath = Join-Path $OutputDir "$DesktopPackageName.zip"

    New-Item -ItemType Directory -Path $DesktopStageDir -Force | Out-Null
    Copy-Item -Path (Join-Path $FlutterReleaseDir "*") -Destination $DesktopStageDir -Recurse -Force
    if (Test-Path $PresetsDir) {
        Copy-Item -Path $PresetsDir -Destination (Join-Path $DesktopStageDir "presets") -Recurse -Force
    }
    foreach ($DocName in @("README.md", "README.zh-CN.md", "CHANGELOG.md", "LICENSE")) {
        $DocPath = Join-Path $RepoRoot $DocName
        if (Test-Path $DocPath) {
            Copy-Item -Path $DocPath -Destination (Join-Path $DesktopStageDir $DocName) -Force
        }
    }

    if (Test-Path $DesktopZipPath) {
        Remove-Item -Path $DesktopZipPath -Force
    }
    Compress-Archive -Path $DesktopStageDir -DestinationPath $DesktopZipPath -CompressionLevel Optimal
    Write-Host "Created Desktop archive: $DesktopZipPath"

    # 4. Generate SHA256SUMS.txt for packaged zip artifacts
    $Artifacts = @($CliZipPath, $DesktopZipPath)
    $ChecksumLines = New-Object System.Collections.Generic.List[string]
    foreach ($Artifact in $Artifacts) {
        $HashInfo = Get-FileHash -Path $Artifact -Algorithm SHA256
        $FileName = Split-Path -Leaf $Artifact
        $ChecksumLines.Add("$($HashInfo.Hash.ToLowerInvariant())  $FileName")
    }
    $ChecksumPath = Join-Path $OutputDir "SHA256SUMS.txt"
    Write-Utf8NoBom -Path $ChecksumPath -Content (($ChecksumLines -join "`n") + "`n")
    Write-Host "Generated checksums: $ChecksumPath"

    # 5. Smoke-test extracted portable archives in an isolated temp directory
    New-Item -ItemType Directory -Path $SmokeRoot -Force | Out-Null
    $CliExtractDir = Join-Path $SmokeRoot "cli"
    $DesktopExtractDir = Join-Path $SmokeRoot "desktop"
    $RenderOutDir = Join-Path $SmokeRoot "out"
    New-Item -ItemType Directory -Path $RenderOutDir -Force | Out-Null

    Expand-Archive -Path $CliZipPath -DestinationPath $CliExtractDir -Force
    Expand-Archive -Path $DesktopZipPath -DestinationPath $DesktopExtractDir -Force

    $PackagedCli = Join-Path $CliExtractDir "$CliPackageName\colophon.exe"
    if (-not (Test-Path $PackagedCli)) {
        throw "Smoke test failed: colophon.exe missing from $CliZipPath"
    }

    Write-Host "Running smoke tests against packaged CLI: $PackagedCli"

    $VersionOut = Invoke-CaptureOutput -FilePath $PackagedCli -Arguments @("--version")
    Write-Host "  --version: $VersionOut"
    if ($VersionOut -notmatch "colophon") {
        throw "Smoke test failed: unexpected --version output: $VersionOut"
    }

    $PresetsOut = Invoke-CaptureOutput -FilePath $PackagedCli -Arguments @("presets")
    if (($PresetsOut -notmatch "gallery-bottom-bar") -or ($PresetsOut -notmatch "print-4x6-300dpi")) {
        throw "Smoke test failed: expected built-in presets not listed:`n$PresetsOut"
    }
    Write-Host "  presets: OK"

    $PackagedJobPreset = Join-Path $CliExtractDir "$CliPackageName\presets\job-canon-kp108in.toml"
    if (-not (Test-Path $PackagedJobPreset)) {
        throw "Smoke test failed: packaged preset missing: $PackagedJobPreset"
    }
    $ValidateOut = Invoke-CaptureOutput -FilePath $PackagedCli -Arguments @("validate", $PackagedJobPreset)
    if ($ValidateOut -notmatch "Config OK") {
        throw "Smoke test failed: validate did not report Config OK:`n$ValidateOut"
    }
    Write-Host "  validate: $ValidateOut"

    $RenderedFile = Join-Path $RenderOutDir "smoke_render.jpeg"
    $RenderOut = Invoke-CaptureOutput -FilePath $PackagedCli -Arguments @(
        "render",
        "--input", $FixtureImage,
        "--output", $RenderedFile,
        "--style", "gallery-bottom-bar",
        "--profile", "print-4x6-300dpi",
        "--overwrite"
    )
    if (-not (Test-Path $RenderedFile)) {
        throw "Smoke test failed: rendered output file missing: $RenderedFile"
    }
    $RenderedSize = (Get-Item $RenderedFile).Length
    if ($RenderedSize -le 0) {
        throw "Smoke test failed: rendered output file is empty: $RenderedFile"
    }
    Write-Host "  render: $RenderOut ($RenderedSize bytes)"

    # Verify desktop bundle layout
    $DesktopRoot = Join-Path $DesktopExtractDir $DesktopPackageName
    $RequiredDesktopFiles = @(
        "colophon_app.exe",
        "flutter_windows.dll",
        "colophon_ffi.dll",
        "data\flutter_assets"
    )
    foreach ($RelPath in $RequiredDesktopFiles) {
        $FullPath = Join-Path $DesktopRoot $RelPath
        if (-not (Test-Path $FullPath)) {
            throw "Desktop bundle smoke check failed: missing $RelPath in $DesktopZipPath"
        }
    }
    Write-Host "  desktop bundle contents: OK"

    Write-Host ""
    Write-Host "Windows release packaging and smoke tests succeeded."
    Write-Host "Artifacts in ${OutputDir}:"
    Get-ChildItem -Path $OutputDir | ForEach-Object {
        Write-Host ("  {0} ({1} bytes)" -f $_.Name, $_.Length)
    }
}
finally {
    if ($null -ne $SubstDrive) {
        & subst $SubstDrive /D | Out-Null
    }
    if ($CreatedBuildJunction) {
        Remove-DirectoryOrJunction -Path $AppBuildDir
    }
    if ($ShortBuildDir -and (Test-Path -LiteralPath $ShortBuildDir)) {
        Remove-DirectoryOrJunction -Path $ShortBuildDir
    }
    if (Test-Path -LiteralPath $StagingRoot) {
        Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $SmokeRoot) {
        Remove-Item -LiteralPath $SmokeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
