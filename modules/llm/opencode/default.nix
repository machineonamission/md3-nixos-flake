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
    hash = "sha256-9UT1bxXzWyavSQuQed8P7jBGd21qIPQYIA7fnn2K2jI=";
  };

  # Workaround 2: upstream doesn't ship the config JSON schema, which
  # home-manager's programs.opencode.validateFiles.config needs as
  # passthru.jsonschema.config. Generated the same way nixpkgs does.
  #
  # Workaround 4 + 5: two more OpenCode gates found e2e-testing audio input
  # (listen MCP server + gemma-4-12b-audio, 2026-12-02). Both must be patched
  # for audio to reach the model; upstream `dev` still has both:
  #
  # 4. MEDIA_MIMES (packages/core/src/tool/read-filesystem.ts, used by the MCP
  #    tool-result conversion) = images + PDF only; any other binary part —
  #    including audio — becomes a "[Binary resource ... saved to ...]" text
  #    stub before the request. Add the audio mimes the listen server emits.
  #
  # 5. OpenAI Chat protocol (packages/ai/src/protocols/openai-chat.ts) lowers
  #    media parts to image_url/video_url/file(pdf) and hard-rejects
  #    everything else ("OpenAI Chat does not support media type audio/wav")
  #    — the only protocol in the tree that lowers audio to input_audio is
  #    System One (packages/ai/src/protocols/system-one.ts), and llama.cpp's
  #    chat-completions endpoint accepts input_audio just fine. Teach the OpenAI
  #    Chat protocol the part shape (data = raw base64, format = mime subtype;
  #    llama.cpp sniffs the bytes and ignores format anyway).
  #
  # The third gate is per-model capabilities.input, which OpenCode enforces at
  # request assembly — no patch needed, the opencode-llama plugin sets it from
  # Nix (llama-plugin.nix `audio = true` from the audioModel preset).
  opencode = (opencodePkgs.opencode.override { inherit node_modules; }).overrideAttrs (
    finalAttrs: old: {
      postPatch = (old.postPatch or "") + ''
                substituteInPlace packages/core/src/tool/read-filesystem.ts \
                  --replace-fail '"application/pdf"])' \
                    '"application/pdf", "audio/wav", "audio/mpeg", "audio/mp3"])'

                substituteInPlace packages/ai/src/protocols/openai-chat.ts \
                  --replace-fail '    file: Schema.Struct({ filename: Schema.String, file_data: Schema.String }),
          }),
        ])
        type OpenAIChatUserContent' '    file: Schema.Struct({ filename: Schema.String, file_data: Schema.String }),
          }),
          Schema.Struct({
            type: Schema.Literal("input_audio"),
            input_audio: Schema.Struct({ data: Schema.String, format: Schema.String }),
          }),
        ])
        type OpenAIChatUserContent'

                substituteInPlace packages/ai/src/protocols/openai-chat.ts \
                  --replace-fail 'const lowerMedia = Effect.fnUntraced' 'const AUDIO_FORMAT: Record<string, string> = { "x-wav": "wav", wave: "wav", "vnd.wave": "wav", "x-m4a": "m4a", "x-aiff": "aiff", "x-flac": "flac" }
        const lowerMedia = Effect.fnUntraced'

                substituteInPlace packages/ai/src/protocols/openai-chat.ts \
                  --replace-fail '  if (part.media.kind !== "image" && part.media.kind !== "video")' '  if (part.media.kind === "audio") {
            const inline = yield* ProviderShared.requireInlineMedia("OpenAI Chat", part.media)
            const subtype = inline.mime.slice(6).toLowerCase()
            return {
              type: "input_audio" as const,
              input_audio: { data: inline.base64, format: AUDIO_FORMAT[subtype] ?? subtype },
            }
          }
          if (part.media.kind !== "image" && part.media.kind !== "video")'
      '';
      postBuild = (old.postBuild or "") + ''
        bun --bun ../schema/script/config-schema.ts config.json
      '';
      postInstall = (old.postInstall or "") + ''
        install -Dm644 config.json $out/share/config.json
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
  opencode-desktop =
    (opencodePkgs.opencode-desktop.override { inherit opencode; }).overrideAttrs
      (old: {
        preBuild = (old.preBuild or "") + ''
          cli_package=$(cd packages/desktop && bun -e 'import { getCurrentCli } from "./script/utils.ts"; console.log(getCurrentCli().package.replace("@opencode/", ""))')
          mkdir -p "packages/cli/dist/$cli_package/bin"
          cp ${lib.getExe opencode} "packages/cli/dist/$cli_package/bin/opencode"
          printf '{"version":"%s"}\n' "$OPENCODE_VERSION" > "packages/cli/dist/$cli_package/package.json"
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
    # opencode-llama: live llama-swap provider (replaces the hand-written
    # llama-swap block in providers.nix on the desktop; tablet skips it by
    # leaving the option null). See modules/llm/opencode/llama-plugin.nix.
    m2.opencode.llamaPlugin = inputs.opencode-llama;
  };
}
