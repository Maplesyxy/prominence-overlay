#!/bin/sh
# Build the installers in Docker (works from macOS or Linux; the image is Ubuntu 22.04 amd64):
#   ./build.sh linux     -> dist/*.deb, dist/*.AppImage
#   ./build.sh windows   -> dist/*-setup.exe (NSIS, cross-compiled with cargo-xwin; the .msi needs Windows: see CI)
#   ./build.sh all
# Cargo's registry and target dir live in docker volumes so rebuilds are incremental.
set -e
cd "$(dirname "$0")"
what=${1:-all}
docker image inspect prom-overlay-build >/dev/null 2>&1 || docker build -t prom-overlay-build build/
run() {
  docker run --rm -v "$PWD":/src -v prom-cargo-reg:/opt/cargo/registry -v prom-target:/src/src-tauri/target \
    -v prom-xwin:/root/.cache/cargo-xwin -e CARGO_BUILD_JOBS="${JOBS:-4}" prom-overlay-build sh -c "$1"
}
mkdir -p dist
if [ "$what" = linux ] || [ "$what" = all ]; then
  run 'cd src-tauri && { tauri build --bundles deb,appimage || sh /src/build/appimage-fix.sh; } && cp target/release/bundle/deb/*.deb target/release/bundle/appimage/*.AppImage /src/dist/'
fi
if [ "$what" = windows ] || [ "$what" = all ]; then
  run 'cd src-tauri && tauri build --runner cargo-xwin --target x86_64-pc-windows-msvc --bundles nsis && cp target/x86_64-pc-windows-msvc/release/bundle/nsis/*.exe /src/dist/'
fi
ls -la dist
