# Run upstream's contrib/guix/libexec/package.sh over the merged non-GUI + GUI install tree.
{ lib
, stdenv
, coreutils
, findutils
, gnutar
, gzip
, zip
, python3
, cmake
, version
, src
, hostTriple
, sourceDateEpoch
, noGui
, gui
, crossInputs
, pname
, nsis ? null
}:

let
  isMingw = lib.hasInfix "mingw" hostTriple;
in
stdenv.mkDerivation {
  inherit pname;
  name = pname;
  dontUnpack = true;
  dontFixup = true;
  dontUseCmakeConfigure = true;

  nativeBuildInputs = [
    coreutils findutils gnutar gzip zip
    (python3.withPackages (ps: [ ps.lief ]))
  ] ++ crossInputs
    ++ lib.optionals isMingw [ cmake nsis ];

  buildPhase = ''
    runHook preBuild

    export HOST=${hostTriple}
    export DISTNAME=bitcoin-${version}
    export SOURCE_DATE_EPOCH=${toString sourceDateEpoch}
    export JOBS=''${NIX_BUILD_CORES:-1}
    export DISTSRC=$PWD/distsrc
    export OUTDIR=$out
    export DIST_ARCHIVE_BASE=$PWD/dist-archive

    umask 0022
    mkdir -p "$DISTSRC" "$DIST_ARCHIVE_BASE"
    tar --strip-components=1 -xf ${src} -C "$DISTSRC"
    ln -s ${src} "$DIST_ARCHIVE_BASE/$DISTNAME.tar.gz"

    cd "$DISTSRC"
    bash ${./guix-setup.sh} contrib/guix/libexec/setup.sh "$NIX_BUILD_TOP/setup.sh"
    source "$NIX_BUILD_TOP/setup.sh"

    mkdir -p "$INSTALLPATH" "$DISTSRC/build"

    # Generate build/split-debug.sh from its CMake template (build tree isn't carried between drvs).
    sed -e 's|@OBJCOPY@|${hostTriple}-objcopy|g' \
        -e 's|@STRIP@|${hostTriple}-strip|g' \
        "$DISTSRC/contrib/devtools/split-debug.sh.in" > "$DISTSRC/build/split-debug.sh"
    chmod +x "$DISTSRC/build/split-debug.sh"
    grep -q '@OBJCOPY@\|@STRIP@' "$DISTSRC/build/split-debug.sh" \
      && { echo "split-debug.sh.in has unsubstituted vars"; exit 1; }

    # Lift store files from 0444/0555 to 0644/0755 so zip external attributes match upstream.
    cp -a ${noGui}/. "$INSTALLPATH/"
    chmod -R u+w "$INSTALLPATH"
    cp -a ${gui}/. "$INSTALLPATH/"
    chmod -R u+w "$INSTALLPATH"
  '' + lib.optionalString (!isMingw) ''
    printf 'GCC: (GNU) 14.3.0\0' > "$NIX_BUILD_TOP/comment.bin"
    find "$INSTALLPATH/bin" "$INSTALLPATH/libexec" -type f -executable \
      -exec ${hostTriple}-objcopy --update-section .comment="$NIX_BUILD_TOP/comment.bin" {} \;
  '' + lib.optionalString isMingw ''
    # Generate build/GenerateWindowsInstaller.cmake from CMakeLists.txt variables.
    cml="$DISTSRC/CMakeLists.txt"
    getset() { sed -n "s/^set($1 \"\\?\([^\")]*\)\"\\?)\$/\1/p" "$cml" | head -1; }
    CLIENT_NAME=$(getset CLIENT_NAME)
    CLIENT_VERSION_MAJOR=$(getset CLIENT_VERSION_MAJOR)
    CLIENT_VERSION_MINOR=$(getset CLIENT_VERSION_MINOR)
    CLIENT_VERSION_BUILD=$(getset CLIENT_VERSION_BUILD)
    CLIENT_VERSION_RC=$(getset CLIENT_VERSION_RC)
    COPYRIGHT_YEAR=$(getset COPYRIGHT_YEAR)
    CLIENT_VERSION_STRING="$CLIENT_VERSION_MAJOR.$CLIENT_VERSION_MINOR.$CLIENT_VERSION_BUILD"
    if [ "$CLIENT_VERSION_RC" -gt 0 ]; then
      CLIENT_VERSION_STRING="''${CLIENT_VERSION_STRING}rc$CLIENT_VERSION_RC"
    fi
    PROJECT_HOMEPAGE_URL=$(sed -n 's/^ *HOMEPAGE_URL "\(.*\)"$/\1/p' "$cml" | head -1)
    for v in CLIENT_NAME CLIENT_VERSION_MAJOR CLIENT_VERSION_MINOR \
             CLIENT_VERSION_BUILD COPYRIGHT_YEAR PROJECT_HOMEPAGE_URL; do
      [ -n "''${!v}" ] || { echo "could not read $v from CMakeLists.txt"; exit 1; }
    done

    sed -e "s|@CLIENT_NAME@|$CLIENT_NAME|g" \
        -e "s|@CLIENT_VERSION_MAJOR@|$CLIENT_VERSION_MAJOR|g" \
        -e "s|@CLIENT_VERSION_MINOR@|$CLIENT_VERSION_MINOR|g" \
        -e "s|@CLIENT_VERSION_BUILD@|$CLIENT_VERSION_BUILD|g" \
        -e "s|@CLIENT_VERSION_STRING@|$CLIENT_VERSION_STRING|g" \
        -e "s|@PROJECT_HOMEPAGE_URL@|$PROJECT_HOMEPAGE_URL|g" \
        -e "s|@COPYRIGHT_YEAR@|$COPYRIGHT_YEAR|g" \
        -e "s|@COPYRIGHT_HOLDERS_FINAL@|The $CLIENT_NAME developers|g" \
        -e "s|@PROJECT_SOURCE_DIR@|$DISTSRC|g" \
        -e "s|@CMAKE_EXECUTABLE_SUFFIX@|.exe|g" \
        "$DISTSRC/cmake/script/GenerateWindowsInstaller.cmake.in" \
        > "$DISTSRC/build/GenerateWindowsInstaller.cmake"
    grep -q '@[A-Z_]*@' "$DISTSRC/build/GenerateWindowsInstaller.cmake" \
      && { echo "GenerateWindowsInstaller.cmake.in has unsubstituted vars"; exit 1; }
  '' + ''
    # Cut package.sh's trailing outdir/SHA256SUMS.part block (hardcodes /outdir-base).
    ps="$DISTSRC/contrib/guix/libexec/package.sh"
    grep -qx 'rm -rf "$ACTUAL_OUTDIR"' "$ps" \
      || { echo "package.sh no longer ends with the expected outdir block"; exit 1; }
    sed -n '/^rm -rf "\$ACTUAL_OUTDIR"$/q;p' "$ps" > "$NIX_BUILD_TOP/package-artifacts.sh"

    bash "$NIX_BUILD_TOP/package-artifacts.sh"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mv --no-target-directory "$OUTDIR" "$ACTUAL_OUTDIR"
    echo "PACKAGED ${hostTriple}:"
    for f in "$out"/*; do
      echo "  $(sha256sum "$f" | cut -d' ' -f1)  $(basename "$f")"
    done
    runHook postInstall
  '';

  postInstall = ''
    mkdir -p "$installed"
    cp -a "$INSTALLPATH/." "$installed/"
  '';
  outputs = [ "out" "installed" ];

  doCheck = false;
  enableParallelBuilding = true;
}
