# PenguinBurner: NVIDIA GPU undervolt/OC GUI (desktop modes only) + its root
# daemon (package.nix), which runs in ALL modes including headless. Upstream
# installs the daemon into a mutable /var/opt/penguin-burner tree via a
# sudo/polkit helper; here NixOS ships the same service declaratively instead,
# and the GUI then detects a live daemon whose registration matches this unit
# and never asks for elevated privileges.
#
# Why the daemon is not desktop-gated: burnerd replays the saved boot profile
# (/var/lib/penguin-burner/boot-runtime.json, written by the GUI whenever
# "Apply on startup" persisted the applied preset) at its own start via
# start_autostart_if_configured() — no GUI, no client, no login needed. So in
# headless the selected GPU tuner preset is still applied at boot, exactly as
# in the desktop modes. The state dir lives outside the specialisations, so
# one boot profile applies to every boot mode; the daemon creates it itself.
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
{
  # GUI is desktop-only; the daemon below runs in every mode (see header).
  environment.systemPackages = lib.mkIf config.meldesktop.desktop [ appWrapped ];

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
      # vulkan-loader: the glvnd dispatch libvulkan.so.1 is NOT in
      # /run/opengl-driver/lib (that dir only has the vendor driver libs +
      # ICD jsons) and Q2RTX's ldd preflight needs it; ICD discovery works
      # because nixpkgs' loader scans /run/opengl-driver/share/vulkan/icd.d
      # (nvidia_icd.json lives there).
      Environment=LD_LIBRARY_PATH=${pkgs.vulkan-loader}/lib:/run/opengl-driver/lib
      # NixOS's DefaultEnvironment PATH for services is a curated admin-tools
      # list WITHOUT /run/current-system/sw/bin or ps — and the daemon hands its
      # env to the de-rooted Auto-UV scan child, which shells out to `ps`
      # (stability/q2rtx/process_harness.py) to reap stray Q2RTX processes.
      Environment=PATH=${
        pkgs.lib.makeBinPath [
          pkgs.procps
          pkgs.coreutils
        ]
      }:/run/current-system/sw/bin
      ExecStart=${app.passthru.daemon}/bin/penguin-burnerd --socket /run/penguin-burnerd.sock
    '';
  };
}
