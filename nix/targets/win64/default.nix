{ pkgs, common, version, src, buildSystem, sourceDateEpoch, detachedSigs }:

let
  pins = import ../../pins.nix;
  mingwTriple = "x86_64-w64-mingw32";

  # Separate clean cross import avoids a splice cycle with pkgsCrossMingw's windows overlay.
  mingwBootSet = import pkgs.path {
    localSystem = buildSystem;
    crossSystem = { config = mingwTriple; libc = "msvcrt"; };
    config.allowUnsupportedSystem = true;
  };

  # Unpatched binutils 2.44 for CRT/winpthreads and NSIS stubs (no unaligned-default patch).
  mingwCrtBinutils = import ../../lib/cross-binutils.nix {
    inherit pkgs;
    pkgsCross = mingwBootSet;
    pin = pins.binutils244;
    patches = [
      ../../patches/binutils-2.41-fix-cross.patch
      ../../patches/binutils-loongson-workaround.patch
      ../../patches/binutils-cross-windres.patch
      ../../patches/binutils-mingw-w64-deterministic.patch
    ];
    compressedDebugSections = "no";
  };

  # Force HAVE_GAS_CFI_DIRECTIVE=1 so gcc emits gas .cfi directives (CIE v1, RA col 32).
  gasCfiPreConfigure = binutils: ''
    export OBJDUMP_FOR_TARGET=${binutils}/bin/${mingwTriple}-objdump
    export gcc_cv_objdump=${binutils}/bin/${mingwTriple}-objdump
    export gcc_cv_as_cfi_directive=yes
    export gcc_cv_as_cfi_advance_working=yes
    export gcc_cv_as_cfi_personality_directive=yes
    export gcc_cv_as_cfi_sections_directive=yes
  '';

  # Swap gcc 14.3.0 source into stdenvNoLibc's unwrapped cc via overrideAttrs so the
  # bootstrap binutils-wrapper/headers stay untouched (avoiding a broken mingw bash build).
  mingwCc14Unwrapped = mingwBootSet.stdenvNoLibc.cc.cc.overrideAttrs (old: {
    inherit (mingwBootSet.buildPackages.gcc14.cc) version src patches;
    postPatch = builtins.replaceStrings [ "15.2.0" ] [ "14.3.0" ] (old.postPatch or "");
    configureFlags = (old.configureFlags or [ ]) ++ [
      "--with-as=${mingwCrtBinutils}/bin/${mingwTriple}-as"
      "--with-ld=${mingwCrtBinutils}/bin/${mingwTriple}-ld"
    ];
    preConfigure = (old.preConfigure or "") + gasCfiPreConfigure mingwCrtBinutils;
  });

  stripMingwFpFlags = common.stripWrapperFlags {
    flags = [ "-fno-omit-frame-pointer" "-mno-omit-leaf-frame-pointer" ];
    quiet = true;
  };

  mingwCrtStdenv =
    let
      crtBintools = mingwBootSet.stdenvNoLibc.cc.bintools.override {
        bintools = mingwCrtBinutils;
      };
      crtCc = stripMingwFpFlags (mingwBootSet.stdenvNoLibc.cc.override {
        cc = mingwCc14Unwrapped;
        bintools = crtBintools;
      });
    in mingwBootSet.overrideCC mingwBootSet.stdenvNoLibc crtCc;

  mingwPthreadsStdenv =
    let
      bootCrt = mingwBootSet.windows.mingw_w64;
      crtBintools = mingwBootSet.stdenvNoLibc.cc.bintools.override {
        bintools = mingwCrtBinutils;
        libc = bootCrt;
      };
      crtCc = stripMingwFpFlags (mingwBootSet.stdenvNoLibc.cc.override {
        cc = mingwCc14Unwrapped;
        bintools = crtBintools;
        libc = bootCrt;
        noLibc = false;
      });
    in mingwBootSet.overrideCC mingwBootSet.stdenvNoLibc crtCc;

  mingwCrtDbgFlags =
    " -fdebug-prefix-map=/build/mingw-w64-v13.0.0=/tmp/guix-build-mingw-w64-x86_64-winpthreads-13.0.0.drv-0/mingw-w64-v13.0.0"
    + " -ffile-prefix-map=${mingwCc14Unwrapped}/lib/gcc/${mingwTriple}/14.3.0/include=/usr/lib/gcc/${mingwTriple}/14.3.0/include";

  # Search in-source split header subdirs first so .debug_line matches Guix's CROSS_C_INCLUDE_PATH.
  mingwCrtHeaderInc =
    let base = "/build/mingw-w64-v13.0.0/mingw-w64-headers"; in
    " -isystem ${base}"
    + " -isystem ${base}/include"
    + " -isystem ${base}/crt"
    + " -isystem ${base}/defaults/include"
    + " -isystem ${base}/direct-x/include";

  mkMingwRuntime = stdenv: drv:
    (drv.override { inherit stdenv; }).overrideAttrs (o: {
      hardeningDisable = (o.hardeningDisable or [ ]) ++ common.guixHardeningDisable ++ [ "format" ];
      dontStrip = true;
      separateDebugInfo = false;
      # Stop autoconf 2.72's AC_PROG_CC from appending -std=gnu23 into DW_AT_producer.
      configureFlags = (o.configureFlags or [ ]) ++ [ "ac_cv_prog_cc_c23=no" ];
      preConfigure = (o.preConfigure or "") + common.stripRandomSeed;
      env = (o.env or { }) // {
        NIX_CFLAGS_COMPILE = (o.env.NIX_CFLAGS_COMPILE or "") + mingwCrtDbgFlags + mingwCrtHeaderInc;
      };
    });

  pkgsCrossMingw = import pkgs.path {
    localSystem = buildSystem;
    crossSystem = { config = mingwTriple; libc = "msvcrt"; };
    config.allowUnsupportedSystem = true;
    overlays = [
      (_: prev: {
        windows = prev.windows.overrideScope (_: wprev: {
          mingw_w64 = mkMingwRuntime mingwCrtStdenv wprev.mingw_w64;
          pthreads = mkMingwRuntime mingwPthreadsStdenv wprev.pthreads;
        });
      })
    ];
  };

  mingwCrt = pkgsCrossMingw.windows.mingw_w64;

  # Merge winpthreads into libcCross (pthreads first so its real pthread_time.h
  # overrides the CRT's dummy header) without adding target headers to depsTargetTarget.
  mingwLibc = pkgs.symlinkJoin {
    name = "mingw-w64-crt-with-winpthreads-13.0.0";
    paths = [
      pkgsCrossMingw.windows.pthreads
      mingwCrt
      mingwCrt.dev
    ];
  };

  # PE debug sections must stay uncompressed so COMDAT section names match their symbols.
  mingwBinutils = import ../../lib/cross-binutils.nix {
    inherit pkgs;
    pkgsCross = pkgsCrossMingw;
    patches = [ ../../patches/binutils-unaligned-default.patch ];
    compressedDebugSections = "no";
  };
  mingwBintools = pkgsCrossMingw.stdenv.cc.bintools.override {
    bintools = mingwBinutils;
    libc = mingwLibc;
  };

  mingwGuixGcc = pkgsCrossMingw.stdenv.cc.override {
    bintools = mingwBintools;
    libc = mingwLibc;
    cc = (pkgsCrossMingw.buildPackages.gcc14.cc.override {
      libcCross = mingwLibc;
      threadsCross = { model = "posix"; package = null; };
    }).overrideAttrs (old: {
      # Filter --enable-default-pie: flag_pie=2 perturbs var-tracking loclists on mingw.
      configureFlags = (builtins.filter (f: f != "--enable-default-pie")
        (old.configureFlags or [ ])) ++ [
        "--enable-default-ssp=yes"
        "--enable-gprofng=no"
        "--enable-host-bind-now=yes"
        "--disable-gcov"
        "--disable-libgomp"
        "--disable-libsanitizer"
        "--disable-lto"
        "--disable-nls"
        "--with-as=${mingwBinutils}/bin/${mingwTriple}-as"
        "--with-ld=${mingwBinutils}/bin/${mingwTriple}-ld"
      ];
      patches = (old.patches or [ ]) ++ [
        ../../patches/gcc-ssa-generation.patch
        ../../patches/gcc-debug-canon-prefix-map.patch
      ];
      dontStrip = true;
      preConfigure = (old.preConfigure or "") + gasCfiPreConfigure mingwBinutils;
      preBuild = (old.preBuild or "") + ''
        EXTRA_SANS_O2="''${EXTRA_FLAGS_FOR_TARGET/-O2 /}"
        GUIXMAPS="-fdebug-prefix-map=/build/build=/tmp/guix-build-gcc-cross-${mingwTriple}-14.3.0.drv-0/build -ffile-prefix-map=${mingwLibc}/include=/usr/include"
        makeFlagsArray+=(
          "CFLAGS_FOR_TARGET=$EXTRA_FLAGS_FOR_TARGET $EXTRA_LDFLAGS_FOR_TARGET $GUIXMAPS -g"
          "CXXFLAGS_FOR_TARGET=$EXTRA_FLAGS_FOR_TARGET $EXTRA_LDFLAGS_FOR_TARGET $GUIXMAPS"
          "FLAGS_FOR_TARGET=$EXTRA_SANS_O2 $EXTRA_LDFLAGS_FOR_TARGET $GUIXMAPS"
        )
      '';
      postFixup = (old.postFixup or "") + ''
        find $out \( -name 'libstdc++*.a' -o -name 'libsupc++*.a' -o -name 'libssp*.a' \) | while read -r f; do
          ${mingwBinutils}/bin/${mingwTriple}-objcopy \
            --enable-deterministic-archives --strip-debug "$f"
        done
      '';
    });
  };
  mingwCrossInputs = [ mingwGuixGcc mingwGuixGcc.bintools ];

  mingwGuixGccNoFp = common.stripWrapperFlags {
    flags = [ "-fno-omit-frame-pointer" "-mno-omit-leaf-frame-pointer" ];
  } mingwGuixGcc;
  mingwCrossInputsNoFp = [ mingwGuixGccNoFp mingwGuixGccNoFp.bintools ];

  # NSIS stubs use Guix's plain win32-threads gcc-14 + binutils 2.44 + msvcrt CRT.
  nsisBintools = pkgsCrossMingw.stdenv.cc.bintools.override {
    bintools = mingwCrtBinutils;
    libc = mingwCrt;
  };
  nsisGcc14 = stripMingwFpFlags (pkgsCrossMingw.stdenv.cc.override {
    bintools = nsisBintools;
    libc = mingwCrt;
    cc = (pkgsCrossMingw.buildPackages.gcc14.cc.override {
      libcCross = mingwCrt;
      threadsCross = { model = "win32"; package = null; };
    }).overrideAttrs (old: {
      # Filter --enable-default-pie so ld doesn't emit .edata/.reloc in NSIS stubs.
      configureFlags = (builtins.filter (f: f != "--enable-default-pie") (old.configureFlags or [ ])) ++ [
        "--with-as=${mingwCrtBinutils}/bin/${mingwTriple}-as"
        "--with-ld=${mingwCrtBinutils}/bin/${mingwTriple}-ld"
      ];
    });
  });

  nsis = pkgs.callPackage ./nsis.nix {
    inherit common;
    nsisCC = nsisGcc14;
    mingwInclude = "${mingwCrt.dev}/include";
    mingwLib = "${mingwCrt}/lib";
    hostTriple = mingwTriple;
  };

  dependsNoQtMingw = pkgs.callPackage ../../lib/depends.nix {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    hostTriple = mingwTriple;
    buildQt = false;
    crossInputs = mingwCrossInputs;
  };
  dependsMingw = pkgs.callPackage ../../lib/depends.nix {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    hostTriple = mingwTriple;
    buildQt = true;
    crossInputs = mingwCrossInputs;
  };

  mingwReleaseArgs = {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    crossInputs = mingwCrossInputsNoFp;
    guixGcc = mingwGuixGcc.cc;
    # gcc realpaths symlinkJoin headers to their component outputs.
    extraPrefixMaps = [
      "${mingwCrt.dev}/include=/usr/include"
      "${pkgsCrossMingw.windows.pthreads}/include=/usr/include"
    ];
    canonDepends = true;
    hostTriple = mingwTriple;
  };
  bitcoindMingwNoGui = pkgs.callPackage ../../lib/release-cross.nix (mingwReleaseArgs // {
    pname = "bitcoind-win64-nogui";
    depends = dependsNoQtMingw;
  });
  bitcoindMingwGui = pkgs.callPackage ../../lib/release-cross.nix (mingwReleaseArgs // {
    pname = "bitcoind-win64-gui";
    depends = dependsMingw;
    guiOnly = true;
  });

  packagedMingw = pkgs.callPackage ../../lib/package.nix {
    inherit version src sourceDateEpoch nsis;
    hostTriple = mingwTriple;
    noGui = bitcoindMingwNoGui;
    gui = bitcoindMingwGui;
    crossInputs = mingwCrossInputsNoFp;
    pname = "bitcoin-win64-packaged";
  };
  bitcoindMingw = packagedMingw.installed;

  osslsigncode214 = pkgs.osslsigncode.overrideAttrs (_: {
    inherit (pins.osslsigncode) version;
    src = pkgs.fetchFromGitHub { inherit (pins.osslsigncode) owner repo rev hash; };
    doCheck = false;
  });

  signedMingw = pkgs.callPackage ./signed.nix {
    inherit version sourceDateEpoch detachedSigs;
    osslsigncode = osslsigncode214;
    codesigningTarball = "${packagedMingw}/bitcoin-${version}-win64-codesigning.tar.gz";
  };
in {
  depends = dependsMingw;
  dependsNoQt = dependsNoQtMingw;
  bitcoindNoGui = bitcoindMingwNoGui;
  bitcoindGui = bitcoindMingwGui;
  bitcoind = bitcoindMingw;
  packaged = packagedMingw;
  toolchain = {
    gcc = mingwGuixGcc;
    gccNoFp = mingwGuixGccNoFp;
    binutils = mingwBinutils;
    crt = mingwCrt;
    crtStdenv = mingwCrtStdenv;
    inherit nsisGcc14 nsis;
    osslsigncode = osslsigncode214;
  };
} // pkgs.lib.optionalAttrs (detachedSigs != null) {
  signed = signedMingw;
}
