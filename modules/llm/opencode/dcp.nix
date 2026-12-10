# dcp.nix — ~/.config/opencode/dcp.jsonc for the Dynamic Context Pruning plugin
# (@tarquinen/opencode-dcp), generated like opencode.json.
#
# DCP nudges the model to compress its own context (`compress` tool) between
# minContextLimit and maxContextLimit (stronger above max). A "%" there is of the
# model's limit.context, but what a session may really grow to before OpenCode's
# native compaction (the last resort, settings.nix) is limit.input.
# For models whose limit.input is below ctx (presets.nix tieredModel: the server
# keeps thinking + answer room on top), the same percentages are applied to
# limit.input instead and emitted as per-model token counts, so DCP still fires
# well before native compaction. A spec with `compressAt = { min; max; }` (tokens)
# uses those as-is instead (tiered: fixed sizes that keep decode fast, however big
# the window is).
{ lib, catalog }:
let
  maxPct = 80;
  minPct = 50;

  ids = catalog.models // lib.mapAttrs (_: p: p.spec) catalog.profiles;
  overridden = lib.filterAttrs (
    _: s: s.compressAt or null != null || (s.inputLimit or s.ctx) < s.ctx
  ) ids;
  perModel =
    which: pct:
    lib.mapAttrs' (
      id: s:
      lib.nameValuePair "llama-swap/${id}" (
        if s.compressAt or null != null then s.compressAt.${which} else s.inputLimit * pct / 100
      )
    ) overridden;
in
{
  "$schema" =
    "https://raw.githubusercontent.com/Opencode-DCP/opencode-dynamic-context-pruning/master/dcp.schema.json";
  compress = {
    # DCP is the context manager (native compaction is the last resort, settings.nix):
    # above max, nudge on EVERY request (default: every 5th) and strongly; and keep
    # the thresholds fixed (summaryBuffer would raise max by the summaries' size).
    # 2026-11-28: with the defaults a tiered session grew 94k -> 139k past max (113k)
    # without one compress call, and native compaction caught it.
    nudgeFrequency = 5;
    nudgeForce = "soft";
    summaryBuffer = true;
    showCompression = true;
    maxContextLimit = "${toString maxPct}%";
    minContextLimit = "${toString minPct}%";
    modelMaxLimits = perModel "max" maxPct;
    modelMinLimits = perModel "min" minPct;
  };
}
