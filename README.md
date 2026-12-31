# VDJ DB Cleaner

A native Windows desktop app (with CLI automation mode) written in **Blood `v0.0.27`** that permanently cleans VirtualDJ databases and prevents deleted or removed tracks from coming back.

Built entirely on your own Windows machine — outputs both a **portable `.zip`** and a per-user **Inno Setup 6 `.exe` installer**.

---

## Why Deleted Files Keep Showing Up in VirtualDJ

1. **"Remove from Search DB" doesn't delete anything**: VirtualDJ keeps the `<Song>` block in `database.xml` and only flips bit `0x01` (`Flag |= 1`, e.g., `64 → 65` for video or `256 → 257` for NetSearch).
2. **History & Playlists resurrect dead tracks**: Whenever VirtualDJ opens or scans `History\**\*.m3u` (with `#EXTVDJ:` metadata), `Folders\**\*.vdjfolder`, `MyLists\**\*.vdjfolder`, or `Playlists\**\*.m3u`, it recreates `<Song>` entries for missing paths.
3. **Multiple per-drive databases**: Besides `%LOCALAPPDATA%\VirtualDJ\database.xml` (VDJ 2023+) and `%USERPROFILE%\Documents\VirtualDJ\database.xml` (classic/upgraded installs), VirtualDJ maintains `X:\VirtualDJ\database.xml` (and legacy `X:\VirtualDJ Local Database v6.xml`) on external/secondary drives — often storing root-relative paths like `\Music\Track.mp3`.

---

## Features & Safety Guarantees

- **All 4 cleanup targets supported**:
  - Missing local files across main and mounted per-drive `database.xml` files
  - Hidden "Removed from Search DB" (`Flag=1`) ghosts (even when the file still exists on disk)
  - Dead references inside `.vdjfolder`, `MyLists`, and `Playlists/*.m3u`
  - Optional NetSearch / streaming entries (`Keep` default / `Hidden Only` / `All`)
  - Optional retired / disconnected drive purging (unmounted drives are **protected by default**; opt in per drive letter)
- **Configurable History resurrection policy**:
  - **Prune Dead** *(default)*: removes dead entries (and their paired `#EXTVDJ:` / `#EXTINF:` lines) from `History\**\*.m3u` so deleted tracks cannot reappear.
  - **Tombstone (Keep History)**: preserves your gig History intact while setting `Flag |= 1` on referenced dead entries in `database.xml` so VirtualDJ keeps them hidden from search.
  - **Skip History**: deletes from `database.xml` and lists only, warning how many removed tracks remain in History.
- **Byte-exact XML & M3U rewriting + padding compaction**: kept `<Song>` blocks (including `<Poi>` hot cues, loops, beatgrids, colors, play counts, and UTF-8 tags) are copied byte-for-byte verbatim. Multi-megabyte blank space runs left behind by VirtualDJ's in-place deletions are automatically compacted outside `<Song>` blocks, and every rewritten XML file is re-validated before touching disk.
- **VirtualDJ process guard**: detects `virtualdj.exe` / `virtualdj8.exe` / `virtualdj_64.exe` and blocks edits while VirtualDJ is open.
- **Automatic timestamped backups & 1-click Restore**: every clean creates `<primary_vdj_home>\VDJ-DB-Cleaner-Backups\backup-<timestamp>\manifest.json` with original byte-exact files and restores atomically.
- **Scan Databases... popup (Quick Scan + Deep Search)**:
  - **Quick Scan** *(default on launch & in popup)* automatically checks `%LOCALAPPDATA%\VirtualDJ`, `%USERPROFILE%\Documents\VirtualDJ`, **OneDrive** (`%USERPROFILE%\OneDrive\Documents\VirtualDJ` & `%OneDrive%\Documents\VirtualDJ`), mounted drive roots (`X:\VirtualDJ`), and saved custom folders.
  - **Deep Search** lets you pick specific mounted drives or folders, scans non-blockingly with a live spinner/counter and **Stop Scan** (keeping everything found so far), skips system/cache/dev/backup directories (while still scanning `AppData`), avoids symlinks, caps depth at 16, and sniffs `<VirtualDJ_Database` XML headers so unrelated `database.xml` files are ignored.
  - Selected custom folders and excluded databases persist in `%LOCALAPPDATA%\VDJ-DB-Cleaner\settings.json` across launches (with **Reset Saved** to restore defaults).
- **Live progress bars everywhere**: startup scanning, library audit/rescan, **Scan Databases...** (Quick Scan & Deep Search), **Backup & Clean**, and **Restore Backup** all run incrementally with a live dark-studio progress bar, phase badge, completion percentage/counts, and current file/folder readout so the window stays responsive instead of appearing frozen.
- **Dark-studio native Windows UI & HiDPI icon**: built with `pkg/ui`, `ui.app`, and a local Win32 shell bridge in `app/c/` (Win32 + D3D12 + DirectWrite — zero Electron or WebView bloat), paired with a 9-size HiDPI `.ico` (`16`–`256` px, 32-bit DIB + PNG).

---

## Building Locally on Windows

No GitHub Actions are used — everything builds right on your Windows 10/11 (x64) PC.

### Prerequisites

- **Visual Studio Build Tools 2022** (or newer) with the **Desktop development with C++** workload and a Windows 10/11 SDK
- **LLVM** (`clang.exe` 16+ and `lld-link.exe`):
  ```powershell
  winget install LLVM.LLVM
  ```
