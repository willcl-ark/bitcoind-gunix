#!/usr/bin/env bash
# Build one or more flake targets and print Guix-style comparable sha256 hashes:
#   uname -m
#   <sha256>  output/<host>/<artifact>
#
# Usage:
#   ./scripts/hashes.sh [options] [target ...]
#   nix run .#hashes -- [options] [target ...]
#
# Options:
#   --noncodesigned   When no targets are given, build only non-codesigned targets
#   --flat            Print bare filenames (guix.sigs SHA256SUMS format)
#   -h, --help        Show this help
set -euo pipefail

flake="${FLAKE:-.}"
flat=0
noncodesigned=0
targets=()

usage() {
  cat <<'EOF'
Usage: hashes.sh [--flat] [--noncodesigned] [target ...]

Build one or more flake targets (default: all release targets) and print
`uname -m` followed by LC_ALL=C-sorted sha256sum lines matching Guix's
`output/<host>/<file>` layout.

Examples:
  ./scripts/hashes.sh x86_64-linux-gnu
  ./scripts/hashes.sh x86_64-linux-gnu source-archive > hashes.txt
  ./scripts/hashes.sh --flat x86_64-linux-gnu
  ./scripts/hashes.sh --noncodesigned
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --flat) flat=1 ;;
    --noncodesigned) noncodesigned=1 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; targets+=("$@"); break ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) targets+=("$1") ;;
  esac
  shift
done

if [ "${#targets[@]}" -eq 0 ]; then
  targets=(
    aarch64-linux-gnu
    arm-linux-gnueabihf
    arm64-apple-darwin
    powerpc64-linux-gnu
    riscv64-linux-gnu
    source-archive
    x86_64-apple-darwin
    x86_64-linux-gnu
    x86_64-w64-mingw32
  )
  if [ "$noncodesigned" -eq 0 ] && nix eval "${flake}#packages.$(nix eval --raw --impure --expr builtins.currentSystem).codesignatures.drvPath" >/dev/null 2>&1; then
    targets+=(
      arm64-apple-darwin-signed
      codesignatures
      x86_64-apple-darwin-signed
      x86_64-w64-mingw32-signed
    )
  fi
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

installables=()
for t in "${targets[@]}"; do
  installables+=("${flake}#${t}")
done

mapfile -t paths < <(nix build --no-link --print-out-paths "${installables[@]}")

for i in "${!targets[@]}"; do
  t="${targets[$i]}"
  p="${paths[$i]}"
  case "$t" in
    source-archive|codesignatures) host_dir="dist-archive" ;;
    *-signed) host_dir="${t%-signed}" ;;
    *) host_dir="$t" ;;
  esac
  mkdir -p "$tmp/output/$host_dir"
  if [ -d "$p" ]; then
    for f in "$p"/*; do
      [ -f "$f" ] || continue
      ln -sf "$f" "$tmp/output/$host_dir/$(basename "$f")"
    done
  else
    fname=$(basename "$p" | sed -E 's/^[0-9a-z]{32}-//')
    ln -sf "$p" "$tmp/output/$host_dir/$fname"
  fi
done

uname -m
if [ "$flat" -eq 1 ]; then
  (cd "$tmp" && find -L output -type f -print0 | env LC_ALL=C sort -z | xargs -r0 sha256sum) \
    | sed -E 's@^([0-9a-f]{64}[[:space:]]+).*/@\1@'
else
  (cd "$tmp" && find -L output -type f -print0 | env LC_ALL=C sort -z | xargs -r0 sha256sum)
fi
