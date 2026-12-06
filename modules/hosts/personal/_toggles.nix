# What this host runs.
#
# Imported by BOTH this host's NixOS and Home Manager entry modules, so a
# feature is switched on in one place regardless of which side implements it.
# That only works for options declared on both sides, which is why this file
# carries `enable` flags and nothing else — anything side-specific (a port, a
# subdomain, a quota) is set in that side's entry module, where it is declared.
#
# _-prefixed: it is a plain attrset of option values, not a flake-parts module,
# so import-tree must not pick it up.
{
  ogama.core = {
    nh.system.enable = true;
    utilities.enable = true;
    sh.enable = true;
    git.enable = true;
    keyboard.enable = true;
    nixGc.enable = true;
  };

  ogama.system = {
    docker.enable = true;
    earlyoom.enable = true;
    geoclue.enable = true;
    kdeconnect.enable = true;
    localsend.enable = true;
    mounting.enable = true;
    nvidia.enable = false;
    printer.enable = true;
    steam.enable = true;
    stream.enable = true;
    samba.client.enable = true;
    tailscale.enable = true;
    howdy.enable = true; # broken
    vm.enable = false;

  };

  ogama.dev = {
    zellij.enable = true;
    gns3.enable = false;
    helix.enable = true;
    vim.enable = true;
    zed.enable = true;
  };

  ogama.server = {
    calendarSync.enable = true;
    contactsSync.enable = true;
    wakapi.client.enable = true;
    opencloud.client.enable = true;
  };

  ogama.desktop = {
    # The compositor. Turning it on brings the whole rig with it: sway-effects,
    # sway-idle, laserbar, gammastep, vicinae and swaylock each default to this
    # flag, so dropping any one of them is one `false` rather than an edit to an
    # imports list.
    sway.enable = true;

    alacritty.enable = true;
    darkman.enable = true;
    firefox.enable = true;
    font.enable = true;
    gtk.enable = true;
    thunderbird.enable = true;

    # Automatic output layout on hotplug. The profiles - which is to say
    # where the external screen sits - are in
    # modules/features/desktop/kanshi.nix.
    kanshi.enable = true;

    # The built-in panel. Everything but the wallpaper and the lock surface
    # lives here, so plugging a monitor in does not duplicate the bar, the
    # clock, the music card or the toasts onto it.
    laserbar.primaryOutput = "eDP-1";

    # The wallpaper pool comes from three Immich albums on oserv, mirrored into
    # ~/.local/share/wallpapers by a user timer, rather than from files
    # committed into assets/wallpaper/. Album names are the module's defaults.
    immichWallpaper.enable = true;
  };
}
