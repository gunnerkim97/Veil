#!/usr/bin/env python3
"""Build a universal macOS app locally with Python 3.9+ and the Apple developer tools."""

import argparse
import ctypes
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
PLIST = ROOT / "Resources" / "Info.plist"
ICON = ROOT / "Resources" / "AppIcon.icns"
LICENSE = ROOT / "LICENSE"
ARCHS = ("arm64", "x86_64")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args, capture=False, **options):
    result = subprocess.run(
        [str(arg) for arg in args], check=True, stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE if capture else None, text=True, **options
    )
    return result.stdout.strip() if capture else None


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def regular(path):
    require(not path.is_symlink() and path.is_file(), f"Expected a regular file at {path}")


def inputs():
    for folder in (ROOT / "Sources", PLIST.parent):
        require(not folder.is_symlink() and folder.is_dir(), f"Expected a directory at {folder}")
    sources = sorted((ROOT / "Sources").glob("*.swift"))
    require(sources, "No Swift sources found in Sources/")
    files = sources + [PLIST, ICON, LICENSE, Path(__file__).resolve()]
    for path in files:
        regular(path)
    return sources, {path: digest(path) for path in files}


def metadata():
    info = plistlib.loads(PLIST.read_bytes())
    require(isinstance(info, dict), "Expected a dictionary in Resources/Info.plist")
    name = info.get("CFBundleExecutable")
    identifier = info.get("CFBundleIdentifier")
    require(isinstance(name, str) and re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", name),
            "CFBundleExecutable must be a simple Swift module name")
    require(isinstance(identifier, str) and re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", identifier),
            "Invalid CFBundleIdentifier")
    require(info.get("CFBundlePackageType") == "APPL" and info.get("CFBundleIconFile") == "AppIcon.icns",
            "Expected a macOS app with AppIcon.icns")
    require(info.get("LSMinimumSystemVersion") == "14.0", "Expected macOS 14.0 deployment target")
    with ICON.open("rb") as icon:
        require(icon.read(4) == b"icns", "Invalid AppIcon.icns")
    return name, identifier


def verify_app(bundle, name, identifier):
    """Only manage an intact signed bundle with our identity and known layout."""
    require(not bundle.is_symlink() and bundle.is_dir(), f"Unexpected bundle at {bundle}")
    contents = bundle / "Contents"
    binary = contents / "MacOS" / name
    files = {contents / "Info.plist", binary, contents / "Resources" / "AppIcon.icns",
             contents / "Resources" / "LICENSE", contents / "_CodeSignature" / "CodeResources"}
    directories = {contents, contents / "MacOS", contents / "Resources", contents / "_CodeSignature"}
    for folder in [bundle] + sorted(directories):
        require(not folder.is_symlink() and folder.is_dir(), f"Unexpected directory at {folder}")
        expected = {item for item in files | directories if item.parent == folder}
        require(set(folder.iterdir()) == expected, f"Unexpected or missing files in {folder}")
    for path in files:
        regular(path)
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    require(isinstance(info, dict) and info.get("CFBundleExecutable") == name
            and info.get("CFBundleIdentifier") == identifier, f"Unmanaged bundle at {bundle}")
    run("/usr/bin/xcrun", "lipo", binary, "-verify_arch", *ARCHS)
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", bundle)
    return binary


def compile_app(work, sources, name, identifier):
    bundle = work / (name + ".app")
    binary = bundle / "Contents" / "MacOS" / name
    resources = bundle / "Contents" / "Resources"
    binary.parent.mkdir(parents=True)
    resources.mkdir()
    sdk = run("/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-path", capture=True)
    for arch in ARCHS:
        print(f"Compiling {name} for {arch}", flush=True)
        run("/usr/bin/xcrun", "swiftc", "-swift-version", "5", "-O", "-whole-module-optimization",
            "-parse-as-library", "-target", arch + "-apple-macos14.0", "-sdk", sdk,
            "-debug-prefix-map", str(ROOT) + "=.", "-file-prefix-map", str(ROOT) + "=.",
            "-module-name", name, *sources, "-o", work / arch)
    run("/usr/bin/xcrun", "lipo", "-create", *(work / arch for arch in ARCHS), "-output", binary)
    run("/usr/bin/xcrun", "strip", "-x", binary)
    for source, destination in [(PLIST, bundle / "Contents" / "Info.plist"),
                                (ICON, resources / ICON.name), (LICENSE, resources / LICENSE.name)]:
        shutil.copyfile(source, destination)
        require(digest(source) == digest(destination), f"Copy verification failed for {source.name}")
    run("/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none", bundle)
    verify_app(bundle, name, identifier)
    require(os.fsencode(str(Path.home())) + b"/" not in binary.read_bytes(),
            "The executable contains a local home path")
    return bundle


