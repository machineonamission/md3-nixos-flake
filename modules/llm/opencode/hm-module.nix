# hm-module.nix — the OpenCode home-manager module, SHARED by every machine:
#
#   * desktop (MelDesktop3, NixOS): imported via home-manager.users.melody.imports
#     from ./default.nix (flavor `desktop`, the default -> output byte-identical
#     to what the old inline block generated).
#   * tablet (Arch, standalone home-manager): the tablet flake takes this repo
#     as an input and imports this file. Flavor `tablet` drops the references
#     and plugins that only exist on the desktop.
#
# Everything in ~/.config/opencode that matters is generated here:
#   opencode.json  — programs.opencode.settings, schema-validated at build time
#   dcp.jsonc      — plain toJSON of ./dcp.nix
# Both end up as read-only symlinks into the store. Changing the config means
# editing Nix and rebuilding (`nixos-rebuild` / `home-manager switch`) — that
# is the whole point: the tablet cannot drift, because it builds the same file
# from the same source. Host-local extras (references, local plugins) are the
# ONLY things that may differ, via `m2.opencode.host`.
#
# Secrets are NOT generated: they stay in ~/.config/opencode/secrets/<name>
# (chmod 600, outside git) and are referenced as {file:...} in settings.nix.
# Each machine needs its own copy of them.
#
#   AGENTS.md, M2-GIT-GITHUB.md — from ./global/ (global instructions for M²)
#   README.md      — says all of the above, for anyone looking in the dir
# (Until 2026-11-29 AGENTS.md / M2-GIT-GITHUB.md were hand-edited in the private
# machineonamission/opencode repo cloned at ~/.config/opencode; that repo is retired.)
{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.m2.opencode;
  home = config.home.homeDirectory;
  secrets = "${home}/.config/opencode/secrets";
  catalog = import ../models { inherit lib; };
  llamaPlugin = cfg.llamaPlugin;
  # llama-claw built from the input source (desktop); null on the tablet, so
  # the npm closure is never fetched there. Layout: see ./llama-claw.nix.
  llamaClawPkg =
    if llamaPlugin != null then pkgs.callPackage ./llama-claw.nix { src = llamaPlugin; } else null;
  llamaClaw = if llamaPlugin != null then "${llamaClawPkg}/lib/node_modules/llama-claw" else null;
in
{
  options.m2.opencode = {
    host = lib.mkOption {
      type = lib.types.enum [
        "desktop"
        "tablet"
      ];
      default = "desktop";
      description = ''
        Which machine flavor of the shared OpenCode config to generate.
        `desktop` includes the desktop-only references (nixos-config,
        llama-gui-presets) and local plugins; `tablet` leaves them out.
      '';
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.opencode;
      defaultText = lib.literalExpression "pkgs.opencode";
      description = ''
        The opencode CLI. The desktop sets this to upstream's flake build
        (./default.nix); the tablet keeps nixpkgs' unless it overrides it.
      '';
    };
    llamaPlugin = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression "inputs.llama-claw";
      description = ''
        Path to the llama-claw source (github:machineonamission/llama-claw,
        flake input with flake=false). When set, llama-claw is built into the
        store (./llama-claw.nix) and its plugin registers the llama-swap
        provider itself (live discovery from the server, catalog patched from
        ./llama-plugin.nix, audio-aware request routing through its own
        language package), the hand-written llama-swap provider in
        providers.nix is omitted, and the `listen` audio MCP server is added.
        null keeps the hand-written provider (tablet).
      '';
    };
  };

  config = {
    programs.opencode = {
      enable = true;
      package = cfg.package;
      validateFiles.config = true;
      settings = import ./settings.nix {
        inherit
          lib
          catalog
          home
          secrets
          llamaClaw
          ;
        # runtime for the `listen` audio MCP server; never forced on the
        # tablet, where llamaClaw is null and settings.nix omits the server
        # (lazy: bun/ffmpeg are only referenced inside the optionalAttrs).
        bun = pkgs.bun;
        ffmpeg = pkgs.ffmpeg;
        flavor = cfg.host;
        inherit (cfg.package) version;
      };
    };

    # Never feed CLAUDE.md to OpenCode: without this it reads CLAUDE.md wherever a dir has
    # no AGENTS.md, and ~/.claude/CLAUDE.md if the global AGENTS.md is missing
    # (InstructionDiscovery `claude`, packages/cli/src/server-process.ts). CLAUDE.md is
    # the long Claude Code doc; AGENTS.md is the slim one for local models.
    # Only the prompt part: Claude Code skills (~/.claude/skills) stay available.
    # sessionVariables: shells; systemd.user.sessionVariables: user units (serve.nix)
    # and the graphical session (desktop app).
    home.sessionVariables.OPENCODE_DISABLE_CLAUDE_CODE_PROMPT = "1";
    systemd.user.sessionVariables.OPENCODE_DISABLE_CLAUDE_CODE_PROMPT = "1";

    # The instruction files, generated too (they used to be hand-edited in the private
    # machineonamission/opencode repo cloned here). Edit them in ./global/ and rebuild.
    # The source is not named AGENTS.md, so OpenCode doesn't load it as a nearby
    # instruction file when a session works inside this repo. force: replaces the
    # old real files from the git clone.
    xdg.configFile."opencode/AGENTS.md" = {
      force = true;
      source = ./global/AGENTS.global.md;
    };
    xdg.configFile."opencode/M2-GIT-GITHUB.md" = {
      force = true;
      source = ./global/M2-GIT-GITHUB.md;
    };
    xdg.configFile."opencode/README.md" = {
      force = true;
      text = ''
        # ~/.config/opencode is GENERATED by Nix

        Everything that configures OpenCode here is a read-only symlink into the
        Nix store, built by the shared home-manager module in
        machineonamission/nixos-v4 (~/Projects/NIXOS on the desktop):
        modules/llm/opencode/hm-module.nix.

        - opencode.json  <- modules/llm/opencode/settings.nix (+ providers, permissions)
        - dcp.jsonc      <- modules/llm/opencode/dcp.nix
        - AGENTS.md      <- modules/llm/opencode/global/AGENTS.global.md
        - M2-GIT-GITHUB.md <- modules/llm/opencode/global/M2-GIT-GITHUB.md
        - this README    <- hm-module.nix

        To change any of them: edit the Nix source, then `nixos-rebuild` (desktop)
        or `home-manager switch` (tablet, after `nix flake update nixos-v4`).
        Never create opencode.jsonc here: it loads on top of opencode.json and wins.

        NOT generated (local state, never in git): secrets/ (tokens, referenced
        as {file:...}), memory/, .backups/, plugin state files.
      '';
    };

    # DCP plugin config. force: replaces any old hand-written dcp.jsonc.
    xdg.configFile."opencode/dcp.jsonc" = {
      force = true;
      text = builtins.toJSON (import ./dcp.nix { inherit lib catalog; });
    };
  };
}
