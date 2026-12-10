# opencode — packages + the generated ~/.config/opencode/opencode.json.
#
# The whole generated config lives in ./hm-module.nix, shared verbatim with
# the tablet (Arch, standalone home-manager) and the WSL laptop host
# (hosts/mellaptop5/) — see that file's header. This file is only the
# desktop's NixOS side: the packages (./package.nix, built from upstream's
# flake) + the `opencode serve` user service.
#
#   settings.nix    — the config as a Nix value (agents, plugins, mcp, ...)
#   providers.nix   — providers except llama-swap (that's the opencode-llama
#                     plugin's job at runtime); strata + llama-server discovery
#   permissions.nix — global rules + the M2 agents
#   dcp.nix         — the generated ~/.config/opencode/dcp.jsonc (DCP plugin)
#   package.nix     — the CLI/desktop-app builds (shared with hosts/mellaptop5/)
#
# Same idea as services.llama-swap.settings: home-manager's programs.opencode
# serializes `settings` to opencode.json (a read-only symlink into the store)
# and, with validateFiles.config, checks it against the package's own v2
# config schema at build time, so a bad key fails `nixos-rebuild build`.
#
# Don't keep an opencode.jsonc next to it: OpenCode prefers it over
# opencode.json, and the generated file would silently lose.
#
# Secrets live in ${secrets} (outside git, chmod 600), one value per file
# with no trailing newline, referenced as {file:...} (see settings.nix):
#   home-assistant-token   HA long-lived access token
#   ha-mcp-url             full HA MCP webhook URL
# A missing file silently becomes "" (that MCP server then just fails to auth).
#
# Check what OpenCode actually loaded (the background service caches config,
# so use a private server):  opencode debug config --standalone
{
  lib,
  pkgs,
  inputs,
  ...
}:
let
  # Upstream's flake (flake.nix input `opencode`), not nixpkgs, which lags
  # several releases. Bump: change the tag in flake.nix, `nix flake update opencode`.
  opencodePkgs = inputs.opencode.packages.${pkgs.stdenv.hostPlatform.system};
  inherit
    (import ./package.nix {
      inherit opencodePkgs;
      system = pkgs.stdenv.hostPlatform.system;
    })
    opencode
    opencode-desktop
    ;
in
{
  imports = [ ./serve.nix ]; # `opencode serve` as a user service

  # The CLI is installed by hm-module.nix (programs.opencode, into melody's
  # profile) from m2.opencode.package; serve.nix runs that same package.
  environment.systemPackages = [ opencode-desktop ];

  home-manager.users.melody = {
    imports = [ ./hm-module.nix ];
    m2.opencode.package = opencode;
    # opencode-llama: live llama-swap provider (replaces the hand-written
    # llama-swap block in providers.nix on the desktop; tablet skips it by
    # leaving the option null). See modules/llm/opencode/llama-plugin.nix.
    m2.opencode.llamaPlugin = inputs.opencode-llama;
  };
}
