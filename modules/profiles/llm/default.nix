# modules/profiles/llm/default.nix
#
# Local LLM inference via Ollama with CUDA on the RTX 4070.
#
# CCD1 affinity (CPUs 8-15, 24-31 on the 5950X) isolates the Ollama process
# from CCD0, which handles the desktop and interactive workloads. This avoids
# contention for the shared L3 cache on CCD0 and prevents inference scheduling
# from affecting compositor latency.
#
# Verify CPU numbering on the target machine before deployment:
#   lstopo --no-io
#   lscpu --all --extended | head -35
#
# 512 × 2 MB hugepages = 1 GB reserved. The RTX 4070 12 GB VRAM constrains
# the practical model size, so this reservation is a reasonable upper bound
# for CPU-side dataset and KV-cache memory operations.

{ config, lib, pkgs, ... }:

{
  services.ollama = {
    enable       = true;
    environmentVariables = {
      OLLAMA_KEEP_ALIVE        = "5m";
      OLLAMA_MAX_LOADED_MODELS = "1";
    };
  };

  systemd.services.ollama.serviceConfig.CPUAffinity = "8-15 24-31";

  boot.kernel.sysctl."vm.nr_hugepages" = lib.mkForce 512;

  environment.systemPackages = with pkgs; [
    nvtopPackages.full
    cudaPackages.cuda_cudart
    cudaPackages.cudnn
  ];
}
