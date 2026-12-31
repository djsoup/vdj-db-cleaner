#Requires -Version 5.1
<#
.SYNOPSIS
    Builds VDJ DB Cleaner locally on Windows (EXE, portable ZIP, and Inno Setup 6 installer).

.DESCRIPTION
    This script keeps the entire build on your own Windows machine (no GitHub Actions required).
    It auto-detects Visual Studio C++ Build Tools (importing the x64 developer environment via
    vswhere.exe + VsDevCmd.bat if needed), LLVM Clang + lld-link, Blood v0.0.27, and Inno Setup 6.

.PARAMETER Version
    SemVer string for output filenames (default: 0.1.0).

.PARAMETER InstallBlood
    If blood.exe is not found, download and install Blood v0.0.27 using the official install.ps1.

.PARAMETER SkipTests
    Skip running `blood test`.

.PARAMETER SkipInstaller
    Skip compiling the Inno Setup 6 installer EXE.

.PARAMETER SmokeTest
    After building, run an automated scan -> clean -> verify -> restore smoke test against a
    temporary synthetic VirtualDJ library in $env:TEMP.

.PARAMETER Dev
    Build with `--dev` (faster unoptimized build for local iteration).

.PARAMETER Install
    After building (and optional -SmokeTest), install locally to %LOCALAPPDATA%\Programs\VDJ DB Cleaner
    with Start Menu shortcuts and Windows Installed Apps registration (via scripts\install-local.ps1).

.PARAMETER DesktopShortcut
    When used with -Install, also create a shortcut on the user's Desktop.

.PARAMETER OutDir
    Output directory for artifacts (default: dist).
