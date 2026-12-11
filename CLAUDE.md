# bitcoind-gunix

Reproduce Bitcoin Core's Guix release artifacts byte-for-byte with Nix for all
8 Guix hosts from a single `x86_64-linux` or `aarch64-linux` build machine.

## Architecture

- **`nix/release.nix`** — everything that changes on a Bitcoin Core release or RC bump (`version`, `sourceDateEpoch`, `src`, `dependsSrcHash`, `detachedSigs`, `dependsSources`). Set `detachedSigs = null` when no `bitcoin-detached-sigs` tag exists yet.
- **`nix/pins.nix`** — Guix time-machine toolchain and tool pins (`glibc`, `linuxHeaders`, `binutils`, `gawk`, `darwinSdk`, `nsis`, `signapple`, `elfesteem`, `certvalidator`, `osslsigncode`).
- **`nix/lib/`** — shared helpers (`common.nix`), cross binutils/headers/Linux target generator (`linux-target.nix`), `depends.nix`, two-pass CMake builder (`release-cross.nix`), upstream `package.sh` runner (`package.nix`), `guix-setup.sh`, `gzip6.c`, and checksum aggregator (`sha256sums.nix`).
- **`nix/targets/`** — per-target configurations feeding `default.nix` and `flake.nix`.
- **Two-pass builds** mirror upstream `build_<os>.sh` (`dependsNoQt` + `-DBUILD_GUI=OFF`) and `build_<os>_gui.sh` (`depends` + GUI components only), merged and packaged by upstream `contrib/guix/libexec/package.sh`.
- **Per-package `depends` caching:** `default.nix` slices `depends/` and `src/ipc/libmultiprocess/` into a version-independent fixed-output derivation (`dependsSrc`, keyed by `dependsSrcHash` in `nix/release.nix`), so release/RC bumps that do not touch `depends/` reuse every cached depends derivation across versions. `nix/lib/depends.nix` builds each upstream `depends` package as its own Nix derivation (`<pkg>_cached_checksum`, exposed at `targets.<triple>.dependsPackages.<pkg>`) and assembles both `dependsNoQt` and `depends` from those cached tarballs (staging no sources in assembly so any `build_id` cache miss fails fast). Non-Qt packages (`boost`, `sqlite`, `zeromq`, `capnp`, `systemtap`, `native_capnp`, `native_libmultiprocess`) are shared between `dependsNoQt` and `depends`. `-frandom-seed=<out-hash>` is stripped in `depends.nix` so upstream `gen_id` (`$CC -v -E`) and GCC codegen stay identical across per-package derivations and assembly.
- **No in-Nix reference hash gates:** derivations print `sha256sum` output after building; compare `result` from `nix build` against `bitcoin-core/guix.sigs` externally.

## Load-Bearing Reproducibility Invariants

