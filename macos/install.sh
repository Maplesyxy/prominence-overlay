#!/bin/bash
# Build, sign (stable local identity), install to ~/Applications, load the login LaunchAgent and start the app.
# On first launch, or while Screen Recording isn't allowed yet, it opens its setup panel.
set -euo pipefail
exec "$(dirname "$0")/build.sh" "$@"
