# melody's home on the WSL laptop — the minimal counterpart of ../home/melody.nix
# (which is desktop-only: Plasma-era GUI stack, JetBrains, games...). The heavy
# lifting — generated ~/.config/opencode, git identity, M2 GitHub App auth —
# comes from the shared modules imported by ./configuration.nix; this file is
# the shell + a small CLI toolset.
{
  osConfig,
  config,
  pkgs,
  ...
}:
{
  home.username = "melody";
  home.homeDirectory = "/home/melody";

  # User packages. Keep this small — it's a laptop VM used for OpenCode +
  # development, not a daily desktop. Anything GUI belongs on the desktop.
  home.packages = with pkgs; [
    bat
    btop
    eza
    fd
    fzf
    just
    nodejs
    ripgrep
    rsync
    unzip

    # C toolchain for cargo builds. The rustup module only provides rustup —
    # rustc shells out to `cc` for every build script and for linking, and
    # without a linker every *-sys/build-script crate dies with
    # "linker `cc` not found". The desktop gets its `cc` from clang; here gcc
    # (the gcc and clang packages both symlink bin/cc, so never install both).
    gcc
    # openssl-sys/native-tls (seen in the same failed build) discover OpenSSL
    # via pkg-config; same pair the desktop ships in modules/programs/cli-tools.nix.
    pkg-config
    openssl.dev
    # openssl-sys's vendored fallback (and other *-sys crates) shell out to
    # make. Cheap insurance.
    gnumake

    # Nix language server + formatter. VS Code runs on Windows but its Nix IDE
    # extension's server spawns inside this WSL distro (remote extension host),
    # so nixd must be on the NixOS PATH here — "spawn nixd ENOENT" is the
    # symptom of it missing. nixfmt-tree also covers the extension's formatter
    # (set "nix.formatting.command": ["nixfmt-tree" "-q"] once in VS Code).
    nixd
    nixfmt-tree
  ];

  # pkg-config on NixOS does NOT search the profiles' merged lib/pkgconfig
  # (nix-shell/nix develop set this; a bare cargo build gets nothing). Without
  # it openssl-sys can't see openssl.dev and falls back to compiling OpenSSL
  # from source ("Command 'make' not found"). This makes it link the system
  # OpenSSL instead.
  home.sessionVariables.PKG_CONFIG_PATH = "/run/current-system/sw/lib/pkgconfig:${config.home.homeDirectory}/.nix-profile/lib/pkgconfig";

  programs.home-manager.enable = true;
  programs.git = {
    enable = true;
    settings.user = (builtins.head osConfig.programs.git.config).user; # one identity, defined in modules/programs/git.nix
  };
  programs.gh = {
    enable = true;
    # gitCredentialHelper would own credential."https://github.com".helper;
    # m2-git-app.nix replaces it with the M2-app-first chain and calls
    # `gh auth git-credential` itself as the fallback.
    gitCredentialHelper.enable = false;
  };
  programs.bash = {
    enable = true;
    historySize = 100000000;
  };

  # The OpenCode Windows desktop's WSL connector detects the CLI in exactly
  # one place: `$HOME/.opencode/bin/opencode` (discoverScript in
  # packages/gui-plugins/src/wsl/remote-cli.ts — no PATH lookup). So expose the
  # Nix-built binary there as a symlink: the store path is world-executable, the
  # -x test follows the link, and `--version` answers. (The connector also
  # compares the version against its own bundled CLI; if it ever refuses, bump
  # the root flake's opencode tag to match the desktop app.)
  home.file.".opencode/bin/opencode" = {
    source = "${config.programs.opencode.package}/bin/opencode";
    force = true;
  };

  # Same SSH behaviour as the desktop (home/melody.nix)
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

  # Home-manager version
  home.stateVersion = "26.11";
}
