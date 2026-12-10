{ pkgs, mkLinuxTarget }:

let
  gawkPin = (import ../pins.nix).gawk;
  # Pin gawk 5.3.0: gcc's config/arm/parsecpu.awk iterates an awk array in hash
  # order to emit arm-cpu-data tables baked into crtbegin/crtend .rodata.
  gawk530 = pkgs.gawk.overrideAttrs (o: {
    inherit (gawkPin) version;
    src = pkgs.fetchurl { inherit (gawkPin) url sha256; };
    configureFlags = (o.configureFlags or [ ]) ++ [ "ac_cv_prog_cc_c23=no" ];
    env = (o.env or { }) // { NIX_CFLAGS_COMPILE = "-std=gnu17"; };
  });
in
mkLinuxTarget {
  triple = "arm-linux-gnueabihf";
  pnameSuffix = "armhf";
  gccArchFlags = [ "--with-arch=armv7-a" "--with-mode=thumb" "--with-fpu=neon" ];
  gccNativeInputs = [ gawk530 ];
  # Match Guix's glibc shared-object section counts (BFD section ids order ld's ARM stubs).
  glibcStripSharedSections = [ ".ARM.extab" ];
  glibcStripSharedFiles = [ "libc.so.6" "libpthread.so.0" ];
  extraCXXFLAGS = "-Wno-psabi";
}
