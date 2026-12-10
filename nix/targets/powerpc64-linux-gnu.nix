{ pkgs, mkLinuxTarget }:

let
  # nixpkgs rejects bare "gnu" ABI on big-endian powerpc64; Guix uses ELFv1 ("gnu").
  nixpkgsPpc64 = pkgs.applyPatches {
    name = "nixpkgs-ppc64-gnu-abi";
    src = pkgs.path;
    patches = [ ../patches/nixpkgs-ppc64-gnu-abi.patch ];
  };
in
mkLinuxTarget {
  triple = "powerpc64-linux-gnu";
  pnameSuffix = "ppc64";
  nixpkgsPath = nixpkgsPpc64;
  # Strip .gnu.attributes so ld's BFD section ids match Guix's long-branch stub order.
  glibcStripSharedSections = [ ".gnu.attributes" ];
}
