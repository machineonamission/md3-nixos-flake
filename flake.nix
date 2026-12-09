{
  description = "Melody's NixOS desktop configuration (MelDesktop3)";

  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs = nixpkgs-unstable;
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Declarative flatpaks (Spotify: pkgs.spotify was removed in 26.11).
    nixos-flatpak.url = "github:gmodena/nix-flatpak/latest";
    # llama.cpp from source, tracking master (nixpkgs lags weeks behind new model
    # architectures). Built with upstream's own .devops/nix expression on pkgs-llama
    # (modules/llm/llama-swap/helpers.nix). Bump: `nix flake update llama-cpp`
    # (full CUDA rebuild). Not a flake input on purpose: its flake pulls flake-parts
    # and its own nixpkgs, and we only need the source tree.
    # opencode CLI + desktop app from upstream's own flake (nixpkgs lags several
    # releases). Pinned to a release tag; bump the tag, then `nix flake update opencode`.
    # No nixpkgs follows on purpose: upstream's node_modules FOD hash is only valid
    # for the Bun in its own pinned nixpkgs (anomalyco/opencode#59882).
    # Wired up in modules/llm/opencode/default.nix.
    opencode.url = "github:anomalyco/opencode/v2.5.0";
    llama-cpp = {
      url = "github:ggml-org/llama.cpp/v1.1.1";
      flake = false;
    };
    # The ruriww/llama.cpp fork (tiered MoE runtime for Qwen3.8-Flash-Next), built the
    # same way as `llama-cpp` but installed as ruby-llama-* so it coexists with it
    # (modules/llm/llama-swap/helpers.nix). The GitHub repo is
    # private and nix has no token, so this tracks the local checkout's committed
    # HEAD. Bump: `nix flake update llama-cpp-ruby` (full CUDA rebuild).
    llama-cpp-ruby = {
      # url = "github:machineonamission/llama.cpp/nix-compat";
      # 12-06: switch to "main" which tracks ruriww/llama.cpp (upstream), nix compat changes got merged!
      url = "git+file:///home/melody/Projects/ruby-llamacppfork?ref=main";
      flake = false;
    };
    # OpenCode plugin for live llama-swap model discovery (limits, caps,
    # effort variants) -> modules/llm/opencode/{llama-plugin.nix,default.nix}.
    # Private GitHub repo and nix has no token, so this tracks the local
    # checkout's committed HEAD (same trick as llama-cpp-ruby). Bump: commit +
    # push in ~/Projects/opencode-llama, then `nix flake update opencode-llama`.
    opencode-llama = {
      url = "git+file:///home/melody/Projects/opencode-llama?ref=main";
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
    inputs@{
      nixpkgs-unstable,
      home-manager,
      nixos-flatpak,
      ...
    }:
    {
      # One system; the saver / headless boot modes are specialisations of it
      # (modules/modes/specialisations.nix), so a single `nixos-rebuild` builds all three.
      nixosConfigurations.MelDesktop3 = nixpkgs-unstable.lib.nixosSystem {
        specialArgs = {
          inherit inputs;
          # Separate CUDA-enabled package set, so cudaSupport doesn't change (and
          # un-cache) every other package. Only the llama module uses it.
          pkgs-llama = import nixpkgs-unstable {
            system = "x86_64-linux";
            config = {
              allowUnfree = true;
              cudaSupport = true;
              cudaCapabilities = [ "12.0" ];
              nvidia.acceptLicense = true;
            };
          };
        };
        modules = [
          ./configuration.nix
          nixos-flatpak.nixosModules.nix-flatpak
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              # nix-flatpak's HM module follows the system's services.flatpak.enable,
              # so it is a no-op in headless mode.
              sharedModules = [ nixos-flatpak.homeManagerModules.nix-flatpak ];
              users.melody.imports = [
                ./home/melody.nix
                ./home/m2-git-app.nix
                ./home/spotify.nix
              ];
            };
          }
        ];
      };
    };
}
