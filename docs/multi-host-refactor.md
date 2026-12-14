# Multi-host refactor plan (2026-12-09)

Goal: one repo, standard multi-system layout, agenix secrets, domain-based
endpoints with llama-swap auth, less-hacky opencode packaging. Future hosts
(native NixOS MelTab1, MelLaptop5, MelServer3, satellites) must be one new
directory + one flake-output line.

## 1. Flake topology: ONE flake, per-host `nixosConfigurations`

The standard pattern (NixOS wiki / common dotfiles practice): single repo,
single flake, `nixosConfigurations.<hostname>` outputs, shared `modules/`
imported per host. No git submodules, no flake-per-machine. Multiple flakes
only pay off when machines need *different nixpkgs pins* or you publish a
reusable library — not the case here.

```
flake.nix                # inputs (all portable) + nixosConfigurations + homeManagerModules
hosts/
  meldesktop3/
    configuration.nix    # host-specific imports on top of modules/default.nix
    hardware-configuration.nix
  mellaptop5/            # was wsl/ (nested flake deleted once inputs are portable)
    configuration.nix
    home.nix
modules/                 # shared, unchanged structure (+ roles/ if needed)
home/                    # per-user home-manager files
secrets/                 # *.age ciphertext (see §2)
```

`flake.nix` outputs:
- `nixosConfigurations.MelDesktop3`, `.MelLaptop5` — and later `.MelTab1`,
  `.MelServer3`, `.MelSat-*`: each is ~10 lines (host config dir + shared
  modules + home-manager wiring).
- `homeManagerModules.opencode` — the shared HM module for non-NixOS hosts
  (tablet on Arch) so it imports the module instead of a `flake=false`
  path grab.

### Portability fixes required for the nested `wsl/` flake to die
Flake inputs are fetched eagerly on every machine, so every root input must
be fetchable everywhere:
- `llama-cpp-ruby` (now `rama`): `git+file:~/Projects/ruby-llamacppfork` →
  `github:ruriww/llama.cpp?ref=main` (public; nix-compat merged upstream).
  The llama.cpp source tree is all `helpers.nix` needs.
- `opencode-llama`: private `github:machineonamission/opencode-llama` —
  needs a nix GitHub token on each machine (see open question).
- Everything else is already GitHub/http.

Tablet: `tablet-home` flake keeps existing (Arch, standalone HM is correct)
but its input becomes `md3-nixos-flake` (fix the stale `nixos-v4` name) with
`flake = true`, importing `homeManagerModules.opencode`.

## 2. Secrets: agenix

- `nix-community/agenix` flake input; `age` nixos module + HM module.
- `secrets/*.age` committed here (public repo = fine: ciphertext only);
  age private keys live ONLY at `/etc/age/<host>.key` (or
  `~/.ssh/id_ed25519`), never in git. New machine: copy one key file.
- `secrets.nix` (in repo, plaintext — it's just recipient pubkeys) declares
  which hosts/users can open which secret; adding a machine = add pubkey +
  `agenix -r` re-encrypt.
- Secrets inventory:
  - `home-assistant-token`, `ha-mcp-url` (opencode MCP) — HM agenix →
    `~/.config/opencode/secrets/<name>` (same paths settings.nix already uses)
  - `m2-git-identity` (the GitHub App .pem) → `~/.config/m2-git/identity.pem`
  - `llama-swap-key` (NEW: apiKeys on the public endpoint) → nixos secret,
    `EnvironmentFile`/`LoadCredential` on the llama-swap unit; config uses
    `apiKeys: ["${env.LLAMA_SWAP_KEY}"]`
  - `opencode-server-password` (NEW: declarative, replaces runtime
    `opencode service set`) → HM web service `environmentFile`
- `hf` token stays as-is (`~/.cache/huggingface/token` LoadCredential) for
  now; can move to agenix later.

## 3. Endpoints & auth

- llama-swap: `apiKeys` enabled (env macro); desktop plugin + OpenCode
  providers + HA all send the key. Consumers to update together:
  - `providers.nix` llama-swap block: `https://llama-swap.melhome.me/v1` +
    `apiKey = {file:...secrets/llama-swap-key}`
  - `llama-plugin.nix`: host `127.0.0.1` (runs on the desktop) + key from
    plugin options
  - HA `local_openai` config entry: base `http://192.168.0.3:9930/v1` →
    `https://llama-swap.melhome.me/v1` + Bearer key (HA REST API edit)
  - NPM host `llama-swap.melhome.me`: needs TLS enabled (check cert in NPM)
- OpenCode serve: already proxied at opencode.melhome.me (NPM → :4096);
  make the server password declarative + enforced; keep `service.json →
  service-prod.json` tmpfiles hack.
- Kill LAN IPs: strata provider → desktop-only + `127.0.0.1`; comments fixed.
  Off-LAN: desktop-only providers disappear, remote ones are domains → works
  from anywhere.

## 4. opencode packaging

- Bump tag to **v2.5.1** (root + wsl flakes in lockstep; desktop-app version
  match for the WSL connector).
- Workaround audit at v2.5.1 (facts from upstream tree):
  - W1 node_modules FOD hash: upstream `hashes.json` STILL wrong at v2.5.1 →
    keep override, but make bumping painless: move the pin to
    `modules/llm/opencode/hashes.json` + `scripts/update-opencode.sh <tag>`:
    sets tag, `nix flake update opencode`, tries a pure build, on hash
    mismatch captures `got: sha256-…` and writes the pin, rebuilds. One
    command per bump, no hand-editing.
  - W2 schema gen: upstream still ships no `passthru.jsonschema` → keep
    (it's 4 lines).
  - W3 desktop CLI staging: re-check build.ts at 2.5.1; keep if still needed.
  - W4/W5 audio patches: ours, keep (candidates to upstream later).
  - M² identity wrapper: keep (it's the design, not a hack).
- HM wiring: already on `programs.opencode` (`settings` +
  `validateFiles.config`). Adopt upstream options further: `web.enable` +
  `web.extraArgs`/`environmentFile` to replace custom serve.nix (keep the
  `--service` flag + tmpfiles symlink in extraArgs/rules); consider
  `programs.opencode.context` instead of the hand-rolled AGENTS.md
  xdg.configFile entry.

## 5. Verification

- `nix flake check` + `nixos-rebuild build --flake .` (both hosts; modules/llm
  rule: real build, not just eval).
- drvPath rule: MelDesktop3 toplevel must be unchanged by the pure-refactor
  commits (only opencode tag bump + endpoint/auth commits may change it —
  expected, documented).
- agenix: build with dummy recipients; deploy + re-encrypt for real keys done
  by Melody (needs root/keys).
- llama-swap auth: `curl` with/without key against localhost:9930 in a test
  unit or live after deploy.
- HA voice: test `ask.sh` after endpoint/key switch.

## Out of scope (this session)
MelTab1/MelLaptop5 native installs, MelServer3 nixos migration, satellites —
the layout just needs to make them a new `hosts/<name>/` dir + one outputs line.
