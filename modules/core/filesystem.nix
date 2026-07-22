# modules/core/filesystem.nix
#
# Disk encryption, Btrfs layout, mount table, and impermanence declarations.
#
# Disk topology:
#
#   Sabrent NVMe 512GB — SYSTEM DISK (required)
#   └─ p1: EFI  (vfat, ~512 MB)          → /boot
#   └─ p2: LUKS2 (Argon2id, AES-XTS-512)
#          └─ Btrfs
#             ├─ @           → /
#             ├─ @nix        → /nix
#             ├─ @persist    → /persist    (neededForBoot; impermanence source)
#             ├─ @home       → /home
#             └─ @snapshots  → /.snapshots
#
#   Samsung 990 Pro 1TB — OPTIONAL DATA DISK (nofail; transitional)
#   └─ LUKS2 (same USB key, 5 s timeout, nofail)
#      └─ Btrfs @data → /mnt/data
#
#   HDD 2TB — COLD STORAGE (nofail)
#   └─ XFS → /mnt/storage
#
#   SATA SSD 256GB — EXTERNAL REVENUE NODE
#   └─ Not mounted. Runs a standalone Ubuntu/Debian OS (Clore.ai).
#
# USB keyfile protocol:
#   A raw 4096-byte keyfile is stored at offset 0 in LUKS slot 1 on a
#   physical USB device. ids.byId.usbKey is the complete /dev/disk/by-id/
#   path — it must NOT be interpolated inside another by-id prefix.
#
# Ephemeral root:
#   The rollback service that resets @ from @blank on each boot is
#   architecturally present but intentionally inactive. Enabling it requires
#   creating the @blank snapshot and validating all persistence declarations.
#   See the commented block below.

{ config, lib, pkgs, ... }:

let
  ids     = import ../../lib/hardware-ids.nix;
  btrfsOpts = [ "compress=zstd:3" "noatime" "space_cache=v2" "discard=async" ];
in
{
  boot.initrd.systemd.enable = lib.mkDefault true;

  # ---------------------------------------------------------------------------
  # LUKS2 devices
  # ---------------------------------------------------------------------------

  boot.initrd.luks.devices."cryptroot" = {
    device    = "/dev/disk/by-uuid/${ids.uuids.luksRootNvme}";
    keyFile   = "${ids.byId.usbKey}";  # Full path; no additional prefix.
    keyFileSize  = 4096;
    keyFileOffset = 0;
    crypttabExtraOpts = [ "keyfile-timeout=30" "nofail" ];
    allowDiscards    = true;
    bypassWorkqueues = true;
  };

  # ---------------------------------------------------------------------------
  # File system mounts
  # ---------------------------------------------------------------------------

  fileSystems."/" = {
    device  = "/dev/mapper/cryptroot";
    fsType  = "btrfs";
    options = [ "subvol=@" ] ++ btrfsOpts;
  };

  fileSystems."/nix" = {
    device  = "/dev/mapper/cryptroot";
    fsType  = "btrfs";
    options = [ "subvol=@nix" ] ++ btrfsOpts;
  };

  # neededForBoot: impermanence bind-mounts are applied during stage-1 initrd
  # and require /persist to be mounted before the pivot to the real root.
  fileSystems."/persist" = {
    device        = "/dev/mapper/cryptroot";
    fsType        = "btrfs";
    options       = [ "subvol=@persist" ] ++ btrfsOpts;
    neededForBoot = true;
  };

  fileSystems."/home" = {
    device  = "/dev/mapper/cryptroot";
    fsType  = "btrfs";
    options = [ "subvol=@home" ] ++ btrfsOpts;
  };

  fileSystems."/.snapshots" = {
    device  = "/dev/mapper/cryptroot";
    fsType  = "btrfs";
    options = [ "subvol=@snapshots" ] ++ btrfsOpts;
  };

  fileSystems."/boot" = {
    device  = "/dev/disk/by-uuid/${ids.uuids.efiPartition}";
    fsType  = "vfat";
    options = [ "fmask=0077" "dmask=0077" "iocharset=utf8" ];
  };

  # Optional secondary mounts — system operates correctly without either.
  fileSystems."/mnt/data" = {
    device  = "/dev/mapper/cryptdata";
    fsType  = "btrfs";
    options = [ "subvol=@data" "compress=zstd:3" "noatime" "space_cache=v2" "nofail" ];
  };

  fileSystems."/mnt/storage" = {
    device  = "/dev/disk/by-uuid/${ids.uuids.hddStorage}";
    fsType  = "xfs";
    options = [ "noatime" "nofail" "lazytime" ];
  };

  # ---------------------------------------------------------------------------
  # Ephemeral root rollback (inactive — Phase 2)
  # ---------------------------------------------------------------------------
  # To activate:
  #   1. Mount the Btrfs pool and create the reference snapshot:
  #        mount -t btrfs -o subvol=/ /dev/mapper/cryptroot /mnt
  #        btrfs subvolume snapshot -r /mnt/@ /mnt/@blank
  #        umount /mnt
  #   2. Verify all required runtime state is declared in environment.persistence.
  #   3. Uncomment the service block below and rebuild.
  /*
  boot.initrd.systemd.services.rollback-root = {
    description = "Btrfs stateless rollback: restore @ from @blank";
    wantedBy    = [ "initrd.target" ];
    after       = [ "systemd-cryptsetup@cryptroot.service" ];
    before      = [ "sysroot.mount" ];
    unitConfig.DefaultDependencies = "no";
    serviceConfig = {
      Type            = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -euo pipefail
      mkdir -p /mnt
      mount -t btrfs -o subvol=/ /dev/mapper/cryptroot /mnt
      if btrfs subvolume show /mnt/@ &>/dev/null; then
        while IFS= read -r sv; do
          [ -n "$sv" ] && btrfs subvolume delete "/mnt/$sv" || true
        done < <(btrfs subvolume list -o /mnt/@ | awk '{print $NF}' | sort -r)
        btrfs subvolume delete /mnt/@
      fi
      btrfs subvolume snapshot /mnt/@blank /mnt/@
      umount /mnt
    '';
  };
  */

  # ---------------------------------------------------------------------------
  # Impermanence — explicit persistence layer
  # ---------------------------------------------------------------------------
  # These bind-mounts are active regardless of whether the rollback service
  # is enabled. They also serve as the authoritative list of what state would
  # survive a root reset if rollback were activated.
  environment.persistence."/persist" = {
    hideMounts = true;

    directories = [
      "/var/lib/nixos"
      "/var/log"

      { directory = "/etc/NetworkManager/system-connections"; mode = "0700"; }
      "/var/lib/bluetooth"

      # Security-sensitive state: SSH host keys and user credentials live here.
      { directory = "/persist/secrets"; mode = "0700"; }

      # LLM model cache. Models are large and should not be re-downloaded
      # after a root reset.
      { directory = "/var/lib/ollama"; mode = "0750"; }

      # libvirt domain definitions and disk image metadata.
      { directory = "/var/lib/libvirt"; mode = "0711"; }
    ];

    files = [
      "/etc/machine-id"
      "/etc/ssh/ssh_host_ed25519_key"
      "/etc/ssh/ssh_host_ed25519_key.pub"
      "/etc/ssh/ssh_host_rsa_key"
      "/etc/ssh/ssh_host_rsa_key.pub"
    ];
  };
}
