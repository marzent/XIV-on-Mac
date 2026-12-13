#!/bin/bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
buildDir="$root/build"
installDir="$buildDir/install"
stagingDir=
cleanup() {
    if [[ -n "$stagingDir" && -d "$stagingDir" ]]; then
        rm -rf -- "$stagingDir"
    fi
}
trap cleanup EXIT
jobs=${WINE_BUILD_JOBS:-${NIX_BUILD_CORES:-$(sysctl -n hw.ncpu)}}
out=${out:-}
if [[ -z "$out" ]]; then
    echo "error: The Nix output path is missing. Run this script through nix-build.sh." >&2
    exit 1
fi

# Apply the same compiler settings as the Nix build. nix-build.sh runs the
# Darwin/MinGW setup hook first so its exported flags reach this process.
eval "${preConfigure:-}"

export CCACHE_DIR=${CCACHE_DIR:-"$root/.ccache"}
export CCACHE_BASEDIR="$root"
export CCACHE_COMPILERCHECK=${CCACHE_COMPILERCHECK:-content}
export CCACHE_MAXSIZE=${CCACHE_MAXSIZE:-10G}
export CC="ccache ${CC:-clang}"
export aarch64_CC="ccache ${aarch64_CC:-aarch64-w64-mingw32-clang}"
# The Nix wrapper forces frame pointers, which trips LLVM's AArch64 SEH
# backend on Wine's aligned inline-assembly RTTI data (LLVM issue 47432).
export aarch64_CFLAGS="-fomit-frame-pointer -momit-leaf-frame-pointer ${aarch64_CFLAGS:-}"
export x86_64_CC="ccache ${x86_64_CC:-x86_64-w64-mingw32-gcc}"
export i386_CC="ccache ${i386_CC:-i686-w64-mingw32-gcc}"

configure_wine() {
    mkdir -p "$buildDir"
    (
        cd "$buildDir"
        # Nix exports configureFlags as a whitespace-separated argument list.
        # shellcheck disable=SC2086
        "../source/configure" ${configureFlags:-} --prefix="$out"
    )
}

nixEnvironmentFile="$buildDir/.nix-environment"
configureEnvironmentFile="$buildDir/.configure-environment"
configureEnvironment=$(printf '%s\n' \
    "configureFlags=${configureFlags:-}" \
    "CC=$CC" \
    "aarch64_CC=$aarch64_CC" \
    "x86_64_CC=$x86_64_CC" \
    "i386_CC=$i386_CC" \
    "CFLAGS=${CFLAGS:-}" \
    "CROSSCFLAGS=${CROSSCFLAGS:-}" \
    "aarch64_CFLAGS=${aarch64_CFLAGS:-}" \
    "x86_64_CFLAGS=${x86_64_CFLAGS:-}" \
    "i386_CFLAGS=${i386_CFLAGS:-}")
needsClean=false
needsConfigure=false
if [[ ! -f "$buildDir/config.status" ]]; then
    echo "note: Configuring Wine in $buildDir"
    needsConfigure=true
else
    configuredPrefix=$("$buildDir/config.status" --config | sed -n 's/.*--prefix=\([^ ]*\).*/\1/p')
    if [[ "$configuredPrefix" != "$out" ]]; then
        echo "note: Nix output changed from $configuredPrefix to $out; reconfiguring Wine"
        needsConfigure=true
    else
        configuredEnvironment=
        if [[ -f "$configureEnvironmentFile" ]]; then
            configuredEnvironment=$(<"$configureEnvironmentFile")
        fi
        if [[ "$configuredEnvironment" != "$configureEnvironment" ]]; then
            echo "note: Wine compiler configuration changed; reconfiguring Wine"
            needsConfigure=true
        fi
    fi
fi
if [[ "$needsConfigure" == true ]]; then
    configure_wine
    printf '%s\n' "$configureEnvironment" > "$configureEnvironmentFile"
    needsClean=true
fi

builtNixOutput=
if [[ -f "$nixEnvironmentFile" ]]; then
    builtNixOutput=$(<"$nixEnvironmentFile")
fi
if [[ "$builtNixOutput" != "$out" ]]; then
    needsClean=true
fi
if [[ "$needsClean" == true ]]; then
    echo "note: Rebuilding Wine for the current Nix environment"
    make -C "$buildDir" clean
fi

make -C "$buildDir" -j"$jobs"
stagingDir=$(mktemp -d "$buildDir/.install.XXXXXX")
chmod 755 "$stagingDir"
stagingDestDir=${stagingDir#"$buildDir"/}
make -C "$buildDir" install-lib DESTDIR="$stagingDestDir" -j"$jobs"

outputDir="$stagingDir$out"
if [[ ! -d "$outputDir" ]]; then
    echo "error: Installed Wine output is missing: $outputDir" >&2
    exit 1
fi

revisionFile="$stagingDir/.build-revision"
revisionTmp="$revisionFile.tmp"
(
    cd "$outputDir"
    find . -type f -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | awk '{print $1}' > "$revisionTmp"
)
mv -f "$revisionTmp" "$revisionFile"
printf '%s\n' "$out" > "$stagingDir/.build-output"

previousInstallDir=
if [[ -e "$installDir" || -L "$installDir" ]]; then
    previousInstallDir=$(mktemp -d "$buildDir/.install.previous.XXXXXX")
    rmdir "$previousInstallDir"
    mv -f -- "$installDir" "$previousInstallDir"
fi
if ! mv -f -- "$stagingDir" "$installDir"; then
    if [[ -n "$previousInstallDir" ]]; then
        mv -f -- "$previousInstallDir" "$installDir"
    fi
    exit 1
fi
stagingDir=
if [[ -n "$previousInstallDir" ]]; then
    rm -rf -- "$previousInstallDir"
fi
ln -sfn "$installDir" "$root/result"
printf '%s\n' "$out" > "$nixEnvironmentFile"

echo "note: Wine is up to date. Compiler cache: $CCACHE_DIR"
