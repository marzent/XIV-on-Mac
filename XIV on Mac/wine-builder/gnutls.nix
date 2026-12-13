{ pkgs, target_sdk, darwinMinVersionHook, addDarwinDepsRecursive, libiconv, gettext }:

let
  doCheck = false;
  libidn2 = pkgs.libidn2.overrideAttrs (oldAttrs: {
    buildInputs = builtins.filter (input: input != pkgs.libiconv) oldAttrs.buildInputs ++ [ libiconv ];
    preConfigure = ''
      export CFLAGS="-O3"
      export CPPFLAGS="-I${libiconv}/include $CPPFLAGS"
      export LDFLAGS="-L${libiconv}/lib -Wl,-rpath,${libiconv}/lib $LDFLAGS"
    '';
  });
in

pkgs.stdenv.mkDerivation rec {
  pname = "gnutls";
  version = "3.8.14";

  src = pkgs.fetchurl {
    url = "mirror://gnupg/gnutls/v${pkgs.lib.versions.majorMinor version}/gnutls-${version}.tar.xz";
    hash = "sha256-fi0lgHH125Ygqn/zQlkzHQBPe+r6PrGFYM+vYKz78Co=";
  };

  outputs = [ "bin" "dev" "out" ];
  outputInfo = "devdoc";
  outputDoc  = "devdoc";

  preConfigure =''
    patchShebangs .
    # Use gnulib's strchrnul replacement: the macOS 15.4 system symbol cannot
    # be called directly while supporting older deployment targets.
    export ac_cv_func_strchrnul=no
    export gl_cv_onwards_func_strchrnul=future
    export CFLAGS="-O3 -Wno-implicit-int"
  '';

  configureFlags = [
    "--disable-dependency-tracking"
    "--enable-fast-install"
    "--disable-libdane"
    "--without-p11-kit"
    # Keep compression libraries directly linked and relocatable instead of
    # using GnuTLS's default dlopen-based soname discovery.
    "--with-zlib=link"
    "--without-brotli"
    "--without-zstd"
    "--disable-doc"
    "--disable-tests"
  ];

  enableParallelBuilding = true;
  hardeningDisable = [ "trivialautovarinit" ];

  dontAddExtraLibs = true;

  buildInputs = [ pkgs.lzo pkgs.lzip pkgs.libtasn1 pkgs.zlib pkgs.gmp pkgs.libunistring gettext libidn2 libiconv ];

  nativeBuildInputs = [ pkgs.perl pkgs.pkg-config pkgs.texinfo ] ++ [ pkgs.autoconf pkgs.automake116x ];

  propagatedBuildInputs = map addDarwinDepsRecursive [ pkgs.nettle ];

  inherit doCheck;

  meta = with pkgs.lib; {
    description = "The GNU Transport Layer Security Library";
    longDescription = ''
      GnuTLS is a project that aims to develop a library which
      provides a secure layer, over a reliable transport
      layer. Currently the GnuTLS library implements the proposed standards by
      the IETF's TLS working group.

      "The TLS protocol provides communications privacy over the
      Internet. The protocol allows client/server applications to
      communicate in a way that is designed to prevent eavesdropping,
      tampering, or message forgery."
    '';
    homepage = "https://gnutls.org/";
    license = licenses.lgpl21Plus;
    maintainers = with maintainers; [ vcunat ];
    platforms = platforms.all;
  };
}