- **DW_AT_producer & debug paths (Linux/win64):** strip nixpkgs' `-frandom-seed=<out-hash>`, disable nixpkgs' extra hardenings (`common.guixHardeningDisable`), strip cc-wrapper frame-pointer / `-march` injections (`NoFp` wrappers), keep glibc/libgcc debug unstripped while stripping `libstdc++`/`libsupc++` (and `libssp` on mingw), and pin `linux-headers` (`6.1.166`, enum DIEs leak into `.dbg`).
- **Literal Guix paths (all targets):** `release-cross.nix` (Linux and win64) and `darwin/release.nix` compile inside an `unshare` chroot with the source tree bind-mounted at Guix's literal `/distsrc-base/distsrc-<ver>-<host>` and `depends` mounted at `/bitcoin/depends/<host>` (`NIX_ENFORCE_PURITY=0` so `cc-wrapper` keeps `-I/-L` outside `/nix/store`, re-strip `-frandom-seed` after re-sourcing `$stdenv/setup`). This avoids GCC GGC var-tracking drift from extra `-ffile-prefix-map` flags and matches `lld`'s `LC_UUID` stab paths on Darwin.
- **mingw `flag_pie`:** nixpkgs configures cross GCC with `--enable-default-pie`; filter it from `mingwCc14Unwrapped`, `mingwGuixGcc` (flips var-tracking loclists), and `nsisGcc14` (adds `.edata`/`.reloc` to NSIS stubs).
- **Bootstrap glibc GCC (`gcc14NoFpCC`):** shares `linuxBaseGccFlags` (including `--disable-tm-clone-registry`), `gcc-ssa-generation.patch`, and `gccNativeInputs` with `crossGuixGcc` (matching Guix's `linux-base-gcc`); omitting `--disable-tm-clone-registry` leaves `_ITM_registerTMCloneTable`/`_ITM_deregisterTMCloneTable` and a spurious `.init_array` section in glibc's shared objects (`libpthread.so.0`, `libm.so.6`), shifting BFD global symbol hash-table resizes (`aarch64`/`riscv64`) and BFD section-id stub ordering (`armhf`/`ppc64`).
- **Generated build tables:** `armhf` pins `gawk 5.3.0` (`parsecpu.awk` unordered array iteration into `crtbegin`/`crtend`); `darwin` builds `native_*` depends with `clang + libc++` (`rcc` `std::sort` tie-breaking on colliding `qt_hash` entries).
- **Darwin:** `clangDarwin` copies `bin/` + builtin headers into one store path because clang locates its resource dir via `realpath`. Lift store-copied Qt `.qm` files (`chmod -R u+w`) before `macos_zip.sh`.
- **Depends CMake host leaks (all targets):** inject `CMAKE_SYSTEM_IGNORE_PATH=<host-glibc>/lib` into `funcs.mk` and `packages/qt.mk` so CMake `find_library` never picks up the build host's ELF `librt.so` (with Linux Qt posix IPC preseed flags because target `librt.so`'s `DT_NEEDED` `libpthread.so.0` does not resolve in `try_compile` without `-rpath-link`). Set `NIX_ENFORCE_PURITY=0` in `depends.nix` because `depends` sets `PKG_CONFIG_SYSROOT_DIR=/` (emitting `-I//build/...`).
- **NSIS (win64):** built natively with cross-compiled stubs using `SOURCE_DATE_EPOCH=1` and `faketime` at epoch 1 (freezes ld's `.rsrc` `TimeDateStamp`).
- **Signing tools:** `osslsigncode 2.14` removed `-CAfile` from `attach-signature` (do not wrap in `|| true`); `signapple` requires achow101's `certvalidator` fork.
- **Archives:** `source-archive` and `codesignatures` re-gzip via `gzip6.c` (plain zlib level 6) to match Guix's `gzip -n` / `git archive --output=*.tar.gz`.

## Retargeting to a New Release

See `.agents/skills/update-bitcoin-version/SKILL.md` for the full procedure:

1. Update `nix/release.nix` (`version`, `sourceDateEpoch` from `git log --format=%at -1`, `src.hash`, and `detachedSigs` or `null`).
2. Compare upstream `contrib/guix/`, `depends/`, and `src/ipc/libmultiprocess/` diffs between the old and new tags:
   - Leave `dependsSrcHash` untouched if `depends/` and `src/ipc/libmultiprocess/` are unchanged (all `depends` derivations stay cached in `/nix/store`); otherwise update `dependsSrcHash` to the new recursive NAR hash.
   - If the Guix time-machine commit or any `depends/packages/*.mk` version changed, update `nix/pins.nix` and `nix/release.nix` (`dependsSources`).
3. Build with `nix build` (or `.#noncodesigned-sha256sums` / `nix run .`) and diff against `bitcoin-core/guix.sigs`.

## Localizing a Hash Mismatch

1. Archive → differing file (`cmp` / unpack diff).
2. Binary → differing section (`objcopy --only-section`, decompress `.debug_*` first).
3. `.dbg` → differing CU via `.debug_line` / `.debug_loclists` table walk, then normalized `readelf` DIE diff.
4. For refactors expected to be behavior-preserving, compare `.drv` paths before and after via `nix eval .#packages.x86_64-linux.sha256sums.drvPath`.
