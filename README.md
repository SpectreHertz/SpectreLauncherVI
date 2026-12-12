# Spectre Launcher VI

A Windows launcher for Xbox Series compatibility layers and runtimes.

It manages the game folder, per-build settings, channels and versions, shader/pipeline preparation, save sync and backups, page-file checks and launcher updates. It does **not** contain game files: you must own and supply your own copy of the game.

---

## Supported builds

| Build | Upstream | GPU | Notes |
|---|---|---|---|
| **ReVIctory** | `ReTerryDavis/ReVIctory` | AMD / NVIDIA | Main fork with the Save Pipelines & Quit fix. Source or precompiled. |
| **LARP (AMD)** | `iceboerg00/larp-amd` | AMD | Community AMD fork, FSR 3.1 forced. |
| **LarpCity** | `git.larpcity.xyz/larpcity/larp` | AMD / NVIDIA / Arc | Stable or pre-release/RC. Separate AMD and NVIDIA assets, convertible from the launcher. |
| **Victory Bogdy** | `ByBogdy/victory-bogdy` | AMD | Precompiled runtime. |
| **MiniXS** | `Androtim/MiniXS` | AMD / NVIDIA | Single executable runtime, tuned for low VRAM/RAM. |
| **VODKA** | `skuza-oss/vodka` | NVIDIA only | Performance-oriented runtime. AMD is not supported upstream. |
| **Kestrel-Next** | `niansi12580/kestrel-next` | AMD / NVIDIA / Intel | Custom `kn-*` engine, recognized automatically: `run "<game>" --execute`, `KN_*` paths, D3D12/upscaler runtimes. |

Custom builds added from a GitHub link, a ZIP or an existing folder are inspected automatically: the launcher recognizes Darner, Victory, LARP and Kestrel-Next (`kn-*`) source trees, picks the real executable from `target\release` (ignoring helpers such as `xtask.exe`), sets the correct launch arguments, `VICTORY_*`/`DARNER_*`/`KN_*` environment, data/cache folders, save family and runtime libraries. The same repair runs whenever the build is selected or launched, so an already installed custom build with the wrong executable, process name or arguments is fixed without touching saves. As a fallback the launcher reads the repository README to infer the documented launch command, the launch script, the environment prefix and requirements (Windows SDK `dxc.exe`, .NET 8 Desktop Runtime, page file); missing prerequisites are reported in the log.

---

## Features

- **One launcher, many builds** - the update check follows the selected build.
- **Channel + Version** - choose `Stable` or `Pre-release / RC`, then `Auto (latest)` or pin an exact tag (for example `v1.3.0` or `v1.3.1-amd-rc.4`). The choice is saved per build.
- **GPU variant switch** - for builds that publish both AMD and NVIDIA variants (LarpCity), choose the GPU in the Build page: the launcher switches the runtime and, if the variant is missing, offers to download it while keeping saves, cache and settings.
- **Build updates** - check stable/pre-release updates (releases) or new upstream commits. Commit installation is available for every build with an upstream source (native and custom) and shows a warning first.
- **Synced saves** - one shared vault keeps the newest files of every installed build (LARP, LarpCity, MiniXS, VODKA, ReVIctory, Victory Bogdy and custom builds). Switching build always gives you the same saves.
- **Full Italian / English UI** - switch with the `IT` / `EN` buttons in the top-right corner. Every label, button, notification and message has both languages.
- **First-run setup** - asks for the folder that contains `game_scarlett_master.exe`; the path is stored locally and can be changed later from the gear menu.
- **Sections instead of a wall of buttons** - Home, Build, Build custom, Launch options, Saves, Updates, Pipelines & Shaders, Patch, Launcher and Settings.
- **Launch game** - syncs saves, backs them up, checks for updates and starts the selected build in Series S or Series X mode.
- **Pipelines & shaders** - translate shaders, warm pipelines, rebuild, or clear the cache.
- **Patch page** - automatic page-file check/raise and Microsoft Defender exclusions.
- **Launcher self-update** - checks `launcher-version.json`, verifies the version and SHA-256, then updates the launcher files without touching the game folder or `launcher-config.json`.
- **Portable paths** - everything is relative to the launcher folder; the game folder is chosen by the user.

---

## Requirements

- Windows 10 or Windows 11 (64-bit).
- Windows PowerShell 5.1 (included in Windows).
- Your own unpacked game folder containing `game_scarlett_master.exe` and the `.rpf` archives.
- The builds, either installed by the installer, downloaded from the launcher, or placed manually.

The launcher does not download or distribute game files.

---

## Installation

### Installer (recommended)

Download the latest **SpectreLauncherVI** installer from the releases page, extract it and run `INSTALLA.cmd` (or `INSTALL.ps1`). The installer asks where to install (default: `%LOCALAPPDATA%\SpectreLauncherVI`), copies the files, creates a desktop and Start Menu shortcut that points directly to `SpectreLauncherVI.exe`, and starts the launcher.

