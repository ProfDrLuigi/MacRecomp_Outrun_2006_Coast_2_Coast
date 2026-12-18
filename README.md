# OutRun 2006 – Coast 2 Coast for macOS

Native Apple silicon wrapper for macOS 26.6 or later. This port uses [r4dius/outrun2-decomp](https://github.com/r4dius/outrun2-decomp), a C++ reconstruction of the PC game, pinned to commit `260995bffc739e6f228be08ba15d3d0e3c86e8b3` (upstream version 0.9). The PCNative macOS integration adds the native settings and import launcher, display modes and monitor selection, live resolution changes, input profiles, and per-race initial HUD visibility. The app bundle is version **1.0.3**. It uses the upstream native Metal renderer and SDL/Core Audio, with MetalFX where supported. No Windows compatibility layer is required.

![Native OutRun gameplay on Apple silicon](screenshots/gameplay.png)

[Download the macOS ARM64 wrapper v1.0.3](https://github.com/ProfDrLuigi/MacRecomp_Outrun_2006_Coast2Coast/releases/tag/v1.0.3)

## Play

1. Download and unpack the macOS ARM64 ZIP from [the releases page](https://github.com/ProfDrLuigi/MacRecomp_Outrun_2006_Coast2Coast/releases).
2. Open **OutRun 2006 - Coast 2 Coast.app** and use its **Game Files** tab to select your own installed PC game folder, Windows Setup EXE or PC DVD ISO. Select **Choose setup EXE or ISO** for an installer or disc image. The source remains read-only. DVD images are attached read-only and automatically ejected after importing. The included native Unshield 1.6.2 extractor handles the PC DVD’s InstallShield cabinets; the included Innoextract 1.9 supports Inno Setup 1.2.10–6.0.5 installers. A Setup.exe with external cabinets or data files must have its accompanying files next to it. The importer verifies five retail data fingerprints and all 38 executable data ranges through the upstream `or2setup` tool. The tested PC DVD ISO is sufficient on its own. The importer finds its already included supported PC executable and validates the data using the matching 38-range verification table. Steam and compatible uncompressed copies are also supported. For other, unsupported editions, provide your own compatible `OR2006C2C.EXE` or a previously prepared `OR2006C2C.cache` using the optional file picker. An incompatible or missing input is rejected with a reason; the wrapper does not download any game files.
3. Choose graphics, display, input and game language and press **Play**.

Features include display selection, native macOS display resolutions, windowed/fullscreen play, 60 FPS and supported higher display rates, original and widescreen aspects, MSAA/FXAA/MetalFX, controller profiles and remapping, five game languages, and a switch for the race HUD. The game's Display menu changes the resolution live. F10 toggles the HUD during a race when enabled.

The release ZIP contains the ARM64 executable, native launcher, executable-data verifier, offline installer extractors and third-party notices. Supply your own PC installation, installer or disc image; the cache is generated locally. The original PC installation is never executed or changed. The import lives at `~/Library/Application Support/OutRunMac/GameData`; existing local saves remain under `~/Library/Application Support/OutRunMac/Saves`. When launched with a portable data directory, the same contents live inside that directory (`GameData`, `SaveGame`).

## Quiver Launcher / RecompLauncher

The ZIP includes `recomplauncher.json` alongside the `.app`. Easy Setup accepts a PC installation folder, a setup EXE, or a DVD ISO and an optional compatible executable/cache. The same importer verifies the actual game data for all source types. The same app provides the headless preparation command and direct play; it validates and copies game data into the manager's data folder. It only uses the manager's data root when one is passed. The manifest declares actual settings, small save files, and macOS requirements. The project's own launcher remains usable independently in English or German. The manager's catalog verification is administered by its maintainers. The portable manifest backs up licence files and preferences; the game's online account files (`common.dat`, `common.dat.login`, and `login.key`) remain local rather than being included in the declared sync paths.

## Screenshots

Captured from the native wrapper running on Apple silicon, using English menus. The gameplay screenshot has both the race HUD and the Metal performance HUD disabled.

| First launch | Graphics |
| --- | --- |
| ![Game file import](screenshots/first-launch.png) | ![Graphics and display settings](screenshots/graphics.png) |
| **Controller and input** | **Language and HUD** |
| ![Controller configuration](screenshots/controller.png) | ![Language and HUD settings](screenshots/language-hud.png) |

![English main menu](screenshots/game-menu.png)

## Source and build

The checked-in code is the tested macOS source patch and launcher/importer, with pinned upstream and dependency versions. [BUILD.md](dev/BUILD.md) describes the reproducible build with no private inputs. The public wrapper excludes the optional JPEG diagnostic encoder, keeping the runtime free of non-pinned Homebrew libraries. Game screenshots can be captured with macOS.

See the [local verification record](dev/VALIDATION.md) and [Quiver integration details](QUIVER.md).

## Credits and licensing

- Original game by SEGA and Sumo Digital. OutRun is SEGA's trademark. This is an unofficial community port.
- Native game reconstruction and Metal platform renderer by [r4dius and the upstream contributors](https://github.com/r4dius/outrun2-decomp). The upstream README declares the MIT license; third-party adaptations and library licenses retain their terms. In particular, see [upstream third-party notices](https://github.com/r4dius/outrun2-decomp/blob/260995bffc739e6f228be08ba15d3d0e3c86e8b3/THIRD_PARTY_NOTICES.md) and [OutRun2006Tweaks](https://github.com/emoose/OutRun2006Tweaks).
- Mac integration and packaging by PCNative/ProfDrLuigi, developed with AI assistance. The retail file fingerprint reference comes from [rea-outrun-2006](https://github.com/akitaonrails/rea-outrun-2006). See the included MIT license and upstream notices in the app.
