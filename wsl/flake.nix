# NixOS on the Windows laptop (WSL2) — thin host flake.
#
# Nested flake ON PURPOSE: the repo's root flake pins `llama-cpp-ruby` and
# `opencode-llama` to `git+file:///home/melody/...` paths that only exist on
# the desktop, and flake inputs are all-or-nothing — the root flake can't even
# be evaluated on another machine. This flake declares its own inputs and
# takes the config repo as a `flake = false` *source tree*, so the root
# flake.nix is never fetched or evaluated here. (Same trick the tablet uses:
# ~/Projects/tablet-home consumes this repo as `nixos-v4` with flake=false.)
#
# Build from the repo root (the clone on this machine — there is no
# /etc/nixos here; see README.md):
#
#   sudo nixos-rebuild switch --flake ./wsl#MelLaptop
#
# The m2-config path input tracks the working tree, so local edits are what
# you build — including uncommitted ones (nix just warns "Git tree is dirty").
# That is the point: iterate here without pushing.
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # NixOS-as-a-WSL-distro support: systemd activation shim, /etc/wsl.conf,
    # WSL interop, GPU driver libs.
    nixos-wsl.url = "github:nix-community/NixOS-WSL";
    # OpenCode CLI from upstream's own flake — SAME tag as the desktop root
    # flake, so both machines run the same version and the same M2 identity
    # wrapper (modules/llm/opencode/package.nix). Bump both together.
    opencode.url = "github:anomalyco/opencode/v2.5.0";
    # The shared config repo = this git repo, as a plain source tree at ../
    # (flake=false, see header). Relative to this flake's directory.
    m2-config = {
      url = "../";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs-unstable,
      home-manager,
      nixos-wsl,
      opencode,
      m2-config,
      ...
    }:
    {
      nixosConfigurations.MelLaptop5 = nixpkgs-unstable.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {
          inherit m2-config;
          opencodePkgs = opencode.packages.x86_64-linux;
        };
        modules = [
          nixos-wsl.nixosModules.default
          home-manager.nixosModules.home-manager
          ./configuration.nix
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              users.melody.imports = [
                ../modules/rustup
              ];
            };
          }
        ];
      };
    };
}
