# Automatic output layout on hotplug.
#
# Nothing in sway's own config describes the outputs. Sway *can* (`output
# HDMI-A-1 position ...`), but one `output` line per name cannot express
# "when the AOC is here, the laptop moves"; it is a set of independent
# per-output statements with no notion of a layout. kanshi is that notion:
# it speaks wlr-output-management, watches hotplug, and applies the first
# profile whose outputs are all present. Plugging the screen in is the whole
# interaction - no wdisplays, no swaymsg.
#
# Why kanshi and not way-displays: way-displays arranges for you with no
# config, which is the opposite of what is wanted here. The external screen
# sits ABOVE the laptop and horizontally centred on it, and that is a choice
# a tool cannot guess.
#
# Criteria are output NAMES, not descriptions. wlroots builds a description
# as "<make> <model> (<name>)" - it carries the connector too - so matching
# on it buys nothing over the name and is longer to get wrong. Which is also
# why there is one profile per connector below rather than one profile: a
# name is a port, not a monitor. (shikane does regex criteria and would
# collapse the DP set to one `DP-\d+` profile; it is the upgrade path if this
# list grows.)
{ ... }:
let
  sharedOptions =
    { config, lib, ... }:
    {
      options.ogama.desktop.kanshi.enable = lib.mkOption {
        type = lib.types.bool;
        default = config.ogama.desktop.sway.enable;
        defaultText = lib.literalExpression "config.ogama.desktop.sway.enable";
        description = "automatic output layout on hotplug (kanshi)";
      };
    };
in
{
  flake.featureModules.nixos.kanshi = sharedOptions;

  flake.featureModules.home.kanshi =
    { config, lib, ... }:
    {
      imports = [ sharedOptions ];

      config = lib.mkIf config.ogama.desktop.kanshi.enable (
        let
          # The AOC Q27G42XE, wherever it is plugged in.
          #
          # Its refresh ceiling is a property of the CABLE, not the monitor.
          # The panel does 180Hz, but 2560x1440@180 at 8bpc needs more than
          # HDMI 2.0's ~14.4Gbit/s of data bandwidth, so the EDID it presents
          # over HDMI tops out at 144.001Hz - `wlr-randr` lists no 180 mode
          # there at all, and asking for one would make kanshi fail the
          # profile rather than round down. Over DisplayPort (which on this
          # laptop means a USB-C cable into a Thunderbolt port, DP alt mode)
          # the full 180 is available.
          #
          # Hence one entry per port with the rate that port can actually
          # carry. Stating the mode at all is the point: wlroots otherwise
          # takes the EDID's *preferred* mode, which on this monitor is 60.
          aocPorts = [
            {
              connector = "HDMI-A-1";
              mode = "2560x1440@144Hz";
            }
          ]
          # USB-C DisplayPort alt mode does not land on a fixed connector
          # index - which DP-n appears depends on which port and what else is
          # attached - so all four are covered. Only one can ever match at a
          # time, because only one of them is a connected head.
          ++
            map
              (n: {
                connector = "DP-${toString n}";
                mode = "2560x1440@180Hz";
              })
              [
                1
                2
                3
                4
              ];

          # Docked: the AOC above, the laptop centred under it.
          #
          # Coordinates are logical and non-negative, which is why the
          # external screen is the one at the origin: the laptop hangs below
          # at y = 1440 and x = (2560 - 1440) / 2 = 560. eDP-1 is 2880x1800
          # at scale 2, so it is 1440x900 as far as `position` is concerned -
          # the physical pixel count is not the number to centre on.
          dockedProfile = port: {
            profile = {
              name = "docked-aoc-${lib.toLower port.connector}";
              outputs = [
                {
                  criteria = port.connector;
                  mode = port.mode;
                  position = "0,0";
                  scale = 1.0;
                }
                {
                  criteria = "eDP-1";
                  position = "560,1440";
                }
              ];
            };
          };
        in
        {
          # `settings`, not `profiles`/`extraConfig` - those two are
          # deprecated in home-manager and cannot be mixed with this one (it
          # asserts).
          services.kanshi = {
            enable = true;
            settings = [
              # The laptop panel's own properties, stated once at global
              # scope so no profile has to repeat them. 120Hz is its
              # maximum - `wlr-randr` lists 120 and 60 and nothing else.
              {
                output = {
                  criteria = "eDP-1";
                  mode = "2880x1800@120Hz";
                  scale = 2.0;
                };
              }
            ]
            ++ map dockedProfile aocPorts
            ++ [
              # Laptop alone. LAST, and that ordering is load-bearing:
              # kanshi takes the first profile whose outputs are all
              # connected, and eDP-1 is always connected, so this would
              # win over every docked profile from any earlier position.
              {
                profile = {
                  name = "undocked";
                  outputs = [
                    {
                      criteria = "eDP-1";
                      position = "0,0";
                    }
                  ];
                };
              }
            ];
          };
        }
      );
    };
}
