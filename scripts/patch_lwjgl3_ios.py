#!/usr/bin/env python3
"""Retarget LWJGL 3.4.3's native macOS build to iOS arm64.

LWJGL's config/macos/build.xml hard-codes the macOS SDK, the macOS deployment
target and the Darwin target triple. For the iOS build we need the iPhoneOS
SDK, a 16.0 deployment target (the launcher's minimum is iOS 16) and an
arm64-apple-ios16.0 target triple.

The replacements are idempotent: after the first run the macOS strings are
gone, and a marker comment is added so subsequent runs are no-ops.
"""

import sys
from pathlib import Path

MARKER = "AMETHYST_LWJGL3_IOS_PATCHED"

REPO_ROOT = Path(__file__).resolve().parent.parent
BUILD_XML = REPO_ROOT / "depends" / "lwjgl-3.4.3" / "config" / "macos" / "build.xml"

REPLACEMENTS = (
    ('--show-sdk-path --sdk macosx', '--show-sdk-path --sdk iphoneos'),
    ('-mmacosx-version-min=@{macos}', '-miphoneos-version-min=16.0'),
    ('-target aarch64-apple-darwin -arch arm64',
     '-target arm64-apple-ios16.0 -arch arm64 -isysroot ${sdkroot}'),
)


def main():
    if not BUILD_XML.is_file():
        raise SystemExit(
            "[patch_lwjgl3_ios] LWJGL 3.4.3 sources not found at %s; clone them first."
            % BUILD_XML
        )

    text = BUILD_XML.read_text(encoding="utf-8")
    if MARKER in text:
        print("[patch_lwjgl3_ios] already patched")
        return 0

    original = text
    for old, new in REPLACEMENTS:
        if old not in text:
            raise SystemExit(
                "[patch_lwjgl3_ios] expected pattern not found: %r" % old
            )
        text = text.replace(old, new)

    if text == original:
        raise SystemExit("[patch_lwjgl3_ios] nothing was patched; refusing to continue")

    text = text.rstrip("\n") + "\n<!-- %s -->\n" % MARKER
    BUILD_XML.write_text(text, encoding="utf-8")
    print("[patch_lwjgl3_ios] patched %s" % BUILD_XML.relative_to(REPO_ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
