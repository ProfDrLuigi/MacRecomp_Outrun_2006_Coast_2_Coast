#!/usr/bin/env python3
"""Verify a wrapper and its import on an isolated local data root. No game files are distributed."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import struct
import zlib
import tempfile
import zipfile


def run(args, expected=0):
    p = subprocess.run([str(x) for x in args], capture_output=True, text=True)
    if p.returncode != expected:
        raise RuntimeError(f"Expected {expected}, got {p.returncode}: {p.stdout}\n{p.stderr}")
    return p.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--game", type=Path, required=True)
    parser.add_argument("--compatible", type=Path)
    parser.add_argument("--test-root", type=Path, required=True, help="A writable workspace on Swap or another external disk")
    parser.add_argument("--release", type=Path)
    args = parser.parse_args()
    root = args.test_root.resolve()
    root.mkdir(parents=True, exist_ok=True)
    app = args.app.resolve()
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    assert info["CFBundleExecutable"] == "OutRunLauncher"
    run(["codesign", "--verify", "--deep", "--strict", app])
    assert not (app / "Contents/Resources/pc").exists()
    launcher = app / "Contents/MacOS/OutRunLauncher"
    with tempfile.TemporaryDirectory(prefix="wrapper-smoke-", dir=root) as temporary:
        home = Path(temporary)
        wrong = home / "empty"
        wrong.mkdir()
        run([launcher, "--prepare", f"--game={wrong}", f"--home={home / 'wrong'}"], expected=20)
        assert not (home / "wrong/GameData").exists()
        command = [launcher, "--prepare", f"--game={args.game.resolve()}", f"--home={home}"]
        if args.compatible:
            command.append(f"--exe={args.compatible.resolve()}")
        run(command)
        cache = home / "GameData/OR2006C2C.cache"
        assert cache.is_file()
        assert not any(p.suffix.lower() in (".exe", ".dll") for p in (home / "GameData").rglob("*"))
        digest = hashlib.sha256(cache.read_bytes()).hexdigest()
        run([launcher, "--prepare", f"--home={home}"])
        assert hashlib.sha256(cache.read_bytes()).hexdigest() == digest
        run([launcher, "--prepare", f"--game={wrong}", f"--home={home}"], expected=20)
        assert hashlib.sha256(cache.read_bytes()).hexdigest() == digest
        run([app / "Contents/MacOS/or2setup", "--validate-cache", cache])
        # A current-format cache must not be trusted solely because its range
        # table ID and CRC are present. Modify an actual lookup-table byte and
        # recompute the transport checksum without changing the table ID.
        original = cache.read_bytes()
        image = bytearray(zlib.decompress(original[64:]))
        image[0x410FE0 - 0x400000] ^= 1
        packed = zlib.compress(image)
        header = bytearray(original[:64])
        struct.pack_into("<II", header, 20, len(packed), zlib.crc32(image))
        altered = home / "altered.cache"
        altered.write_bytes(header + packed)
        run([app / "Contents/MacOS/or2setup", "--validate-cache", altered], expected=1)

    if args.release:
        with zipfile.ZipFile(args.release) as release:
            manifest = json.loads(release.read("recomplauncher.json"))
            assert manifest["start"]["program"] == ["OutRun 2006 - Coast 2 Coast.app"]
            assert manifest["prepare"]["keeps_copy"]
            assert not any("/Resources/pc/" in p or p.lower().endswith((".exe", ".dll", "or2006c2c.cache")) for p in release.namelist())
    print("Wrapper import, retained copy, rejected input, code signature and release layout passed")


if __name__ == "__main__":
    main()
