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

  darwinSdk = pkgs.runCommand "darwin-sdk-xcode-26.1.1-17B100" { } ''
    mkdir $out
    tar -xf ${pkgs.fetchurl {
      url = "https://bitcoincore.org/depends-sources/sdks/Xcode-26.1.1-17B100-extracted-SDK-with-libcxx-headers.tar";
      sha256 = "9600fa93644df674ee916b5e2c8a6ba8dacf631996a65dc922d003b98b5ea3b1";
    }} -C $out
  '';

  crossInputs = [ clangDarwin lldDarwin llvmDarwin ];
  signapple = pkgs.callPackage ./signapple.nix { };

  mkDarwinTarget = { host, arch }:
    let
      dependsNoQt = pkgs.callPackage ../lib/depends.nix {
        inherit common version src darwinSdk crossInputs;
        inherit (pkgs) gcc14Stdenv;
        hostTriple = host;
        buildQt = false;
      };
      depends = pkgs.callPackage ../lib/depends.nix {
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
      inherit dependsNoQt depends bitcoind;
      packaged = bitcoind.dist;
    } // pkgs.lib.optionalAttrs (detachedSigs != null) {
      inherit signed;
    };

  x86 = mkDarwinTarget { host = "x86_64-apple-darwin"; arch = "x86_64"; };
  arm64 = mkDarwinTarget { host = "arm64-apple-darwin"; arch = "arm64"; };
in {
  inherit clangDarwin lldDarwin llvmDarwin darwinSdk signapple;
  dependsNoQtDarwinX86 = x86.dependsNoQt;
  dependsDarwinX86 = x86.depends;
  bitcoindDarwinX86 = x86.bitcoind;
  dependsNoQtDarwinArm64 = arm64.dependsNoQt;
  dependsDarwinArm64 = arm64.depends;
  bitcoindDarwinArm64 = arm64.bitcoind;
} // pkgs.lib.optionalAttrs (detachedSigs != null) {
  signedDarwinX86 = x86.signed;
  signedDarwinArm64 = arm64.signed;
}
