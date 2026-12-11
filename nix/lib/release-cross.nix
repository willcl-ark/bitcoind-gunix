# Cross-build one pass of a Bitcoin Core Linux or win64 release.
# guiOnly = false mirrors build_linux.sh / build_win.sh (non-GUI binaries);
# guiOnly = true mirrors build_linux_gui.sh / build_win_gui.sh (GUI binaries only).
{ lib
, gcc14Stdenv
, pkg-config
, cmake
, util-linux
, python3
, version
, src
, depends
, crossInputs
, guixGcc
, extraPrefixMaps ? [ ]
, hostTriple
, extraCXXFLAGS ? ""
, debugCanonMap ? false
, canonDepends ? false
, distsrcChroot ? false
, guiOnly ? false
, fatalLinkWarnings ? true
, pname
, common
}:

let
  isMingw = lib.hasInfix "mingw" hostTriple;
  distsrc = "/distsrc-base/distsrc-${version}-${hostTriple}";

  cflags = "-O2 -g"
    + lib.optionalString isMingw " -fno-ident"
    + lib.optionalString (!canonDepends)
        " -ffile-prefix-map=${depends}=/bitcoin/depends/${hostTriple}"
    + " -ffile-prefix-map=${guixGcc}/include/c++/14.3.0=/usr/include/c++"
    + " -ffile-prefix-map=${guixGcc}/${hostTriple}/sys-include=/usr/include"
    + " -ffile-prefix-map=${guixGcc}/lib/gcc=/usr/lib/gcc"
    + lib.concatMapStrings (m: " -ffile-prefix-map=${m}") extraPrefixMaps
    + (if debugCanonMap || distsrcChroot
       then " -fdebug-prefix-map=${distsrc}/src=."
       else " -fdebug-prefix-map=/build/bitcoin-${version}=${distsrc}"
          + " -fdebug-prefix-map=/build/bitcoin-${version}/src=.");

  # Rewrites routed through NIX_DEBUG_CANON_PREFIX_MAP are malloc'd rather than
  # GGC-allocated, preventing argv prefix-map rewrites from perturbing var-tracking.
  canonPairs =
    lib.optional (debugCanonMap && !distsrcChroot) "/build/bitcoin-${version}=${distsrc}"
    ++ lib.optional canonDepends "${depends}=/bitcoin/depends/${hostTriple}";

  ldflagsAfter = " -Wl,-O2"
    + lib.optionalString fatalLinkWarnings " -Wl,--fatal-warnings"
    + " -static-libstdc++ -static-libgcc";

  guiComponents = if isMingw then [ "bitcoin-qt" ] else [ "bitcoin-gui" "bitcoin-qt" ];
