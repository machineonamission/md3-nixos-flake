# Every module is imported in every boot mode; mode-specific ones gate
# themselves on config.meldesktop.mode / .desktop / .llm (modes/specialisations.nix).
# "(desktop)" = normal + saver + igpu only, "(headless)" = headless only.
{
  imports = [
    # boot modes: normal / saver / igpu / headless
    ./modes/specialisations.nix # meldesktop.mode option + the specialisations
    ./modes/mode-command.nix # the `mode` show/switch command
    ./modes/saver.nix # (saver) whole session off the dGPU, KWin exempt
    ./modes/igpu.nix # (igpu) whole desktop incl. KWin on the iGPU
    ./modes/dgpu-no-display.nix # (igpu + headless) dGPU display off: nvidia_drm blacklist + firmware fb unbind
    ./modes/headless.nix # (headless) TTY on the iGPU, NVIDIA for CUDA without Xorg

    # core OS
    ./system/nix.nix # nix daemon, substituters, nixpkgs.config
    ./system/secrets.nix # agenix (system side; user side: ./system/hm-secrets.nix via HM)
    ./system/boot.nix # systemd-boot, kernel, sensor modules
    ./system/memory.nix # zram swap, reclaim sysctls, desktop memory protection
    ./system/users.nix
    ./system/locale.nix # timezone, locale
    ./system/fonts.nix
    ./system/networking.nix # hostname, networkmanager, firewall, ssh, warp
    ./system/avahi.nix # mDNS: <hostname>.local publishing + .local resolution
    ./system/audio.nix # pipewire
    ./system/hass-agent.nix # go-hass-agent: hwmon/GPU temps + power -> Home Assistant
    ./system/vm.nix # podman/docker/any other virtual stuff ig i couldnt find a place to put this
    ./system/nh.nix # nixos cli helper

    # hardware + peripherals
    ./hardware/nvidia.nix # dGPU driver, container toolkit
    ./hardware/igpu.nix # Intel iGPU, meldesktop.igpuEnv, run-on-igpu
    ./hardware/firmware.nix # firmware, microcode, fwupd
    ./hardware/storage.nix # ntfs, fuse, partition manager
    ./hardware/disks.nix # smartd, btrfs tools, (later) HDD + scratch mounts
    ./hardware/bluetooth.nix
    ./hardware/printing.nix
    ./hardware/openrgb.nix
    ./hardware/jabra.nix # Jabra Speak 410: udev write access for HID control
    ./hardware/vr.nix # wivrn (Quest 3)
    ./hardware/face-unlock.nix # howdy

    # graphical desktop (desktop)
    ./desktop/plasma.nix # sddm + theme, plasma 6, xorg, kwallet
    ./desktop/flatpak.nix # flatpak + portals
    ./desktop/hyprland.nix # (desktop) optional Hyprland SDDM session (meldesktop.hyprland.enable)
    ./desktop/themes.nix # dconf/gsettings backend (dark mode; see home/melody.nix gtk)
    ./desktop/remote-desktop.nix # xrdp

    # software
    ./programs/cli-tools.nix
    ./programs/git/git.nix # system git identity + gh-as-credential-helper
    ./programs/gh.nix # systemwide gh (no HM programs.gh: ~/.config/gh must stay writable)
    ./programs/apps.nix # firefox, steam, kdeconnect, onedrive
    # ./programs/claude-desktop # (desktop) official Claude Desktop .deb, repackaged
    ./programs/penguin-burner # (desktop) NVIDIA undervolt GUI + root daemon unit (package.nix)
    ./programs/affinity.nix # (desktop) Affinity by Canva under Wine (a wine-apps app)

    # running non-Nix software
    ./compat/portable.nix # nix-ld library set + run-portable wrapper
    ./compat/appimage.nix # appimage binfmt, appimage-run, bubblewrap
    ./compat/usr-share-mounts.nix # /usr/share/{fonts,icons,themes} for flatpak
    ./compat/wine-apps # Windows apps: one mutable Wine prefix each, launcher, MSIX updates, ntsync

    # local LLMs (models/ is plain data, not a module)
    ./llm/llama-swap # (saver + headless) llama-swap serving llm/models
    ./llm/opencode # opencode packages + generated config; serve.nix (headless)

    ./programs/rustup

  ];
}
