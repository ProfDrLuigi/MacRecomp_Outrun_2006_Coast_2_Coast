#!/usr/bin/env python3
"""Build the two native, offline installer extractors from pinned sources."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

PORT = Path(__file__).resolve().parent
ARCHIVES = json.loads((PORT / "installer-dependencies.json").read_text())
PROFILE = json.loads((PORT / "profile.json").read_text())


def run(args, cwd=None):
    subprocess.run([str(x) for x in args], cwd=cwd, check=True)


def prepare(workspace, jobs):
    downloads, sources = workspace / "downloads", workspace / "sources"
    downloads.mkdir(parents=True, exist_ok=True)
    sources.mkdir(exist_ok=True)
    for name, info in ARCHIVES.items():
        path = downloads / name
        if not path.exists():
            temporary = path.with_suffix(path.suffix + ".part")
            run(["curl", "-fL", "--retry", "2", "-o", temporary, info["url"]])
            with temporary.open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != info["sha256"]:
                    raise RuntimeError(f"Invalid download: {name}")
            temporary.replace(path)
        with path.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != info["sha256"]:
                raise RuntimeError(f"Invalid cached archive: {name}")
        if name.endswith((".tar.gz", ".tar.bz2")):
            directory = name.split(".tar.")[0]
            if not (sources / directory).is_dir():
                run(["tar", "-xf", path, "-C", sources])

    inno = sources / "innoextract-1.9"
    for name in ("inno-cmake4.patch", "inno-boost185.patch", "inno-boost189.patch"):
        patch = downloads / name
        # Reuse the pinned source checkout after an earlier build.
        applied = subprocess.run(["git", "apply", "--reverse", "--check", str(patch)], cwd=inno, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if applied.returncode:
            run(["git", "apply", patch], cwd=inno)

    target = PROFILE["minimum_macos"]
    common = ["-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_ARCHITECTURES=arm64", f"-DCMAKE_OSX_DEPLOYMENT_TARGET={target}"]
    unshield = workspace / "unshield-build"
    run(["cmake", "-S", sources / "unshield-1.6.2", "-B", unshield, *common, "-DBUILD_STATIC=ON", "-DUSE_OUR_OWN_MD5=ON"])
    run(["cmake", "--build", unshield, "--parallel", jobs, "--target", "unshield"])

    xz = workspace / "xz-build"
    run(["cmake", "-S", sources / "xz-5.8.5", "-B", xz, *common, "-DBUILD_SHARED_LIBS=OFF", "-DBUILD_TESTING=OFF"])
    run(["cmake", "--build", xz, "--parallel", jobs, "--target", "liblzma"])

    boost_source, boost = sources / "boost_1_86_0", workspace / "boost"
    sdk = Path(subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip())
    if not (boost_source / "b2").exists():
        run(["./bootstrap.sh", "--with-libraries=filesystem,iostreams,program_options,date_time"], cwd=boost_source)
    flags = f"-arch arm64 -mmacosx-version-min={target}"
    run(["./b2", f"-j{jobs}", "--with-filesystem", "--with-iostreams", "--with-program_options", "--with-date_time", "toolset=clang",
         f"cxxflags={flags}", f"linkflags={flags}", "link=static", "runtime-link=shared", "variant=release",
         f"--prefix={boost}", f"--build-dir={workspace / 'boost-build'}", f"-sZLIB_INCLUDE={sdk / 'usr/include'}", f"-sZLIB_LIBPATH={sdk / 'usr/lib'}",
         f"-sBZIP2_INCLUDE={sdk / 'usr/include'}", f"-sBZIP2_LIBPATH={sdk / 'usr/lib'}", "-sNO_LZMA=1", "-sNO_ZSTD=1", "install"], cwd=boost_source)

    inno_build = workspace / "inno-static"
    run(["cmake", "-S", inno, "-B", inno_build, *common, "-DBoost_USE_STATIC_LIBS=ON",
         f"-DBoost_DIR={boost / 'lib/cmake/Boost-1.86.0'}", f"-DBoost_ROOT={boost}", f"-DLZMA_LIBRARY={xz / 'liblzma.a'}",
         f"-DLZMA_INCLUDE_DIR={sources / 'xz-5.8.5/src/liblzma/api'}", "-DUSE_LTO=OFF"])
    run(["cmake", "--build", inno_build, "--parallel", jobs])
    run([inno_build / "innoextract", "--version"])
    run([unshield / "src/unshield", "-V"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=8)
    args = parser.parse_args()
    prepare(args.workspace.resolve(), args.jobs)
