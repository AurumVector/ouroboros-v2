{
  description = "Ouroboros — Declarative NixOS workstation for cybersecurity research, digital forensics, and reproducible infrastructure.";

  inputs = {
    nixpkgs.url      = "github:NixOS/nixpkgs/nixos-26.05";
    impermanence.url = "github:nix-community/impermanence";
  };
  
  outputs = { self, nixpkgs, impermanence, ... }@inputs: {
    nixosConfigurations.ouroboros = nixpkgs.lib.nixosSystem {
      system      = "x86_64-linux";
      specialArgs = { inherit inputs self; };
      modules = [
        { nixpkgs.config.allowUnfree = true; }
        impermanence.nixosModules.impermanence
        ./hosts/ouroboros/default.nix
      ];
    };
  };
}




