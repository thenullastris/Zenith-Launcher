#!/usr/bin/env bash
set -euo pipefail

FRAMEWORKS="${1:?Usage: verify_ios_frameworks.sh APP_FRAMEWORKS_DIR}"
required=(libjnidispatch.dylib libSDL3.dylib
    lwjgl343/liblwjgl.dylib lwjgl343/liblwjgl_opengl.dylib
    lwjgl343/liblwjgl_stb.dylib lwjgl343/liblwjgl_vma.dylib)
for lib in "${required[@]}"; do
    if [ ! -s "$FRAMEWORKS/$lib" ]; then
        echo "::error::Missing bundled $lib" >&2
        exit 1
    fi
done

count=0
while IFS= read -r lib; do
    echo "== $lib =="
    archs="$(lipo -archs "$lib")"
    if [ "$archs" != "arm64" ]; then
        echo "::error::$lib must contain only arm64, found: $archs" >&2
        exit 1
    fi
    build="$(vtool -show-build "$lib")"
    printf '%s\n' "$build"
    if ! printf '%s\n' "$build" | grep -Eq 'platform (IOS|2)$'; then
        echo "::error::$lib is not tagged as platform IOS" >&2
        exit 1
    fi
    dependencies="$(otool -L "$lib")"
    printf '%s\n' "$dependencies"
    if printf '%s\n' "$dependencies" | grep -Eq '/opt/homebrew|/usr/local'; then
        echo "::error::$lib links against a host Homebrew path" >&2
        exit 1
    fi
    count=$((count + 1))
done < <(find "$FRAMEWORKS" -type f -name '*.dylib' | sort)
echo "Verified $count bundled dylibs: iOS arm64, no Homebrew linkage."
