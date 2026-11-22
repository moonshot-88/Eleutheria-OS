# ---------------------------------------------------------------------------
# AegisOS — per-app network isolation & declarative compartments (Phase 2).
#
#   1. OpenSnitch egress firewall (aegis.compartments.opensnitch)
#      eBPF process tracking, nftables backend, GUI prompt on unknown
#      outbound connections, declarative seed rules for the OS core.
#
#   2. Network namespaces (aegis.compartments.netns)
#      clearnet-direct / vpn-strict / tor-anon — veth pairs into the root
#      namespace with nftables policy: clearnet NATs straight out,
#      vpn-strict is fwmark-routed exclusively into wg0 (fails closed),
#      tor-anon is REDIRECTed into Tor's TransPort/DNSPort.
#
#   3. Compartment launchers (aegis.compartments.enable)
#      aegis-run-work / aegis-run-browsing  — bubblewrap, shared session,
#                                             secrets masked / isolated home
#      aegis-run-untrusted / aegis-run-tor  — delegate to aegis-disp
#                                             (ephemeral cage+bwrap RAM sandboxes)
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.compartments;
  user = config.aegis.user.name;
  vpn = config.aegis.security.vpn;
  torEnabled = config.aegis.security.torWorkspace;

  # ---------------------------------------------------------------------
  # aegis-netns-exec: run a command inside an egress profile, privileges
  # dropped straight back to the calling user via runuser. The sudoers
  # rules below pin the full argv shape, so the helper cannot be abused
  # for a root shell.
  # ---------------------------------------------------------------------
  aegis-netns-exec = pkgs.writeShellScriptBin "aegis-netns-exec" ''
    set -euo pipefail
    profile="''${1:?usage: aegis-netns-exec <profile> <cmd> [args...]}"
    shift
    case "$profile" in
      clearnet-direct|vpn-strict|tor-anon) ;;
      *) echo "aegis-netns-exec: invalid profile '$profile'" >&2; exit 2 ;;
    esac
    exec sudo -n ${pkgs.iproute2}/bin/ip netns exec "$profile" \
      ${pkgs.util-linux}/bin/runuser -u "$USER" -- "$@"
  '';

  # ---------------------------------------------------------------------
  # aegis-run: the bubblewrap compartment launcher.
  # work     — full session, but SSH/GPG/keyring dirs are masked out
  # browsing — full session with a SEPARATE persistent home
  # untrusted/tor — disposable cage+bwrap sandboxes via aegis-disp
  # ---------------------------------------------------------------------
  aegis-run = pkgs.writeShellScriptBin "aegis-run" ''
    set -euo pipefail
    comp="''${1:?usage: aegis-run <work|browsing|untrusted|tor> <cmd> [args...]}"
    shift
    [ $# -gt 0 ] || { echo "aegis-run: no command" >&2; exit 2; }

    runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

    case "$comp" in
      untrusted)
        exec aegis-disp --net vpn-strict --name untrusted -- "$@"
        ;;
      tor)
        exec aegis-disp --net tor-anon --name tor -- "$@"
        ;;
      work|browsing)
        ;;
      *)
        echo "aegis-run: unknown compartment '$comp'" >&2
        exit 2
        ;;
    esac

    if [ "$comp" = browsing ]; then
      home_dir="/var/lib/aegis/compartments/browsing"
    else
      home_dir="$HOME"
    fi

    args=(
      --die-with-parent --new-session
      --proc /proc
      --dev /dev
      --dev-bind /dev/dri /dev/dri
      --dev-bind /dev/snd /dev/snd
      --tmpfs /tmp
      --ro-bind /nix/store /nix/store
      --ro-bind /etc/resolv.conf /etc/resolv.conf
      --ro-bind /etc/fonts /etc/fonts
      --ro-bind /etc/ssl /etc/ssl
      --ro-bind /etc/localtime /etc/localtime
      --bind "$home_dir" "$home_dir"
      --setenv HOME "$home_dir"
      --setenv AEGIS_COMPARTMENT "$comp"
      # session IPC: shared by design for daily-driver compartments
      --ro-bind-try "$runtime/wayland-0" "$runtime/wayland-0"
      --ro-bind-try "$runtime/pipewire-0" "$runtime/pipewire-0"
      --ro-bind-try "$runtime/pulse" "$runtime/pulse"
      --ro-bind-try "$runtime/bus" "$runtime/bus"
      --ro-bind-try "$runtime/dconf" "$runtime/dconf"
      --chdir "$home_dir"
    )

    if [ "$comp" = work ]; then
      # work apps never see credentials
      args+=(
        --tmpfs "$HOME/.ssh"
        --tmpfs "$HOME/.gnupg"
        --tmpfs "$HOME/.local/share/keyrings"
      )
    fi

    if [ "$comp" = browsing ]; then
      # browser compartment reaches the Downloads exchange point only
      [ -d "$HOME/Downloads" ] && args+=(--ro-bind "$HOME/Downloads" "$home_dir/Downloads")
      args+=(--setenv MOZ_ENABLE_WAYLAND 1 --setenv QT_QPA_PLATFORM wayland)
    fi

    exec bwrap "''${args[@]}" "$@"
  '';

  mkRunner = name: pkgs.writeShellScriptBin "aegis-run-${name}" ''
    exec ${aegis-run}/bin/aegis-run ${name} "$@"
  '';

  aegis-disp = pkgs.writeShellScriptBin "aegis-disp"
    (builtins.readFile ../../tools/aegis-disp/aegis-disp.sh);

  # Compartment registry consumed by aegisd (opsec.compartments).
  registry = builtins.toJSON {
    compartments = [
      { name = "work";      kind = "bwrap-persistent"; net = "host";
        clipboard = "shared"; home = "masked-secrets"; }
      { name = "browsing";  kind = "bwrap-persistent"; net = "host";
        clipboard = "shared"; home = "/var/lib/aegis/compartments/browsing"; }
      { name = "untrusted"; kind = "disposable";       net = "vpn-strict";
        clipboard = "isolated"; home = "tmpfs"; }
      { name = "tor";       kind = "disposable";       net = "tor-anon";
        clipboard = "isolated"; home = "tmpfs"; }
    ];
  };

  # OpenSnitch seed rules (JSON value per rule file). The GUI prompt
  # handles everything else; these keep the OS itself unblocked.
  osRule = { name, operand, data }: {
    inherit name;
    enabled = "true";
    precedence = "false";
    action = "allow";
    duration = "always";
    operator = {
      type = "simple";
      sensitive = "false";
      inherit operand data;
    };
  };