The public installer ships the stable preset:

- the launcher;
- **ReVIctory CP6** (precompiled, with the Save Pipelines & Quit fix and FidelityFX);
- **LARP 4.5.1** (stable precompiled runtime).

On the first start the launcher asks for the game folder. Other builds can be installed or updated from the **Build** page.

### Manual installation

1. Extract the launcher release into a folder of your choice.
2. Run `SpectreLauncherVI.exe`.
3. Select the game folder when asked.
4. Open **Build**, select a build and press **Update build** / **Install runtime** to download it.

---

## First start

1. The launcher opens **Home**, with a single **LAUNCH GAME** button.
2. If no game folder is configured, it asks for the folder containing `game_scarlett_master.exe`.
3. Use the **gear** in the top-right corner to change the game folder, switch language, or check launcher updates.
4. Choose the build in **Build**.
5. Press **LAUNCH GAME**.

---

## Channel, version and GPU

On the **Build** page:

- **Channel** - `Stable` lists stable releases only; `Pre-release / RC` also lists release candidates.
- **Version** - `Auto (latest)` follows the channel; picking a tag pins that exact release. Pinned builds skip automatic update notifications.
- **GPU** - for LARP-family builds, choose `AMD` or `NVIDIA`. The launcher switches to that variant's runtime folder and asset filter. If the variant is not installed, it asks to download it; `data\`, `cache\`, logs, backups and settings are kept. Custom builds auto-detect the installed GPU and pick the matching asset.

The same controls are available for custom builds on the **Build custom** page.

To add a custom build, paste a GitHub repository URL. If the repository contains a Cargo workspace it is cloned and compiled; otherwise the launcher installs the latest release automatically, extracting the whole ZIP (executable and runtime files). After a source build, if the configured executable name differs from the compiled binary, the launcher detects the real exe in `target\release` and updates the build automatically. Custom builds installed from a release are verified on every Play: if the executable or any released runtime file is missing, the launcher downloads and restores the release automatically. A local ZIP can also be added from **Add from ZIP**.

Not every project can be converted: VODKA is NVIDIA-only by design (AMD is not supported upstream) and MiniXS already ships AMD and NVIDIA support in the same executable.

MiniXS and VODKA expose their own launch options (window mode, resolution, frame rate, upscaler, upscaler mode, frame generation/generator, NVIDIA Reflex, HDR10 and pipeline workers). The launcher applies them through the `LARP_*` environment variables at launch; these runtimes use their own `settings.ini` and do not read `options.ini`. Every launch also verifies the build runtimes and repairs them when needed: managed builds (LARP, LarpCity, Victory Bogdy, MiniXS, VODKA) download/install the missing runtime, custom builds sync or copy the required libraries, and source builds compile when the executable is missing.

## Telemetry

`TELEMETRY.ps1` shows FPS, frame time, GPU/CPU load, VRAM/RAM and frame generation. **F8** shows or hides the overlay; **double F8** toggles the extended panel with GPU/CPU temperatures, hotspot or memory temperature, clocks, power, GPU/CPU names and driver. Temperature sources are AMD ADL, NVIDIA `nvidia-smi`, and Windows thermal zones for the CPU/Intel when the system exposes them; unavailable sensors show `--`.

---

## Saves

The launcher keeps one shared vault for every installed build:

```text
saves-vault\shared\profile\saves
saves-vault\shared\profile\storage
```

Before launching a build - and also when the launcher starts or you switch build - the launcher:

1. scans every installed build and merges the newest `saves` and `storage` files into the vault;
2. merges the vault into **every installed build**, so all builds have the same saves;
3. makes the usual timestamped backup under the launched build's `backups\`.

The newest file wins, so a save made in LarpCity is immediately available in LARP, MiniXS, VODKA, ReVIctory, Victory Bogdy and custom builds, and vice versa. Settings files are not synced.

---

## Build updates

The **Updates** page has separate checks:

