#!/usr/bin/env python3
"""Retarget LWJGL 3.4.3's native macOS build to iOS arm64.

LWJGL's config/macos/build.xml hard-codes the macOS SDK, the macOS deployment
target and the Darwin target triple. For the iOS build we need the iPhoneOS
SDK, a 16.0 deployment target (the launcher's minimum is iOS 16) and an
arm64-apple-ios16.0 target triple.

In addition, LWJGL's macOS ObjC bindings include <objc/objc-runtime.h>, an
umbrella header that only exists in the macOS SDK. The iPhoneOS SDK ships the
individual headers instead, so the include path of the native compile gets an
extra -I pointing at Natives/lwjgl_ios_shim, which provides a shim that pulls
in the real iOS declarations.

The replacements are idempotent: after the first run the macOS strings are
gone, and marker comments are added so subsequent runs are no-ops.
"""

import sys
from pathlib import Path

MARKER = "AMETHYST_LWJGL3_IOS_PATCHED"
SHIM_MARKER = "AMETHYST_LWJGL3_IOS_SHIM"

REPO_ROOT = Path(__file__).resolve().parent.parent
BUILD_XML = REPO_ROOT / "depends" / "lwjgl-3.4.3" / "config" / "macos" / "build.xml"
SHIM_DIR = REPO_ROOT / "Natives" / "lwjgl_ios_shim"
SHIM_HEADER = SHIM_DIR / "objc" / "objc-runtime.h"

REPLACEMENTS = (
    ('--show-sdk-path --sdk macosx', '--show-sdk-path --sdk iphoneos'),
    ('-mmacosx-version-min=@{macos}', '-miphoneos-version-min=16.0'),
    ('-target aarch64-apple-darwin -arch arm64',
     '-target arm64-apple-ios16.0 -arch arm64 -isysroot ${sdkroot}'),
)

# Anchor inside the <macrodef name="compile"> include list; unique in the file.
JNI_HEADERS_ANCHOR = '<arg value="-I${jni.headers}/darwin"/>'
SHIM_ARG = (
    '<!-- %s -->\n'
    '                <arg value="-I%s"/>'
) % (SHIM_MARKER, SHIM_DIR)


def apply_shim(text):
    """Add the iOS ObjC shim include directory to the compile macro."""
    if SHIM_MARKER in text:
        return text, False
    if JNI_HEADERS_ANCHOR not in text:
        raise SystemExit(
            "[patch_lwjgl3_ios] expected pattern not found: %r" % JNI_HEADERS_ANCHOR
        )
    if text.count(JNI_HEADERS_ANCHOR) != 1:
        raise SystemExit(
            "[patch_lwjgl3_ios] anchor is not unique: %r" % JNI_HEADERS_ANCHOR
        )
    return text.replace(JNI_HEADERS_ANCHOR, JNI_HEADERS_ANCHOR + "\n                " + SHIM_ARG), True


def main():
    if not BUILD_XML.is_file():
        raise SystemExit(
            "[patch_lwjgl3_ios] LWJGL 3.4.3 sources not found at %s; clone them first."
            % BUILD_XML
        )
    if not SHIM_HEADER.is_file():
        raise SystemExit(
            "[patch_lwjgl3_ios] missing iOS ObjC shim header at %s" % SHIM_HEADER
        )

    text = BUILD_XML.read_text(encoding="utf-8")
    original = text

    if MARKER not in text:
        for old, new in REPLACEMENTS:
            if old not in text:
                raise SystemExit(
                    "[patch_lwjgl3_ios] expected pattern not found: %r" % old
                )
            text = text.replace(old, new)
        text = text.rstrip("\n") + "\n<!-- %s -->\n" % MARKER
        print("[patch_lwjgl3_ios] retargeted %s to iOS arm64"
              % BUILD_XML.relative_to(REPO_ROOT))

    text, shim_added = apply_shim(text)
    if shim_added:
        print("[patch_lwjgl3_ios] added iOS ObjC shim include: %s"
              % SHIM_DIR.relative_to(REPO_ROOT))

    if text == original:
        print("[patch_lwjgl3_ios] already patched")
        return 0

    BUILD_XML.write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
