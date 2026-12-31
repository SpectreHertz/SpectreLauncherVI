# Spectre Launcher VI

A Windows launcher for compatibility layers and runtimes.

It manages the game folder, per-build settings, channels and versions, shader/pipeline preparation, save sync and backups, page-file checks and launcher updates. It does **not** contain or distribute game content; use it only with content you are entitled to use.

---

## Supported builds

| Build | Upstream | GPU | Notes |
|---|---|---|---|
| **LARP (AMD)** | `iceboerg00/larp-amd` | AMD | Community AMD fork, FSR 3.1 forced. |
| **LarpCity** | `github.com/larpcity/larp` | AMD / NVIDIA / Arc | Stable or pre-release/RC. Separate AMD and NVIDIA assets, convertible from the launcher. |
| **Victory Bogdy** | `git.victorybogdy.com/victory-bogdy/victory-bogdy` · Radicle `rad:zAcnoYcDAjaT2pVwiEwrtdHZ2DRk` | AMD | Precompiled runtime. Newer releases ship split ZIP parts with SHA-256 checksums, merged and verified automatically. When `git.victorybogdy.com` is unreachable, the launcher reads the read-only GTA Hub mirror of the official repository (versions and downloads) and uses the Radicle repository for version/tag/commit information. |
| **MiniXS** | `Androtim/MiniXS` | AMD / NVIDIA | Single executable runtime, tuned for low VRAM/RAM. |
| **VODKA** | `git.vodka.build/skuza/vodka` | NVIDIA; AMD RDNA 2+ experimental | Performance-oriented runtime. AMD RDNA 2+ support is experimental in the same package. Project closed: update checks and automatic updates are disabled in the launcher; the installed build remains usable. |
| **VODKA RDNA** | `git.vodka.build/skuza/vodka` | AMD RDNA 2/3/4 | VODKA build configured for AMD RDNA 2/3/4, using the same upstream package and VODKA list optimizations. Experimental. Project closed: update checks and automatic updates are disabled in the launcher; the installed build remains usable. |
| **Vodka Continued** | `codefloe.com/ClemEsBot1/vodka-continued` (GTA Hub mirror `git.gtahub.st/ClemEsBot1/vodka-continued`) | AMD RDNA 2/3/4 / NVIDIA RTX | Maintained VODKA fork (lower memory use, fewer freezes, new launcher, FSR/DLSS/XeSS with frame generation, 15 languages). Added from PortWatch and updated from Codefloe releases, with GTA Hub mirror/download fallback. `vodka-continued-win64.zip` is verified against `SHA256SUMS.txt`; saves, settings, runtimes, mods, scripts and VISE files survive updates. |
| **Kestrel-Next** | `niansi12580/kestrel-next` | AMD / NVIDIA / Intel | Custom `kn-*` engine, recognized automatically: `run "<game>" --execute`, `KN_*` paths, D3D12/upscaler runtimes. |

Custom builds added from a GitHub or Codefloe link, a Radicle link (`rad:z...`, optionally with `@seed`, or a `radicle.network/nodes/<seed>/...` URL), a ZIP or an existing folder are inspected automatically: the launcher recognizes Darner, Victory, LARP and Kestrel-Next (`kn-*`) source trees, picks the real executable from `target\release` (ignoring helpers such as `xtask.exe`), sets the correct launch arguments, `VICTORY_*`/`DARNER_*`/`KN_*` environment, data/cache folders, save family and runtime libraries. The same repair runs whenever the build is selected or launched, so an already installed custom build with the wrong executable, process name or arguments is fixed without touching saves. As a fallback the launcher reads the repository README to infer the documented launch command, the launch script, the environment prefix and requirements (Windows SDK `dxc.exe`, .NET 8 Desktop Runtime, page file); missing prerequisites are reported in the log.

### Radicle and other forges

Besides GitHub and Gitea/Forgejo, the launcher supports **Radicle** repositories (`rad:z...`):

