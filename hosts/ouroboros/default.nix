# hosts/ouroboros/default.nix
#
# Host orchestrator for the Ouroboros workstation.
# This file imports modules in layered order and registers all specialisations.
# No configuration logic is declared inline; everything delegates to a module.
#
# Specialisations produce independent system derivations, each with its own
# kernel cmdline, initrd, and service tree. Selecting one at the systemd-boot
# menu activates only that profile — there is no shared runtime state between
# specialisations.

{ config, pkgs, lib, inputs, ... }:

{
  imports = [
    ./hardware.nix

    ../../modules/core/boot.nix
    ../../modules/core/filesystem.nix
    ../../modules/core/locale.nix
    ../../modules/core/network.nix
    ../../modules/core/security.nix
    ../../modules/core/users.nix
    ../../modules/global/income-ctl-base.nix
    ../../modules/hardware/cpu.nix
    ../../modules/hardware/gpu.nix
    ../../modules/hardware/memory.nix
    ../../modules/hardware/storage.nix

    ../../modules/desktop/plasma6.nix
  ];

  networking.hostName = "ouroboros";
  system.stateVersion  = "26.05";

  specialisation = {
    gaming.configuration = {
      imports = [ ../../modules/profiles/gaming ];
    };

    llm.configuration = {
      imports = [ ../../modules/profiles/llm ];
    };

    cyberlab.configuration = {
      imports = [ ../../modules/profiles/cyberlab ];
    };

    income.configuration = {
      imports = [ ../../modules/profiles/income ];
    };

    ark-pvp.configuration = {
      imports = [ ../../modules/profiles/ark-pvp ];
    };
  };
}
