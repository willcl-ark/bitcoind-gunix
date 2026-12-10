{ pkgs ? import <nixpkgs> {}
}:

let
  # The v32.0 tag (465dde277447, "Merge bitcoin/bitcoin#36508: [32.0]
  # Finalize") — the FINAL release, not a candidate. GUIX's prelude.bash
  # `git_head_version` takes the tag name without its leading `v` as the
  # VERSION, and DISTNAME = bitcoin-<version> is what every published
  # artifact name is built from, so every filename loses its `rc4` suffix.
  #
  # Between v32.0rc4 and v32.0 only 4 commits / 9 files land, and not one
  # of them is a source file: the CMakeLists.txt version bump, the
  # generated doc/man/*.1 pages, and doc/release-notes.md. The top-level
  # tree SHAs say it outright — at both commits src/ is de61fd90d2b6,
  # contrib/ is f78f367f9a35 and depends/ is 4b6789e5e351 — so every
  # toolchain pin stays put (guix time-machine c5eee3336cc1, unchanged
  # since rc1) and package.sh/codesign.sh are the same scripts rc2, rc3 and
  # rc4 were verified against. The ONLY input that moves is the version
  # string: it changes the embedded version, every published filename, and
  # DISTSRC (distsrc-32.0-<host>, three chars shorter than rc4's).
  version = "32.0";

  # SOURCE_DATE_EPOCH: the tagged commit's own commit time
  # (2026-10-21T13:21:46Z), exactly like guix-build derives it
  # (`git log --format=%at -1`).
  sourceDateEpoch = 1792588906;

  # The source tree. GitHub's archive of a TAG is `git archive
  # --prefix=bitcoin-<version>/` of the tagged commit — the same command
  # guix's build.sh runs for its dist archive — so it is used as is: every
  # consumer extracts bitcoin-${version}/ from it, and sourceDistArchive
  # below re-gzips it into the published dist archive.
  src = pkgs.fetchurl {
    name = "bitcoin-${version}.tar.gz";
    url = "https://github.com/bitcoin/bitcoin/archive/refs/tags/v${version}.tar.gz";
    hash = "sha256-lHUfic44I0vLUbRA63tZkmARyAt0ws75j13CDGWSsJ4=";
  };

  buildSystem = pkgs.stdenv.hostPlatform.system;

  # Detached signatures — used by both the darwin and win64 signed-artifact
  # flows, so they live here rather than inside either target's toolchain.
  #
  # ON at v32.0: bitcoin-core/bitcoin-detached-sigs tagged v32.0 on
  # 2026-10-22. The tag (627019d1) peels to f542f52a and carries both
  # osx/ (f8bbfaf0, "32.0: osx sig for final") and win/ (f542f52a, "32.0:
  # win sig for final") for the final version string, so all 7 signed
  # artifacts can be built; guix.sigs 32.0 now also has an all.SHA256SUMS
  # (achow101, fanquake and willcl-ark published a byte-identical one, and
  # its 21 non-signed lines ARE the checked-in noncodesigned.SHA256SUMS
  # byte-for-byte), so all 28 are gated. The attestation must stay
  # git-tracked or a pure flake eval cannot read it — see parseSha256sums
  # above.
  #
  # Setting this to null is how a target with no sigs tag yet is handled:
  # it keeps the whole signing pipeline (darwin signedDarwin{X86,Arm64},
  # win64 signedMingw, codesignaturesArchive and the `.#sha256sums`
  # aggregator over all 28) out of the exposed outputs via the
  # `lib.optionalAttrs` blocks in both toolchains and at the bottom of this
  # file, leaving the 21 non-codesigned artifacts gated. rc1 and the first
  # day of v32.0 were both in that state.
  detachedSigsPin = {
    rev     = "f542f52a2ad38173ae554f81b0781a05f5a8e120";  # v32.0
    hash    = "sha256-OkDshyj+MFrzG+IiWrtdjWyPFc9oQOwBqOa2MPgXi8g=";
    gitHash = "sha256-cZyc2Lauvvqkd9a8vNMgR81XPqfrj6B0U4QDUYzfTN0=";
  };
  signedFlow = detachedSigsPin != null;
  detachedSigs = if !signedFlow then null else pkgs.fetchFromGitHub {
    owner = "bitcoin-core";
    repo = "bitcoin-detached-sigs";
    inherit (detachedSigsPin) rev hash;
  };

  # bitcoin-${version}-codesignatures-${version}.tar.gz: codesign.sh's
  # `git archive HEAD` of the bitcoin-detached-sigs repo at the v${version}
  # tag — GENERATED from the same repo detachedSigs is fetched from, with
  # .git metadata this time so `git archive` has a tree to work from. See
  # nix/lib/codesignatures.nix for the byte-exact git-archive + gzip.
  # (codesign.sh names it after git_head_version of the SIGS repo, i.e. the
  # tag minus "v" — hence the version twice.)
  detachedSigsGit = pkgs.fetchgit {
    url = "https://github.com/bitcoin-core/bitcoin-detached-sigs";
    rev = detachedSigsPin.rev;
    leaveDotGit = true;
    hash = detachedSigsPin.gitHash;
  };
  codesignaturesArchive = if !signedFlow then null else
    import ./nix/lib/codesignatures.nix
      { inherit (pkgs) runCommand gcc git zlib; }
      {
        name = "bitcoin-${version}-codesignatures-${version}.tar.gz";
        src = detachedSigsGit;
      };

  sourceDistArchive = pkgs.callPackage ./nix/lib/source-dist-archive.nix { } {
    inherit version src;
  };

  aarch64 = import ./nix/aarch64-linux-gnu/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch; };
  riscv64 = import ./nix/riscv64-linux-gnu/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch; };
  armhf   = import ./nix/arm-linux-gnueabihf/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch; };
  ppc64   = import ./nix/powerpc64-linux-gnu/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch; };
  x86     = import ./nix/x86_64-linux-gnu/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch; };
  darwin  = import ./nix/darwin/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch detachedSigs; };
  win64   = import ./nix/win64/toolchain.nix { inherit pkgs version src buildSystem sourceDateEpoch detachedSigs; };

  artifactTable = [
    # aarch64-linux-gnu
    { file = "${aarch64.packagedAarch64}/bitcoin-${version}-aarch64-linux-gnu-debug.tar.gz"; }
    { file = "${aarch64.packagedAarch64}/bitcoin-${version}-aarch64-linux-gnu.tar.gz"; }
    # arm-linux-gnueabihf
    { file = "${armhf.packagedArmhf}/bitcoin-${version}-arm-linux-gnueabihf-debug.tar.gz"; }
    { file = "${armhf.packagedArmhf}/bitcoin-${version}-arm-linux-gnueabihf.tar.gz"; }
    # arm64-apple-darwin (signed first)
    { signed = true; file = "${darwin.signedDarwinArm64}/bitcoin-${version}-arm64-apple-darwin.tar.gz"; }
    { signed = true; file = "${darwin.signedDarwinArm64}/bitcoin-${version}-arm64-apple-darwin.zip"; }
    { file = "${darwin.bitcoindDarwinArm64.dist}/bitcoin-${version}-arm64-apple-darwin-codesigning.tar.gz"; }
    { file = "${darwin.bitcoindDarwinArm64.dist}/bitcoin-${version}-arm64-apple-darwin-unsigned.tar.gz"; }
    { file = "${darwin.bitcoindDarwinArm64.dist}/bitcoin-${version}-arm64-apple-darwin-unsigned.zip"; }
    # dist-archive
    { signed = true; file = codesignaturesArchive; }
    { file = sourceDistArchive; }
    # powerpc64-linux-gnu
    { file = "${ppc64.packagedPpc64}/bitcoin-${version}-powerpc64-linux-gnu-debug.tar.gz"; }
    { file = "${ppc64.packagedPpc64}/bitcoin-${version}-powerpc64-linux-gnu.tar.gz"; }
    # riscv64-linux-gnu
    { file = "${riscv64.packagedRiscv64}/bitcoin-${version}-riscv64-linux-gnu-debug.tar.gz"; }
    { file = "${riscv64.packagedRiscv64}/bitcoin-${version}-riscv64-linux-gnu.tar.gz"; }
    # x86_64-apple-darwin (signed first)
    { signed = true; file = "${darwin.signedDarwinX86}/bitcoin-${version}-x86_64-apple-darwin.tar.gz"; }
    { signed = true; file = "${darwin.signedDarwinX86}/bitcoin-${version}-x86_64-apple-darwin.zip"; }
    { file = "${darwin.bitcoindDarwinX86.dist}/bitcoin-${version}-x86_64-apple-darwin-codesigning.tar.gz"; }
    { file = "${darwin.bitcoindDarwinX86.dist}/bitcoin-${version}-x86_64-apple-darwin-unsigned.tar.gz"; }
    { file = "${darwin.bitcoindDarwinX86.dist}/bitcoin-${version}-x86_64-apple-darwin-unsigned.zip"; }
    # x86_64-linux-gnu
    { file = "${x86.packaged}/bitcoin-${version}-x86_64-linux-gnu-debug.tar.gz"; }
    { file = "${x86.packaged}/bitcoin-${version}-x86_64-linux-gnu.tar.gz"; }
    # x86_64-w64-mingw32 (win64) (signed first)
    { signed = true; file = "${win64.signedMingw}/bitcoin-${version}-win64-setup.exe"; }
    { signed = true; file = "${win64.signedMingw}/bitcoin-${version}-win64.zip"; }
    { file = "${win64.packagedMingw}/bitcoin-${version}-win64-codesigning.tar.gz"; }
    { file = "${win64.packagedMingw}/bitcoin-${version}-win64-debug.zip"; }
    { file = "${win64.packagedMingw}/bitcoin-${version}-win64-setup-unsigned.exe"; }
    { file = "${win64.packagedMingw}/bitcoin-${version}-win64-unsigned.zip"; }
  ];
  allArtifactsOrdered = map (a: a.file) artifactTable;
  noncodesignedArtifacts =
    map (a: a.file) (builtins.filter (a: !(a.signed or false)) artifactTable);

  noncodesignedSha256sums = import ./nix/lib/sha256sums.nix
    { inherit (pkgs) runCommandLocal coreutils gnused; }
    {
      name = "noncodesigned.SHA256SUMS";
      files = noncodesignedArtifacts;
    };

  sha256sums = if !signedFlow then null else
    import ./nix/lib/sha256sums.nix
      { inherit (pkgs) runCommandLocal coreutils gnused; }
      {
        name = "all.SHA256SUMS";
        files = allArtifactsOrdered;
      };
