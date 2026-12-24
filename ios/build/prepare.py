#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Gets ios/source ready for Xcode 27 on a Mac. Run it once, before the first build.

    prepare.py                              only the program will be built: the engine's frameworks are empty stand-ins
    prepare.py Andarium-1.3-20.ipa          a complete app: the engine and the Android release come from the official file
    prepare.py --tests Andarium-1.3-20.ipa  the application's own tests in the Simulator: stand-ins for it too, and
                                            the official release with an empty system disk, so that no Android starts.
                                            The engine's stand-in answers there (engine-stand-in.c), and starts nothing

The engine (Linux, Mesa, the translated libraries) is not built here: its four frameworks are in the official
app, and make-ipa.py puts them back, byte for byte, around the program build.sh takes out of the build. The
stand-ins exist because Xcode copies the frameworks into the app; the program loads them by name when Android
starts and links none, so an app built with stand-ins is good for its program alone and cannot start Android.
"""
import hashlib
import json
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile

SOURCE = pathlib.Path(__file__).resolve().parent.parent / "source"
OFFICIAL = "d0dfe93f82909da7b3f108f9f07d0291e7c38641b8fa7be595ee626ca5663b0e"
APP = "Payload/Andarium.app/"
ENGINE = "KRuntime_Android_6_18_4K"
REQUIRED = (ENGINE, "MesaEGL", "MesaGallium", "KosmicKrisp")
OPTIONAL = ("UmlArm64Aot",)
SLICE, SIMULATOR = "ios-arm64", "ios-arm64-simulator"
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


def wrapped(name: str, frameworks: pathlib.Path, slices=(SLICE,)):
    """The description Xcode reads of an XCFramework: a device slice alone, or one for the Simulator beside it."""
    (frameworks / f"{name}.xcframework" / "Info.plist").write_bytes(plistlib.dumps({
        "AvailableLibraries": [{
            "BinaryPath": f"{name}.framework/{name}", "LibraryIdentifier": each, "LibraryPath": f"{name}.framework",
            "SupportedArchitectures": ["arm64"], "SupportedPlatform": "ios",
            **({"SupportedPlatformVariant": "simulator"} if each == SIMULATOR else {}),
        } for each in slices],
        "CFBundlePackageType": "XFWK", "XCFrameworkFormatVersion": "1.0",
    }))


def stand_in(name: str, frameworks: pathlib.Path, slices=(SLICE,), source="/dev/null", options=()):
    for each in slices:
        sdk, oldest, platform = {
            SLICE: ("iphoneos", "-miphoneos-version-min=26.0", "iPhoneOS"),
            SIMULATOR: ("iphonesimulator", "-mios-simulator-version-min=26.0", "iPhoneSimulator"),
        }[each]
        folder = frameworks / f"{name}.xcframework" / each / f"{name}.framework"
        folder.mkdir(parents=True)
        subprocess.run(
            ["xcrun", "--sdk", sdk, "clang", "-dynamiclib", "-arch", "arm64", oldest,
             "-install_name", f"@rpath/{name}.framework/{name}", "-o", str(folder / name), *options, "-x", "c", str(source)],
            check=True)
        (folder / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleExecutable": name, "CFBundleIdentifier": f"local.orbe.standin.{name.replace('_', '-')}",
            "CFBundleInfoDictionaryVersion": "6.0", "CFBundleName": name, "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "MinimumOSVersion": "26.0",
            "CFBundleSupportedPlatforms": [platform],
        }))
    wrapped(name, frameworks, slices)


def from_official(ipa: pathlib.Path, build: pathlib.Path, frameworks: pathlib.Path, tests=False) -> str | None:
    """For tests, returns the release of the official engine's kernel, which the application reads in the engine's file."""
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
            if name.startswith("Frameworks/") and tests:
                continue
            elif name.startswith("Frameworks/"):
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
                if tests and name == "andarium-system/guest/system.img":
                    o.truncate(i.file_size)     # as long as the application expects, and empty: it takes no room
                else:
                    shutil.copyfileobj(f, o, 1 << 22)
            to.chmod((i.external_attr >> 16) & 0o777 or 0o644)
    if tests:
        with zipfile.ZipFile(ipa) as z:
            kernel = re.search(rb"Linux version ([0-9][0-9A-Za-z._+~-]*) \(", z.read(f"{APP}Frameworks/{ENGINE}.framework/{ENGINE}"))
        if not kernel:
            raise SystemExit("the official engine does not name its kernel")
        # At a person's start the application lists iOS's voices for a release that can use them. A Mac without sound
        # may never give them (voices.swift asks), and a test that makes such a start would wait for ever.
        manifest = build / "andarium-system/release-manifest.json"
        release = json.loads(manifest.read_text(encoding="utf-8"))
        release["android"]["speech"] = 0
        manifest.write_text(json.dumps(release, indent=2), encoding="utf-8")
        return kernel[1].decode()
    for name in REQUIRED + OPTIONAL:
        if (frameworks / f"{name}.xcframework").is_dir():
            wrapped(name, frameworks)


def main():
    if sys.platform != "darwin":
        raise SystemExit("this prepares a build with Xcode, which runs on a Mac")
    tests = sys.argv[1:2] == ["--tests"]
    files = sys.argv[1 + tests:]
    if len(files) > 1 or tests and not files:
        raise SystemExit(__doc__)
    links()
    scripts()
    build = SOURCE / ".build"
    frameworks = build / "kernarium-xcframeworks"
    for old in (frameworks, build / "andarium-system"):
        shutil.rmtree(old, ignore_errors=True)
    frameworks.mkdir(parents=True)
    (build / "andarium-system").mkdir()
    kernel = from_official(pathlib.Path(files[0]), build, frameworks, tests) if files else None
    if tests:
        for name in REQUIRED:
            answers = name == ENGINE and (pathlib.Path(__file__).with_name("engine-stand-in.c"), (
                "-I", str(SOURCE / "Kernarium/Runtime"), f'-DORBE_KERNEL="{kernel}"')) or ()
            stand_in(name, frameworks, (SLICE, SIMULATOR), *answers)
    elif not files:
        for name in REQUIRED:
            stand_in(name, frameworks)
        (build / "andarium-system" / "README").write_text("The Android release is put here by make-ipa.py.\n")
    missing = [n for n in REQUIRED if not (frameworks / f"{n}.xcframework" / SLICE / f"{n}.framework" / n).is_file()]
    if missing:
        raise SystemExit(f"missing: {', '.join(missing)}")
    print("ready:", ", ".join(sorted(p.name for p in frameworks.iterdir())))


if __name__ == "__main__":
    main()
