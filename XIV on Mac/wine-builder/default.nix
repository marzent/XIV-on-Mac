{
  # Pinned to the nixpkgs-26.11 channel revision current as of 2026-12-12.
  pkgs ? import (fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/5160d23fef324a7b170031828ec09dba6cf78e31.tar.gz";
    sha256 = "15wcyvmr3c0hhmlidxsrvp3ln6a57d50wbp4565sihwzrxj8wldw";
  }) {
    system = "aarch64-darwin";
  },
  pkgsCross ? pkgs.pkgsCross,
  darwinMinVersion ? "13.5"
}:

let
  mingwGccs = with pkgsCross; [
    mingw-msvcrt-x86_64.windows.crossThreadsStdenv.cc
    mingw-msvcrt-i686.windows.crossThreadsStdenv.cc
    mingw-ucrt-aarch64.windows.crossThreadsStdenv.cc
  ];
  setupHookDarwin = pkgs.makeSetupHook {
    name = "darwin-mingw-hook";
    substitutions = {
      darwinSuffixSalt = pkgs.stdenv.cc.suffixSalt;
      mingwGccsSuffixSalts = map (gcc: gcc.suffixSalt) mingwGccs;
    };
  } ./setup-hook-darwin.sh;
  target_sdk = pkgs.apple-sdk_26;
  darwinMinVersionHook = (pkgs.darwinMinVersionHook darwinMinVersion);
  addDarwinDepsRecursive = drv:
    if pkgs.lib.elem drv [ pkgs.darwinMinVersionHook target_sdk pkgs.stdenv pkgs.bash ] then
      drv
    else
      drv.overrideAttrs (oldAttrs: {
        buildInputs = let
          existingInputs = oldAttrs.buildInputs or [];
          containsAllDeps = pkgs.lib.all (dep: pkgs.lib.elem dep existingInputs) [ target_sdk darwinMinVersionHook ];
          modifiedInputs = if containsAllDeps
            then existingInputs
            else map addDarwinDepsRecursive existingInputs ++ [ target_sdk darwinMinVersionHook ];
        in
          modifiedInputs;
      } // pkgs.lib.optionalAttrs ((oldAttrs.pname or "") == "bash") {
        env = oldAttrs.env // {
          NIX_CFLAGS_COMPILE = oldAttrs.env.NIX_CFLAGS_COMPILE + " -Wno-error=unguarded-availability-new";
        };
        preConfigure = ''
          ${oldAttrs.preConfigure or ""}
          export bash_cv_func_strchrnul_works=no
        '';
      });
  libiconv = (pkgs.libiconvReal
    .override {
      enableDarwinABICompat = true;
    })
    .overrideAttrs (oldAttrs: {
      buildInputs = [ target_sdk darwinMinVersionHook ];
      configureFlags = oldAttrs.configureFlags ++ [ "--enable-relocatable" ];
      preConfigure = ''
        export CFLAGS="-O3"
      '';
    });
  gettext = pkgs.gettext.overrideAttrs (oldAttrs: {
    buildInputs = map addDarwinDepsRecursive (builtins.filter (input: input != pkgs.libiconv) oldAttrs.buildInputs) ++ [ target_sdk darwinMinVersionHook libiconv ];
    configureFlags = oldAttrs.configureFlags ++ [ "--enable-relocatable" ];
    patches = builtins.filter (patch: builtins.match ".*absolute-paths.diff" (toString patch) == null) oldAttrs.patches;
    preConfigure = ''
      export CFLAGS="-O3 -Wno-error=unguarded-availability-new"
      export gl_cv_onwards_func_strchrnul="future OS version"
    '';
  });
  gnutls = import ./gnutls.nix {
    inherit pkgs target_sdk darwinMinVersionHook addDarwinDepsRecursive libiconv gettext;
  };
  libinotify-kqueue = pkgs.libinotify-kqueue.overrideAttrs (oldAttrs: {
    preConfigure = ''
      export ac_cv_func_fdclosedir=no
    '';
  });
  SDL2 = pkgs.SDL2.overrideAttrs (oldAttrs: {
    buildInputs = builtins.filter (dep: dep != null) oldAttrs.buildInputs ++ [ target_sdk darwinMinVersionHook libiconv ];
    preConfigure =''export CFLAGS="-O3"'';
  });
in
pkgs.stdenv.mkDerivation rec {
  pname = "ff-wine";
  version = "12.0-rc2";

  # nix-build.sh builds directly from ./source for every build.
  src = null;

  strictDeps = true;

  dontAddExtraLibs = true;

  nativeBuildInputs = [
    pkgs.bison
    pkgs.flex
    pkgs.fontforge
    pkgs.pkg-config
    pkgs.ccache
  ] ++ mingwGccs ++ [
    setupHookDarwin
  ];

  buildInputs = [
    target_sdk
    darwinMinVersionHook
    pkgs.darwin.moltenvk
    libiconv
    gettext
    SDL2
  ] ++ 
  map addDarwinDepsRecursive
  [
    libinotify-kqueue
    pkgs.libpcap
    pkgs.freetype
    gnutls
    pkgs.libpng
  ];

  preConfigure = ''
    export CC="clang"
    export CFLAGS="-O2 -Wno-int-conversion"
    export CROSSCFLAGS="-s -O2"
    export x86_64_CFLAGS="-s -O2 -march=nehalem -msse4.2 -mtune=haswell -mno-avx"
    export ac_cv_lib_soname_vulkan=""
    export ac_cv_lib_soname_MoltenVK="libMoltenVK.dylib"
    export NIX_LDFLAGS="${pkgs.llvmPackages.compiler-rt-libc}/lib/darwin/libclang_rt.osx.a ''${NIX_LDFLAGS:-}"
    $CC --version
  '';


  NIX_LDFLAGS = toString (map (path: "-rpath " + path) (
      map (x: "${pkgs.lib.getLib x}/lib") (
        pkgs.lib.subtractLists [ target_sdk darwinMinVersionHook ] buildInputs)
    ));

  dontPatchELF = true;

  enableParallelBuilding = true;

  hardeningDisable = [ "all" ];

  configureFlags = [
    "--disable-option-checking"
    "--enable-archs=aarch64,x86_64,i386"
    "--disable-tests"
    "--disable-ir50_32"
    "--without-alsa"
    "--without-capi"
    "--without-dbus"
    "--with-inotify"
    "--with-pcap"
    "--without-oss"
    "--without-pulse"
    "--without-udev"
    "--without-v4l2"
    "--without-gsm"
    "--with-mingw"
    "--with-png"
    "--with-sdl"
    "--without-krb5"
    "--with-vulkan"
    "--without-x"
    "--without-gstreamer"
    "--disable-icu"
    "--disable-icuuc"
    "--disable-icuin"
    "--disable-icucommon"
    "--disable-icui18n"
    "--disable-dmsynth"
    "--disable-fluidsynth"
  ];

  meta = {
    description = "ff-wine for macOS";
    homepage = "https://www.winehq.org/";
    license = pkgs.lib.licenses.lgpl21Plus;
    platforms = pkgs.lib.platforms.darwin;
  };
}

