# Cross-build and package a *-apple-darwin release inside a user-namespace chroot at
# Guix's literal DISTSRC and /bitcoin/depends/<host> so lld's LC_UUID (hashed over the
# unstripped binary including N_SO/N_OSO stab paths) matches upstream byte-for-byte.
{ gcc14Stdenv
, cmake
, python3
, zip
, util-linux
, version
, src
, depends
, dependsNoQt
, crossInputs
, hostTriple
, sourceDateEpoch
, pname
, common
}:

let
  distsrc = "/distsrc-base/distsrc-${version}-${hostTriple}";
in
gcc14Stdenv.mkDerivation {
  inherit pname src;
  name = pname;

  nativeBuildInputs = [
    cmake (python3.withPackages (ps: [ ps.lief ])) zip util-linux
  ] ++ crossInputs;

  outputs = [ "out" "dist" ];
  dontUseCmakeConfigure = true;

  env.SOURCE_DATE_EPOCH = toString sourceDateEpoch;

  buildPhase = ''
    runHook preBuild

    up="$NIX_BUILD_TOP/bitcoin-${version}/contrib/guix/libexec"
    bash ${../../lib/guix-setup.sh} "$up/setup.sh" "$NIX_BUILD_TOP/setup.sh"
    grep -qx 'rm -rf "$ACTUAL_OUTDIR"' "$up/package.sh" \
      || { echo "package.sh no longer ends with the expected outdir block"; exit 1; }
    sed -n '/^rm -rf "\$ACTUAL_OUTDIR"$/q;p' "$up/package.sh" \
      > "$NIX_BUILD_TOP/package-artifacts.sh"

    mkdir -p "$NIX_BUILD_TOP/dist-archive"
    ln -sfn ${src} "$NIX_BUILD_TOP/dist-archive/bitcoin-${version}.tar.gz"

    cat > "$NIX_BUILD_TOP/inner-build.sh" <<INNEREOF
    set -euo pipefail
    unset CC CXX CFLAGS CXXFLAGS LDFLAGS
    cd ${distsrc}

    export HOST=${hostTriple}
    export DISTNAME=bitcoin-${version}
    export JOBS=\$NIX_BUILD_CORES
    export DISTSRC=${distsrc}
    export OUTDIR=\$dist
    export DIST_ARCHIVE_BASE=$NIX_BUILD_TOP/dist-archive
    set +u
    source "$NIX_BUILD_TOP/setup.sh"
    set -u
    mkdir -p "\$INSTALLPATH"
    mkdir -p depends "$NIX_BUILD_TOP/bitcoin/depends"

    # Pass 1: non-GUI binaries (build_macos.sh)
    ln -sfn ${dependsNoQt} depends/${hostTriple}
    ln -sfn ${dependsNoQt} "$NIX_BUILD_TOP/bitcoin/depends/${hostTriple}"
    ln -sfn ${dependsNoQt} /bitcoin/depends/${hostTriple}

    cmake -S . -B build \
      --toolchain /bitcoin/depends/${hostTriple}/toolchain.cmake \
      -DBUILD_BENCH=OFF \
      -DBUILD_FUZZ_BINARY=OFF \
      -DBUILD_GUI=OFF \
      -DBUILD_GUI_TESTS=OFF \
      -DCMAKE_INSTALL_PREFIX="\$INSTALLPATH" \
      -DCMAKE_SKIP_RPATH=TRUE \
      -DREDUCE_EXPORTS=ON \
      -DWITH_CCACHE=OFF

    cmake --build build -j \$NIX_BUILD_CORES
    cmake --install build --strip
    rm -rf build

    # Pass 2: GUI binaries + deploy/package.sh (build_macos_gui.sh)
    ln -sfn ${depends} depends/${hostTriple}
    ln -sfn ${depends} "$NIX_BUILD_TOP/bitcoin/depends/${hostTriple}"
    ln -sfn ${depends} /bitcoin/depends/${hostTriple}

    cmake -S . -B build \
      --toolchain /bitcoin/depends/${hostTriple}/toolchain.cmake \
      -DBUILD_BENCH=OFF \
      -DBUILD_BITCOIN_BIN=OFF \
      -DBUILD_CLI=OFF \
      -DBUILD_DAEMON=OFF \
      -DBUILD_FUZZ_BINARY=OFF \
      -DBUILD_GUI_TESTS=OFF \
      -DBUILD_TESTS=OFF \
      -DBUILD_TX=OFF \
      -DBUILD_UTIL=OFF \
      -DBUILD_WALLET_TOOL=OFF \
      -DCMAKE_INSTALL_PREFIX="\$INSTALLPATH" \
      -DCMAKE_SKIP_RPATH=TRUE \
      -DREDUCE_EXPORTS=ON \
      -DWITH_CCACHE=OFF \
      -Werror=dev

    cmake --build build -j \$NIX_BUILD_CORES --target bitcoin-gui bitcoin-qt
    cmake --install build --strip --component bitcoin-gui
    cmake --install build --strip --component bitcoin-qt

    bash "$NIX_BUILD_TOP/package-artifacts.sh"

    # Lift store-copied Qt translations from 0444 to 0644 so zip external_attr matches Guix.
    chmod -R u+w "unsigned-app-${hostTriple}/dist/Bitcoin-Qt.app"
    rm -f "unsigned-app-${hostTriple}/dist/bitcoin-macos-app.zip"
    ( cd "unsigned-app-${hostTriple}/dist" \
      && ${distsrc}/cmake/script/macos_zip.sh "\$(command -v zip)" bitcoin-macos-app.zip )
    mv "unsigned-app-${hostTriple}/dist/bitcoin-macos-app.zip" \
       "\$OUTDIR/bitcoin-${version}-${hostTriple}-unsigned.zip"

    mkdir -p \$out \$dist
    cp -a "\$INSTALLPATH/." \$out/
    cp -a "\$OUTDIR/." \$dist/
    INNEREOF

    ${common.mkChrootScript {
      inherit distsrc;
      srcBindExpr = ''"$NIX_BUILD_TOP/bitcoin-${version}"'';
      extraSetup = ''
        mkdir -p "$nr/bitcoin/depends"
        ln -sfn ${depends} "$nr/bitcoin/depends/${hostTriple}"
      '';
      innerScript = "$NIX_BUILD_TOP/inner-build.sh";
    }}
    unshare --user --map-root-user --mount "$bash_bin" "$NIX_BUILD_TOP/enter-chroot.sh"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    runHook postInstall
  '';

  postFixup = ''
    echo "BUILT ${hostTriple}:"
    for rel in \
      bin/bitcoin bin/bitcoin-cli bin/bitcoind bin/bitcoin-qt bin/bitcoin-tx \
      bin/bitcoin-util bin/bitcoin-wallet \
      libexec/bitcoin-gui libexec/bitcoin-node libexec/test_bitcoin; do
      f="$out/$rel"
      if [ ! -f "$f" ]; then echo "FAIL: $rel was not built"; exit 1; fi
      echo "  $rel  $(sha256sum "$f" | cut -d' ' -f1)"
    done
    echo "PACKAGED ${hostTriple}:"
    for f in "$dist"/*; do
      echo "  $(sha256sum "$f" | cut -d' ' -f1)  $(basename "$f")"
    done
  '';

  dontStrip = true;
  dontGzipMan = true;
  doCheck = false;
  enableParallelBuilding = true;
}
