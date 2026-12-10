# Vanilla GNU binutils without nixpkgs' gold tarball, system zlib, or patches.
{ pkgs
, pkgsCross
, pin ? (import ../pins.nix).binutils246
, patches ? [ ]
, compressedDebugSections ? "all"
}:
pkgsCross.stdenv.cc.bintools.bintools.overrideAttrs (old: {
  inherit (pin) version;
  src = pkgs.fetchurl { inherit (pin) url hash; };
  inherit patches;
  # Plain GNU tarball has no gold/Makefile.in (unlike nixpkgs' binutils-with-gold).
  preConfigure = builtins.replaceStrings [ " gold/Makefile.in" ] [ "" ] (old.preConfigure or "");
  passthru = (old.passthru or { }) // { hasGold = false; };
  configureFlags =
    (builtins.filter (f: f != "--with-system-zlib" && f != "--enable-gold")
      (old.configureFlags or [ ]))
    ++ [ "--enable-compressed-debug-sections=${compressedDebugSections}" ];
})
