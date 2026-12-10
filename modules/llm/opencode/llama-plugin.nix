# llama-plugin.nix — options for the opencode-llama plugin
# (github:Machine-Squared/opencode-llama, flake input `opencode-llama`).
#
# The plugin registers the `llama-swap` OpenCode provider itself (package
# "@opencode/ai/providers/openai-compatible", headerTimeout/chunkTimeout false
# built in) and discovers the live catalog from the server: /v1/models, plus
# /props?model=<id> for LOADED models only (never triggers a swap). That's how
# models added to llama-swap outside this repo still show up, and how the ruby
# fork's chat_template_caps ladder reaches OpenCode. NO static model list is
# baked into opencode.json anymore (providers.nix keeps llama-swap out on
# purpose) — the server is the source of the list; Nix only supplies the truth
# it can't report.
#
# Nix stays authoritative on metadata: every catalog entry is passed as
# `extraModels` with the full truth from modules/llm/models — name, limits
# (ctx / inputLimit / maxOutput), tools, image, audio, the model's effort
# ladder, and its default effort. The plugin merges each extraModels entry OVER
# the discovered one, so:
#   * the Nix limits always win (the fork's /props currently reports only
#     ["max"] as effort levels — the server's honest-but-incomplete view),
#   * profiles/selectors get the ctx this file computes (swap serves none),
#   * the catalog survives llama-swap being down at OpenCode startup
#     (serve --service boots before swap has models loaded),
#   * `#noreasoning` variants come from the plugin (reasoningEffort "none" +
#     chat_template_kwargs.enable_thinking=false — same payload as before).
# A model NOT in the catalog is still discovered and listed (unpatched);
# llama-plugin.nix is metadata, not a whitelist.
#
# auth: llama-swap.melhome.me is a public endpoint enforcing apiKeys; the key
# is the llama-swap-key agenix secret, referenced as {file:...} (OpenCode
# substitutes config strings at load time, including plugin options).
# Desktop uses 127.0.0.1 (it RUNS llama-swap); laptop/tablet use the domain —
# no LAN IPs anywhere in this tree.
{
  lib,
  catalog,
  flavor ? "desktop",
  secrets,
}:
let
  url =
    # if flavor == "desktop" then
    #   "http://127.0.0.1:${toString catalog.port}/v1" # this machine runs llama-swap
    # else
      "https://llama-swap.melhome.me/v1"; # via MelServer3's NPM, reachable anywhere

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
    # rule as dcp.nix derives, so limits and DCP thresholds agree.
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
    # as the old hand-written provider did: request-body reasoning_effort.
    settings.reasoningEffort = s.effort;
  };
in
{
  refreshMs = 60000;
  servers = [
    {
      inherit url;
      id = "llama-swap"; # keep ids stable: llama-swap/<id>#<effort> refs everywhere
      name = "LLama Swap";
      kind = "llama-swap"; # fixed: skip the /api/version probe, deterministic
      apiKey = "{file:${secrets}/llama-swap-key}";
      extraModels = lib.mapAttrsToList toExtra specs;
    }
  ];
}
