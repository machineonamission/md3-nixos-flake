# modules/llm

- `models/`: THE model list, plain data. Add or change a model or profile only
  here. Each entry becomes a llama-swap model AND an OpenCode model
  `llama-swap/<id>` (with effort variants).
  - `models.nix`: models, grouped by device, with tags.
  - `profiles.nix`: model sets picked by tag (`match`, `prefer`, `fallback`). See its header.
  - `presets.nix`: shared defaults.
- `llama-swap/`: turns specs into llama-server flags (`helpers.nix`, which also
  builds llama.cpp from the `llama-cpp` input) and pins llama-swap (`package.nix`).
  - `helpers.nix` `metaFor`: THE single place a spec becomes the `metadata`
    block llama-swap serves under `meta.llamaswap` (reasoning supported/efforts/
    default, input/output limits). Discovery clients (llama-claw,
    opencode-models-discovery) read it; selectors get it from the profile spec
    (llama-swap renders no capabilities for selectors, so it is their only
    context-window channel). Never hand-write per-model metadata.
  - `kind = "strata"`: the Strata engine (flake input `strata`, packaged in
    `../strata/`) behind Strata's own Python server — a llama-swap `cmd`
    profile, llama-server-shaped API. Its tokenizer is extracted at
    BOOT (`strata-tokenizer-<id>.service`), not build time (the GGUF is
    machine data, see the unit's comment). Needs a downloaded pack before it
    can load (setup.py, see models.nix entry comment).
- `opencode/`: the generated OpenCode config. Has its own AGENTS.md.

Per-mode settings (`meldesktop.llm.fitTarget`, `meldesktop.llm.ttl`,
`meldesktop.llm.titleDevice`) live in `modules/modes/specialisations.nix`. A
model's `fitt` overrides the mode's.

The main coder is `Qwen3.8-Flash-Next-Tiered`: a llama.cpp fork run through
its own `serve.sh`. Tune it per model in models.nix with `env` (MOE_* vars),
`args` (extra flags), `cpus`. It needs `-np 1` (one sequence).

`jarvis` is the Home Assistant selector. It must never load or evict a coder.

Check what a profile resolves to:
`nix eval .#nixosConfigurations.MelDesktop3.config.specialisation.saver.configuration.services.llama-swap.settings.selectors.<id>.targets`

Benchmarks, tuning history and the reasons behind each setting are in the
root CLAUDE.md (grep for the model or setting name).
