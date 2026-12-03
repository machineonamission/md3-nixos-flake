# iGPU mode: the full opposite split from saver. The ENTIRE desktop — KWin
# included — runs on the Intel iGPU, and the NVIDIA card does no display
# output at all, so its VRAM is free for llama-swap down to headless levels.
# Requires the monitors to be plugged into the motherboard's outputs (the
# dGPU's headless-posture counterpart, where the TTY lives on the firmware
# framebuffer, is modes/headless.nix).
#   saver: desktop renders on the iGPU, but KWin keeps NVIDIA because the
#          monitors hang off the dGPU (modes/saver.nix).
#   igpu:  monitors on the iGPU, nvidia_drm never loads (no DRM card exists
#          for the dGPU: no scanout, no fbcon, nothing to grab), KWin pinned
#          to the iGPU's card via KWIN_DRM_DEVICES. CUDA is unaffected:
#          nvidia, nvidia_modeset and nvidia_uvm still load like every mode.
# Caveat: if the monitor is plugged into BOTH cards, the firmware/boot console
# may still come up on the dGPU — that's the BIOS's choice, not Nix's. With
# the monitor only on the motherboard outputs the console follows the iGPU.
{ config, lib, ... }:
let
  inherit (config.meldesktop) igpuEnv;
in
lib.mkIf (config.meldesktop.mode == "igpu") {
  # Whole session on the iGPU — and unlike saver, KWin stays in it too.
  environment.sessionVariables = igpuEnv;

  # Keep the dGPU's display engine off. boot.blacklistedKernelModules wins
  # over the explicit nvidia_drm entry nvidia.nix adds via xserver.enable:
  # systemd-modules-load applies modprobe blacklists and skips the module.
  boot.blacklistedKernelModules = [ "nvidia-drm" ];

  # Belt-and-braces: pin KWin to the iGPU's DRM card (KWIN_DRM_DEVICES, the
  # plural name KWin 6 uses). by-path so the number can't shift between boots;
  # the iGPU is pci 00:02.0 (igpuEnv's DRI_PRIME).
  systemd.user.units."plasma-kwin_wayland.service" = {
    overrideStrategy = "asDropin";
    text = ''
      [Service]
      Environment=KWIN_DRM_DEVICES=/dev/dri/by-path/pci-0000_00_02_0-card
    '';
  };
}
