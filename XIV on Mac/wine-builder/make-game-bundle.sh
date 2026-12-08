#!/bin/bash
#
# Wraps Wine's real loader (lib/wine/x86_64-unix/wine) in a small app bundle.
#
# macOS decides whether Game Mode is applicable from the Info.plist of the app bundle that the frontmost
# process runs from. Wine embeds an Info.plist in its loader binary, but it's ignored for
# this purpose unfortunately. So the only way we can actually get Game Mode is by making our Wine
# process appear to be inside of a bundle with an Info.plist that declares a gaming category.
#
# Bundle layout:
#   lib/wine/FINAL FANTASY XIV.app/Contents/MacOS/wine     the real loader (moved here)
#   lib/wine/FINAL FANTASY XIV.app/Contents/MacOS/ntdll.so   trampoline to ../../../x86_64-unix/ntdll.so
#   lib/wine/x86_64-unix/wine -> ../FINAL FANTASY XIV.app/Contents/MacOS/wine
#
# Wine starts every new process (including bin/wine re-executing itself, and
# the game started by Dalamud's injector) by running "wine" next to the *real* path of ntdll.so,
# i.e. lib/wine/x86_64-unix/wine. Pointing that at the bundled loader makes all of them run from the
# bundle. The real ntdll.so stays where Wine normally finds it, so all of Wine's other paths are
# unchanged. This couldn't be done with a symlink because codesigning objected.
#
# The bundle is signed ad-hoc here so local (Debug) builds work. Release builds re-sign it with the
# real identity in the "Fix Codesign (Runtime)" build phase. Safe to run more than once.
#
# Usage: make-game-bundle.sh <path to the packaged wine folder>

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WINE_DIR="$1"
BUNDLE_NAME="FINAL FANTASY XIV"
UNIX_DIR="$WINE_DIR/lib/wine/x86_64-unix"
APP_DIR="$WINE_DIR/lib/wine/$BUNDLE_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"

if [[ -z "$WINE_DIR" || ! -d "$UNIX_DIR" ]]; then
    echo "error: make-game-bundle.sh: no Wine runtime found at '$WINE_DIR'"
    exit 1
fi

mkdir -p "$MACOS_DIR"

if [[ -f "$UNIX_DIR/wine" && ! -L "$UNIX_DIR/wine" ]]; then
    echo "note: Moving the Wine loader into '$BUNDLE_NAME.app'"
    mv -f "$UNIX_DIR/wine" "$MACOS_DIR/wine"
    ln -s "../$BUNDLE_NAME.app/Contents/MacOS/wine" "$UNIX_DIR/wine"
fi

if [[ ! -f "$MACOS_DIR/wine" ]]; then
    echo "error: make-game-bundle.sh: the Wine loader is missing from '$MACOS_DIR'"
    exit 1
fi

# The loader loads ntdll.so from its own directory. Give it a trampoline that loads the real one
# (see ntdll-trampoline.c) A symlink points outside of the bundle, so codesigning would reject it.
rm -f "$MACOS_DIR/ntdll.so"
xcrun clang -arch x86_64 -mmacosx-version-min=14.0 -O2 -dynamiclib \
    -install_name "@loader_path/ntdll.so" \
    -o "$MACOS_DIR/ntdll.so" "$SCRIPT_DIR/ntdll-trampoline.c"
cp -f "$SCRIPT_DIR/game-bundle-Info.plist" "$APP_DIR/Contents/Info.plist"

# A signature made for the loader on its own does not cover the Info.plist, and macOS kills the
# process on launch. Sign the nested trampoline first, then the bundle as a whole.
codesign --force --sign - "$MACOS_DIR/ntdll.so"
codesign --force --sign - "$APP_DIR"
