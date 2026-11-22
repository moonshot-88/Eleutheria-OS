# ---------------------------------------------------------------------------
# AegisOS — network OpSec: default-deny nftables firewall, encrypted DNS,
# per-network MAC randomization, WireGuard kill-switch, optional Tor.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  vpn = config.aegis.security.vpn;
  wgPort = 51820; # WireGuard endpoint port; change to match your provider
in
{
  config = lib.mkMerge [
    # ------------------------------------------------------------------
    # Baseline: NetworkManager + hardened defaults
    # ------------------------------------------------------------------
    {
      networking = {
        networkmanager = {
          enable = true;
          # dnscrypt-proxy2 owns DNS — NM must not touch resolv.conf.
          dns = "none";
          wifi = {
            powersave = false;
            scanRandMacAddress = true; # random MAC even while scanning
          };
          settings = {
            connection = {
              # Fresh random MAC per connection profile (Ethernet + Wi-Fi).
              "ethernet.cloned-mac-address" = "random";
              "wifi.cloned-mac-address" = "random";
            };
          };
        };

        # resolved would squat on 127.0.0.53 — we run dnscrypt on :53.
        nameservers = [ "127.0.0.1" "::1" ];

        # nftables-backed, default-deny inbound/forward.
        nftables.enable = true;
        firewall = {
          enable = true;
          allowPing = false;
          logRefusedConnections = false;
          logRefusedPackets = false;
          # No TCP/UDP ports are opened on any AegisOS host by default.
          allowedTCPPorts = [ ];
          allowedUDPPorts = [ ];
        };
      };

      services.resolved.enable = false;
    }

    # ------------------------------------------------------------------
    # Encrypted DNS: DNSCrypt-Proxy2 with DNSSEC, DoH/DoT upstreams.
    # ------------------------------------------------------------------
    {
      # NOTE: in nixos-26.05 the module was renamed services.dnscrypt-proxy
      # (the -2 suffix is gone); the settings schema is unchanged.
      services.dnscrypt-proxy = {
        enable = true;
        settings = {
          listen_addresses = [ "127.0.0.1:53" "[::1]:53" ];
          ipv4_servers = true;
          ipv6_servers = true;
          dnscrypt_servers = true;
          doh_servers = true;

          # Strictest trio: only resolvers that validate DNSSEC, keep no
          # logs, and do not filter answers.
          require_dnssec = true;
          require_nolog = true;
          require_nofilter = true;

          server_names = [ "cloudflare" "quad9-doh-ip4-port443-nofilter-pri" ];
          fallback_resolvers = [ "9.9.9.9:53" "1.1.1.1:53" ];
          ignore_system_dns = true;

          cache = true;
          cache_size = 4096;
          cache_min_ttl = 2400;
          cache_max_ttl = 86400;
          cache_neg_min_ttl = 60;
          cache_neg_max_ttl = 600;

          # Cloaking + blocklist hooks stay available for the user.
          sources.public-resolvers = {
            urls = [
              "https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md"
              "https://download.dnscrypt.info/resolvers-list/v3/public-resolvers.md"
            ];
            cache_file = "/var/lib/dnscrypt-proxy/public-resolvers.md";
            minisign_key = "RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3";
            refresh_delay = 72;
            prefix = "";
          };
        };
      };
    }

    # ------------------------------------------------------------------
    # WireGuard tunnel + absolute kill-switch (only when enabled).
    #
    # Leak model: the killswitch table owns the OUTPUT hook with policy
    # drop. Traffic may leave only via lo, via the wg interface itself,
    # to LAN ranges (optional), or to the tunnel endpoint port. If the
    # tunnel drops, every other packet — including DNS — is discarded.
    # ------------------------------------------------------------------
    (lib.mkIf vpn.enable {
      networking.wg-quick.interfaces.${vpn.interface} = {
        configFile =
          if vpn.configFile != null then
            vpn.configFile
          else
            "/persist/secrets/${vpn.interface}.conf";
        autostart = true;
      };

      networking.nftables.tables."aegis-killswitch" = {
        family = "inet";
        content = ''
          chain output {
            type filter hook output priority filter - 5; policy drop;
            oifname "lo" accept comment "loopback always allowed"
            oifname "${vpn.interface}" accept comment "traffic inside the tunnel"
            udp sport 68 udp dport 67 accept comment "DHCPv4 client renewal"
            udp dport ${toString wgPort} accept comment "WireGuard endpoint handshake"
            ${lib.optionalString vpn.allowLAN ''
              ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16 } accept comment "LAN allowed outside tunnel"
              ip6 daddr { fc00::/7, fe80::/10 } accept comment "ULA/link-local allowed"
            ''}
            counter drop comment "kill-switch: nothing leaves clearnet"
          }
        '';
      };
    })

    # ------------------------------------------------------------------
    # Optional Tails-style Tor transparent workspace.
    # `tor-workspace <cmd>` runs a command with all traffic forced over Tor.
    # ------------------------------------------------------------------
    (lib.mkIf config.aegis.security.torWorkspace {
      services.tor = {
        enable = true;
        openFirewall = false;
        client = {
          enable = true;
          dns.enable = true;
          transparentProxy.enable = true;
          socksListenAddress = {
            addr = "127.0.0.1";
            port = 9050;
          };
        };
        settings = {
          AvoidDiskWrites = 1;
          HardwareAccel = 1;
          SafeLogging = 1;
        };
      };

      environment.systemPackages = with pkgs; [
        tor
        torsocks
        nyx # terminal Tor monitor
        (writeShellScriptBin "tor-workspace" ''
          # Run a program fully inside the Tor network.
          # Usage: tor-workspace librewolf
          if [ $# -eq 0 ]; then
            echo "usage: tor-workspace <command> [args...]" >&2
            exit 2
          fi
          exec ${torsocks}/bin/torsocks --isolate "$@"
        '')
      ];
    })
  ];
}