- **Resolution**: `rad:z...`, `rad:z...@seed-host` and explorer URLs such as `https://radicle.network/nodes/oak.radicle.garden/rad%3A...` are recognized. The launcher queries the seed node's `radicle-httpd` API (`oak.radicle.garden`, `iris.radicle.network` or the seed named in the identifier); PortWatch entries that point to a Radicle repository are matched against the installed builds instead of being ignored.
- **Versions and commits**: tags (from the seed's git endpoint) and `CHANGELOG.md` version headings are read directly, so version lists, latest-release checks and commit checks still work when a project's main git host is down. Tags are also used as the release list for source-only Radicle projects; installing such a tag requires an official release asset or a source build.
- **Cloning**: source builds and custom builds can clone from a Radicle seed via its git smart-HTTP endpoint (`https://<seed>/rad:z...`).
- **Release mirrors**: when a non-GitHub forge is unreachable, the launcher retries the read-only GTA Hub mirror (`git.gtahub.st/github/<host>--<owner>--<repo>`), which mirrors releases and assets (used by Victory Bogdy and VODKA). Unreachable hosts are remembered for a few minutes so the fallback is immediate on the next request.

### Codefloe

**Codefloe** (`codefloe.com`) is Gitea-based and is supported for releases, versions, commits, assets and custom builds:

- **Releases and checks**: release lists, tags and commit checks use the Codefloe Gitea API (`/api/v1`). PortWatch entries such as `codefloe.com/ClemEsBot1/vodka-continued` are recognized and matched to the built-in Vodka Continued build.
- **Downloads and updates**: Codefloe release downloads are rate-limited (HTTP 429) and newer releases may carry no assets while linking GTA Hub in the release body. The launcher therefore merges assets from the project's GTA Hub mirror (`git.gtahub.st/<owner>/<repo>`) and from GTA Hub links in the release body, preferring the mirror URL for downloads. If Codefloe is unreachable, the GTA Hub API is used directly.
- **Checksums**: when the forge API exposes no asset digest (Codefloe 1.1.2 / GTA Hub), `SHA256SUMS.txt` from the same release is fetched and the downloaded ZIP is verified before extraction.
- **Vodka Continued**: downloaded from Codefloe/GTA Hub, installed in `run-vodka-continued\`, launched directly as `vodka-continued.exe run "<game>" --execute --console series-s`, shares saves with the VODKA/LARP family and uses the same VISE/Spectre Menu/speedometer stack.

---

## Features

- **One launcher, many builds** - the update check follows the selected build.
- **Channel + Version** - choose `Stable` or `Pre-release / RC`, then `Auto (latest)` or pin an exact tag (for example `v1.3.0` or `v1.3.1-amd-rc.4`). The choice is saved per build.
- **GPU variant switch** - for builds that publish both AMD and NVIDIA variants (LarpCity), choose the GPU in the Build page: the launcher switches the runtime and, if the variant is missing, offers to download it while keeping saves, cache and settings.
- **Build updates** - check stable/pre-release updates (releases) or new upstream commits. Commit installation is available for every build with an upstream source (native and custom) and shows a warning first.
- **Synced saves** - one shared vault keeps the newest files of every installed build (LARP, LarpCity, MiniXS, VODKA, VODKA RDNA, Vodka Continued, Victory Bogdy and custom builds). Switching build always gives you the same saves.
- **Full Italian / English UI** - switch with the `IT` / `EN` buttons in the top-right corner. Every label, button, notification and message has both languages.
- **First-run setup** - asks for the game folder; the path is stored locally and can be changed later from the gear menu.
- **Sections instead of a wall of buttons** - Home, Build, Build custom, Launch options, Build Optimization, Multiplayer, Mods, Overlay, Saves, Updates, Pipelines & Shaders, Patch, Launcher and Settings.
- **Launch game** - syncs saves, backs them up, checks for updates and starts the selected build with the selected console profile.
- **Pipelines & shaders** - translate shaders, warm pipelines, rebuild, or clear the cache.
- **Mods** - curated mods plus the live PortWatch catalogue, filtered by build compatibility, search and category. Single-player only: launchers, mod menus and multiplayer mods are excluded. GitHub releases are installed and updated automatically; update checks run at startup.
- **Mod menu + speedometer on every build** - the Mod menu switch (experimental, off by default) is launcher-wide: it installs VISE, the Spectre Menu script (`HOME` or `LB + RB + D-pad giu` on controller), Spectre Estates (`INSERT`) and the telemetry writer on every build you launch (VODKA, VODKA RDNA, Victory Bogdy, LarpCity, LARP, MiniXS, Clancy and custom builds with a runner exe). Victory Bogdy's bundled Bogdy Menu and ViceHook are moved to `mods_disabled_external` so they do not steal the keys, and VISE/Spectre files survive Bogdy and custom-build updates. **Clancy** loads VISE from `mods\vise` (without `xinput1_4.dll`): the launcher installs `vise_core.dll`, `ViceHook.dll`, `plugins`, `profiles`, `scripts` and `vise.ini` there, deploys Spectre into `mods\vise\scripts` and points the speedometer at `mods\vise\scripts\.data\spectre_menu.json`. **VISE auto-update**: at startup (and before launching a build) the launcher checks the latest VISE release from `letilav0/VISE`, verifies the bundle SHA-256 and silently upgrades every installed VISE copy that is older, keeping `vise.ini`, user scripts, profiles, saves and the disabled-plugin layout (extra plugins disabled, ViceHook handled per build) and then redeploys Spectre Menu/Estates. An offline check never blocks the launcher and leaves the installed version untouched. Turning the menu off keeps the telemetry script installed with the hotkey disabled, so the speedometer keeps working on every build; both are removed only when the speedometer is off too. Kelvaroq remains excluded until its dedicated script-hook variant is wired. Single-player only.
- **Multiplayer page** - lists the public servers of [AmericasM](https://americasm.tech), a separate multiplayer program, and joins one with the AmericasM already installed. The launcher does not include or download AmericasM, and it is not part of the Mods page. The list is requested only while the page is open.
- **Overlay page** - controls the F8 telemetry bar, the mod menu and the in-game speedometer (km/h or mph) with settings saved immediately.
- **Adaptive speedometer** - visible only in vehicles and hidden on foot; it fades out during dialogues and cutscenes and returns when they end. Every vehicle type (car, motorcycle, jet ski, aircraft, boat) uses the same compact HUD card as the game's turn indicator, with the same size and graphics: dark panel, teal icon tile and two lines of text. It sits at the bottom-left, above the turn-by-turn panel and the green street-name label. Shows speed, gear, GPS distance or heading, and altitude for aircraft. Follows the launcher language (IT/EN).
- **Patch page** - automatic page-file check/raise and security-software exclusions.
- **Launcher self-update** - checks `launcher-version.json`, verifies the version and SHA-256, then updates the launcher files without touching the game folder or `launcher-config.json`.
- **Portable paths** - everything is relative to the launcher folder; the game folder is chosen by the user.

---

## Requirements

- Windows 10 or Windows 11 (64-bit).
- Windows PowerShell 5.1 (included in Windows).
- Your own unpacked game folder with the files required by the selected runtime.
- The builds, either installed by the installer, downloaded from the launcher, or placed manually.

The launcher does not download or distribute game files.

---

## Installation

### Installer (recommended)

Download the latest **SpectreLauncherVI** installer from the releases page, extract it and run `INSTALLA.cmd` (or `INSTALL.ps1`). The installer asks where to install (default: `%LOCALAPPDATA%\SpectreLauncherVI`), copies the files, creates a desktop and Start Menu shortcut that points directly to `SpectreLauncherVI.exe`, and starts the launcher.

The public installer ships the stable preset:

- the launcher;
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
2. If no game folder is configured, it asks for the game folder.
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

To add a custom build, paste a GitHub or Codefloe repository URL. If the repository contains a Cargo workspace it is cloned and compiled; otherwise the launcher installs the latest release automatically, extracting the whole ZIP (executable and runtime files). After a source build, if the configured executable name differs from the compiled binary, the launcher detects the real exe in `target\release` and updates the build automatically. Custom builds installed from a release are verified on every Play: if the executable or any released runtime file is missing, the launcher downloads and restores the release automatically. A local ZIP can also be added from **Add from ZIP**.

Not every project can be converted: VODKA now ships experimental AMD RDNA 2+ support in the same package as the NVIDIA build, and MiniXS already ships AMD and NVIDIA support in the same executable.

MiniXS and VODKA expose their own launch options (window mode, resolution, frame rate, upscaler, upscaler mode, frame generation/generator, NVIDIA Reflex, HDR10 and pipeline workers). The launcher applies them through the `LARP_*` environment variables at launch; these runtimes use their own `settings.ini` and do not read `options.ini`. Every launch also verifies the build runtimes and repairs them when needed: managed builds (LARP, LarpCity, Victory Bogdy, MiniXS, VODKA) download/install the missing runtime, custom builds sync or copy the required libraries, and source builds compile when the executable is missing.

## Telemetry

`TELEMETRY.ps1` shows FPS, frame time, GPU/CPU load, VRAM/RAM and frame generation. **F8** shows or hides the overlay; **double F8** toggles the extended panel with GPU/CPU temperatures, hotspot or memory temperature, clocks, power, GPU/CPU names and driver. Temperature sources are AMD ADL, NVIDIA `nvidia-smi`, and Windows thermal zones for the CPU/Intel when the system exposes them; unavailable sensors show `--`.

The same script draws the adaptive in-game speedometer when enabled from the **Overlay** page: it appears only in vehicles, hides on foot, fades out during dialogues and cutscenes and returns when they end, and uses a different layout per vehicle type (car, motorcycle, aircraft, boat, jet ski), all in the same 300Ã—62 bottom-left card styled after the game's turn indicator. The card starts just above the minimap and rises above the navigation turn panel while a GPS route is active, and above the vehicle info strip for the first seconds after entering a vehicle, then returns to its resting spot. Positioning uses only telemetry from the game script (no screen capture, so there is no FPS cost). Engine, fuel and turbo status icons sit next to the speed unit, and a faint watermark of the current vehicle brand (39 emblems, or the brand wordmark for the remaining makes) fills the left panel. Labels and units follow the launcher language (IT/EN). While the speedometer is visible the telemetry bar stays hidden.

---

## Spectre Menu

### Clancy

Clancy (`ka1qux/clancy-larp`, added automatically from PortWatch) is launched directly as `bin\clancy.exe run "<game>\game_scarlett_master.exe" --execute --console series-s` with the launcher's own data and cache folders: `CLANCY_DATA_DIR` = `data\portwatch\pw-clancy-larp\data`, `CLANCY_CACHE_DIR` = `data\portwatch\pw-clancy-larp\cache`, `CLANCY_GAME_DIR` = the selected game folder. Sensible defaults for a direct launch are set in the process environment (`CLANCY_DISPLAY_SIZE=host`, `CLANCY_DISPLAY_MODE=borderless`, `CLANCY_FRAME_RATE=60`); a `user.env` in `builds\portwatch\pw-clancy-larp` can override any of them (for example `CLANCY_UPSCALER_SCALE=quality`).

- **Dependencies**: on install and before the first launch the launcher provisions `bin\D3D12\D3D12Core.dll` + `d3d12SDKLayers.dll` from Microsoft's Agility SDK 1.620.2 NuGet package (signature-checked) and reuses the signed FSR DLLs already installed with VODKA/VODKA RDNA/LarpCity for `bin\fsr`. If the DirectX DLLs still cannot be fetched, the launcher opens `Clancy Launcher.exe` once so its wizard can download them.
- **Saves**: the shared save vault synchronises Clancy's `data\portwatch\pw-clancy-larp\data` profile with every other build (import/export/backups work as usual); existing saves in `Clancy\data` or `%LOCALAPPDATA%\clancy\data` are migrated on first launch when the launcher data folder is empty.
- **VISE**: installed in `mods\vise` (the layout Clancy starts by itself) with the Spectre Menu, Spectre Estates and the speedometer; Clancy and VISE files survive Clancy updates.

Spectre Menu (`spectre_menu.luau`, VISE) uses VISE's GTA VI UI kit for the game's purple-page look, fonts, button icons, sounds, pause look and controller hints. Open it with **HOME** on keyboard or **LB + RB + D-pad giu** on controller; the D-pad / arrow keys move, **A / Enter** selects, **B / Backspace** goes back, **LB / RB** or **Q / E** switch tabs (left/right arrows also switch tabs on action rows, e.g. the categories in Auto) and **Y / F** heals quickly. Tabs: **Giocatore** (god mode, infinite ammo, never wanted, max health, infinite stamina/focus, fast run, invisibility, slow motion), **Soldi** (bank credit), **Veicolo** (repair, clean, straighten, boost, nitro refill, spawn sedan), **Mondo** (weather choice, hour slider, clock freeze, waypoint teleport, map reveal) and **Auto** (curated cars plus motorcycles/bicycles, boats, aircraft and helicopters, emergency/military vehicles, work/transport vehicles, classic/off-road models, police/taxi preset versions and special wrapped versions; trailers, trains and damaged variants are left out). Spawning a preset version creates the base model and applies the game's original preset hash (lightbar, livery, kit). Gameplay controls are blocked while the menu is open and the game world is held at 5% speed (effectively paused, clamped safely above the game's time-scale lock); closing the menu restores normal speed, or 0.25x when slow motion is enabled. The launcher deploys Spectre on every supported build (including Victory Bogdy, MiniXS and custom builds) and keeps it across updates; the same script writes the speedometer telemetry, so the HUD works on whichever build you select, even with the menu hotkey turned off. The launcher keeps VISE updated automatically (currently 1.0.1 or newer), which also brings the DualSense GameInput fixes under VODKA.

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

The newest file wins, so a save made in LarpCity is immediately available in LARP, MiniXS, VODKA, VODKA RDNA, Vodka Continued, Victory Bogdy and custom builds, and vice versa. Settings files are not synced.

---

## Build updates

The **Updates** page has separate checks:

- **Check stable updates** - looks for new releases of the selected build, following the selected channel (stable or pre-release/RC).
- **Check new commits** - looks for commits newer than the installed release/build on the repository's default branch. It works with GitHub, Gitea/Forgejo and Radicle.
- **Install new commits** - enabled only when commits are found and the build is source-installable. It asks for confirmation with a warning: *"This kind of update may break the build because it has not been released officially yet. Do you want to proceed?"*
  - For **source builds** (custom builds with `Cargo.toml`) it creates a backup branch and patch, checks out the commit, starts a compilation and then translate + warm pipelines.
  - For **native builds** (LarpCity, LARP, Victory Bogdy, MiniXS, VODKA, VODKA RDNA) it fetches the upstream source into a local source checkout (`sources\<build>`), checks out the selected commit, compiles the matching binary and copies it over the installed build. Game data, saves, cache, runtime libraries and launch options are preserved. If the toolchain is missing, the launcher offers to install it first.
  - Commit installs always keep the previous executable in `backup\` so the build can be restored manually.
- **Update & Prepare** - the existing full source update + compile + shader/pipeline preparation.

Commit checks do not change the release channel and do not install anything until you confirm.

---

## Pipelines and shaders

The first launch of a build may compile shaders and pipelines. This is expected and is cached:

- **LARP-family builds** store created shaders/pipelines in `cache\pipelines\created-shaders.bin` and `created-pipelines.bin`.
- **MiniXS, VODKA, VODKA RDNA and Vodka Continued** use their own `cache\` folder and compile missing pipelines on demand. Vodka Continued keeps its cache in `run-vodka-continued\cache` (`LARP_CACHE_DIR`).

Switching console profile does **not** invalidate the cache: existing pipelines are reused and only missing ones are created.

The **Pipelines & Shaders** page provides translate, warm, rebuild and cache-clear actions. Do not force-kill the game while it is writing its cache.

---

## Patch

- **Paging patch** - reads the current page file and raises it only when it is below the recommended size. Requires administrator rights and a restart. A `.reg` backup is written before the change.
- **Defender exclusions** - adds the game folder, launcher data folders and the build executables to security-software exclusions.

---

## Mods

The **Mods** page combines a small curated set with the live catalogue from [PortWatch](https://portwatch-vi.xyz/mods/). The launcher reads the PortWatch mod API (`/api/mods`), keeps a raw cache in `cache\portwatch-mods.json` and shows the entries compatible with the selected build. Entries can be filtered by search and category; compatibility is based on PortWatch build reports and release ports.

- **Local Achievements** - local achievement notices and an F7 list; one DLL.
- **fp-drivecam** - dynamic first-person camera for cars, bikes, boats and aircraft; one DLL.
- **VODKA Simulation Patch** - raises the simulation-step cap at low FPS; a helper tool, not an FPS booster.
- **Homestead** - home ownership and pets; downloads the official package and opens its setup.

GitHub releases with ZIP, DLL, ASI or Luau assets are installed automatically. ZIP packages are routed to the correct runtime folders (`mods`, `plugins`, `scripts` and `shader-replace`). Entries without an automatic GitHub release show a repository link instead. Installed versions are recorded in `mods\.spectre-mods.json`.

At startup the launcher checks the latest release of every installed mod. If a newer version exists, it shows a notification and the card gets an **Update** button. Installs and updates are blocked while the game is running.

Launchers, mod menus and multiplayer mods are deliberately excluded: the Mods page stays single-player only and the launcher itself is not listed as a mod.

---

## Launcher updates

The launcher checks this manifest on the `main` branch at startup, every 30 minutes, and when the window is activated (throttled to avoid duplicate checks):

```text
https://raw.githubusercontent.com/OWNER/REPO/main/launcher-version.json
```

Example:

```json
{
  "version": "2.10.3",
  "url": "https://raw.githubusercontent.com/OWNER/REPO/main/SpectreLauncherVI-launcher.zip",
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
  run-larp\             (LARP)
  run-larpcity\         (LarpCity)
  run-bogdy\            (Victory Bogdy)
  run-minixs\           (MiniXS)
  run-vodka\            (VODKA)
  run-vodka-rdna\       (VODKA RDNA)
  run-vodka-continued\  (Vodka Continued)
  saves-vault\          (shared save vault: shared)
  backup\               (update backups)
  builds\custom\        (custom builds)
  data\custom\          (custom build data)
```

---

## Troubleshooting

- **The launcher asks for the game folder every time** - make sure the selected folder is the correct game folder and press **Save** in the gear menu.
- **The game does not start** - check the selected build in **Build**, the game folder in **Settings**, and that the build runtime is installed (the Build page shows `Runtime: ready` or `missing`, or the Italian equivalents when the UI is in Italian).
- **Long first launch** - shader/pipeline compilation is expected after the first install or after clearing the cache.
- **Device removed / GPU reset** - close the game, check GPU temperatures and driver, and avoid forcing the build if it repeats. Different builds have different vendor fixes; report the log to the respective upstream project.
- **Launcher update fails** - verify the manifest URL, the release asset and the SHA-256.

---

## Disclaimer

This project contains no game files, assets, keys or other copyrighted content. Use it only with content you are entitled to use. The launcher and its scripts are provided "as is", without warranty of any kind and without liability for any damage or consequence arising from their use. You are responsible for how you use the software and for the content you provide. Upstream runtimes remain under their own licenses; keep their license files when redistributing.

---

## Credits

- LARP upstream: `iceboerg00/larp-amd`
- LarpCity upstream: `larpcity/larp` (`git.larpcity.xyz`)
- Victory Bogdy upstream: `ByBogdy/victory-bogdy`
- MiniXS upstream: `Androtim/MiniXS`
- VODKA upstream: `skuza-oss/vodka`
- VODKA RDNA upstream: `skuza/vodka` (unified VODKA package)
- Vodka Continued upstream: `codefloe.com/ClemEsBot1/vodka-continued` (GTA Hub mirror `git.gtahub.st/ClemEsBot1/vodka-continued`)
