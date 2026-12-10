{ pkgs, common, version, src, sourceDateEpoch, detachedSigs }:

let
  llvmPackages = pkgs.llvmPackages_19;

  # Clang resolves its resource dir relative to the binary's realpath; copy bin/
  # and builtin headers into one store path so bare clang works without cc-wrapper.
  clangDarwin = pkgs.runCommand "clang-guix-19.1.7" { } ''
    mkdir -p $out/lib/clang/19
    cp -a ${llvmPackages.clang-unwrapped}/bin $out/bin
    cp -a ${llvmPackages.clang-unwrapped.lib}/lib/clang/19/include \
      $out/lib/clang/19/include
  '';
  lldDarwin = llvmPackages.lld;
  llvmDarwin = llvmPackages.llvm;

  sdkPin = (import ../../pins.nix).darwinSdk;
  darwinSdk = pkgs.runCommand sdkPin.name { } ''
    mkdir $out
    tar -xf ${pkgs.fetchurl { inherit (sdkPin) url sha256; }} -C $out
  '';

  crossInputs = [ clangDarwin lldDarwin llvmDarwin ];
  signapple = pkgs.callPackage ./signapple.nix { };

  toolchain = {
    clang = clangDarwin;
    lld = lldDarwin;
    llvm = llvmDarwin;
    sdk = darwinSdk;
    inherit signapple;
  };

  mkDarwinTarget = { host, arch }:
    let
      dependsNoQt = pkgs.callPackage ../../lib/depends.nix {
        inherit common version src darwinSdk crossInputs;
        inherit (pkgs) gcc14Stdenv;
        hostTriple = host;
        buildQt = false;
      };
      depends = pkgs.callPackage ../../lib/depends.nix {
        inherit common version src darwinSdk crossInputs;
        inherit (pkgs) gcc14Stdenv;
        hostTriple = host;
        buildQt = true;
      };
      bitcoind = pkgs.callPackage ./release.nix {
        inherit common version src sourceDateEpoch depends dependsNoQt crossInputs;
        inherit (pkgs) gcc14Stdenv;
        hostTriple = host;
        pname = "bitcoind-darwin-${arch}";
      };
      signed = pkgs.callPackage ./signed.nix {
        inherit version sourceDateEpoch signapple detachedSigs host arch;
        codesigningTarball = "${bitcoind.dist}/bitcoin-${version}-${host}-codesigning.tar.gz";
      };
    in {
      inherit dependsNoQt depends bitcoind toolchain;
      packaged = bitcoind.dist;
    } // pkgs.lib.optionalAttrs (detachedSigs != null) {
      inherit signed;
    };
in {
  "x86_64-apple-darwin" = mkDarwinTarget { host = "x86_64-apple-darwin"; arch = "x86_64"; };
  "arm64-apple-darwin" = mkDarwinTarget { host = "arm64-apple-darwin"; arch = "arm64"; };
}
