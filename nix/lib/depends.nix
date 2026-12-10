# Build Bitcoin Core's depends tree as per-package Nix cache derivations, then
# assemble the NO_QT and full prefixes from those cached tarballs.
# Returns { packages, noQt, full } so NO_QT and GUI passes share all non-Qt
# package derivations in /nix/store.
{ lib
, gcc14Stdenv
, fetchurl
, pkg-config
, python3
, libtool
, autoconf
, automake
, cmake
, which
, bison
, flex
, gperf
, version
, dependsSrc
, hostTriple
, crossInputs
, darwinSdk ? null
, runCommand
, writeShellScript
, llvmPackages_19
, common
}:

let
  dependsDir = "bitcoin-${version}/depends";
  isDarwin = lib.hasInfix "-apple-darwin" hostTriple;
  isMingw = lib.hasInfix "mingw" hostTriple;
  isLinux = !isDarwin && !isMingw;

  # Darwin native_* tools must use clang+libc++ (matching Guix's llvm_toolchain):
  # native_qt's rcc sorts colliding qt_hash entries with std::sort, where libc++
  # and libstdc++ break ties differently.
  inherit (llvmPackages_19) libcxxClang;
  libcxxLib = "${llvmPackages_19.libcxx}/lib";
  darwinBuildCC = writeShellScript "build-clang" ''
    exec ${libcxxClang}/bin/clang "$@"
  '';
  darwinBuildCXX = writeShellScript "build-clang++" ''
    exec ${libcxxClang}/bin/clang++ -stdlib=libc++ -L${libcxxLib} -Wl,-rpath,${libcxxLib} "$@"
  '';

  # Mingw native_* tools need LIBRARY_PATH pointing at a combined gcc+glibc lib dir.
  nativeLibraryPathDir = runCommand "guix-gcc-toolchain-lib-union-full" { } ''
    mkdir -p $out/lib
    for f in ${gcc14Stdenv.cc.cc.lib}/lib/*; do
      ln -sfn "$f" "$out/lib/$(basename "$f")"
    done
    for f in ${gcc14Stdenv.cc.libc}/lib/*; do
      ln -sfn "$f" "$out/lib/$(basename "$f")"
    done
  '';

  mkFetchSource = { urlPrefix, file, sha256, downloadFile ? file }:
    fetchurl {
      urls = [
        "${urlPrefix}/${downloadFile}"
        "https://bitcoincore.org/depends-sources/${downloadFile}"
      ];
      inherit sha256;
    };

  inherit (import ../release.nix) dependsSources;

  stageSources = sourceKeys:
    lib.concatMapStringsSep "\n" (key:
      let value = dependsSources.${key}; in
      "cp ${mkFetchSource value} ${dependsDir}/sources/${value.file}"
    ) sourceKeys;

  qtSourceKeys = [
    "qtbase"
    "qttranslations"
    "qttools"
    "qt-top-cmakelists"
    "qt-top-ecmoptionaladdsubdirectory"
    "qt-top-qttoplevelhelpers"
  ];

  packageSourceKeys = {
    capnp = [ "capnp" ];
    native_capnp = [ "capnp" ];
    native_libmultiprocess = [ ];
    native_qt = qtSourceKeys;
    qt = qtSourceKeys;
  };

  linuxQtPackages = [
    "qt" "qrencode" "expat" "libxcb" "xcb_proto" "libXau" "xproto"
    "freetype" "fontconfig" "libxkbcommon"
    "libxcb_util" "libxcb_util_cursor" "libxcb_util_render"
    "libxcb_util_keysyms" "libxcb_util_image" "libxcb_util_wm"
  ];

  qtPackages = (if isLinux then linuxQtPackages else [ "qt" "qrencode" ]) ++ [ "native_qt" ];

  noQtPackages = [ "boost" "sqlite" "zeromq" ]
    ++ lib.optionals isLinux [ "systemtap" ]
    ++ lib.optionals (!isMingw) [ "capnp" "native_capnp" "native_libmultiprocess" ];

  allPackages = noQtPackages ++ qtPackages;

  packageDependencies = {
    fontconfig = [ "freetype" "expat" ];
    libXau = [ "xproto" ];
    libxcb = [ "xcb_proto" "libXau" ];
    libxcb_util = [ "libxcb" ];
    libxcb_util_cursor = [ "libxcb" "libxcb_util_render" "libxcb_util_image" ];
    libxcb_util_image = [ "libxcb" "libxcb_util" ];
    libxcb_util_keysyms = [ "libxcb" "xproto" ];
    libxcb_util_render = [ "libxcb" ];
    libxcb_util_wm = [ "libxcb" ];
    libxkbcommon = [ "libxcb" ];
    native_libmultiprocess = [ "native_capnp" ];
    qt = [ "native_qt" ] ++ lib.optionals isLinux [
      "freetype" "fontconfig" "libxcb" "libxkbcommon"
      "libxcb_util" "libxcb_util_cursor" "libxcb_util_render"
      "libxcb_util_keysyms" "libxcb_util_image" "libxcb_util_wm"
    ];
  };

  packageClosure = package:
    lib.unique (lib.concatMap
      (dep: [ dep ] ++ packageClosure dep)
      (packageDependencies.${package} or [ ]));

  baseMakeFlags = [ "HOST=${hostTriple}" ]
    ++ lib.optionals isDarwin [
      "SDK_PATH=${darwinSdk}"
      "build_CC=${darwinBuildCC}"
      "build_CXX=${darwinBuildCXX}"
    ];

  seedCacheCommands = cacheDrvs:
    lib.concatMapStringsSep "\n" (cacheDrv: ''
      cp -Rsn --no-preserve=mode \
        ${cacheDrv}/.depends-cache/${hostTriple}/. \
        "$cache_dir/${hostTriple}/"
    '') cacheDrvs;

  commonAttrs = sourceKeys: {
    unpackPhase = ''
      runHook preUnpack
      cp -a ${dependsSrc}/bitcoin-${version} .
      chmod -R u+w bitcoin-${version}
      runHook postUnpack
    '';

    postUnpack = ''
      mkdir -p ${dependsDir}/sources
      ${stageSources sourceKeys}

      # Disable libzmq TIPC and force 64-byte cacheline size (host getconf varies in sandbox).
      cp ${../patches/zeromq-disable-tipc.patch} \
        ${dependsDir}/patches/zeromq/zeromq-disable-tipc.patch
      sed -i 's|^  patch -p1 < \$(\$(package)_patch_dir)/add_new_include\.patch$|  patch -p1 < $($(package)_patch_dir)/add_new_include.patch \&\& \\\n  patch -p1 < $($(package)_patch_dir)/zeromq-disable-tipc.patch|' \
        ${dependsDir}/packages/zeromq.mk
      sed -i '/^\$(package)_patches += add_new_include\.patch$/a\$(package)_patches += zeromq-disable-tipc.patch' \
        ${dependsDir}/packages/zeromq.mk

      cp ${../patches/zeromq-force-cacheline-64.patch} \
        ${dependsDir}/patches/zeromq/zeromq-force-cacheline-64.patch
      sed -i 's|^  patch -p1 < \$(\$(package)_patch_dir)/zeromq-disable-tipc\.patch$|& \&\& \\\n  patch -p1 < $($(package)_patch_dir)/zeromq-force-cacheline-64.patch|' \
        ${dependsDir}/packages/zeromq.mk
      sed -i '/^\$(package)_patches += zeromq-disable-tipc\.patch$/a\$(package)_patches += zeromq-force-cacheline-64.patch' \
        ${dependsDir}/packages/zeromq.mk
      grep -q 'zeromq-force-cacheline-64' ${dependsDir}/packages/zeromq.mk \
        || { echo "zeromq.mk patch-wiring seds failed"; exit 1; }

      # Ensure fontconfig sees depends' freetype headers.
      sed -i 's|^  \$(package)_cflags += -Wno-implicit-function-declaration$|&\n  $(package)_cflags += -I$(host_prefix)/include/freetype2|' \
        ${dependsDir}/packages/fontconfig.mk

      # Pin baked runtime paths in Qt, libxkbcommon, and xcb-util-cursor to Guix's /bitcoin prefix.
      sed -i 's|-prefix \$(host_prefix)$|-prefix /bitcoin/depends/${hostTriple}|' \
        ${dependsDir}/packages/qt.mk
      sed -i 's|^\$(package)_config_opts += --disable-shared --disable-docs$|&\n$(package)_config_opts += --with-xkb-config-root=/bitcoin/depends/${hostTriple}/share/X11/xkb|' \
        ${dependsDir}/packages/libxkbcommon.mk
      sed -i 's|^\$(package)_config_opts += --disable-dependency-tracking --enable-option-checking$|&\n$(package)_config_opts += --with-cursorpath=~/.local/share/icons:~/.icons:/bitcoin/depends/${hostTriple}/share/icons:/bitcoin/depends/${hostTriple}/share/pixmaps|' \
        ${dependsDir}/packages/libxcb_util_cursor.mk
    '';

    sourceRoot = dependsDir;
    patches = [ ../patches/depends-funcs-test-source-exists.patch ];

    nativeBuildInputs = [
      pkg-config python3 libtool autoconf automake cmake which bison flex gperf
    ] ++ crossInputs;

    dontUseCmakeConfigure = true;
    dontFixup = true;
    doCheck = false;
    enableParallelBuilding = true;

    # Override nixpkgs cc-wrapper's frame-pointer injection to match bare -O2 per arch.
    env = {
      NIX_CFLAGS_COMPILE =
        (if lib.hasPrefix "aarch64" hostTriple then "-momit-leaf-frame-pointer"
         else if lib.hasPrefix "x86_64" hostTriple then "-fomit-frame-pointer -momit-leaf-frame-pointer"
         else "-fomit-frame-pointer")
        + " -pipe";
    } // lib.optionalAttrs isMingw {
      LIBRARY_PATH = "${nativeLibraryPathDir}/lib";
    };

    hardeningDisable = common.guixHardeningDisable ++ [ "format" ];

    # Scrub -frandom-seed=<out-hash> so depends' gen_id (which hashes `$CC -v -E`)
    # and GCC codegen stay identical across per-package derivations and assembly.
    preBuild = ''
      unset CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP
      ${common.stripRandomSeed}
    '';
  } // lib.optionalAttrs isLinux {
    # Preseed Qt's posix ipc feature checks to match Guix's container (adds two empty STT_FILE entries in .dbg).
    postPatch = ''
      sed -i 's|-DCMAKE_PREFIX_PATH=$(host_prefix)$|-DCMAKE_PREFIX_PATH=$(host_prefix) -DHAVE_GETTIME=ON -DHAVE_SHM_OPEN_SHM_UNLINK=ON -DTEST_posix_shm=ON -DTEST_posix_sem=ON|' \
        packages/qt.mk
      grep -q 'TEST_posix_shm' packages/qt.mk || { echo "qt.mk posix preseed sed failed"; exit 1; }
    '';
  } // lib.optionalAttrs (isDarwin || isMingw) {
    # Hide host glibc from CMake find_library so WrapRt / zeromq don't pick up host ELF librt.so.
    postPatch = ''
      sed -i 's|^\$(1)_cmake += -DCMAKE_SYSTEM_NAME=\$(\$(host_os)_cmake_system_name)$|&\n$(1)_cmake += -DCMAKE_SYSTEM_IGNORE_PATH=${gcc14Stdenv.cc.libc}/lib|' \
        funcs.mk
      grep -q 'CMAKE_SYSTEM_IGNORE_PATH' funcs.mk || { echo "funcs.mk ignore-path sed failed"; exit 1; }
      sed -i 's|^\$(package)_cmake_opts += ${if isDarwin then "-DQT_NO_APPLE_SDK_MAX_VERSION_CHECK=ON" else ''-DCMAKE_SYSTEM_NAME=\$(\$(host_os)_cmake_system_name)''}$|&\n$(package)_cmake_opts += -DCMAKE_SYSTEM_IGNORE_PATH=${gcc14Stdenv.cc.libc}/lib|' \
        packages/qt.mk
      grep -q 'CMAKE_SYSTEM_IGNORE_PATH' packages/qt.mk || { echo "qt.mk ignore-path sed failed"; exit 1; }
    '';
  };

  mkPackageCache = package:
    let
      dependencyCaches = map (dep: packageCaches.${dep}) (packageClosure package);
      sourceKeys = packageSourceKeys.${package} or [ package ];
    in gcc14Stdenv.mkDerivation ((commonAttrs sourceKeys) // {
      name = "bitcoin-${version}-depends-${hostTriple}-${package}";
      pname = "bitcoin-depends-${hostTriple}-${package}";

      buildPhase = ''
        runHook preBuild
        cache_dir="$NIX_BUILD_TOP/depends-cache"
        mkdir -p "$cache_dir/${hostTriple}"
        ${seedCacheCommands dependencyCaches}
        make -j"''${NIX_BUILD_CORES:-1}" ${lib.escapeShellArgs baseMakeFlags} \
          BASE_CACHE="$cache_dir" \
          ${package}_cached_checksum
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out/.depends-cache/${hostTriple}"
        cp -a "$NIX_BUILD_TOP/depends-cache/${hostTriple}/${package}" \
          "$out/.depends-cache/${hostTriple}/${package}"
        runHook postInstall
      '';
    });

  packageCaches = lib.genAttrs allPackages mkPackageCache;

  # Assemble the installed prefix from cached per-package tarballs. Staging no
  # source tarballs guarantees a hard error if any package build_id misses cache.
  assembleDepends = buildQt:
    let
      selected = if buildQt then allPackages else noQtPackages;
      flags = baseMakeFlags ++ lib.optionals (!buildQt) [ "NO_QT=1" ];
    in gcc14Stdenv.mkDerivation ((commonAttrs [ ]) // {
      name = "bitcoin-${version}-depends-${hostTriple}${lib.optionalString (!buildQt) "-noqt"}";
      pname = "bitcoin-depends-${hostTriple}";

      buildPhase = ''
        runHook preBuild
        cache_dir="$NIX_BUILD_TOP/depends-cache"
        mkdir -p "$cache_dir/${hostTriple}"
        ${seedCacheCommands (map (p: packageCaches.${p}) selected)}
        make -j"''${NIX_BUILD_CORES:-1}" ${lib.escapeShellArgs flags} \
          BASE_CACHE="$cache_dir" \
          install
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out"
        mv ${hostTriple}/* "$out/"
        # Rewrite build-time and Guix prefixes in .cmake/.pc files to $out; .a binaries keep /bitcoin.
        find "$out" -type f \( -name '*.cmake' -o -name '*.pc' \) \
          -exec sed -i \
            -e "s|/build/bitcoin-${version}/depends/${hostTriple}|$out|g" \
            -e "s|/bitcoin/depends/${hostTriple}|$out|g" {} +
        runHook postInstall
      '';
    });
in {
  packages = packageCaches;
  noQt = assembleDepends false;
  full = assembleDepends true;
}
