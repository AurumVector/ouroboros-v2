# modules/hardware/storage.nix
#
# I/O scheduler rules, periodic TRIM, and firmware update service.
#
# I/O scheduler selection:
#   NVMe:     none  — NVMe controllers implement their own deep queue reordering;
#                     kernel-level reordering adds latency without benefit.
#   HDD:      bfq   — Budget Fair Queueing provides latency fairness across
#                     competing processes on rotational media.
#   SATA SSD: mq-deadline — simple deadline scheduler; prevents starvation
#                            without the overhead of full fairness tracking.

{ config, lib, pkgs, ... }:

{
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="nvme[0-9]n[0-9]", \
      ATTR{queue/scheduler}="none"

    ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", \
      ATTR{queue/scheduler}="bfq"

    ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", \
      ATTR{queue/scheduler}="mq-deadline"
  '';

  services.fstrim = {
    enable   = true;
    interval = "weekly";
  };

  services.fwupd.enable = true;
}
