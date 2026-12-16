# Optional Hyprland session (desktop modes only).
#
# Flip `meldesktop.hyprland.enable` in the host config to install Hyprland as an
# EXTRA SDDM session — Plasma stays installed and is still `defaultSession`, so
# switching is just: log out → session dropdown → Hyprland. No rebuild per swap;
# the boolean only controls whether the session exists at all.
#
# This module only makes the compositor + a minimal session available.
# ~/.config/hypr/hyprland.conf is user config (not generated here).
#
# Portal bits already exist: desktop/flatpak.nix enables xdg.portal and puts
# xdg-desktop-portal-kde on systemPackages in every mode, so screenshare /
# file pickers / KWallet work in Hyprland through the KDE portals unchanged.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.meldesktop.hyprland;
  inherit (config.meldesktop) mode igpuEnv;
  hyprlandPkg = pkgs.hyprland;

  # --- saver-mode GPU carve-out (see modes/saver.nix) ----------------------
  # saver forces every session app's GL/Vulkan onto the iGPU via
  # environment.sessionVariables — which pam_env injects into ALL sessions,
  # including this one, right up into the compositor itself. That is wrong
  # for the compositor: Hyprland drives the monitors, which hang off the
  # NVIDIA card, so it must keep NVIDIA's EGL (same reason KWin gets an
  # UnsetEnvironment drop-in). KWin is a systemd user service so it can be
  # fixed with a unit override; the Hyprland session is started straight from
  # sddm-helper (a C++ `start-hyprland` watchdog, no shell to hook), so we
  # carve it out at the SDDM session Exec: the desktop file below launches a
  # wrapper that strips the iGPU env before exec'ing the real thing.
  compositorWrapper = pkgs.writeShellScriptBin "hyprland-saver-compositor" ''
    # The Hyprland process itself must render on the dGPU (it scans out the
    # NVIDIA-wired monitors); everything it forks re-acquires the iGPU env
    # via `hypr-sess` (below), which is what the lua autostart uses.
    unset ${lib.concatStringsSep " " (lib.attrNames igpuEnv)}
    exec ${hyprlandPkg}/bin/start-hyprland "$@"
  '';
  saverSessionPackage = pkgs.symlinkJoin {
    name = "hyprland-saver-session";
    paths = [ hyprlandPkg ];
    nativeBuildInputs = [ pkgs.makeWrapper ]; # for `substitute`
    postBuild = ''
      rm $out/share/wayland-sessions/hyprland.desktop
      substitute ${hyprlandPkg}/share/wayland-sessions/hyprland.desktop \
        $out/share/wayland-sessions/hyprland.desktop \
        --replace-fail "Exec=${hyprlandPkg}/bin/start-hyprland" \
                       "Exec=${compositorWrapper}/bin/hyprland-saver-compositor"
    '';
    # the wayland module's apply hook probes pkg.override's functionArgs;
    # a symlinkJoin has none, and "not overridable" is exactly right here
    # (xwayland ships with the default build).
    passthru = {
      override = _args: hyprlandPkg;
      inherit (hyprlandPkg) version pname;
    };
  };

  # Hyprland forks all its children (autostart, binds, hyprlauncher's daemon)
  # from ITS OWN stripped environment, so they'd land back on the dGPU.
  # `hypr-sess waybar` re-exports the iGPU env for the wrapped command.
  # It's a plain `exec` in the other modes (saver is the only one that
  # strips anything), so the lua config can reference it in every mode.
  hyprSess = pkgs.writeShellScriptBin "hypr-sess" (
    lib.optionalString (mode == "saver") (
      lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") igpuEnv)
    )
    + ''
      exec "$@"
    ''
  );
in
{
  options.meldesktop.hyprland = {
    enable = lib.mkEnableOption "Hyprland as an extra SDDM session (alongside Plasma)";
  };

  config = lib.mkIf (config.meldesktop.desktop && cfg.enable) {
    programs.hyprland = {
      enable = true;
      xwayland.enable = true;
      package = lib.mkIf (mode == "saver") saverSessionPackage;
    };

    environment.systemPackages = [
      hyprSess
    ]
    ++ (with pkgs; [
      # session bits Hyprland needs that Plasma normally provides
      mako # notification daemon (Plasma's isn't running under Hyprland)
      hyprlauncher # launcher (Super+R); daemonised for instant open
      wofi # used only as --dmenu picker for cliphist (Super+Shift+V)
      hyprpaper # wallpaper daemon (separate pkg, does NOT ship with hyprland)
      hyprshot # screenshots (grim/slurp wrapper: region/window/screen)
      flameshot # ShareX-style: freeze screen, draw arrows/boxes/blur/text ON it (via portal)
      swappy # fallback annotator: `slurp | grim -g - - | swappy -f -`
      waybar # status bar; config: ~/.config/waybar
      hyprmod # GUI settings app (GTK4/libadwaita); supports Lua configs
      kdePackages.polkit-kde-agent-1 # polkit auth agent (autostarted from lua)
      wl-clipboard # wl-copy / wl-paste
      cliphist # clipboard history daemon (autostarted from lua)
      # a terminal is konsole (from Plasma)
      hyprcursor
      hyprshot
    ]);
  };
}
