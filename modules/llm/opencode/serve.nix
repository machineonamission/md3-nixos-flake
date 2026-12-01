# `opencode serve --service` as a user unit, started with melody's session (every mode; headless autologins on the TTY).
# Host/port/CORS/password come from opencode's own service config (`opencode service get` / `set`), not from here.
#
# Desktop <-> service registration mismatch (2.4.3, 2026-11-30): the flake's CLI is built
# with OPENCODE_CHANNEL=prod (nix/opencode.nix) and registers itself in
# ~/.local/state/opencode/service-prod.json, but the packaged desktop looks up the default
# service.json (it only uses a channel file for `local`). It then sees no service, spawns
# `serve --service` contenders that exit at once (one is already running) and dies with
# "Timed out waiting for the background service to start". service.json -> service-prod.json
# makes the desktop find, probe and reuse this unit. Drop it once upstream fixes the lookup.
{ config, pkgs, ... }:
{
  home-manager.users.melody.systemd.user.tmpfiles.rules = [
    "L+ %S/opencode/service.json - - - - service-prod.json"
  ];

  home-manager.users.melody.systemd.user.services.opencode = {
    Unit.Description = "opencode server";
    Service = {
      WorkingDirectory = "%h";
      ExecStart = "${config.home-manager.users.melody.programs.opencode.package}/bin/opencode serve --service";
      Restart = "on-failure";
      # opencode-local-memory embeds with @huggingface/transformers + onnxruntime-node
      # (CPU-only, never touches llama-swap/VRAM): a prebuilt glibc .so that dlopens
      # libstdc++.so.6, which NixOS has nowhere the default loader looks. Plugins run
      # in this process, so the unit's env is what they load libraries with.
      Environment = [ "LD_LIBRARY_PATH=${pkgs.stdenv.cc.cc.lib}/lib" ];
    };
    Install.WantedBy = [ "default.target" ];
  };
}
