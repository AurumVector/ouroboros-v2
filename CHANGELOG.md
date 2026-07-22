# Changelog

## [2.0.0] — 2026-06 — Sabrent NVMe Migration

Ouroboros v2: migrated from Samsung 990 Pro to Sabrent NVMe 512 GB as
the sole system disk. The Samsung 990 Pro transitions to an optional data
disk and will subsequently be reformatted for Qubes OS.

### Architecture changes
- System disk is now the Sabrent NVMe exclusively; all root subvolumes
  reside on it. The Samsung 990 Pro mounts nofail at /mnt/data.
- CyberLab profile no longer unlocks a separate encrypted NVMe. Isolation
  is provided through KVM/QEMU, Podman, Firejail, and nftables bridge rules
  on the same system disk.
- Samsung 990 Pro data volume (cryptdata) is included as an optional mount
  for LLM model storage and lab data during the transition period.

### Removed
- Home-Manager: input and configuration removed; no implementation existed.
- Lanzaboote: input and module removed; Secure Boot was not configured.
- VFIO money profile: GPU passthrough path removed; money workload moves
  to a standalone SATA SSD OS (Clore.ai on Ubuntu/Debian).
- Firecracker/cloud-hypervisor orchestration: removed from cyberlab.
  Binaries are not included. QEMU/KVM covers all current VM requirements.

### Fixed
- LUKS keyFile double-prefix: ids.byId.usbKey already contains the full
  /dev/disk/by-id/ path; additional prefix interpolation produced an invalid
  path causing a guaranteed 30-second keyfile timeout on every boot.
- USB module loading order: xhci_pci, xhci_hcd, usb_storage, and sd_mod
  moved to boot.initrd.kernelModules (force-loaded) to eliminate the udev
  circular dependency that left the USB key unavailable at LUKS unlock time.
- hashedPassword in /nix/store: replaced with hashedPasswordFile pointing
  to /persist/secrets/ (mode 0600), outside the world-readable store.
- kvm-amd duplicate declaration: removed from hardware.nix; cpu.nix is
  the single source of truth.
- money/default.nix content: replaced old XMRig/RandomX mining configuration
  with a minimal stub reflecting the actual architecture.
- cyberlab specialisation path: was referencing a non-existent
  ./specialisations/cyberlab.nix; corrected to ../../modules/profiles/cyberlab.

---

## [1.0.0] — 2026-06 — Initial Release (Samsung 990 Pro)

Initial Ouroboros configuration on the Samsung 990 Pro 1 TB. Four
specialisation profiles established: gaming, llm, cyberlab, money.
LUKS2 full-disk encryption with USB hardware key. Btrfs subvolume layout
with impermanence declarations. KDE Plasma 6 on Wayland. NVIDIA RTX 4070
open kernel modules. nftables default-drop firewall. AppArmor, auditd,
sudo-rs, and kernel hardening parameters.
