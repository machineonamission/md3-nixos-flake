# /etc/gitconfig (root + all users); home/melody.nix reuses this identity.
{
  programs.git = {
    enable = true;
    config = {
      user.name = "Melody";
      user.email = "machineonamission@gmail.com";
    };
  };
  # M2 identity — the M2 agent's commit authorship (per-repo override exists
  # too; see modules/llm/opencode/global/M2-GIT-GITHUB.md). Email is the app's
  # own bot noreply address so GitHub links M2 commits to the bot account
  # (NOT Melody's, NOT the banned m2-machine-squared ghost user).
  environment.etc."git-m2.conf".text = ''
    [user]
      name = M²
      email = 364576921+m-machine-squared[bot]@users.noreply.github.com
  '';
}