def checksum(image):
    return (digest(image) + "  " + image.name + "\n").encode("ascii")


def disk_image(work, bundle, name):
    staging = work / "volume"
    staging.mkdir()
    shutil.copytree(bundle, staging / bundle.name)
    (staging / "Applications").symlink_to("/Applications", target_is_directory=True)
    image = work / (name + ".dmg")
    options = dict(cwd=work, env=dict(os.environ, TMPDIR=str(work)))
    run("/usr/bin/hdiutil", "create", "-quiet", "-srcfolder", staging, "-volname", name,
        "-fs", "HFS+", "-format", "UDZO", image, **options)
    run("/usr/bin/hdiutil", "verify", "-quiet", image, **options)
    receipt = work / (image.name + ".sha256")
    receipt.write_bytes(checksum(image))
    return image, receipt


def managed_outputs(products, name, identifier):
    present = [BUILD / item.name for item in products if os.path.lexists(BUILD / item.name)]
    app = BUILD / products[0].name
    if app in present:
        verify_app(app, name, identifier)
    if len(products) == 3:
        image, receipt = (BUILD / item.name for item in products[1:])
        if image in present or receipt in present:
            regular(image)
            regular(receipt)
            expected = checksum(image)
            require(receipt.stat().st_size == len(expected) and receipt.read_bytes() == expected,
                    f"Refusing to replace a disk image with a missing or changed checksum in {BUILD}")
    return present


def move_exclusively(source, destination):
    # macOS renamex_np with RENAME_EXCL never replaces a newly arrived item.
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    if rename(os.fsencode(source), os.fsencode(destination), 0x00000004) != 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(destination))


def publish(work, products, name, identifier):
    previous = managed_outputs(products, name, identifier)
    backup = work / "previous"
    backup.mkdir()
    moves = [(item, backup / item.name) for item in previous]
    moves += [(item, BUILD / item.name) for item in products]
    completed = []
    try:
        for source, destination in moves:
            move_exclusively(source, destination)
            completed.append((source, destination))
    except BaseException:
        for source, destination in reversed(completed):
            move_exclusively(destination, source)
        backup.rmdir()
        raise
    shutil.rmtree(backup)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", default="build", choices=("build", "test", "dmg"),
                        help="Build only, build and self-test, or also package a verified DMG")
    args = parser.parse_args()
    require(sys.platform == "darwin", "This build requires macOS")
    sources, original = inputs()
    name, identifier = metadata()
    BUILD.mkdir(exist_ok=True)
    require(not BUILD.is_symlink() and BUILD.is_dir(), f"Expected a real directory at {BUILD}")
    work = Path(tempfile.mkdtemp(prefix=".stage-", dir=BUILD))
    try:
        bundle = compile_app(work, sources, name, identifier)
        products = [bundle]
        if args.action in ("test", "dmg"):
            print("Running isolated self-test", flush=True)
            run(bundle / "Contents" / "MacOS" / name, "--self-test", work / "test-output",
                cwd=work, timeout=180)
            verify_app(bundle, name, identifier)
        if args.action == "dmg":
            products.extend(disk_image(work, bundle, name))
        require(inputs()[1] == original, "Inputs changed during the build. Please rebuild.")
        publish(work, products, name, identifier)
        for item in products:
            print("Ready", BUILD / item.name)
    finally:
        if (work / "previous").exists():
            print(f"Recovery files retained in {work}", file=sys.stderr)
        else:
            shutil.rmtree(work)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, plistlib.InvalidFileException, subprocess.SubprocessError) as error:
        sys.exit(f"Build failed. {error}")
