# Build the OutRun 2006 macOS wrapper

Use the native arm64 toolchain on macOS with Xcode and an SDK providing macOS 26.6. Install the build tools where needed (Python 3.11+, CMake, Ninja, Git, curl, make). The pinned upstream macOS dependency builder compiles SDL2, FFmpeg (LGPL configuration), Ogg, Vorbis, and pkgconf from checksummed downloads.

From this directory, choose a **native arm64 Python** (e.g. `/opt/homebrew/bin/python3.14` if a default `/usr/local/bin/python3` runs under Rosetta):

```sh
python3 build-app.py --output /path/to/OutRun-wrapper.app \
  --release /path/to/OutRun2006-Coast2Coast-1.0.3-macos-arm64.zip
```

No original game files are needed to compile or package the wrapper. `installer-tools.py` builds native Unshield 1.6.2 and Innoextract 1.9 against pinned Boost 1.86.0 and liblzma 5.8.5 sources and macOS system zlib/bzip2. The archive and patch checksums are recorded in `installer-dependencies.json`; the tools are bundled with their notices and have no Homebrew runtime dependency. The initial build of the extractors also needs the Xcode SDK and clang. `profile.json` pins the upstream repository revision, and `patches/macos-host.patch` is applied to a clean checkout. `Launcher.swift` and `GameImport.swift` are built using `swiftc`; the game and `or2setup` are built with CMake. `dependencies.lock` matches the upstream lock. The package script checks architecture, external dynamic libraries, absence of private game payloads, and ad-hoc code signatures, including after extraction of the ZIP.

The build defaults to `$PCNATIVE_DEPS_ROOT/builds/outrun2006-native`, or `/Volumes/Swap/Recomp-Stuff/PCNative/builds/outrun2006-native` when mounted, otherwise `~/Library/Caches/PCNative/builds/outrun2006-native`. Use `--workspace` to specify another external path. `--upstream-cache` can fetch the pinned commit from an existing local upstream Git checkout. The build reuses the checksummed external dependency archives and local static dependency installation. `--jobs` limits compile jobs. No global installation or secret is required.

## Private runtime verification

A PC installation from a personally owned game is only needed for runtime verification. An example headless setup, with optional compatible EXE from that copy:

```sh
OUTRUN_APP='/path/to/OutRun 2006 - Coast 2 Coast.app'
HOME_DIR='/path/to/private-test-data'
"$OUTRUN_APP/Contents/MacOS/OutRunLauncher" --prepare \
  --game='/path/to/own/PC/install-or-setup.exe-or-disc.iso' --home="$HOME_DIR" \
  --exe='/path/to/own/compatible/OR2006C2C.EXE'
MTL_HUD_ENABLED=1 SDL_AUDIODRIVER=dummy \
  "$OUTRUN_APP/Contents/MacOS/OutRunLauncher" --play --home="$HOME_DIR"
```

Omit `--exe` when the install already provides a supported executable or verified local cache, or the importer can reuse its own previously validated cache. The tested DVD ISO works without `--exe`; the importer locates and validates its included supported executable. Other DVD editions may still require an additional compatible file. For a Setup.exe on a DVD or extracted DVD folder, keep the InstallShield CABs next to it. The upstream range verifier rejects unsupported revisions. The imported copy is generated in `GameData`, while saves are in `SaveGame` for portable mode. Quiver supplies the same portable root through the manifest. Running `--prepare --home="$HOME_DIR"` without the source revalidates the retained copy for updates. No game inputs or generated files belong in Git or a public release.

The native binary and release target macOS 26.6; runtime spot checks are performed on Apple silicon running macOS 27.3. The Mac app is ad-hoc signed by the local toolchain. Distribution signing and notarization require the publisher's Apple Developer credentials.
