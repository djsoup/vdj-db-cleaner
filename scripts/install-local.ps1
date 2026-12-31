#Requires -Version 5.1
<#
.SYNOPSIS
    Installs or uninstalls VDJ DB Cleaner locally on Windows with Start Menu/Desktop shortcuts
    and Windows Installed Apps registration (no Inno Setup 6 or admin prompt required).

.DESCRIPTION
    Copies vdj-db-cleaner.exe (plus README.md, LICENSE, icon, and a self-contained uninstall.ps1)
    to a per-user directory (%LOCALAPPDATA%\Programs\VDJ DB Cleaner by default), creates Start
    Menu shortcuts (and an optional Desktop shortcut), and registers the app under HKCU Uninstall
    so it can be removed from Windows Settings -> Installed Apps or with -Uninstall.

.PARAMETER ExePath
    Path to the compiled vdj-db-cleaner.exe (defaults to <repo>\dist\portable\vdj-db-cleaner.exe).

.PARAMETER InstallDir
    Target per-user installation directory (default: %LOCALAPPDATA%\Programs\VDJ DB Cleaner).

.PARAMETER Version
    SemVer version recorded in Windows Installed Apps (default: parsed from app\package.blood or 0.1.0).

.PARAMETER Build
    Build vdj-db-cleaner.exe locally first via scripts\build-windows.ps1 -SkipInstaller.

.PARAMETER DesktopShortcut
    Also create a shortcut on the user's Desktop.

.PARAMETER NoStartMenu
    Skip creating the Start Menu folder and shortcuts.

.PARAMETER Launch
    Launch the installed vdj-db-cleaner.exe after installation completes.

.PARAMETER Force
    Stop any running vdj-db-cleaner.exe processes before installing or uninstalling.

.PARAMETER Uninstall
    Remove the installed app, shortcuts, and Windows Installed Apps registration.
    Saved settings (%LOCALAPPDATA%\VDJ-DB-Cleaner) and VirtualDJ backups are preserved.
#>
[CmdletBinding()]
param(
    [string]$ExePath = "",
    [string]$InstallDir = "",
    [string]$Version = "",
    [switch]$Build,
    [switch]$DesktopShortcut,
    [switch]$NoStartMenu,
    [switch]$Launch,
    [switch]$Force,
    [switch]$Uninstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$AppName = "VDJ DB Cleaner"
$AppPublisher = "DJ Soup"
$AppUrl = "https://github.com/djsoup/vdj-db-cleaner"
$AppExeName = "vdj-db-cleaner.exe"
$AppDescription = "Clean VirtualDJ databases, folders, playlists & history"
$RegKeyPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VDJDBCleaner"
$InnoRegKeyPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F3B4D21-9A6E-4C17-B5E2-91D4A7C3E201}_is1"

if (-not $InstallDir) {
    $InstallDir = Join-Path $env:LOCALAPPDATA "Programs\$AppName"
}

$ScriptDir = $PSScriptRoot
$RepoRoot = $null
if ($ScriptDir) {
    $ParentCandidate = Split-Path -Path $ScriptDir -Parent
    if ($ParentCandidate -and (Test-Path -LiteralPath (Join-Path $ParentCandidate "app\package.blood"))) {
        $RepoRoot = $ParentCandidate
    }
}

$StartMenuDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\$AppName"
$DesktopDir = [Environment]::GetFolderPath("Desktop")
$DesktopLnk = if ($DesktopDir) { Join-Path $DesktopDir "$AppName.lnk" } else { "" }

function Write-Step([string]$Msg) {
    Write-Host ""
    Write-Host "==> $Msg" -ForegroundColor Cyan
}

function Get-PackageVersion {
    param([string]$Root)
    if ($Root) {
        $pkgPath = Join-Path $Root "app\package.blood"
        if (Test-Path -LiteralPath $pkgPath) {
            $raw = [System.IO.File]::ReadAllText($pkgPath)
            if ($raw -match 'version\s*:\s*"([^"]+)"') {
                return $Matches[1]
            }
        }
    }
    return "0.1.0"
}

function Stop-AppIfRunning {
    param([bool]$ForceStop)
    $procs = @(Get-Process -Name "vdj-db-cleaner" -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) {
        return
    }
    if (-not $ForceStop) {
        throw "$AppName is currently running ($($procs.Count) process(es)). Close it first or re-run with -Force."
    }
    Write-Host "Stopping running $AppName process(es)..."
    foreach ($p in $procs) {
        try {
            Stop-Process -Id $p.Id -Force -ErrorAction Stop
        } catch {
            Write-Warning "Could not stop PID $($p.Id): $($_.Exception.Message)"
        }
    }
    Start-Sleep -Milliseconds 400
}