in
gcc14Stdenv.mkDerivation ({
  inherit pname src;
  name = pname;

  # GUI pass configures with -Werror=dev, which fails if Python is absent.
  nativeBuildInputs = [ pkg-config cmake ]
    ++ lib.optional guiOnly python3
    ++ lib.optional distsrcChroot util-linux
    ++ crossInputs;

  cmakeBuildDir = "build";
  # Match Bitcoin Core's default RelWithDebInfo (nixpkgs' cmake hook forces Release).
  cmakeBuildType = "RelWithDebInfo";
  cmakeFlags = [
    "--toolchain=${depends}/toolchain.cmake"
    "-DBUILD_BENCH=OFF"
    "-DBUILD_FUZZ_BINARY=OFF"
    "-DBUILD_GUI_TESTS=OFF"
    "-DREDUCE_EXPORTS=ON"
    "-DWITH_CCACHE=OFF"
  ] ++ lib.optional (!isMingw) "-DCMAKE_SKIP_RPATH=TRUE"
    ++ (if guiOnly then [
    "-DBUILD_BITCOIN_BIN=OFF"
    "-DBUILD_CLI=OFF"
    "-DBUILD_DAEMON=OFF"
    "-DBUILD_TESTS=OFF"
    "-DBUILD_TX=OFF"
    "-DBUILD_UTIL=OFF"
    "-DBUILD_WALLET_TOOL=OFF"
    "-Werror=dev"
  ] else [
    "-DBUILD_GUI=OFF"
  ]);

  preConfigure = ''
    export CC=${hostTriple}-gcc
    export CXX=${hostTriple}-g++
    ${common.stripRandomSeed}

    mkdir -p depends "$NIX_BUILD_TOP/bitcoin/depends"
    ln -s ${depends} depends/${hostTriple}
    # mpgen bakes /build/bitcoin/depends/${hostTriple}/native as its capnp_PREFIX.
    ln -sfn ${depends} "$NIX_BUILD_TOP/bitcoin/depends/${hostTriple}"
  '' + lib.optionalString (!isMingw) ''
    # Query the ELF dynamic linker path from upstream's setup.sh.
    dynamic_linker=$(
      set -e
      upstream_setup=$PWD/contrib/guix/libexec/setup.sh
      tmp=$(mktemp -d)
      cd "$tmp"
      export HOST=${hostTriple}
      export DISTNAME=bitcoin-${version}
      export JOBS=1
      export DISTSRC=$tmp
      export OUTDIR=$tmp/output
      export DIST_ARCHIVE_BASE=$tmp/dist-archive
      mkdir -p "$DIST_ARCHIVE_BASE"
      : > "$DIST_ARCHIVE_BASE/$DISTNAME.tar.gz"
      bash ${./guix-setup.sh} "$upstream_setup" ./setup.sh
      source ./setup.sh > /dev/null
      glibc_dynamic_linker ${hostTriple}
    )
    [ -n "$dynamic_linker" ] || {
      echo "setup.sh's glibc_dynamic_linker has no entry for ${hostTriple}"; exit 1; }

    cmakeFlagsArray+=(
      "-DCMAKE_EXE_LINKER_FLAGS=-Wl,--as-needed -Wl,--dynamic-linker=$dynamic_linker${ldflagsAfter}"
    )
  '';

  env = {
    CFLAGS = cflags;
    CXXFLAGS = cflags + lib.optionalString (extraCXXFLAGS != "") " ${extraCXXFLAGS}";
    NIX_DONT_SET_RPATH = "1";
    NIX_NO_SELF_RPATH = "1";
  } // lib.optionalAttrs isMingw {
    LDFLAGS = "-Wl,--no-insert-timestamp -Wl,--fatal-warnings";
  } // lib.optionalAttrs (canonPairs != [ ]) {
    NIX_DEBUG_CANON_PREFIX_MAP = lib.concatStringsSep ":" canonPairs;
  };

  hardeningDisable = common.guixHardeningDisable;
  dontStrip = true;
  dontGzipMan = true;
  doCheck = false;
  enableParallelBuilding = true;
} // lib.optionalAttrs distsrcChroot {
  # Compile at Guix's literal DISTSRC so gcc's parsed paths match upstream.
  # NIX_ENFORCE_PURITY=0 prevents cc-wrapper from dropping -I paths under /distsrc-base;
  # stripRandomSeed must run again after re-sourcing $stdenv/setup inside the chroot.
  postPatch = ''
    if [ -z "''${IN_DISTSRC_CHROOT:-}" ]; then
      cat > "$NIX_BUILD_TOP/inner-build.sh" <<'INNEREOF'
    set -e
    export IN_DISTSRC_CHROOT=1
    export NIX_ENFORCE_PURITY=0
    . "$stdenv/setup"
    ${common.stripRandomSeed}
    cd "${distsrc}"
    phases="configurePhase buildPhase installPhase fixupPhase" genericBuild
    INNEREOF
      ${common.mkChrootScript {
        inherit distsrc;
        srcBindExpr = ''"$PWD"'';
        innerScript = "$NIX_BUILD_TOP/inner-build.sh";
      }}
      exec unshare --user --map-root-user --mount "$bash_bin" "$NIX_BUILD_TOP/enter-chroot.sh"
    fi
  '';
} // lib.optionalAttrs guiOnly {
  buildFlags = guiComponents;
  installPhase = ''
    runHook preInstall
    ${lib.concatMapStringsSep "\n    " (c: "cmake --install . --component ${c}") guiComponents}
    runHook postInstall
  '';
})
