# (igpu + headless) The dGPU's display engine stays fully off, so the whole
# card is llama-swap's. Three things must stay away from it, or it keeps
# scanning out (and on a dual-plugged monitor the firmware side becomes a
# second, live output something will grab):
#   1. nvidia_drm — udev modalias auto-loads it even without Xorg, giving the
#      dGPU its own DRM card. Blacklist it.
#   2. simpledrm — the UEFI firmware framebuffer. The BIOS registers the GOP
#      on the dGPU, so simpledrm (built-in, so it can't be module-blacklisted)
#      shows up as a DRM card0 / fb0 whose connector IS the dGPU's output.
#      It gets unbound early in stage-2: no card0, and fbcon — the kernel
#      console, so the getty/TTY too — falls to the iGPU's own framebuffer.
#      In normal/saver boots the NVIDIA driver's takeover removes this device
#      on its own; here nothing else does, so we do it ourselves.
#   3. the firmware itself — unbinding only releases Linux's hold; the GOP
#      keeps scanning out its last frame and the DP link stays trained, so a
#      dual-plugged monitor sees a frozen image on the dGPU cable instead of
#      losing signal (contrast: KWin's "disable display" tears the link down
#      via DPMS and the monitor notices). A PCIe function-level reset of the
#      dGPU kills the display engine outright, the link drops, and the monitor
#      switches to the iGPU's cable by itself. See dgpu-flr below.
# Seat enumeration is left with the iGPU as the only DRM card, which is why
# igpu needs no KWin pinning. CUDA is unaffected: nvidia, nvidia_modeset and
# nvidia_uvm still load like every mode, just after the reset.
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
  # getty/SDDM. This is the backstop: dgpu-flr below normally does it sooner.
  services.udev.extraRules = ''
    SUBSYSTEM=="platform", KERNEL=="simple-framebuffer.0", ACTION=="add", RUN+="${pkgs.writeShellScript "dgpu-no-display-unbind-simpleframebuffer" ''
      [ -e /sys/bus/platform/drivers/simple-framebuffer/unbind ] && echo simple-framebuffer.0 > /sys/bus/platform/drivers/simple-framebuffer/unbind || :
    ''}"
  '';

  # PCIe-reset the dGPU (FLR) so its firmware display engine — the GOP still
  # scanning out after switch-root — dies with it and the DP/HDMI link drops:
  # the monitor loses signal on the dGPU cable and auto-switches to the iGPU.
  # Ordered before systemd-udev-trigger.service, the coldplug that binds the
  # nvidia driver for CUDA, so nothing owns the card yet and the reset is
  # safe. The simpledrm unbind is done here too because the platform driver
  # (built-in) is already bound at this point; releasing the framebuffer
  # before ripping the device out from under it avoids writes into dying
  # VRAM. If the platform ever refuses the reset the script shrugs and boot
  # continues with the old frozen-frame behaviour — never a boot failure.
  # NOTE: this is boot-time only; `mode headless` against a running system
  # will not reset a card llama-swap is already using. A live `nixos-rebuild
  # switch --specialisation` DOES start new units, so the script itself is
  # the safety net: it skips any device that already has a driver bound. At
  # a real boot this unit runs before the coldplug, so nothing is bound yet
  # and the reset happens; on a live switch nvidia is attached and we no-op.
  systemd.services.dgpu-flr = {
    description = "PCIe-reset the dGPU so its firmware stops driving the display";
    wantedBy = [ "sysinit.target" ];
    before = [ "systemd-udev-trigger.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "dgpu-flr" ''
        [ -e /sys/bus/platform/drivers/simple-framebuffer/unbind ] \
          && echo simple-framebuffer.0 > /sys/bus/platform/drivers/simple-framebuffer/unbind || :
        for dev in /sys/bus/pci/devices/*; do
          [ "$(cat "$dev/vendor" 2>/dev/null)" = "0x10de" ] || continue
          case "$(cat "$dev/class" 2>/dev/null)" in
            0x0300*) ;;
            *) continue ;;
          esac
          # Live switch, or some driver won the race: hands off, a bound
          # card's users (CUDA!) must never be reset out from under them.
          [ -L "$dev/driver" ] && continue
          echo 1 > "$dev/reset" 2>/dev/null || :
        done
      '';
    };
    # DefaultDependencies is a [Unit] key: putting it in serviceConfig landed
    # it in [Service], where systemd silently ignores it — the resulting
    # default After=sysinit.target ordering then formed a cycle through
    # basic.target/dbus/sysinit, and systemd "fixed" the cycle by dropping
    # the coldplug job: no devices, boot.mount timeout, emergency mode.
    # unitConfig writes raw [Unit] keys — and with the deps off, the unit
    # deliberately runs before the fs/udev dependency chain so nothing can
    # have touched the card first.
    unitConfig.DefaultDependencies = false;
  };
}
