# modules/hardware/memory.nix
#
# ZRAM swap, Transparent Huge Pages, and vm.* sysctls.
#
# This module is the single source of truth for vm.* performance sysctls.
# No other module sets these values. Profiles may override individual entries
# via lib.mkForce (e.g., gaming sets vm.nr_hugepages = 0; llm sets it to 512).
#
# vm.nr_hugepages is not set here — it has no universal default across
# profiles and is managed exclusively per-profile.
#
# THP madvise mode: hugepages are allocated only when a process explicitly
# requests them via madvise(MADV_HUGEPAGE). The alternative (always) triggers
# background khugepaged compaction, which can introduce latency spikes
# in interactive workloads.

{ config, lib, pkgs, ... }:

{
  zramSwap = {
    enable        = true;
    algorithm     = "zstd";
    memoryPercent = 25;
  };

  boot.kernelParams = [ "transparent_hugepage=madvise" ];

  boot.kernel.sysctl = {
    "vm.swappiness"             = 10;
    "vm.dirty_ratio"            = 15;
    "vm.dirty_background_ratio" = 5;
    "vm.overcommit_memory"      = 1;   # Required by PyTorch and similar frameworks.
    "vm.vfs_cache_pressure"     = 50;
  };
}
