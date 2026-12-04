# (igpu + headless) The dGPU's display engine stays fully off, so the whole
# card is llama-swap's. Two things must stay away from it, or it keeps
# scanning out (and on a dual-plugged monitor the firmware side becomes a
# second, live output something will grab):
#   1. nvidia_drm — udev modalias auto-loads it even without Xorg, giving the
#      dGPU its own DRM card. Blacklist it.
#   2. simpledrm — the UEFI firmware framebuffer. The BIOS registers the GOP
#      on the dGPU, so simpledrm (built-in, so it can't be module-blacklisted)
#      shows up as a DRM card0 / fb0 whose connector IS the dGPU's output.
#      A udev rule unbinds the simple-framebuffer platform device early in
#      stage-2, before udevadm settle: no card0, and fbcon — the kernel
#      console, so the getty/TTY too — falls to the iGPU's own framebuffer.
#      In normal/saver boots the NVIDIA driver's takeover removes this device
#      on its own; here nothing else does, so we do it ourselves.
# Seat enumeration is left with the iGPU as the only DRM card, which is why
# igpu needs no KWin pinning. CUDA is unaffected: nvidia, nvidia_modeset and
# nvidia_uvm still load like every mode.
{
  config,
  lib,
  pkgs,
  ...
}:
lib.mkIf (config.meldesktop.mode == "igpu" || config.meldesktop.mode == "headless") {
  # Keep the dGPU's display engine off (see header).
  boot.blacklistedKernelModules = [ "nvidia-drm" ];

  # Drop the firmware framebuffer before anything DRM-using starts, so the
  # dGPU's GOP output never becomes a DRM card or fbcon the console or a
  # compositor could render onto. Unbind (not unbind+rebind): simpledrm is
  # built-in and we never want it back in this mode. Runs at coldplug "add" —
  # by then the built-in driver is already bound, and udevadm settle gates
  # getty/SDDM.
  services.udev.extraRules = ''
    SUBSYSTEM=="platform", KERNEL=="simple-framebuffer.0", ACTION=="add", RUN+="${pkgs.writeShellScript "dgpu-no-display-unbind-simpleframebuffer" ''
      [ -e /sys/bus/platform/drivers/simple-framebuffer/unbind ] && echo simple-framebuffer.0 > /sys/bus/platform/drivers/simple-framebuffer/unbind || :
    ''}"
  '';
}
