# NixOS on the Windows laptop (WSL2). Host entry point, sibling of the root
# configuration.nix — but built from ./wsl (see ./flake.nix for why) and
# deliberately minimal: no desktop, no NVIDIA, no llama-swap. The GPU models
# come from the desktop over the LAN (providers.nix points llama-swap at
# 192.168.0.3).
#
# The generated hardware-configuration.nix (nixos-generate-config) is NOT
# used: under WSL the root fs is mounted by Windows before init, there is no
# bootloader, and the "swap" partition is Windows-managed. nixos-wsl handles
# all of it.
{
  pkgs,
  m2-config,
  opencodePkgs,
  ...
}:
{
  imports = [
    # shared with the desktop host, unchanged
    (m2-config + "/modules/programs/git.nix") # /etc/gitconfig (Melody) + git-m2.conf (M²)
    (m2-config + "/modules/system/locale.nix") # timezone + locale
    ../modules/programs/rustup
  ];

  # NixOS-WSL: systemd activation shim, /etc/wsl.conf generation, WSL interop
  # (run .exe files from here), hostname/network plumbing.
  wsl.enable = true;
  # [user] default in /etc/wsl.conf — written on activation, applied after a
  # `wsl --shutdown` from Windows (see README.md).
  wsl.defaultUser = "melody";

  networking.hostName = "MelLaptop5";

  users.users.melody = {
    isNormalUser = true;
    description = "Melody";
    extraGroups = [ "wheel" ];
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "melody"
    ];
    auto-optimise-store = true;
  };

  # opencode-local-memory embeds onnxruntime-node (a prebuilt glibc .so that
  # dlopens libstdc++, which NixOS has nowhere the default loader looks). On
  # the desktop that's solved by LD_LIBRARY_PATH on the `opencode serve
  # --service` unit (modules/llm/opencode/serve.nix); here the CLI auto-starts
  # its own background service from whatever shell invoked it, so use nix-ld
  # (system-wide, covers every spawn path) with the one lib it needs.
  programs.nix-ld = {
    enable = true;
    libraries = [ pkgs.stdenv.cc.cc.lib ];
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    users.melody.imports = [
      ./home.nix
      # the shared generated ~/.config/opencode (desktop / tablet / wsl — same
      # source, host picked below; llamaPlugin stays null so the hand-written
      # llama-swap provider in providers.nix points at the desktop on the LAN)
      (m2-config + "/modules/llm/opencode/hm-module.nix")
      # m2gh + git-credential-m2app (M2 GitHub App push auth, M2_AGENT-gated;
      # the wrapped opencode package below is what sets M2_AGENT=1)
      (m2-config + "/home/m2-git-app.nix")
    ];
  };

  home-manager.users.melody.m2.opencode = {
    host = "wsl";
    # Same build as the desktop's: upstream flake + the M2 git-identity wrapper
    # (modules/llm/opencode/package.nix). Only the CLI; nothing forces the
    # desktop-app attr, so it is never built here.
    package =
      (import (m2-config + "/modules/llm/opencode/package.nix") { inherit opencodePkgs; }).opencode;
  };

  # Do NOT bump this on upgrades; it pins stateful defaults to the install release.
  system.stateVersion = "26.11";
}
