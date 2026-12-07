# Spectre Launcher VI

A Windows launcher for two Xbox Series S compatibility layers:

- **ReVIctory** - the main, stable ReVIctory build.
- **LARP (AMD)** - the community AMD fork of LARP, tuned for Radeon cards.

The launcher handles the game folder, per-build settings, shader/pipeline preparation, save backups, page-file checks and launcher updates. It does **not** contain game files: you must own and supply your own copy of the game.

---

## Features

- **Two builds in one launcher** - pick ReVIctory or LARP (AMD) and the update check follows the selected build.
- **First-run setup** - asks for the folder that contains `game_scarlett_master.exe`; the path is stored locally and can be changed later from the gear menu.
- **Italian / English UI** - switch with the `IT` / `EN` buttons in the top-right corner.
- **Sections instead of a wall of buttons** - Home, Build, Updates, Pipelines & Shaders, Patch, Launcher and Settings. Every action has a short description.
- **Launch game** - starts the selected build after backing up saves and checking for updates.
- **Pipelines & shaders** - translate shaders, warm pipelines, rebuild, or clear the cache.
- **Patch page** - automatic page-file check/raise and Microsoft Defender exclusions.
- **Launcher self-update** - checks `launcher-version.json` from this repository, verifies the version and SHA-256, then updates the launcher files without touching the game folder or `launcher-config.json`.
- **Portable paths** - no developer paths are baked in. Everything is relative to the launcher folder, and the game folder is chosen by the user.

---

## Requirements

- Windows 10 or Windows 11 (64-bit).
- Windows PowerShell 5.1 (included in Windows).
- Your own unpacked game folder containing `game_scarlett_master.exe` and the `.rpf` archives.
- The two builds, either installed by the installer or placed manually under `builds\`.

The launcher does not download or distribute game files.

---

## Installation

### Installer (recommended)

Download the latest **SpectreLauncherVI** installer from the releases page, extract it and run `INSTALLA.cmd` (or `INSTALL.ps1`). The installer asks where to install (default: `%LOCALAPPDATA%\SpectreLauncherVI`), copies the files, creates a desktop and Start Menu shortcut, and starts the launcher. Administrator rights are not required for the install itself; the page-file patch asks for them only when you use it. It installs:

- the launcher;
- **ReVIctory** (precompiled, with the Save Pipelines & Quit fix);
- **LARP (AMD)** (precompiled runtime and `larp.exe`, with the launcher's FSR 3.1 / stability defaults).

On the first start the launcher asks for the game folder. The builds are already compiled: only shader translation and pipeline compilation are needed on first launch.

### Manual installation

1. Extract the release into a folder of your choice.
2. Copy the precompiled builds into:
   - `builds\revictory\` - ReVIctory files (`target\release\victory.exe`, `scripts\play.ps1`, `build-info.txt`).
   - `builds\larp\` - the LARP runtime (`series-s.cmd`, `bin\larp.exe`, `bin\fsr\`, `bin\dlss\`, `bin\shader-replace\`, `options.ini`).
3. Run `SpectreLauncherVI.cmd`.
4. Select the game folder when asked.

---

## First start

1. The launcher opens **Home**, with a single **LAUNCH GAME** button.
2. If no game folder is configured, it asks for the folder containing `game_scarlett_master.exe`.
3. Use the **gear** in the top-right corner to change the game folder, switch language, or check launcher updates.
4. Choose the build in **Build**.
5. Press **LAUNCH GAME**.

The game folder is validated by looking for `game_scarlett_master.exe`. The same folder is used by both builds.

---

## Builds

### ReVIctory

- Main ReVIctory fork.
- Includes the **Save Pipelines & Quit** fix.
- Update check: `ReTerryDavis/ReVIctory` releases and commits.
- Caches: `data\revictory\cache` (shaders, pipelines, images).
- Saves and settings: `data\revictory\data`.

### LARP (AMD)

- Community AMD fork: `iceboerg00/larp-amd`.
- Runtime layout: `builds\larp\` (`series-s.cmd`, `bin\larp.exe`, FSR/DLSS DLLs, shader replacements).
- The launcher forces **FSR 3.1** (`LARP_FSR_VERSION=3`) and applies the tested defaults:
  - `xess_fg = off`
  - `pipeline_wait = 8`
  - `heap_nonuniform = default,3e7c51f5a390d0f0`
  - `pipeline_hold = drawn`
- Update check: `iceboerg00/larp-amd` releases and commits.
- Caches: `builds\larp\cache`.
- Saves and settings: `builds\larp\data`.

Both builds are **precompiled** in the installer. The launcher hides/disable source-only actions (Compile, Update & Prepare) for precompiled builds; use the installer or the release to update the builds.

---

## Pipelines and shaders

The first launch of a build may compile shaders and pipelines. This is expected and is cached:

- **ReVIctory** uses the pipeline library plus its delta and the known-pipelines book; subsequent launches load the cached pipelines.
- **LARP** stores created shaders/pipelines in `cache\pipelines\created-shaders.bin` and `created-pipelines.bin`; subsequent launches load those blobs.

The **Pipelines & Shaders** page provides:

- **Translate shaders** - translate the game shaders into the cache.
- **Warm pipelines** - pre-warm known pipelines.
- **Rebuild (translate + warm)** - full preparation.
- **Clear shaders / cache** - delete rebuildable caches; saves and settings stay.

Do not force-kill the game while it is writing its cache. Close it normally (`Alt+F4` / window close), which runs the suspend/save path.

---

## Patch

- **Paging patch** - reads the current page file and raises it only when it is below the recommended size (24 GB on 24 GB+ systems, 16 GB on 16 GB systems, 12 GB on 8 GB systems). Requires administrator rights and a restart. A `.reg` backup is written before the change.
- **Defender exclusions** - adds the game folder, launcher data folders and the build executables to Microsoft Defender exclusions.

---

## Launcher settings (gear)

The gear in the top-right corner opens **Settings**:

- **Game folder** - the folder containing `game_scarlett_master.exe`. Use **Browse** or paste the path and press **Save**.
- **Check launcher updates** - checks `launcher-version.json` from this repository and, when a newer version exists, downloads the release ZIP, verifies its SHA-256 and updates the launcher files.

The language buttons (`IT` / `EN`) are next to the gear and apply immediately. The choice is saved in `launcher-config.json`.

---

## Launcher updates

The launcher checks this manifest on the `main` branch:

```text
https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/launcher-version.json
```

Example:

```json
{
  "version": "2.0.0",
  "url": "https://github.com/SpectreHertz/SpectreLauncherVI/releases/download/v2.0.0/SpectreLauncherVI-launcher.zip",
  "sha256": "PUT_THE_SHA256_OF_THE_ZIP_HERE",
  "notes": "Launcher update."
}
```

To publish an update:

1. Bump the launcher version in the scripts/config.
2. Build the launcher ZIP (see `tools\build-launcher-release.ps1`).
3. Compute the ZIP SHA-256.
4. Create a GitHub release and upload the ZIP.
5. Update `launcher-version.json` with the new version, URL and SHA-256.

The updater only replaces launcher files. It does not overwrite `launcher-config.json`, `builds\`, `data\` or the user's game folder.

---

## Directory layout

```text
SpectreLauncherVI\
  Spectre-Launcher-VI-v2.ps1
  Spectre-Launcher-VI-v2.xaml
  Spectre-Launcher-VI.ico
  SpectreLauncherVI.cmd
  launcher-config.json
  launcher-version.json
  PATCH-PAGEFILE.ps1
  README.md
  scripts\
    AVVIA-REVICTORY.ps1
    CHIUDI-REVICTORY.ps1
    RUN-REVICTORY.ps1
  builds\
    revictory\
      target\release\victory.exe
      scripts\play.ps1
      build-info.txt
    larp\
      series-s.cmd
      series-x.cmd
      options.ini
      bin\larp.exe
      bin\fsr\...
      bin\dlss\...
      bin\shader-replace\...
  data\
    revictory\        (created at first run: cache, data, backups)
