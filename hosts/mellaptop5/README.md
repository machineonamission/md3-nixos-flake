# MelLaptop5 — NixOS under WSL2 (HP OMEN, Windows 11 host)

NixOS running as a WSL2 distro, built from the **root** flake of this repo
(`nixosConfigurations.MelLaptop5` — the old nested `wsl/` flake is gone; the
root flake's inputs are all GitHub/git URLs now, so it evaluates anywhere).
Minimal by design: no desktop, no NVIDIA, no llama-swap — GPU models come from
`https://llama-swap.melhome.me` (auth via the `llama-swap-key` agenix secret),
so OpenCode works off the home LAN too.

## One-time setup (from PowerShell, in Windows)

```powershell
wsl --install-distro nixos-nixos-unstable   # or the store image you already use
```

Then inside the NixOS WSL shell:

```bash
git clone -b unified https://github.com/machineonamission/md3-nixos-flake ~/Projects/NIXOS
cd ~/Projects/NIXOS
# private flake inputs (ruriww/llama.cpp) need a classic PAT with `repo` scope
# in ~/.netrc — see the repo README ("Private flake inputs").
sudo nixos-rebuild switch --flake .#MelLaptop5   # first try may need
# --extra-experimental-features nix-command flakes until the system config sets them
```

(If the Windows OpenCode desktop app is installed, make sure its bundled CLI
version matches the flake's opencode tag — the WSL connector compares them and
shows "update" instead of "Ready" on mismatch. Bump the tag with
`scripts/update-opencode.sh`.)

Then from PowerShell: `wsl --shutdown` and reopen. That applies `/etc/wsl.conf`
(written by activation: default user `melody`, hostname) and boots systemd.

## Keys & secrets (agenix — nothing hand-copied)

```bash
cd ~/Projects/NIXOS
scripts/init-secrets.sh
```

It creates `~/.config/age/keys.txt`, installs `/etc/age/MelLaptop5.key`, and
tells you what's missing. To make the laptop a secret recipient, do the
`secrets.nix` dance (pubkey → add → `agenix -r` on the desktop → push → pull) —
until then agenix activation logs a warning and the opencode secrets simply
don't exist (HA MCP just fails to auth; nothing else breaks).

Everything else: SSH keys / `gh auth login` as usual. The M2 App `.pem` and the
opencode secrets arrive via agenix once the laptop is a recipient — do NOT
re-copy them by hand (agenix owns those paths and will symlink over them).

## Iterating

The laptop builds the root flake: local edits to the working tree are built
(nix warns "Git tree is dirty"), push to share. Rebuild:

```bash
cd ~/Projects/NIXOS
sudo nixos-rebuild switch --flake .#MelLaptop5
```

## Notes

- Systemd requires Windows 11 (WSL2). The store NixOS image runs it already.
- Windows interop works out of the box (`cmd.exe` from the shell).
- OpenCode on this host: same generated `~/.config/opencode` as the desktop and
  tablet (`m2.opencode.host = "wsl"`), same upstream build + M² git-identity
  wrapper (`modules/llm/opencode/package.nix`), and the **same
  opencode-llama plugin**: live llama-swap discovery against the public
  endpoint, no LAN IPs anywhere.
- The Windows OpenCode desktop's "Add WSL server" connector detects the CLI at
  exactly ONE path (`$HOME/.opencode/bin/opencode`, no PATH lookup), so
  `home.nix` symlinks the Nix-built binary there. No `opencode serve` unit
  needed — the connector starts its own server via that binary (it does not
  use the agenix-provisioned service state).
  Do NOT let the app's "Install OpenCode" button curl-install over the
  Nix-managed binary.
