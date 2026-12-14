{ pkgs ? import <nixpkgs> { } }:

let
  inherit (pkgs) lib;
  release = import ./nix/release.nix;
  inherit (release) version sourceDateEpoch;

  buildSystem = pkgs.stdenv.hostPlatform.system;
  common = pkgs.callPackage ./nix/lib/common.nix { };

  src = pkgs.fetchurl {
    name = "bitcoin-${version}.tar.gz";
    inherit (release.src) url hash;
  };

  # Fixed-output slice of depends/ and src/ipc/libmultiprocess under a
  # version-independent prefix so releases with identical depends/ hit /nix/store
  # cache for every per-package depends derivation without ca-derivations.
  dependsSrc = pkgs.runCommand "bitcoin-depends-src" {
    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = release.dependsSrcHash;
  } ''
    mkdir -p "$out/bitcoin"
    tar --strip-components=1 -xzf ${src} -C "$out/bitcoin" \
      bitcoin-${version}/depends \
      bitcoin-${version}/src/ipc/libmultiprocess
  '';

  signedFlow = release.detachedSigs != null;
  detachedSigs = if !signedFlow then null else pkgs.fetchgit {
    inherit (release.detachedSigs) url rev hash;
    leaveDotGit = true;
  };

  sourceDistArchive = pkgs.callPackage ./nix/lib/source-dist-archive.nix { inherit (common) gzip6; } {
    inherit version src;
  };

  codesignaturesArchive = if !signedFlow then null else
    pkgs.callPackage ./nix/lib/codesignatures.nix { inherit (common) gzip6; } {
      name = "bitcoin-${version}-codesignatures-${version}.tar.gz";
      src = detachedSigs;
    };

  mkLinuxTarget = import ./nix/lib/linux-target.nix {
    inherit pkgs common version src dependsSrc buildSystem sourceDateEpoch;
  };

  darwin = import ./nix/targets/darwin {
    inherit pkgs common version src dependsSrc sourceDateEpoch detachedSigs;
  };

  targets = {
    x86_64-linux-gnu = import ./nix/targets/x86_64-linux-gnu.nix { inherit mkLinuxTarget; };
    aarch64-linux-gnu = import ./nix/targets/aarch64-linux-gnu.nix { inherit pkgs buildSystem mkLinuxTarget; };
    arm-linux-gnueabihf = import ./nix/targets/arm-linux-gnueabihf.nix { inherit pkgs mkLinuxTarget; };
    powerpc64-linux-gnu = import ./nix/targets/powerpc64-linux-gnu.nix { inherit pkgs mkLinuxTarget; };
    riscv64-linux-gnu = import ./nix/targets/riscv64-linux-gnu.nix { inherit mkLinuxTarget; };
    inherit (darwin) x86_64-apple-darwin arm64-apple-darwin;
    x86_64-w64-mingw32 = import ./nix/targets/win64 {
      inherit pkgs common version src dependsSrc buildSystem sourceDateEpoch detachedSigs;
    };
  };

  # Published artifacts in Guix's all.SHA256SUMS order (hosts alphabetically,
  # dist-archive between arm64-apple-darwin and powerpc64-linux-gnu, signed first per host).
  artifactTable = [
    { file = "${targets.aarch64-linux-gnu.packaged}/bitcoin-${version}-aarch64-linux-gnu-debug.tar.gz"; }
    { file = "${targets.aarch64-linux-gnu.packaged}/bitcoin-${version}-aarch64-linux-gnu.tar.gz"; }

    { file = "${targets.arm-linux-gnueabihf.packaged}/bitcoin-${version}-arm-linux-gnueabihf-debug.tar.gz"; }
    { file = "${targets.arm-linux-gnueabihf.packaged}/bitcoin-${version}-arm-linux-gnueabihf.tar.gz"; }

    { signed = true; file = "${targets.arm64-apple-darwin.signed}/bitcoin-${version}-arm64-apple-darwin.tar.gz"; }
    { signed = true; file = "${targets.arm64-apple-darwin.signed}/bitcoin-${version}-arm64-apple-darwin.zip"; }
    { file = "${targets.arm64-apple-darwin.packaged}/bitcoin-${version}-arm64-apple-darwin-codesigning.tar.gz"; }
    { file = "${targets.arm64-apple-darwin.packaged}/bitcoin-${version}-arm64-apple-darwin-unsigned.tar.gz"; }
    { file = "${targets.arm64-apple-darwin.packaged}/bitcoin-${version}-arm64-apple-darwin-unsigned.zip"; }

    { signed = true; file = codesignaturesArchive; }
    { file = sourceDistArchive; }

    { file = "${targets.powerpc64-linux-gnu.packaged}/bitcoin-${version}-powerpc64-linux-gnu-debug.tar.gz"; }
    { file = "${targets.powerpc64-linux-gnu.packaged}/bitcoin-${version}-powerpc64-linux-gnu.tar.gz"; }

    { file = "${targets.riscv64-linux-gnu.packaged}/bitcoin-${version}-riscv64-linux-gnu-debug.tar.gz"; }
    { file = "${targets.riscv64-linux-gnu.packaged}/bitcoin-${version}-riscv64-linux-gnu.tar.gz"; }

    { signed = true; file = "${targets.x86_64-apple-darwin.signed}/bitcoin-${version}-x86_64-apple-darwin.tar.gz"; }
    { signed = true; file = "${targets.x86_64-apple-darwin.signed}/bitcoin-${version}-x86_64-apple-darwin.zip"; }
    { file = "${targets.x86_64-apple-darwin.packaged}/bitcoin-${version}-x86_64-apple-darwin-codesigning.tar.gz"; }
    { file = "${targets.x86_64-apple-darwin.packaged}/bitcoin-${version}-x86_64-apple-darwin-unsigned.tar.gz"; }
    { file = "${targets.x86_64-apple-darwin.packaged}/bitcoin-${version}-x86_64-apple-darwin-unsigned.zip"; }

    { file = "${targets.x86_64-linux-gnu.packaged}/bitcoin-${version}-x86_64-linux-gnu-debug.tar.gz"; }
    { file = "${targets.x86_64-linux-gnu.packaged}/bitcoin-${version}-x86_64-linux-gnu.tar.gz"; }

    { signed = true; file = "${targets.x86_64-w64-mingw32.signed}/bitcoin-${version}-win64-setup.exe"; }
    { signed = true; file = "${targets.x86_64-w64-mingw32.signed}/bitcoin-${version}-win64.zip"; }
    { file = "${targets.x86_64-w64-mingw32.packaged}/bitcoin-${version}-win64-codesigning.tar.gz"; }
    { file = "${targets.x86_64-w64-mingw32.packaged}/bitcoin-${version}-win64-debug.zip"; }
    { file = "${targets.x86_64-w64-mingw32.packaged}/bitcoin-${version}-win64-setup-unsigned.exe"; }
    { file = "${targets.x86_64-w64-mingw32.packaged}/bitcoin-${version}-win64-unsigned.zip"; }
  ];

  mkSha256sums = pkgs.callPackage ./nix/lib/sha256sums.nix { };

  noncodesignedSha256sums = mkSha256sums {
    name = "noncodesigned.SHA256SUMS";
    files = map (a: a.file) (builtins.filter (a: !(a.signed or false)) artifactTable);
  };

  sha256sums = if !signedFlow then null else mkSha256sums {
    name = "all.SHA256SUMS";
    files = map (a: a.file) artifactTable;
  };
  nativePackage = {
    x86_64-linux = targets.x86_64-linux-gnu.packaged;
    aarch64-linux = targets.aarch64-linux-gnu.packaged;
  }.${buildSystem};

  # GC root pinning all cross toolchains, dependsSrc, and per-package depends caches.
  cachePaths =
    [ src dependsSrc ]
    ++ lib.concatMap (t:
      [ t.dependsNoQt t.depends ]
      ++ builtins.attrValues t.dependsPackages
      ++ builtins.attrValues (lib.filterAttrs
        (n: v: lib.isDerivation v && (signedFlow || (n != "signapple" && n != "osslsigncode")))
        t.toolchain)
    ) (builtins.attrValues targets);

  cache = pkgs.writeText "bitcoin-gunix-cache-${version}"
    (lib.concatMapStringsSep "\n" toString cachePaths + "\n");

  # GC root pinning the 21 non-codesigned release artifacts (source-archive + all 8
  # packaged target directories) so a later `just codesign` stays instant across GC.
  noncodesignedArtifacts = pkgs.writeText "bitcoin-gunix-noncodesigned-artifacts-${version}"
    (lib.concatMapStringsSep "\n" toString (
      [ sourceDistArchive ] ++ map (t: t.packaged) (builtins.attrValues targets)
    ) + "\n");
