#!/usr/bin/env python3
"""Build the pinned native macOS port without any original game data."""
import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import subprocess
import sys

PORT = Path(__file__).resolve().parent
PROFILE = json.loads((PORT / "profile.json").read_text())

def run(command, *, cwd=None, env=None, capture=False):
    result = subprocess.run([str(x) for x in command], cwd=cwd, env=env, check=True,
                            stdout=subprocess.PIPE if capture else None, text=capture)
    return result.stdout.strip() if capture else None

def default_workspace():
    configured = os.environ.get("PCNATIVE_DEPS_ROOT")
    root = Path(configured) if configured else Path("/Volumes/Swap/Recomp-Stuff/PCNative")
    if not configured and not root.is_dir():
        root = Path.home() / "Library/Caches/PCNative"
    return root / "builds/outrun2006-native"

def checkout(workspace, local):
    source = workspace / "wrapper-source"
    revision = PROFILE["upstream"]["revision"]
    if not source.exists():
        source.mkdir(parents=True)
        run(["git", "init", source])
        run(["git", "-C", source, "remote", "add", "origin", PROFILE["upstream"]["url"]])
        remote = str(local.resolve()) if local else "origin"
        run(["git", "-C", source, "fetch", "--depth=1", remote, revision])
        run(["git", "-C", source, "checkout", "--detach", revision])
    if run(["git", "-C", source, "rev-parse", "HEAD"], capture=True) != revision:
        raise RuntimeError(f"Unexpected source checkout at {source}")
    patch = PORT / "patches/macos-host.patch"
    diff = subprocess.check_output(["git", "-C", str(source), "diff", "--binary", "--", "."])
    if not diff:
        run(["git", "-C", source, "apply", "--check", patch])
        run(["git", "-C", source, "apply", patch])
    elif diff != patch.read_bytes():
        # Git blob/index metadata can vary with checkout attributes. Check that
        # reversing the exact patch leaves a clean tracked tree before reapplying.
        raise RuntimeError(f"The source workspace contains unexpected tracked changes: {source}")
    # The upstream dependency script expects work/ under its source root.
    work = workspace / "work"
    work.mkdir(exist_ok=True)
    link = source / "work"
    if not link.exists():
        link.symlink_to(work, target_is_directory=True)
    elif link.resolve() != work.resolve():
        raise RuntimeError(f"Unexpected dependency workspace at {link}")
    if (source / "mac/tools/dependencies.lock").read_bytes() != (PORT / "dependencies.lock").read_bytes():
        raise RuntimeError("Unexpected upstream dependency versions")
    return source, work

def prepare_dependencies(source, work):
    build = work / "build-mac"
    prefix = build / "dependencies"
    for line in (PORT / "dependencies.lock").read_text().splitlines():
        name, _, expected = line.split("|")
        archive = build / "downloads" / name
        if archive.exists():
            with archive.open("rb") as stream:
                observed = hashlib.file_digest(stream, "sha256").hexdigest()
            if observed != expected:
                raise RuntimeError(f"Bad cached dependency archive: {archive}")
    required = ["lib/libSDL2.a", "lib/libavcodec.a", "lib/libavformat.a", "lib/libavutil.a", "lib/libswresample.a",
                "lib/libswscale.a", "lib/libogg.a", "lib/libvorbis.a", "bin/pkgconf", "lib/cmake/SDL2/SDL2Config.cmake"]
    if not all((prefix / relative).is_file() for relative in required):
        run(["sh", source / "mac/tools/build-dependencies.sh"], cwd=source)
    return prefix

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, default=default_workspace())
    parser.add_argument("--upstream-cache", type=Path, help="Use a local Git checkout containing the pinned revision instead of fetching it")
    parser.add_argument("--output", type=Path, help="App bundle destination outside the source repositories")
    parser.add_argument("--release", type=Path, help="Produce a Quiver-ready macOS arm64 release ZIP at this path")
    parser.add_argument("--jobs", type=int, default=min(10, os.cpu_count() or 4))
    args = parser.parse_args()
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        parser.error("Build on an Apple Silicon Mac with native ARM64 Python and Xcode")
    workspace = args.workspace.expanduser().resolve()
    workspace.mkdir(parents=True, exist_ok=True)
    source, work = checkout(workspace, args.upstream_cache)
    prefix = prepare_dependencies(source, work)
    build = work / "build-wrapper-macos-release"
    # The optional JPEG diagnostic encoder is left out of the public wrapper;
    # its gameplay dependencies are all pinned and no Homebrew dylibs are needed.
    run(["cmake", "--preset", "mac-full", "-G", "Ninja", "-B", build,
         "-DCMAKE_OSX_DEPLOYMENT_TARGET=" + PROFILE["minimum_macos"],
         "-DCMAKE_FIND_FRAMEWORK=LAST", f"-DSDL2_DIR={prefix / 'lib/cmake/SDL2'}",
         "-DCMAKE_DISABLE_FIND_PACKAGE_JPEG=TRUE", "-DOR2_PC_ASSET_ROOT=", "-DOR2_EXE="], cwd=source)
    run(["cmake", "--build", build, "--target", "OutRunMacGame", "or2setup", "test_fsr_settings", "--parallel", str(args.jobs)])
    run(["ctest", "--test-dir", build, "--output-on-failure", "-R", "^fsr_settings$"])
    installer_tools = workspace / "installer-tools"
    run([sys.executable, PORT / "installer-tools.py", "--workspace", installer_tools, "--jobs", str(args.jobs)])
    output = args.output or (workspace / "wrapper" / "OutRun 2006 - Coast 2 Coast.app")
    command = [sys.executable, PORT / "package.py", "--source", source, "--build", build, "--output", output, "--installer-tools", installer_tools]
    if args.release:
        command += ["--release", args.release]
    run(command)

if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError, OSError) as exc:
        sys.exit(f"Build failed: {exc}")
