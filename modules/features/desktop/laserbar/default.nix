{ ... }:
let
  # Declared on both sides so a host's _toggles.nix can set it from either.
  sharedOptions =
    { config, lib, ... }:
    {
      options.ogama.desktop.laserbar.enable = lib.mkOption {
        type = lib.types.bool;
        default = config.ogama.desktop.sway.enable;
        defaultText = lib.literalExpression "config.ogama.desktop.sway.enable";
        description = "the sway laser bar, its panels and widgets";
      };

      # Which output the shell lives on.
      #
      # Everything the bar owns is a single-screen surface: the bar itself,
      # the desktop widgets, the control panel, the toasts. Replicating them
      # per output is not free - the bar alone is two continuously animated
      # layer surfaces with their own shaders - and a second copy of the
      # clock and the music card is clutter rather than a feature.
      #
      # The wallpaper is the deliberate exception and ignores this: it goes
      # on every screen (see qml/desktopwidgets/Wallpaper.qml), and the lock
      # surface covers every screen too, because WlSessionLock is per-output
      # by protocol and a lock that missed one would not be a lock.
      #
      # Empty means "whatever Quickshell.screens lists first", which is what
      # the render fixtures get. A name that is not currently connected falls
      # back to the same thing, so unplugging the laptop panel does not take
      # the shell with it.
      options.ogama.desktop.laserbar.primaryOutput = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "eDP-1";
        description = "output name the bar, widgets, panel and toasts appear on";
      };

      # Absolute directory paths the wallpaper pool is the union of, as a
      # function of the darkman variant. Scanned by
      # qml/desktopwidgets/Wallpaper.qml; see @wallpaperRoots@ in
      # lib/qml-theme.nix.
      #
      # A function and not a plain list, because the pool is variant-dependent
      # by design: the "dark" tree scans the dark root plus the shared one, the
      # "light" tree the light root plus the same shared one. Taking the
      # variant as an argument keeps that split here rather than making every
      # setter repeat it.
      #
      # The default is the in-repo tree this started as. immich-wallpaper.nix
      # overrides it with its own cache when enabled, which is what turns the
      # pool from "files committed to the flake" into "two Immich albums" -
      # with nothing else in the shell aware of the difference.
      options.ogama.desktop.laserbar.wallpaperRoots = lib.mkOption {
        type = lib.types.functionTo (lib.types.listOf lib.types.str);
        default =
          variant:
          map (d: "${config.ogama.identity.homePath}/nixos-configuration/assets/wallpaper/${d}") [
            variant
            "both"
          ];
        defaultText = lib.literalExpression ''variant: [ ".../assets/wallpaper/''${variant}" ".../assets/wallpaper/both" ]'';
        description = "directories the wallpaper pool is read from, per theme variant";
      };
    };
