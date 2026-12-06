# The wallpaper pool, sourced from Immich albums instead of the repo.
#
# The whole point: `assets/wallpaper/{dark,light,both}` used to be committed
# into the flake, which meant adding a wallpaper was a commit and a couple of
# megabytes of binary in git history. The albums on oserv are the source of
# truth now, and this module keeps a local mirror of them so the desktop still
# works offline.
#
# Nothing in the QML knows Immich exists. Wallpaper.qml scans whatever absolute
# paths @wallpaperRoots@ hands it (see lib/qml-theme.nix), and all this module
# does is point that option at its own cache and keep the cache populated.
#
# The API key in sops/laptop.yaml needs exactly three permissions:
#
#   album.read      GET /api/albums            - resolve album names to UUIDs
#   asset.read      POST /api/search/metadata  - enumerate an album's assets
#   asset.download  GET /api/assets/:id/original
#
# plus asset.view if you want the preview fallback below to work. `asset.read`
# is the non-obvious one, and it is version-dependent: up to some point
# GET /api/albums/:id embedded the asset list, so album.read alone was enough.
# On 3.4.2 that key is simply gone from the response and enumeration has to go
# through the search endpoint, which is guarded by asset.read. If you ever see
# "Cannot iterate over null" from jq here, that regression came back.
{ ... }:
let
  # Declared on both sides so a host's _toggles.nix can set it from either.
  sharedOptions =
    { config, lib, ... }:
    {
      options.ogama.desktop.immichWallpaper = {
        enable = lib.mkEnableOption "the wallpaper pool synced from Immich albums";

        host = lib.mkOption {
          type = lib.types.str;
          default = "immich.${config.ogama.server.domain}";
          defaultText = lib.literalExpression ''"immich.''${config.ogama.server.domain}"'';
          description = "Immich base URL host the albums are fetched from.";
        };

        # The attribute NAMES are load-bearing, not decoration: each one is
        # also the cache subdirectory, and `dark`/`light` are what the darkman
        # variant resolves to in wallpaperRoots below. `both` is the
        # variant-agnostic pool that each variant unions in.
        #
        # The VALUES are album names as typed in Immich, matched exactly.
        # Immich happily allows two albums with the same name - this account
        # has two called "Récentes" - and this takes the first match, so keep
        # the wallpaper ones distinct. A name that matches nothing is a warning
        # and a skipped directory, never an emptied one; see the script.
        albums = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            dark = "Wallpaper Dark";
            light = "Wallpapers Light";
            both = "Wallpapers";
          };
          description = "Immich album name backing each wallpaper pool directory.";
        };

        cacheDir = lib.mkOption {
          type = lib.types.str;
          default = "${config.ogama.identity.homePath}/.local/share/wallpapers";
          defaultText = lib.literalExpression ''"''${config.ogama.identity.homePath}/.local/share/wallpapers"'';
          description = ''
            Directory the mirrored albums live in, one subdirectory per album.

            Deliberately under `.local/share` and not `.cache`: a cache is by
            definition safe to delete, and a cleaner that took this one while
            the laptop was off the tailnet would leave the desktop with no
            wallpaper at all and no way to get one back.
          '';
        };

        # Wallpapers come out of Immich at whatever the camera produced - the
        # first asset tested here was a 4096x3072 Fairphone shot. The shell
        # decodes these into a texture the size of the screen anyway
        # (Wallpaper.qml sets sourceSize), so keeping more than roughly one
        # screen's worth of pixels costs disk and decode time and buys nothing.
        #
        # The trailing `>` is ImageMagick for "only ever shrink". Without it a
        # 900px image is upscaled to 4K, which is both slower and blurrier.
        maxGeometry = lib.mkOption {
          type = lib.types.str;
          default = "3840x2160>";
          description = "ImageMagick geometry every synced image is resized to fit.";
        };

        interval = lib.mkOption {
          type = lib.types.str;
          default = "6h";
          description = "How often the sync re-runs while the session is up.";
        };
      };
    };
