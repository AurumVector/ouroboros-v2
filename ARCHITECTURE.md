# Architecture

## Disk Topology

```
┌─────────────────────────────────────────────────────────────┐
│  Sabrent NVMe 512 GB — SYSTEM DISK                          │
│                                                             │
│  p1 EFI (vfat, 512 MB)   ──────────────────────── /boot     │
│  p2 LUKS2 (Argon2id + AES-XTS-512 + USB keyfile)            │
│     └─ Btrfs                                                │
│        ├─ @           → /                                   │
│        ├─ @nix        → /nix                                │
│        ├─ @persist    → /persist  (neededForBoot)           │
│        ├─ @home       → /home                               │
│        └─ @snapshots  → /.snapshots                         │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  Samsung 990 Pro 1 TB — OPTIONAL DATA DISK                  │
│  LUKS2 (same key, 5 s timeout, nofail)                      │
│  └─ Btrfs @data  → /mnt/data                                │
│  Use: LLM model storage, lab VM disk images                 │
│  Future: reformatted for Qubes OS                           │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  HDD 2 TB — COLD STORAGE                                    │
│  XFS, nofail  → /mnt/storage                                │
│  Use: evidence archives, large captures, backups            │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  SATA SSD 256 GB — EXTERNAL REVENUE NODE                    │
│  Standalone Ubuntu/Debian OS (Clore.ai GPU rental)          │
│  NOT mounted by NixOS. Independent systemd-boot entry.      │
└─────────────────────────────────────────────────────────────┘
```

## Module Layer Model

```
┌──────────────────────────────────────────────────────────┐
│  profiles/  (gaming │ llm │ cyberlab │ money stub)       │
├──────────────────────────────────────────────────────────┤
│  desktop/  (KDE Plasma 6, SDDM, PipeWire)                │
├──────────────────────────────────────────────────────────┤
│  hardware/  (cpu, gpu, memory policy, I/O schedulers)    │
├──────────────────────────────────────────────────────────┤
│  core/  (boot, filesystem, network, security, users)     │
├──────────────────────────────────────────────────────────┤
│  hardware.nix  (initrd modules, firmware, microcode)     │
├──────────────────────────────────────────────────────────┤
│  LUKS2 + USB key + Btrfs subvolumes                      │
└──────────────────────────────────────────────────────────┘
```

## initrd Boot Sequence

```
UEFI POST  →  systemd-boot (Sabrent NVMe EFI partition)
                └─ selects system derivation
                      └─ systemd-stage-1 initrd
                            ├─ nvme loads        → Sabrent NVMe block device
                            ├─ xhci_pci loads    → USB host controller active
                            ├─ xhci_hcd / usb_storage / sd_mod load
                            ├─ USB key visible as /dev/sdX
                            ├─ cryptsetup opens cryptroot  (Sabrent LUKS)
                            ├─ cryptsetup opens cryptdata  (Samsung, nofail)
                            └─ Btrfs subvolumes mounted → pivot to real root
                                  └─ systemd (PID 1)
                                        NetworkManager, PipeWire,
                                        [profile services], SDDM → KDE Plasma 6
```

## Single Source of Truth

| Data | Owner |
|---|---|
| All disk UUIDs and device paths | `lib/hardware-ids.nix` |
| `kvm-amd` kernel module | `modules/hardware/cpu.nix` only |
| All `vm.*` memory sysctls | `modules/hardware/memory.nix` only |
| Kernel security and network sysctls | `modules/core/security.nix` |
| NVIDIA activation | `modules/hardware/gpu.nix` only |

## Specialisation Isolation

Each entry in `specialisation { }` produces a complete, independent NixOS system derivation with its own kernel cmdline, initrd, and systemd unit tree. Selecting a profile at the boot menu activates exactly that derivation and nothing else. A kernel parameter set in `cyberlab` (e.g., IP forwarding) cannot affect the `gaming` derivation because they do not share a runtime.
