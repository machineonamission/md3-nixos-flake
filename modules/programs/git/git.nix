# System git: /etc/gitconfig, one identity for every user (root included).
# The M2 agent overrides the identity per-shell with GIT_CONFIG_* env in the
# wrapped opencode binary (modules/llm/opencode/package.nix); its own shell
# (SSH, konsole, …) stays Melody's.
#
# Home-manager deliberately does NOT manage git or gh:
#   * ~/.gitconfig must stay a plain writable file — `gh auth login/refresh`
#     writes the global git config itself and dies with a "read-only file
#     system" error when home-manager made ~/.gitconfig a store symlink.
#     (Caught 2026-12-11; this is why programs.git.settings.user used to be
#     threaded from here into HM and now simply lives here.)
#   * ~/.config/gh must stay writable for the same reason (modules/programs/gh.nix).
#
# GitHub auth for every git operation, including the agent's: Melody's
# `gh auth login` (token in ~/.config/gh/hosts.yml, refreshed with
# `gh auth refresh`), wired as the credential helper for all users below.
# The old M2 GitHub App credential path (m2gh / git-credential-m2app) is
# retired as buggy — see M2-GIT-GITHUB.md.
{ pkgs, ... }:
{
  programs.git = {
    enable = true;
    config = {
      # one identity systemwide
      user.name = "Melody";
      user.email = "machineonamission@gmail.com";
      # refuse to guess user@host when no identity resolves (the GIT_CONFIG_*
      # env the opencode wrapper injects counts as config, so agent commits
      # satisfy this with M²'s identity)
      user.useConfigOnly = true;
      # gh's oauth is THE credential for github.com, for everyone including
      # root and the agent (which runs as melody). If gh is unauthenticated
      # the push fails loudly instead of prompting for a password.
      credential."https://github.com".helper = "!${pkgs.lib.getExe pkgs.gh} auth git-credential";
      # was in home/melody.nix before moving git systemwide (NTFS-ish mounts
      # report bogus exec bits); harmless elsewhere — git simply stops
      # tracking chmod ±x as content changes.
      core.fileMode = false;
    };
  };
}
