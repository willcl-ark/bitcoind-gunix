{ pkgs ? import <nixpkgs> {}
}:

let
  release = import ./nix/release.nix;
  inherit (release) version sourceDateEpoch;

  src = pkgs.fetchurl {
    name = "bitcoin-${version}.tar.gz";
    inherit (release.src) url hash;
  };

  buildSystem = pkgs.stdenv.hostPlatform.system;

  signedFlow = release.detachedSigs != null;
  detachedSigs = if !signedFlow then null else pkgs.fetchgit {
    inherit (release.detachedSigs) url rev hash;
    leaveDotGit = true;
  };
  common = pkgs.callPackage ./nix/lib/common.nix { };

  codesignaturesArchive = if !signedFlow then null else
    import ./nix/lib/codesignatures.nix
      { inherit (pkgs) runCommand git; inherit (common) gzip6; }
      {
        name = "bitcoin-${version}-codesignatures-${version}.tar.gz";
        src = detachedSigs;
      };

  sourceDistArchive = pkgs.callPackage ./nix/lib/source-dist-archive.nix { inherit (common) gzip6; } {
    inherit version src;
  };

  aarch64 = import ./nix/aarch64-linux-gnu/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch; };
  riscv64 = import ./nix/riscv64-linux-gnu/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch; };
  armhf   = import ./nix/arm-linux-gnueabihf/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch; };
  ppc64   = import ./nix/powerpc64-linux-gnu/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch; };
  x86     = import ./nix/x86_64-linux-gnu/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch; };
  darwin  = import ./nix/darwin/toolchain.nix { inherit pkgs common version src sourceDateEpoch detachedSigs; };
  win64   = import ./nix/win64/toolchain.nix { inherit pkgs common version src buildSystem sourceDateEpoch detachedSigs; };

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
  inherit (darwin) clangDarwin lldDarwin llvmDarwin darwinSdk dependsNoQtDarwinX86 dependsNoQtDarwinArm64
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
