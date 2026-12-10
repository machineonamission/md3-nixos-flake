# M2 GitHub App git auth — app `m-machine-squared` (id 6048344), owned by
# machineonamission. Usage rules for the agent: see
# modules/llm/opencode/global/M2-GIT-GITHUB.md.
#
# Installs:
#   * git-credential-m2app — git credential helper. Mints repo-scoped
#     installation tokens on demand. Only answers inside OpenCode-spawned
#     shells (M2_AGENT=1, exported by the wrapped opencode binary — see
#     modules/llm/opencode/default.nix), so Melody's own pushes never touch it.
#   * m2gh — gh CLI wrapper authenticated as the app (GH_TOKEN injection).
#
# App private key: ~/.config/m2-git/identity.pem, mode 0600, created by hand.
# NEVER commit it and NEVER copy it into the nix store (world-readable, and
# this repo is public). Token cache: $XDG_RUNTIME_DIR/m2-git-credential
# (tmpfs, 0700) — never on persistent disk.
#
# Installations: machineonamission → 188779651; Machine-Squared → 188779719.
{ pkgs, ... }:
let
  subst =
    text:
    builtins.replaceStrings
      [ "@LIB@" "@BINPATH@" "@OPENSSL@" "@CURL@" "@JQ@" "@GH@" ]
      [
        (builtins.toString m2AppLib)
        (pkgs.lib.makeBinPath [
          pkgs.coreutils
          pkgs.git
        ])
        (pkgs.lib.getExe pkgs.openssl)
        (pkgs.lib.getExe pkgs.curl)
        (pkgs.lib.getExe pkgs.jq)
        (pkgs.lib.getExe pkgs.gh)
      ]
      text;

  # Sourced library (writeShellScript just wraps with a harmless shebang).
  m2AppLib = pkgs.writeShellScript "m2-app-lib.sh" (subst (builtins.readFile ./m2-git-app/lib.sh));

  gitCredentialM2app = pkgs.writeShellScriptBin "git-credential-m2app" (
    subst (builtins.readFile ./m2-git-app/git-credential-m2app.sh)
  );

  m2gh = pkgs.writeShellScriptBin "m2gh" (subst (builtins.readFile ./m2-git-app/m2gh.sh));
in
{
  home.packages = [ m2gh ];

  programs.git.settings = {
    # Helper chain for github.com (git asks in order, first answer wins):
    #   1. ""       — reset: ignore any inherited helper (e.g. a global
    #                 `credential.helper = store`, which would serve stale
    #                 plaintext tokens ahead of everything else).
    #   2. app      — M2 GitHub App, only inside OpenCode shells (M2_AGENT=1).
    #   3. gh       — Melody's personal gh keyring, for her own pushes.
    # The trailing space after a `!command` is required by git config syntax.
    credential."https://github.com".helper = [
      ""
      "!${gitCredentialM2app}/bin/git-credential-m2app "
      "!${pkgs.lib.getExe pkgs.gh} auth git-credential"
    ];
    # Refuse commits with no explicit identity (system config supplies
    # Melody's; the wrapped opencode binary supplies M²'s via GIT_CONFIG_*
    # env — see modules/llm/opencode/default.nix; Claude Code sets its own).
    user.useConfigOnly = true;
    # git only forwards `path=` to credential helpers when useHttpPath is
    # true — without it the m2app helper never sees the repo (only
    # protocol+host reach it) and silently abstains, so every push fell
    # through to Melody's gh token. Caught 2026-12-10.
    credential."https://github.com".useHttpPath = true;
  };
}
