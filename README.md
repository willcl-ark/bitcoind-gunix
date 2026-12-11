# bitcoind-gunix

A Nix flake that reproduces the official Bitcoin Core Guix release artifacts
byte-for-byte for all 8 Guix release targets, cross-compiled from a single
Linux host (`x86_64-linux` or `aarch64-linux`, no QEMU).

Everything is built from upstream sources (`fetchurl`/`fetchgit`) using
Guix-matching cross toolchains:
- **Linux** (`x86_64`, `aarch64`, `armhf`, `powerpc64`, `riscv64`): GCC 14.3.0 / glibc 2.31 / binutils 2.46.0 / Linux headers 6.1.166
- **macOS** (`x86_64`, `arm64`): bare Clang/LLD 19.1.7 + extracted Xcode SDK
- **Windows** (`win64`): GCC 14.3.0 / mingw-w64 13.0.0 / binutils 2.46.0 + NSIS 3.11

Currently tracking Bitcoin Core **v32.2rc1** (see `nix/release.nix`).

## Build

Requires Nix with flakes enabled. Package names refer to the **target**,
regardless of whether the build host is `x86_64-linux` or `aarch64-linux`.

```sh
# Guix-like workflow via just (builds + pins toolchains/depends GC root at .gc-root-cache)
just build                    # all 21 non-codesigned artifacts -> noncodesigned.SHA256SUMS.built
just codesign                 # all 28 artifacts (when detachedSigs is set) -> all.SHA256SUMS.built
just cache                    # pin toolchains & depends GC root without building bitcoind
GUIX_SIGS_REPO=~/guix.sigs SIGNER=keyid[=name] just attest

# Build the native host target (x86_64-linux-gnu on x86_64, aarch64-linux-gnu on aarch64)
nix build --print-build-logs

# Build all release artifacts and print SHA256SUMS
nix build .#sha256sums --print-build-logs
cat result

# Print Guix-comparable hashes (uname -m + sorted output/<host>/<file>) for any target(s)
nix run . -- x86_64-linux-gnu > hashes.txt
nix run . -- x86_64-linux-gnu source-archive
nix run . -- --flat x86_64-linux-gnu   # bare filenames (guix.sigs format)
nix run . -- --noncodesigned           # all 21 non-codesigned artifacts
nix run .                              # all 28 release artifacts
./scripts/hashes.sh x86_64-linux-gnu   # equivalent direct script invocation

# Non-codesigned artifacts only (21 artifacts)
nix build .#noncodesigned-sha256sums --print-build-logs

# Individual target artifact directories
nix build .#x86_64-linux-gnu
nix build .#aarch64-linux-gnu
nix build .#arm-linux-gnueabihf
nix build .#powerpc64-linux-gnu
nix build .#riscv64-linux-gnu
nix build .#x86_64-apple-darwin
nix build .#arm64-apple-darwin
nix build .#x86_64-w64-mingw32

# Signed artifacts (when detachedSigs is set in nix/release.nix)
nix build .#x86_64-apple-darwin-signed
nix build .#arm64-apple-darwin-signed
nix build .#x86_64-w64-mingw32-signed

# Source & codesignatures archives
nix build .#source-archive
nix build .#codesignatures

# Internals (depends trees, per-package depends caches, unpacked binaries, toolchains) via legacyPackages:
nix build .#targets.x86_64-linux-gnu.depends
nix build .#targets.x86_64-linux-gnu.dependsPackages.boost
nix build .#targets.x86_64-linux-gnu.dependsPackages.qt
nix build .#targets.x86_64-linux-gnu.bitcoind
nix build .#targets.x86_64-w64-mingw32.toolchain.nsis
```

Release builds compile inside a user-namespace chroot (`unshare --user --mount`)
at Guix's literal source and `depends` paths; on Ubuntu 24.04+ with AppArmor
restrictions enabled, allow unprivileged user namespaces first:

```sh
sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
```

Each build prints the `sha256sum` of its produced artifacts so you can compare
them directly against `bitcoin-core/guix.sigs`.

## Layout

- `nix/release.nix` — Bitcoin Core version, commit timestamp, source tarball, detached signatures, and `depends` tarballs (what changes per release/RC).
- `nix/pins.nix` — Guix time-machine toolchain and tool pins.
- `nix/targets/` — per-target configurations (`x86_64-linux-gnu.nix`, `aarch64-linux-gnu.nix`, `arm-linux-gnueabihf.nix`, `powerpc64-linux-gnu.nix`, `riscv64-linux-gnu.nix`, `darwin/`, `win64/`).
- `nix/lib/` — shared cross-toolchain, `depends`, two-pass CMake release, packaging, and checksum builders.

## License

See [LICENSE](LICENSE).
