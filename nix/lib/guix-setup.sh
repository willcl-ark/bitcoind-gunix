#!/usr/bin/env bash
# Emit a Nix-sandbox-safe copy of contrib/guix/libexec/setup.sh:
# - drop /usr/bin creation (sandbox root is read-only)
# - unquote TAR_OPTIONS --mtime (nixpkgs GNU tar 1.35 aborts on quoted --mtime='@...')
set -o errexit -o nounset -o pipefail

src=$1
out=$2

sed -e '/^\[ -e \/usr\/bin \] || mkdir -p \/usr\/bin$/d' \
    -e '/^\[ -e \/usr\/bin\/env \] *|| ln -s --no-dereference .*\/usr\/bin\/env$/d' \
    -e 's|--mtime=.@${SOURCE_DATE_EPOCH}.|--mtime=@${SOURCE_DATE_EPOCH}|' \
    "$src" > "$out"

dropped=$(( $(wc -l < "$src") - $(wc -l < "$out") ))
if [ "$dropped" -ne 2 ]; then
    echo "guix-setup.sh: expected to drop exactly 2 /usr/bin lines from setup.sh, dropped $dropped" >&2
    exit 1
fi
if ! grep -q -- '--mtime=@${SOURCE_DATE_EPOCH}' "$out" \
   || grep -q -- "--mtime='@" "$out"; then
    echo "guix-setup.sh: setup.sh's TAR_OPTIONS --mtime no longer looks as expected" >&2
    exit 1
fi
