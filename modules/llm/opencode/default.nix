# opencode — packages + the generated ~/.config/opencode/opencode.json.
#
# The whole generated config lives in ./hm-module.nix, shared verbatim with
# the tablet (Arch, standalone home-manager) — see that file's header. This
# file is only the desktop's NixOS side: the packages (from upstream's flake)
# + the `opencode serve` user service.
#
#   settings.nix    — the config as a Nix value (agents, plugins, mcp, ...)
#   providers.nix   — providers; llama-swap models generated from modules/llm/models
#   permissions.nix — global rules + the M2 agents
#   dcp.nix         — the generated ~/.config/opencode/dcp.jsonc (DCP plugin)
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

  # Workaround 1: upstream's node_modules FOD hash (nix/hashes.json) is wrong for
  # what Bun actually fetches (anomalyco/opencode#59882), so pin the real one.
  # On a tag bump the build fails with "hash mismatch ... got: sha256-..." —
  # paste that here (or set it back to upstream's if they fixed it).
  node_modules = opencodePkgs.opencode.node_modules.override {
    hash = "sha256-a/ywqCM2zDe9l/otOtD+sap5uxYa3DjOotpPiZeEXp4=";
  };

  # Workaround 2: upstream doesn't ship the config JSON schema, which
  # home-manager's programs.opencode.validateFiles.config needs as
  # passthru.jsonschema.config. Generated the same way nixpkgs does.
  #
  # (Historical: until 2.4.6 the bundle also carried two audio patches —
  # MEDIA_MIMES in read-filesystem and an input_audio lowering in the OpenAI
  # Chat protocol. OpenCode 2.4.6 gained native audio/video attachments, and
  # llama-claw now lowers audio itself in its own language package, so both
  # patches are gone: the stock bundle needs no source edits for audio.)
  opencode = (opencodePkgs.opencode.override { inherit node_modules; }).overrideAttrs (
    finalAttrs: old: {
      postPatch = (old.postPatch or "");
      postBuild = (old.postBuild or "") + ''
        bun --bun ../schema/script/config-schema.ts config.json
      '';
      postInstall = (old.postInstall or "") + ''
        install -Dm644 config.json $out/share/config.json
      '';
      # M2 git-identity wrapper: every shell OpenCode spawns (agent tools,
      # subagents, its terminals, `opencode serve`) carries M²'s git identity
      # as highest-priority env config, so agent commits are authored M² while
      # Melody's own shells (SSH, konsole — anything not spawned by opencode)
      # stay Melody. GIT_CONFIG_* counts as config, so user.useConfigOnly is
      # satisfied. M2_AGENT gates git-credential-m2app (home/m2-git-app.nix):
      # app tokens for pushes from these shells, Melody's gh oauth elsewhere.
      # NEVER set user.name/user.email per-repo instead — that made Melody's
      # CLI commits in those repos M²'s (fixed 2026-12-06).
      postFixup = ''
                mv "$out/bin/opencode" "$out/bin/.opencode-launcher"
                cat > "$out/bin/opencode" <<'EOF'
        #!/bin/sh
        export GIT_CONFIG_COUNT=2
        export GIT_CONFIG_KEY_0=user.name
        export GIT_CONFIG_VALUE_0='M²'
        export GIT_CONFIG_KEY_1=user.email
        export GIT_CONFIG_VALUE_1='364576921+m-machine-squared[bot]@users.noreply.github.com'
        export M2_AGENT=1
        exec @OUT@/bin/.opencode-launcher "$@"
        EOF
                sed -i "s|@OUT@|$out|" "$out/bin/opencode"
                chmod +x "$out/bin/opencode"
      '';
      passthru = old.passthru // {
        jsonschema.config = "${finalAttrs.finalPackage}/share/config.json";
      };
    }
  );

  # Workaround 3: the desktop app bundles the CLI. Upstream's desktop.nix stages
  # it in $OPENCODE_CLI_DIST, but packages/desktop/script/build.ts ignores that
  # and only looks in packages/cli/dist (prod channel: "build it first" error).
  # Stage the fixed CLI there too, same layout (<npm pkg name>/bin + package.json).
  # Stage the RAW C launcher, not the M2 identity shim: electron-builder's
  # afterPack (script/native-arch.ts) hard-rejects non-ELF payloads at
  # resources/opencode-cli. The launcher still execs the real binary from the
  # store; the identity env goes on the desktop bin wrapper below instead, so
  # the Electron app (and every CLI/agent shell it spawns) still carries it.
  opencode-desktop =
    (opencodePkgs.opencode-desktop.override { inherit opencode; }).overrideAttrs
      (old: {
        preBuild = (old.preBuild or "") + ''
          cli_package=$(cd packages/desktop && bun -e 'import { getCurrentCli } from "./script/utils.ts"; console.log(getCurrentCli().package.replace("@opencode/", ""))')
          mkdir -p "packages/cli/dist/$cli_package/bin"
          cp "${opencode}/bin/.opencode-launcher" "packages/cli/dist/$cli_package/bin/opencode"
          printf '{"version":"%s"}\n' "$OPENCODE_VERSION" > "packages/cli/dist/$cli_package/package.json"
        '';
        postFixup = (old.postFixup or "") + ''
          # M2 git identity + M2_AGENT marker, same scheme as the CLI shim
          # above: exported into the Electron process, inherited by the bundled
          # CLI and every agent shell it spawns.
          substituteInPlace "$out/bin/opencode-desktop" \
            --replace-fail 'exec -a' 'export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=M² GIT_CONFIG_KEY_1=user.email GIT_CONFIG_VALUE_1=364576921+m-machine-squared[bot]@users.noreply.github.com M2_AGENT=1; exec -a'
        '';
      });
in
{
  imports = [ ./serve.nix ]; # `opencode serve` as a user service

  # The CLI is installed by hm-module.nix (programs.opencode, into melody's
  # profile) from m2.opencode.package; serve.nix runs that same package.
  environment.systemPackages = [ opencode-desktop ];

  home-manager.users.melody = {
    imports = [ ./hm-module.nix ];
    m2.opencode.package = opencode;
    # llama-claw: llama-swap provider + live model discovery for OpenCode
    # (replaces the hand-written llama-swap block in providers.nix on the
    # desktop; tablet skips it by leaving the option null). Built into the
    # store by modules/llm/opencode/llama-claw.nix; catalog from
    # llama-plugin.nix. See ~/Projects/llama-claw.
    m2.opencode.llamaPlugin = inputs.llama-claw;
  };
}
