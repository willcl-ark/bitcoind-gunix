{ runCommand
, gnutar
, zip
, coreutils
, findutils
, osslsigncode
, version
, sourceDateEpoch
, codesigningTarball
, detachedSigs
}:

let
  distname = "bitcoin-${version}";
  exes = [ "bitcoin" "bitcoin-cli" "bitcoind" "bitcoin-tx" "bitcoin-util" "bitcoin-wallet" "bitcoin-qt" ];
in
runCommand "bitcoin-${version}-win64-signed"
{
  nativeBuildInputs = [ gnutar zip coreutils findutils osslsigncode ];
} ''
  export LC_ALL=C TZ=UTC
  umask 0022

  mkdir distsrc && cd distsrc
  tar xf ${codesigningTarball}
  ln -s ${detachedSigs} codesignatures

  mkdir -p "$out"
  WORKDIR=.tmp
  mkdir -p "$WORKDIR"
  cp -r --target-directory="$WORKDIR" "unsigned/${distname}"
  find "$WORKDIR/${distname}" -name '*.exe' -type f -delete

  sign() {
    bin_base="$1"
    out_base="''${bin_base/-unsigned/}"
    mkdir -p "$WORKDIR/$(dirname "$out_base")"
    osslsigncode attach-signature \
      -in "unsigned/$bin_base" \
      -out "$WORKDIR/$out_base" \
      -sigin codesignatures/win/"$bin_base".pem
  }

  sign "${distname}-win64-setup-unsigned.exe"
  for b in ${toString exes}; do
    sign "${distname}/bin/$b.exe"
  done
  sign "${distname}/libexec/test_bitcoin.exe"

  mv "$WORKDIR/${distname}-win64-setup.exe" "$out/"

  find "$WORKDIR/${distname}" -print0 \
    | xargs -0r touch --no-dereference --date="@${toString sourceDateEpoch}"
  ( cd "$WORKDIR" && find "${distname}" | LC_ALL=C sort | zip -X@ "$out/${distname}-win64.zip" )

  for f in "$out"/*; do
    echo "$(sha256sum "$f" | cut -d' ' -f1)  $(basename "$f")"
  done
''
