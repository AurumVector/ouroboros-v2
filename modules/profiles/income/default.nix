# income-specialisation.nix -- SPECIALISATION scope only.
#   specialisation.income.configuration.imports = [ ./income-specialisation.nix ];
#
# Patched per Fase 1 audit:
#   - monerod now explicitly wants/after network-online.target (was missing --
#     real risk of a cold-boot race where monerod starts before the interface
#     is actually up)
#   - xmrig now has an explicit Restart=on-failure / RestartSec=10s, matching
#     p2pool's policy, instead of relying on services.xmrig's unverified default
#   - The Nosana quota calculation's confusing ${"$RESERVED_COUNT"} (a Nix
#     string that evaluated to its own literal content -- functionally correct
#     but needlessly confusing) simplified to a plain bash variable reference

{ config, lib, pkgs, ... }:

let
  persistRoot = "/persist";
  moneroDataDir = "${persistRoot}/monero";

  p2pool = pkgs.stdenv.mkDerivation rec {
    pname = "p2pool";
    version = "4.7";
    src = pkgs.fetchFromGitHub {
      owner = "SChernykh"; repo = "p2pool"; rev = "v${version}";
      sha256 = "sha256-F8kgoGgnFk6vE1nNnV6TShwnEAnqxD1wbsCAnL7mHRM=";
      fetchSubmodules = true;
    };
    nativeBuildInputs = [ pkgs.cmake pkgs.pkg-config ];
    buildInputs = [ pkgs.openssl pkgs.zeromq pkgs.libuv pkgs.curl ];
    cmakeFlags = [
      "-DWITH_MERGE_MINING_DONATION=OFF"
      "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
      "-DCURL_INCLUDE_DIR=${pkgs.curl.dev}/include"
      "-DCURL_LIBRARY=${pkgs.curl.out}/lib/libcurl.so"
      "-DWITH_LTO=OFF"
    ];
    installPhase = "mkdir -p $out/bin && cp p2pool $out/bin/";
  };

  ccdListScript = pkgs.writeShellScript "list-ccds" ''
    set -euo pipefail
    declare -A ccd_map
    for cpu_path in /sys/devices/system/cpu/cpu[0-9]*; do
      cpu=$(basename "$cpu_path" | tr -d 'cpu')
      l3_id=$(cat "$cpu_path/cache/index3/id" 2>/dev/null || echo "unknown")
      ccd_map["$l3_id"]="''${ccd_map[$l3_id]:-} $cpu"
    done
    for key in $(printf '%s\n' "''${!ccd_map[@]}" | sort -n); do
      echo "$key:''${ccd_map[$key]}"
    done
  '';

  computeMaxModeSet = pkgs.writeShellScript "income-cpuset-max" ''
    set -euo pipefail
    ccds=$(${ccdListScript})
    first_ccd=$(echo "$ccds" | head -n1 | cut -d: -f2)
    reserved=$(echo $first_ccd | tr ' ' '\n' | head -n2 | paste -sd, -)
    all=$(echo "$ccds" | cut -d: -f2 | tr ' ' '\n' | grep -v '^$' | sort -n)
    mining=$(comm -23 <(echo "$all") <(echo "$reserved" | tr ',' '\n' | sort -n))
    echo "mining=$(echo $mining | tr ' ' ',')"
    echo "reserved=$reserved"
  '';

  computeLightModeSet = pkgs.writeShellScript "income-cpuset-light" ''
    set -euo pipefail
    ccds=$(${ccdListScript})
    ccd_count=$(echo "$ccds" | wc -l)
    if [ "$ccd_count" -lt 2 ]; then
      echo "ERROR: expected 2 CCDs, found $ccd_count" >&2; exit 1
    fi
    ccd0=$(echo "$ccds" | sed -n '1p' | cut -d: -f2 | tr ' ' ',' | sed 's/^,//')
    ccd1=$(echo "$ccds" | sed -n '2p' | cut -d: -f2 | tr ' ' ',' | sed 's/^,//')
    echo "mining=$ccd1"
    echo "user=$ccd0"
  '';

  computeBurstModeSet = pkgs.writeShellScript "income-cpuset-burst" ''
    set -euo pipefail
    range=$(cat /sys/devices/system/cpu/online)
    first=$(echo "$range" | cut -d- -f1)
    last=$(echo "$range" | cut -d- -f2)
    reserved="$((last-1)),$last"
    mining="$first-$((last-2))"
    echo "mining=$mining"
    echo "reserved=$reserved"
  '';

  computeAndStashCpuset = mode: pkgs.writeShellScript "stash-cpuset-${mode}" ''
    set -euo pipefail
    eval "$(${
      if mode == "max" then computeMaxModeSet
      else if mode == "light" then computeLightModeSet
      else computeBurstModeSet
    })"
    echo "${mode}" > /run/income-current-mode
    echo "$mining" > /run/income-mining-cpuset
    ${if mode == "light"
      then ''echo "$user" > /run/income-user-cpuset''
      else ''echo "$reserved" > /run/income-reserved-cpuset''}
  '';
