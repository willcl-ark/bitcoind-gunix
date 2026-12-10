{ mkLinuxTarget }:

mkLinuxTarget {
  triple = "riscv64-linux-gnu";
  pnameSuffix = "riscv64";
  glibcPatches = [ ../patches/glibc-riscv-jumptarget.patch ];
  # Upstream build_linux.sh omits -Wl,--fatal-warnings on riscv64 (boostorg/test#345).
  fatalLinkWarnings = false;
}
