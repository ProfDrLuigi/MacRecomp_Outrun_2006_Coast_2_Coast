# Local verification

- Fresh detached upstream checkout at `260995bffc739e6f228be08ba15d3d0e3c86e8b3`, with the tracked macOS patch applied. The tracked diff matches the patch exactly. CMake configuration left the original EXE and asset root empty and built the engine and `or2setup` without any game input.
- Native ARM64 build targeting macOS 26.6. `fsr_settings` passed, including the exact-resolution and initial-HUD regression cases. All three native programs and the extracted ZIP passed the packager's architecture, dylib and code-signature checks.
- The original retail installation's five data fingerprints matched. Its unsupported EXE was rejected and no GameData directory was created. With the compatible locally provided EXE, the wrapper verified the upstream required ranges, imported the owned files and wrote the cache. `--prepare` without the original source verified the retained copy for future updates.
- The portable launcher command (`RECOMPLAUNCHER=1`, `--play`, and a separate `--home`) reached the German title, menu, and a real race at 140 km/h on an M4 Max running macOS 27.3. Metal HUD was enabled and SDL audio muted. The generated private `GameData` and `SaveGame` folders remained outside the app and outside the repositories.
- The release manifest passed validation against the official `recomplauncher.schema.json`; Quiver 4.3's published `port_setup`, `port_prepare`, and `port_config` implementations were checked for macOS program selection, portable arguments, optional input substitution, completion paths and INI settings. Final catalog approval belongs to Quiver's maintainers.

The upstream broad `test_enhancements` target has unrelated stale `DrawDistanceLevel` references. The targeted `fsr_settings` test was used instead. No claim is made that the entire upstream test suite has been rerun.

The first-launch import tab was inspected with an empty portable data directory. Play was disabled and the original PC-folder and optional compatible-file pickers were available.

The final localized wrapper passed `tests/smoke.py` (successful import, retained copy, rejected input preserving the previously imported cache, strict code signature, and release layout). The release ZIP manifest matches the source manifest and passes the official schema. English first-launch, graphics, controller and game settings were inspected, and the English game reached a live race with both HUDs disabled for publication screenshots.
