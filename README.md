# Ouroboros

Declarative NixOS 26.05 workstation for cybersecurity research, digital forensics, and reproducible infrastructure.

[![NixOS 26.05](https://img.shields.io/badge/NixOS-26.05-5277C3?logo=nixos&logoColor=white)](https://nixos.org/)
[![Nix Flakes](https://img.shields.io/badge/Nix-Flakes-informational)](https://nixos.wiki/wiki/Flakes)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## Hardware

| Component | Specification |
|---|---|
| CPU | AMD Ryzen 9 5950X (Zen 3, 16c/32t, dual CCD) |
| GPU | NVIDIA RTX 4070 Founders Edition (Ada Lovelace, 12 GB) |
| RAM | 32 GB DDR4 |
| System disk | Sabrent NVMe 512 GB (sole boot device) |
| Data disk | Samsung 990 Pro 1 TB (optional, encrypted, nofail) |
| Cold storage | 2 TB HDD (XFS, nofail) |

---

## Architecture

The system disk is a LUKS2-encrypted Btrfs volume with a structured subvolume layout. A physical USB hardware key provides the primary unlock credential at boot; a passphrase fallback activates after a configurable timeout.

```
Sabrent NVMe 512 GB
└─ LUKS2 (Argon2id, AES-XTS-512) + USB keyfile (4096 B, slot 1)
   └─ Btrfs
      ├─ @          → /
      ├─ @nix       → /nix
      ├─ @persist   → /persist   (impermanence source; neededForBoot)
      ├─ @home      → /home
      └─ @snapshots → /.snapshots
```

All optional disks mount with `nofail`. The system reaches the login prompt regardless of whether secondary storage is present.

### Specialisations

NixOS specialisations produce independent system derivations selectable from the systemd-boot menu. Each has its own kernel cmdline, initrd, and service tree. There is no shared runtime state between profiles.

| Profile | Purpose |
|---|---|
| `gaming` | Steam, CS2, Gamescope, GameMode, scx_lavd scheduler |
| `llm` | Ollama with CUDA, CCD1 affinity, 1 GB hugepages |
| `cyberlab` | KVM/QEMU, Podman, Firejail, forensic toolchain |
| `money` | Stub — workload runs on a dedicated SATA SSD |

---

## Prerequisites

1. NixOS 26.05 installed on the Sabrent NVMe with the Btrfs subvolume layout above.
2. USB hardware key with a 4096-byte raw keyfile written at offset 0 in LUKS slot 1.
3. All `REPLACE_ME` values in `lib/hardware-ids.nix` filled with output from `blkid` and `cryptsetup luksUUID`.
4. Password file created before first activation:

```bash
mkdir -p /persist/secrets
mkpasswd -m sha-512 > /persist/secrets/goldenhat.passwd
chmod 600 /persist/secrets/goldenhat.passwd
```

---

## Deployment

```bash
# Validate the configuration evaluates cleanly
nix flake check

# Build without activating
nixos-rebuild build --flake .#ouroboros

# Build and activate
nixos-rebuild switch --flake .#ouroboros

# Record the flake check output
nix flake check 2>&1 | tee flake-check.txt
```

---

## Rollback

```bash
# Roll back immediately
nixos-rebuild switch --rollback

# Or select a previous generation at the systemd-boot menu on next boot
nix profile history --profile /nix/var/nix/profiles/system
```

---

## Repository Structure

```
ouroboros/
├── flake.nix
├── lib/
│   └── hardware-ids.nix        # All UUIDs and device paths (single source of truth)
├── hosts/
│   └── ouroboros/
│       ├── default.nix          # Host orchestrator and specialisation registry
│       └── hardware.nix         # initrd modules, firmware, microcode
└── modules/
    ├── core/                    # Applied to every profile
    │   ├── boot.nix             # Kernel, bootloader, scheduler (scx_lavd)
    │   ├── filesystem.nix       # LUKS2, Btrfs mounts, impermanence
    │   ├── locale.nix
    │   ├── network.nix          # NetworkManager, DNS-over-TLS (Quad9)
    │   ├── security.nix         # nftables, AppArmor, auditd, sudo-rs, kernel hardening
    │   └── users.nix            # Users, toolchain, SSH, Nix config
    ├── hardware/
    │   ├── cpu.nix              # kvm-amd, microcode, CCD topology tools
    │   ├── gpu.nix              # RTX 4070 open driver, modesetting, CUDA
    │   ├── memory.nix           # ZRAM, THP policy, vm.* sysctls
    │   └── storage.nix          # I/O schedulers, fstrim, fwupd
    ├── desktop/
    │   └── plasma6.nix          # KDE Plasma 6, SDDM Wayland, PipeWire
    └── profiles/
        ├── gaming/default.nix
        ├── llm/default.nix
        ├── cyberlab/default.nix
        └── money/default.nix    # Stub
```

---

## License

MIT
