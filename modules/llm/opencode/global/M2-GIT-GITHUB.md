# M² Git & GitHub Setup

Commit identity and GitHub auth conventions for the M² agent. Keep current.

## Commit identity (author)
- name: `M²` (or `Machine Squared`)
- email: `machineonamission+machinesquared@gmail.com` — the **verified** Gmail alias. Do NOT use `machineonamission.me` emails (they triggered GitHub's anonymous-account suspension).
- Set as **local** git config per repo (never global) so it never clobbers Melody's global `Melody` / machineonamission@gmail.com identity:
    ```
    git config user.name "M²"
    git config user.email "machineonamission+machinesquared@gmail.com"
    ```

## GitHub auth (push / fork / PR)
- All pushes go via the personal `gh` account (`machineonamission`, Melody) — active in the keyring, scopes `repo`, `read:org`, `gist`, `workflow`.
- Git credentials: the gh credential helper, wired by home-manager
  (`programs.gh.gitCredentialHelper.enable` → `~/.config/git/config` calls
  `gh auth git-credential`). Just `git push` — no env vars, no token juggling.
  The helper resolves the token from the gh keyring on every call.
- `GH_TOKEN=<token>` still works for the **gh CLI** itself (queries, PRs, repo mgmt),
  but is not needed — the keyring is used by default.
- Routing: every repo (personal `machineonamission/*` and the `Machine-Squared` org) pushes via the personal account.
- Pushes touching `.github/workflows/**` need the `workflow` scope. If GitHub
  rejects with "refusing to allow an OAuth App to create or update workflow
  ... without `workflow` scope", re-auth: `gh auth refresh --hostname github.com --scopes workflow`.
- Do NOT re-add `credential.helper = gh auth git-credential` to `~/.gitconfig` — without
  the `!` prefix it tries to exec `git credential-gh` (fails). The HM config does it right.
- Do NOT use `~/.git-credentials` for github.com — the `store` helper would go stale
  against the keyring. It was removed 2026-12-01 for exactly this reason.

## Current status (2026-12-01)
- The separate bot account was suspended by GitHub (anonymous-account crackdown) and is gone. Everything now goes through the personal `machineonamission` account.
- Commit as `M²` / `machineonamission+machinesquared@gmail.com`, push via the personal `gh` account.
- Identity = per-repo `user.name`/`user.email` only. Credentials are shared (one gh keyring);
  which account pushes is decided by the token's owner, which is always `machineonamission`.

## Rules
- Never write raw tokens to files, config, or memory.
- No `machineonamission.me` emails anywhere (use the Gmail `+machinesquared` alias).
