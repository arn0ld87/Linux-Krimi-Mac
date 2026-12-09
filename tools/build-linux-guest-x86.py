#!/usr/bin/env python3
"""Build the slim offline x86 Alpine guest for the iPhone's in-app emulator.

Same pinned Alpine release as build-linux-guest.py, without the X11 desktop:
the phone only offers the terminal. Output: bzImage and initramfs.cpio.gz.
"""

import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("arm64_guest", HERE / "build-linux-guest.py")
arm64_guest = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(arm64_guest)

VERSION = arm64_guest.VERSION
BASE = "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/x86/"
PACKAGE_BASE = "https://dl-cdn.alpinelinux.org/alpine/v3.24/main/x86/"
COMMUNITY_BASE = PACKAGE_BASE.replace("/main/", "/community/")
ARCHIVES = {
    f"alpine-virt-{VERSION}-x86.iso":
        "cccf118b601128c81007b98260b9778be077c586c1fd12e04023cb975cc7f4a1",
    f"alpine-minirootfs-{VERSION}-x86.tar.gz":
        "df793865bf166c10acaad3a4d5d40498f9ee3f89fa405d39c7f540464fb3b0c1",
}
TOOLS = {
    "coreutils-9.11-r0.apk": "b8043313c5649665e2b09676fc0c3804010bde5bfcd59e30bd94f32d55f0bc2b",
    "acl-libs-2.3.2-r1.apk": "9dd329380b583bbabe5f685bf7d2623a0886aa45236ff9d88ba9046fecd2a065",
    "libattr-2.5.2-r2.apk": "dd86a0dfe316100d30a6c6aeebda984f36ded395145d77765a16f3dd3ba670bc",
    "utmps-libs-0.1.3.3-r0.apk": "8b75262151ebd102ecb1d89430e50ba93986fff4ecd61b57f14ba997f5816c76",
    "skalibs-libs-2.15.0.0-r0.apk": "fc48c928a0e1fc83447cde4e3d5afb2494a9f3cdb238bc21ef1f0cec1825af69",
    "bash-5.3.9-r1.apk": "f5f0956b8464729577b1021bb6301f23d9e7b010bf11aac3678409827484ee52",
    "readline-8.3.3-r1.apk": "1d2a80bdfc66bfef11a9ed9715fa0189d646e562d2bddda6a1fec6ea815b9285",
    "libncursesw-6.6_p20260516-r0.apk": "49a048c29a93046b3fc5e72a21bb55ef537558d026f1064a42d25f42f19a90e9",
    "diffutils-3.12-r0.apk": "4ed646d8052aeaf9ec7606ffda31c2dfbcd049948cc4c605ad9716503bc9721e",
    "sudo-1.9.17_p2-r2.apk": "19f34845b079844e8e1b0630e9748a197c1a4d350e87840bc9ebd02b32c257e1",
}


# The emulator itself: v86 (BSD-2-Clause) from npm and its SeaBIOS build (LGPLv3) from the v86 repository.
V86_ARCHIVE = ("https://registry.npmjs.org/v86/-/", "v86-0.5.494.tgz",
               "dca62ce13eed80cb3733251103c3770d3ef6e778bdff73cde429b885efef95d4")
SEABIOS = ("https://raw.githubusercontent.com/copy/v86/3d290f2fcdde31e41a70374fc87fc6ba19bc6849/bios/",
           "seabios.bin", "73e3f359102e3a9982c35fce98eb7cd08f18303ac7f1ba6ebfbe6cdc1c244d98")


def emulator(output, cache):
    cache.mkdir(parents=True, exist_ok=True)
    output.mkdir(parents=True, exist_ok=True)
    base, name, digest = V86_ARCHIVE
    package = arm64_guest.archive(cache, name, base, digest)
    for member, target in (("package/build/libv86.mjs", "libv86.mjs"), ("package/build/v86.wasm", "v86.wasm"),
                           ("package/LICENSE", "LICENSE-v86.txt")):
        (output / target).write_bytes(subprocess.check_output(["tar", "-xOzf", package, member]))
    base, name, digest = SEABIOS
    shutil.copyfile(arm64_guest.archive(cache, name, base, digest), output / name)


