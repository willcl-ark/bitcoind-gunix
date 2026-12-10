{
  description = "bitcoind-gunix: reproduce Bitcoin Core Guix release artifacts in Nix";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      evalSystem = system: import ./default.nix {
        pkgs = import nixpkgs { inherit system; };
      };
    in {
      packages = forAllSystems (system: (evalSystem system).packages);
      legacyPackages = forAllSystems (system: (evalSystem system).legacyPackages);
    };
}