- **Inno Setup 6** (for the installer `.exe`):
  ```powershell
  winget install JRSoftware.InnoSetup
  ```
- **Blood `v0.0.27`** (can be auto-installed by passing `-InstallBlood` below, or manually via the official [Blood installer](https://github.com/anomalyco/blood/releases/tag/v0.0.27))

### One-Command Build

```powershell
git clone https://github.com/djsoup/vdj-db-cleaner.git
cd vdj-db-cleaner
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1 -InstallBlood -SmokeTest
```

Or double-click / run `build.bat` (accepts the same PowerShell flags, e.g., `build.bat -SmokeTest`).

### Outputs (`dist\`)

| Artifact | Description |
|---|---|
| `dist\portable\vdj-db-cleaner.exe` | Standalone native Windows x64 GUI + CLI executable |
| `dist\vdj-db-cleaner-0.1.0-windows-x64-portable.zip` | Portable ZIP archive (`exe` + `README.md` + `LICENSE`) |
| `dist\vdj-db-cleaner-0.1.0-windows-x64-setup.exe` | Per-user Inno Setup 6 installer (no admin prompt required) |
| `dist\SHA256SUMS.txt` | SHA-256 checksums for release artifacts |

### Build Script Flags

- `-Version "0.1.0"` — Version stamp for output filenames
- `-InstallBlood` — Downloads and installs Blood `v0.0.27` if `blood.exe` is missing
- `-SkipTests` — Skips `blood test`
- `-SkipInstaller` — Skips compiling the Inno Setup `.exe`
- `-SmokeTest` — Runs an isolated synthetic `--scan → --clean → verify (including 100 KB space-padding compaction) → --restore` check in `%TEMP%`
- `-Dev` — Unoptimized `--dev` build for faster iteration
- `-Install` — After building (and optional `-SmokeTest`), installs locally to `%LOCALAPPDATA%\Programs\VDJ DB Cleaner\` with Start Menu shortcuts and Windows Installed Apps registration
- `-DesktopShortcut` — When paired with `-Install`, also creates a Desktop shortcut

For example, to build, run tests/smoke-test, and install locally with a Desktop shortcut in one step:

```powershell
.\build.bat -SmokeTest -Install -DesktopShortcut
```

### Local Install & Shortcuts (No Inno Setup Required)

If you want Start Menu / Desktop shortcuts and Windows **Installed Apps** registration without installing Inno Setup 6:

```powershell
# Install the built dist\portable\vdj-db-cleaner.exe (or add -Build to compile first)
.\install.bat -DesktopShortcut -Launch

# Or build (skipping Inno Setup), install, add a Desktop shortcut, and launch:
.\install.bat -Build -DesktopShortcut -Launch

# Uninstall cleanly (preserves settings.json and VirtualDJ backups):
.\install.bat -Uninstall
```

You can also uninstall anytime from **Windows Settings → Apps → Installed Apps** or the Start Menu **Uninstall VDJ DB Cleaner** shortcut.

---

## CLI Usage

Running `vdj-db-cleaner.exe` with no arguments opens the desktop GUI. Passing flags runs headless CLI mode (attaching to the parent console automatically):

```powershell
# Audit only (no files modified)
.\vdj-db-cleaner.exe --scan --report audit.csv

# Preview cleanup plan without modifying files
.\vdj-db-cleaner.exe --clean --dry-run

# Backup & clean with default PruneAll history policy
.\vdj-db-cleaner.exe --clean

# Keep History files intact and tombstone referenced missing tracks with Flag|=1
.\vdj-db-cleaner.exe --clean --history-mode tombstone

# Also purge hidden NetSearch entries and retired drive E:
.\vdj-db-cleaner.exe --clean --include-hidden-netsearch --purge-drive E

# List and restore timestamped backups
.\vdj-db-cleaner.exe --list-backups
.\vdj-db-cleaner.exe --restore "C:\Users\You\AppData\Local\VirtualDJ\VDJ-DB-Cleaner-Backups\backup-2026-12-30T06-30-00Z"
```

---

## Workspace Layout

```text
vdj-db-cleaner/
├── workspace.blood                 # Blood v0.0.27 workspace manifest
├── core/                           # Pure Blood library (vdj_core)
│   ├── package.blood
│   └── src/                        # Path utils, discovery, XML/M3U rewriters, analyzer, backup, report, tests
├── app/                            # Native Windows GUI + CLI (vdj_cleaner)
│   ├── package.blood
│   ├── assets/vdj-db-cleaner.ico   # 9-size HiDPI dark-studio Windows icon (16–256 px DIB + PNG)
│   ├── c/                          # Win32 shell bridge (file dialogs, Explorer, drive/process probes) + non-Windows stub
│   └── src/                        # WinProbeSys, CLI, state, ui_views, main, headless UI tests
├── installer/                      # Per-user Inno Setup 6 script + dark-studio BMP assets
├── scripts/
│   ├── build-windows.ps1           # Local Windows build, packaging & smoke-test script
│   ├── install-local.ps1           # Per-user local installer/uninstaller & shortcut script (no Inno Setup needed)
│   └── generate-assets.py          # Reproducible Pillow generator for .ico and .bmp assets
├── build.bat                       # Convenience wrapper for scripts\build-windows.ps1
└── install.bat                     # Convenience wrapper for scripts\install-local.ps1
```

---

## License

MIT — see [LICENSE](LICENSE).
