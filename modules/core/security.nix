# modules/core/security.nix
#
# Firewall, mandatory access control, audit, privilege management,
# and kernel hardening.
#
# Design notes:
#   - nftables replaces the NixOS managed firewall. The input chain uses a
#     default-drop policy with explicit allowlist entries. No inbound service
#     ports are open in the base configuration.
#   - SSH is enabled (services.openssh in users.nix) for local/console use.
#     There is no tcp dport 22 accept rule here. This is intentional: sshd
#     is reachable from localhost and from within the machine, but not from
#     any network interface. If remote access is required, add a rate-limited
#     accept rule and document the justification.
#   - The cyberlab profile overrides this ruleset (lib.mkForce) to add
#     bridge forwarding rules for libvirt VMs. The input chain policy and
#     all base rules remain identical in that override.
#   - sudo-rs (Rust reimplementation of sudo) replaces the C-based sudo.
#     Both share the same PAM integration and /etc/sudoers format.
#   - AppArmor and auditd are complementary: AppArmor prevents, auditd records.
#     In practice, confinement failures in AppArmor generate audit events,
#     providing both enforcement and a forensic trail.

{ config, lib, pkgs, ... }:

{
  # ---------------------------------------------------------------------------
  # AppArmor — mandatory access control
  # ---------------------------------------------------------------------------
  security.apparmor = {
    enable   = true;
    packages = [ pkgs.apparmor-profiles ];
  };

  # ---------------------------------------------------------------------------
  # Audit subsystem
  # ---------------------------------------------------------------------------
  security.auditd.enable = true;
  security.audit = {
    enable = true;
    rules  = [
      # Execution trail — every execve is logged with the calling UID.
      # This is the primary forensic artefact for detecting living-off-the-land
      # techniques and unexpected process execution chains.
      "-a always,exit -F arch=b64 -S execve -k exec"
      "-a always,exit -F arch=b32 -S execve -k exec"

      # Denied file access — failed opens reveal what an attacker tried to reach.
      "-a always,exit -F arch=b64 -S open,openat -F exit=-EACCES -k access_denied"
      "-a always,exit -F arch=b64 -S open,openat -F exit=-EPERM  -k access_denied"

      # Identity file mutations
      "-w /etc/passwd  -p wa -k identity"
      "-w /etc/shadow  -p wa -k identity"
      "-w /etc/sudoers -p wa -k priv_escalation"

      # Kernel module activity — unexpected loads are a common persistence mechanism.
      "-a always,exit -F arch=b64 -S init_module,finit_module,delete_module -k kmod"

      # Network configuration changes
      "-a always,exit -F arch=b64 -S sethostname,setdomainname -k net_config"
    ];
  };

  # ---------------------------------------------------------------------------
  # Privilege escalation — sudo-rs
  # ---------------------------------------------------------------------------
  security.sudo.enable      = false;
  security.sudo-rs = {
    enable             = true;
    wheelNeedsPassword = true;
  };

  # ---------------------------------------------------------------------------
  # nftables firewall
  # ---------------------------------------------------------------------------
  networking.firewall.enable = false;  # Replaced by the ruleset below.
  networking.nftables = {
    enable  = true;
    ruleset = ''
      table inet filter {

        chain input {
          type filter hook input priority filter; policy drop;

          iifname "lo" accept

          ct state established,related accept
          ct state invalid              drop

          # Rate-limited ICMP prevents amplification while preserving diagnostics.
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

        # Default-drop forward. The cyberlab profile overrides this via
        # lib.mkForce to add virbr0 bridge forwarding rules for VMs.
        chain forward {
          type filter hook forward priority filter; policy drop;
        }

        chain output {
          type filter hook output priority filter; policy accept;
        }
      }
    '';
  };

  # ---------------------------------------------------------------------------
  # Kernel hardening
  # ---------------------------------------------------------------------------
  boot.kernel.sysctl = {
    # Prevent kernel pointer and symbol address disclosure to unprivileged users.
    "kernel.kptr_restrict"     = 2;
    "kernel.dmesg_restrict"    = 1;

    # eBPF: restrict JIT and unprivileged program loading.
    # Unprivileged BPF is a common kernel exploit primitive.
    "kernel.unprivileged_bpf_disabled" = 1;
    "net.core.bpf_jit_harden"          = 2;

    # Yama ptrace scope 1: a process can only ptrace its own children.
    # Prevents debugger-based credential extraction from sibling processes.
    "kernel.yama.ptrace_scope"   = 1;

    # Restrict perf_event_open to CAP_PERFMON / root.
    "kernel.perf_event_paranoid" = 3;

    # Maximum ASLR entropy on x86-64.
    "vm.mmap_rnd_bits"           = 32;
    "vm.mmap_rnd_compat_bits"    = 16;

    # Network hardening
    "net.ipv4.conf.all.accept_redirects"        = 0;
    "net.ipv4.conf.default.accept_redirects"    = 0;
    "net.ipv6.conf.all.accept_redirects"        = 0;
    "net.ipv6.conf.default.accept_redirects"    = 0;
    "net.ipv4.conf.all.send_redirects"          = 0;
    "net.ipv4.conf.default.send_redirects"      = 0;
    "net.ipv4.conf.all.accept_source_route"     = 0;
    "net.ipv4.conf.default.accept_source_route" = 0;
    "net.ipv4.conf.all.log_martians"            = 1;
    "net.ipv4.conf.default.log_martians"        = 1;
    "net.ipv4.tcp_syncookies"                   = 1;
    "net.ipv4.conf.all.rp_filter"               = 1;
    "net.ipv4.conf.default.rp_filter"           = 1;

    # IP forwarding is disabled at the base level.
    # The cyberlab profile enables it via lib.mkForce for VM NAT.
    "net.ipv4.ip_forward"          = 0;
    "net.ipv6.conf.all.forwarding" = 0;
  };
}
