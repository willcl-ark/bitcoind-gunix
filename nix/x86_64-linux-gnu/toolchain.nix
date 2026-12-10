{ pkgs, common, version, src, buildSystem, sourceDateEpoch }:

let
  mkLinuxCrossTarget = import ../lib/linux-cross-target.nix {
    inherit pkgs common version src buildSystem sourceDateEpoch;
  };

  x86 = mkLinuxCrossTarget {
    triple = "x86_64-linux-gnu";
    pnameSuffix = "x86_64";
    glibcConfigureFlags = [ "--enable-cet" ];
    gccConfigureFlags = [
      "--enable-standard-branch-protection=yes"
      "--enable-cet=yes"
    ];
    # Prevent gas from emitting relaxable R_X86_64_GOTPCRELX in libgcc/libstdc++.
    gccTargetExtraFlags = "-Wa,-mrelax-relocations=no";
    stripCcWrapperFlags = [ "-fno-omit-frame-pointer -mno-omit-leaf-frame-pointer" ];
    distsrcChroot = true;
  };
in {
  inherit (x86) depends dependsNoQt bitcoind bitcoindNoGui bitcoindGui packaged;
  crossGlibc231X86 = x86.crossGlibc231;
  crossGuixGccX86 = x86.crossGuixGcc;
  crossGuixGccX86NoFp = x86.crossGuixGccNoFp;
}
