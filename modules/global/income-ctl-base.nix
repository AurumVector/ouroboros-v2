# income-ctl-base.nix -- GLOBAL scope, imported directly in your base host
# config (outside any specialisation).
#
# Patched per Fase 1 audit: /tmp/income-ctl-err (a fixed, predictable path
# written to by a root-run script -- a real symlink-attack surface) replaced
# with `mktemp`, generated fresh per invocation and cleaned up on every exit
# path, not left behind or relied on as a shared/predictable location.

{ config, lib, pkgs, ... }:

let
  incomeCtl = pkgs.writeShellScriptBin "income-ctl" ''
    set -euo pipefail

    if [ "$(id -u)" -ne 0 ]; then
      exec sudo "$0" "$@"
    fi

    SPEC_SWITCH=/run/current-system/specialisation/income/bin/switch-to-configuration
    BASE_SWITCH=/run/current-system/bin/switch-to-configuration

    if [ ! -x "$SPEC_SWITCH" ]; then
      echo "ERROR: $SPEC_SWITCH not found -- rebuild after wiring up" >&2
      echo "specialisation.income.configuration.imports." >&2
      exit 1
    fi

    enter_specialisation() {
      echo "Activating income specialisation (this-boot-only, via 'test')..."
      "$SPEC_SWITCH" test
    }

    leave_specialisation() {
      echo "Reverting to base configuration (this-boot-only, via 'test')..."
      "$BASE_SWITCH" test
    }

    # Hardcoded on purpose (3 known modes) -- if a 4th mode is ever added,
    # this list is the one place that MUST be updated too, or `stop` will
    # silently leave the new mode's services running.
    stop_targets() {
      systemctl stop income-max.target income-light.target income-burst.target 2>/dev/null || true
    }

    # mktemp, not a fixed /tmp path: generated fresh per call, unpredictable,
    # and explicitly removed on every exit path below -- no stray file left
    # behind, no shared predictable path for another local process to have
    # pre-staged as a symlink.
    start_target_with_retry() {
      local target="$1"
      local errfile
      errfile=$(mktemp)
      for i in 1 2 3 4 5; do
        if systemctl start "$target" 2>"$errfile"; then
          rm -f "$errfile"
          return 0
        fi
        if ! grep -q "not found\|not loaded" "$errfile"; then
          cat "$errfile" >&2
          rm -f "$errfile"
          return 1
        fi
        sleep 0.5
      done
      echo "ERROR: $target still not recognized by systemd after 2.5s of retrying." >&2
      echo "This means switch-to-configuration test did NOT register the new" >&2
      echo "units in time (or at all) -- confirm manually with:" >&2
      echo "  systemctl daemon-reload && systemctl list-units 'income-*'" >&2
      rm -f "$errfile"
      return 1
    }

    case "''${1:-}" in
      start)
        case "''${2:-}" in
          max|light|burst)
            MODE="$2"
            stop_targets
            enter_specialisation
            start_target_with_retry "income-$MODE.target"
            echo "Mode $MODE active. Dashboard: http://localhost:3000"
            ;;
          *) echo "Usage: income-ctl start {max|light|burst}" >&2; exit 1 ;;
        esac
        ;;
      stop)
        stop_targets
        leave_specialisation
        echo "Stopped. Back on base configuration."
        ;;
      status)
        systemctl status income-max.target income-light.target income-burst.target --no-pager 2>/dev/null || echo "Not in income specialisation."
        ;;
      *)
        echo "Usage: income-ctl {start max|start light|start burst|stop|status}" >&2; exit 1
        ;;
    esac
  '';
in
{
  environment.systemPackages = [
    incomeCtl
    pkgs.linuxPackages.cpupower
  ];

  services.prometheus = {
    enable = true;
    stateDir = "var/lib/prometheus2";
    exporters.node.enable = true;
    scrapeConfigs = [
      { job_name = "node"; static_configs = [{ targets = [ "127.0.0.1:9100" ]; }]; }
      { job_name = "nvidia"; static_configs = [{ targets = [ "127.0.0.1:9835" ]; }]; }
      { job_name = "xmrig"; static_configs = [{ targets = [ "127.0.0.1:7979" ]; }]; }
    ];
  };

  systemd.services.income-nvidia-exporter = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${pkgs.prometheus-nvidia-gpu-exporter}/bin/prometheus-nvidia-gpu-exporter --web.listen-address=127.0.0.1:9835";
  };

  systemd.services.income-json-exporter = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${pkgs.prometheus-json-exporter}/bin/json_exporter --config.file=${pkgs.writeText "json-exporter.yml" ''
      modules:
        xmrig:
          metrics:
            - name: xmrig_hashrate_total
              path: "{.hashrate.total[0]}"
    ''}";
  };

  services.grafana = {
    enable = true;
    dataDir = "/persist/var/lib/grafana";
    settings = {
      server = { http_addr = "127.0.0.1"; http_port = 3000; };
      "auth.anonymous" = { enabled = true; org_role = "Admin"; };
      security.secret_key = "$__file{/persist/secrets/grafana-secret-key}";
    };
    provision.enable = true;
    provision.datasources.settings.datasources = [{
      name = "Prometheus"; type = "prometheus"; url = "http://127.0.0.1:9090"; isDefault = true;
    }];
  };
}
