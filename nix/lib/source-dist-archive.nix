# GitHub's tag archive has the exact same inner tar as Guix's `git archive --prefix=bitcoin-<ver>/ HEAD`;
# re-gzipping with zlib level 6 reproduces the published dist archive without needing git.
{ runCommand, gzip, gzip6 }:
{ version, src }:
runCommand "bitcoin-${version}.tar.gz"
{
  nativeBuildInputs = [ gzip gzip6 ];
} ''
  gunzip -c ${src} > archive.tar
  gzip6 archive.tar "$out"
  echo "$(sha256sum "$out" | cut -d' ' -f1)  bitcoin-${version}.tar.gz"
''
