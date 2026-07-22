# modules/hardware/gpu.nix
#
# NVIDIA RTX 4070 Founders Edition (Ada Lovelace, 12 GB VRAM).
#
# hardware.nvidia.open = true selects the NVIDIA open-source kernel modules
# (nvidia-open). These are required for Ada Lovelace (RTX 40xx) and provide
# better integration with Wayland compositors via GBM. The closed-source
# kernel modules are deprecated for this GPU generation.
#
# hardware.nvidia.enable does not exist in NixOS 26.05. NVIDIA support is
# activated exclusively through services.xserver.videoDrivers. The derived
# read-only flag hardware.nvidia.enabled reflects this state and is set
# automatically — it cannot be assigned by configuration.
#
# Specialisations that need to suppress NVIDIA (e.g., a future headless
# money profile) must override services.xserver.videoDrivers via lib.mkForce.

{ config, lib, pkgs, ... }:

{
  services.xserver.enable      = true;
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    open                        = true;
    modesetting.enable          = true;
    powerManagement.enable      = true;
    powerManagement.finegrained = false;  # Fine-grained PM is unstable on desktops.
    nvidiaSettings              = true;
    package                     = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  hardware.graphics = {
    enable      = true;
    enable32Bit = true;  # Required for Steam (32-bit game libraries via Proton).
    extraPackages = with pkgs; [
      libvdpau-va-gl
      libva-vdpau-driver
    ];
  };

  # Force Electron-based applications to use the Wayland backend.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";
}