function New-Shortcut {
    param(
        [string]$Path,
        [string]$TargetPath,
        [string]$Arguments = "",
        [string]$WorkingDirectory = "",
        [string]$IconLocation = "",
        [string]$Description = ""
    )
    $parent = Split-Path -Path $Path -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $shell = $null
    $shortcut = $null
    try {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($Path)
        $shortcut.TargetPath = $TargetPath
        if ($Arguments) { $shortcut.Arguments = $Arguments }
        if ($WorkingDirectory) { $shortcut.WorkingDirectory = $WorkingDirectory }
        if ($IconLocation) { $shortcut.IconLocation = $IconLocation }
        if ($Description) { $shortcut.Description = $Description }
        $shortcut.Save()
    } finally {
        if ($null -ne $shortcut) {
            [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($shortcut)
        }
        if ($null -ne $shell) {
            [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
        }
    }
}

function Invoke-Uninstall {
    Write-Step "Uninstalling $AppName"
    Stop-AppIfRunning -ForceStop ([bool]$Force)

    if ($DesktopLnk -and (Test-Path -LiteralPath $DesktopLnk)) {
        Remove-Item -LiteralPath $DesktopLnk -Force
        Write-Host "Removed Desktop shortcut: $DesktopLnk"
    }

    if (Test-Path -LiteralPath $StartMenuDir) {
        Remove-Item -LiteralPath $StartMenuDir -Recurse -Force
        Write-Host "Removed Start Menu folder: $StartMenuDir"
    }

    if (Test-Path -LiteralPath $RegKeyPath) {
        Remove-Item -LiteralPath $RegKeyPath -Force
        Write-Host "Removed Windows Installed Apps entry: $RegKeyPath"
    }

    $resolvedInstallDir = $InstallDir
    if (Test-Path -LiteralPath $resolvedInstallDir) {
        $resolvedInstallDir = (Resolve-Path -LiteralPath $resolvedInstallDir).Path
        $currentLocation = (Get-Location).Path
        if ($currentLocation.StartsWith($resolvedInstallDir, [System.StringComparison]::OrdinalIgnoreCase)) {
            Set-Location -LiteralPath $env:TEMP
        }
        try {
            Remove-Item -LiteralPath $resolvedInstallDir -Recurse -Force
            Write-Host "Removed install directory: $resolvedInstallDir"
        } catch {
            Write-Warning "Could not remove all files immediately ($($_.Exception.Message)); scheduling delayed cleanup."
            $cmdArg = "/c ping 127.0.0.1 -n 2 >nul & rmdir /s /q `"$resolvedInstallDir`""
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdArg -WindowStyle Hidden | Out-Null
        }
    } else {
        Write-Host "Install directory not found (already removed): $resolvedInstallDir"
    }

    Write-Host ""
    Write-Host "$AppName uninstalled." -ForegroundColor Green
    Write-Host "Saved settings (%LOCALAPPDATA%\VDJ-DB-Cleaner\settings.json) and VirtualDJ backups (VDJ-DB-Cleaner-Backups) were left untouched."
}

function Invoke-Install {
    if (-not $Version) {
        $Version = Get-PackageVersion -Root $RepoRoot
    }

    if ($Build) {
        if (-not $RepoRoot) {
            throw "-Build can only be used when running scripts\install-local.ps1 from inside the repository."
        }
        $buildScript = Join-Path $RepoRoot "scripts\build-windows.ps1"
        if (-not (Test-Path -LiteralPath $buildScript)) {
            throw "Build script not found at $buildScript"
        }
        Write-Step "Building $AppName v$Version locally (skipping Inno Setup)"
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $buildScript -SkipInstaller -Version $Version
        if ($LASTEXITCODE -ne 0) {
            throw "build-windows.ps1 failed with exit code $LASTEXITCODE"
        }
    }

    if (-not $ExePath) {
        if ($RepoRoot) {
            $ExePath = Join-Path $RepoRoot "dist\portable\$AppExeName"
        } else {
            throw "No -ExePath specified and repository root could not be detected."
        }
    }

    if (-not (Test-Path -LiteralPath $ExePath)) {
        throw "Executable not found at '$ExePath'. Run '.\build.bat' first or run '.\install.bat -Build'."
    }
    $resolvedExe = (Resolve-Path -LiteralPath $ExePath).Path
    $exeSourceDir = Split-Path -Path $resolvedExe -Parent

    if (Test-Path -LiteralPath $InnoRegKeyPath) {
        Write-Warning "An Inno Setup installation of $AppName is already registered in Windows Installed Apps ($InnoRegKeyPath). You can uninstall one of them to avoid duplicate entries."
    }

    Write-Step "Installing $AppName v$Version to $InstallDir"
    Stop-AppIfRunning -ForceStop ([bool]$Force)

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

    $installedExe = Join-Path $InstallDir $AppExeName
    Copy-Item -LiteralPath $resolvedExe -Destination $installedExe -Force

    # Copy supporting docs and icon when present (from repo or portable folder)
    $readmeCandidates = @()
    $licenseCandidates = @()
    $iconCandidates = @()
    if ($RepoRoot) {
        $readmeCandidates += (Join-Path $RepoRoot "README.md")
        $licenseCandidates += (Join-Path $RepoRoot "LICENSE")
        $iconCandidates += (Join-Path $RepoRoot "app\assets\vdj-db-cleaner.ico")
    }
    $readmeCandidates += (Join-Path $exeSourceDir "README.md")
    $licenseCandidates += (Join-Path $exeSourceDir "LICENSE")
    $iconCandidates += (Join-Path $exeSourceDir "vdj-db-cleaner.ico")

    foreach ($cand in $readmeCandidates) {
        if (Test-Path -LiteralPath $cand) {
            Copy-Item -LiteralPath $cand -Destination (Join-Path $InstallDir "README.md") -Force
            break
        }
    }
    foreach ($cand in $licenseCandidates) {
        if (Test-Path -LiteralPath $cand) {
            Copy-Item -LiteralPath $cand -Destination (Join-Path $InstallDir "LICENSE") -Force
            break
        }
    }
    foreach ($cand in $iconCandidates) {
        if (Test-Path -LiteralPath $cand) {
            Copy-Item -LiteralPath $cand -Destination (Join-Path $InstallDir "vdj-db-cleaner.ico") -Force
            break
        }
    }

    $uninstallerPath = Join-Path $InstallDir "uninstall.ps1"
    if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
        $srcScript = (Resolve-Path -LiteralPath $PSCommandPath).Path
        $dstScript = $uninstallerPath
        if (-not $srcScript.Equals($dstScript, [System.StringComparison]::OrdinalIgnoreCase)) {
            Copy-Item -LiteralPath $srcScript -Destination $dstScript -Force
        }
    }

    $createdShortcuts = @()
    if (-not $NoStartMenu) {
        $appLnk = Join-Path $StartMenuDir "$AppName.lnk"
        New-Shortcut `
            -Path $appLnk `
            -TargetPath $installedExe `
            -WorkingDirectory $InstallDir `
            -IconLocation "$installedExe,0" `
            -Description $AppDescription
        $createdShortcuts += $appLnk

        $uninstallLnk = Join-Path $StartMenuDir "Uninstall $AppName.lnk"
        New-Shortcut `
            -Path $uninstallLnk `
            -TargetPath "powershell.exe" `
            -Arguments "-NoProfile -ExecutionPolicy Bypass -File `"$uninstallerPath`" -InstallDir `"$InstallDir`" -Uninstall" `
            -WorkingDirectory $env:TEMP `
            -IconLocation "shell32.dll,131" `
            -Description "Uninstall $AppName"
        $createdShortcuts += $uninstallLnk
    }

    if ($DesktopShortcut) {
        if (-not $DesktopLnk) {
            Write-Warning "Could not determine Desktop folder path; skipping Desktop shortcut."
        } else {
            New-Shortcut `
                -Path $DesktopLnk `
                -TargetPath $installedExe `
                -WorkingDirectory $InstallDir `
                -IconLocation "$installedExe,0" `
                -Description $AppDescription
            $createdShortcuts += $DesktopLnk
        }
    }

    # Estimate install size in KB
    $totalBytes = 0L
    foreach ($item in @(Get-ChildItem -LiteralPath $InstallDir -File -ErrorAction SilentlyContinue)) {
        $totalBytes += [int64]$item.Length
    }
    $estimatedKb = [int][Math]::Max(1, [Math]::Ceiling($totalBytes / 1024.0))

    $uninstallCmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstallerPath`" -InstallDir `"$InstallDir`" -Uninstall"
    $quietUninstallCmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstallerPath`" -InstallDir `"$InstallDir`" -Uninstall -Force"

    if (-not (Test-Path -LiteralPath $RegKeyPath)) {
        New-Item -Path $RegKeyPath -Force | Out-Null
    }
    Set-ItemProperty -Path $RegKeyPath -Name "DisplayName" -Value $AppName -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "DisplayVersion" -Value $Version -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "Publisher" -Value $AppPublisher -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "URLInfoAbout" -Value $AppUrl -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "DisplayIcon" -Value "$installedExe,0" -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "InstallLocation" -Value $InstallDir -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "UninstallString" -Value $uninstallCmd -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "QuietUninstallString" -Value $quietUninstallCmd -Type String
    Set-ItemProperty -Path $RegKeyPath -Name "EstimatedSize" -Value $estimatedKb -Type DWord
    Set-ItemProperty -Path $RegKeyPath -Name "NoModify" -Value 1 -Type DWord
    Set-ItemProperty -Path $RegKeyPath -Name "NoRepair" -Value 1 -Type DWord
    Set-ItemProperty -Path $RegKeyPath -Name "InstallDate" -Value (Get-Date -Format "yyyyMMdd") -Type String

    Write-Step "Install complete!"
    Write-Host "  App:       $installedExe" -ForegroundColor Green
    foreach ($lnk in $createdShortcuts) {
        Write-Host "  Shortcut:  $lnk" -ForegroundColor Green
    }
    Write-Host "  Uninstall: powershell -NoProfile -ExecutionPolicy Bypass -File `"$uninstallerPath`" -InstallDir `"$InstallDir`" -Uninstall" -ForegroundColor Green

    if ($Launch) {
        Write-Host ""
        Write-Host "Launching $AppName..." -ForegroundColor Cyan
        Start-Process -FilePath $installedExe -WorkingDirectory $InstallDir | Out-Null
    }
}

if ($Uninstall) {
    Invoke-Uninstall
} else {
    Invoke-Install
}
