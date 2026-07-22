# hosts/ouroboros/hardware.nix
#
# Hardware abstraction for Ouroboros v2 on the Sabrent NVMe 512GB.
#
# initrd module loading strategy:
#   boot.initrd.kernelModules   — force-loaded synchronously at initrd init,
#                                 before udev starts. Required for anything
#                                 that must be present when systemd-cryptsetup
#                                 attempts to unlock the LUKS container.
#   boot.initrd.availableKernelModules — present in the initrd image but
#                                         lazy-loaded by udev on device events.
#
# Why USB drivers must be force-loaded:
#   xhci_pci cannot be lazy-loaded. udev emits USB device events only after
#   the USB host controller is already initialised. Without force-loading
#   xhci_pci first, there is no controller, no USB device events, and therefore
#   no USB key available when LUKS attempts to read the keyfile. The result
#   is a guaranteed 30-second timeout fallback to passphrase on every boot.
#
# Why nvme must be force-loaded:
#   The Sabrent NVMe is the system disk. It must be present before
#   systemd-cryptsetup can open the LUKS container on it. Force-loading
#   ensures the driver is active before any device-dependency resolution occurs.
#
# kvm-amd is declared exclusively in modules/hardware/cpu.nix.
# It is intentionally absent here to maintain a single source of truth.

{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.kernelModules = [
    "nvme"         # System disk driver — must precede LUKS unlock
    "xhci_pci"    # USB 3.x PCI host controller — must precede USB key detection
    "xhci_hcd"    # USB host controller generic driver
    "usb_storage"  # USB mass storage class — exposes key device as a block device
    "sd_mod"       # SCSI disk layer — provides /dev/sdX from usb_storage
  ];

  # These are available in the initrd image but loaded on-demand.
  # Neither is on the critical path for LUKS unlock.
  boot.initrd.availableKernelModules = [
    "ahci"  # SATA — for the optional HDD cold storage
    "uas"   # USB Attached SCSI — high-throughput USB; not needed for keyfile reads
  ];

  boot.kernelModules    = [ ];  # kvm-amd is in modules/hardware/cpu.nix
  boot.extraModulePackages = [ ];

  hardware.enableRedistributableFirmware = true;

  hardware.cpu.amd.updateMicrocode =
    lib.mkDefault config.hardware.enableRedistributableFirmware;

  # ── Periféricos & OpenRazer (Backend para Polychromatic) ───
  # Se inicializa aquí para que el driver del kernel esté activo antes
  # de entrar a las specialisations, evitando fallos de detección al vuelo.
  hardware.openrazer = {
    enable = false;
    devicesOffOnScreensaver = false;
  };
}

