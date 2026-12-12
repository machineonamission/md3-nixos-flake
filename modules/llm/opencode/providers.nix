# providers.nix — OpenCode providers OTHER than llama-swap.
#
# The llama-swap provider and every model under it are registered at runtime by
# the npm llama-claw plugin (@machine-squared/llama-claw, settings.nix): it
# discovers /v1/models live and
# patches in the authoritative metadata from Nix. Nothing model-list-shaped is
# baked into opencode.json anymore, so adding a model to llama-swap no longer
# means rebuilding OpenCode's config, and every machine sees the same live list.
# (This is why the npm llama-claw plugin in settings.nix is configured on
# every machine — desktop, laptop and tablet alike.)
#
# auth: llama-swap.melhome.me is a public endpoint (Nginx Proxy Manager on
# MelServer3) and llama-swap enforces apiKeys — every provider that reaches it
# sends the llama-swap-key agenix secret as {file:...} (OpenCode substitutes it
# from disk at load time, so nothing secret lands in the store).
{
  lib,
  secrets,
  flavor ? "desktop",
}:
{
  # Plain llama-server (not managed by this repo): whatever it serves is found
  # by the opencode-models-discovery plugin. Shares the llama-swap endpoint URL
  # (ad-hoc testing of raw llama-server behind/next to the swap); needs the key
  # like every other consumer.
  llama-server = {
    name = "llama-server (llama.cpp)";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "http://localhost:9930/v1";
      apiKey = "{file:${secrets}/llama-swap-key}";
      modelsDiscovery = {
        enabled = true;
        modelInfoFormat = "llama-swap";
        smartModelName = true;
      };
    };
  };
  llama-claw = {
    package = "@machine-squared/llama-claw";
    settings = {
      modelsDiscovery.enabled = true;
      baseURL = "http://localhost:9930/v1";
      apiKey = "{file:${secrets}/llama-swap-key}";
    };
  };  
  qwen-profiler = {
    package = "@machine-squared/llama-claw";
    settings = {
      modelsDiscovery.enabled = false;
      baseURL = "http://localhost:8080/v1";
      displayName = "Flash-Next :8080 (profiling)";
          defaultContext = 262144;
          defaultOutput = 131072;
          extraModels = [
            {
              id = "qwen-profiler";
              name = "Flash-Next NoBoost (:8080, profiling)";
              context = 262144;
              input = 240144;
              output = 131072;
              efforts = [
                "low"
                "medium"
                "high"
                "xhigh"
                "max"
              ];
              tools = true;
              image = true;
              settings.reasoningEffort = "low";
            }
          ];
    };
  };
}
# // lib.optionalAttrs (flavor == "desktop") {
#   # Strata's engine runs on this desktop only, next to llama-swap: localhost,
#   # never a LAN address (the config must work off the home network too).
#   strata = {
#     name = "strata";
#     package = "@opencode/ai/providers/openai-compatible";
#     settings = {
#       baseURL = "http://127.0.0.1:8080/v1";
#       apiKey = "strata-local";
#       modelsDiscovery = {
#         enabled = true;
#         modelInfoFormat = "models.dev";
#         smartModelName = true;
#       };
#     };
#   };
# }