in
{
  systemd.services.income-hugepages = {
    description = "Runtime 1GB hugepage reservation for RandomX";
    partOf = [ "income-max.target" "income-light.target" "income-burst.target" ];
    bindsTo = [ "income-max.target" "income-light.target" "income-burst.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "reserve-hugepages" ''
        set -euo pipefail
        echo 2 > /proc/sys/vm/nr_hugepages || {
          echo "WARNING: could not reserve 2x1GB hugepages (likely fragmentation)." >&2
          echo "XMRig runs without 1gb-pages benefit this session." >&2
        }
      '';
      ExecStop = "${pkgs.bash}/bin/bash -c 'echo 0 > /proc/sys/vm/nr_hugepages || true'";
    };
  };

  services.monero = {
    enable = true;
    dataDir = moneroDataDir;
    rpc.address = "127.0.0.1";
    extraConfig = ''
      prune-blockchain=1
      zmq-pub=tcp://127.0.0.1:18084
      no-igd=1
      enable-dns-blocklist=1
      in-peers=32
      out-peers=16
    '';
  };
  # Patch applied: without this, a cold boot could race monerod's start
  # against the network interface actually being configured.
  systemd.services.monero = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
  };

  systemd.services.p2pool = {
    description = "P2Pool Mini sidechain -- sovereign, local, no third-party pool";
    after = [ "monero.service" "network-online.target" ];
    requires = [ "monero.service" ];
    partOf = [ "income-max.target" "income-light.target" "income-burst.target" ];
    bindsTo = [ "income-max.target" "income-light.target" "income-burst.target" ];
    serviceConfig = {
      Type = "simple";
      DynamicUser = true;
      StateDirectory = "p2pool";
      ExecStart = ''
        ${p2pool}/bin/p2pool \
          --host 127.0.0.1 --rpc-port 18081 --zmq-port 18084 \
          --wallet 471CDDQmSWdQtRTf4udXexdULGcRJ1Kq3bjuDWuEE3LgZmk2jQepPnJ8waMXRrNQy23Rw4f7uyJG66w3NbUXET4TBrFkgbS \
          --mini --stratum 127.0.0.1:3333 --p2p 0.0.0.0:37889 \
          --data-dir /var/lib/p2pool
      '';
      Restart = "on-failure";
      RestartSec = "10s";
    };
  };
  networking.firewall.allowedTCPPorts = [ 37889 ];

  services.xmrig = {
    enable = true;
    settings = {
      autosave = true;
      "http" = { enabled = true; host = "127.0.0.1"; port = 16000; };
      cpu = { enabled = true; "huge-pages" = true; yield = false; priority = 4; };
      randomx."1gb-pages" = true;
      pools = [{
        url = "127.0.0.1:3333";
        user = "471CDDQmSWdQtRTf4udXexdULGcRJ1Kq3bjuDWuEE3LgZmk2jQepPnJ8waMXRrNQy23Rw4f7uyJG66w3NbUXET4TBrFkgbS";
        keepalive = true;
        tls = false;
      }];
    };
  };
  systemd.services.xmrig = {
    after = [ "p2pool.service" "income-hugepages.service" ];
    requires = [ "p2pool.service" ];
    partOf = [ "income-max.target" "income-light.target" "income-burst.target" ];
    bindsTo = [ "income-max.target" "income-light.target" "income-burst.target" ];
    serviceConfig = {
      CPUSchedulingPolicy = "batch";
      # Patch applied: was previously unset, relying on services.xmrig's
      # unverified default. Explicit now, matching p2pool's own policy.
      Restart = "on-failure";
      RestartSec = "10s";
    };
  };

  systemd.services.income-cpu-freq-cap-max = {
    partOf = [ "income-max.target" ]; bindsTo = [ "income-max.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 3.6GHz";
      ExecStop = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 4.9GHz";
    };
  };
  systemd.services.income-cpu-freq-cap-light = {
    partOf = [ "income-light.target" ]; bindsTo = [ "income-light.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 3.6GHz";
      ExecStop = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 4.9GHz";
    };
  };
  systemd.services.income-cpu-freq-cap-burst = {
    partOf = [ "income-burst.target" ]; bindsTo = [ "income-burst.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 4.0GHz";
      ExecStop = "${pkgs.linuxPackages.cpupower}/bin/cpupower frequency-set --max 4.9GHz";
    };
  };

  systemd.services.income-apply-cpuset-max = {
    after = [ "xmrig.service" ]; requires = [ "xmrig.service" ];
    partOf = [ "income-max.target" ]; bindsTo = [ "income-max.target" ];
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = pkgs.writeShellScript "apply-cpuset-max" ''
      set -euo pipefail
      ${computeAndStashCpuset "max"}
      taskset -cp "$(cat /run/income-mining-cpuset)" "$(systemctl show -p MainPID --value xmrig.service)"
    '';
  };
  systemd.services.income-apply-cpuset-light = {
    after = [ "xmrig.service" ]; requires = [ "xmrig.service" ];
    partOf = [ "income-light.target" ]; bindsTo = [ "income-light.target" ];
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = pkgs.writeShellScript "apply-cpuset-light" ''
      set -euo pipefail
      ${computeAndStashCpuset "light"}
      taskset -cp "$(cat /run/income-mining-cpuset)" "$(systemctl show -p MainPID --value xmrig.service)"
    '';
  };
  systemd.services.income-apply-cpuset-burst = {
    after = [ "xmrig.service" ]; requires = [ "xmrig.service" ];
    partOf = [ "income-burst.target" ]; bindsTo = [ "income-burst.target" ];
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = pkgs.writeShellScript "apply-cpuset-burst" ''
      set -euo pipefail
      ${computeAndStashCpuset "burst"}
      taskset -cp "$(cat /run/income-mining-cpuset)" "$(systemctl show -p MainPID --value xmrig.service)"
    '';
  };

  systemd.services.income-gpu-power-limit-max = {
    partOf = [ "income-max.target" ]; bindsTo = [ "income-max.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 150";
      ExecStop = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 200";
    };
  };
  systemd.services.income-gpu-power-limit-light = {
    partOf = [ "income-light.target" ]; bindsTo = [ "income-light.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 120";
      ExecStop = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 200";
    };
  };
  systemd.services.income-gpu-power-limit-burst = {
    partOf = [ "income-burst.target" ]; bindsTo = [ "income-burst.target" ];
    serviceConfig = {
      Type = "oneshot"; RemainAfterExit = true;
      ExecStart = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 180";
      ExecStop = "${config.hardware.nvidia.package}/bin/nvidia-smi -pl 200";
    };
  };

  virtualisation.oci-containers.containers.nosana = {
    image = "nosana/node:latest";
    autoStart = false;
  };
  systemd.services."podman-nosana" = {
    partOf = [ "income-max.target" "income-light.target" "income-burst.target" ];
    bindsTo = [ "income-max.target" "income-light.target" "income-burst.target" ];
    serviceConfig = {
      TimeoutStopSec = "120s";
      KillSignal = "SIGTERM";
      ExecStartPost = pkgs.writeShellScript "pin-nosana" ''
        set -euo pipefail
        MODE=$(cat /run/income-current-mode 2>/dev/null || echo "")
        CPUSET_FILE=/run/income-user-cpuset
        [ -f "$CPUSET_FILE" ] || CPUSET_FILE=/run/income-reserved-cpuset
        CPUSET=$(cat "$CPUSET_FILE" 2>/dev/null || echo "")
        [ -z "$CPUSET" ] && exit 0
        if [ "$MODE" = "burst" ]; then
          RESERVED_COUNT=$(echo "$CPUSET" | tr ',' '\n' | wc -l)
          # Patch applied: was ${"$RESERVED_COUNT"} -- a Nix string that
          # evaluated to its own literal content, functionally correct but
          # confusing enough to look like a bug. Plain bash reference now.
          QUOTA=$(${pkgs.python3}/bin/python3 -c "print(round($RESERVED_COUNT * 0.9, 2))")
          ${pkgs.podman}/bin/podman update --cpuset-cpus="$CPUSET" --cpus="$QUOTA" nosana || true
        else
          ${pkgs.podman}/bin/podman update --cpuset-cpus="$CPUSET" nosana || true
        fi
      '';
    };
  };

  systemd.targets.income-max = { description = "Mode MAX: unattended, wide CPU allocation"; };
  systemd.targets.income-light = { description = "Mode LIGHT: CCD1-confined, CCD0 free for the user"; };
  systemd.targets.income-burst = { description = "Mode BURST: both CCDs mining, 4.0GHz cap, GPU-container burst"; };
}
