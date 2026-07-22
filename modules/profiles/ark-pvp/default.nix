# ark-pvp.nix -- DEFINITIVE version
#
# Gaming specialisation for ARK: Survival Ascended (UE5), PvP on The Center.
# Goal: frame-time stability (zero stutter) and minimal input lag, without
# sacrificing visual fidelity where it doesn't cost clarity.
#
# SCOPE BOUNDARY, stated plainly so this file doesn't get mistaken for the
# whole picture later: this covers everything NixOS can declare at the
# system level. It does NOT and cannot cover:
#   - In-game console commands / Engine.ini cvars (r.VolumetricCloud,
#     r.MotionBlurQuality, r.DepthOfFieldQuality, grass density, etc.)
#   - Steam launch options (gamemoderun %command% -USEALLAVAILABLECORES -nojoy)
#   - UEFI/BIOS-level PBO Limits, PBO Scalar, CPU Boost Override, or Curve
#     Optimizer values -- deliberately NOT given as specific numbers, ever,
#     because Curve Optimizer stability is silicon-specific per chip, and an
#     unstable undervolt can silently corrupt a computation without crashing,
#     which is a materially different risk than anything else in this file.
#     Methodology (start at a modest all-core offset, stress with y-cruncher
#     or stress-ng for hours not minutes, check `journalctl -k | grep -i mce`
#     for machine-check errors, back off per-core if any core shows
#     instability) was given in chat and stands.
# All of the above live in Steam's UI, the game's own config files, or your
# motherboard's firmware -- outside anything a .nix file can declare.

{ config, lib, pkgs, ... }:

{
  ##############################################################################
  # 1. CPU & Kernel
  ##############################################################################

  # mkForce: this host already declares baseline values for several of these
  # elsewhere (confirmed collision on vm.swappiness against
  # modules/hardware/memory.nix, which sets it to 10). Without mkForce, two
  # modules assigning different values to the same single-value option is a
  # hard build error, not a silent merge.
  powerManagement.cpuFreqGovernor = lib.mkForce "performance";

  boot.kernel.sysctl = {
    "net.core.netdev_max_backlog" = lib.mkForce 5000;
    "net.core.rmem_max" = lib.mkForce 16777216;
    "net.core.rmem_default" = lib.mkForce 1048576;
    "net.core.wmem_max" = lib.mkForce 16777216;
    "net.core.wmem_default" = lib.mkForce 1048576;
    "vm.swappiness" = lib.mkForce 1; # overrides the base value of 10
  };

  ##############################################################################
  # 2. GPU (NVIDIA) -- persistence + full stock power + a clock FLOOR (not a
  # ceiling) at your card's own observed sustained boost, so it never drops
  # into a lower P-state during a brief lull and has to transition back up --
  # that transition latency is the actual stutter source this addresses.
  ##############################################################################
  systemd.services.ark-gpu-performance-mode = {
    description = "RTX 4070: persistence mode, full power budget, clock floor for frame-time stability";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "ark-gpu-perf-on" ''
        set -euo pipefail
        ${config.hardware.nvidia.package}/bin/nvidia-smi -pm 1
        ${config.hardware.nvidia.package}/bin/nvidia-smi -pl 200
        # Floor at your observed sustained boost (2700-2800MHz); ceiling at
        # 2900 specifically so it's a safety margin, never a real cap.
        ${config.hardware.nvidia.package}/bin/nvidia-smi -lgc 2700,2900 || true
      '';
      ExecStop = "${config.hardware.nvidia.package}/bin/nvidia-smi -rgc";
    };
  };

  ##############################################################################
  # 3. GameMode
  ##############################################################################
  programs.gamemode = {
    enable = true;
    settings = {
      general = {
        renice = -10; # negative = higher priority in Linux; +10 (the
                       # original draft) was an inversion, not a typo I caught
                       # lightly -- worth double-checking this sign any time
                       # you copy a renice value from somewhere.
        ioprio = 0; # NOTE: I'm less certain of this value's exact semantics
                    # within GameMode's ioprio handling than I am of
                    # everything else in this file -- verify actual behavior
                    # with `ionice -p $(pgrep -f ArkAscended)` while playing,
                    # rather than trusting this number on my word alone.
        softrealtime = "auto";
      };
      gpu = {
        apply_gpu_optimisations = "accept-responsibility";
        gpu_device = 0;
        nv_powermizer_mode = 1; # complements the explicit -lgc floor above --
                                  # covers PCIe link power states and memory
                                  # clock behavior that -lgc alone doesn't touch
      };
      cpu = {
        park_cores = "no";
        pin_cores = "yes"; # confirm your actual CCD0 range via `lscpu -e`
                             # before trusting GameMode's own core selection
      };
      # No [filter] whitelist -- Proton's process naming makes GameMode's own
      # detection unreliable. Inject it explicitly instead via Steam launch
      # options: gamemoderun %command% -USEALLAVAILABLECORES -nojoy
    };
  };
}
