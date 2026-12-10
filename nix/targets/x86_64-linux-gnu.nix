{ mkLinuxTarget }:

mkLinuxTarget {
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
}