in
{
  flake.featureModules.nixos.immichWallpaper = sharedOptions;

  flake.featureModules.home.immichWallpaper =
    {
      pkgs,
      lpkgs,
      config,
      lib,
      ...
    }:
    {
      imports = [ sharedOptions ];

      config = lib.mkIf config.ogama.desktop.immichWallpaper.enable (
        let
          cfg = config.ogama.desktop.immichWallpaper;

          keyPath = config.sops.secrets.immich_api_key.path;

          # `quickshell ipc` has to be the same build that owns the socket, so
          # this is the session's own quickshell - the one laserbar.nix starts -
          # and not a second copy pulled in just for the CLI.
          quickshellBin = "${lpkgs.quickshell-multimedia}/bin/quickshell";

          syncScript = pkgs.writeShellApplication {
            name = "immich-wallpaper-sync";
            runtimeInputs = [
              pkgs.curl
              pkgs.jq
              pkgs.imagemagick
              pkgs.coreutils
            ];
            text = ''
              # Mirror the configured Immich albums into ${cfg.cacheDir}.
              #
              # Files are named by ASSET ID, not by original filename. That is
              # what makes the diff free: the set of files that should exist is
              # exactly the set of asset IDs in the album, so "what is new" and
              # "what was removed" are both set operations on names - no
              # checksum store, and no re-download when a photo is renamed in
              # Immich.

              base="https://${cfg.host}"
              cache=${lib.escapeShellArg cfg.cacheDir}
              geometry=${lib.escapeShellArg cfg.maxGeometry}

              # The key is a single line from sops. A trailing newline in an
              # x-api-key header is an instant 401 that reads like a revoked
              # key rather than a whitespace bug.
              key=$(tr -d '\n\r' < ${lib.escapeShellArg keyPath})
              if [ -z "$key" ]; then
                echo "immich-wallpaper: ${keyPath} is empty - is sops-nix.service up?" >&2
                exit 1
              fi

              tmp=$(mktemp -d)
              trap 'rm -rf "$tmp"' EXIT

              # Not `curl -f`. -f throws the response BODY away, and for this
              # API the body is the only thing that says which permission the
              # key is missing - the status code alone is an unexplained 403.
              # That distinction cost a debugging round already.
              #
              # Every failure here returns non-zero and nothing in the cache
              # has been touched yet, which is the whole offline story: a
              # failed sync leaves yesterday's pool exactly as it was.
              request() {
                local method="$1" path="$2" data="''${3-}" out="''${4-$tmp/body}" code
                if [ -n "$data" ]; then
                  code=$(curl -sS --max-time 120 -o "$out" -w '%{http_code}' \
                    -X "$method" -H "x-api-key: $key" \
                    -H 'Content-Type: application/json' -d "$data" "$base$path")
                else
                  code=$(curl -sS --max-time 120 -o "$out" -w '%{http_code}' \
                    -X "$method" -H "x-api-key: $key" "$base$path")
                fi || {
                  echo "immich-wallpaper: $method $path - could not reach $base" >&2
                  return 1
                }
                if [ "$code" != 200 ]; then
                  echo "immich-wallpaper: $method $path -> HTTP $code:" \
                    "$(jq -r '.message? // "(no message)"' < "$out" 2>/dev/null || echo '(unparseable body)')" >&2
                  return 1
                fi
              }

              changed=0
              failed=0

              # Write every IMAGE asset id of one album to $tmp/ids.
              #
              # Paginated on purpose even though these albums hold tens of
              # assets: `size` is capped server-side, so a pool that grows past
              # it would silently sync only its first page and then PRUNE
              # everything else as "no longer in the album". That failure
              # deletes data and looks like a working sync.
              collect_ids() {
                local id="$1" page=1 body
                : > "$tmp/ids"
                while [ -n "$page" ] && [ "$page" != null ]; do
                  body=$(jq -nc --arg a "$id" --argjson p "$page" \
                    '{ albumIds: [ $a ], size: 1000, page: $p, withExif: false }')
                  request POST /api/search/metadata "$body" "$tmp/page.json" || return 1
                  jq -r '.assets.items[] | select(.type == "IMAGE") | .id' \
                    < "$tmp/page.json" >> "$tmp/ids"
                  page=$(jq -r '.assets.nextPage // empty' < "$tmp/page.json")
                done
              }

              sync_album() {
                local variant="$1" album="$2"
                local dest id out aid name

                dest="$cache/$variant"
                mkdir -p "$dest"

                id=$(jq -r --arg n "$album" \
                  'map(select(.albumName == $n)) | .[0].id // empty' < "$tmp/albums.json")

                # A missing album must NOT prune. Renaming an album in Immich
                # would otherwise delete that variant's entire local pool on
                # the next timer tick, and the first symptom would be a black
                # desktop hours later with nothing to point at.
                if [ -z "$id" ]; then
                  echo "immich-wallpaper: no album named '$album' - leaving $dest untouched" >&2
                  failed=1
                  return 0
                fi

                # Same reasoning: a failed enumeration returns before the
                # prune loop, so a flaky request cannot empty the directory.
                collect_ids "$id" || {
                  echo "immich-wallpaper: could not list '$album' - leaving $dest untouched" >&2
                  failed=1
                  return 0
                }

                while read -r aid; do
                  [ -n "$aid" ] || continue
                  out="$dest/$aid.jpg"
                  [ -e "$out" ] && continue

                  # Originals first, because they are the full resolution.
                  # The fallback below is not paranoia: an iPhone HEIC needs
                  # libheif and a RAW needs a delegate, so `magick` can fail on
                  # a perfectly healthy asset. The preview endpoint is always a
                  # JPEG that Immich already decoded server-side.
                  if ! request GET "/api/assets/$aid/original" "" "$tmp/raw"; then
                    echo "immich-wallpaper: could not download original $aid" >&2
                    continue
                  fi

                  # -strip drops EXIF, which for a phone photo includes the GPS
                  # tag of wherever it was taken. These files are only ever
                  # read back as a texture, so the metadata is pure liability.
                  #
                  # The `jpeg:` prefix is NOT decoration. Without it the
                  # encoder infers the output format from the filename, and the
                  # filename here ends in `.part` - so it falls back to the
                  # INPUT format. Two ways that bites:
                  #
                  #   - An iPhone 15 HDR JPEG is detected as Ultra HDR, and
                  #     writing it needs a uhdr encoder that is not in this
                  #     imagemagick. Four of these albums\x27 images failed that
                  #     way and silently came through the preview fallback at
                  #     lower resolution - the sync looked fine.
                  #   - A PNG original would be written as PNG BYTES into a
                  #     file named .jpg. Qt sniffs content so it would still
                  #     render, which is exactly why nobody would notice.
                  if ! magick "$tmp/raw" -auto-orient -resize "$geometry" \
                      -quality 92 -strip jpeg:"$out.part" 2>/dev/null; then
                    echo "immich-wallpaper: original $aid is not a usable image, trying preview" >&2
                    if ! request GET "/api/assets/$aid/thumbnail?size=preview" "" "$tmp/raw" \
                        || ! magick "$tmp/raw" -auto-orient -resize "$geometry" \
                            -quality 92 -strip jpeg:"$out.part" 2>/dev/null; then
                      echo "immich-wallpaper: skipping $aid - no usable rendition" >&2
                      rm -f "$out.part"
                      continue
                    fi
                  fi

                  # Rename last. An interrupted sync must never leave a
                  # half-written JPEG under a name the diff considers present -
                  # the shell would scan it and paint a grey band across the
                  # desktop, and the next sync would see the file and skip it.
                  mv "$out.part" "$out"
                  changed=1
                done < "$tmp/ids"

                # Prune anything whose asset id is no longer in the album.
                # Reached only after a successful enumeration, per above.
                for out in "$dest"/*.jpg "$dest"/*.part; do
                  [ -e "$out" ] || continue
                  name=$(basename "$out")
                  name=''${name%.jpg}
                  name=''${name%.part}
                  if ! grep -qxF "$name" "$tmp/ids"; then
                    rm -f "$out"
                    changed=1
                  fi
                done
              }

              request GET /api/albums "" "$tmp/albums.json"

              ${lib.concatStringsSep "\n              " (
                lib.mapAttrsToList (
                  variant: album: "sync_album ${lib.escapeShellArg variant} ${lib.escapeShellArg album}"
                ) cfg.albums
              )}

              # Only poke the shell when the pool actually moved. The sync is a
              # no-op most of the time, and a rescan on every tick would re-stat
              # the whole pool for nothing.
              #
              # `|| true`: the shell is legitimately absent here - the timer
              # fires a couple of minutes after login, and on a machine where
              # laserbar is off it never runs at all. Neither is this unit's
              # problem to fail over.
              if [ "$changed" = 1 ]; then
                ${quickshellBin} ipc -c widgets call wallpaper rescan || true
              fi

              # Fail the unit if any album did not sync, but only AFTER trying
              # them all. A red `systemctl --user status immich-wallpaper-sync`
              # is the only way a permanently wrong key or a renamed album ever
              # gets noticed - the desktop itself looks fine, because it is
              # still showing the pool from the last sync that worked.
              if [ "$failed" = 1 ]; then
                echo "immich-wallpaper: one or more albums did not sync - see above" >&2
                exit 1
              fi
            '';
          };
        in
        {
          sops.secrets.immich_api_key.sopsFile = ../../../sops/laptop.yaml;

          # Point the pool at the mirror. This is the only line connecting the
          # two halves: laserbar.nix renders whatever this resolves to into
          # @wallpaperRoots@, and its own default (the in-repo tree) applies
          # when this module is off.
          #
          # lib.unique guards the degenerate case of a variant named "both",
          # where find would take the same root twice and every image in it
          # would appear twice in the picker.
          ogama.desktop.laserbar.wallpaperRoots =
            variant:
            lib.unique [
              "${cfg.cacheDir}/${variant}"
              "${cfg.cacheDir}/both"
            ];

          # Create the roots at activation rather than waiting for the first
          # sync. An absent root is handled - Wallpaper.qml sends find's stderr
          # to /dev/null - but an `ls` that says "No such file" is a confusing
          # first thing to meet when working out why there is no wallpaper.
          home.activation.immichWallpaperDirs = lib.hm.dag.entryAfter [ "writeBoundary" ] (
            lib.concatMapStringsSep "\n" (v: "run mkdir -p ${lib.escapeShellArg "${cfg.cacheDir}/${v}"}") (
              lib.attrNames cfg.albums
            )
          );

          systemd.user.services.immich-wallpaper-sync = {
            Unit = {
              Description = "Mirror the Immich wallpaper albums into ${cfg.cacheDir}";
              # sops-nix.service is what materialises the API key. Without the
              # ordering the first run after login races it and fails on a
              # secret file that is about to exist.
              After = [
                "sops-nix.service"
                "network-online.target"
              ];
              Wants = [ "sops-nix.service" ];
            };
            Service = {
              Type = "oneshot";
              ExecStart = "${syncScript}/bin/immich-wallpaper-sync";
            };
          };

          systemd.user.timers.immich-wallpaper-sync = {
            Unit.Description = "Periodic Immich wallpaper album sync";
            Timer = {
              # Not OnBootSec/Persistent: this is a USER timer, so "startup" is
              # login, and Persistent only applies to OnCalendar anyway. A
              # laptop closed for three days syncs once shortly after it is
              # opened and logged into, which is the behaviour we want.
              #
              # The delay is for the network: at login NetworkManager has
              # usually not associated yet, and a sync firing into a dead
              # resolver just fails the unit for no reason.
              OnStartupSec = "2min";
              OnUnitActiveSec = cfg.interval;
            };
            Install.WantedBy = [ "timers.target" ];
          };
        }
      );
    };
}
