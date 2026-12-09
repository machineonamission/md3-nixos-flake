# NixOS on WSL (the Windows laptop)

NixOS running as a WSL2 distro, built from this repo's *nested* `wsl/` flake
(see `flake.nix` header for why it isn't the root flake). Minimal by design:
no desktop, no NVIDIA, no llama-swap — the GPU models are served by the
desktop's llama-swap over the LAN (the OpenCode `llama-swap` provider in
`../modules/llm/opencode/providers.nix` points at `192.168.0.3`, so models
only work on the home LAN).

## One-time setup (from the NixOS WSL shell)

The `nixos-generate-config` output (`/mnt/c/Users/minec/nixos/`) can be
thrown away: under WSL there is no bootloader, the root fs is mounted by
Windows, and swap is Windows-managed — nixos-wsl handles all of it.

```bash
git clone -b oldllama https://github.com/machineonamission/md3-nixos-flake ~/Projects/NIXOS
cd ~/Projects/NIXOS
sudo nixos-rebuild switch --flake ./wsl#MelLaptop
```

(First rebuild may need `--extra-experimental-features nix-command flakes`
until the system config sets them.)

Then from PowerShell: `wsl --shutdown` and reopen. That applies
`/etc/wsl.conf` (written by the activation: default user `melody`, hostname)
and starts the system with systemd on the new generation.

## Copy the local bits (never in git)

The config is declarative except the things that must never be committed:

- `~/.config/opencode/secrets/` — `home-assistant-token`, `ha-mcp-url`
  (missing files degrade gracefully to ""; the HA MCP servers just don't auth)
- `~/.config/m2-git/identity.pem` — M2 GitHub App key (mode 0600); without it
  `m2gh` and app-token pushes don't work
- SSH keys / `gh auth login`, as on any fresh machine

## Iterating

`wsl/flake.nix` takes this repo at `../` as a path input, so a rebuild builds
**the current working tree**, uncommitted changes included (nix only warns
"Git tree is dirty"). Commit + push as usual to share; the desktop and tablet are
unaffected by anything under `wsl/`.

Rebuild:

```bash
cd ~/Projects/NIXOS
sudo nixos-rebuild switch --flake ./wsl#MelLaptop
```

## Notes

- Systemd requires Windows 11 (WSL2, store WSL). The preinstalled NixOS WSL
  image already runs with it.
- Windows interop works out of the box (`cmd.exe` from the shell);
  `wsl.useWindowsDriver = true` in configuration.nix adds the host OpenGL
  driver if a GUI app ever needs it.
- OpenCode on this host: same generated config as the desktop/tablet
  (`m2.opencode.host = "wsl"`), same upstream build + M² git-identity wrapper
  (`../modules/llm/opencode/package.nix`), but the opencode-llama plugin is
  off — the hand-written llama-swap provider talks to the desktop instead.
- The Windows OpenCode desktop's "Add WSL server" connector detects the CLI at
  exactly ONE path (`$HOME/.opencode/bin/opencode`, no PATH lookup), so
  `wsl/home.nix` symlinks the Nix-built binary there. No `opencode serve`
  unit needed — the connector starts its own server via that binary.
  It also compares versions: the distro's opencode must match the desktop
  app's bundled CLI or it shows "update" instead of "Ready" — bump the
  `opencode` tag in `wsl/flake.nix` (and the root flake) to match the app.
  Do NOT let the app's "Install OpenCode" button curl-install over the
  Nix-managed binary.
- `--flake ./wsl` paths are relative to where you run it: run from the repo root.
