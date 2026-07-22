# Ouroboros: Dynamic Resource Orchestrator, Decentralized Infrastructure, and Hardware Isolation on NixOS

A declarative NixOS module that partitions a single Ryzen 9 5950X / RTX 4070
workstation into mutually-exclusive, runtime-switchable resource profiles,
using live hardware topology detection instead of hardcoded assumptions,
cgroups v2 for asymmetric isolation, and a fully self-hosted decentralized
compute stack as the variable, interruptible workload used to exercise the
orchestration logic.

## What this actually demonstrates

This is not a mining script. Cryptocurrency mining is used here as a
representative **interruptible, resource-saturating workload** — the same
category of problem as batch rendering, distributed CI runners, or any
background compute you want to run opportunistically without degrading a
foreground, latency-sensitive workload (in this case: competitive gaming and
interactive use on the same physical machine). The engineering problem this
module solves is workload isolation and clean resource arbitration on a
single host, not a financial strategy.

Three things worth a closer look if you're reviewing this as an engineer:

- **Runtime CCD/L3 topology detection** (`ccdListScript`): CCD boundaries on
  Zen 3 aren't reliably inferable from a fixed core-number range — SMT sibling
  enumeration order varies by kernel and BIOS. This module derives the actual
  topology at invocation time by grouping logical CPUs by shared L3 cache
  domain via `/sys/devices/system/cpu/cpu*/cache/index3/id`, then computes the
  CCD-exclusive `cpuset` for the mining workload from that live data. It works
  correctly even if the hardware changes.
- **Asymmetric cgroups v2 isolation, not best-effort niceness**: the
  interruptible workload is confined to its own CCD via `cpuset`, with a
  companion container pinned to the *other* CCD specifically to avoid
  polluting the mining workload's L3 cache with unrelated memory traffic —
  the isolation is bidirectional, not just "the miner stays out of the way."
- **Thermal management as a proactive control, not a reactive one**: rather
  than relying on the CPU's own thermal throttling as a safety net, this
  module caps sustained frequency ceiling directly via `cpupower` before the
  workload starts (an earlier iteration attempted this via `ryzenadj`, which
  turned out to be unreliable on desktop-class Ryzen SMU implementations —
  corrected here in favor of the kernel-native `cpufreq` interface).

## Architecture

```
income-ctl (CLI, no graphical session dependency)
   |
   +-- income-max.target    (unattended, wide CPU allocation, 7+ hour windows)
   +-- income-light.target  (CCD1-confined, CCD0 fully reserved for the user)
   |
   +-- monerod (pruned) --> p2pool (--mini sidechain) --> xmrig
   |     ^ fully self-hosted -- no third-party pool operator in the trust path
   |
   +-- OCI container (GPU-bound distributed compute), CPU-pinned opposite
   |     the mining CCD
   |
   +-- Prometheus + Grafana, state persisted under Btrfs impermanence
```

Mode transitions are deliberately implemented as clean stop-then-start rather
than in-place hot-patching of a running process's affinity: simpler to reason
about, trivially testable in isolation, and the cost of an XMRig restart
(a few seconds of pool resync) is negligible against the complexity a live
migration would add.

## Sovereignty design decision

The stack runs its own `monerod` (pruned) and `p2pool` (`--mini` sidechain)
rather than pointing at a third-party pool. This removes a trust dependency
(you are not relying on a pool operator's view of the chain or their fee
structure) at the cost of operating the full node lifecycle yourself —
sync time, pruning maintenance, and the systemd ordering required to start
and stop the three-service chain (`monerod` → `p2pool` → `xmrig`) cleanly.

## Stack

NixOS · systemd (targets, slices, cgroups v2) · monerod · p2pool (built from
source, not packaged upstream) · XMRig · Podman (OCI containers) · Prometheus
· Grafana · `cpupower` / Linux `cpufreq` · `nvidia-smi` power management

---

*Part of the Ouroboros infrastructure — a hardened, declarative NixOS
workstation built for offensive security research, digital forensics, and
systems engineering practice.*
