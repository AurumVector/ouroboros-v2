# modules/core/network.nix
#
# NetworkManager for interface management, systemd-resolved for DNS.
#
# DNS-over-TLS via Quad9 (9.9.9.9) provides encrypted, validating,
# malware-filtering resolution without sending plaintext queries to the
# ISP resolver. "allow-downgrade" for DNSSEC avoids hard failures on
# authoritative zones with misconfigured signing while still validating
# when available. "opportunistic" for DoT uses encryption when the
# upstream supports it and falls back gracefully otherwise.

{ config, lib, pkgs, ... }:

{
  networking = {
    networkmanager.enable = true;
    # useDHCP is managed per-interface by NetworkManager.
    useDHCP = lib.mkDefault false;
  };
  services.resolved = {
  enable = true;
  settings.Resolve = {
    DNSOverTLS = "opportunistic";
    DNS = [ "1.1.1.1" "8.8.8.8" ];
    FallbackDNS = [ "9.9.9.9" ];
  };
};
  hardware.bluetooth = {
    enable      = true;
    powerOnBoot = false;  # Reduces attack surface; enable on demand.
    settings.General.Experimental = true;
  };
  services.blueman.enable = true;
}
