# The master model list, shared by modules/llm/llama-swap (llama-swap) and
# modules/llm/opencode (OpenCode providers). Plain data: `import ./. { inherit lib; }`.
# It is NOT a NixOS module (modules/default.nix doesn't import it).
#
#   presets.nix  — model / valV3 / titleModel: fill in defaults -> full spec
#   models.nix   — the models, keyed by device group (cpu / vram / igpu), with tags
#   profiles.nix — model sets picked by tag queries (llama-swap selectors)
#
# Returns:
#   groups   — { vram = { <id> = spec; }; igpu = ...; }
#   models   — all groups merged: { <id> = spec; }
#   profiles — { <id> = profile // { targets; spec; }; } with `targets` resolved
#              from match/prefer, and `spec` a virtual model spec derived from
#              them (smallest ctx, image only if every target has it, ...), so
#              OpenCode can list a profile like a model
#   port     — llama-swap's port
#   compactionHeadroomPct — reply room below ctx for models without an inputLimit
{ lib }:
let
  # OpenCode compacts exactly at a model's limit.input (compaction.buffer = 0,
  # opencode/settings.nix): native compaction is the last resort, DCP (opencode/
  # dcp.nix) keeps sessions small before it. limit.input (opencode/providers.nix) is
  # the spec's inputLimit (tiered: ctx minus the server's thinking + answer room,
  # presets.nix tieredModel), else ctx minus this share for the reply.
  compactionHeadroomPct = 5;

  presets = import ./presets.nix { inherit lib; };

  # Tags anyone could work out from the spec, so models.nix never repeats them.
  derivedTags =
    group: s:
    [
      s.kind # coder | title
      group # vram | igpu
    ]
    ++ lib.optional (s.mtp or null != null) "mtp"
    ++ lib.optional s.image "image"
    ++ lib.optional (lib.hasInfix "NanoPlus" (s.quant or "")) "nanoplus";

  groups = lib.mapAttrs (
    group: lib.mapAttrs (_: s: s // { tags = lib.unique (s.tags ++ derivedTags group s); })
  ) (import ./models.nix presets);
  models = lib.mergeAttrsList (lib.attrValues groups);

  # "tag" must be present, "!tag" must be absent
  matches =
    query: s:
    lib.all (
      q: if lib.hasPrefix "!" q then !lib.elem (lib.removePrefix "!" q) s.tags else lib.elem q s.tags
    ) query;

  minOf = f: specs: lib.foldl' lib.min (f (lib.head specs)) (map f specs);

  profile =
    id: p:
    let
      fail = msg: throw "llm/profiles.nix: profile '${id}' ${msg}";
      known = t: if models ? ${t} then t else fail "names unknown model '${t}'";
      matched = lib.optionals (p ? match) (lib.attrNames (lib.filterAttrs (_: matches p.match) models));
      ids = map known (p.prefer or [ ] ++ p.targets or [ ] ++ matched ++ p.fallback or [ ]);
      targets = if ids == [ ] then fail "matches no models" else lib.unique ids;
      specs = map (t: models.${t}) targets;
      # reasoning_effort levels a model accepts (presets.nix `efforts`)
      effortsOf =
        s:
        s.efforts or [
          "low"
          "medium"
          "high"
        ];
      # The levels this selector OFFERS: the union of every target's `efforts`,
      # in weakest-to-strongest order. A variant the currently routed target
      # doesn't accept is rejected by its chat template (e.g. "high" on the
      # EfficientThink family, which only knows xhigh), hence the default below.
      efforts = lib.filter (e: lib.any (s: lib.elem e (effortsOf s)) specs) [
        "low"
        "medium"
        "high"
        "xhigh"
        "max"
      ];
      # The DEFAULT effort must be accepted by the first (preferred) target, the
      # one `warm` routes to: keep profiles.nix's choice if it is, else that
      # target's strongest level (a "high" selector on an xhigh-family target
      # defaults to xhigh instead of an effort the template rejects).
      firstEfforts = effortsOf (lib.head specs);
      effort = if p ? effort && lib.elem p.effort firstEfforts then p.effort else lib.last firstEfforts;
      # ctx this selector advertises (profiles.nix `ctx`, else the smallest
      # target's). The prompt room must never exceed it either: a selector whose
      # targets are 256k but that advertises 128k may only promise 128k-style.
      ctx = p.ctx or (minOf (s: s.ctx) specs);
      # The room OpenCode may spend on a prompt before compacting: the smallest
      # target inputLimit (tiered specs reserve thinking + answer room, presets.nix;
      # the rest get ctx minus the headroom — the same rule llama-swap/helpers.nix
      # inputLimitFor applies to plain models), capped by this selector's ctx.
      # metaFor turns it into meta.llamaswap.input_limit, so a selector's
      # discovery limits match its targets exactly (llama-claw + DCP read it).
      inputLimit = lib.min (minOf (
        s: s.inputLimit or (s.ctx - s.ctx * compactionHeadroomPct / 100)
      ) specs) (ctx - ctx * compactionHeadroomPct / 100);
    in
    {
      strategy = "warm";
    }
    // removeAttrs p [
      "match"
      "prefer"
      "fallback"
    ]
    // {
      inherit targets;
      spec = {
        kind = "profile";
        inherit (p) name;
        inherit efforts effort;
        # ctx: context window OpenCode advertises (see the ctx binding above;
        # profiles.nix `ctx` or the smallest target's, so no target is ever
        # handed a prompt it can't take).
        inherit ctx inputLimit;
        maxOutput = minOf (s: s.maxOutput) specs;
        reasoningBudget = minOf (s: s.reasoningBudget) specs;
        image = lib.all (s: s.image) specs;
        tools = lib.all (s: s.tools) specs;
        # a selector can only think if every target can (voice targets are
        # -rea off, so the `jarvis` selector reports reasoning unsupported);
        # llama-swap/helpers.nix metaFor turns this into reasoning.supported
        # for the selector's /v1/models metadata.
        thinking = lib.all (s: s.thinking or true) specs;
      };
    };

  profiles = lib.mapAttrs profile (import ./profiles.nix);

  # Every id is a model name on the same llama-swap endpoint, so they must be unique.
  ids = lib.concatMap lib.attrNames (lib.attrValues groups) ++ lib.attrNames profiles;
  dupes = lib.unique (lib.filter (id: lib.count (x: x == id) ids > 1) ids);
in
assert lib.assertMsg (
  dupes == [ ]
) "llm: ids used more than once (across groups/profiles): ${toString dupes}";
{
  inherit groups models profiles;
  inherit compactionHeadroomPct;
  port = 9930;
}
