{ pkgs, common, version, src, buildSystem, sourceDateEpoch }:

{ triple
, pnameSuffix
, nixpkgsPath ? pkgs.path
, pkgsCrossOverlays ? [ ]
, glibcPatches ? [ ]
, glibcConfigureFlags ? [ ]
# Remove extra sections from glibc shared objects whose BFD section ids shift
# ld's long-branch / Cortex-A8 stub ordering on ppc64 and armhf.
, glibcStripSharedSections ? [ ]
, glibcStripSharedFiles ? null
, gccFilterFlags ? [ ]
, gccArchFlags ? [ ]
, gccConfigureFlags ? [ ]
, gccExtraPatches ? [ ]
, gccNativeInputs ? [ ]
, gccTargetExtraFlags ? ""
, stripTargetExtraFlags ? [ ]
, stripCcWrapperFlags ? [ "-fno-omit-frame-pointer" ]
, debugCanonMap ? true
, canonDepends ? true
, distsrcChroot ? false
, extraCXXFLAGS ? ""
, fatalLinkWarnings ? true
}:
let
  inherit (pkgs) lib;
  pins = import ../pins.nix;

  pkgsCross = import nixpkgsPath {
    localSystem = buildSystem;
    crossSystem = { config = triple; };
    overlays = pkgsCrossOverlays;
    # Vendor-less Guix triples (e.g. arm-linux-gnueabihf) parse to generic CPUs
    # not enumerated in nixpkgs meta.platforms.
    config.allowUnsupportedSystem = true;
  };

  linuxHeaders61 = import ./linux-headers.nix { inherit pkgs pkgsCross; };
  crossBinutils = import ./cross-binutils.nix { inherit pkgs pkgsCross; };

  # Default-PIE bootstrap cross gcc14 for building glibc 2.31 without explicit
  # -fpie or frame-pointer flags leaking into glibc's DW_AT_producer.
  gcc14NoFpCC = pkgsCross.buildPackages.gcc14.cc.overrideAttrs (o: {
    configureFlags =
      (builtins.filter (f: !(builtins.elem f gccFilterFlags)) (o.configureFlags or [ ]))
      ++ [
        "--enable-default-pie=yes"
        "--with-as=${crossBinutils}/bin/${triple}-as"
        "--with-ld=${crossBinutils}/bin/${triple}-ld"
      ]
      ++ gccArchFlags;
  });
  gcc14NoFp = common.stripWrapperFlags {
    flags = stripCcWrapperFlags;
  } (pkgsCross.buildPackages.gcc14.override { cc = gcc14NoFpCC; });

  crossGlibc231 = (pkgsCross.glibc.override {
    stdenv = pkgsCross.gcc14Stdenv;
    linuxHeaders = linuxHeaders61;
  }).overrideAttrs (old: {
    version = pins.glibc.version;
    src = pkgs.fetchgit {
      name = "glibc-${pins.glibc.version}";
      inherit (pins.glibc) url rev hash;
    };
    patches = glibcPatches;
    configureFlags =
      (builtins.filter
        (f: !(lib.hasPrefix "--enable-kernel" f
          || f == "--enable-stack-protector=strong"
          || f == "--enable-cet=permissive"
          || f == "--enable-fortify-source"))
        (old.configureFlags or [ ]))
      ++ [
        "--enable-stack-protector=all"
        "--enable-bind-now"
        "--disable-werror"
        "--disable-timezone-tools"
        "--disable-profile"
        "--enable-kernel=3.17.0"
        "--disable-static-pie"
      ]
      ++ glibcConfigureFlags;
    env = (old.env or { }) // {
      NIX_CFLAGS_COMPILE = "-fdebug-prefix-map=/build/glibc-2.31=/tmp/guix-build-glibc-cross-${triple}-2.31.drv-0/source"
        + " -ffile-prefix-map=${gcc14NoFpCC}/lib/gcc=/usr/lib/gcc"
        + " -ffile-prefix-map=${linuxHeaders61}/include=/usr/include";
      libc_cv_cxx_link_ok = "no";
    };
    separateDebugInfo = false;
    dontStrip = true;
    preConfigure = (old.preConfigure or "") + ''
      export CC=${gcc14NoFp}/bin/${triple}-gcc
      ${common.stripRandomSeed}
    '';
    makeFlags = (old.makeFlags or [ ]) ++ [
      "CC=${gcc14NoFp}/bin/${triple}-gcc"
      # Target objdump so gnu/stubs-*.h records __stub_* macros instead of coming out empty.
      "OBJDUMP=${crossBinutils}/bin/${triple}-objdump"
    ];
    # Disable "pic" so wrapper -fPIC doesn't break glibc's default-PIE conftest.
    hardeningDisable = common.guixHardeningDisable ++ [ "pic" ];
    postPatch = ''
      sed -i 's/ot \$/ot:\n\ttouch $@\n$/' manual/Makefile
      echo "LDFLAGS-nscd += -static-libgcc" >> nscd/Makefile
    '';
    postInstall = ''
      moveToOutput bin/getent $getent
      test -f $out/etc/ld.so.cache && rm $out/etc/ld.so.cache
      if test -n "$linuxHeaders"; then
          (cd $dev/include && \
           ln -sv $(ls -d $linuxHeaders/include/* | grep -v scsi\$) .)
      fi
      if test -n "$is64bit"; then
          ln -s lib $out/lib64
      fi
      rm -rf $out/var $bin/bin/sln
      ln -sf $out/lib/libpthread.so.0 $out/lib/libpthread.so
      ln -sf $out/lib/librt.so.1 $out/lib/librt.so
      ln -sf $out/lib/libdl.so.2 $out/lib/libdl.so
      test -f $out/lib/libutil.so.1 && ln -sf $out/lib/libutil.so.1 $out/lib/libutil.so
      touch $out/lib/libpthread.a
      # Keep static libs in $out/lib alongside shared libs (needed by Qt's -static probes).
      mkdir -p $static/lib
      cp $bin/bin/getconf $bin/bin/getconf_
      mv $bin/bin/getconf_ $bin/bin/getconf
    '' + lib.optionalString (glibcStripSharedSections != [ ]) ''
      for f in ${if glibcStripSharedFiles == null then "$out/lib/*.so*" else lib.concatMapStringsSep " " (n: "$(readlink -f $out/lib/${n})") glibcStripSharedFiles}; do
        [ -L "$f" ] && continue
        head -c4 "$f" | grep -q ELF || continue
        ${crossBinutils}/bin/${triple}-objcopy ${lib.concatMapStringsSep " " (s: "--remove-section=${s}") glibcStripSharedSections} "$f"
      done
    '';
  });

  crossBintools = pkgsCross.stdenv.cc.bintools.override {
    bintools = crossBinutils;
    libc = crossGlibc231;
  };

  targetExtra = lib.optionalString (gccTargetExtraFlags != "") " ${gccTargetExtraFlags}";

  crossGuixGcc = pkgsCross.stdenv.cc.override {
    bintools = crossBintools;
    libc = crossGlibc231;
    cc = (pkgsCross.buildPackages.gcc14.cc.override {
      libcCross = crossGlibc231;
    }).overrideAttrs (old: {
      configureFlags =
        (builtins.filter (f: !(builtins.elem f gccFilterFlags)) (old.configureFlags or [ ]))
        ++ [
          "--enable-default-pie=yes"
          "--enable-default-ssp=yes"
          "--enable-initfini-array=yes"
          "--enable-host-bind-now=yes"
          "--enable-gprofng=no"
          "--disable-gcov"
          "--disable-libgomp"
          "--disable-libquadmath"
          "--disable-libsanitizer"
          "--disable-lto"
          "--disable-nls"
          "--disable-tm-clone-registry"
          "--with-as=${crossBinutils}/bin/${triple}-as"
          "--with-ld=${crossBinutils}/bin/${triple}-ld"
        ]
        ++ gccArchFlags
        ++ gccConfigureFlags;
      patches = (old.patches or [ ]) ++ [
        ../patches/gcc-ssa-generation.patch
        ../patches/gcc-debug-canon-prefix-map.patch
      ] ++ gccExtraPatches;
      nativeBuildInputs = gccNativeInputs ++ (old.nativeBuildInputs or [ ]);
      # Match Guix's libgcc DW_AT_producer (-g 3x, -O2 3x) and comp_dir; keep libstdc++ debug-less.
      preBuild = (old.preBuild or "") + ''
        ${lib.concatMapStringsSep "\n" (f: ''EXTRA_FLAGS_FOR_TARGET="''${EXTRA_FLAGS_FOR_TARGET/${f}/}"'') stripTargetExtraFlags}
        EXTRA_SANS_O2="''${EXTRA_FLAGS_FOR_TARGET/-O2 /}"
        GUIXMAPS="-fdebug-prefix-map=/build/build=/tmp/guix-build-gcc-cross-${triple}-14.3.0.drv-0/build -ffile-prefix-map=${lib.getDev crossGlibc231}/include=/usr/include -ffile-prefix-map=${linuxHeaders61}/include=/usr/include"
        makeFlagsArray+=(
          "CFLAGS_FOR_TARGET=$EXTRA_FLAGS_FOR_TARGET $EXTRA_LDFLAGS_FOR_TARGET${targetExtra} $GUIXMAPS -g"
          "CXXFLAGS_FOR_TARGET=$EXTRA_FLAGS_FOR_TARGET $EXTRA_LDFLAGS_FOR_TARGET${targetExtra} $GUIXMAPS"
          "FLAGS_FOR_TARGET=$EXTRA_SANS_O2 $EXTRA_LDFLAGS_FOR_TARGET${targetExtra} $GUIXMAPS"
        )
      '';
      dontStrip = true;
      # Keep libgcc debug CUs (shipped in .dbg), strip libstdc++/libsupc++.
      postFixup = (old.postFixup or "") + ''
        find $out -name 'libstdc++*.a' -o -name 'libsupc++*.a' | while read -r f; do
          ${crossBinutils}/bin/${triple}-objcopy \
            --enable-deterministic-archives --strip-debug "$f"
        done
      '';
    });
  };

  crossInputs = [ crossGuixGcc crossGuixGcc.bintools ];

  crossGuixGccNoFp = common.stripWrapperFlags {
    flags = stripCcWrapperFlags;
  } crossGuixGcc;
  crossInputsNoFp = [ crossGuixGccNoFp crossGuixGccNoFp.bintools ];

  dependsNoQt = pkgs.callPackage ./depends.nix {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    hostTriple = triple;
    buildQt = false;
    inherit crossInputs;
  };
  depends = pkgs.callPackage ./depends.nix {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    hostTriple = triple;
    buildQt = true;
    inherit crossInputs;
  };
  releaseArgs = {
    inherit common version src;
    inherit (pkgs) gcc14Stdenv;
    inherit extraCXXFLAGS debugCanonMap canonDepends distsrcChroot fatalLinkWarnings;
    hostTriple = triple;
    crossInputs = crossInputsNoFp;
    guixGcc = crossGuixGcc.cc;
    extraPrefixMaps = [ "${linuxHeaders61}/include=/usr/include" ];
  };
  bitcoindNoGui = pkgs.callPackage ./release-cross.nix (releaseArgs // {
    pname = "bitcoind-${pnameSuffix}-nogui";
    depends = dependsNoQt;
  });
  bitcoindGui = pkgs.callPackage ./release-cross.nix (releaseArgs // {
    pname = "bitcoind-${pnameSuffix}-gui";
    inherit depends;
    guiOnly = true;
  });
  packaged = pkgs.callPackage ./package.nix {
    inherit version src sourceDateEpoch;
    hostTriple = triple;
    noGui = bitcoindNoGui;
    gui = bitcoindGui;
    crossInputs = crossInputsNoFp;
    pname = "bitcoin-${pnameSuffix}-packaged";
  };
in {
  inherit depends dependsNoQt bitcoindNoGui bitcoindGui packaged;
  bitcoind = packaged.installed;
  toolchain = {
    glibc = crossGlibc231;
    gcc = crossGuixGcc;
    gccNoFp = crossGuixGccNoFp;
    binutils = crossBinutils;
    linuxHeaders = linuxHeaders61;
  };
}
