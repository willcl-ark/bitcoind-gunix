{ lib
, gcc14Stdenv # The GUIX builds for Bitcoin Core v31.0 use GCC 14.2.0
, fetchurl
# build-inputs
, pkg-config
, python3
, libtool
, autoconf
, automake
, cmake # needed by boost, zeromq, capnp
, which # invoked by upstream depends build scripts
, bison # libxkbcommon generates its parser with bison/yacc
, flex # companion lexer generator for the Qt/X11 deps
, gperf # fontconfig regenerates a gperf hash header
#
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

  # darwin native packages are built with clang + libc++, like guix's
  # setup.sh `llvm_toolchain` (build_macos*.sh pass its build_CC/build_CXX
  # on the depends make line; linux/mingw use `gcc_toolchain` = gcc +
  # libstdc++, which is what our gcc14Stdenv already is). Load-bearing: rcc
  # (native_qt) sorts a qrc directory's children by qt_hash with std::sort,
  # and `:/translations/he` and `…/gu` collide (qt_hash 0x6e5) — libc++'s
  # and libstdc++'s sort order those ties differently, which swapped two
  # rcc tree records in qrc_bitcoin_locale.cpp → 20 bytes of __TEXT,__const
  # (+ the LC_UUID) in bitcoin-qt/bitcoin-gui. depends' build_LDFLAGS from
  # the environment is overwritten by builders/default.mk, so guix's
  # `-L${LIB_CXX}/lib -Wl,-rpath,…` travels with the compiler command
  # here (makeFlags values cannot contain spaces, hence the scripts).
  libcxxClang = llvmPackages_19.libcxxClang;
  libcxxLib = "${llvmPackages_19.libcxx}/lib";
  darwinBuildCC = writeShellScript "build-clang" ''
    exec ${libcxxClang}/bin/clang "$@"
  '';
  darwinBuildCXX = writeShellScript "build-clang++" ''
    exec ${libcxxClang}/bin/clang++ -stdlib=libc++ -L${libcxxLib} -Wl,-rpath,${libcxxLib} "$@"
  '';

  # GUIX build.sh:81 exports LIBRARY_PATH=$NATIVE_GCC/lib for the whole
  # mingw DEPENDS build ("Required for native packages"). NATIVE_GCC is
  # GUIX's gcc-toolchain — a UNION of gcc AND glibc. Unlike darwin (whose
  # ld64.lld chokes on glibc's unversioned compat symlinks, so those are
  # removed — see darwinLibraryPathDir), the mingw native tools link with
  # the ordinary GNU ld on the build host, which needs those linker-name
  # symlinks (libpthread.so → .so.0 etc.) to resolve -lpthread. So this is
  # the FULL gcc+glibc lib union with nothing removed.
  nativeLibraryPathDir = runCommand "guix-gcc-toolchain-lib-union-full" { } ''
    mkdir -p $out/lib
    for f in ${gcc14Stdenv.cc.cc.lib}/lib/*; do
      ln -sfn "$f" "$out/lib/$(basename "$f")"
    done
    for f in ${gcc14Stdenv.cc.libc}/lib/*; do
      ln -sfn "$f" "$out/lib/$(basename "$f")"
    done
  '';

  # `downloadFile` is the name on the remote server (defaults to `file`). It
  # only differs from `file` when the upstream depends Makefile renames the
  # tarball locally (e.g. capnp's `capnproto-c++` -> `capnproto-cxx`).
  #
  # Each source falls back to https://bitcoincore.org/depends-sources/ —
  # Bitcoin Core's canonical depends-source mirror (the depends Makefile's own
  # FALLBACK_DOWNLOAD_PATH). Several upstream hosts have since moved or 404'd
  # (xorg.freedesktop.org reorganized its proto/lib archives, savannah's
  # freetype mirror flakes), so the primary URL alone is no longer reliable;
  # the mirror keeps the exact tarballs (same sha256), making the build
  # reproducible regardless of upstream churn.
  mkFetchSource = {urlPrefix, file, sha256, downloadFile ? file}:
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
    # Move the depends sources to the depends dir.
    # This let's us avoid downloading them during the no-internet build phase.
    mkdir ${dependsDir}/sources

    ${lib.concatStringsSep "\n" cpDependsSources}

    # Drop libzmq's TIPC sources so our archive matches GUIX's. GUIX's
    # cross-compile skips the runtime TIPC check (which is gated on
    # `if(NOT CMAKE_CROSSCOMPILING)`); a native build runs the check,
    # finds TIPC, and pulls 3 extra .o files into libzmq.a. We patch
    # ZMQ_HAVE_TIPC=FALSE early in libzmq's CMakeLists. See
    # patches/zeromq-disable-tipc.patch.
    cp ${../patches/zeromq-disable-tipc.patch} \
      ${dependsDir}/patches/zeromq/zeromq-disable-tipc.patch
    # Wire the new patch into zeromq's `preprocess_cmds` after the
    # existing add_new_include.patch invocation (which is the last patch in
    # the chain and needs a `&& \` continuation added).
    sed -i 's|^  patch -p1 < \$(\$(package)_patch_dir)/add_new_include\.patch$|  patch -p1 < $($(package)_patch_dir)/add_new_include.patch \&\& \\\n  patch -p1 < $($(package)_patch_dir)/zeromq-disable-tipc.patch|' \
      ${dependsDir}/packages/zeromq.mk
    # Register the patch with $(package)_patches so the build captures
    # its hash for caching / build-id computation.
    sed -i '/^\$(package)_patches += add_new_include\.patch$/a\$(package)_patches += zeromq-disable-tipc.patch' \
      ${dependsDir}/packages/zeromq.mk

    # Force ZMQ_CACHELINE_SIZE = 64 unconditionally. libzmq's
    # CMakeLists.txt detects it at configure time via
    # `getconf LEVEL1_DCACHE_LINESIZE` (which runs on the build host).
    # In our nix sandbox the aarch64 cross build of depends had this
    # come back as something other than 64, so command_t and other
    # `__attribute__((aligned(ZMQ_CACHELINE_SIZE)))` types ended up
    # 32-byte aligned instead of 64. That alignment difference reached
    # gcc's register-allocator cost model for `std::_Rb_tree<endpoint_t>`
    # instantiations in 8 of 101 libzmq objects (ctx.cpp.o,
    # io_thread.cpp.o, mailbox.cpp.o, mailbox_safe.cpp.o, object.cpp.o,
    # pipe.cpp.o, reaper.cpp.o, socket_base.cpp.o) — different stack-
    # frame size (`sub sp, sp, #0xf0` vs upstream's `#0x110` in
    # `connect_inproc_sockets`), same function size. The 5 aarch64
    # binaries that statically link libzmq (bitcoind, bitcoin-qt,
    # bitcoin-gui, bitcoin-node, test_bitcoin) all diverged from
    # upstream as a result; the other 5 CLI tools matched.
    # GUIX's container has /sys mounted and getconf returns 64 there,
    # so they get the right value; forcing 64 explicitly matches that
    # outcome on every host, and verified byte-equivalent on x86_64
    # (where the detection happened to return 64 anyway).
    cp ${../patches/zeromq-force-cacheline-64.patch} \
      ${dependsDir}/patches/zeromq/zeromq-force-cacheline-64.patch
    sed -i 's|^  patch -p1 < \$(\$(package)_patch_dir)/zeromq-disable-tipc\.patch$|& \&\& \\\n  patch -p1 < $($(package)_patch_dir)/zeromq-force-cacheline-64.patch|' \
      ${dependsDir}/packages/zeromq.mk
    sed -i '/^\$(package)_patches += zeromq-disable-tipc\.patch$/a\$(package)_patches += zeromq-force-cacheline-64.patch' \
      ${dependsDir}/packages/zeromq.mk
    # Both zeromq seds anchor on upstream text (the LAST entry of
    # preprocess_cmds / _patches). Fail loudly if upstream adds another
    # patch after it, instead of silently building an unpatched libzmq.
    grep -q 'zeromq-force-cacheline-64' ${dependsDir}/packages/zeromq.mk \
      || { echo "zeromq.mk patch-wiring seds failed"; exit 1; }

    # fontconfig's configure detects freetype via pkg-config ("FREETYPE
    # yes"), but in our Nix build env the resulting FREETYPE_CFLAGS don't
    # reach the compile, so fcfreetype.c fails to find <ft2build.h>. Add the
    # depends freetype include dir to fontconfig's cflags explicitly.
    sed -i 's|^  \$(package)_cflags += -Wno-implicit-function-declaration$|&\n  $(package)_cflags += -I$(host_prefix)/include/freetype2|' \
      ${dependsDir}/packages/fontconfig.mk

    # Match GUIX's depends prefix (/bitcoin/depends/${hostTriple}) in
    # the runtime paths that Qt and libxkbcommon bake into their static
    # libs (and that get linked into bitcoin-qt / bitcoin-gui): Qt's
    # qt_prfxpath + icon search dirs, and libxkbcommon's xkb config root.
    # Our build prefix is /build/bitcoin-<ver>/depends/... (the Nix build
    # dir; we can't build at /bitcoin — the sandbox root is read-only).
    #
    # For Qt we change only -prefix (CMAKE_INSTALL_PREFIX), which is what
    # all of Qt's baked runtime paths derive from. We deliberately do NOT
    # add -extprefix: setting CMAKE_STAGING_PREFIX makes Qt's icon/data
    # search paths use the staging (physical) prefix instead of the install
    # prefix, which would leave /build in the binary. Physical relocation
    # to host_prefix is already handled by qt.mk's
    # `cmake --install --prefix $(staging_prefix_dir)` (line ~302), so the
    # files still land where the depends framework expects.
    #
    # The depends postFixup then rewrites the GUIX prefix back to $out in
    # the *.cmake/*.pc files so the bitcoind build still finds Qt; the
    # baked runtime strings in the .a libraries keep the GUIX prefix,
    # matching upstream's bitcoin-qt / bitcoin-gui.
    sed -i 's|-prefix \$(host_prefix)$|-prefix /bitcoin/depends/${hostTriple}|' \
      ${dependsDir}/packages/qt.mk
    sed -i 's|^\$(package)_config_opts += --disable-shared --disable-docs$|&\n$(package)_config_opts += --with-xkb-config-root=/bitcoin/depends/${hostTriple}/share/X11/xkb|' \
      ${dependsDir}/packages/libxkbcommon.mk

    # xcb-util-cursor bakes the XCURSOR theme search path from its datadir
    # (~/.local/share/icons:~/.icons:$datadir/icons:$datadir/pixmaps) into
    # libxcb-cursor.a, which is linked into bitcoin-qt / bitcoin-gui. Pin it
    # to GUIX's prefix via --with-cursorpath (independent of our build-time
    # datadir) so the baked string matches upstream.
    sed -i 's|^\$(package)_config_opts += --disable-dependency-tracking --enable-option-checking$|&\n$(package)_config_opts += --with-cursorpath=~/.local/share/icons:~/.icons:/bitcoin/depends/${hostTriple}/share/icons:/bitcoin/depends/${hostTriple}/share/pixmaps|' \
      ${dependsDir}/packages/libxcb_util_cursor.mk
  '';

  sourceRoot = dependsDir;

  patches = [
    # Re-add the `test -f source/...` short-circuit removed in upstream
    # 46135d90ea9. Without it, the depends Makefile always tries to curl,
    # which fails in Nix's sandboxed (no-network) build environment.
    ../patches/depends-funcs-test-source-exists.patch
  ];

  nativeBuildInputs = [
    pkg-config python3 libtool autoconf automake cmake which bison flex gperf
  ] ++ crossInputs;

  # The depends build invokes its own cmake configure commands; don't let
  # nixpkgs' cmake setup-hook run a top-level configure.
  dontUseCmakeConfigure = true;

  # Build the full depends tree including Qt (for bitcoin-qt / bitcoin-gui).
  # Multiprocess IPC (capnp + libmultiprocess) is built unconditionally.
  # HOST=x86_64-linux-gnu makes depends mark the build as a "cross-compile"
  # (host != build, where BUILD defaults to our native x86_64-pc-linux-gnu).
  # This matches GUIX, which builds bitcoin via make-bitcoin-cross-toolchain
  # with HOST=x86_64-linux-gnu. Knock-on effects: depends_crosscompiling=TRUE
  # is baked into the generated toolchain.cmake, which sets CMAKE_SYSTEM_NAME=
  # Linux + CMAKE_CROSSCOMPILING=TRUE downstream. This skips runtime
  # try_run checks (zmq_check_*, secp256k1's Valgrind detection, etc.) so
  # all the resulting depends archives and the secp256k1 region in the
  # final bitcoind match upstream's GUIX-built binary byte-for-byte.
  makeFlags = [ "HOST=${hostTriple}" ]
    ++ lib.optionals (!buildQt) [ "NO_QT=1" ]
    # darwin: hosts/darwin.mk derives OSX_SDK from $(SDK_PATH); the
    # depends Makefile errors out early if the extracted SDK dir is
    # missing. GUIX mounts it at depends/SDKs (see guix-build); we point
    # SDK_PATH at the extracted-SDK store path instead.
    ++ lib.optionals isDarwin [
      "SDK_PATH=${darwinSdk}"
      "build_CC=${darwinBuildCC}"
      "build_CXX=${darwinBuildCXX}"
    ];

  # Override the nixpkgs gcc-wrapper's `-fno-omit-frame-pointer
  # -mno-omit-leaf-frame-pointer` (set in cc-cflags-before) so depends
  # compile WITHOUT frame pointers — matching upstream's behavior with
  # the default -O2. Frame pointers add ~12 bytes per function (push
  # %rbp; mov %rsp,%rbp; leave) which accumulates significantly across
  # 50k functions in the final binary.
  #
  # `-pipe` matches GUIX's depends compile commands (see
  # `v31-guix-build.log` line 18550 for sqlite). It just changes IPC
  # between gcc stages from temp files to pipes — shouldn't affect
  # codegen, but included for compile-command parity.
  # aarch64 keeps the non-leaf frame pointer at -O2 (unlike x86_64, which
  # omits it). So for aarch64 we only omit the LEAF frame pointer and let
  # the wrapper's -fno-omit-frame-pointer keep the non-leaf one — matching
  # upstream's bare -O2. x86_64 omits both (its -O2 default). See the
  # aarch64 frame-pointer notes in CLAUDE.md. riscv64/armhf/powerpc64
  # also omit the frame pointer at -O2, but have no leaf/non-leaf split —
  # -momit-leaf-frame-pointer is an x86/aarch64-only option — so they get
  # only -fomit-frame-pointer (overriding the wrapper's injection).
  env = {
    NIX_CFLAGS_COMPILE =
      (if lib.hasPrefix "aarch64" hostTriple then "-momit-leaf-frame-pointer"
       else if lib.hasPrefix "x86_64" hostTriple then "-fomit-frame-pointer -momit-leaf-frame-pointer"
       else "-fomit-frame-pointer")
      + " -pipe";
  } // lib.optionalAttrs isMingw {
    # build.sh:81 — same LIBRARY_PATH export for mingw native packages
    # (full gcc+glibc union; see nativeLibraryPathDir).
    LIBRARY_PATH = "${nativeLibraryPathDir}/lib";
  };

  hardeningDisable = common.guixHardeningDisable ++ [ "format" ];

  doCheck = false;
  enableParallelBuilding = true;

  postFixup = ''
    # HOST=x86_64-linux-gnu (set in makeFlags) makes depends install
    # under x86_64-linux-gnu/ — move it to $out.
    mv ${hostTriple}/* $out/

    # The depends build hardcodes its absolute build-time staging path
    # (e.g. /build/.../depends/x86_64-linux-gnu) into CMake config
    # files (libevent's LibeventTargets-static.cmake was the original
    # offender; libevent left depends at the v32.x branch-off). Rewrite
    # those to point at $out so consumers (the bitcoind build) can
    # find the installed libraries and headers.
    # Rewrite both our build-time prefix and the GUIX prefix that Qt bakes
    # (via -prefix above) to $out, so the bitcoind build finds the libs.
    # Only *.cmake/*.pc are touched; the baked runtime strings inside the
    # .a libraries keep the GUIX prefix (matching upstream's bitcoin-qt).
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
