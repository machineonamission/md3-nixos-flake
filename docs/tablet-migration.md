# Tablet (MelTab1) migration to the unified flake

The tablet (Surface, Arch + occamy, home-manager standalone from
`~/Projects/tablet-home`) keeps its own flake — correct for a non-NixOS host —
but now consumes this repo's flake **outputs** instead of grabbing paths.

## tablet-home flake.nix changes

Old input (stale name AND `flake = false` path-style import):

```nix
nixos-v4 = { url = "github:machineonamission/nixos-v4?ref=main"; flake = false; };
```

New (flake = true, so `homeManagerModules.opencode` exists):

```nix
inputs.m2 = { url = "github:machineonamission/md3-nixos-flake?ref=<branch>"; };  # flake = true (default)
```

Then in `homeConfigurations."melody@tablet"`:

```nix
imports = [ inputs.m2.homeManagerModules.opencode ];  # replaces the path import of hm-module.nix
m2.opencode = {
  host = "tablet";
  # NEW: the tablet now runs the opencode-llama plugin too (public repo, so the
  # tablet flake can fetch it; the model list is discovered from
  # https://llama-swap.melhome.me — nothing hardcoded in opencode.json):
  llamaPlugin = inputs.opencode-llama;   # add input:
};                                          # github:Machine-Squared/opencode-llama?ref=main (flake = false)
```

`m2.opencode.package`: stay on nixpkgs' opencode on the tablet (aarch64 —
upstream's flake builds are x86_64-focused and the tablet's opencode is only a
TUI client), OR pass an input-built one later; the shared module defaults to
`pkgs.opencode`. Note the shared config is version-conditional (`version` feeds
schema branches in settings.nix), so an older pkgs.opencode on the tablet keeps
generating a config that validates against ITS schema.

## Secrets on the tablet

Same age keys as desktop/laptop are NOT required on the tablet: agenix wiring
(`modules/system/hm-secrets.nix`) is imported only by the NixOS hosts. The
tablet keeps hand-copied `~/.config/opencode/secrets/*` files for now. To
unify later: add the HM agenix module (from the m2 flake's input or nixpkgs) +
`age.identityPaths` + copy the private key to `~/.config/age/keys.txt`, import
`hm-secrets.nix` — the paths are identical either way.

## Adopting changes (unchanged workflow)

```bash
cd ~/Projects/tablet-home
nix flake update m2          # (was: nixos-v4)
home-manager switch --flake .#melody@tablet
```

## Verify after switch

- `~/.config/opencode/opencode.json`: llama-swap provider registered at
  runtime by the plugin (check `opencode debug config --standalone` — expect
  `llama-swap` provider with live models, baseURL https://llama-swap.melhome.me/v1)
- title model `llama-swap/title` works (the tiny title model is in the Nix
  extraModels patch, so it survives even if llama-swap is mid-load)
