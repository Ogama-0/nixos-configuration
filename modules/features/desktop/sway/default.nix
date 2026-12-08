{ ... }:
# ogama.desktop.sway.enable is declared by compositor.nix, which owns the
# compositor choice and the assertion that only one is on at a time.
{
  flake.featureModules.home.sway =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.ogama.desktop.sway.enable (
        let
          modifier = "Mod4";
          up = "k";
          down = "j";
          left = "h";
          right = "l";
          # Shift+volume keys drive the phone instead of this machine. kdeconnect-cli
          # has no volume command; the only desktop -> phone path is the mprisremote
          # plugin, whose `volume` property is writable and maps to the phone's media
          # stream. Every failure here is a silent exit 0: this runs under a keybind,
          # where an unpaired phone or a phone with no media app loaded is normal and
          # must not surface as an error.
          kdeconnectVolume = pkgs.writeShellScript "kdeconnect-volume" ''
            set -eu
            STEP=$1
            SVC=org.kde.kdeconnect
            IFACE=org.kde.kdeconnect.device.mprisremote

            # First paired-and-reachable device, rather than a hardcoded id, so this
            # survives a re-pair.
            #
            # Asked over the bus rather than with `kdeconnect-cli -a --id-only`.
            # Same question, same daemon, same answer - but the CLI spends 70
            # to 110ms starting a Qt/KDE process to ask it, and this runs on a
            # keypress you are holding down. It was most of the delay between
            # pressing the key and seeing the level move.
            #
            # `devices bb true true` is (onlyReachable, onlyPaired), and prints
            # `as N "id" "id"...`.
            DEVICE=$(${pkgs.systemd}/bin/busctl --user --json=short call \
              org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon \
              devices bb true true 2>/dev/null \
              | ${pkgs.gnused}/bin/sed -n 's/.*\[\"\([^"]*\)\".*/\1/p')
            if [ -z "$DEVICE" ]; then exit 0; fi
            OBJ=/modules/kdeconnect/devices/$DEVICE/mprisremote

            # busctl prints a list like: as 1 Deezer -- or just: as 0 -- for none; with
            # no player there is no volume to set. The player stays registered while
            # paused, so this only trips when no media app is loaded at all.
            PLAYERS=$(${pkgs.systemd}/bin/busctl --user get-property $SVC "$OBJ" $IFACE playerList 2>/dev/null || true)
            set -- $PLAYERS
            if [ "$#" -lt 3 ]; then exit 0; fi

            # "i 46" -> 46
            CURRENT=$(${pkgs.systemd}/bin/busctl --user get-property $SVC "$OBJ" $IFACE volume 2>/dev/null || true)
            set -- $CURRENT
            if [ "$#" -lt 2 ] || [ "$1" != "i" ]; then exit 0; fi

            NEXT=$(($2 + $STEP))
            if [ "$NEXT" -lt 0 ]; then NEXT=0; fi
            if [ "$NEXT" -gt 100 ]; then NEXT=100; fi

            ${pkgs.systemd}/bin/busctl --user set-property $SVC "$OBJ" $IFACE volume i "$NEXT"

            # Through SwayOSD, like the machine's own volume keys, rather than
            # as a notification. It is the same kind of thing - a reading you
            # wanted at the instant you pressed a key - and the shift variants
            # sitting on the very same keys ought to answer the same way.
            #
            # --custom-progress ONLY, never together with --custom-message.
            # Passing both draws the message, then replaces it with the bar a
            # frame later: you see the text flash and vanish. They are two
            # different OSDs, not two parts of one. The phone glyph is what
            # says this is the phone and not this machine.
            #
            # --custom-progress wants 0..1, so the percentage is divided here.
            ${pkgs.swayosd}/bin/swayosd-client \
              --custom-icon phone \
              --custom-progress "$(${pkgs.coreutils}/bin/printf '%d.%02d' \
                  $((NEXT / 100)) $((NEXT % 100)))" >/dev/null 2>&1 || true
          '';

          # The volume, mic and brightness readouts belong to SwayOSD now - see
          # modules/features/desktop/swayosd.nix.
          #
          # `swayosd-client` performs the wpctl call AND draws the result, so a
          # volume key is one command rather than a script that made the change,
          # read the level back, parsed `wpctl get-volume` output and picked an
          # icon from the number.
          #
          # And nothing here sends a notification for them any more. They used
          # to go out transient so the laser bar would toast them; keeping that
          # alongside SwayOSD would put two things on screen for one keypress.
          #
          # SwayOSD makes the change IN THE SERVER, which is the part that is
          # easy to miss: `swayosd-client --output-volume raise` is a DBus call,
          # not a local one. If swayosd.service is not up the key does nothing
          # at all - where the old wpctl script at least changed the volume and
          # only lost the readout. The unit carries Restart=always with
          # StartLimitBurst=5/StartLimitIntervalSec=10, so five crashes inside
          # ten seconds is enough to leave it `failed` and the volume keys dead
          # with no indication of why.
          #
          # So: ask SwayOSD, and do it ourselves when it cannot be reached
          # (the client exits 1 - verified against an empty session bus). The
          # fallback is silent, because there is no volume LED on this laptop
          # and nothing left to draw with - but silent and working beats silent.
          volumeKey = pkgs.writeShellScript "volume-key" ''
            set -eu

            wpctl=${pkgs.wireplumber}/bin/wpctl
            osd=${pkgs.swayosd}/bin/swayosd-client

            # -l 1 is the same 100% ceiling SwayOSD's own max_volume default
            # applies, so the two paths cannot disagree about the top of the
            # range.
            case "$1" in
              up)   $osd --output-volume raise       || $wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+ ;;
              down) $osd --output-volume lower       || $wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%- ;;
              mute) $osd --output-volume mute-toggle || $wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
              mic)  $osd --input-volume mute-toggle  || $wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle ;;
            esac
          '';

          # Brightness is the one key where SwayOSD does NOT get to make the
          # change: brightnessctl does it and SwayOSD only draws the result.
          # The same split the phone volume uses above, and for one reason.
          #
          # `swayosd-client --brightness raise` is a LINEAR 5% of the raw
          # backlight range (BRIGHTNESS_CHANGE_DELTA in swayosd's source) and
          # there is no knob for either half of that. These keys were
          # `brightnessctl --exponent=2 s +10%`, and on an OLED panel the
          # exponent is the point: it puts the small steps at the bottom of
          # the range, which is where you want fine control and where a linear
          # 5% of maximum is a huge relative jump. Going through brightnessctl
          # keeps the step and the curve the keys always had.
          #
          # Fail-soft by construction: the brightness has already changed by
          # the time SwayOSD is asked for anything, so a dead daemon costs the
          # readout and nothing else.
          brightnessKey = pkgs.writeShellScript "brightness-key" ''
            set -eu

            # -m prints device,class,current,percent,max - field 4 is "45%".
            PCT=$(${pkgs.brightnessctl}/bin/brightnessctl -m --exponent=2 s "$1" \
                  | ${pkgs.coreutils}/bin/cut -d, -f4 \
                  | ${pkgs.coreutils}/bin/tr -d '%')
            case "$PCT" in ""|*[!0-9]*) exit 0 ;; esac

            # --custom-progress wants 0..1, and NEVER together with
            # --custom-message: they are two different OSDs, and passing both
            # draws the message and then replaces it with the bar a frame later.
            ${pkgs.swayosd}/bin/swayosd-client \
              --custom-icon display-brightness-symbolic \
              --custom-progress "$(${pkgs.coreutils}/bin/printf '%d.%02d' \
                  $((PCT / 100)) $((PCT % 100)))" >/dev/null 2>&1 || true
          '';

          screenshot = pkgs.writeShellScript "screenshot" ''
            set -eu
            grim=${pkgs.grim}/bin/grim
            slurp=${pkgs.slurp}/bin/slurp
            satty=${pkgs.satty}/bin/satty
            wlcopy=${pkgs.wl-clipboard-rs}/bin/wl-copy
            region=$($slurp) || exit 0
            case "$1" in
              copy)
                $grim -g "$region" - | $wlcopy -t image/png
                ;;
              annotate)
                $grim -g "$region" -t ppm - \
                  | $satty -f - \
                      --copy-command "$wlcopy -t image/png" \
                      --actions-on-enter save-to-clipboard \
                      --early-exit
                ;;
            esac
          '';

        in
        {
          home.packages = with pkgs; [
            slurp
            wlroots
            grim
            satty
          ];
          services.autotiling.enable = true;
          wayland.windowManager.sway = {
            enable = true;
            xwayland = true;
            # SwayFX: sway plus rounded corners / shadows / blur, configured in
            # ./effects.nix. Defined in lib/swayfx.nix because greetd execs
            # the very same binary to start the session.
            package = import ../../../../lib/swayfx.nix pkgs;
            # Sway initialises a renderer even for `--validate` (swaywm/sway#4691),
            # and swayfx's fx_renderer is GLES2-only: in the Nix sandbox it dies on
            # "Cannot create GLES2 renderer: no DRM FD available" before it ever
            # reads the config. Plain sway passed only because wlr_renderer falls
            # back to pixman. Validate by hand instead:
            #   swayfx --validate --config ~/.config/sway/config
            checkConfig = false;
            config = {
              modifier = "${modifier}";
              terminal = "alacritty";

              up = "${up}";
              down = "${down}";
              left = "${left}";
              right = "${right}";
              defaultWorkspace = "workspace 1";

              # No swaybar from the typed option - home-manager would otherwise ship
              # its default one. The bar block in extraConfig below is not a bar: it
              # exists only to make sway track the modifier for us.
              bars = [ ];

              startup = [
                { command = "alacritty"; }
                {
                  command = "systemctl --user restart quickshell-widgets";
                  always = true;
                }
              ];

              fonts = {
                names = [ "Noto Sans" ];
                size = 12.0;
              };

              window = {
                titlebar = false;
                border = 0;

                commands = [
                  # The file picker the panel opens for "Send file". zenity hands
                  # the job to the XDG portal, so the window to catch is the
                  # portal's and not zenity's - matching app_id="zenity" catches
                  # nothing at all.
                  #
                  # Tiled it took the whole screen for a dialog whose job is to
                  # pick one path.
                  {
                    criteria.all = true;
                    command = "inhibit_idle fullscreen";
                  }
                  {
                    criteria.app_id = "xdg-desktop-portal-gtk";
                    command = "floating enable, resize set 760 480, move position center";
                  }

                  # Just the SMS window. Each KDE Connect binary gets its own
                  # app_id off its desktop file - org.kde.kdeconnect.sms, .app,
                  # .handler - so an unanchored "^org\\.kde\\.kdeconnect" prefix
                  # grabbed the whole family. Anchor both ends: the device list and
                  # the share handler are better off with the default tiling.
                  {
                    criteria.app_id = "^org\\.kde\\.kdeconnect\\.sms$";
                    command = "floating enable, resize set 480 320, move position 24 24";
                  }
                  {
                    criteria = {
                      app_id = "zen-beta";
                      title = "^Extension ?: \\(Bitwarden";
                    };
                    command = "floating enable, resize set 420 px 700 px, move position center";
                  }
                  {
                    criteria.app_id = "com.gabm.satty";
                    command = "floating enable";
                  }
                ];
              };

              # A sway mode that exists for exactly one key.
              #
              # The panel must not hold keyboard focus - you are meant to carry on
              # typing into whatever is underneath it - but Escape still has to
              # dismiss it, and a layer surface cannot receive a key it does not
              # have focus for. A mode is the only mechanism in sway that intercepts
              # ONE key and lets every other one through to the focused window.
              #
              # Every normal binding is copied in, so nothing stops working while
              # the panel is up. ControlPanel.qml enters this mode when the panel
              # opens and returns to default when it closes, by any route - so a
              # click outside or a workspace change leaves the mode too.
              modes.panel = config.wayland.windowManager.sway.config.keybindings // {
                "Escape" = "mode default; exec quickshell ipc -c widgets call panel dismiss";
                # Deleting the selected notification, by the same route and for the
                # same reason: the panel never holds keyboard focus, so sway has to
                # intercept the key. Unlike Escape this one does NOT leave the mode
                # - you are usually deleting several.
                "Delete" = "exec quickshell ipc -c widgets call panel deleteSelected";
              };

              # The standby screen's mode, and it exists for the same reason
              # the panel's does, arrived at the hard way.
              #
              # Standby used to take WlrKeyboardFocus.Exclusive so that the
              # arrows and space would reach it. An exclusive layer surface
              # gets EVERY key, which means sway stops dispatching its own
              # bindings while it is up - and if the surface is appearing and
              # dismissing itself every thirty seconds, the volume keys, the
              # brightness keys and every Mod binding on the machine stop
              # working for reasons that look nothing like an idle screen.
              #
              # So standby holds no keyboard focus at all. It enters this
              # mode instead, which copies every normal binding (so nothing
              # stops working while it is up) and adds the four keys it
              # actually wants.
              modes.standby =
                let
                  # Everything that is NOT the transport, as far as a mode
                  # can reach: the contract is "any key that is not an
                  # arrow, space or escape takes the screen down", and
                  # without keyboard focus sway has to be what notices.
                  #
                  # swayidle's resume catches the FIRST key after going
                  # idle, whatever it is. It cannot catch the second - once
                  # you have touched the machine swayidle considers you
                  # active and stops reporting - so the ordinary typing
                  # keys are listed here too. Between the two, a keypress
                  # ends the screen.
                  dismissKeys = [
                    "a"
                    "b"
                    "c"
                    "d"
                    "e"
                    "f"
                    "g"
                    "h"
                    "i"
                    "j"
                    "k"
                    "l"
                    "m"
                    "n"
                    "o"
                    "p"
                    "q"
                    "r"
                    "s"
                    "t"
                    "u"
                    "v"
                    "w"
                    "x"
                    "y"
                    "z"
                    "0"
                    "1"
                    "2"
                    "3"
                    "4"
                    "5"
                    "6"
                    "7"
                    "8"
                    "9"
                    "Return"
                    "Tab"
                    "BackSpace"
                    "Delete"
                    "Up"
                    "Down"
                    "Home"
                    "End"
                    "Prior"
                    "Next"
                    "minus"
                    "equal"
                    "comma"
                    "period"
                    "slash"
                    "semicolon"
                  ];
                  # `dismiss`, not `hide`: these keys leave the mode
                  # unconditionally, and `hide` is ignored for half a second
                  # after a transport press. One swallowed by that guard
                  # would leave the screen up with the mode already gone -
                  # no arrows, and no key able to take it down.
                  dismiss = lib.genAttrs dismissKeys (
                    _: "mode default; exec quickshell ipc -c widgets call standby dismiss"
                  );
                in
                config.wayland.windowManager.sway.config.keybindings
                // dismiss
                // {
                  "Left" = "exec quickshell ipc -c widgets call standby previous";
                  "Right" = "exec quickshell ipc -c widgets call standby next";
                  "space" = "exec quickshell ipc -c widgets call standby playPause";
                  "Escape" = "exec quickshell ipc -c widgets call standby focusToggle";
                };

              keybindings = lib.mkOptionDefault {
                "${modifier}+Shift+Return" = "exec zen-beta";
                "${modifier}+Shift+o" = "exec reboot";
                "${modifier}+Shift+p" = "exec shutdown -h now";
                # Reload everything the session reads from this repo.
                #
                # kanshictl is chained because `swaymsg reload` re-runs a
                # config that says nothing about outputs, so sway resets every
                # head to its default row and kanshi does not react - nothing
                # was plugged, so its matched profile has not changed. See
                # docs/multi-monitor.md.
                #
                # The wallpaper sync hangs off a `;` and not a `&&` on
                # purpose: it has nothing to do with the two reloads, and
                # making it conditional on kanshictl succeeding would silently
                # skip it on any machine where kanshi is not running. It is a
                # oneshot, so this blocks until the sync finishes - a few
                # seconds when there is nothing new, longer when there is.
                #
                # THE QUOTES ARE LOAD-BEARING. sway splits a command list on
                # `;` before dispatching, and it does that even after `exec` -
                # unquoted, the shell gets `swaymsg reload && kanshictl
                # reload` and sway tries to run `systemctl` as one of its OWN
                # commands, answering "Unknown/invalid command 'systemctl'"
                # into the log where nobody looks. Quoting makes the whole
                # line one argument, which sway hands to `sh -c` intact.
                # (Verified with `swaymsg -t command` both ways.)
                "${modifier}+Shift+r" =
                  "exec 'swaymsg reload && kanshictl reload; systemctl --user start immich-wallpaper-sync'";
                "${modifier}+${left}" = "focus left";
                "${modifier}+${right}" = "focus right";
                "${modifier}+${up}" = "focus up";
                "${modifier}+${down}" = "focus down";
                "${modifier}+Escape" = "exec quickshell ipc -c widgets call lock lock";
                # The standby screen, by hand. Normally it arrives on its own
                # after thirty seconds of not touching anything with music
                # playing; this is for putting it up deliberately.
                #
                # A no-op when nothing is playing - it is a now-playing
                # screen, and `reveal` checks for a player rather than
                # leaving the request standing (see Standby.qml).
                "${modifier}+Shift+Escape" = "exec quickshell ipc -c widgets call standby reveal";
                # swaylock, displaced from Mod+Shift+Escape by the line above.
                # Kept, because it is the fallback lock for the case the
                # quickshell one cannot cover: the shell itself being wedged.
                "${modifier}+Ctrl+Escape" = "exec sleep 0.3 && swaylock -C ~/.config/swaylock/config";
                "${modifier}+Shift+z" = "exec quickshell ipc -c widgets call panel clearNotifications";
                # "${modifier}+Shift+d" = "exec vesktop";
                # "${modifier}+space" = "exec nautilus";
                "${modifier}+space" = "exec luciole";
                "${modifier}+Shift+s" = "exec spotify";
                "${modifier}+Shift+b" = "exec blueman-manager";
                "${modifier}+Shift+a" = "exec pavucontrol";
                "${modifier}+p" = "exec wl-color-picker";
                "${modifier}+w" = "exec quickshell ipc -c widgets call wallpaper togglePicker";
                "${modifier}+n" = "exec quickshell ipc -c widgets call panel toggle";
                "${modifier}+m" = "exec quickshell ipc -c widgets call panel messages";

                # Workspace related keys
                "${modifier}+grave" = "workspace 10";
                "${modifier}+1" = "workspace 1";
                "${modifier}+2" = "workspace 2";
                "${modifier}+3" = "workspace 3";
                "${modifier}+4" = "workspace 4";
                "${modifier}+5" = "workspace 5";
                "${modifier}+6" = "workspace 6";
                "${modifier}+7" = "workspace 7";
                "${modifier}+8" = "workspace 8";
                "${modifier}+9" = "workspace 9";
                "${modifier}+0" = "workspace 10";

                "${modifier}+Shift+grave" = "move container to workspace 10";
                "${modifier}+Shift+1" = "move container to workspace 1";
                "${modifier}+Shift+2" = "move container to workspace 2";
                "${modifier}+Shift+3" = "move container to workspace 3";
                "${modifier}+Shift+4" = "move container to workspace 4";
                "${modifier}+Shift+5" = "move container to workspace 5";
                "${modifier}+Shift+6" = "move container to workspace 6";
                "${modifier}+Shift+7" = "move container to workspace 7";
                "${modifier}+Shift+8" = "move container to workspace 8";
                "${modifier}+Shift+9" = "move container to workspace 9";
                "${modifier}+Shift+0" = "move container to workspace 10";

                "${modifier}+r" = "mode resize";

                # Control keys

                "XF86AudioPrev" = "exec playerctl previous";
                "XF86AudioNext" = "exec playerctl next";
                "XF86AudioPlay" = "exec playerctl play-pause";

                # SwayOSD does the change and draws it, with wpctl behind it
                # for when the daemon is not there. No notify-send here: one
                # keypress, one thing on screen.
                "XF86AudioRaiseVolume" = "exec ${volumeKey} up";
                "XF86AudioLowerVolume" = "exec ${volumeKey} down";

                # Same keys with Shift, aimed at the phone over KDE Connect.
                "Shift+XF86AudioRaiseVolume" = "exec ${kdeconnectVolume} 5";
                "Shift+XF86AudioLowerVolume" = "exec ${kdeconnectVolume} -5";

                "XF86AudioMute" = "exec ${volumeKey} mute";
                "XF86AudioMicMute" = "exec ${volumeKey} mic";

                # Brightness had no readout at all before. The volume keys got
                # one because this laptop has no volume LED and these never
                # did; it comes free now that something else draws it.
                "XF86MonBrightnessUp" = "exec ${brightnessKey} +10%";
                "XF86MonBrightnessDown" = "exec ${brightnessKey} 10%-";

                "Print" = "exec ${screenshot} copy";
                "Shift+Print" = "exec ${screenshot} annotate";
              };
            };

            extraConfig = ''
              # Not a bar. swaybar_command is a no-op, so no bar process ever starts
              # and nothing is drawn.
              #
              # It exists because `mode hide` + `modifier` is the only thing in sway
              # that gives an exact correspondence between the modifier being held and
              # a bar being shown: sway tracks the key in the compositor and
              # broadcasts the result as the bar_state_update IPC event. Key bindings
              # cannot do this - sway stops firing a modifier's --release binding once
              # it has been used as a modifier, so mod+key leaves the hide unsent.
              #
              # The modifier is the only way in: no key binding reveals the bar. If
              # the subscription ever dies LaserBar.qml relaunches it with backoff,
              # which is what makes a fallback binding unnecessary.
              #
              # LaserBar.qml subscribes to bar_state_update and follows
              # visible_by_modifier.
              bar {
                  swaybar_command ${pkgs.coreutils}/bin/true
                  mode hide
                  hidden_state hide
                  modifier ${modifier}
              }
            '';
          };
        }
      );
    };
}
