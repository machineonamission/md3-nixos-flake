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
  # too; see modules/llm/opencode/global/M2-GIT-GITHUB.md). Email must stay a
  # verified Gmail alias so git blame distinguishes M2 from Melody on GitHub.
  environment.etc."git-m2.conf".text = ''
    [user]
      name = M²
      email = machineonamission+machinesquared@gmail.com
  '';
}
