# NSIS built with native makensis and cross-compiled Windows stubs/plugins (matching Guix).
{ lib
, stdenv
, fetchurl
, scons
, zlib
, libfaketime
, nsisCC
, mingwInclude
, mingwLib
, hostTriple
, targetArch ? "amd64"
, nsisTargetType ? "TARGET_AMD64"
, common
}:

let
  pin = (import ../../pins.nix).nsis;
  sconsFlags = [
    "UNICODE=yes"
    ''SKIPUTILS=MakeLangId,Makensisw,NSIS Menu,SubStart,zip2exe''
    "SKIPDOC=COPYING"
    "STRIP_CP=no"
    "PREFIX=${placeholder "out"}"
    "TARGET_ARCH=${targetArch}"
    "XGCC_W32_PREFIX=${hostTriple}-"
    "PREFIX_PLUGINAPI_INC=${mingwInclude}/"
    "PREFIX_PLUGINAPI_LIB=${mingwLib}/"
  ];
in
stdenv.mkDerivation {
  pname = "nsis";
  inherit (pin) version;

  src = fetchurl { inherit (pin) url hash; };
  patches = [ ../../patches/nsis-env-passthru.patch ];

  nativeBuildInputs = [ scons nsisCC libfaketime ];
  buildInputs = [ zlib ];

  hardeningDisable = common.guixHardeningDisable ++ [ "format" "pic" "relro" "bindnow" ];

  postPatch = ''
    substituteInPlace Source/build.cpp \
      --replace-fail "m_target_type=TARGET_X86UNICODE" "m_target_type=${nsisTargetType}"
  '';

  env = {
    APPEND_CPPPATH = "${zlib.dev}/include";
    APPEND_LIBPATH = "${zlib}/lib";
  };

  # Match Guix's SOURCE_DATE_EPOCH=1 (baked into stub version string and PE COFF timestamp).
  preBuild = ''
    export SOURCE_DATE_EPOCH=1
  '';

  # Freeze wall clock at epoch 1 so ld's .rsrc IMAGE_RESOURCE_DIRECTORY.TimeDateStamp matches Guix.
  buildPhase = ''
    runHook preBuild
    TZ=UTC faketime -f "1970-01-01 00:00:01" scons ${lib.escapeShellArgs sconsFlags} \
      APPEND_CPPPATH="$APPEND_CPPPATH" APPEND_LIBPATH="$APPEND_LIBPATH" \
      -j"''${NIX_BUILD_CORES:-1}" \
      makensis stubs plugins utils
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    scons ${lib.escapeShellArgs sconsFlags} \
      APPEND_CPPPATH="$APPEND_CPPPATH" APPEND_LIBPATH="$APPEND_LIBPATH" \
      install-stubs install-plugins install-data install-utils \
      install-compiler install-conf
    runHook postInstall
  '';

  meta = {
    description = "NSIS (native makensis with cross-compiled stubs)";
    mainProgram = "makensis";
  };
}
