# Mirror Bitcoin Core's guix-build / guix-codesign / guix-attest workflow.
# Pass extra nix flags via NIX_BUILD_ARGS (e.g. NIX_BUILD_ARGS="--max-jobs 4 --cores 4").

nix_build_args := env("NIX_BUILD_ARGS", "")

default:
    just --list

# Build all 21 non-codesigned artifacts and pin toolchains/depends/artifacts against GC.
build:
    nix build .#noncodesigned-sha256sums -o noncodesigned.SHA256SUMS.built {{nix_build_args}}
    nix build .#cache -o .gc-root-cache {{nix_build_args}}
    nix build .#noncodesigned-artifacts -o .gc-root-artifacts {{nix_build_args}}
    cat noncodesigned.SHA256SUMS.built

# Build all 28 artifacts (including detached codesignatures) and pin cache/artifacts against GC.
codesign:
    nix build .#sha256sums -o all.SHA256SUMS.built {{nix_build_args}}
    nix build .#cache -o .gc-root-cache {{nix_build_args}}
    nix build .#noncodesigned-artifacts -o .gc-root-artifacts {{nix_build_args}}
    cat all.SHA256SUMS.built

# Pin all cross toolchains and per-package depends caches as a local GC root.
cache:
    nix build .#cache -o .gc-root-cache {{nix_build_args}}

# Mirror contrib/guix/guix-attest: write SHA256SUMS into $GUIX_SIGS_REPO/$VERSION/$SIGNER and GPG-sign.
# Usage: GUIX_SIGS_REPO=~/guix.sigs SIGNER=keyid[=name] [NO_SIGN=1] [GPG=gpg] just attest
attest:
    #!/usr/bin/env bash
    set -euo pipefail

    GUIX_SIGS_REPO="${GUIX_SIGS_REPO:-}"
    SIGNER="${SIGNER:-}"
    NO_SIGN="${NO_SIGN:-}"
    GPG="${GPG:-gpg}"

    if [ -z "$GUIX_SIGS_REPO" ] || [ -z "$SIGNER" ]; then
      echo "Usage: GUIX_SIGS_REPO=<path/to/guix.sigs> SIGNER=GPG_KEY_NAME[=SIGNER_NAME] [NO_SIGN=1] just attest" >&2
      exit 1
    fi
    if [ ! -d "$GUIX_SIGS_REPO" ]; then
      echo "ERR: GUIX_SIGS_REPO does not exist: '$GUIX_SIGS_REPO'" >&2
      exit 1
    fi

    IFS='=' read -r gpg_key_name signer_name <<< "$SIGNER"
    if [ -z "${signer_name:-}" ]; then
      signer_name="$gpg_key_name"
    fi

    if [ -z "$NO_SIGN" ]; then
      read -r -a gpg_cmd <<< "$GPG"
      if ! "${gpg_cmd[@]}" --dry-run --list-secret-keys "$gpg_key_name" >/dev/null 2>&1; then
        echo "ERR: GPG cannot find secret key '$gpg_key_name'" >&2
        exit 1
      fi
    fi

    if [ ! -f noncodesigned.SHA256SUMS.built ]; then
      echo "ERR: noncodesigned.SHA256SUMS.built not found; run 'just build' first" >&2
      exit 1
    fi

    system=$(nix eval --raw --impure --expr builtins.currentSystem)
    version=$(nix eval --raw ".#legacyPackages.${system}.version")
    outsigdir="$GUIX_SIGS_REPO/$version/$signer_name"
    mkdir -p "$outsigdir"

    write_sums() {
      local src="$1" dst="$2"
      if [ -e "$dst" ]; then
        if diff -u "$dst" "$src"; then
          echo "$(basename "$dst") already exists for '$version' and is up-to-date."
        else
          echo "ERR: existing $dst differs from built output (see diff above)." >&2
          exit 1
        fi
      else
        cp "$src" "$dst"
        chmod 644 "$dst"
      fi
    }

    echo "Attesting to build outputs for version: '$version'"
    write_sums noncodesigned.SHA256SUMS.built "$outsigdir/noncodesigned.SHA256SUMS"

    if [ -f all.SHA256SUMS.built ]; then
      write_sums all.SHA256SUMS.built "$outsigdir/all.SHA256SUMS"
    else
      echo "INFO: No all.SHA256SUMS.built found for '$version', skipping codesigned attestation..."
    fi

    if [ -z "$NO_SIGN" ]; then
      read -r -a gpg_cmd <<< "$GPG"
      for f in "$outsigdir"/*.SHA256SUMS; do
        if [ ! -e "$f.asc" ]; then
          "${gpg_cmd[@]}" --detach-sign --digest-algo sha256 \
            --local-user "$gpg_key_name" --armor --output "$f.asc" "$f"
        else
          echo "Signature already exists: $f.asc"
        fi
      done
    else
      echo "Not signing SHA256SUMS as NO_SIGN is set"
    fi
