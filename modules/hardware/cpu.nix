# modules/hardware/cpu.nix
#
# AMD Ryzen 9 5950X (Zen 3 / Vermeer) — 16 cores, 32 threads, dual CCD.
#
# The two CCDs (Core Chiplet Dies) share a socket but have independent L3
# caches. Cross-CCD memory accesses incur ~80 ns of additional latency.
# Pinning latency-sensitive workloads to a single CCD eliminates this
# penalty. CCD0 (CPUs 0-7, 16-23) is typically preferred for gaming;
# CCD1 (CPUs 8-15, 24-31) is used for background compute in the llm profile.
# Verify actual CPU numbering with: lstopo --no-io
#
# kvm-amd is declared here and nowhere else.

{ config, lib, pkgs, ... }:

{
  boot.kernelModules = [ "kvm-amd" ];

  hardware.cpu.amd.updateMicrocode =
    lib.mkDefault config.hardware.enableRedistributableFirmware;

  environment.systemPackages = with pkgs; [
    numactl                            # Pin processes to specific CCDs/NUMA nodes
    hwloc                              # lstopo: visualise cache and core topology
    config.boot.kernelPackages.cpupower  # P-state and frequency diagnostics
    zenmonitor                         # AMD Zen-specific voltage and temperature monitoring
  ];
}
