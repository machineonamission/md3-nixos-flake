{ osConfig, pkgs, ... }:
{
  home.username = "melody";
  home.homeDirectory = "/home/melody";

  # User packages. Anything already in environment.systemPackages
  # (modules/programs/cli-tools.nix etc.) is deliberately not repeated here.
  home.packages = with pkgs; [
    # Dev tools
    android-studio
    arduino-ide
    blockbench
    bs-manager
    bun
    burpsuite
    butane
    cmake
    # Note: cargo, clippy, rustfmt are managed by rustup toolchain — don't list separately (causes path conflicts)
    clang
    clang-tools
    cloc
    dotnet-sdk
    equibop
    ffmpeg
    # fnm removed 2026-11-08: fnm 1.39.0 fails to build in nixpkgs — its zstd
    # dependency needs pkg-config, which the derivation doesn't declare as a
    # nativeBuildInput (genuine nixpkgs bug). Redundant with `nodejs` anyway.
    # Re-add only if you specifically want fnm; override may still need the
    # vendored zstd feature to actually build.
    # fnm.overrideAttrs (a: { nativeBuildInputs = a.nativeBuildInputs ++ [ pkgs.pkg-config pkgs.zstd ]; })
    # Note: gdb conflicts with cuda-merged (CUDA includes gdb syscalls)
    keepassxc
    ninja
    nodejs
    #    obs-studio
    obsidian
    podman
    podman-desktop
    powershell
    prismlauncher
    # Note: clippy, cargo-fmt are managed by rustup toolchain — don't list separately (causes path conflicts)
    shotcut
    sqlite
    telegram-desktop
    teams-for-linux
    thunderbird
    uv

    # Browsers
    chromium
    google-chrome
    microsoft-edge

    # Creative / Design
    fontforge
    inkscape
    krita
    libreoffice
    xournalpp

    # KDE Apps
    kdePackages.kdenlive
    haruna
    kdePackages.kolourpaint
    kdePackages.kamoso
    kdePackages.kclock
    kdePackages.marknote
    krename
    kdePackages.filelight
    kdePackages.kio-admin
    posy-cursors
    flameshot

    # Wine / Compatibility
    wineWow64Packages.stable
    winetricks
    bottles
    freerdp
    virt-manager

    # HPLIP
    hplip
    # Live keybinding cheat sheet for the running Hyprland session (jq + hyprctl at runtime).
    (writeShellScriptBin "hyprkeys" (builtins.readFile ./files/hyprkeys))

    # JetBrains IDEs
    clion
    #goland
    #phpstorm
    pycharm
    rider
    rust-rover
    webstorm

    # Games / Entertainment
    discord
    zapzap
    lutris

    # Utilities
    qdirstat
    just
    rclone
    vulkan-loader
    vulkan-headers
    vulkan-tools

    nixfmt-tree

    vscode
    zed-editor

    # Backup for weird dev stuff that needs the FHS sandbox (native ext binaries).
    # Renamed so its desktop entry + URL-handler scheme don't collide with `vscode`.
    /*
      (vscode-fhs.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          # $out/share is a symlink into the read-only store, so replace it with a
          # writable copy before renaming the fhs desktop entries. This avoids
          # colliding with the primary `vscode` package, which shares
          # executableName="code" and the x-scheme-handler/vscode URL scheme.
          if [ -L "$out/share" ]; then
            __fhs_share=$(readlink "$out/share")
            rm -f "$out/share"
            cp -aL "$__fhs_share" "$out/share"
          fi

          if [ -e "$out/share/applications/code.desktop" ]; then
            mv "$out/share/applications/code.desktop" "$out/share/applications/code-fhs.desktop"
            sed -i 's#^Name=Visual Studio Code$#Name=Visual Studio Code (FHS)#' "$out/share/applications/code-fhs.desktop"
          fi
          if [ -e "$out/share/applications/code-url-handler.desktop" ]; then
            mv "$out/share/applications/code-url-handler.desktop" "$out/share/applications/code-fhs-url-handler.desktop"
            sed -i \
              -e 's#^MimeType=x-scheme-handler/vscode$#MimeType=x-scheme-handler/vscode-fhs#' \
              -e 's#^Name=Visual Studio Code - URL Handler$#Name=Visual Studio Code (FHS) - URL Handler#' \
              "$out/share/applications/code-fhs-url-handler.desktop"
          fi
        '';
      }))
    */

    python314Packages.huggingface-hub

    systemdgenie
    godot
    kdePackages.kjournald

    shellcheck

    # flatpak tooling (artemis lmao)
    flatpak
    flatpak-builder
    flatpak-xdg-utils
    yq

    # nix tooling
    nixd
    nil
    statix
    alejandra

    kdePackages.kfind

    pnpm

    qbittorrent

    blender

    eden

    antigravity-ide
    claude-code
    wakatime-cli
    filezilla
    lftp

    pay-respects # thefuck replacement (thefuck removed from nixpkgs)
    btop-cuda
    bambu-studio
    freecad

  ];

  programs.home-manager.enable = true;
  programs.direnv.enable = true;
  programs.bash = {
    enable = true;
    historySize = 100000000;
    # thefuck is gone from nixpkgs; pay-respects is its maintained replacement
    shellAliases.fuck = "pay-respects";
  };
  # git/gh deliberately NOT managed here (no programs.git, no programs.gh):
  # identity + credential helper live in /etc/gitconfig
  # (modules/programs/git/git.nix) and gh is systemwide
  # (modules/programs/gh.nix). A Nix-managed ~/.gitconfig or ~/.config/gh
  # is a read-only store symlink and breaks `gh auth login/refresh`.

  # SSH config (raw file — avoids conflict with NixOS programs.ssh module)
  # Dark mode everywhere: GTK3/4 (Adwaita is built-in and does dark right;
  # libadwaita apps like hyprmod follow the color-scheme), gsettings for
  # portal/Firefox, and Qt picks up BreezeDark via kdeglobals.
  gtk = {
    enable = true;
    theme.name = "Adwaita";
    colorScheme = "dark";
    iconTheme = {
      name = "breeze-dark";
      package = pkgs.kdePackages.breeze-icons;
    };
    # gtk2 is dead upstream (and marked broken on 27.05) — don't own
    # ~/.gtkrc-2.0, leave the file Plasma left behind alone.
    gtk2.enable = false;
    # kde-gtk-config used to write these files; mirror the two settings that
    # still matter under Wayland into HM's copies so nothing regresses.
    gtk3.extraConfig = {
      gtk-cursor-theme-name = "Posy_Cursor";
      gtk-cursor-theme-size = 32;
      gtk-font-name = "Atkinson Hyperlegible Next,  10";
    };
    gtk4.extraConfig = {
      gtk-cursor-theme-name = "Posy_Cursor";
      gtk-cursor-theme-size = 32;
      gtk-font-name = "Atkinson Hyperlegible Next,  10";
    };
  };

  # kde-gtk-config (Plasma) created these files before HM did, so the
  # activation aborts with "would be clobbered" unless HM owns them by force.
  xdg.configFile."gtk-3.0/settings.ini".force = true;
  xdg.configFile."gtk-4.0/settings.ini".force = true;

  home.file.".ssh/config".text = ''
    Host *
      ForwardAgent no
      AddKeysToAgent yes
      Compression no
      ServerAliveInterval 0
      ServerAliveCountMax 3
      HashKnownHosts no
      ControlMaster auto
      ControlPath ~/.ssh/master-%r@%n:%p
  '';

  # # rclone + SLU OneDrive WebDAV mount
  # home.file."config/rclone/rclone.conf".text = ''
  #   [slu-onedrive]
  #   type = webdav
  #   url = https://slu-my.sharepoint.com/personal/melody_neimeyer_slu_edu/Documents
  #   vendor = sharepoint
  #   user = melody.neimeyer@slu.edu
  #   pass = ENC:PLACEHOLDER_FILL_WITH_RCLONE_CONFIG_OUTPUT
  # '';

  # systemd.user.services.rclone-slu-onedrive = {
  #   Unit.Description = "SLU OneDrive WebDAV mount via rclone";
  #   Install.WantedBy = [ "default.target" ];
  #   Service.Type = "notify";
  #   Service.ExecStart = "${pkgs.rclone}/bin/rclone mount slu-onedrive:/ /home/melody/slu-onedrive --vfs-cache-mode full --vfs-cache-max-size 1G --vfs-cache-max-age 1h --log-level INFO --log-file /tmp/rclone-slu.log";
  #   Service.Restart = "on-failure";
  #   Service.RestartSec = 5;
  # };

  #  services.home-manager.autoUpgrade.enable = true;
  fonts.fontconfig.enable = true;

  # Home-manager version
  home.stateVersion = "26.05";
}
