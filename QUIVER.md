# Quiver integration

- Game: OutRun 2006 – Coast 2 Coast (PC)
- Platform: macOS, Apple silicon (arm64), macOS 26.6 or later
- Port version: 0.9; app version: 1.0.1
- Release: [v1.0.1](https://github.com/ProfDrLuigi/MacRecomp_Outrun_2006_Coast2Coast/releases/tag/v1.0.1)
- Download: [OutRun2006-Coast2Coast-1.0.1-macos-arm64.zip](https://github.com/ProfDrLuigi/MacRecomp_Outrun_2006_Coast2Coast/releases/download/v1.0.1/OutRun2006-Coast2Coast-1.0.1-macos-arm64.zip)
- Manifest: [recomplauncher.json](recomplauncher.json), also at the ZIP root alongside the signed app bundle
- Source: [PCNative port](dev/), [upstream reconstruction](https://github.com/r4dius/outrun2-decomp). Mac integration developed with AI assistance.

## Setup

Select the PC game installation folder. If its original EXE is unsupported, the optional input accepts a compatible EXE from the user's own game or a locally generated cache. The preparation command verifies the game files, creates a portable copy and verifies the cache. It supplies progress and error exit codes. The start command launches the native game with the same portable data directory. This release requires only the user's own PC game files and macOS system frameworks at runtime. The wrapper can also be opened independently with its import and settings interface.

## Verification

The manifest was validated against the official [RecompLauncher developer format](https://github.com/elripalda/RecompLauncher/blob/main/docs/DEVELOPERS.md) and checked against the Quiver macOS setup and launch implementation. The import, repeated preparation, wrong-input handling, code signature and archive layout passed local tests. Gameplay was verified on an M4 Max running macOS 27.3. See [validation](dev/VALIDATION.md) and the [screenshots](screenshots/). Catalog review and approval are administered by the Quiver maintainers.
