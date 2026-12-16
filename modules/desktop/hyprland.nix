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
in
{
  options.meldesktop.hyprland = {
    enable = lib.mkEnableOption "Hyprland as an extra SDDM session (alongside Plasma)";
  };

  config = lib.mkIf (config.meldesktop.desktop && cfg.enable) {
    programs.hyprland = {
      enable = true;
      xwayland.enable = true;
    };

    environment.systemPackages = with pkgs; [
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
    ];
  };
}
