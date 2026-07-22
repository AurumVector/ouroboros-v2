# =============================================================================
# modules/profiles/gaming/default.nix — Competitive E-Sports Tier (Definitivo)
# =============================================================================
# Arquitectura: Estabilidad absoluta PCIe + Latencia mínima Source 2 (Vulkan)
# =============================================================================
{ pkgs, lib, ... }:

{
  # ── 1. Kernel & PCIe Topology (Blindado) ─────
  # NOTA DE AUDITORÍA: irqaffinity=0 y nohz_full=1-15 quedan deliberadamente
  # FUERA de esta lista. Esa combinación fue la causa raíz del "GPU has
  # fallen off the bus" resuelto en la sesión de estabilización previa.
  # No reintroducir sin re-validar en un boot de prueba aislado.
  boot.kernelParams = lib.mkForce [
    "preempt=full"
    "pcie_aspm=off"
    "clocksource=tsc"
    "tsc=reliable"
    "transparent_hugepage=madvise"   # evita compaction-stalls de THP=always sin perder los "always" benefits donde el motor sí los pide via madvise()
  ];

  # ── 2. Subsistema de Memoria ─────
  boot.kernel.sysctl = {
    "vm.nr_hugepages"             = lib.mkForce 0;
    "vm.compaction_proactiveness" = 0;
    "vm.swappiness"               = lib.mkForce 1;     # no queremos ni un solo swap-in mid-round
    "vm.max_map_count"            = 2147483642;        # valor estándar Steam/Proton; sin costo en el binario nativo de CS2
  };

  # ── 3. Driver NVIDIA Propietario ───
  services.xserver.videoDrivers = lib.mkForce [ "nvidia" ];

  boot.extraModprobeConfig = ''
    options nvidia NVreg_UsePageAttributeTable=1
    options nvidia NVreg_InitializeSystemMemoryAllocations=0
  '';

  hardware.nvidia = {
    open                        = lib.mkForce false;
    modesetting.enable          = true;
    powerManagement.enable      = lib.mkForce false;
    powerManagement.finegrained = false;
    nvidiaSettings              = true;
  };

  # ── 4. Forzar SDDM en X11 (LA CURA PARA EL CORE DUMP) ───
  services.displayManager.sddm.wayland.enable = lib.mkForce false;

  # ── 5. Steam & Client Envelope ───
  programs.steam = {
    enable                       = true;
    remotePlay.openFirewall      = false;
    dedicatedServer.openFirewall = false;
    gamescopeSession.enable      = false;

    extraPackages = with pkgs; [
      gamemode
      gamescope
    ];
  };

  # ── 6. Gamescope & Gamemode ───
  programs.gamescope = {
    enable     = true;
    capSysNice = true;
  };

  programs.gamemode = {
    enable = true;
    settings = {
      general = {
        renice              = 10;
        desiredgov          = "performance";
        softrealtime        = "auto";
        reaper_freq         = 5;
        inhibit_screensaver = 1;
      };
      cpu = {
        park_cores = "no";
        pin_cores  = "yes";
      };
      gpu = {
        apply_gpu_optimisations = "accept-responsibility";
        gpu_device              = 0;
        nv_powermizer_mode      = 1;
      };
      # ── Suspensión de compositor KWin (NUEVO) ─────
      # La sesión gaming fuerza X11 (ver §4) pero no garantiza que el
      # toggle de GUI "Suspender compositor en pantalla completa" sobreviva
      # al impermanence del home. Se fuerza a nivel de systemd/dbus, que sí
      # es reproducible en cada boot de esta specialisation.
      # Verificar el método exacto con: busctl --user introspect org.kde.KWin /Compositor
      custom = {
        start = "${pkgs.writeShellScript "gamemode-kwin-suspend" ''
          ${pkgs.systemd}/bin/busctl --user call org.kde.KWin /Compositor org.kde.kwin.Compositor suspend || true
        ''}";
        end = "${pkgs.writeShellScript "gamemode-kwin-resume" ''
          ${pkgs.systemd}/bin/busctl --user call org.kde.KWin /Compositor org.kde.kwin.Compositor resume || true
        ''}";
      };
    };
  };

  # ── 7. Desalojo de Daemons ───
  virtualisation.libvirtd.enable = lib.mkForce false;
  virtualisation.podman.enable   = lib.mkForce false;

  # ── 8. Pipeline de Audio ───
  services.pipewire.extraConfig.pipewire."99-gaming-latency" = {
    "context.properties" = {
      "default.clock.rate"          = 48000;
      "default.clock.quantum"       = 64;
      "default.clock.min-quantum"   = 32;
      "default.clock.max-quantum"   = 8192;
      "default.clock.allowed-rates" = [ 48000 ];
    };
  };

  # ── 9. Toolchain Táctica ───
  environment.systemPackages = with pkgs; [
    mangohud
    vkbasalt
    ludusavi
    vulkan-tools
    polychromatic


    # ── Aislamiento CCD0 (NUEVO) ─────
    # Ancla el proceso (y toda la cadena de hijos que exec-ea Steam) a los
    # cores físicos del CCD0, preservando intacta la L3 local de 32MB y
    # evitando saltos de Infinity Fabric (~80ns) hacia el CCD1.
    # Detección dinámica vía topología de kernel (die_id) — no hardcodea
    # máscaras de CPU, porque la numeración lógica de hilos SMT puede variar
    # según BIOS/AGESA/kernel. Reemplaza (no se combina con) gamemoderun
    # como prefijo separado: gamemoderun ya queda invocado adentro.
    (writeShellScriptBin "cs2-isolate" ''
      set -euo pipefail

      ccd0_cpus=""
      have_die_topology=0
      for cpu_path in /sys/devices/system/cpu/cpu[0-9]*; do
        cpu_id="''${cpu_path##*/cpu}"
        die_id_file="$cpu_path/topology/die_id"
        if [ -r "$die_id_file" ]; then
          have_die_topology=1
          die_id="$(cat "$die_id_file")"
          if [ "$die_id" = "0" ]; then
            ccd0_cpus="''${ccd0_cpus:+$ccd0_cpus,}$cpu_id"
          fi
        fi
      done

      # Fail-open explícito: si el kernel no expone die_id (o ningún core
      # resolvió a die 0), NO aplicamos taskset con una máscara sin sentido
      # (ej. 0-31, que sería un no-op silencioso). Preferimos degradar a
      # "sin pinning" y que se note en el log.
      if [ "$have_die_topology" = "0" ] || [ -z "$ccd0_cpus" ]; then
        echo "cs2-isolate: topologia die_id no disponible; ejecutando sin pinning" >&2
        exec gamemoderun "$@"
      fi

      echo "cs2-isolate: anclando a CCD0 -> CPUs $ccd0_cpus" >&2
      exec taskset -c "$ccd0_cpus" gamemoderun "$@"
    '')
  ];
}
