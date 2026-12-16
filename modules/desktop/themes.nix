# dconf/gsettings backend — needed by home-manager's `gsettings` module so
# GTK/Qt apps pick up the dark color-scheme (and the color-scheme portal).
{
  programs.dconf.enable = true;
}