in
{
  config = lib.mkMerge [

    # ---- OpenSnitch --------------------------------------------------------
    (lib.mkIf (cfg.opensnitch && config.aegis.desktop.enable) {
      services.opensnitch = {
        enable = true;
        settings = {
          ProcMonitorMethod = "ebpf";
          Firewall = "nftables";
          DefaultAction = "allow";
          DefaultDuration = "until restart";
          InterceptUnknown = true;
          LogLevel = 1;
        };
        rules = {
          "00-dnscrypt" = osRule {
            name = "allow-dnscrypt-proxy";
            operand = "process.path";
            data = "${pkgs.dnscrypt-proxy}/bin/dnscrypt-proxy";
          };
          "01-networkmanager" = osRule {
            name = "allow-networkmanager";
            operand = "process.path";
            data = "${pkgs.networkmanager}/bin/NetworkManager";
          };
          "02-timesyncd" = osRule {
            name = "allow-systemd-timesyncd";
            operand = "process.path";
            data = "/nix/store/var/nix/profiles/system/sw/bin/timesyncd";
          };
        };
      };

      environment.systemPackages = [ pkgs.opensnitch-ui ];

      home-manager.users.${user} = { ... }: {
        systemd.user.services.opensnitch-ui = {
          Unit = {
            Description = "OpenSnitch prompt UI (egress firewall)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = "${pkgs.opensnitch-ui}/bin/opensnitch-ui";
            Restart = "on-failure";
            RestartSec = 3;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    })

    # ---- Network namespaces --------------------------------------------------
    (lib.mkIf cfg.netns {
      # Forwarding is required for veth egress. The forward chain below is
      # default-drop and only passes compartment veth traffic, so the
      # hardening posture (no routing for host interfaces) is preserved.
      boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkOverride 800 1;

      # dnscrypt-proxy also listens on the compartment veth addresses so
      # clearnet-direct/vpn-strict sandboxes get encrypted DNS too.
      services.dnscrypt-proxy.settings.listen_addresses = [
        "10.212.0.1:53"
        "10.210.0.1:53"
      ];
      systemd.services.dnscrypt-proxy.after = [ "aegis-netns.service" ];

      # Per-namespace resolv.conf (ip netns binds /etc/netns/<name>/ over
      # /etc automatically for processes in the namespace).
      environment.etc = {
        "netns/clearnet-direct/resolv.conf".text = "nameserver 10.212.0.1\n";
        "netns/vpn-strict/resolv.conf".text = "nameserver 10.210.0.1\n";
        "netns/tor-anon/resolv.conf".text = "nameserver 10.211.0.1\n";
      };

      systemd.services.aegis-netns = {
        description = "AegisOS network namespace egress profiles";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-pre.target" "wg-quick-wg0.service" ];
        before = [ "network.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "aegis-netns-up" (builtins.readFile ./netns-up.sh);
          ExecStop = pkgs.writeShellScript "aegis-netns-down" (builtins.readFile ./netns-down.sh);
        };
      };

      networking.nftables.tables."aegis-netns" = {
        family = "inet";
        content = ''
          chain forward {
            type filter hook forward priority filter; policy drop;
            ct state established,related accept comment "return traffic"
            iifname "v-clr" accept comment "clearnet compartment"
            iifname "v-vpn" oifname "${vpn.interface}" accept comment "vpn-strict only into the tunnel"
            # v-tor never forwards: REDIRECT below captures everything.
          }

          chain prerouting_mangle {
            type filter hook prerouting priority mangle; policy accept;
            iifname "v-vpn" meta mark set 0x00000076 comment "tag vpn-strict egress"
          }

          chain prerouting_nat {
            type nat hook prerouting priority dstnat; policy accept;
            ${lib.optionalString torEnabled ''
              iifname "v-tor" udp dport 53 redirect to :5353 comment "tor-anon DNS"
              iifname "v-tor" meta l4proto tcp redirect to :9040 comment "tor-anon TCP"
            ''}
          }

          chain postrouting_nat {
            type nat hook postrouting priority srcnat; policy accept;
            oifname "${vpn.interface}" ip saddr 10.210.0.0/30 masquerade comment "vpn-strict out the tunnel"
            ip saddr 10.212.0.0/30 masquerade comment "clearnet compartment"
          }
        '';
      };

      # Tor listener addresses for the tor-anon namespace.
      services.tor.settings = lib.mkIf torEnabled {
        TransPort = [ "10.211.0.1:9040" ];
        DNSPort = [ "10.211.0.1:5353" ];
      };

      # sudoers: pinned argv per profile — the user can only re-enter
      # namespaces as themselves.
      security.sudo.extraRules = [
        {
          users = [ user ];
          commands = map
            (profile: {
              command = "${pkgs.iproute2}/bin/ip netns exec ${profile} "
                + "${pkgs.util-linux}/bin/runuser -u ${user} -- *";
              options = [ "NOPASSWD" ];
            })
            [ "clearnet-direct" "vpn-strict" "tor-anon" ];
        }
      ];
    })

    # ---- Compartment launchers ------------------------------------------------
    (lib.mkIf (cfg.enable && config.aegis.desktop.enable) {
      environment.systemPackages = [
        aegis-run
        (mkRunner "work")
        (mkRunner "browsing")
        (mkRunner "untrusted")
        (mkRunner "tor")
        aegis-disp
        aegis-netns-exec
        pkgs.bubblewrap
        pkgs.cage
      ];

      # Persistent home for the browsing compartment.
      systemd.tmpfiles.rules = [
        "d /var/lib/aegis/compartments/browsing 0700 ${user} users -"
      ];

      # Registry read by aegisd's opsec.compartments probe.
      environment.etc."aegis/compartments.json".text = registry;
    })
  ];
}