- **Check stable updates** - looks for new releases of the selected build, following the selected channel (stable or pre-release/RC).
- **Check new commits** - looks for commits newer than the installed release/build on the repository's default branch. It works with GitHub and Gitea.
- **Install new commits** - enabled only when commits are found and the build is source-installable. It asks for confirmation with a warning: *"This kind of update may break the build because it has not been released officially yet. Do you want to proceed?"*
  - For **source builds** (ReVIctory and custom builds with `Cargo.toml`) it creates a backup branch and patch, checks out the commit, starts a compilation and then translate + warm pipelines.
  - For **native builds** (LarpCity, LARP, Victory Bogdy, MiniXS, VODKA) it fetches the upstream source into a local source checkout (`sources\<build>`), checks out the selected commit, compiles the matching binary and copies it over the installed build. Game data, saves, cache, runtime libraries and launch options are preserved. If the toolchain is missing, the launcher offers to install it first.
  - Commit installs always keep the previous executable in `backup\` so the build can be restored manually.
- **Update & Prepare** - the existing full source update + compile + shader/pipeline preparation.

Commit checks do not change the release channel and do not install anything until you confirm.

---

## Pipelines and shaders

The first launch of a build may compile shaders and pipelines. This is expected and is cached:

- **ReVIctory** uses the pipeline library plus its delta and the known-pipelines book; subsequent launches load the cached pipelines.
- **LARP-family builds** store created shaders/pipelines in `cache\pipelines\created-shaders.bin` and `created-pipelines.bin`.
- **MiniXS and VODKA** use their own `cache\` folder and compile missing pipelines on demand.

Switching console profile (Series S / Series X) does **not** invalidate the cache: existing pipelines are reused and only missing ones are created.

The **Pipelines & Shaders** page provides translate, warm, rebuild and cache-clear actions. Do not force-kill the game while it is writing its cache.

---

## Patch

- **Paging patch** - reads the current page file and raises it only when it is below the recommended size. Requires administrator rights and a restart. A `.reg` backup is written before the change.
- **Defender exclusions** - adds the game folder, launcher data folders and the build executables to Microsoft Defender exclusions.

---

## Launcher updates

The launcher checks this manifest on the `main` branch at startup, every 30 minutes, and when the window is activated (throttled to avoid duplicate checks):

```text
https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/launcher-version.json
```

Example:

```json
{
  "version": "2.10.1",
  "url": "https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/SpectreLauncherVI-launcher.zip",
  "sha256": "PUT_THE_SHA256_OF_THE_ZIP_HERE",
  "notes": "Launcher update."
}
```

To publish an update:

1. Bump the launcher version in the scripts/config.
2. Build the launcher ZIP (see `tools\build-launcher-release.ps1`).
3. Compute the ZIP SHA-256.
4. Commit `SpectreLauncherVI-launcher.zip` to the repository root (or upload it to a GitHub release).
5. Update `launcher-version.json` with the new version, URL and SHA-256.

The updater only replaces launcher files. It does not overwrite `launcher-config.json`, the build folders, `data\` or the user's game folder.

---

## Directory layout

```text
SpectreLauncherVI\
  Spectre-Launcher-VI-v2.ps1
  Spectre-Launcher-VI-v2.xaml
  Spectre-Launcher-VI.ico
  SpectreLauncherVI.exe
  SpectreLauncherVI.cmd
  launcher-config.json
  launcher-version.json
  APPLY-UPDATE.ps1
  UPDATE-SOURCE.ps1
  TELEMETRY.ps1
  README.md
  assets\
    avatar-jason.png
    avatar-lucia.png
  run-revictory\        (ReVIctory data/cache; source under forks-esterni)
  run-larp\             (LARP)
  run-larpcity\         (LarpCity)
  run-bogdy\            (Victory Bogdy)
  run-minixs\           (MiniXS)
  run-vodka\            (VODKA)
  saves-vault\          (shared save vault: shared)
  backup\               (update backups)
  builds\custom\        (custom builds)
  data\custom\          (custom build data)
```

---

## Troubleshooting

- **The launcher asks for the game folder every time** - make sure the selected folder contains `game_scarlett_master.exe` and press **Save** in the gear menu.
- **The game does not start** - check the selected build in **Build**, the game folder in **Settings**, and that the build runtime is installed (the Build page shows `Runtime: pronto` or `mancante`).
- **Long first launch** - shader/pipeline compilation is expected after the first install or after clearing the cache.
- **Device removed / GPU reset** - close the game, check GPU temperatures and driver, and avoid forcing the build if it repeats. Different builds have different vendor fixes; report the log to the respective upstream project.
- **Launcher update fails** - verify the manifest URL, the release asset and the SHA-256.

---

## Legal

This project contains **no game files and no game assets**. You must own the game and provide your own copy. ReVIctory, LARP, LarpCity, Victory Bogdy, MiniXS and VODKA are separate upstream projects with their own licenses (GPL-3.0-or-later unless stated otherwise); their builds remain under those licenses. The runtimes include AMD FidelityFX, NVIDIA DLSS and other third-party libraries under their own licenses, shipped next to the binaries. The launcher scripts are provided as-is, without warranty. If you redistribute this package, keep the third-party license files with the binaries.

---

## Credits

- ReVIctory upstream: `ReTerryDavis/ReVIctory`
- LARP upstream: `iceboerg00/larp-amd`
- LarpCity upstream: `larpcity/larp` (`git.larpcity.xyz`)
- Victory Bogdy upstream: `ByBogdy/victory-bogdy`
- MiniXS upstream: `Androtim/MiniXS`
- VODKA upstream: `skuza-oss/vodka`
- Launcher: SpectreHertz

