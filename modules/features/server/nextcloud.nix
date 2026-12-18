{ ... }:
let
  # Declared on both sides so a host's _toggles.nix can set it from either.
  sharedOptions =
    { lib, ... }:
    {
      options.ogama.server.nextcloud.enable = lib.mkEnableOption ''
        Nextcloud, run for one app only: Notes.

        This exists because the Notes clients — /e/OS's bundled Notes app and
        the upstream nextcloud/notes-android it forks from — speak
        `/index.php/apps/notes/api/v1` against a real Nextcloud and
        authenticate against its user table. There is no standalone Notes
        server to run instead, so the whole PHP stack is the price of that
        client. Everything below is shaped by wanting nothing else from it:
        the appstore is off, no app but Notes is installed, and no second
        hostname or federation surface is exposed
      '';
    };
in
{
  flake.featureModules.nixos.nextcloud =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    {
      imports = [ sharedOptions ];

      config = lib.mkIf config.ogama.server.nextcloud.enable (
        let
          inherit (config.ogama) identity server;

          # "notes", not "nextcloud": the name is what the phone types, and
          # what this host runs it for. Renaming it later is not free —
          # Nextcloud bakes its hostname into `overwrite.cli.url` and every
          # client's stored account.
          subdomain = "notes";

          # Two names, the same split as opencloud.nix/rustical.nix:
          #
          # - publicHost is the canonical one. It is the only name Nextcloud
          #   itself ever sees (both vhosts force the Host header to it), so
          #   it is what lands in config.php and in every client account.
          #   Its A record goes through the friend's VPS, which is the only
          #   way an IPv4-only phone — i.e. a phone on mobile data — can
          #   reach this host at all. Registering "notes" on the VPS is
          #   manual, per-name and outside this repo: ask for it, or the
          #   public name resolves to nothing over IPv4.
          #
          # - ipv6Host's AAAA points straight at oserv, so Caddy can win ACME
          #   for it directly regardless of how publicHost resolves. It is
          #   also what the Gatus probe uses, so monitoring does not depend on
          #   the VPS being registered or up.
          #
          # There is deliberately no *.tail vhost. A tailnet name cannot have
          # a certificate, and Nextcloud over plain HTTP is not a usable
          # fallback here: `overwriteprotocol = "https"` below makes it build
          # every link and API base as https://, so a plain-HTTP vhost would
          # serve pages whose own assets point somewhere the client cannot
          # follow. One canonical HTTPS origin, two ways to reach it.
          publicHost = "${subdomain}.${server.domain}";
          ipv6Host = "${subdomain}.${server.ipv6Host}";

          # Free on this host, confirmed with `ss -ltn` (9100-9300 is dense
          # with OpenCloud's microservices; 8080/8085 are qBittorrent and
          # Gatus). This is nginx's port, not a Nextcloud option: the module
          # has no address/port of its own, it only declares an nginx vhost,
          # which is why the listen override below is load-bearing.
          port = 8090;

          proxy = ''
            reverse_proxy http://127.0.0.1:${toString port} {
              header_up Host "${publicHost}"

              # nginx here is plain HTTP, so without this PHP sees a plain
              # request and Nextcloud's own reverse-proxy check fails even
              # with overwriteprotocol set. Honoured only because
              # trusted_proxies lists the loopback hop.
              header_up X-Forwarded-Proto https

              transport http {
                read_timeout  600s
                write_timeout 600s
              }
            }
          '';
        in
        {
          # First-run only: `config.adminpassFile` is read by
          # nextcloud-setup.service during the initial install and ignored on
          # every later start, so changing it afterwards does nothing — the
          # password lives in the database from then on. Add the value to
          # sops/oserv.yaml by hand before the first switch, or the setup unit
          # fails with nothing to install as.
          sops.secrets."nextcloud_admin_password" = {
            sopsFile = ../../../sops/oserv.yaml;
            # nextcloud-setup reads the file as the nextcloud user.
            owner = "nextcloud";
          };

          services.nextcloud = {
            enable = true;

            # Start at the newest major in nixpkgs. Nextcloud majors cannot be
            # skipped on upgrade — 35 -> 37 has to go through 36 — so this
            # attribute has to be stepped by hand, one release at a time, and
            # the module warns when it is not the latest. Pinning the oldest
            # supported version instead would only mean more steps later.
            package = pkgs.nextcloud35;

            hostName = publicHost;

            # The install tree, and by default the data directory too, so the
            # notes themselves land on the spinning disk rather than in
            # /var/lib on the SSD. Created by the module's own tmpfiles rules
            # (owned by nextcloud:nextcloud, 0750) — see the runbook's warning
            # about never deleting a whole app directory under
            # /mnt/hdd/appdata, only its contents.
            home = server.path.hdd.app.nextcloud;

            # Generate https:// links. Caddy terminates TLS; nginx and PHP
            # only ever see the loopback hop.
            https = true;

            # Adds the database and its peer-authenticated role to the
            # PostgreSQL instance this host already runs for Immich. No
            # dbpassFile: with createLocally the connection goes over the unix
            # socket as the nextcloud user.
            database.createLocally = true;

            config = {
              dbtype = "pgsql";

              # The username is also Nextcloud's internal ID and cannot be
              # changed afterwards, which is why it comes from identity rather
              # than being spelled out here.
              adminuser = identity.user;
              adminpassFile = config.sops.secrets."nextcloud_admin_password".path;
            };

            # File-lock caching through a Redis unix socket, which the module
            # provisions itself. Nextcloud's admin overview reports a missing
            # memory cache as a warning, and the Notes app's sync does enough
            # small writes for the locking to matter.
            configureRedis = true;

            # Notes are text. This is the ceiling for attachments, and it also
            # sets PHP's memory_limit.
            maxUploadSize = "512M";

            # The whole point of this instance: one app, pinned by nixpkgs.
            #
            # extraApps installs from the store path and disables the appstore
            # implicitly; appstoreEnable = false says so explicitly, so the
            # web UI cannot pull in a second app that then has to be upgraded
            # on Nextcloud's schedule rather than this flake's. Nextcloud
            # still ships its own bundled apps (dashboard, photos, activity,
            # …) and enables them on install — disable the ones you do not
            # want afterwards, they are not controllable from here:
            #   nextcloud-occ app:disable photos
            appstoreEnable = false;
            extraAppsEnable = true;
            extraApps = { inherit (pkgs.nextcloud35Packages.apps) notes; };

            settings = {
              # Both names, even though `header_up Host` means Nextcloud only
              # ever sees publicHost: dropping the ipv6 one would turn a
              # future vhost edit into an "untrusted domain" page rather than
              # a working site.
              trusted_domains = [
                publicHost
                ipv6Host
              ];

              # Caddy is on this host, so the only hop to trust is loopback.
              # Without this, X-Forwarded-Proto above is ignored.
              trusted_proxies = [
                "127.0.0.1"
                "::1"
              ];

              # Link generation does not see Caddy's TLS, only nginx's plain
              # HTTP, so it has to be told.
              overwriteprotocol = "https";

              # Land on the Notes app instead of the dashboard: hitting
              # https://notes.ogama.me/ redirects to /apps/notes. Done here
              # rather than with a Caddy `redir` on "/" because this is the
              # only form that survives every entry point — the login
              # redirect, the "go home" logo in the app's own header, and the
              # /index.php/ variant all route through this setting, while a
              # vhost-level redirect would only catch the bare root. Takes a
              # comma-separated fallback list; one app is all this runs.
              defaultapp = "notes";

              # Nextcloud's setup checks nag about both of these. The phone
              # region only affects how bare phone numbers are parsed.
              default_phone_region = "FR";
              maintenance_window_start = 2;
            };
          };

          # The module declares its nginx vhost on whatever nginx's default
          # listen is, which is 0.0.0.0:80 — already Caddy's. Overriding the
          # listen here is what keeps nginx on loopback and behind Caddy like
          # every other service on this host, and it is why no firewall port
          # is opened below.
          services.nginx.virtualHosts.${publicHost}.listen = [
            {
              addr = "127.0.0.1";
              inherit port;
            }
          ];

          # Public, with ACME, like jellyfin/rustical/opencloud. The exposure
          # is real and deliberate: this is a login form on the internet.
          # Nextcloud does rate-limit logins and supports 2FA — turn it on for
          # the admin account in the web UI, which is the one account here
          # that can install code.
          services.caddy.virtualHosts."https://${ipv6Host}" = {
            extraConfig = ''
              encode zstd gzip
              ${proxy}
            '';
          };
          services.caddy.virtualHosts."https://${publicHost}" = {
            extraConfig = ''
              encode zstd gzip
              ${proxy}
            '';
          };

          # caddy.nix's "http://*.${domain}" catch-all claims port 80 for
          # every subdomain, so Caddy will not add this redirect itself and an
          # http:// link would land on that catch-all's 404.
          services.caddy.virtualHosts."http://${ipv6Host}" = {
            extraConfig = ''
              redir https://{host}{uri} permanent
            '';
          };
        }
      );
    };

  # Nothing in the user environment: the client is a phone app, and the
  # desktop side of notes is whatever editor opens a .md file. Registering the
  # declaration is still required, so _toggles.nix can set the flag.
  flake.featureModules.home.nextcloud = sharedOptions;
}
