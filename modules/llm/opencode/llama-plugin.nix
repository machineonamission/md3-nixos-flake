# llama-plugin.nix — options for the opencode-llama plugin
# (github:machineonamission/opencode-llama, flake input `opencode-llama`).
#
# The plugin registers the `llama-swap` OpenCode provider itself (package
# "@opencode/ai/providers/openai-compatible", headerTimeout/chunkTimeout false
# built in) and discovers the live catalog from the server: /v1/models, plus
# /props?model=<id> for LOADED models only (never triggers a swap). That's how
# models added to llama-swap outside this repo still show up, and how the ruby
# fork's chat_template_caps ladder would reach OpenCode.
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
# provider (settings.nix handles that via `llamaPlugin`).
{ lib, catalog }:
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
    # on capabilities.input containing "audio" — without this flag the listen
    # MCP tool result becomes an "does not support audio input" error string.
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
  servers = [
    {
      url = "http://${host}:${toString catalog.port}/v1";
      id = "llama-swap"; # keep ids stable: llama-swap/<id>#<effort> refs everywhere
      name = "LLama Swap";
      kind = "llama-swap"; # fixed: skip the /api/version probe, deterministic
      extraModels = lib.mapAttrsToList toExtra specs;
    }
  ];
}
