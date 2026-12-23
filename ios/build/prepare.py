#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Gets ios/source ready for Xcode 27 on a Mac. Run it once, before the first build.

    prepare.py                      only the program will be built: the engine's frameworks are empty stand-ins
    prepare.py Andarium-1.3-20.ipa  a complete app: the engine and the Android release come from the official file

The engine (Linux, Mesa, the translated libraries) is not built here: its four frameworks are in the official
app, and make-ipa.py puts them back, byte for byte, around the program build.sh takes out of the build. The
stand-ins exist because Xcode copies the frameworks into the app; the program loads them by name when Android
starts and links none, so an app built with stand-ins is good for its program alone and cannot start Android.
"""
import hashlib
import os
import pathlib
import plistlib
import shutil
import subprocess
import sys
import zipfile

SOURCE = pathlib.Path(__file__).resolve().parent.parent / "source"
OFFICIAL = "d0dfe93f82909da7b3f108f9f07d0291e7c38641b8fa7be595ee626ca5663b0e"
APP = "Payload/Andarium.app/"
REQUIRED = ("KRuntime_Android_6_18_4K", "MesaEGL", "MesaGallium", "KosmicKrisp")
OPTIONAL = ("UmlArm64Aot",)
SLICE = "ios-arm64"
# Links of the original's repository that a copy made on Windows cannot hold.
LINKS = {
    "Andarium/AndariumCore/Sources/AndariumFeedbackLogic": "../../Andarium/Shared/Feedback/Logic",
    "Andarium/AndariumCore/Sources/AndariumFollowXLogic": "../../Andarium/Shared/FollowX/Logic",
    "Andarium/Andarium/Shared/FollowX/XLogoLocal.xcassets/XLogo.imageset/x-logo.svg": "../../../../../Config/Local/x-logo.svg",
}


def links():
    for name, target in LINKS.items():
        path = SOURCE / name
        if path.is_symlink():
            if os.readlink(path) == target:
                continue
            path.unlink()
        elif path.is_dir():
            shutil.rmtree(path)         # what an unpacker that has no links left in its place
        elif path.exists():
            path.unlink()
        os.symlink(target, path)


def scripts():
    for path in [*SOURCE.rglob("*.sh"), *SOURCE.rglob("scripts/*.py")]:
        path.chmod(0o755)


def wrapped(name: str, frameworks: pathlib.Path):
    """The description Xcode reads of an XCFramework with a device slice alone."""
    (frameworks / f"{name}.xcframework" / "Info.plist").write_bytes(plistlib.dumps({
        "AvailableLibraries": [{
            "BinaryPath": f"{name}.framework/{name}", "LibraryIdentifier": SLICE, "LibraryPath": f"{name}.framework",
            "SupportedArchitectures": ["arm64"], "SupportedPlatform": "ios",
        }],
        "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0",
    }))


def stand_in(name: str, frameworks: pathlib.Path):
    folder = frameworks / f"{name}.xcframework" / SLICE / f"{name}.framework"
    folder.mkdir(parents=True)
    subprocess.run(
        ["xcrun", "--sdk", "iphoneos", "clang", "-dynamiclib", "-arch", "arm64", "-miphoneos-version-min=26.0",
         "-install_name", f"@rpath/{name}.framework/{name}", "-o", str(folder / name), "-x", "c", "/dev/null"], check=True)
    (folder / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": name, "CFBundleIdentifier": f"local.orbe.standin.{name.replace('_', '-')}",
        "CFBundleInfoDictionaryVersion": "6.0", "CFBundleName": name, "CFBundlePackageType": "FMWK",
        "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "MinimumOSVersion": "26.0",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
    }))
    wrapped(name, frameworks)


def from_official(ipa: pathlib.Path, build: pathlib.Path, frameworks: pathlib.Path):
    digest = hashlib.sha256()
    with ipa.open("rb") as f:
        while block := f.read(1 << 22):
            digest.update(block)
    if digest.hexdigest() != OFFICIAL:
        raise SystemExit(f"{ipa} is not the official Andarium 1.3 (20): its SHA-256 is {digest.hexdigest()}")
    with zipfile.ZipFile(ipa) as z:
        for i in z.infolist():
            name = i.filename.removeprefix(APP)
            if i.is_dir() or not i.filename.startswith(APP):
                continue
            if name.startswith("Frameworks/"):
                framework, rest = name.removeprefix("Frameworks/").split(".framework/", 1)
                if framework not in REQUIRED + OPTIONAL or rest.startswith("_CodeSignature/"):
                    continue
                to = frameworks / f"{framework}.xcframework" / SLICE / f"{framework}.framework" / rest
            elif name.startswith("andarium-system/"):
                to = build / name
            else:
                continue
            to.parent.mkdir(parents=True, exist_ok=True)
            with z.open(i) as f, to.open("wb") as o:
                shutil.copyfileobj(f, o, 1 << 22)
            to.chmod((i.external_attr >> 16) & 0o777 or 0o644)
    for name in REQUIRED + OPTIONAL:
        if (frameworks / f"{name}.xcframework").is_dir():
            wrapped(name, frameworks)


def main():
    if sys.platform != "darwin":
        raise SystemExit("this prepares a build with Xcode, which runs on a Mac")
    if len(sys.argv) > 2:
        raise SystemExit(__doc__)
    links()
    scripts()
    build = SOURCE / ".build"
    frameworks = build / "kernarium-xcframeworks"
    for old in (frameworks, build / "andarium-system"):
        shutil.rmtree(old, ignore_errors=True)
    frameworks.mkdir(parents=True)
    (build / "andarium-system").mkdir()
    if len(sys.argv) == 2:
        from_official(pathlib.Path(sys.argv[1]), build, frameworks)
    else:
        for name in REQUIRED:
            stand_in(name, frameworks)
        (build / "andarium-system" / "README").write_text("The Android release is put here by make-ipa.py.\n")
    missing = [n for n in REQUIRED if not (frameworks / f"{n}.xcframework" / SLICE / f"{n}.framework" / n).is_file()]
    if missing:
        raise SystemExit(f"missing: {', '.join(missing)}")
    print("ready:", ", ".join(sorted(p.name for p in frameworks.iterdir())))


if __name__ == "__main__":
    main()
