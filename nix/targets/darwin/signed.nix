{ runCommand
, gnutar
, gzip
, zip
, coreutils
, findutils
, signapple
, version
, sourceDateEpoch
, host
, arch
, codesigningTarball
, detachedSigs
}:

runCommand "bitcoin-${version}-${host}-signed"
{
  nativeBuildInputs = [ gnutar gzip zip coreutils findutils signapple ];
} ''
  export LC_ALL=C TZ=UTC
  SDE=${toString sourceDateEpoch}
  umask 0022

  mkdir distsrc && cd distsrc
  tar xf ${codesigningTarball}
  ln -s ${detachedSigs} codesignatures

  signapple apply dist/Bitcoin-Qt.app codesignatures/osx/${host}/dist/Bitcoin-Qt.app
  find bitcoin-${version} \( -wholename '*/bin/*' -o -wholename '*/libexec/*' \) -type f \
    | while read -r bin; do
        signapple apply "$bin" "codesignatures/osx/${host}/$bin.${arch}sign"
      done

  mkdir -p "$out"

  (
    cd dist
    find . -print0 | xargs -0r touch --no-dereference --date="@$SDE"
    find . | LC_ALL=C sort | zip -X@ "$out/bitcoin-${version}-${host}.zip"
  )

  find bitcoin-${version} -print0 | LC_ALL=C sort -z \
    | tar --create --no-recursion --mode='u+rw,go+r-w,a+X' --null --files-from=- \
          --mtime=@$SDE --owner=0 --group=0 --numeric-owner \
    | gzip -9n > "$out/bitcoin-${version}-${host}.tar.gz"

  for f in "$out"/*; do
    echo "$(sha256sum "$f" | cut -d' ' -f1)  $(basename "$f")"
  done
''
