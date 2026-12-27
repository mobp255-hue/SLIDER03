#!/usr/bin/env python3
"""Fail release packaging when the real AAB misses a Play readiness check.

Inspect the artifact itself, not compileSdk or an assumed dependency version.
This does not replace physical device testing, signing trust validation, or
Google Play policy review.
"""
import argparse
import json
import struct
import subprocess
import xml.etree.ElementTree as ET
import zipfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
PAGE_SIZE = 16 * 1024


def require(condition, message):
    if not condition:
        raise SystemExit(f"Android release check failed: {message}")


def load_alignment(elf):
    require(elf[:4] == b"\x7fELF" and elf[4] == 2, "expected a 64-bit ELF library")
    endian = "<" if elf[5] == 1 else ">"
    phoff = struct.unpack_from(endian + "Q", elf, 32)[0]
    phentsize, phnum = struct.unpack_from(endian + "HH", elf, 54)
    alignments = []
    for index in range(phnum):
        offset = phoff + index * phentsize
        if struct.unpack_from(endian + "I", elf, offset)[0] == 1:  # PT_LOAD
            alignments.append(struct.unpack_from(endian + "Q", elf, offset + 48)[0])
    require(bool(alignments), "ELF has no PT_LOAD segments")
    return min(alignments)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--bundletool", required=True)
    parser.add_argument("--expected-version-code", type=int, required=True)
    args = parser.parse_args()
    tool = ["java", "-jar", args.bundletool]
    bundle = f"--bundle={args.bundle}"
    subprocess.run(tool + ["validate", bundle], check=True, stdout=subprocess.DEVNULL)
    manifest = ET.fromstring(subprocess.check_output(tool + ["dump", "manifest", bundle]))
    config = json.loads(subprocess.check_output(tool + ["dump", "config", bundle]))
    require(manifest.get("package") == "com.slide.slide", "application ID changed")
    code = int(manifest.get(ANDROID + "versionCode", "0"))
    require(code == args.expected_version_code, f"versionCode {code}, expected {args.expected_version_code}")
    sdk = manifest.find("uses-sdk")
    require(sdk is not None and int(sdk.get(ANDROID + "targetSdkVersion", "0")) >= 36, "target API 36 or newer is required")
    app = manifest.find("application")
    require(app is not None and app.get(ANDROID + "debuggable") != "true", "bundle is debuggable")
    permissions = {tag.get(ANDROID + "name") for tag in manifest.findall("uses-permission")}
    require("android.permission.ACCESS_BACKGROUND_LOCATION" not in permissions, "unexpected unrestricted background location permission")
    alignment = config.get("optimizations", {}).get("uncompressNativeLibraries", {}).get("alignment")
    require(alignment == "PAGE_ALIGNMENT_16K", "bundle does not request 16 KB native-library alignment")
    with zipfile.ZipFile(args.bundle) as archive:
        names = archive.namelist()
        require(any(name.startswith("META-INF/") and name.endswith(".SF") for name in names), "missing bundle signature manifest")
        require(any(name.startswith("META-INF/") and name.endswith((".RSA", ".DSA", ".EC")) for name in names), "missing bundle signature block")
        checked = []
        for name in names:
            if name.endswith(".so") and ("/lib/arm64-v8a/" in name or "/lib/x86_64/" in name):
                alignment = load_alignment(archive.read(name))
                require(alignment >= PAGE_SIZE, f"{name}: PT_LOAD alignment {alignment} is below 16 KB")
                checked.append(name)
        require(bool(checked), "no 64-bit native libraries found")
    print(f"PASS: com.slide.slide versionCode={code}, targetSdk={sdk.get(ANDROID + 'targetSdkVersion')}, {len(checked)} 64-bit libraries aligned, bundle requests 16 KB alignment.")


if __name__ == "__main__":
    main()