in {
  packages = {
    default = nativePackage;
    inherit cache;
    noncodesigned-artifacts = noncodesignedArtifacts;
    noncodesigned-sha256sums = noncodesignedSha256sums;
    source-archive = sourceDistArchive;

    x86_64-linux-gnu = targets.x86_64-linux-gnu.packaged;
    aarch64-linux-gnu = targets.aarch64-linux-gnu.packaged;
    arm-linux-gnueabihf = targets.arm-linux-gnueabihf.packaged;
    powerpc64-linux-gnu = targets.powerpc64-linux-gnu.packaged;
    riscv64-linux-gnu = targets.riscv64-linux-gnu.packaged;
    x86_64-apple-darwin = targets.x86_64-apple-darwin.packaged;
    arm64-apple-darwin = targets.arm64-apple-darwin.packaged;
    x86_64-w64-mingw32 = targets.x86_64-w64-mingw32.packaged;
  } // lib.optionalAttrs signedFlow {
    inherit sha256sums;
    codesignatures = codesignaturesArchive;
    x86_64-apple-darwin-signed = targets.x86_64-apple-darwin.signed;
    arm64-apple-darwin-signed = targets.arm64-apple-darwin.signed;
    x86_64-w64-mingw32-signed = targets.x86_64-w64-mingw32.signed;
  };

  legacyPackages = {
    inherit targets src version;
  } // lib.optionalAttrs signedFlow {
    inherit detachedSigs;
  };
}
