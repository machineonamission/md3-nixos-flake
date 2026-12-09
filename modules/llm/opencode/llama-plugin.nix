# llama-plugin.nix — plugin options for llama-claw (flake input `llama-claw`,
# local checkout ~/Projects/llama-claw).
#
# The plugin registers the `llama-swap` OpenCode provider itself (package
# rewritten to llama-claw's own store-routed language entrypoint) and
# discovers the live catalog from the server: /v1/models + /running, polled
# every refreshMs. That's how models added to llama-swap outside this repo
# still show up.
#
# Nix stays authoritative: every catalog entry is passed as `extraModels` with
# the full truth from modules/llm/models — name, limits (ctx / inputLimit /
# maxOutput), tools, image, audio, the model's effort ladder, and its default
# effort (model-level settings.reasoningEffort). The plugin merges each
# extraModels entry OVER the discovered one, so:
#   * the Nix limits always win (the fork's /props currently reports only
#     ["max"] as effort levels — the server's honest-but-incomplete view),
#   * profiles/selectors get the ctx this file computes (swap serves none),
#   * the catalog survives llama-swap being down at OpenCode startup
#     (serve --service boots before swap has models loaded),
#   * `#noreasoning` variants come from the plugin (reasoningEffort "none" +
#     chat_template_kwargs.enable_thinking=false — same payload as before).
#
# When this file is used, providers.nix must NOT also declare the llama-swap
# provider (settings.nix handles that via `llamaClaw`).
#
# `languagePackage`: the store path of llama-claw's package directory
# (buildNpmPackage layout), passed by settings.nix; requests route through
# llama-claw's own `model()` so audio media reaches the request body
# (OpenAI Chat + input_audio lowering — the stock package rejects audio).
{
  lib,
  catalog,
  languagePackage,
}:
let
  host = "192.168.0.3"; # this desktop on the LAN (llama-swap listens on 0.0.0.0)

  specs = catalog.models // lib.mapAttrs (_: p: p.spec) catalog.profiles;

  # one extraModels entry per catalog id: everything OpenCode needs when the
  # server is down, and the authoritative patch when it is up.
  toExtra = id: s: {
    inherit id;
    name = if s.kind == "profile" then "Profile: ${s.name}" else s.name;
    context = s.ctx;
    # where OpenCode auto-compacts (compaction.buffer = 0): the spec's inputLimit
    # (tiered: ctx minus the server's thinking + answer room, presets.nix), else
    # ctx minus compactionHeadroomPct for the reply (models/default.nix) — same
    # rule as providers.nix, so plugin and hand-written paths agree.
    input = s.inputLimit or (s.ctx - s.ctx * catalog.compactionHeadroomPct / 100);
    output = s.maxOutput;
    inherit (s) tools image;
    # audio-INPUT model (presets.nix audioModel sets `audio = true`; plain
    # models and profiles have no audio attr). OpenCode gates every audio part
    # on capabilities.input containing "audio" — without this flag a `listen`
    # tool result becomes an "does not support audio input" error string.
    audio = s.audio or false;
    efforts =
      s.efforts or [
        "low"
        "medium"
        "high"
      ];
    # the model's default effort (llama-swap/<id> without a #variant), same
    # as the hand-written provider did: request-body reasoning_effort.
    settings.reasoningEffort = s.effort;
  };
in
{
  refreshMs = 60000;

  # Route llama-swap requests through llama-claw's own provider entrypoint.
  # The bare name "llama-claw" only resolves when OpenCode's cwd is the repo;
  # in the store the package must be addressed by file:// URL (loadPackage
  # passes it straight to dynamic import).
  languagePackage = "file://${languagePackage}/src/index.ts";

  # id keeps ids stable: llama-swap/<id>#<effort> refs everywhere.
  servers.llama-swap = {
    displayName = "LLama Swap";
    baseURL = "http://${host}:${toString catalog.port}/v1";
    extraModels = lib.mapAttrsToList toExtra specs;
  };
}
