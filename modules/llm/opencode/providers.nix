# providers.nix — OpenCode providers OTHER than llama-swap.
#
# The llama-swap provider and every model under it are registered at runtime by
# the opencode-llama plugin (llama-plugin.nix): it discovers /v1/models live and
# patches in the authoritative metadata from Nix. Nothing model-list-shaped is
# baked into opencode.json anymore, so adding a model to llama-swap no longer
# means rebuilding OpenCode's config, and every machine sees the same live list.
# (This is why m2.opencode.llamaPlugin is set on desktop AND laptop AND tablet.)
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
      baseURL = "https://llama-swap.melhome.me/v1";
      apiKey = "{file:${secrets}/llama-swap-key}";
      modelsDiscovery = {
        enabled = true;
        modelInfoFormat = "llama-swap";
        smartModelName = true;
      };
    };
    models.llama-server = {
      name = "llama-server";
      limit.context = 262144;
      limit.output = 262144;
      capabilities = {
        tools = true;
        input = [
          "text"
          "image"
        ];
        output = [ "text" ];
      };
    };
  };
  llama-claw = {
    package = "@machine-squared/llama-claw";
    settings = {
      baseURL = "https://llama-swap.melhome.me/v1";
      apiKey = "{file:${secrets}/llama-swap-key}";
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
