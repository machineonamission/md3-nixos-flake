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
    };
    # The CLI autoconnects to the local server (port 6742); retry until it has
    # detected the devices. "off" where a device has it, else static black.
    script = ''
      for i in $(seq 30); do
        if ${openrgb}/bin/openrgb --client 127.0.0.1:6742 --mode off \
          || ${openrgb}/bin/openrgb --client 127.0.0.1:6742 --mode static --color 000000; then
          exit 0
        fi
        sleep 1
      done
      exit 1
    '';
  };
}
