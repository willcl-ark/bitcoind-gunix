---
name: update-bitcoin-version
description: >-
  Update bitcoind-gunix to build a new Bitcoin Core release, RC, or commit.
  Use when retargeting this repository to a different Bitcoin Core version,
  updating nix/release.nix, wiring bitcoin-detached-sigs, or checking whether
  upstream depends/ or contrib/guix/ changes require pin/recipe updates.
---

# Update bitcoind-gunix to a New Bitcoin Core Version

Follow these steps to retarget the flake to a new Bitcoin Core tag (e.g. `v32.2rc1`, `v32.2`, `v33.0`) or commit.

## 1. Resolve commit SHA and `sourceDateEpoch`

`sourceDateEpoch` must match the tagged commit's own committer timestamp (`git log --format=%at -1`), matching Guix's `SOURCE_DATE_EPOCH`.

Using a local Bitcoin Core checkout (preferred):

```sh
git -C "$BITCOIN_REPO" fetch upstream tag "v${VERSION}"
git -C "$BITCOIN_REPO" show -s --format='%H %at %ci %s' "v${VERSION}^{commit}"
```

Or via `gh`:

```sh
gh api "repos/bitcoin/bitcoin/commits/v${VERSION}" --jq '[.sha, (.commit.committer.date | fromdateiso8601)]'
```

## 2. Prefetch the source archive hash

`nix/release.nix` fetches GitHub's tag tarball (`https://github.com/bitcoin/bitcoin/archive/refs/tags/v${version}.tar.gz`), whose inner tar is byte-identical to Guix's `git archive --prefix=bitcoin-${version}/ HEAD`.

```sh
nix store prefetch-file --json \
  "https://github.com/bitcoin/bitcoin/archive/refs/tags/v${VERSION}.tar.gz"
```

Use the returned `sha256-...` SRI string for `src.hash` in `nix/release.nix`.

## 3. Diff upstream `depends/` and `contrib/guix/`

Compare the currently tracked version (`OLD_TAG`, from `nix/release.nix`) against the new tag:

```sh
git -C "$BITCOIN_REPO" diff --stat "${OLD_TAG}..v${VERSION}" -- \
  depends/ contrib/guix/ src/ipc/libmultiprocess/
```

Check each area that changed:

1. **`depends/packages/*.mk` and `depends/packages/qt_details.mk`:**
   - If any tarball URL, filename, or sha256 changed, update the matching entry in `nix/release.nix` under `dependsSources`.
   - If packages were added, removed, or gained/dropped dependencies, update `noQtPackages`, `linuxQtPackages`, `qtPackages`, `packageDependencies`, and `packageSourceKeys` in `nix/lib/depends.nix`.
2. **`depends/funcs.mk` and patched package `.mk` files (`zeromq.mk`, `fontconfig.mk`, `qt.mk`, `libxkbcommon.mk`, `libxcb_util_cursor.mk`):**
   - Verify `nix/patches/depends-funcs-test-source-exists.patch` and the `sed` anchors in `nix/lib/depends.nix` still match the new upstream lines.
3. **`contrib/guix/libexec/prelude.bash` and `contrib/guix/manifest_*.scm`:**
   - If the Guix time-machine commit moved, check whether any toolchain/tool versions changed (`glibc`, `linux-libre-headers`, `binutils`, `gcc`, `llvm`/`clang`, `mingw-w64`, `nsis`, `gawk`, `signapple`/`elfesteem`/`certvalidator`, `osslsigncode`, Xcode SDK).
   - Update changed pins in `nix/pins.nix` (and `flake.lock`'s `nixpkgs` input if GCC/LLVM/mingw major or minor versions moved).
4. **`contrib/guix/libexec/{setup,build_*,package,codesign}.sh`:**
   - Verify `nix/lib/guix-setup.sh`, `nix/lib/release-cross.nix`, `nix/lib/package.nix`, `nix/targets/darwin/{release,signed}.nix`, and `nix/targets/win64/signed.nix` still mirror any flag or packaging changes.

## 4. Configure `detachedSigs`

- **Before `bitcoin-core/bitcoin-detached-sigs` tags `v${VERSION}`** (typical for fresh RCs): set `detachedSigs = null;` in `nix/release.nix`. This cleanly omits `*-signed`, `codesignatures`, and `sha256sums` while keeping all 21 non-codesigned artifacts buildable.
- **Once `v${VERSION}` is tagged in `bitcoin-detached-sigs`:**
  1. Resolve the peeled commit SHA (not the annotated tag object):
     ```sh
     git ls-remote --tags https://github.com/bitcoin-core/bitcoin-detached-sigs "refs/tags/v${VERSION}^{}"
     ```
  2. Prefetch with `.git` metadata preserved (`codesignatures` runs `git archive HEAD`):
     ```sh
     nix-shell -p nix-prefetch-git --run \
       "nix-prefetch-git --leave-dotGit --url https://github.com/bitcoin-core/bitcoin-detached-sigs --rev <peeled-rev>"
     ```
  3. Set `detachedSigs` in `nix/release.nix` with `url`, `rev`, and the SRI `hash` (`nix hash convert --hash-algo sha256 --to sri <sha256>` if `nix-prefetch-git` returned base32).

## 5. Update `nix/release.nix` and verify

Update `version`, `sourceDateEpoch`, `src.hash`, `detachedSigs`, and any `dependsSources` changes in `nix/release.nix` (plus `README.md` if you update the tracked version note).

- **`dependsSrcHash`:** leave unchanged if `depends/` and `src/ipc/libmultiprocess/` had zero diff (every `dependsPackages.*`, `dependsNoQt`, and `depends` derivation will hit `/nix/store` cache immediately). If either directory changed, compute the new recursive NAR hash (hashing `$tmp`, **not** `$tmp/bitcoin`, to match `dependsSrc`'s `$out/bitcoin` layout):

  ```sh
  tmp=$(mktemp -d)
  mkdir -p "$tmp/bitcoin"
  tar --strip-components=1 -xzf "<prefetched-tarball-store-path>" -C "$tmp/bitcoin" \
    "bitcoin-${VERSION}/depends" \
    "bitcoin-${VERSION}/src/ipc/libmultiprocess"
  nix hash path "$tmp"
  rm -rf "$tmp"
  ```

Run static checks first:

```sh
nix flake check --no-build --all-systems
nix-shell -p statix deadnix --run \
  "statix check flake.nix && statix check default.nix && statix check nix && deadnix --fail flake.nix default.nix nix"
```

Smoke-test the fast archive build(s):

```sh
nix run . -- source-archive
# When detachedSigs != null:
nix run . -- source-archive codesignatures
```

Then build the native target or the full release matrix and compare against `bitcoin-core/guix.sigs`:

```sh
# Native host target only
nix build
nix run . -- x86_64-linux-gnu > hashes.txt

# All 21 non-codesigned targets (or all 28 when detachedSigs != null)
nix build .#noncodesigned-sha256sums --max-jobs 4 --cores 4 -o noncodesigned.SHA256SUMS.built
nix run . > hashes.txt
```

If any built artifact diverges from `guix.sigs`, use the archive → binary section → `.dbg` CU localization workflow documented in `CLAUDE.md`.
