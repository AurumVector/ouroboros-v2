# modules/profiles/cyberlab/default.nix
#
# Digital forensics and security research environment.
#
# In Ouroboros v2, the CyberLab profile runs on the same Sabrent NVMe as the
# base system. There is no separate encrypted lab drive. Isolation is provided
# through a layered stack:
#
#   KVM/QEMU (libvirtd)  — hypervisor-level isolation for VM-based lab work
#   Podman (rootless)    — user-namespace container isolation
#   Firejail             — process-level confinement for host applications
#   nftables (override)  — VM bridge forwarding with masquerade; inbound
#                          policy remains default-drop
#
# VM disk images are stored in /var/lib/libvirt (persisted on /persist).
# If the Samsung 990 Pro is available at /mnt/data, large disk images can
# be relocated there for additional capacity.
#
# The nftables ruleset is replaced via lib.mkForce to add bridge forwarding
# for the libvirt NAT interface (virbr0). All base input chain rules from
# security.nix are reproduced verbatim — the inbound policy does not change.
#
# Firecracker and cloud-hypervisor are intentionally excluded. The current
# scope is QEMU/KVM for full VM workloads and Podman for ephemeral containers.

{ config, lib, pkgs, ... }:

{
  # ---------------------------------------------------------------------------
  # Virtualisation
  # ---------------------------------------------------------------------------

  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package   = pkgs.qemu_kvm;
      runAsRoot = false;
      # virtualisation.libvirtd.qemu.ovmf was removed in NixOS 26.05.
      # OVMF firmware is bundled automatically with the QEMU package.
      # To use UEFI in a guest, declare <os firmware='efi'> in the domain XML.
      swtpm.enable = true;
    };
    onBoot     = "ignore";
    onShutdown = "shutdown";
  };

  virtualisation.podman = {
    enable       = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  programs.firejail = {
    enable = true;
    wrappedBinaries = {
      firefox = {
        executable = "${pkgs.firefox}/bin/firefox";
        profile    = "${pkgs.firejail}/etc/firejail/firefox.profile";
      };
      wireshark = {
        executable = "${pkgs.wireshark-qt}/bin/wireshark";
        profile    = "${pkgs.firejail}/etc/firejail/wireshark.profile";
      };
    };
  };

  # ---------------------------------------------------------------------------
  # Network overrides for VM bridge forwarding
  # ---------------------------------------------------------------------------

  boot.kernel.sysctl = {
    "net.ipv4.ip_forward"          = lib.mkForce 1;
    "net.ipv6.conf.all.forwarding" = lib.mkForce 1;
  };

  # This replaces the base nftables ruleset from security.nix.
  # The input chain is identical to the base. The forward chain and nat table
  # are additions required for libvirt VM networking.
  networking.nftables.ruleset = lib.mkForce ''
    table inet filter {

      chain input {
        type filter hook input priority filter; policy drop;

        iifname "lo" accept

        ct state established,related accept
        ct state invalid              drop

        ip protocol icmp icmp type {
          echo-request, echo-reply, destination-unreachable,
          time-exceeded, parameter-problem
        } limit rate 10/second burst 20 packets accept

        ip6 nexthdr icmpv6 icmpv6 type {
          echo-request, echo-reply, destination-unreachable,
          packet-too-big, time-exceeded, parameter-problem,
          nd-router-solicit, nd-router-advert,
          nd-neighbor-solicit, nd-neighbor-advert
        } limit rate 10/second burst 20 packets accept
      }

      chain forward {
        type filter hook forward priority filter; policy drop;

        iifname "virbr0" accept
        oifname "virbr0" ct state established,related accept
      }

      chain output {
        type filter hook output priority filter; policy accept;
      }
 
   }

    table ip nat {
      chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        iifname "virbr0" masquerade
      }
    }
  '';

  # ---------------------------------------------------------------------------
  # Forensics and security toolchain
  # ---------------------------------------------------------------------------

  environment.systemPackages = with pkgs; [
    # Network analysis
    wireshark-qt tcpdump nmap masscan netcat-openbsd socat

    # Disk and filesystem forensics
    sleuthkit testdisk foremost binwalk dcfldd

    # Memory forensics
    volatility3

    # Reverse engineering and binary analysis
    ghidra radare2 gdb pwntools

    # Malware analysis
    clamav yara

    # Password and hash recovery
    hashcat john

    # Web application testing
    burpsuite sqlmap nikto

    # Virtualisation management
    virt-manager virt-viewer

    # Container utilities
    podman-compose buildah skopeo

    # Note management / case organisation
    obsidian
  ];
}
