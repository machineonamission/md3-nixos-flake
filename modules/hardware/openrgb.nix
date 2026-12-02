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
    requires = [ "openrgb.service" ];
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
    # The unit runs as root, so the restart is allowed.
    script = ''
      sleep 30
      systemctl restart openrgb.service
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
