# NIXOS — NixOS flake for MelDesktop3

NixOS-unstable flake, one host. This checkout is for editing and test builds;
/etc/nixos tracks the same GitHub repo and is what gets deployed. Deploying
needs root: only Melody does it.

This repo is PUBLIC: never commit secrets.

## Layout

- `flake.nix`, `configuration.nix`: inputs, host entry point.
- `hardware-configuration.nix`: generated, do not edit.
- `modules/`: one concern per file, file name says what it is.
  `modules/default.nix` imports them all.
  - `modes/`: boot modes (see below).
  - `system/`, `hardware/`, `desktop/`, `programs/`, `compat/`
  - `llm/`: llama-swap, the model list, the OpenCode config. Has its own AGENTS.md.
- `home/`: home-manager.
- `wsl/`: NixOS-on-WSL host for the Windows laptop — its OWN flake (the root
  flake's `git+file` inputs don't exist off the desktop), consuming this repo
  as a `flake = false` path input. Build:
  `sudo nixos-rebuild switch --flake ./wsl#MelLaptop --allow-dirty`. See `wsl/README.md`.
- `docs/`: reference material (`repo-structure.md` maps every file).
- `scripts/`: `test.sh` (build), `deploy.sh`.

## Boot modes

Four boot entries, built as specialisations in `modules/modes/specialisations.nix`:
`normal` (default, full desktop), `saver` (desktop on the iGPU to free VRAM),
`igpu` (whole desktop incl. KWin on the iGPU, monitors on the motherboard
outputs, dGPU display engine off — pure compute), `headless` (TTY only,
llama-swap + `opencode serve` at boot).
Modules branch on `config.meldesktop.mode` with `lib.mkIf`, never in `imports`.
`config.meldesktop.desktop` means "not headless".

## Commands

```bash
nixos-rebuild build --flake .     # builds all 3 modes into ./result (no root)
nix flake update <input>          # bump one input (llama-cpp = long CUDA rebuild)
```

## Rules

- A pure refactor must not change
  `nix eval --raw .#nixosConfigurations.MelDesktop3.config.system.build.toplevel.drvPath`.
- After touching `modules/llm`, run a real `nixos-rebuild build`: llama-swap and
  opencode.json are schema-checked at build time, eval alone misses errors.
- Keep this file short. Long notes, history and benchmarks go in CLAUDE.md.
  Don't read CLAUDE.md whole: grep it for the topic you need.
