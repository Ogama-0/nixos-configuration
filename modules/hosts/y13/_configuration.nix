{ config, pkgs, ... }:

{
  imports = [
    ./_toggles.nix
    ./_users.nix

    ./_hardware-configuration.nix
  ];

  ogama.identity = {
    user = "ogama";
    mail = "oscar.cornut@gmail.com";
    sshPubkey = "AAAAC3NzaC1lZDI1NTE5AAAAILaKjKo1kaGVYdA5U6kvrjhDj1T3tp04CmiZE3YmA7id";
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "y13";
  time.timeZone = "Europe/Paris";

  networking.firewall = {
    enable = true;
    allowPing = true;
  };

  environment.systemPackages = with pkgs; [
    nano
  ];

  nix.settings.allowed-users = [
    "@wheel"
    "${config.ogama.identity.user}"
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  system.stateVersion = "25.05";
}
