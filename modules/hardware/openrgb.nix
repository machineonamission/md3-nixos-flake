# OpenRGB lighting (motherboard over i2c), all modes. Sensor kernel modules: system/boot.nix.
# Headless: lights off right after the server is up (uncontrolled devices, e.g. the
# AIO, otherwise default to full-brightness colour cycling).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  openrgb = config.services.hardware.openrgb.package;
in
{
  services.hardware.openrgb = {
    enable = true;
    package = pkgs.openrgb-with-all-plugins;
    motherboard = "intel";
  };
  users.groups.openrgb = { };
  users.users.openrgb = {
    isSystemUser = true;
    group = "openrgb";
    extraGroups = [
      "i2c"
      "input"
    ];
  };

  systemd.services.openrgb-off = lib.mkIf (!config.meldesktop.desktop) {
    description = "Turn all RGB off (headless)";
    wantedBy = [ "multi-user.target" ];
    after = [ "openrgb.service" ];
    # Soft dep only! With Requires= the restart below became a self-kill:
    # stopping openrgb.service propagates through Requires and TERMs openrgb-off
    # mid-script (oneshot fails with signal 15), the failed unit gets requeued
    # under multi-user.target, and the loop never ends — a live switch-to-
    # configuration hung on it for 35 min and blocked every later attempt
    # ("transient service unit ... already loaded").
    wants = [ "openrgb.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # The script sleeps 30s, then may wait up to 90s more for server/off.
      TimeoutStartSec = 180;
    };
    # Two problems at boot:
    # 1. The server's startup scan misses late-enumerating USB devices (the
    #    monitor, the keyboard's 2.4G dongle, the Airgoo AG-DRGB16 fan hub),
    #    so those stay in their firmware rainbow default. A restart of the
    #    server after USB has settled forces a rescan that finds them.
    # 2. Only "Direct" + black works on every device (Corsair RAM, MSI board,
    #    Razer gear, Airgoo hub, Alienware monitor); "off"/"static" error on
    #    some — and the CLI still exits 0 on those errors, so fallback chains
    #    on the exit code never fire.
    # The unit runs as root, so the restart is allowed. --no-block so the
    # restart job can't deadlock against this unit's own start job (a
    # synchronous `systemctl restart openrgb.service` here waits on the
    # restart job, whose start phase in turn waits for units ordered After=
    # openrgb.service — i.e. this unit — to finish activating: timeout at
    # best). Then wait for the old server to actually go away before polling
    # for the new one, so the Direct/black below is applied to the rescan,
    # not to the dying server.
    script = ''
      sleep 30
      systemctl restart --no-block openrgb.service
      # Wait for the old server to drop off the port (bounded; if the restart
      # job is somehow slow we just fall through to the up-poll).
      for i in $(seq 15); do
        ${openrgb}/bin/openrgb --client 127.0.0.1:6742 --list-devices >/dev/null 2>&1 || break
        sleep 1
      done
      for i in $(seq 60); do
        ${openrgb}/bin/openrgb --client 127.0.0.1:6742 --list-devices >/dev/null 2>&1 && break
        sleep 1
      done
      for i in $(seq 30); do
        if ${openrgb}/bin/openrgb --client 127.0.0.1:6742 --mode Direct --color 000000; then
          exit 0
        fi
        sleep 1
      done
      exit 1
    '';
  };
}
