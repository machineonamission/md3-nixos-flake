# iGPU mode: the full opposite split from saver. The ENTIRE desktop — KWin
# and the SDDM greeter included — runs on the Intel iGPU, and the NVIDIA
# card does no display output at all, so its VRAM is free for llama-swap
# down to headless levels.
#   saver: desktop renders on the iGPU, but KWin keeps NVIDIA because the
#          monitors hang off the dGPU (modes/saver.nix).
#   igpu:  monitors on the motherboard outputs. Two things must stay away
#          from the dGPU's display engine, or it keeps scanning out (and on
#          a dual-plugged monitor the firmware side becomes a second, live
#          output the greeter will grab):
#          1. nvidia_drm — blacklisted (boot.blacklistedKernelModules wins
#             over the explicit entry nvidia.nix adds via xserver.enable),
#             so no DRM card exists for the dGPU at all.
#          2. simpledrm — the UEFI firmware framebuffer. Your BIOS
#             registers the GOP on the dGPU, so simpledrm (built-in, so it
#             can't be module-blacklisted) shows up as a DRM card0 whose
#             connector IS the dGPU's output. A udev rule unbinds the
#             simple-framebuffer platform device early in stage-2, before
#             udevadm settle / SDDM: no card0, no firmware console on the
#             dGPU, and seat enumeration leaves the iGPU as the only DRM
#             card — the greeter and KWin both land on the iGPU with no
#             pinning. In normal/saver boots the NVIDIA driver's takeover
#             removes this device on its own; here nothing else does, so
#             we do it ourselves.
#          CUDA is unaffected: nvidia, nvidia_modeset and nvidia_uvm still
#          load like every mode.
# Caveat: the POST/boot splash still comes up wherever the BIOS puts the
# GOP (the dGPU output when the monitor is dual-plugged) — that's firmware,
# before any of this runs. It hands over to the motherboard outputs within
# the first couple of seconds of the NixOS boot.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.meldesktop) igpuEnv;
in
lib.mkIf (config.meldesktop.mode == "igpu") {
  # Whole session on the iGPU — and unlike saver, KWin stays in it too.
  environment.sessionVariables = igpuEnv;

  # Keep the dGPU's display engine off (see header).
  boot.blacklistedKernelModules = [ "nvidia-drm" ];

  # Drop the firmware framebuffer before anything DRM-using starts, so the
  # dGPU's GOP output never becomes a DRM card the greeter or KWin could
  # render onto. Unbind (not unbind+rebind): simpledrm is built-in and we
  # never want it back in this mode. Runs at coldplug "add" — by then the
  # built-in driver is already bound, and udevadm settle gates SDDM.
  services.udev.extraRules = ''
    SUBSYSTEM=="platform", KERNEL=="simple-framebuffer.0", ACTION=="add", RUN+="${pkgs.writeShellScript "igpu-unbind-simpledrm" ''
      [ -e /sys/bus/platform/drivers/simple-framebuffer/unbind ] && echo simple-framebuffer.0 > /sys/bus/platform/drivers/simple-framebuffer/unbind || :
    ''}"
  '';
}
