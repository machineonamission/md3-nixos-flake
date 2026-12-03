# M² Git & GitHub Setup

Git identity, auth, and push-permission rules for the M² agent. Keep current.

## The rule

`git blame` must always answer "who wrote this line?" unambiguously: **Melody**,
**M²**, or **Claude**. Identity comes from the commit *author* (set via git
config), never from whose credentials pushed.

## Commit identity (author)

| Who | `user.name` | `user.email` |
|---|---|---|
| Melody | `Melody` | `machineonamission@gmail.com` (system default) |
| M² | `M²` | `364576921+m-machine-squared[bot]@users.noreply.github.com` (the app's bot account — GitHub links these commits to it, app avatar) |
| Claude | `Claude` | `noreply@anthropic.com`, plus `Co-Authored-By: Claude <noreply@anthropic.com>` trailer (Claude Code's default — never rebrand it as M²) |

- M² sets its identity as **local** config in every repo it works in (never
  global, so Melody's default is never clobbered):
  ```
  git config user.name "M²"
  git config user.email "364576921+m-machine-squared[bot]@users.noreply.github.com"
  ```
- NEVER use `machineonamission+machinesquared@gmail.com` as an author — that
  alias is still attached to the permanently-banned ghost user
  `m2-machine-squared`, so GitHub attributes such commits to the ban. Also no
  `machineonamission.me` emails. Never commit under Melody's identity; never
  let Claude commit under M²'s.
- `user.useConfigOnly = true` is set — a commit with no explicit identity fails
  loudly instead of guessing.

## Auth: the M² GitHub App (`m-machine-squared`, id 6048344)

Everything M² does on GitHub authenticates as the app, NOT Melody's personal
gh account. Two installations: `machineonamission` (user) and
`Machine-Squared` (org), both "all repositories".

- **Pushes**: `git push` — the `git-credential-m2app` credential helper
  (installed by `home/m2-git-app.nix`) mints a repo-scoped installation token
  (1 h) on demand and never writes it to persistent disk (tmpfs cache only).
  The helper answers only for repos opted in with:
  ```
  git config m2.appauth true
  ```
  Set that once per repo when you first work in it (alongside the identity
  config above). Without it the helper stays silent and the push would go
  through Melody's gh keyring — which M² must NOT happen: opt in first, then
  push.
- **API** (PRs, issues, repo creation, metadata): `m2gh` — same wrapper idea,
  injects an installation token into `GH_TOKEN`:
  ```
  m2gh api /orgs/Machine-Squared/repos -f name=foo -f private=true
  M2GH_ACCOUNT=machineonamission m2gh api ...
  ```
- Plain `gh` = Melody's personal account. M² does not use it for anything that
  touches GitHub.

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
- App private key: `~/.config/m2-git/identity.pem` (mode 0600, owner melody).
  Created by hand; **never** committed, **never** copied into the nix store or
  anything declarative. If it must move to another machine, copy it by hand.
- Installation tokens: ephemeral, tmpfs-cached (`$XDG_RUNTIME_DIR/m2-git-credential`).
  Never print them, never write them to files/logs/config/memory.
- Any secret (tokens, keys, .pem): keep on device, reference by path, never
  inline in configs that could sync. If a secret ever lands in a commit,
  treat it as burned: revoke/rotate first, then scrub history.
- `*.pem` is in this repo's `.gitignore`.

## Plumbing (all in nixos-v4, applied by rebuild)

- `home/m2-git-app.nix` + `home/m2-git-app/`: the credential helper, `m2gh`,
  and the `credential."https://github.com".helper` chain
  (`""` reset → app helper → `gh auth git-credential` fallback for Melody).
- `programs.gh.gitCredentialHelper.enable = false` — replaced by the chain
  above. The old `credential.helper = store` in `~/.gitconfig` and plaintext
  `~/.git-credentials` were removed 2026-12-03 (stale personal token was in
  there; backups in `/tmp/opencode/backups-2026-12-03/`).
- `modules/programs/git.nix`: `/etc/gitconfig` (Melody) + `/etc/git-m2.conf`
  (M² identity available to root).

## Troubleshooting

- Helper silent, push prompts for password → repo missing `m2.appauth true`.
- `m2-app: cannot read app key` → `~/.config/m2-git/identity.pem` missing or
  unreadable; fix mode/path.
- Token weirdness / revoked app → `rm -rf "$XDG_RUNTIME_DIR/m2-git-credential"`.
- App was never installed or lost access: check
  `https://github.com/settings/installations` /
  `https://github.com/organizations/Machine-Squared/settings/installations`.
- GitHub's web UI may show M²'s commits with Melody's avatar (Gmail alias is
  verified on her account) — git blame and the author email remain the truth.

## Status (2026-12-03)

- App `m-machine-squared` live on both accounts; end-to-end push + repo
  creation verified via `Machine-Squared/m2-app-auth-test` (created then
  deleted… deletion returned 403 — app lacks repo-admin, so that throwaway
  private repo may still exist and can be deleted by Melody).
- Personal gh keyring still exists for Melody's own use only.
- Tablet (`~/Projects/tablet-home`) not yet wired: needs the same
  `m2-git-app.nix` module + a hand-copied `identity.pem`.
