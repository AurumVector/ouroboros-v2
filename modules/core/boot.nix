# =============================================================================
# modules/core/boot.nix — Kernel, Bootloader, and eBPF Scheduling
# =============================================================================
# ARCHITECTURE OVERVIEW:
#   Defines the foundation of the Ouroboros operating environment. 
#   Strictly manages the boot sequence, hardware-level mitigations, and 
#   task scheduling strategies tailored for the Zen 3 / Ada Lovelace topology.
#
# KERNEL STRATEGY: linuxPackages_6_12 (LTS)
#   ├── Rationale: Proven stability with proprietary NVIDIA drivers.
#   ├── Features: Native PREEMPT_DYNAMIC support and mainline sched_ext.
#   └── Constraint Mitigations: Kernel lockdown is deliberately not set to 
#       'confidentiality' to prevent breaking NVIDIA proprietary module loading.
#       (Integrity mode remains viable if strictly required).
#
# SCHEDULING: scx_lavd (Latency-based Virtual Deadline)
#   ├── eBPF-based scheduler dynamically loaded via sched_ext.
#   ├── Topologically aware of Zen 3 architecture (CCDs, preferred cores).
#   └── Prioritizes interactive latency under heavy concurrent loads without 
#       starving background processes (e.g., compile/mining tasks).
# =============================================================================

{ config, pkgs, lib, ... }:

{
  # ── Kernel Definition ──────────────────────────────────────────────────
  boot.kernelPackages = pkgs.linuxPackages_6_12;

  # ── Global Kernel Parameters ───────────────────────────────────────────
  boot.kernelParams = [
    "quiet"
    "loglevel=3"

    # AMD P-State (Active Mode / EPP)
    "amd_pstate=active"

    # IOMMU & Virtualization (CyberLab Foundation)
    "amd_iommu=on"
    "iommu=pt"

    # Hardware Watchdog Disable
    "nowatchdog"
    "nmi_watchdog=0"

    # Hardware Vulnerability Mitigations
    "mitigations=auto"

  ];

  # ── Early Boot Environment (Stage-1) ───────────────────────────────────
  environment.systemPackages = with pkgs; [
    sbctl
  ];

  boot = { 
    initrd = {
      systemd.enable = true;
      
      # FIX: Force loading USB/HID controllers early for peripherals
      availableKernelModules = [ 
        "xhci_pci"    # USB 3.0/3.1 Controller (Primary interface)
        "ehci_pci"    # Legacy support
        "usbhid"      # Generic HID protocol
        "hid_generic" # Razer device compatibility
        "sd_mod"      # Disk storage access
      ];

      # Explicit kernel module loading for HID devices
      kernelModules = [ "usbhid" ];
    };

    supportedFilesystems = [ "btrfs" "vfat" ];
  
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
  };

  # ── Dynamic eBPF Scheduler ─────────────────────────────────────────────
  services.scx = {
    enable = true;
    scheduler = "scx_lavd";
  };
}
