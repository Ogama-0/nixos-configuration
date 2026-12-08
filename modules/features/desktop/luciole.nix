{ ... }:
let
  # Declared on both sides so a host's _toggles.nix can set it from either.
  sharedOptions =
    { lib, ... }:
    {
      options.ogama.desktop.luciole.enable = lib.mkEnableOption "luciole is a replacement for nautilus";
    };
in
{
  flake.featureModules.nixos.luciole =
    {
      inputs,
      config,
      lib,
      ...
    }:
    {
      imports = [
        sharedOptions
      ];
      config = lib.mkIf config.ogama.desktop.luciole.enable ({
        services.gvfs.enable = true; # https://github.com/noctalia-dev/luciole/blob/main/docs/user/installation.md#gvfs-for-trash-and-remote-folders
      });
    };

  flake.featureModules.home.luciole =
    {
      inputs,
      config,
      lib,
      ...
    }:
    {
      # The extra entries instruct the module system and cannot live inside
      # mkIf, so they apply whether or not the feature is enabled. What they
      # pull in only declares options and gates its own behaviour.
      imports = [
        sharedOptions
        inputs.luciole.homeModules.default
      ];

      config = lib.mkIf config.ogama.desktop.luciole.enable ({
        programs.luciole = {
          enable = true;
          settings = {
            browser = {
              view_mode = "grid";
              show_hidden = true;
            };
          };

        };

      });
    };
}
