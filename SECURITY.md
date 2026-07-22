# Security Model

## Threat Model

| Threat | Mitigation |
|---|---|
| Physical access without credentials | LUKS2 Argon2id; USB hardware key required |
| Cold boot / DMA attack | LUKS2 key not held in plaintext after unlock; IOMMU active |
| Network intrusion | nftables default-drop; no inbound service ports open |
| Supply chain / configuration drift | Nix flakes with pinned inputs; fully reproducible |
| Cross-workload contamination | Specialisations: independent derivations, mutually exclusive at runtime |
| Credential extraction via Nix store | `hashedPasswordFile` on `/persist`; hash never in `/nix/store` |
| Privilege escalation | sudo-rs; `wheelNeedsPassword = true`; no root login via SSH |
| Process-level exploit in lab tools | Firejail sandboxing; Podman user namespaces |

---

## Disk Encryption

**Algorithm:** LUKS2 with Argon2id (memory-hard KDF) and AES-XTS-512.

**Primary unlock:** 4096-byte raw keyfile at offset 0 in slot 1 of a USB hardware key. The key device is identified by a stable `/dev/disk/by-id/` path, not by `/dev/sdX`, to survive reordering across reboots.

**Fallback:** Passphrase prompt after a 30-second keyfile timeout. The `nofail` flag prevents a missing USB key from halting the initrd — the system proceeds to the passphrase prompt rather than dropping to a rescue shell.

**Secondary disk (Samsung 990 Pro):** Enrolled with the same USB key, 5-second timeout, `nofail`. A missing Samsung does not affect system boot.

---

## Network Policy

All network policy is managed by a custom nftables ruleset in `modules/core/security.nix`. The NixOS managed firewall (`networking.firewall`) is disabled.

**Input chain:** default DROP. Accepted traffic:
- Loopback interface unconditionally
- Established/related connections (stateful)
- Rate-limited ICMPv4 and ICMPv6 (10/s, burst 20)

**No inbound ports are open.** This includes port 22. `sshd` is enabled for local/console access. The design assumption is that any required remote access goes through a VPN or jump host. Adding a direct SSH accept rule is a deliberate operational decision that must be made explicitly.

**CyberLab forward rules:** The `cyberlab` profile overrides the ruleset via `lib.mkForce` to add bridge forwarding for the libvirt NAT interface (virbr0) and an IP masquerade rule. The input chain policy is unchanged.

---

## Mandatory Access Control

AppArmor is enabled with upstream community profiles. Unconfined processes run in permissive mode and generate audit events on profile violations, providing a forensic signal without blocking legitimate use cases in a development environment.

---

## Audit Configuration

`auditd` rules cover:
- All `execve` system calls (exec audit trail)
- Denied file access (`EACCES`, `EPERM`)
- Writes to `/etc/passwd`, `/etc/shadow`, `/etc/sudoers`
- Kernel module load/unload events
- Hostname and domain changes

Audit logs persist in `/var/log/audit/` (bind-mounted from `/persist/var/log`).

---

## Kernel Hardening

| Parameter | Value | Rationale |
|---|---|---|
| `kernel.kptr_restrict` | 2 | No kernel symbol addresses for any user |
| `kernel.dmesg_restrict` | 1 | dmesg output restricted to CAP_SYSLOG |
| `kernel.unprivileged_bpf_disabled` | 1 | Unprivileged BPF is a recurring kernel exploit surface |
| `net.core.bpf_jit_harden` | 2 | JIT constant blinding against Spectre-class attacks |
| `kernel.yama.ptrace_scope` | 1 | ptrace restricted to parent→child relationships |
| `kernel.perf_event_paranoid` | 3 | perf_event_open requires CAP_PERFMON |
| `vm.mmap_rnd_bits` | 32 | Maximum entropy for ASLR on x86-64 |
| `net.ipv4.tcp_syncookies` | 1 | SYN flood protection |
| `net.ipv4.conf.all.rp_filter` | 1 | Strict reverse path filtering |