#>
[CmdletBinding()]
param(
    [string]$Version = "0.1.0",
    [switch]$InstallBlood,
    [switch]$SkipTests,
    [switch]$SkipInstaller,
    [switch]$SmokeTest,
    [switch]$Dev,
    [switch]$Install,
    [switch]$DesktopShortcut,
    [string]$OutDir = "dist"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BloodPin = "0.0.27"

function Write-Step([string]$Msg) {
    Write-Host ""
    Write-Host "==> $Msg" -ForegroundColor Cyan
}

function Import-VsDevEnvironment {
    if ((Get-Command "cl.exe" -ErrorAction SilentlyContinue) -and $env:LIB -and $env:INCLUDE) {
        Write-Host "MSVC x64 environment already active."
        return
    }
    $vswhereCandidates = @(
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\Installer\vswhere.exe"
    )
    $vswhere = $vswhereCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $vswhere) {
        throw "Visual Studio Build Tools not found. Install 'Desktop development with C++' and a Windows 10/11 SDK."
    }
    $vsPath = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1)
    if (-not $vsPath) {
        throw "No Visual Studio installation with C++ x64 build tools found."
    }
    $vsDevCmd = Join-Path $vsPath "Common7\Tools\VsDevCmd.bat"
    if (-not (Test-Path -LiteralPath $vsDevCmd)) {
        throw "VsDevCmd.bat not found at $vsDevCmd"
    }
    Write-Host "Importing MSVC x64 environment from $vsDevCmd"
    $envDump = & cmd.exe /c "`"$vsDevCmd`" -arch=amd64 -host_arch=amd64 -no_logo && set"
    if ($LASTEXITCODE -ne 0) {
        throw "VsDevCmd.bat failed with exit code $LASTEXITCODE"
    }
    foreach ($line in $envDump) {
        $eq = $line.IndexOf("=")
        if ($eq -gt 0) {
            $k = $line.Substring(0, $eq)
            $v = $line.Substring($eq + 1)
            [System.Environment]::SetEnvironmentVariable($k, $v, "Process")
        }
    }
}

function Ensure-LlvmTools {
    $clang = Get-Command "clang.exe" -ErrorAction SilentlyContinue
    $lld = Get-Command "lld-link.exe" -ErrorAction SilentlyContinue
    if ($clang -and $lld) {
        Write-Host "Found clang: $($clang.Source)"
        Write-Host "Found lld-link: $($lld.Source)"
        return
    }
    $candidates = @(
        "$env:ProgramFiles\LLVM\bin",
        "${env:ProgramFiles(x86)}\LLVM\bin",
        "$env:USERPROFILE\scoop\apps\llvm\current\bin"
    )
    if ($env:VSINSTALLDIR) {
        $candidates += (Join-Path $env:VSINSTALLDIR "VC\Tools\Llvm\x64\bin")
    }
    foreach ($dir in $candidates) {
        if ((Test-Path -LiteralPath (Join-Path $dir "clang.exe")) -and (Test-Path -LiteralPath (Join-Path $dir "lld-link.exe"))) {
            $env:PATH = "$dir;$env:PATH"
            Write-Host "Added LLVM tools to PATH from $dir"
            return
        }
    }
    throw "Clang 16+ and lld-link.exe not found. Install LLVM (e.g. 'winget install LLVM.LLVM') and re-run."
}

function Ensure-Blood {
    $defaultBin = Join-Path $env:LOCALAPPDATA "Programs\Blood\bin"
    $bloodCmd = Get-Command "blood.exe" -ErrorAction SilentlyContinue
    if (-not $bloodCmd) {
        if (Test-Path -LiteralPath (Join-Path $defaultBin "blood.exe")) {
            $env:PATH = "$defaultBin;$env:PATH"
            $bloodCmd = Get-Command "blood.exe" -ErrorAction SilentlyContinue
        }
    }

    $verPattern = "\bblood\s+" + [regex]::Escape($BloodPin) + "\b"
    $ver = ""
    $versionOk = $false
    if ($bloodCmd) {
        $ver = ((& $bloodCmd.Source --version) | Select-Object -First 1)
        if ($LASTEXITCODE -eq 0 -and $ver -match $verPattern) {
            $versionOk = $true
        }
    }

    $needsInstall = (-not $bloodCmd) -or (-not $versionOk)
    if ($needsInstall) {
        if ($InstallBlood) {
            if ($bloodCmd) {
                Write-Step "Upgrading Blood ($ver) to v$BloodPin via official install.ps1"
            } else {
                Write-Step "Installing Blood v$BloodPin via official install.ps1"
            }
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $tmpScript = Join-Path $env:TEMP "blood-install-$BloodPin.ps1"
            Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/anomalyco/blood/v$BloodPin/tools/install/install.ps1" -OutFile $tmpScript | Out-Null
            try {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tmpScript -Version $BloodPin | Out-Host
                if ($LASTEXITCODE -ne 0) {
                    throw "Blood installer failed with exit code $LASTEXITCODE"
                }
            } finally {
                Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
            }
            if (Test-Path -LiteralPath (Join-Path $defaultBin "blood.exe")) {
                $env:PATH = "$defaultBin;$env:PATH"
                $bloodCmd = Get-Command (Join-Path $defaultBin "blood.exe") -ErrorAction SilentlyContinue
            }
            if (-not $bloodCmd) {
                $bloodCmd = Get-Command "blood.exe" -ErrorAction SilentlyContinue
            }
            if (-not $bloodCmd) {
                throw "blood.exe was not found after running install.ps1."
            }
        } elseif ($bloodCmd) {
            throw "Found '$ver', but this workspace requires Blood v$BloodPin (Windows does not support automatic toolchain downloads). Re-run with -InstallBlood to upgrade."
        } else {
            throw "blood.exe not found. Re-run with -InstallBlood or install Blood v$BloodPin manually."
        }
    }

    $ver = ((& $bloodCmd.Source --version) | Select-Object -First 1)
    if ($LASTEXITCODE -ne 0) {
        throw "blood --version failed ($LASTEXITCODE)"
    }
    if ($ver -notmatch $verPattern) {
        throw "Expected Blood v$BloodPin, but '$($bloodCmd.Source)' reported '$ver'."
    }
    Write-Host "Using $ver ($($bloodCmd.Source))"
    return [string]$bloodCmd.Source
}

function Find-Iscc {
    $cmd = Get-Command "ISCC.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Invoke-SmokeTest([string]$ExePath) {
    Write-Step "Running live Windows CLI smoke test (scan -> clean -> verify -> restore)"
    $tmp = Join-Path $env:TEMP ("vdj-cleaner-smoke-" + [guid]::NewGuid().ToString("N"))
    $vdj = Join-Path $tmp "VirtualDJ"
    $music = Join-Path $tmp "Music"
    New-Item -ItemType Directory -Force -Path (Join-Path $vdj "Folders"), (Join-Path $vdj "History"), $music | Out-Null
    try {
        $liveTrack = Join-Path $music "keep.mp3"
        $hiddenTrack = Join-Path $music "hidden.mp3"
        [System.IO.File]::WriteAllText($liveTrack, "live-audio")
        [System.IO.File]::WriteAllText($hiddenTrack, "hidden-audio")

        $mountedLetters = @([System.IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpperInvariant() })
        $offlineLetter = @('Z','Y','X','W','V','U','T','S','R','Q','P','O','N','M','L','K','J','I','H','G','F','E','D') |
            Where-Object { $mountedLetters -notcontains $_ } |
            Select-Object -First 1
        $offlineSongXml = ""
        if ($offlineLetter) {
            Write-Host "Using unmounted drive letter ${offlineLetter}: for offline-drive protection test."
            $offlineSongXml = "`r`n  <Song FilePath=`"${offlineLetter}:\Unplugged\External.mp3`" Flag=`"0`" />"
        } else {
            Write-Warning "All drive letters D:-Z: appear mounted; skipping offline-drive protection check."
        }

        $dbPath = Join-Path $vdj "database.xml"
        $pad = " " * 100000
        $dbOrig = @"
