#!/bin/bash
set -euo pipefail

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

nixResult="result"
sourceDir="$nixResult/nix/store"
targetDir="../wine"
overridesDir="overrides"
receipt="packaged-nix-output"
stagingDir=
receiptTmp=
cleanup() {
    if [[ -n "$stagingDir" && -d "$stagingDir" ]]; then
        rm -rf -- "$stagingDir"
    fi
    if [[ -n "$receiptTmp" && -f "$receiptTmp" ]]; then
        rm -f -- "$receiptTmp"
    fi
}
trap cleanup EXIT

if [[ ! -d "$sourceDir" ]]; then
    echo "warning: Nix build did not succeed. No runtime to package."
    cd "$root/.."
    if [[ -d "wine" ]]; then
        exit 0
    fi
    echo "note: No preexisting wine package. Attempting archive download..."
    curl -LO https://github.com/marzent/winecx/releases/download/ff-wine-9.12.1/wine.tar.xz
    tar -xf wine.tar.xz
    rm wine.tar.xz
    exit 0
fi

if [[ ! -L "$nixResult" ]]; then
  echo "error: Nix build failed." >&2
  exit 1
fi

nixResultTarget=$(readlink "$nixResult")

if [[ ! -f "$nixResult/.build-output" ]]; then
  echo "error: Wine build output is not recorded. Run build-wine.sh first." >&2
  exit 1
fi
if [[ ! -f "$nixResult/.build-revision" ]]; then
  echo "error: Wine build revision is not recorded. Run build-wine.sh first." >&2
  exit 1
fi

subDir="$nixResult$(<"$nixResult/.build-output")"
if [[ ! -d "$subDir" ]]; then
  echo "error: Recorded Wine build output is missing: $subDir" >&2
  exit 1
fi

packageId="$nixResultTarget:$(<"$nixResult/.build-revision")"
if [[ -e "$receipt" && -d "$targetDir" ]]; then
  current_content=$(<"$receipt")
  if [[ "$current_content" == "$packageId" ]]; then
    echo "note: The last built wine package matches the current one. No changes made."
    exit 0
  fi
fi

echo "note: Packaging wine..."

stagingDir=$(mktemp -d "$root/../.wine.staging.XXXXXX")
chmod 755 "$stagingDir"
cp -R "$subDir"/. "$stagingDir"
chmod -R u+w "$stagingDir"

libDir="$stagingDir/lib"
mkdir -p "$libDir"
processedLibs=()
if [[ -f "$overridesDir/lib/libMoltenVK.dylib" ]]; then
    processedLibs+=("libMoltenVK.dylib")
fi

is_processed() {
    local libName=$1
    local processedLib
    for processedLib in ${processedLibs[@]+"${processedLibs[@]}"}; do
        if [[ "$processedLib" == "$libName" ]]; then
            return 0
        fi
    done
    return 1
}

extract_rpaths() {
    local file=$1
    otool -l "$file" | awk '/cmd LC_RPATH/ { getline; getline; if($2 ~ /\/nix\/store/) print $2 }'
}

extract_dependencies() {
    local dylib=$1
    otool -l "$dylib" | awk '/cmd LC_LOAD_DYLIB/ { getline; getline; if($2 ~ /\/nix\/store/ && $2 ~ /\.dylib$/) print $2 }'
}

resolve_symlink_path() {
    local symlinkPath=$1
    local symlinkDir
    local symlinkTarget
    local symlinkBaseName
    local resolvedDir
    symlinkDir=$(dirname "$symlinkPath") || return
    symlinkTarget=$(readlink "$symlinkPath") || return
    symlinkBaseName=$(basename "$symlinkTarget") || return
    resolvedDir=$(cd "$symlinkDir" && pwd -P) || return
    printf '%s/%s\n' "$resolvedDir" "$symlinkBaseName"
}

remove_nix_rpaths() {
    local file=$1
    local rpaths_to_remove
    rpaths_to_remove=$(otool -l "$file" | awk '/cmd LC_RPATH/ { getline; getline; if($2 ~ /\/nix\/store/) print $2 }')

    for rpath in $rpaths_to_remove; do
        install_name_tool -delete_rpath "$rpath" "$file"
    done
}

