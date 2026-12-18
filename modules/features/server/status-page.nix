{ ... }:
let
  # Declared on both sides so a host's _toggles.nix can set it from either.
  sharedOptions =
    { lib, ... }:
    {
      options.ogama.server.statusPage.enable = lib.mkEnableOption "the Gatus status page";
    };
in
{
  flake.featureModules.nixos.statusPage =
    {
      lib,
      cfg,
      config,
      ...
    }:
    {
      imports = [ sharedOptions ];

      config = lib.mkIf config.ogama.server.statusPage.enable (
        let
          host = "status.tail.${config.ogama.server.domain}";

          # Borg jobs are oneshot systemd units on a timer, not HTTP services, so
          # they're probed the same way "LSI deploy" is: a Prometheus query against
          # node-exporter's systemd collector (already scraping every unit's state,
          # borg jobs included, via enabledCollectors = [ "systemd" ] in
          # grafana.nix) rather than a URL. 2m interval, same reasoning as LSI
          # deploy — nothing here is cheap enough to poll at the default 15s, and
          # borg jobs only run "daily" so a failure doesn't need sub-minute
          # detection.
          mkBorgEndpoint = name: unit: {
            inherit name;
            group = "backup";
            url =
              "http://127.0.0.1:9001/api/v1/query?query="
              + "node_systemd_unit_state%7Bname%3D%22${unit}.service%22%2Cstate%3D%22failed%22%7D";
            interval = "2m";
            conditions = [
              "[BODY].data.result[0].value[1] == 0"
              "[RESPONSE_TIME] < 300"
            ];
          };
        in
        {
          # Gatus actively probes each service and exposes the result as plain,
          # unauthenticated JSON at /api/v1/endpoints/statuses. This is what the
          # Quickshell desktop widget reads: a boolean "is it answering" costs one
          # unauthenticated GET, where the same question asked of Grafana needs a
          # provisioned token and a range query. It also catches a wedged service,
          # which systemd's unit state (what node-exporter's "systemd" collector
          # reports) cannot.
          services.gatus = {
            enable = true;

            # No openFirewall: Gatus binds loopback and is only reached through
            # Caddy, which is itself only resolvable on the tailnet.

            settings = {
              web = {
                address = "127.0.0.1";
                # Not Gatus's own default of 8080 — services.qbittorrent.webuiPort
                # already holds that port on this host.
                port = 8085;
              };

              # The default store is in-memory, so every rebuild would blank the
              # rolling `results` history the widget draws its sparklines from.
              # The unit runs with DynamicUser + StateDirectory=gatus, so
              # /var/lib/gatus is the writable path available to it.
              storage = {
                type = "sqlite";
                path = "/var/lib/gatus/data.db";
              };

              # Every endpoint declares exactly two conditions, in this order:
              # status first, response time second. The widget reads
              # `conditionResults` positionally to tell three states apart —
              # status failed => down, status ok but time failed => degraded,
              # both ok => up. Collapsing them into one condition, or swapping
              # the order, silently destroys the middle tier.
              #
              # `key` is "{group}_{name}" lowercased with spaces/dots/slashes/
              # underscores turned into "-" (gatus config/key/key.go). It is the
              # join key between a row, its Prometheus metrics and its widget
              # label, so renaming a group or an endpoint is an API break.
              #
              # Probing goes through the public hostname wherever a vhost exists:
              # the question is "can I use this", and that path includes DNS,
              # Tailscale, Caddy and the backend. If Caddy dies every row goes red
              # at once, which is correct — the Caddy row says why. Immich ML and
              # Samba have no vhost and are probed directly.
              endpoints = [
                {
                  name = "Jellyfin";
                  group = "media";
                  # "/" answers 302 (redirect to /web/), which would fail
                  # [STATUS] == 200 even on a perfectly healthy Jellyfin.
                  # https, not http: the public vhost is https-only (see
                  # jellyfin.nix) — plain http falls through to caddy.nix's
                  # wildcard catch-all and 404s.
                  url = "https://jellyfin.${config.ogama.server.domain}/health";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "Immich";
                  group = "media";
                  # https, not http: the public vhost is https-only (see
                  # immich.nix) — plain http falls through to caddy.nix's
                  # wildcard catch-all and 404s.
                  url = "https://immich.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # services.immich.machine-learning exposes no port option; 3003
                  # was read off the running system (ss -ltnp) and /ping answers
                  # 200 "pong" there.
                  name = "Immich ML";
                  group = "media";
                  url = "http://127.0.0.1:3003/ping";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "Samba";
                  group = "files";
                  url = "tcp://127.0.0.1:445";
                  interval = "15s";
                  # A TCP probe has no status code, so [CONNECTED] takes the first
                  # slot the widget expects the status condition in.
                  conditions = [
                    "[CONNECTED] == true"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "qBittorrent";
                  group = "files";
                  url = "http://qbittorrent.tail.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # Caddy's own admin API, which also serves the metrics Prometheus
                  # scrapes. Probed on loopback by necessity: proxying Caddy
                  # through Caddy would only ever prove Caddy is up.
                  name = "Caddy";
                  group = "web";
                  url = "http://127.0.0.1:2019/metrics";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "Grafana";
                  group = "web";
                  url = "http://grafana.tail.${config.ogama.server.domain}/api/health";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # Joplin Server runs in docker (see joplin.nix). /api/ping
                  # is its health endpoint and answers 200 {"status":"ok"}; "/"
                  # redirects to /login, which would fail [STATUS] == 200.
                  name = "Joplin";
                  group = "dev";
                  url = "http://joplin.tail.${config.ogama.server.domain}/api/ping";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # Nextcloud, which this host runs only for its Notes app
                  # (see nextcloud.nix). /status.php is unauthenticated and
                  # answers 200 with the version JSON; "/" redirects to
                  # /login, which would fail [STATUS] == 200.
                  #
                  # Probed on the ipv6 name, not the public one: that name's
                  # AAAA points straight at oserv, so this row does not go red
                  # when the friend's VPS — which fronts the public name for
                  # IPv4 clients — is unregistered or down.
                  #
                  # 600ms, not the 300 every other row uses: this is PHP-FPM
                  # plus Postgres plus two proxies, and 300 would park the row
                  # permanently in the widget's "degraded" tier, which would
                  # make the one tier that means something useless here.
                  name = "Notes";
                  group = "dev";
                  url = "https://notes.${config.ogama.server.ipv6Host}/status.php";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 600"
                  ];
                }
                {
                  name = "Wakapi";
                  group = "dev";
                  # https, not http: the public vhost is https-only (see
                  # wakapi.nix) — plain http falls through to caddy.nix's
                  # wildcard catch-all and 404s.
                  url = "https://wakapi.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # Rustical answers 200 "Pong!" on /ping with no auth. "/" is the web
                  # frontend, which redirects to /frontend/login.
                  #
                  # https, not http: the public vhost is https-only (see rustical.nix)
                  # — plain http falls through to caddy.nix's wildcard catch-all and
                  # 404s. A tailnet-only probe would dodge that, but
                  # "rustical.tail.${config.ogama.server.domain}" has no DNS record at
                  # all (confirmed with `dig` against both the local resolver and
                  # 1.1.1.1) — jellyfin.tail has the same gap, just unprobed — so this
                  # goes through the public name like Immich/Jellyfin do.
                  name = "Rustical";
                  group = "calendar";
                  url = "https://rustical.${config.ogama.server.domain}/ping";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  # calendar_syncer's `guard` middleware no longer answers plain 401:
                  # an unauthenticated GET gets a 303 to /login, which Gatus's client
                  # follows, landing on the login page itself (200). Confirmed live —
                  # `curl -sv` shows the 303/Location, Gatus's recorded status is 200.
                  # A dead or wedged service still fails this; a correctly secured one
                  # does not look down just because the probe sends no credentials.
                  name = "Calsync";
                  group = "calendar";
                  url = "http://calsync.tail.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                # {
                #   # Probes the CORS proxy, not the static site: Caddy serves the site
                #   # from the nix store and would answer 200 with the proxy unit dead,
                #   # and the proxy is the half that can actually break. handle_path
                #   # strips /proxy, so this lands on the proxy's own /health.
                #   name = "Calino";
                #   group = "calendar";
                #   url = "http://calino.${config.ogama.server.domain}/proxy/health";
                #   interval = "15s";
                #   conditions = [
                #     "[STATUS] == 200"
                #     "[RESPONSE_TIME] < 300"
                #   ];
                # }
                {
                  # Probed on the VPS-fronted public name, like the other
                  # internet-facing services here.
                  name = "OpenCloud";
                  group = "files";
                  url = "https://cloud.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "LSI vitrine";
                  group = "web";
                  url = "https://lsi.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "LSI app";
                  group = "web";
                  url = "https://app.lsi.ipv6.${config.ogama.server.domain}";
                  interval = "15s";
                  conditions = [
                    "[STATUS] == 200"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                {
                  name = "LSI deploy";
                  group = "web";
                  url =
                    "http://127.0.0.1:9001/api/v1/query?query="
                    + "node_systemd_unit_state%7Bname%3D%22la-scene-interieure-maj.service%22%2Cstate%3D%22failed%22%7D";
                  interval = "2m";
                  conditions = [
                    "[BODY].data.result[0].value[1] == 0"
                    "[RESPONSE_TIME] < 300"
                  ];
                }
                (mkBorgEndpoint "Borg SSD" "borgbackup-job-ssd-backup")
                (mkBorgEndpoint "Borg HDD share" "borgbackup-job-hdd-share-public-backup")
                (mkBorgEndpoint "Borg Immich" "borgbackup-job-hdd-app-immich-backup")
                (mkBorgEndpoint "Borg Jellyfin" "borgbackup-job-hdd-app-jellyfin-backup")
                (mkBorgEndpoint "Borg OpenCloud" "borgbackup-job-hdd-app-opencloud-backup")
                (mkBorgEndpoint "Borg Document" "borgbackup-job-hdd-document-backup")
                (mkBorgEndpoint "Borg Immich External Library" "borgbackup-job-hdd-immich-external-library-backup")
              ];
            };
          };

          services.caddy.virtualHosts."http://${host}" = {
            extraConfig = ''
              reverse_proxy http://127.0.0.1:${toString config.services.gatus.settings.web.port}
            '';
          };
        }
      );
    };

  flake.featureModules.home.statusPage = sharedOptions;
}
