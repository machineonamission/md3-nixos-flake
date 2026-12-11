# GitHub CLI, systemwide: root, every user, and the M2 agent all use the
# same stock nixpkgs `gh`. There is no NixOS programs.gh module, and
# home-manager's programs.gh is deliberately NOT used:
#
#   * any Nix-managed ~/.config/gh (settings/credentials → store symlinks,
#     or GH_CONFIG_DIR pointing at /etc) turns `gh auth login`/`gh auth
#     refresh` into a read-only-filesystem failure. Melody oauths/refreshes
#     by hand and that must just work, so ~/.config/gh stays a plain
#     writable directory owned by her.
#   * /etc/gitconfig wires `gh auth git-credential` as the github.com
#     credential helper for every user (modules/programs/git/git.nix), so
#     gh's login is also git's auth, agent included (its shells run as melody).
{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.gh ];
}