process_dylib_dependecy() {
    local dylibPath=$1
    local dylibName
    local targetName
    local resolvedPath
    local dependencies
    local depName
    local dylibRpaths
    dylibName=$(basename "$dylibPath")

    if is_processed "$dylibName"; then
        return 0
    fi
    processedLibs+=("$dylibName")

    if [[ -L "$dylibPath" ]]; then
        targetName=$(readlink "$dylibPath")
        ln -s "$targetName" "$libDir/$dylibName"
        resolvedPath=$(resolve_symlink_path "$dylibPath")
        process_dylib_dependecy "$resolvedPath"
        return
    else
        cp "$dylibPath" "$libDir"
        chmod +w "$libDir/$dylibName"
        install_name_tool -id "@rpath/$dylibName" "$libDir/$dylibName"
    fi

    dependencies=$(extract_dependencies "$libDir/$dylibName")
    for dep in $dependencies; do
        depName=$(basename "$dep")
        install_name_tool -change "$dep" "@rpath/$depName" "$libDir/$dylibName"
        process_dylib_dependecy "$dep"
    done

    dylibRpaths=$(extract_rpaths "$libDir/$dylibName")
    while read -r rpath; do
        if [[ -d "$rpath" ]]; then
            for dep in "$rpath"/*.dylib; do
                if [[ -f "$dep" ]]; then
                    depName=$(basename "$dep")
                    install_name_tool -change "$dep" "@rpath/$depName" "$libDir/$dylibName"
                    process_dylib_dependecy "$dep"
                fi
            done
        fi
    done <<< "$dylibRpaths"

    remove_nix_rpaths "$libDir/$dylibName"
}

process_binary() {
    local binaryPath=$1
    local binaryName
    local dependencies
    local depName
    local binaryRpaths
    binaryName=$(basename "$binaryPath")

    install_name_tool -id "$binaryName" "$binaryPath"

    dependencies=$(extract_dependencies "$binaryPath")
    for dep in $dependencies; do
        depName=$(basename "$dep")
        install_name_tool -change "$dep" "@rpath/$depName" "$binaryPath"
        process_dylib_dependecy "$dep"
    done

    binaryRpaths=$(extract_rpaths "$binaryPath")
    while read -r rpath; do
        if [[ -d "$rpath" ]]; then
            for dep in "$rpath"/*.dylib; do
                if [[ -f "$dep" ]]; then
                    depName=$(basename "$dep")
                    install_name_tool -change "$dep" "@rpath/$depName" "$binaryPath"
                    process_dylib_dependecy "$dep"
                fi
            done
        fi
    done <<< "$binaryRpaths"

    remove_nix_rpaths "$binaryPath"

    install_name_tool -add_rpath "@executable_path/../lib" "$binaryPath"
    install_name_tool -add_rpath "@loader_path/../.." "$binaryPath"
}

find "$stagingDir" -type f | while read -r file; do
    if [[ -d "$file" ]]; then
        continue
    fi
    if [[ "$file" == *".dylib" || "$file" == *".so" || -x "$file" ]]; then
        process_binary "$file"
    fi
done

# Apply overrides after dependency rewriting so vendor signatures, install names,
# and rpaths (notably CrossArchitecture.framework) remain intact.
rsync -a "$overridesDir/lib" "$stagingDir"

receiptTmp=$(mktemp "$root/.packaged-nix-output.XXXXXX")
printf '%s\n' "$packageId" > "$receiptTmp"
previousTargetDir=
if [[ -e "$targetDir" || -L "$targetDir" ]]; then
    previousTargetDir=$(mktemp -d "$root/../.wine.previous.XXXXXX")
    rmdir "$previousTargetDir"
    mv -f -- "$targetDir" "$previousTargetDir"
fi
if ! mv -f -- "$stagingDir" "$targetDir"; then
    if [[ -n "$previousTargetDir" ]]; then
        mv -f -- "$previousTargetDir" "$targetDir"
    fi
    exit 1
fi
stagingDir=
if [[ -n "$previousTargetDir" ]]; then
    rm -rf -- "$previousTargetDir"
fi
mv -f "$receiptTmp" "$receipt"
receiptTmp=
echo "note: Updated receipt $receipt with Nix store result: $nixResultTarget"

