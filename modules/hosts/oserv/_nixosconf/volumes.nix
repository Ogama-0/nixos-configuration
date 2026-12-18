{ config, ... }:
let
  inherit (config.ogama.server.path) SSD_path HDD_path HDD_app;

  backup = config.ogama.server.path.backup.path;
in
{

  fileSystems."${SSD_path}" = {
    device = "/dev/disk/by-uuid/251634ee-7ca6-4d69-81b4-5348f1dd3ef1";
    fsType = "ext4";
  };

  # sdd merged into one partition spanning the full 3.6T disk, replacing
  # the old sdd1 (hdd-tmp data) + sdd2 (backup, now the zpool below) split.
  fileSystems."${HDD_path}" = {
    device = "/dev/disk/by-uuid/a64279e1-2f2d-49ad-9c8b-bf22fb4442c6";
    fsType = "ext4";
  };

  # zpool "backup" (sda + sdc, stripe). Pool created manually (zpool create
  # is not a NixOS option); import/mount from here on is declarative.
  fileSystems."${backup}" = {
    device = "backup";
    fsType = "zfs";
  };
  # systemd-tmpfiles refuses to resolve a path through a directory whose owner
  # differs from its parent's, unless that parent is root — `fd_is_unsafe_transition`
  # returns false only for a root-owned parent or a same-owner child. It then
  # *silently skips* the rule rather than failing, so the check has to be
  # satisfied for every component of a path, not just the leaf.
  #
  # That is why these three roots are root-owned and the service directories
  # below them are not: one root-owned parent makes every child owner legal,
  # whatever it is. Owning a root as the login user instead poisons the whole
  # subtree — any rule below it for a differently-owned directory becomes a
  # no-op, and the directory only exists at all if someone once made it by
  # hand.
  #
  # Both halves of that have now actually happened here:
  #
  #   - /mnt/backup was owned by the login user, so every borg-owned rule
  #     under it in backup-server.nix was skipped. The tree survived only
  #     because the directories already existed; on 11 November 2026 a switch
  #     tore down the pool import, nothing recreated them, and the job died at
  #     226/NAMESPACE.
  #
  #   - /mnt/hdd was owned by the login user, which silently skipped every
  #     rule under /mnt/hdd/appdata for a service-owned directory. Immich and
  #     OpenCloud never noticed, their directories having been made by hand
  #     before it mattered. Nextcloud (added 29 November 2026) was the first
  #     that needed creating: tmpfiles made /mnt/hdd/appdata/nextcloud but
  #     bailed on its config/ and data/ children, and nextcloud-setup failed
  #     with "config is not owned by user 'nextcloud'". Moving appdata to root
  #     alone did not fix it — it only moved the refused edge up to
  #     /mnt/hdd -> /mnt/hdd/appdata. The chain has to be root from the top.
  #
  # The cost is that the login user can no longer create a *new* top-level
  # directory in /mnt/hdd or /mnt/hdd/appdata without sudo. Everything already
  # inside them (document, share, each service's own directory) keeps its own
  # owner and stays writable exactly as before.
  #
  # Note what this un-skips on the way: the sibling rules under appdata now
  # apply for real, so Immich's directory finally gets the 0700 immich:immich
  # the nixpkgs module always asked for instead of the 0755 immich:users it
  # has carried since 2025. Immich runs as immich and does not care, and
  # nothing else reads that path — the Samba shares live under /mnt/hdd/share.
  #
  # /mnt/ssd is deliberately left to the login user: everything under it is
  # owned by that same user, so there is no transition to refuse. The day a
  # service-owned directory is added there, it needs this same treatment.
  systemd.tmpfiles.rules = [
    "d ${SSD_path} 0755 ${config.ogama.identity.user} users -"
    "d ${HDD_path} 0755 root root -"
    "d ${HDD_app}  0755 root root -"
    "d ${backup}   0755 root root -"
  ];

}
