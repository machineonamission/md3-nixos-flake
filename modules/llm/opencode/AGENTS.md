# modules/llm/opencode

Generates everything in ~/.config/opencode: opencode.json, dcp.jsonc, the
global AGENTS.md and M2-GIT-GITHUB.md (from `global/`), and a README saying so.
They are read-only store symlinks: edit these Nix files and rebuild, never the output.

- `hm-module.nix`: shared home-manager module. The desktop (this repo) and the
  tablet (~/Projects/tablet-home) both build their config from it.
  `m2.opencode.host` picks `desktop` or `tablet`.
- `global/`: the global instruction files. `AGENTS.global.md` becomes
  ~/.config/opencode/AGENTS.md (named differently so it isn't loaded as this
  directory's AGENTS.md).
- `settings.nix`: the whole opencode.json.
- `providers.nix`: models from `../models`. `permissions.nix`: agents and rules.
- `dcp.nix`: the DCP plugin. DCP manages context; native compaction is the last resort.
- `llama-plugin.nix`: options for the `opencode-llama` plugin (desktop), which
  registers the llama-swap provider at runtime.
- `default.nix`: desktop wiring + opencode packages from the `opencode` flake input.
- `serve.nix`: `opencode serve --service` user unit.

Rules:
- Secrets: `{file:~/.config/opencode/secrets/<name>}`, never inline (public repo).
- Compaction must use the session's own model. Never set a `compaction` agent
  model: another model makes llama-swap evict the coder.
- Do not leave an opencode.jsonc next to opencode.json: it loads on top and wins.
- Check the loaded config with `opencode debug config --standalone`.
- Instruction files: OpenCode auto-loads AGENTS.md (global + cwd up to ~).
  `instructions` adds MACHINE-SQUARED.md and M2-GIT-GITHUB.md. CLAUDE.md and
  README.md are deliberately NOT loaded, and the CLAUDE.md fallback is off
  (`OPENCODE_DISABLE_CLAUDE_CODE_PROMPT`, hm-module.nix).