```

---

## Troubleshooting

- **The launcher asks for the game folder every time** - make sure the selected folder contains `game_scarlett_master.exe` and press **Save** in the gear menu.
- **The game does not start** - check the selected build in **Build**, the game folder in **Settings**, and that the build executable exists under `builds\`.
- **Long first launch** - shader/pipeline compilation is expected after the first install or after clearing the cache. Keep the game open until the on-screen counter reaches 100%.
- **Device removed / GPU reset** - close the game, check GPU temperatures and driver, and avoid forcing the build if it repeats. ReVIctory and LARP have different AMD-specific fixes; report the log to the respective upstream project.
- **Launcher update fails** - verify the manifest URL, the release asset and the SHA-256.

---

## Legal

This project contains **no game files and no game assets**. You must own the game and provide your own copy. ReVIctory and LARP are separate upstream projects with their own licenses (GPL-3.0-or-later unless stated otherwise); their builds remain under those licenses. The LARP runtime includes AMD FidelityFX and NVIDIA DLSS libraries under their own licenses, and the ReVIctory build includes the AMD FidelityFX DLLs under the license file shipped next to them. Intel XeSS is not shipped; LARP downloads it only if you enable XeSS frame generation. The launcher scripts are provided as-is, without warranty. If you redistribute this package, keep the third-party license files with the binaries.

---

## Credits

- ReVIctory upstream: `ReTerryDavis/ReVIctory`
- LARP (AMD) upstream: `iceboerg00/larp-amd`
- Launcher: SpectreHertz
