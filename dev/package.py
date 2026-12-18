#!/usr/bin/env python3
"""Package only the native arm64 engine, launcher and preparation tool."""
import argparse
import hashlib
import json
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path

PORT = Path(__file__).resolve().parent
PROFILE = json.loads((PORT / "profile.json").read_text())

def run(args):
    subprocess.run([str(x) for x in args], check=True)

def audit(app):
    macos = app / "Contents/MacOS"
    for name in ("OutRunLauncher", "OutRunMacGame", "or2setup", "unshield", "innoextract"):
        executable = macos / name
        arch = subprocess.check_output(["lipo", "-archs", executable], text=True).strip()
        if arch != "arm64":
            raise RuntimeError(f"Unexpected architecture {arch}: {name}")
        for line in subprocess.check_output(["otool", "-L", executable], text=True).splitlines()[1:]:
            path = line.strip().split(" (", 1)[0]
            if not path.startswith(("/System/Library/", "/usr/lib/")):
                raise RuntimeError(f"External dylib dependency in {name}: {path}")
    # Only the native program, packaged icon and license notices may be present.
    for path in app.rglob("*"):
        if path.name.lower() in {"pc", "gamedata", "savegame", "outrun2006.ini", "or2006c2c.cache"} or path.suffix.lower() in {".exe", ".dll", ".pak", ".sz", ".iso", ".rom"}:
            raise RuntimeError(f"Unexpected game payload: {path}")
    run(["codesign", "--verify", "--deep", "--strict", app])

def package(source, build, output, release, installer_tools):
    output = output.expanduser().resolve()
    # Never overwrite an unrelated app or a private full-data bundle.
    if output.exists():
        old = plistlib.loads((output / "Contents/Info.plist").read_bytes())
        if old.get("CFBundleIdentifier") != "org.pcnative.outrun2006.wrapper":
            raise RuntimeError(f"Refusing to replace non-wrapper app: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="wrapper-stage-", dir=output.parent) as stage:
        staged = Path(stage) / "OutRun 2006 - Coast 2 Coast.app"
        shutil.copytree(build / "mac/OutRunMacGame.app", staged, symlinks=True)
        contents = staged / "Contents"
        binary = contents / "MacOS"
        shutil.copy2(build / "or2setup", binary / "or2setup")
        run(["xcrun", "swiftc", "-parse-as-library", "-O", "-target", "arm64-apple-macos26.6",
             PORT / "Launcher.swift", PORT / "GameImport.swift", PORT / "GameSource.swift", "-o", binary / "OutRunLauncher"])
        shutil.copy2(installer_tools / "unshield-build/src/unshield", binary / "unshield")
        shutil.copy2(installer_tools / "inno-static/innoextract", binary / "innoextract")
        plist_path = contents / "Info.plist"
        info = plistlib.loads(plist_path.read_bytes())
        info.update(CFBundleExecutable="OutRunLauncher", CFBundleIdentifier="org.pcnative.outrun2006.wrapper",
                    CFBundleVersion=PROFILE["bundle_version"], CFBundleShortVersionString=PROFILE["bundle_version"],
                    LSMinimumSystemVersion=PROFILE["minimum_macos"])
        info["CFBundleDevelopmentRegion"] = "de"
        info["CFBundleLocalizations"] = ["de", "en"]
        plist_path.write_bytes(plistlib.dumps(info))
        for localization in (PORT / "localizations").glob("*.lproj"):
            shutil.copytree(localization, contents / "Resources" / localization.name, dirs_exist_ok=True)
        notices = contents / "Resources/Port Licenses"
        notices.mkdir(exist_ok=True)
        shutil.copy2(source / "THIRD_PARTY_NOTICES.md", notices)
        shutil.copy2(source / "README.md", notices / "Upstream README.md")
        shutil.copy2(source / "assets/enhancements/fonts/OFL.txt", notices / "Roboto OFL.txt")
        for license_path in (source / "mac/third_party").glob("*.txt"):
            shutil.copy2(license_path, notices)
        shutil.copy2(PORT / "LICENSE", notices / "PCNative MIT.txt")
        for origin, name in [("unshield-1.6.2/LICENSE", "Unshield LICENSE.txt"),
                             ("innoextract-1.9/LICENSE", "Innoextract LICENSE.txt"),
                             ("boost_1_86_0/LICENSE_1_0.txt", "Boost LICENSE.txt"),
                             ("xz-5.8.5/COPYING.0BSD", "XZ liblzma LICENSE.txt"),
                             ("xz-5.8.5/COPYING", "XZ COPYING.txt")]:
            shutil.copy2(installer_tools / "sources" / origin, notices / name)
        shutil.copy2(PORT / "README.md", notices / "PCNative port README.md")
        sign = ["codesign", "--force", "--deep", "--sign", "-", staged]
        run(sign)
        audit(staged)
        if output.exists():
            backup = Path(stage) / "old-wrapper.app"
            output.rename(backup)
            try:
                staged.rename(output)
            except OSError:
                backup.rename(output)
                raise
        else:
            staged.rename(output)
    audit(output)
    print(f"Wrapper: {output}")
    if release:
        release = release.expanduser().resolve()
        release.parent.mkdir(parents=True, exist_ok=True)
        if release.suffix.lower() != ".zip":
            raise RuntimeError("Quiver release must be a ZIP")
        with tempfile.TemporaryDirectory(prefix="release-stage-", dir=release.parent) as stage:
            root = Path(stage) / "package"
            root.mkdir()
            shutil.copytree(output, root / "OutRun 2006 - Coast 2 Coast.app", symlinks=True)
            shutil.copy2(PORT / "recomplauncher.json", root)
            temporary_zip = Path(stage) / release.name
            run(["ditto", "-c", "-k", "--sequesterRsrc", str(root), temporary_zip])
            extracted = Path(stage) / "verify"
            run(["ditto", "-x", "-k", temporary_zip, extracted])
            audit(extracted / "OutRun 2006 - Coast 2 Coast.app")
            if (extracted / "recomplauncher.json").read_bytes() != (PORT / "recomplauncher.json").read_bytes():
                raise RuntimeError("Release manifest is missing or changed")
            temporary_zip.replace(release)
        with release.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        release.with_suffix(".zip.sha256").write_text(f"{digest}  {release.name}\n")
        print(f"Release: {release}\nSHA-256: {digest}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "build", "output", "installer-tools"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--release", type=Path)
    args = parser.parse_args()
    package(args.source, args.build, args.output, args.release, args.installer_tools)
