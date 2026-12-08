#!/bin/sh
# Finish the AppImage when tauri's linuxdeploy step can't exec the AppImage plugins (Docker on Apple Silicon runs
# amd64 through emulation, and binfmt rejects ELF files carrying the AppImage magic bytes "AI\2" at offset 8).
# Zeroes those bytes in the downloaded tools and runs linuxdeploy on the AppDir tauri already prepared.
set -e
B=/src/src-tauri/target/release/bundle/appimage
cd "$B"
for f in tools/*.AppImage; do printf '\000\000\000' | dd of="$f" bs=1 seek=8 count=3 conv=notrunc 2>/dev/null; done
APPDIR=$(ls -d *.AppDir | head -1)
VERSION=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' /src/src-tauri/tauri.conf.json | head -1)
export ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 NO_STRIP=1 OUTPUT="Prominence Overlay_${VERSION}_amd64.AppImage"
PATH="$B/tools:$PATH" tools/linuxdeploy-*-x86_64.AppImage --appimage-extract-and-run --appdir "$APPDIR" --plugin gtk --output appimage
ls -la "$OUTPUT"
