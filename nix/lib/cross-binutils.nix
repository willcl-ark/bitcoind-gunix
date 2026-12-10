# Vanilla GNU binutils without nixpkgs' gold tarball, system zlib, or patches.
{ pkgs
, pkgsCross
, version ? "2.46.0"
, src ? pkgs.fetchurl {
    url = "mirror://gnu/binutils/binutils-2.46.0.tar.bz2";
    hash = "sha256-DzFSYyoqnOBm8glj6btAr3z4W5tsQJ7Ykv0GduhOzRI=";
  }
, patches ? [ ]
, compressedDebugSections ? "all"
}:
pkgsCross.stdenv.cc.bintools.bintools.overrideAttrs (old: {
  inherit version src patches;
  # Plain GNU tarball has no gold/Makefile.in (unlike nixpkgs' binutils-with-gold).
  preConfigure = builtins.replaceStrings [ " gold/Makefile.in" ] [ "" ] (old.preConfigure or "");
  passthru = (old.passthru or { }) // { hasGold = false; };
  configureFlags =
    (builtins.filter (f: f != "--with-system-zlib" && f != "--enable-gold")
      (old.configureFlags or [ ]))
    ++ [ "--enable-compressed-debug-sections=${compressedDebugSections}" ];
})
