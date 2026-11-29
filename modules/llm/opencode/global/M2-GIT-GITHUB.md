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
- All pushes go via the personal `gh` account (`machineonamission`, Melody) — active in the keyring, has `repo` scope.
- Env vars:
    - `GH_TOKEN=<token>` → authenticates the `gh` **CLI** (queries, PRs, repo mgmt)
    - `M2_SQUARE_TOKEN=<token>` → `git` uses it as the password for `https://github.com` (pushes/commits)
- Routing: every repo (personal `machineonamission/*` and the `Machine-Squared` org) pushes via the personal account:
    ```
    M2_SQUARE_TOKEN=$(gh auth token) git push
    ```
  Uses the active account from the keyring — no separate token needed.
- The `gh auth git-credential` helper is broken in this gh version; use the env-var method above.

## Current status (2026-11-09)
- The separate bot account was suspended by GitHub (anonymous-account crackdown) and is gone. Everything now goes through the personal `machineonamission` account.
- Commit as `M²` / `machineonamission+machinesquared@gmail.com`, push via the personal `gh` account.

## Rules
- Never write raw tokens to files, config, or memory.
- No `machineonamission.me` emails anywhere (use the Gmail `+machinesquared` alias).