<?xml version="1.0" encoding="UTF-8"?>
<VirtualDJ_Database Version="2026">$pad
  <Song FilePath="$liveTrack" Flag="0">
    <Tags Author="DJ Soup" Title="Keep Me" />
    <Poi Pos="2.500000" Type="cue" Name="Drop" Num="1" />
  </Song>
  <Song FilePath="$music\missing.mp3" Flag="16" />
  <Song FilePath="$hiddenTrack" Flag="1" />
  <Song FilePath="netsearch://td999" Flag="257" />$offlineSongXml
</VirtualDJ_Database>
"@
        $folderPath = Join-Path $vdj "Folders\Crate.vdjfolder"
        $folderOrig = @"
<?xml version="1.0" encoding="utf-8"?>
<VirtualFolder>
  <song path="$liveTrack" />
  <song path="$music\missing.mp3" />
</VirtualFolder>
"@
        $histPath = Join-Path $vdj "History\2026-01-01.m3u"
        $histOrig = "#EXTM3U`r`n#EXTVDJ:<filesize>100</filesize><artist>Old</artist><title>Dead</title>`r`n$music\missing.mp3`r`n$liveTrack`r`n"

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($dbPath, $dbOrig, $utf8NoBom)
        [System.IO.File]::WriteAllText($folderPath, $folderOrig, $utf8NoBom)
        [System.IO.File]::WriteAllText($histPath, $histOrig, $utf8NoBom)

        $scanOut = (& $ExePath --scan --vdj-dir $vdj | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "--scan failed ($LASTEXITCODE): $scanOut" }
        Write-Host $scanOut

        $cleanOut = (& $ExePath --clean --vdj-dir $vdj | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "--clean failed ($LASTEXITCODE): $cleanOut" }
        Write-Host $cleanOut

        $dbAfter = [System.IO.File]::ReadAllText($dbPath, $utf8NoBom)
        if ($dbAfter.Length -ge 4096) { throw "Space padding was not compacted (database.xml length was $($dbAfter.Length) bytes)!" }
        if ($dbAfter -notmatch "keep\.mp3" -or $dbAfter -notmatch 'Poi Pos="2\.500000"') { throw "Live track or Poi cue was lost!" }
        if ($dbAfter -match "missing\.mp3") { throw "Missing track was not removed!" }
        if ($dbAfter -match "hidden\.mp3") { throw "Hidden Flag=1 track was not removed!" }
        if ($dbAfter -notmatch "netsearch://td999") { throw "Default Keep NetSearch entry was unexpectedly removed!" }
        if ($offlineLetter -and $dbAfter -notmatch ([regex]::Escape("${offlineLetter}:\Unplugged\External.mp3"))) {
            throw "Offline ${offlineLetter}: drive track was unexpectedly removed!"
        }

        $histAfter = [System.IO.File]::ReadAllText($histPath, $utf8NoBom)
        if ($histAfter -match "missing\.mp3" -or $histAfter -notmatch "keep\.mp3") {
            throw "History pruning failed!"
        }

        $backupRoot = Join-Path $vdj "VDJ-DB-Cleaner-Backups"
        $backupDir = Get-ChildItem -LiteralPath $backupRoot -Directory | Select-Object -First 1
        if (-not $backupDir) { throw "Backup directory was not created!" }

        $restoreOut = (& $ExePath --restore $backupDir.FullName | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "--restore failed ($LASTEXITCODE): $restoreOut" }
        Write-Host $restoreOut

        if ([System.IO.File]::ReadAllText($dbPath, $utf8NoBom) -cne $dbOrig) { throw "Restored database.xml differs from original!" }
        if ([System.IO.File]::ReadAllText($folderPath, $utf8NoBom) -cne $folderOrig) { throw "Restored Crate.vdjfolder differs from original!" }
        if ([System.IO.File]::ReadAllText($histPath, $utf8NoBom) -cne $histOrig) { throw "Restored History .m3u differs from original!" }

        Write-Host "Smoke test PASSED: scan, clean, padding compaction, Poi preservation, offline drive guard, and byte-exact restore verified!" -ForegroundColor Green
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Push-Location $RepoRoot
try {
    Write-Step "Checking Windows build toolchain"
    Import-VsDevEnvironment
    Ensure-LlvmTools
    $BloodExe = Ensure-Blood
    $env:BLOOD_WIN_DIRECT_LLD = "1"

    $ResolvedOut = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $RepoRoot $OutDir }
    $PortableDir = Join-Path $ResolvedOut "portable"
    New-Item -ItemType Directory -Force -Path $PortableDir | Out-Null

    Write-Step "Locking Blood packages"
    & $BloodExe pkg lock
    if ($LASTEXITCODE -ne 0) { throw "blood pkg lock failed ($LASTEXITCODE)" }

    Write-Step "Running blood check"
    & $BloodExe check
    if ($LASTEXITCODE -ne 0) { throw "blood check failed ($LASTEXITCODE)" }

    Write-Step "Running blood lint"
    & $BloodExe lint
    if ($LASTEXITCODE -ne 0) { throw "blood lint failed ($LASTEXITCODE)" }

    if (-not $SkipTests) {
        Write-Step "Running blood test"
        & $BloodExe test
        if ($LASTEXITCODE -ne 0) { throw "blood test failed ($LASTEXITCODE)" }
    }

    $IconPath = Join-Path $RepoRoot "app\assets\vdj-db-cleaner.ico"
    if (-not (Test-Path -LiteralPath $IconPath)) {
        throw "Application icon missing at '$IconPath'. Run 'python scripts\generate-assets.py' to regenerate it."
    }

    $ExePath = Join-Path $PortableDir "vdj-db-cleaner.exe"
    Write-Step "Building Windows executable ($ExePath)"
    $buildArgs = @("build")
    if ($Dev) { $buildArgs += "--dev" }
    $buildArgs += @("vdj_cleaner.main", "-o", $ExePath)
    & $BloodExe @buildArgs
    if ($LASTEXITCODE -ne 0) { throw "blood build failed ($LASTEXITCODE)" }

    $fvi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($ExePath)
    Write-Host "PE FileVersionInfo: ProductName='$($fvi.ProductName)' FileVersion='$($fvi.FileVersion)'"

    Copy-Item -LiteralPath (Join-Path $RepoRoot "README.md") -Destination (Join-Path $PortableDir "README.md") -Force
    Copy-Item -LiteralPath (Join-Path $RepoRoot "LICENSE") -Destination (Join-Path $PortableDir "LICENSE") -Force

    $PortableZip = Join-Path $ResolvedOut "vdj-db-cleaner-$Version-windows-x64-portable.zip"
    if (Test-Path -LiteralPath $PortableZip) {
        Remove-Item -LiteralPath $PortableZip -Force
    }
    Write-Step "Packaging portable ZIP ($PortableZip)"
    Compress-Archive -Path (Join-Path $PortableDir "*") -DestinationPath $PortableZip -CompressionLevel Optimal

    $Artifacts = @($PortableZip)

    if (-not $SkipInstaller) {
        $Iscc = Find-Iscc
        if (-not $Iscc) {
            Write-Warning "Inno Setup 6 (ISCC.exe) not found; skipping installer build. Install with: winget install JRSoftware.InnoSetup"
        } else {
            Write-Step "Building Inno Setup 6 installer via $Iscc"
            $IssPath = Join-Path $RepoRoot "installer\vdj-db-cleaner.iss"
            & $Iscc "/DAppVersion=$Version" "/DAppExePath=$ExePath" "/DOutputDir=$ResolvedOut" $IssPath
            if ($LASTEXITCODE -ne 0) { throw "ISCC.exe failed ($LASTEXITCODE)" }
            $SetupExe = Join-Path $ResolvedOut "vdj-db-cleaner-$Version-windows-x64-setup.exe"
            if (Test-Path -LiteralPath $SetupExe) {
                $Artifacts += $SetupExe
            }
        }
    }

    $SumsPath = Join-Path $ResolvedOut "SHA256SUMS.txt"
    $sumLines = foreach ($f in $Artifacts) {
        $hash = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $([System.IO.Path]::GetFileName($f))"
    }
    [System.IO.File]::WriteAllLines($SumsPath, $sumLines)

    if ($SmokeTest) {
        Invoke-SmokeTest -ExePath $ExePath
    }

    if ($Install) {
        $InstallScript = Join-Path $RepoRoot "scripts\install-local.ps1"
        if (-not (Test-Path -LiteralPath $InstallScript)) {
            throw "Local installer script not found at '$InstallScript'."
        }
        $installArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $InstallScript, "-ExePath", $ExePath, "-Version", $Version)
        if ($DesktopShortcut) { $installArgs += "-DesktopShortcut" }
        & powershell.exe @installArgs
        if ($LASTEXITCODE -ne 0) { throw "install-local.ps1 failed ($LASTEXITCODE)" }
    }

    Write-Step "Build complete!"
    foreach ($f in $Artifacts) {
        $len = [Math]::Round((Get-Item -LiteralPath $f).Length / 1MB, 2)
        Write-Host "  $f ($len MB)" -ForegroundColor Green
    }
    Write-Host "  $SumsPath" -ForegroundColor Green
} finally {
    Pop-Location
}