in
{
  flake.featureModules.nixos.laserbar = sharedOptions;

  flake.featureModules.home.laserbar =
    {
      pkgs,
      upkgs,
      lpkgs,
      config,
      lib,
      ...
    }:
    {
      imports = [ sharedOptions ];

      config = lib.mkIf config.ogama.desktop.laserbar.enable (
        let
          allColors = import ../../../../lib/theme-colors.nix;

          # Semantic status colours, per variant. They are NOT one base16 slot: the
          # two palettes disagree about where each hue lives, and several light slots
          # fail their contrast floors outright. The measured values live in
          # lib/palette.nix under `<mode>.status` - edit them there.
          #
          # The alpha prefixes are applied here because QML wants #AARRGGBB: FF for
          # the opaque bands, CC for the muted light column (base05 at 80%).
          palette = import ../../../../lib/palette.nix;

          statusColorsFor =
            variant:
            let
              st = palette.${variant}.status;
              opaque = c: "#FF" + builtins.substring 1 6 c;
            in
            {
              upColor = opaque st.up;
              degradedColor = opaque st.degraded;
              downColor = opaque st.down;
              mutedColor =
                if variant == "light" then "#CC" + builtins.substring 1 6 st.muted else opaque st.muted;
            };

          # The capsule is a light plate with a near-black outline in both variants,
          # which means reading from opposite ends of the palette depending on polarity
          # rather than from one fixed slot.
          capsuleColorsFor =
            variant:
            let
              c = allColors.${variant};
            in
            if variant == "light" then
              {
                capsuleFill = "#F2${c.base00}";
                capsuleInk = "#FF${c.base05}";
              }
            else
              {
                capsuleFill = "#F2${c.base05}";
                capsuleInk = "#FF${c.base00}";
              };

          # Messages' identity-hue pool: one accent slot per contact, hashed from the
          # phone number so a person keeps one colour forever.
          #
          # Not the same slots in both variants. Horizon light's base0A is #FBE0D9 -
          # near-white - and initials painted in it disappear into the cream sheet, so
          # light gets seven slots and dark gets eight. Dropping it from both instead
          # would cost dark a perfectly good yellow for a problem it does not have.
          msgHuesFor =
            variant:
            let
              c = allColors.${variant};
              opaque = v: "#FF" + v;
              slots =
                if variant == "light" then
                  [
                    c.base08
                    c.base09
                    c.base0B
                    c.base0C
                    c.base0D
                    c.base0E
                    c.base0F
                  ]
                else
                  [
                    c.base08
                    c.base09
                    c.base0A
                    c.base0B
                    c.base0C
                    c.base0D
                    c.base0E
                    c.base0F
                  ];
            in
            {
              msgHues = builtins.concatStringsSep "," (map opaque slots);
            };

          # THE accent for everything that is not the bar, per variant. One value,
          # and lib/qml-theme.nix fans it out to @uiAccent@, @tempColor@,
          # @msgAccent@ and @accentLineColor@ - so this is the single line that
          # decides the desktop's second colour.
          #
          # Read from palette.nix rather than from a base16 slot, because no one
          # slot means this in both variants: base0D is the blue in dark and a
          # crimson in light. See the `accent` blocks there.
          accentFor = variant: "#FF" + builtins.substring 1 6 palette.${variant}.accent;

          # Equal to accentFor now; kept because its consumers are named for it and
          # because the two were different values while the accent was green, which
          # measured 1.24:1 as a 3px line on the cream sheet. See lib/palette.nix.
          accentLineFor = variant: "#FF" + builtins.substring 1 6 palette.${variant}.accentLine;

          # Ink ON an accent fill: base00 in BOTH variants, which only looks like a
          # simplification. Dark's accent is a bright blue and wants black on it;
          # light's is a deep navy and wants the cream ground on it - and base00 is
          # black in one palette and cream in the other.
          #
          # This was base07 in light when the accent was base0B, a pale mint that
          # needed near-black ink. Against the navy, near-black is near-invisible,
          # so it moved when the accent did.
          onAccentInkFor = variant: "#FF${allColors.${variant}.base00}";

          # Built from the profile so the tailnet hostnames are never hardcoded in QML.
          #
          # `config.ogama.server.domain`, one level, from either side. host/profiles.nix builds
          # every profile as `base // (extra base)`; cfg-perso's extra sets
          # `server = cfg-server`, and cfg-server's own base already carries `domain`,
          # so `config.ogama.server.domain` is "ogama.me" from the personal profile and
          # `config.ogama.server.domain` is the same string from the server one.
          #
          # This said `.server.server` for a while, with a comment arguing the doubling
          # was deliberate. It is not: cfg-perso.server has no `server` attribute at
          # all (check with `nix eval --impure --expr 'builtins.attrNames (import
          # ./host/profiles.nix).cfg-perso.server'`), so that form simply threw.
          serverDomain = config.ogama.server.domain;

          statusApiUrl = "http://status.tail.${serverDomain}/api/v1/endpoints/statuses";
          metricsApiUrl = "http://metrics.tail.${serverDomain}/api/v1/query";

          # Lockscreen theming reuses the same @token@ substitution and the same
          # `allColors` palette as the bar; what differs is that each variant renders
          # its own component and artwork (see lockFor below).
          qmlTheme = import ../../../../lib/qml-theme.nix;

          treeLink = import ../../../../lib/quickshell-tree-link.nix { inherit pkgs; };

          systemctlBin = "${pkgs.systemd}/bin/systemctl";
          # The session's own sway, not pkgs.sway, so this pulls nothing extra into
          # the closure. See lib/swayfx.nix.
          swaymsgBin = "${import ../../../../lib/swayfx.nix pkgs}/bin/swaymsg";
          corptaFontPath = "${config.home.homeDirectory}/nixos-configuration/assets/fonts/Corpta-DEMO.otf";

          themeFor =
            variant:
            qmlTheme (
              {
                colors = allColors.${variant};
                laserColor = if variant == "light" then "#FFFFFF" else "#000000";
                wallpaperRoots = lib.concatStringsSep " " (config.ogama.desktop.laserbar.wallpaperRoots variant);
                # Which output everything but the wallpaper and the lock surface
                # appears on. See the option for why that is one name and not
                # a per-screen replication.
                primaryOutput = config.ogama.desktop.laserbar.primaryOutput;
                inherit
                  systemctlBin
                  swaymsgBin
                  corptaFontPath
                  statusApiUrl
                  metricsApiUrl
                  ;
                # The control panel's idle tile writes this file and sway-idle.nix
                # guards every timeout command on its absence. Read off the
                # option rather than spelled here, so the two sides cannot
                # drift - an absent flag file reads as "idle management is on",
                # so a rename would fail silently in the permissive direction.
                idleInhibitFlag = config.ogama.desktop.swayIdle.inhibitFlagName;
                lockscreenImage = "${config.home.homeDirectory}/nixos-configuration/assets/lockscreen/nausicaa.png";
                # The one line that decides the desktop's second colour. qml-theme.nix
                # derives @uiAccent@, @tempColor@ and @msgAccent@ from it.
                # The one non-colour token: which way up this tree is. Only the
                # standby screen reads it, because it is the only surface that
                # builds its own ground out of the album instead of taking one
                # from the palette - see qml/standby/AuroraBackground.qml.
                themeIsLight = if variant == "light" then "true" else "false";
                accent = accentFor variant;
                onAccentInk = onAccentInkFor variant;
                accentLineColor = accentLineFor variant;
                whereAmIBin = "${pkgs.geoclue2}/libexec/geoclue-2.0/demos/where-am-i";
                # Both variants are nearly opaque, and dark learned this the same way
                # @cardBg@'s consumers did. At 80% a bright window underneath - a
                # terminal, a white page - read straight through the panel and sat
                # behind the notification text. The beam showing through was never worth
                # that; what sells the glass is the border and the sheen, not the alpha.
                #
                # base01, not base00, in dark. base00 IS black, and a 94%-black sheet on
                # a black wallpaper has no edges - the panel vanished and left its own
                # internal dividers floating in space. base01 is the next step up the
                # ramp and reads as a surface on any ground.
                sheetBg =
                  if variant == "light" then "#F2${allColors.light.base00}" else "#EF${allColors.dark.base00}";
              }
              // statusColorsFor variant
              // capsuleColorsFor variant
              // msgHuesFor variant
            );

          themedQmlFile = variant: path: {
            text = themeFor variant (builtins.readFile path);
          };

          lockVariant = variant: lockComponent: image: {
            text = qmlTheme {
              inherit systemctlBin corptaFontPath;
              colors = allColors.${variant};
              laserColor = if variant == "light" then "#FFFFFF" else "#000000";
              lockscreenImage = image;
            } (builtins.readFile lockComponent);
          };
        in
        {
          home.packages = [
            lpkgs.quickshell-multimedia
            pkgs.curl
            pkgs.cava
            pkgs.imagemagick
            # Messages shells out to both, and MobileModel.sendFile has been relying
            # on zenity being here by accident since it was written. Declared now:
            # a file picker that is missing fails as a silently cancelled dialog,
            # which looks exactly like the user changing their mind.
            pkgs.zenity
            pkgs.wl-clipboard-rs
          ];

          xdg.configFile =
            let
              cavaConf = ''
                [general]
                bars = 20
                framerate = 60
                sensitivity = 195

                [input]
                method = pipewire
                source = auto

                [smoothing]
                noise_reduction = 30

                [output]
                method = raw
                raw_target = /dev/stdout
                data_format = ascii
                ascii_max_range = 100
                bar_delimiter = 59
                frame_delimiter = 10
              '';

              # The repo-root QML tree, shared with the greeter (which installs its
              # own corner of it from modules/features/desktop/greeter.nix).
              qmlRoot = ../../../../qml;
              qmlRootStr = toString qmlRoot + "/";
              qmlRel = p: lib.removePrefix qmlRootStr (toString p);

              # Walked, not enumerated. Every .qml under qml/ lands in both themed
              # trees at the same relative path, so adding a component is adding a
              # file. The hand-written list this replaces had to be edited twice for
              # every new file, and a forgotten entry failed at runtime as "X is not
              # a type" with a perfectly green `nix flake check`.
              #
              # Two exclusions, both load-bearing:
              #
              #   - greeter/ is installed into /etc/greeter by the NixOS module,
              #     because the greetd user cannot read /home. It shares the palette
              #     with this tree and nothing else.
              #   - lockscreen/Lock{Dark,Light}.qml are two deliberately different
              #     designs behind ONE installed Lock.qml - shell.qml instantiates
              #     `Lock`, and which design that is comes from the variant. Letting
              #     the walk install them under their own names would put the dark
              #     lockscreen in the light tree.
              installable =
                p:
                let
                  rel = qmlRel p;
                in
                lib.hasSuffix ".qml" rel
                && !(lib.hasPrefix "greeter/" rel)
                && !(builtins.elem rel [
                  "lockscreen/LockDark.qml"
                  "lockscreen/LockLight.qml"
                ]);

              qmlFiles = lib.filter installable (lib.filesystem.listFilesRecursive qmlRoot);

              # Each variant gets its own lockscreen artwork: dark uses the Arcane/Jinx
              # piece (see LockDark.qml), light keeps the original Nausicaa/snow
              # treatment (see LockLight.qml) - they are deliberately different
              # designs, not the same skin recoloured.
              lockFor = {
                dark =
                  lockVariant "dark" (qmlRoot + "/lockscreen/LockDark.qml")
                    "${config.home.homeDirectory}/nixos-configuration/assets/lockscreen/dark-lockscreen-arcane-jinx.jpeg";
                light = lockVariant "light" (
                  qmlRoot + "/lockscreen/LockLight.qml"
                ) "${config.home.homeDirectory}/nixos-configuration/assets/lockscreen/nausicaa.png";
              };

              treeFor =
                variant:
                let
                  d = "quickshell/widgets-${variant}";
                in
                {
                  # Music.qml and MusicWidget.qml resolve cava as
                  # Quickshell.shellDir + "/cava.conf", so each tree needs its own
                  # copy; shellDir makes that automatic.
                  "${d}/cava.conf".text = cavaConf;
                  "${d}/lockscreen/Lock.qml" = lockFor.${variant};
                }
                // lib.listToAttrs (
                  map (p: lib.nameValuePair "${d}/${qmlRel p}" (themedQmlFile variant p)) qmlFiles
                );
            in
            treeFor "dark" // treeFor "light";

          # `quickshell -c widgets` resolves through this symlink, which darkman
          # repoints on every sunrise/sunset. It must NOT be an xdg.configFile entry:
          # that would make it a read-only store symlink darkman could not replace.
          # Seeded to the dark tree; darkman corrects it on its next run.
          #
          # The link is made by lib/quickshell-tree-link.nix rather than a bare
          # `ln -sfn`, because on the first application of this change widgets/ is
          # still a real directory and `ln -sfn` would link *into* it. See that file.
          # Only link when `widgets` is not already a symlink: darkman owns which tree
          # it points at, and relinking unconditionally would point a daytime desktop
          # at the dark tree and force a second quickshell restart on every switch.
          # The repair path still runs on first application, when it is a real
          # directory rather than a symlink.
          home.activation.quickshellThemeTree = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            if [ ! -L "${config.xdg.configHome}/quickshell/widgets" ]; then
              run ${treeLink} "${config.xdg.configHome}/quickshell/widgets-dark" "${config.xdg.configHome}/quickshell/widgets"
            fi
          '';

          systemd.user.services.quickshell-widgets = {
            Unit = {
              Description = "Quickshell desktop widgets (clock, Paris weather, media player)";
              After = [ "graphical-session.target" ];
              PartOf = [ "graphical-session.target" ];
            };
            Service = {
              ExecStart = "${lpkgs.quickshell-multimedia}/bin/quickshell -c widgets";
              Restart = "on-failure";
            };
            Install = {
              WantedBy = [ "graphical-session.target" ];
            };
          };
        }
      );
    };
}
