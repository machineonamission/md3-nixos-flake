# iGPU mode: the full opposite split from saver. The ENTIRE desktop — KWin
# and the SDDM greeter included — runs on the Intel iGPU, and the NVIDIA
# card does no display output at all, so its VRAM is free for llama-swap
# down to headless levels.
#   saver: desktop renders on the iGPU, but KWin keeps NVIDIA because the
#          monitors hang off the dGPU (modes/saver.nix).
#   igpu:  monitors on the motherboard outputs. Keeping the dGPU's display
#          engine off (nvidia_drm blacklisted + the firmware framebuffer
#          unbound) is shared with headless in modes/dgpu-no-display.nix.
#          With the firmware card gone, seat enumeration leaves the iGPU as
#          the only DRM card — the greeter and KWin both land on it with no
#          pinning.
# Caveat: the POST/boot splash still comes up wherever the BIOS puts the
# GOP (the dGPU output when the monitor is dual-plugged) — that's firmware,
# before any of this runs. It hands over to the motherboard outputs within
# the first couple of seconds of the NixOS boot.
{
  config,
  lib,
  ...
}:
lib.mkIf (config.meldesktop.mode == "igpu") {
  # Whole session on the iGPU — and unlike saver, KWin stays in it too.
  environment.sessionVariables = config.meldesktop.igpuEnv;
}
