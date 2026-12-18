{
  config,
  agenix,
  private,
  ...
}:
let
  networkInterface = config.server_base.networkInterface;
in
{
  imports = [ agenix.nixosModules.default ];
  users.groups.miniflux-secrets = { };
  age.secrets = {
    "batou/miniflux_admin" = {
      file = private.secretPath {
        host = "batou";
        name = "miniflux_admin";
      };
      group = "miniflux-secrets";
      mode = "0440";
    };
  };
  services.miniflux = {
    enable = true;
    config = {
      LISTEN_ADDR = "0.0.0.0:51234";
      POLLING_PARSING_ERROR_LIMIT = 0;
      POLLING_FREQUENCY = 60;
      SCHEDULER_ROUND_ROBIN_MIN_INTERVAL = 60;
      # Needed to fetch feeds through the local Caddy proxy (127.0.0.1:51235)
      FETCHER_ALLOW_PRIVATE_NETWORKS = 1;
    };
    adminCredentialsFile = config.age.secrets."batou/miniflux_admin".path;
  };
  systemd.services.miniflux.serviceConfig.SupplementaryGroups = [ "miniflux-secrets" ];
  networking.firewall.interfaces.${networkInterface}.allowedTCPPorts = [ 51234 ];

  # Local proxy for Redlisten feeds. Rewrites Cache-Control so Miniflux's
  # round-robin scheduler only re-checks these feeds every 12 hours.
  # Subscribe in Miniflux as http://127.0.0.1:51235/redlisten/<path>
  services.caddy = {
    enable = true;
    virtualHosts."http://:51235".extraConfig = ''
      bind 127.0.0.1
      handle_path /redlisten/* {
        reverse_proxy https://api.redlisten.com {
          header_up Host {upstream_hostport}
          header_down Cache-Control "public, max-age=43200"
          header_down -Expires
          # Miniflux only honors max-age on 200 responses; on a 304 it falls
          # back to the min interval. Strip validators so it never gets a 304.
          header_down -ETag
          header_down -Last-Modified
        }
      }
      respond 404
    '';
  };
}
