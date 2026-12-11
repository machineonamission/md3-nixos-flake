# `opencode serve --service` as a user unit, started with melody's session
# (every mode; headless autologins on the TTY).
#
# Service config is DECLARATIVE (it used to be runtime `opencode service set`
# state, which only survived on one machine): an ExecStartPre script re-applies
# hostname/port/password from Nix + agenix on every start, and the unit then
# execs `opencode serve --service`, which reads that state (packages/cli/src/
# server-process.ts: service mode uses the persisted password, NOT
# OPENCODE_SERVER_PASSWORD — which is why this isn't HM's programs.opencode.web
# unit: web.enable runs plain `opencode serve` + env password, and the desktop
# app would never find it via the channel registration file).
#
# hostname 0.0.0.0 + port 4096: opencode.melhome.me (Nginx Proxy Manager on
# MelServer3) forwards here. The password (agenix: opencode-server-password,
# {file:...} never in the store) gates it: NPM proxies plain TCP, so without
# the password anyone holding the URL would own a shell.
#
# Desktop <-> service registration mismatch (2.4.3, 2026-11-30): the flake's CLI
# is built with OPENCODE_CHANNEL=prod (nix/opencode.nix) and registers itself in
# ~/.local/state/opencode/service-prod.json, but the packaged desktop looks up
# the default service.json (it only uses a channel file for `local`). It then
# sees no service, spawns `serve --service` contenders that exit at once (one is
# already running) and dies with "Timed out waiting for the background service
# to start". service.json -> service-prod.json makes the desktop find, probe and
# reuse this unit. Drop it once upstream fixes the lookup.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.m2.opencode.serve;
  opencode = config.home-manager.users.melody.programs.opencode.package;

  # Runs before serve: `opencode service set` writes ~/.local/state/opencode/
  # service-<channel>.json; serve --service reads it at boot.
  provision = pkgs.writeShellScript "opencode-service-provision" ''
    set -eu
    oc="${opencode}/bin/opencode"
    $oc service set hostname ${cfg.hostname}
    $oc service set port 4096
    $oc service set password "$(cat "$HOME/.config/opencode/secrets/opencode-server-password")"
  '';
in
{
  options.m2.opencode.serve.hostname = lib.mkOption {
    type = lib.types.str;
    default = "0.0.0.0";
    description = ''
      Address the opencode background service binds to. The desktop keeps
      0.0.0.0 (opencode.melhome.me proxies to it); hosts where 0.0.0.0 would
      leak the service onto the LAN (the WSL laptop runs WSL mirrored
      networking, which shares the Windows host's interfaces) override it to
      "127.0.0.1".
    '';
  };

  config = {
    home-manager.users.melody.systemd.user.tmpfiles.rules = [
      "L+ %S/opencode/service.json - - - - service-prod.json"
    ];

    home-manager.users.melody.systemd.user.services.opencode = {
      Unit.Description = "opencode server";
      Service = {
        WorkingDirectory = "%h";
        ExecStartPre = provision;
        ExecStart = "${opencode}/bin/opencode serve --service";
        Restart = "on-failure";
        # opencode-local-memory embeds with @huggingface/transformers + onnxruntime-node
        # (CPU-only, never touches llama-swap/VRAM): a prebuilt glibc .so that dlopens
        # libstdc++.so.6, which NixOS has nowhere the default loader looks. Plugins run
        # in this process, so the unit's env is what they load libraries with.
        Environment = [ "LD_LIBRARY_PATH=${pkgs.stdenv.cc.cc.lib}/lib" ];
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
