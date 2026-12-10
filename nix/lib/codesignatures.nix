{ runCommand, git, gzip6 }:
{ name, src }:
runCommand name
{
  nativeBuildInputs = [ git gzip6 ];
} ''
  git -C ${src} -c safe.directory='*' archive --format=tar HEAD > archive.tar
  gzip6 archive.tar "$out"
  echo "$(sha256sum "$out" | cut -d' ' -f1)  ${name}"
''
