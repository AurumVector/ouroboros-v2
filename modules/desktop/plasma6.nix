# modules/desktop/plasma6.nix
#
# KDE Plasma 6 on Wayland via SDDM, PipeWire for audio.
#
# rtkit provides the real-time scheduling capability that PipeWire's audio
# server uses to prevent audio buffer underruns under load. Without rtkit,
# PipeWire falls back to standard scheduling and is vulnerable to xruns.

{ config, lib, pkgs, ... }:

{
  services.desktopManager.plasma6.enable = true;

  services.displayManager.sddm = {
    enable         = true;
    wayland.enable = true;
    autoNumlock    = true;
  };

  services.pipewire = {
    enable            = true;
    alsa.enable       = true;
    alsa.support32Bit = true;
    pulse.enable      = true;
    jack.enable       = true;
  };
  security.rtkit.enable = true;

  xdg.portal = {
    enable       = true;
    extraPortals = [ pkgs.kdePackages.xdg-desktop-portal-kde ];
  };

  environment.systemPackages = with pkgs; [
    kdePackages.kdeplasma-addons
    kdePackages.plasma-browser-integration
    kdePackages.kdeconnect-kde
    kdePackages.kcalc
    kdePackages.spectacle
    kdePackages.okular
    kdePackages.gwenview
    kdePackages.filelight
  ];
}
