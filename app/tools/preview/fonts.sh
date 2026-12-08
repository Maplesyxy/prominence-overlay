#!/bin/sh
# Fonts for the browser previews (not shipped; the apps use the system's): Selawik (Microsoft's open Segoe UI
# stand-in), Cascadia Mono, Adwaita Sans and Adwaita Mono (GNOME 48+). All SIL OFL.
set -e
cd "$(dirname "$0")"
mkdir -p fonts && cd fonts
T=$(mktemp -d)
curl -sSfL -o "$T/s.zip" https://github.com/microsoft/Selawik/releases/download/1.01/Selawik_Release.zip
unzip -o -q "$T/s.zip" -d "$T/s" && find "$T/s" -name 'selawk*.ttf' -exec cp {} . \;
curl -sSfL -o "$T/c.zip" https://github.com/microsoft/cascadia-code/releases/download/v2407.24/CascadiaCode-2407.24.zip
unzip -o -q "$T/c.zip" -d "$T/c" && cp "$T/c/ttf/static/CascadiaMono-Regular.ttf" .
for f in sans/AdwaitaSans-Regular.ttf mono/AdwaitaMono-Regular.ttf; do
  curl -sSfL -o "$(basename $f)" "https://gitlab.gnome.org/GNOME/adwaita-fonts/-/raw/main/$f"
done
rm -rf "$T"
ls