def build(output, cache):
    cache.mkdir(parents=True, exist_ok=True)
    iso, root_archive = (arm64_guest.archive(cache, name, BASE, digest) for name, digest in ARCHIVES.items())
    with tempfile.TemporaryDirectory(dir=cache) as staging:
        staging = Path(staging)
        root = staging / "root"
        root.mkdir()
        subprocess.run(["tar", "-xf", root_archive, "-C", root], check=True)

        # The vendor initramfs already carries ext4, sd_mod and their dependencies.
        modules_root = staging / "modules"
        modules_root.mkdir()
        subprocess.run(["tar", "-xf", "-", "-C", modules_root, "usr/lib/modules"],
                       input=arm64_guest.iso_file(iso, "boot/initramfs-virt"), check=True)
        shutil.copytree(modules_root / "usr/lib/modules", root / "lib/modules")

        entries = subprocess.check_output(["tar", "-tf", iso], text=True).splitlines()
        packages = ("e2fsprogs", "e2fsprogs-libs", "libblkid", "libcom_err", "libeconf", "libuuid", "zlib")
        for package in packages:
            pattern = rf"apks/x86/{re.escape(package)}-[0-9][^/]*\.apk"
            entry, = (name for name in entries if re.fullmatch(pattern, name))
            subprocess.run(["tar", "-xf", "-", "-C", root, "--exclude=.SIGN.*", "--exclude=.PKGINFO"],
                           input=arm64_guest.iso_file(iso, entry), check=True)
        for name, digest in TOOLS.items():
            source = COMMUNITY_BASE if name.startswith("sudo-") else PACKAGE_BASE
            package = arm64_guest.archive(cache, name, source, digest)
            subprocess.run(["tar", "-xf", package, "-C", root, "--exclude=.SIGN.*", "--exclude=.PKGINFO"],
                           check=True)
        (root / "usr/bin/sudo").chmod(0o4755)
        missions = root / "staffel-missions"
        missions.mkdir(mode=0o700)
        shutil.copyfile(HERE.parent / "Sources/StaffelCore/Resources/Missions.json", missions / "Missions.json")
        shutil.copyfile(HERE.parent / "Resources/Einsatzszene/wiederganger-zettel.png", missions / "note.png")
        shutil.copyfile(HERE / "linux-guest/freigabe.png", missions / "freigabe.png")

        shutil.copyfile(HERE / "linux-guest/init-x86.sh", root / "init")
        (root / "init").chmod(0o755)
        shutil.copyfile(HERE / "linux-guest/terminal.bashrc", root / "staffel-terminal.bashrc")
        subprocess.run(["go", "build", "-trimpath", "-ldflags=-s -w -buildid=",
                        "-o", root / "staffel-agent", HERE / "linux-guest/main.go",
                        HERE / "linux-guest/missions.go", HERE / "linux-guest/terminal.go"],
                       env={**os.environ, "GOOS": "linux", "GOARCH": "386", "CGO_ENABLED": "0"},
                       check=True)

        kernel = arm64_guest.iso_file(iso, "boot/vmlinuz-virt")
        if kernel[0x202:0x206] != b"HdrS":
            raise ValueError("Expected an x86 Linux bzImage")
        (staging / "bzImage").write_bytes(kernel)
        subprocess.run(["tar", "--format=newc", "--uid=0", "--gid=0", "-czf",
                        staging / "initramfs.cpio.gz", "-C", root, "."], check=True)
        output.mkdir(parents=True, exist_ok=True)
        for name in ("bzImage", "initramfs.cpio.gz"):
            os.replace(staging / name, output / name)


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
    emulator(Path(sys.argv[1]), Path(sys.argv[2]))
