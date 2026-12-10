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
, src
, hostTriple
, buildQt ? true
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

  # Darwin native_* tools must use clang+libc++ (matching Guix's llvm_toolchain):
  # native_qt's rcc sorts colliding qt_hash entries with std::sort, where libc++
  # and libstdc++ break ties differently.
  libcxxClang = llvmPackages_19.libcxxClang;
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

  dependsSources = (import ../release.nix).dependsSources;

  cpDependsSources = lib.attrsets.mapAttrsToList (_: value:
    "cp ${mkFetchSource value} ${dependsDir}/sources/${value.file}"
  ) dependsSources;
in
gcc14Stdenv.mkDerivation ({
  name = "bitcoin-${version}-depends";
  pname = "bitcoin-depends";
  inherit src;

  postUnpack = ''
    mkdir ${dependsDir}/sources
    ${lib.concatStringsSep "\n" cpDependsSources}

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
    # For Qt, change only -prefix (not -extprefix) so staging paths never leak into .a binaries.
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

  makeFlags = [ "HOST=${hostTriple}" ]
    ++ lib.optionals (!buildQt) [ "NO_QT=1" ]
    ++ lib.optionals isDarwin [
      "SDK_PATH=${darwinSdk}"
      "build_CC=${darwinBuildCC}"
      "build_CXX=${darwinBuildCXX}"
    ];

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
  doCheck = false;
  enableParallelBuilding = true;

  postFixup = ''
    mv ${hostTriple}/* $out/
    # Rewrite build-time and Guix prefixes in .cmake/.pc files to $out; .a binaries keep /bitcoin.
    find $out -type f \( -name '*.cmake' -o -name '*.pc' \) \
      -exec sed -i \
        -e "s|/build/bitcoin-${version}/depends/${hostTriple}|$out|g" \
        -e "s|/bitcoin/depends/${hostTriple}|$out|g" {} +
  '';

  preBuild = ''
    unset CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP
  '';
} // lib.optionalAttrs (!isDarwin && !isMingw) {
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
})
