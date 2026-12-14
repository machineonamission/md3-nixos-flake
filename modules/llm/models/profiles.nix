# profiles.nix — runtime-switchable model sets.
#
# Each one becomes a llama-swap selector (the UI/API "profiles") AND an
# OpenCode model with the same id, so `llama-swap/coder#high` routes through
# the `coder` selector. OpenCode limits/capabilities are derived from the targets.
#
# Targets come from tags (models.nix `tags` + the derived ones in default.nix):
#   match    — tags a model must ALL have; "!tag" means it must NOT have it.
#              Every model matching is a target, in alphabetical order.
#   prefer   — ids put first, in this order. With strategy "warm" the first
#              target is the one cold-started when nothing is loaded.
#   targets  — an explicit list instead of match (or extra ids added to it).
#   fallback — ids put LAST (after matches): the warm strategy's last resort.
# Unknown ids, and a profile that ends up with no targets, fail the build.
#
#   ctx      — context window OpenCode advertises for this selector. Set it to
#              the context every target actually supports (the smallest one, so no
#              target is ever handed a prompt it can't take). Falls back to the
#              smallest target's ctx if omitted.
#   effort   — OpenCode's default reasoning effort when no variant is picked
#              (defaults to the first target's)
#   strategy — llama-swap selector strategy (default "warm": keeps targets warm
#              for fast swaps but still lets idle models unload; "fit" picks
#              by what the capacity router would have to unload)
#   settings — llama-swap selector settings, passed through (e.g. no_evict)
#
# See what a profile resolves to:
#   nix eval .#nixosConfigurations.MelDesktop3.config.specialisation.saver.configuration.services.llama-swap.settings.selectors.moe.targets
#   curl -X PUT localhost:9930/api/profiles/active -d '{"name":"moe"}'
{
  # hand-picked: the two best safe coders
  coder = {
    name = "Coder";
    description = "Coder GPU Aligned";
    ctx = 131072; # EfficientThink (131072) is the smallest target; Tiel is 262144
    effort = "medium";
    targets = [
      "Qwen3.8-27B-EfficientThink-VAL-APEX-I-NanoPlus-V3-GGUF"
      "Tiel-Coder-35B-A3B"
    ];
  };

  coder-unsafe = {
    name = "Coder (Unsafe)";
    description = "Unsafe/Abliterated Coder GPU";
    ctx = 262144;
    effort = "high";
    match = [
      "tiel"
      "unsafe"
      "!mtp"
    ];
  };

  coder-mtp = {
    name = "Coder (MTP)";
    description = "MTP Speculative Tiel GPU";
    ctx = 262144;
    effort = "high";
    match = [
      "tiel"
      "mtp"
    ];
    prefer = [ "Tiel-Coder-35B-A3B-MTP" ];
  };

  moe = {
    name = "MoE 35B";
    description = "Other 35B-A3B / 29B / Occamy MoE GPU";
    ctx = 262144;
    effort = "medium";
    match = [ "moe" ];
    prefer = [ "Tiel-Coder-35B-A3B" ];
  };

  hybrid = {
    name = "Hybrid Coder";
    description = "Dense/Hybrid Qwen3.8-27B Coder GPU";
    ctx = 131072;
    effort = "high";
    match = [
      "dense"
      "!unsafe"
    ];
    prefer = [ "Qwen3.8-27B-EfficientThink-VAL-APEX-I-NanoPlus-V3-GGUF" ];
  };

  hybrid-unsafe = {
    name = "Hybrid Coder (Unsafe)";
    description = "Uncensored/Abliterated Dense/Hybrid Qwen3.8-27B Coder GPU";
    ctx = 131072;
    effort = "high";
    match = [
      "dense"
      "unsafe"
    ];
  };

  # Used by OpenCode's `title` agent. Thinking off (the title models' default).
  title = {
    name = "Title";
    description = "Title Generation (No Reasoning)";
    ctx = 8192; # Qwen3.5-2B (preferred) is the smallest title target
    match = [ "title" ];
    prefer = [ "Qwen3.5-2B" ];
  };

  # The q38fn tiered family under the id OpenCode always used. Warm: a request
  # rides whichever build is already loaded (they're interchangeable — same
  # weights, serve.sh window and inputLimit; only the expert-routing env
  # differs); cold, it starts the exact-routing build the OpenCode default
  # pins. Because every target is a tiered spec, metaFor derives this
  # selector's discovery metadata from the real tiered numbers (ctx 262144,
  # input_limit 240144, efforts incl. max) instead of a generic ctx-minus-
  # headroom guess — the whole point of the selector existing (models/default.nix).
  "Qwen3.8-Flash-Next-Tiered" = {
    name = "RAMA Qwen3.8-Flash-Next";
    description = "Flash-Next tiered family — rides the warm build, cold-starts Exact Routing";
    effort = "medium";
    match = [
      "qwen3.8-flash"
      "tiered"
    ];
    prefer = [ "Qwen3.8-Flash-Next-Tiered-NoBoost" ];
  };

  # Home Assistant voice ("hey jarvis"). HA sends model "jarvis" (mcp_assist's
  # model_name option, with enable_thinking + reasoning_effort=low; the two
  # dedicated voice models run -rea off and ignore it — the tiered riders do
  # think, capped at 1000 tok/turn by serve.sh's MOE_EFFORT_BUDGETS low, which
  # the fit path accepts).
  # Rule: jarvis NEVER evicts a coder (no_evict) and never cold-starts one.
  #
  # `fit` (needs the capacity router, llama-swap/default.nix) asks the router what
  # each target would unload and picks the cheapest: lowest summed evict_cost,
  # then fewest unloads, then ready > starting > cold, then target order.
  # no_evict: never pick a target that unloads anything (429 instead).
  #   GPU free (nothing / voice-gpu in vram)  -> voice-gpu, cold-starting it if
  #                                              needed (~6.5 s first turn, ~0.4 s warm)
  #   coder loaded or loading (claims all vram) -> voice-gpu would evict it, so
  #                                              the CPU model (~2-5 s turns)
  # The catch: once the CPU model is loaded it wins every tie (ready beats cold),
  # so after a coder unloads, voice stays on the CPU until the CPU model's ttl
  # (presets.nix voiceModel, 600 s idle) unloads it.
  #
  # ctx 32768: mcp_assist ships the system prompt + 4.3k-char technical prompt
  # + a full entity index + tool schemas + 10-turn history — the 16k window
  # overflowed on big indexes ("ctx too short"). HA's max_tokens 32000 is
  # harmless: llama.cpp clamps it to the room left (measured: 40000 accepted).
  #
  # Last four targets: the RAMA tiered family, WARM-ONLY riders. They must be
  # listed by id — llama-swap forbids selector chaining (a selector's targets
  # "cannot be other selectors", internal/config/selectors.go) — so the family
  # selector above cannot be one target here. They claim the whole VRAM pool,
  # so while any coder is loading/loaded they can never win (evicting = not
  # allowed), and on cold ties the voice models come first by target order. But
  # if one is already ready — an OpenCode session in flight — ready beats cold
  # and voice rides the big model for free. Caveat: they run -np 1, so a voice
  # turn queues behind the in-flight generation; the CPU model only wins that
  # race when the tiered one is still starting (fit prefers starting/cold last
  # anyway).
  jarvis = {
    name = "HA Voice Assistant (Jarvis)";
    description = "HA voice: GPU voice model when no coder holds the RTX, else CPU model (warm tiered coders ride free)";
    ctx = 32768;
    effort = "low";
    strategy = "fit";
    settings.no_evict = true;
    targets = [
      "voice-gpu-gemma-4-12b"
      "voice-Qwen3.5-4B"
      "Qwen3.8-Flash-Next-Tiered-NoBoost"
      "Qwen3.8-Flash-Next-Tiered-Boost"
      "Qwen3.8-Flash-Next-Tiered-Exact"
      "Qwen3.8-Flash-Next-Tiered-Base"
    ];
  };
}
