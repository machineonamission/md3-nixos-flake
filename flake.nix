{
  description = "Melody's machines: NixOS system + home-manager config, one flake, one host per nixosConfiguration";

  # Every input must be fetchable from EVERY machine (flake inputs are
  # fetched eagerly, even ones a given host never builds): no git+file paths,
  # ever. Private GitHub inputs need a read-only PAT in ~/.netrc (see
  # README.md "New machine").
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # alias (the old `nixpkgs = nixpkgs-unstable;` shorthand was accepted
    # historically; current nix wants an explicit follows)
    nixpkgs.follows = "nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Declarative flatpaks (Spotify: pkgs.spotify was removed in 26.11).
    nixos-flatpak.url = "github:gmodena/nix-flatpak/latest";
    # NixOS-as-a-WSL-distro support for MelLaptop5 (systemd shim, /etc/wsl.conf,
    # WSL interop, GPU driver libs).
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Secrets: age-encrypted files committed in ./secrets, decrypted at
    # activation. Recipients live in ./secrets.nix; private keys never in git.
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # opencode CLI + desktop app from upstream's own flake (nixpkgs lags several
    # releases; and we need to match the Windows desktop app's version for the
    # WSL connector on MelLaptop5). Bump with scripts/update-opencode.sh <tag>.
    # No nixpkgs follows on purpose: upstream's node_modules FOD hash is only
    # valid for the Bun in its own pinned nixpkgs (anomalyco/opencode#59882).
    # Wired up in modules/llm/opencode/.
    opencode.url = "github:anomalyco/opencode/v2.5.1";
    # llama.cpp from source, tracking master (nixpkgs lags weeks behind new
    # model architectures). Built with upstream's own .devops/nix expression on
    # pkgs-llama (modules/llm/llama-swap/helpers.nix). Bump:
    # `nix flake update llama-cpp` (full CUDA rebuild). Not a flake on purpose:
    # its flake pulls flake-parts and its own nixpkgs, and we only need the
    # source tree.
    llama-cpp = {
      url = "github:ggml-org/llama.cpp/v1.1.1";
      flake = false;
    };
    # The ruby-llama fork (tiered MoE runtime for Qwen3.8-Flash-Next), straight
    # from ruriww's main — flake.lock pins the current HEAD at `nix flake
    # update llama-cpp-ruby`, so "latest commit" without losing reproducibility.
    # Built the same way as `llama-cpp`, installed as ruby-llama-* so it
    # coexists (modules/llm/llama-swap/helpers.nix).
    # PRIVATE repo (Melody's account is a collaborator): every machine needs a
    # CLASSIC PAT with `repo` scope in ~/.netrc (and /root/.netrc for rebuilds).
    # Fine-grained PATs do NOT work here: they cannot reach repos owned by
    # someone else, only repos of the token's resource owner. See README.md.
    # TEMP (2026-12-09): back to the local checkout until the netrc PAT exists
    # on this machine — same source tree, zero build churn. Switch by replacing
    # the url with: "github:ruriww/llama.cpp?ref=main", then `nix flake update
    # llama-cpp-ruby`.
    llama-cpp-ruby = {
      url = "git+file:///home/melody/Projects/ruby-llamacppfork?ref=main";
      flake = false;
    };
    # OpenCode plugin for live llama-swap model discovery (limits, caps,
    # effort variants, audio listen MCP) -> modules/llm/opencode/llama-plugin.nix.
    # PUBLIC repo; every machine (desktop/laptop/tablet) runs it, so the model
    # list is discovered from llama-swap, never hardcoded in opencode.json.
    # Bump: `nix flake update opencode-llama`.
    opencode-llama = {
      url = "github:Machine-Squared/opencode-llama?ref=main";
      flake = false;
    };
    # Strata (https://github.com/Niko1221/Strata): RAM/SSD-tiered runtime for
    # Qwen3.8-Flash-Next. Only its source tree is used: the engine is built by
    # modules/llm/llama-swap/helpers.nix (its own CUDA 13.0 recipe, so not the
    # pkgs-llama-default 13.5) and its Python server fronts it as a llama-swap
    # `cmd` profile (models.nix: Qwen3.8-Flash-Next-Strata). Upstream has no
    # Nix package. Bump: `nix flake update strata` (engine rebuild).
    strata = {
      url = "github:Niko1221/Strata/v0.2.29";
      flake = false;
    };
  };

  outputs =
    inputs@{ nixpkgs-unstable, self, ... }:
    let
      system = "x86_64-linux";

      # Separate CUDA-enabled package set, so cudaSupport doesn't change (and
      # un-cache) every other package. Only the llama module uses it.
      pkgs-llama = import nixpkgs-unstable {
        inherit system;
        config = {
          allowUnfree = true;
          cudaSupport = true;
          cudaCapabilities = [ "12.0" ];
          nvidia.acceptLicense = true;
        };
      };

      # Upstream's opencode flake, shared by every host that builds opencode
      # itself (desktop + WSL laptop). modules/llm/opencode/package.nix wraps it.
      opencodePkgs = inputs.opencode.packages.${system};

      # One host = one directory under ./hosts + one line here. sharedModules
      # every host wants (agenix) is wired here so a new host cannot forget it.
      mkSystem =
        { modules }:
        nixpkgs-unstable.lib.nixosSystem {
          inherit system;
          # `self` is deliberately NOT in specialArgs: a module forcing self
          # would recurse into the very toplevel being built.
          specialArgs = {
            inherit
              inputs
              pkgs-llama
              opencodePkgs
              ;
          };
          modules = [ inputs.agenix.nixosModules.default ] ++ modules;
        };
    in
    {
      # MelDesktop3: the x64 desktop. Boot modes (normal/saver/igpu/headless)
      # are specialisations of it (modules/modes/specialisations.nix), so a
      # single nixos-rebuild builds them all.
      nixosConfigurations.MelDesktop3 = mkSystem {
        modules = [
          ./hosts/meldesktop3/configuration.nix
          inputs.nixos-flatpak.nixosModules.nix-flatpak
          inputs.home-manager.nixosModules.home-manager
        ];
      };

      # MelLaptop5: HP OMEN gaming laptop, Windows 11 host, NixOS under WSL2
      # (until it gets a native install). CLI-only: no desktop, no local
      # llama-swap — the models come over https://llama-swap.melhome.me.
      nixosConfigurations.MelLaptop5 = mkSystem {
        modules = [
          inputs.nixos-wsl.nixosModules.default
          ./hosts/mellaptop5/configuration.nix
          inputs.home-manager.nixosModules.home-manager
        ];
      };

      # MelTab1 (Surface, Arch + occamy): consumes this repo from its own
      # standalone home-manager flake (~/Projects/tablet-home). It builds the
      # same generated ~/.config/opencode by importing this module:
      #   programs/imports = [ inputs.m2.homeManagerModules.opencode ]
      #   m2.opencode.host = "tablet"; (+ llamaPlugin + package from its own inputs)
      # Same for any future host that isn't NixOS.
      homeManagerModules.opencode = ./modules/llm/opencode/hm-module.nix;
      homeManagerModules.default = self.homeManagerModules.opencode;
    };
}
