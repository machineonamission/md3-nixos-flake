# MelDesktop3 host entry point (x64 desktop, NVIDIA RTX 4070 Ti Super).
# Everything shared lives in ../../modules; this file only picks the host.
{ inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    # nix-flatpak's HM module follows the system's services.flatpak.enable,
    # so it is a no-op in headless mode.
    sharedModules = [
      inputs.nixos-flatpak.homeManagerModules.nix-flatpak
      inputs.agenix.homeManagerModules.age
    ];
    users.melody.imports = [
      ../../home/melody.nix
      ../../home/m2-git-app.nix
      ../../home/spotify.nix
      ../../modules/system/hm-secrets.nix # agenix: ~/.config/opencode/secrets/* + m2-git identity.pem
    ];
  };

  environment.variables.MEMINI_HOME = "personal/melody";

  # nix-ld with a big library set + the `run-portable` wrapper (modules/compat/portable.nix).
  programs.portableApps.enable = true;

  # agenix: private age key (never in git) for this host — see secrets.nix.
  age.identityPaths = [ "/etc/age/MelDesktop3.key" ];

  # Do NOT bump this on upgrades; it pins stateful defaults to the install release.
  system.stateVersion = "26.11";
}
