{ pkgs, buildSystem, mkLinuxTarget }:

mkLinuxTarget {
  triple = "aarch64-linux-gnu";
  pnameSuffix = "aarch64";
  pkgsCrossOverlays = pkgs.lib.optionals (buildSystem == "aarch64-linux") [
    (import ./aarch64-trivial-cross-overlay.nix)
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
}
