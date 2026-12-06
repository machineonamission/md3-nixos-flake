# PenguinBurner (desktop modes only): NVIDIA GPU undervolt/OC GUI + its root
# daemon (package.nix). Upstream installs the daemon into a mutable
# /var/opt/penguin-burner tree via a sudo/polkit helper; here NixOS ships the
# same service declaratively instead, and the GUI then detects a live daemon
# whose registration matches this unit and never asks for elevated privileges.
#
# The unit text is parsed LITERALLY by the GUI's daemon client
# (runtime/daemon_client.py reads /etc/systemd/system/penguin-burnerd.service
# and scans for `Environment=PENGUIN_BURNER_DAEMON_PROGRAM_FILE=<path>` with
# no quoting), so it is raw text via systemd.units, NOT systemd.services, and
# the value must be the exact resolved store path of penguin_burner.py as the
# GUI sees it (both come from the same app derivation here).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  app = pkgs.callPackage ./package.nix { };
  # Interpreter for the daemon's scan child (`python penguin_burner.py` run
  # as root; burnerd/src/scan.rs prefers $PENGUIN_BURNER_DAEMON_PYTHON, else
  # PATH python3 which root has no use for on NixOS). Carries the app and all
  # its propagated deps so the child's imports resolve.
  scanPython = pkgs.python3.withPackages (ps: [ app ]);
  # The GUI spawns children like `sys.executable -m runtime.daemon_client`
  # (ui/commands.py). nixpkgs' entry-point wrappers make imports work only
  # in-process (site.addsitedir preamble), so those bare-python children see
  # no packages. Re-wrap the bin scripts to export PYTHONPATH pointing at a
  # full app environment — children inherit it and -m imports resolve.
  appEnv = pkgs.python3.withPackages (ps: [ app ]);
  appWrapped = pkgs.symlinkJoin {
    name = "penguin-burner-wrapped";
    paths = [ app ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for f in $out/bin/*; do
        wrapProgram "$f" --prefix PYTHONPATH : "${appEnv}/${pkgs.python3.sitePackages}"
      done
    '';
  };
in
lib.mkIf config.meldesktop.desktop {
  environment.systemPackages = [ appWrapped ];

  systemd.units."penguin-burnerd.service" = {
    wantedBy = [ "multi-user.target" ];
    text = ''
      [Unit]
      Description=PenguinBurner privileged GPU tuning daemon

      [Service]
      Type=notify
      WatchdogSec=30
      Restart=on-failure
      RestartSec=2
      WorkingDirectory=/
      Environment=PENGUIN_BURNER_DAEMON_PROGRAM_FILE=${app}/${pkgs.python3.sitePackages}/penguin_burner.py
      Environment=PENGUIN_BURNER_DAEMON_ALLOWED_UID=${toString config.users.users.melody.uid}
      Environment=SUDO_USER=melody
      Environment=PENGUIN_BURNER_DAEMON_PYTHON=${scanPython}/bin/python3
      Environment=LD_LIBRARY_PATH=/run/opengl-driver/lib
      ExecStart=${app.passthru.daemon}/bin/penguin-burnerd --socket /run/penguin-burnerd.sock
    '';
  };
}
