# llama-claw — OpenCode provider + live-discovery plugin for llama-swap
# (local checkout ~/Projects/llama-claw, flake input `llama-claw`).
#
# One npm package with three roles in OpenCode:
#   plugins[]        — catalog injection + refresh polling (default export)
#   providers.<id>   — language route: audio-aware input_audio lowering
#                      (the package's own `model()` entrypoint)
#   mcp.servers.audio — `listen` tool: feeds audio files to audio-capable
#                      models (src/mcp-listen.ts, zero deps, run with bun)
#
# Why an npm build at all: the compiled `opencode` binary does NOT expose its
# embedded module graph to external packages, so llama-claw must ship its own
# @opencode/ai (the only runtime dependency that is actually loaded; `effect`
# is shadowed by the plugin sandbox's host copy at runtime, @opencode/plugin
# is host-injected). devDependencies (typescript, @types/bun) are omitted.
#
# The layout consumers must know (see settings.nix / llama-plugin.nix):
#   plugin directory   ${llamaClaw}/lib/node_modules/llama-claw   (plugin
#                      packages must be directories)
#   provider package   file://<that>/src/index.ts                 (loadPackage
#                      passes file:// URLs straight to dynamic import)
#   listen server      <that>/src/mcp-listen.ts
{
  lib,
  buildNpmPackage,
  src,
}:
buildNpmPackage {
  pname = "llama-claw";
  version = "0.1.0";
  inherit src;

  # package-lock.json v3 (resolved URLs; regenerate with node_modules ABSENT
  # or npm writes a hashless lock). Bump: regenerate lock, run
  #   nix-shell -p prefetch-npm-deps --run "prefetch-npm-deps package-lock.json"
  npmDepsHash = "sha256-WQlJJcBp+pGWDCBHjVcPy+7RvPZ8Da06Co/VklSCL9A=";

  # peerDependencies (@opencode/plugin) are host-provided at runtime; skip dev.
  npmFlags = [ "--omit=dev" ];
  # no build step: OpenCode's bun executes the TypeScript sources directly.
  dontNpmBuild = true;

  meta = {
    description = "OpenCode provider + live model discovery plugin for llama-swap (audio-aware)";
    homepage = "https://github.com/machineonamission/llama-claw";
    license = lib.licenses.mit;
  };
}
