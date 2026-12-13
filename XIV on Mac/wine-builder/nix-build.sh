#!/bin/bash
set -euo pipefail

NIX_SHELL_PATH=/nix/var/nix/profiles/default/bin/nix-shell

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$root"

if [[ -d "$root/../wine" ]] && {
    [[ "${CONFIGURATION:-}" == "Debug" ]] ||
    [[ "${XCODE_RUNNING_FOR_PREVIEWS:-}" == "1" ]] ||
    [[ "${ENABLE_PREVIEWS:-}" == "YES" ]]
}; then
    echo "note: Using the existing packaged Wine for this debug build or SwiftUI preview."
    exit 0
fi

if ! command -v "$NIX_SHELL_PATH" &>/dev/null; then
    echo "warning: Nix is not installed. Skipping building Wine."
    exit 0
fi

exec "$NIX_SHELL_PATH" \
    --argstr darwinMinVersion "${MACOSX_DEPLOYMENT_TARGET:-13.5}" \
    --run 'fixupCFlagsForDarwin && ./build-wine.sh'
