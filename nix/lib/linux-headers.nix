{ pkgs, pkgsCross, pin ? (import ../pins.nix).linuxHeaders }:
# Header version leaks into .dbg enum DIEs, so pin to Guix's exact 6.1.x release.
pkgsCross.linuxHeaders.overrideAttrs (_: {
  inherit (pin) version;
  src = pkgs.fetchurl { inherit (pin) url hash; };
})
