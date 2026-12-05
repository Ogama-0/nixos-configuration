# The y13 profile: server watcher box, NixOS + Home Manager.
#
# This is the only flake-parts module in the directory. Everything else here is
# a plain NixOS or Home Manager module in a _-prefixed file, invisible to
# import-tree and referenced by path below.
{
  config,
  inputs,
  pkgs,
  upkgs,
  lpkgs,
  system,
  ...
}:
{
  flake.nixosConfigurations.y13 = inputs.nixpkgs.lib.nixosSystem {
    inherit system;
    specialArgs = { inherit inputs lpkgs upkgs; };
    modules = [
      config.flake.nixosModules.featuresNixos
      ./_configuration.nix
      inputs.sops-nix.nixosModules.sops
    ];
  };

  flake.homeConfigurations.y13 = inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = {
      wakatime-ls = inputs.wakatime-ls.packages.${pkgs.system}.default;
      inherit inputs pkgs lpkgs;
    };
    modules = [
      config.flake.homeModules.featuresHome
      ./_home.nix
      inputs.sops-nix.homeManagerModules.sops
    ];
  };
}
