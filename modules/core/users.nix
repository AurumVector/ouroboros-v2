# modules/core/users.nix
#
# Declarative user identities, core toolchain, shell, SSH daemon, Nix config.
#
# Password storage:
#   hashedPasswordFile reads the SHA-512 hash from /persist/secrets/ at
#   activation time. The hash never appears in /nix/store, which is
#   world-readable. This satisfies the constraint in mutableUsers = false
#   while keeping credentials outside the reproducible store path.
#
# PREREQUISITE — run before the first nixos-rebuild switch:
#   mkdir -p /persist/secrets
#   mkpasswd -m sha-512 > /persist/secrets/goldenhat.passwd
#   chmod 600 /persist/secrets/goldenhat.passwd
#
# nix-ld:
#   Allows execution of unpatched ELF binaries (pre-compiled security tools,
#   Python wheels, vendor ML frameworks) without Nix-native wrappers.

{ pkgs, lib, ... }:

{
  users.mutableUsers = false;

  users.users.goldenhat = {
    isNormalUser       = true;
    uid                = 1000;
    description        = "GoldenHat";
    shell              = pkgs.fish;
    hashedPasswordFile = "/persist/secrets/goldenhat.passwd";
    extraGroups = [
      "wheel"
      "video" "audio"
      "input"
      "libvirtd" "kvm" "qemu-libvirtd"
      "podman"
      "networkmanager"
      "gamemode"
      "openrazer"
      "polychromatic"
    ];
  };

  # Declarative GIDs prevent evaluation errors from undeclared system groups.
  users.groups = {
    sshd             = { gid = 400; };
    rtkit            = { gid = 401; };
    nm-iodine        = { gid = 402; };
    geoclue          = { gid = 403; };
    fwupd-refresh    = { gid = 404; };
    polkituser       = { gid = 405; };
    systemd-oom      = { gid = 406; };
    systemd-coredump = { gid = 407; };
    wpa_supplicant   = { gid = 408; };
    nscd             = { gid = 409; };
    mandb            = { gid = 410; };
  };

  environment.systemPackages = with pkgs; [
    git curl wget file
    htop btop iotop
    pciutils usbutils lm_sensors
    nvtopPackages.full
    btrfs-progs cryptsetup
    ripgrep fd bat eza zoxide fzf tmux
    nix-tree nix-diff nix-index nvd
    vim neovim
    librewolf
    steam
  ];

  programs.nix-ld = {
    enable    = true;
    libraries = with pkgs; [ stdenv.cc.cc zlib openssl libGL glib ];
  };

  programs.fish.enable = true;

  # sshd is available for local/console access. No inbound TCP 22 accept
  # rule exists in security.nix — sshd is unreachable from the network
  # by design. See security.nix for the rationale.
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin              = "no";
      PasswordAuthentication       = false;
      KbdInteractiveAuthentication = false;
    };
  };

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store   = true;
    trusted-users         = [ "root" "goldenhat" ];
    substituters = [
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };

  nix.gc = {
    automatic = true;
    dates     = "weekly";
    options   = "--delete-older-than 7d";
  };
}
