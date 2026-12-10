{ pkgs, common, version, src, buildSystem, sourceDateEpoch }:

let
  mkLinuxCrossTarget = import ../lib/linux-cross-target.nix {
    inherit pkgs common version src buildSystem sourceDateEpoch;
  };

  aarch64 = mkLinuxCrossTarget {
    triple = "aarch64-linux-gnu";
    pnameSuffix = "aarch64";
    pkgsCrossOverlays = pkgs.lib.optionals (buildSystem == "aarch64-linux") [
      (import ./trivial-cross-overlay.nix)
    ];
    # Filter nixpkgs' --with-arch=armv8-a so gcc doesn't record -march in DW_AT_producer.
    gccFilterFlags = [ "--with-arch=armv8-a" ];
    gccArchFlags = [ "--enable-standard-branch-protection=yes" ];
    stripTargetExtraFlags = [ "-march=armv8-a " ];
    stripCcWrapperFlags = [
      "-fno-omit-frame-pointer -mno-omit-leaf-frame-pointer"
      "-march=armv8-a"
    ];
    debugCanonMap = false;
  };
in {
  dependsAarch64 = aarch64.depends;
  dependsNoQtAarch64 = aarch64.dependsNoQt;
  bitcoindAarch64 = aarch64.bitcoind;
  bitcoindNoGuiAarch64 = aarch64.bitcoindNoGui;
  bitcoindGuiAarch64 = aarch64.bitcoindGui;
  packagedAarch64 = aarch64.packaged;
  inherit (aarch64) crossGlibc231 crossGuixGcc crossGuixGccNoFp;
}