in {
  inherit (x86) depends dependsNoQt bitcoind bitcoindNoGui bitcoindGui packaged;
  inherit (aarch64) dependsAarch64 dependsNoQtAarch64 bitcoindAarch64 packagedAarch64
    bitcoindNoGuiAarch64 bitcoindGuiAarch64;
  inherit (riscv64) dependsRiscv64 bitcoindRiscv64 packagedRiscv64;
  inherit (armhf) dependsArmhf bitcoindArmhf packagedArmhf;
  inherit (ppc64) dependsPpc64 bitcoindPpc64 packagedPpc64;
  inherit (riscv64) riscv64Cross;
  inherit (armhf) armhfCross;
  inherit (ppc64) ppc64Cross;
  inherit (aarch64) crossGlibc231;
  inherit (x86) crossGlibc231X86 crossGuixGccX86;
  inherit (darwin) llvmPackages1914 clangDarwin lldDarwin llvmDarwin darwinSdk dependsNoQtDarwinX86 dependsNoQtDarwinArm64
    dependsDarwinX86 dependsDarwinArm64 bitcoindDarwinX86 bitcoindDarwinArm64 signapple;
  inherit (win64) mingwGuixGcc mingwGuixGccNoFp mingwBinutils pkgsCrossMingw dependsMingw dependsNoQtMingw
    bitcoindMingwNoGui bitcoindMingwGui
    mingwCrtStdenv mingwCrt
    bitcoindMingw packagedMingw
    nsisGcc14 nsis osslsigncode214;
  inherit src sourceDistArchive noncodesignedSha256sums;
} // pkgs.lib.optionalAttrs signedFlow {
  inherit (darwin) signedDarwinX86 signedDarwinArm64;
  inherit (win64) signedMingw;
  inherit detachedSigs codesignaturesArchive sha256sums;
}
