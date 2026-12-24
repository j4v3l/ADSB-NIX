{
  config,
  lib,
  pkgs,
  ...
}: {
  options.services.adsb.training.enable = lib.mkEnableOption "NVIDIA CUDA support for manually started ADS-B QLoRA jobs";
  config = lib.mkIf config.services.adsb.training.enable {
    nixpkgs.config.allowUnfreePredicate = lib.mkDefault (pkg: builtins.elem (lib.getName pkg) ["nvidia-x11" "nvidia-settings" "nvidia-persistenced"]);
    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.system == "x86_64-linux";
        message = "The ADS-B CUDA training profile requires x86_64-linux.";
      }
    ];
    # NVIDIA's open kernel module supports this Ampere GPU and CUDA. It replaces nouveau.
    services.xserver.videoDrivers = ["nvidia"];
    hardware.graphics.enable = true;
    hardware.nvidia = {
      open = true;
      modesetting.enable = true;
      nvidiaSettings = false;
      package = config.boot.kernelPackages.nvidiaPackages.stable;
    };
    hardware.nvidia-container-toolkit.enable = true;
    # Only training containers receive the CDI GPU device. Ollama stays CPU-only.
  };
}
