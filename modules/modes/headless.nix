# Headless mode: monitors show a raw TTY on the iGPU (no desktop/ stack),
# and every service starts at boot without anyone logging in. The dGPU does
# no display output at all — same as igpu, via modes/dgpu-no-display.nix:
# nvidia_drm is blacklisted and the firmware framebuffer (whose connector is
# the dGPU's GOP output) is unbound, so fbcon and the autologin getty land on
# the iGPU's framebuffer. Like igpu, the monitor must be on the motherboard
# outputs to see the TTY (POST still shows on whatever the BIOS picks).
# Workflow:
#   ssh melody@MelDesktop3
#   mode headless   (= sudo /run/current-system/specialisation/headless/bin/switch-to-configuration test)
#   ssh -L 4096:localhost:4096 melody@MelDesktop3   # then open http://localhost:4096
# Also starts in this mode: llama-swap (llm/llama-swap); `opencode serve`
# (llm/opencode/serve.nix) and openrgb (hardware/openrgb.nix) run in every
# mode. (claude remote-control used to start here too — disabled, see below.)
{
  config,
  lib,
  pkgs,
  ...
}:
lib.mkIf (config.meldesktop.mode == "headless") {
  services.getty.autologinUser = "melody";

  # Was: claude remote-control at boot, for driving Claude Code remotely in
  # ~/Projects while headless. Disabled 2026-12-04: the Claude Pro trial that
  # enabled it expired ("Remote Control isn't enabled for this account"), so
  # the service crash-looped every 10 s. Uncomment to bring it back (needs an
  # account with Remote Control entitlement).
  # home-manager.users.melody.systemd.user.services.claude-remote-control = {
  #   Unit.Description = "claude remote-control in ~/Projects";
  #   Service = {
  #     WorkingDirectory = "%h/Projects";
  #     ExecStart = "${pkgs.claude-code}/bin/claude remote-control";
  #     Restart = "on-failure";
  #     RestartSec = 10;
  #   };
  #   Install.WantedBy = [ "default.target" ];
  # };

  # Make the NVIDIA driver usable for CUDA without Xorg. Two things don't
  # happen by default without services.xserver.enable:
  #   1. hardware.nvidia.enabled is derived from "nvidia" ∈ xserver.videoDrivers
  #      (this does NOT start Xorg; that's services.xserver.enable).
  #   2. the nvidia module only adds the kernel modules when xserver.enable is
  #      true, so list them ourselves. NOT nvidia_drm: udev would modalias-
  #      autoload it, so modes/dgpu-no-display.nix blacklists it; CUDA needs
  #      nvidia, nvidia_modeset and nvidia_uvm only.
  services.xserver.videoDrivers = [ "nvidia" ];
  boot.kernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_uvm"
  ];
}
