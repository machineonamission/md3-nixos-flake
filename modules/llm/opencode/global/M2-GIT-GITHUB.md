# M² Git & GitHub Setup

Git identity, auth, and push-permission rules for the M² agent. Keep current.

## The rule

`git blame` must always answer "who wrote this line?" unambiguously: **Melody**,
**M²**, or **Claude**. Identity comes from the commit *author* (set via git
config), never from whose credentials pushed. Pushes authenticate as Melody's
`gh` — that is auth, not authorship.

## Commit identity (author)

| Who | `user.name` | `user.email` |
|---|---|---|
| Melody | `Melody` | `machineonamission@gmail.com` (system default, /etc/gitconfig) |
| M² | `M²` | `364576921+m-machine-squared[bot]@users.noreply.github.com` (the app's bot account — GitHub links these commits to it, app avatar) |
| Claude | `Claude` | `noreply@anthropic.com`, plus `Co-Authored-By: Claude <noreply@anthropic.com>` trailer (Claude Code's default — never rebrand it as M²) |

- **Never set `user.name`/`user.email` anywhere** — not global, not per-repo.
  The wrapped `opencode` binary (`modules/llm/opencode/package.nix`) exports
  `GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_*`/`GIT_CONFIG_VALUE_*` with M²'s identity
  into every shell it spawns, which outranks all config files. Melody's own
  shells never have it, so they stay hers. Setting it per-repo used to be the
  scheme and it clobbered *her* CLI commits in those repos (fixed 2026-12-06).
- Check what you'll commit as: `git config user.name` inside an OpenCode shell
  must print `M²`. If it prints `Melody` (a context outside the wrapped
  binary, e.g. root shells), set the identity per-command instead of on disk:
  `GIT_AUTHOR_NAME="M²" GIT_AUTHOR_EMAIL=… GIT_COMMITTER_NAME="M²" GIT_COMMITTER_EMAIL=… git commit …`
- NEVER use `machineonamission+machinesquared@gmail.com` as an author — that
  alias is still attached to the permanently-banned ghost user
  `m2-machine-squared`, so GitHub attributes such commits to the ban. Also no
  `machineonamission.me` emails. Never commit under Melody's identity; never
  let Claude commit under M²'s.
- `user.useConfigOnly = true` is set — a commit with no explicit identity fails
  loudly instead of guessing (the env config counts as config).

## Auth: Melody's `gh` (systemwide), for everything

The M² GitHub App credential path (`m2gh`, `git-credential-m2app`,
`M2_AGENT`, installation tokens) is **retired 2026-12-11 — it was buggy**.
One mechanism now:

- `gh` is installed systemwide (`modules/programs/gh.nix`); Melody's personal
  oauth lives in `~/.config/gh/hosts.yml`, created/refreshed by hand with
  `gh auth login` / `gh auth refresh -h github.com -s <scopes>`.
- `/etc/gitconfig` (`modules/programs/git/git.nix`) sets
  `credential.https://github.com.helper = "!gh auth git-credential"` for
  **every** user — so `git push`/`git fetch` over https authenticate with
  Melody's gh token, agent included (the agent's shells run as melody).
- GitHub API work (`gh api`, PRs, issues, repo creation): plain `gh`. It acts
  as Melody's account. The permission table below still gates what M² may do
  with it — the account doing the push says nothing about who authored the
  commits, which is the part blame preserves.
- `~/.gitconfig` and `~/.config/gh` must stay plain writable files: they are
  deliberately **not** home-manager-managed, because `gh auth login/refresh`
  writes them itself and fails with "read-only file system" on Nix store
  symlinks. Never add `programs.git`/`programs.gh` back to home-manager.

## Push & repo-creation permission rules

| Target | M² may… |
|---|---|
| **Private** `machineonamission/*` repo | push freely |
| **Any** `Machine-Squared/*` repo | push freely (this is the org M² lives in — pushing there is the normal path when Melody isn't deeply involved) |
| **Public** `machineonamission/*` repo | push **only with Melody's explicit permission** |
| Create repo on `Machine-Squared` (private) | anytime, freely |
| Create repo on `Machine-Squared` (public) or under `machineonamission` (either visibility) | only with Melody's explicit permission |

When in doubt about a repo's visibility or whether Melody wants this push:
ask. Commit locally regardless — commits are cheap and reversible; pushes are
the gated step.

## Secrets: never to any remote, ever

- This repo (`machineonamission/md3-nixos-flake`) and most others are public.
- Any secret (tokens, keys, .pem): keep on device, reference by path, never
  inline in configs that could sync. If a secret ever lands in a commit,
  treat it as burned: revoke/rotate first, then scrub history.
- `*.pem` is in this repo's `.gitignore`.

## Plumbing (all in the md3-nixos-flake repo / ~/Projects/NIXOS, applied by rebuild)

- `modules/programs/git/git.nix`: `/etc/gitconfig` — Melody's identity,
  `user.useConfigOnly`, `core.fileMode = false`, and the gh credential
  helper for github.com, systemwide.
- `modules/programs/gh.nix`: `gh` in `environment.systemPackages`. No Nix
  management of `~/.config/gh` on purpose (see Auth above).
- `modules/llm/opencode/package.nix` `postFixup`: wraps the `opencode` binary
  to export M²'s git identity (`GIT_CONFIG_*`) into every shell OpenCode
  spawns. This is the whole agent-identity mechanism.
- No `programs.git`/`programs.gh` in home-manager (desktop `home/melody.nix`
  and `hosts/mellaptop5/home.nix`), none by design.

## Troubleshooting

- Push prompts for a password / "authentication required" → `gh auth status`;
  if the token is stale: `gh auth refresh -h github.com -s workflow` (add
  scopes as needed). If gh is entirely missing in a shell, the host wasn't
  rebuilt with `modules/programs/gh.nix`.
- "read-only file system" from `gh auth …` or `git config --global` →
  something made `~/.gitconfig`/`~/.config/gh` a store symlink again
  (`ls -l` them); the fix is to remove whatever Nix file manages them.
- `git commit` refuses "Please tell me who you are" → outside any config
  source; use the per-command `GIT_AUTHOR_*`/`GIT_COMMITTER_*` form above.
- GitHub's web UI may show M²'s commits with Melody's avatar (Gmail alias is
  verified on her account) — git blame and the author email remain the truth.

## Status (2026-12-11)

- New scheme live after rebuild: gh-auth-everywhere + env identity in OpenCode.
  The app path (`m2gh` etc.) is deleted from the flake; the
  `m-machine-squared` app (id 6048344) is still installed on GitHub and its
  bot email remains the M² author address — only the token-minting machinery
  is gone. Its private key was kept under `secrets/` in git history
  (agenix-managed) in case a future path needs it.
- Tablet (`~/Projects/tablet-home`) never had the app path; its git/gh setup
  is whatever that flake ships — revisit if it needs the same treatment.
