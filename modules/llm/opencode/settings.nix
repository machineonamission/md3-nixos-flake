# settings.nix — the whole opencode.json, as a Nix value.
#
# Secrets are NOT in here: this repo is public and the generated file lands in
# the world-readable /nix/store. OpenCode substitutes `{file:<path>}` (and
# `{env:VAR}`) in any string when it loads the config (packages/core/src/config/
# variable.ts — covers provider settings AND plugin options), so values are read
# from `secrets` at runtime. Those files are agenix-managed
# (modules/system/hm-secrets.nix) — never hand-written.
#
# `flavor`: "desktop" | "tablet" | "wsl" (set by hm-module.nix from m2.opencode.host).
# Everything is shared byte-for-byte between machines EXCEPT the references
# and local plugins listed under `isDesktop` below — the tablet/wsl can't see
# /etc/nixos or the LLama-GUI checkout, and has no desktop-only local plugin.
#
# `version`: the opencode package's version (machines can run different ones:
# the desktop builds upstream's flake, the tablet nixpkgs'). Keys whose schema
# changed between versions branch on it, so each machine's config validates.
{
  lib,
  catalog,
  home,
  secrets,
  flavor ? "desktop",
  version,
  # path to the opencode-llama plugin (flake input, desktop); null = no plugin,
  # the llama-swap provider stays hand-written in providers.nix (tablet).
  llamaPlugin ? null,
  # runtime for the `listen` audio MCP server (see mcp.servers below); null on
  # the tablet, which has no plugin.
  bun ? null,
  ffmpeg ? null,
}:
let
  permissions = import ./permissions.nix { inherit home; };
  secret = name: "{file:${secrets}/${name}}";
  isDesktop = flavor == "desktop";
in
{
  # Tiered Flash-Next fork at xhigh (20k thinking cap); #high = the 12k-cap variant.
  model = "llama-swap/Qwen3.8-Flash-Next-Tiered#xhigh";
  default_agent = "M2.2 🛠️ Builder";
  username = "Melody";
  snapshots = true;
  formatter = true;
  warming = false;
  lsp = true;

  permissions = permissions.global;

  agents = permissions.agents // {
    # built-in title agent -> the tiny title models (device per mode; thinking off by default)
    title.model = {
      providerID = "llama-swap";
      model = "title";
    };
  };

  providers = import ./providers.nix {
    inherit
      lib
      secrets
      flavor
      ;
  };

  plugins = [
    "@plannotator/opencode"
    "opencode-tps-meter"
    "opencode-wakatime"
    "@mohak34/opencode-notifier"
    #"@upstash/context7-opencode"
    "@tarquinen/opencode-dcp@latest" # config: generated ~/.config/opencode/dcp.jsonc (dcp.nix)
    "@nandoblanco/opencode-local-search"
    "@nandoblanco/opencode-local-memory"
    "@nandoblanco/opencode-local-backup"
    # "opencode-models-discovery@latest" # only the llama-server provider uses it now
    "@machineonamission/opencode-resume" # resume interrupted turns from the composer; source: github.com/machineonamission/opencode-resume-plugin
    
  ] ++ [
    {
        package = "@machine-squared/llama-claw";
        options = {
           matchPackage = "@machine-squared/llama-claw";
            servers.llama-claw = {
                baseURL = "https://llama-swap.melhome.me/v1";
                apiKey = "{file:${secrets}/llama-swap-key}";
            };
        };
    }
  ];
  # llama-swap model discovery (limits, caps, effort variants) — replaces the
  # hand-written llama-swap provider from providers.nix on the desktop.
  ++ lib.optionals (llamaPlugin != null) [
    {
      # toString: a flake input carries sourceInfo metadata; the config schema
      # wants the plain store-path string.
      package = toString llamaPlugin;
      options = import ./llama-plugin.nix {
        inherit
          lib
          catalog
          flavor
          secrets
          ;
      };
    }
  ];

  # Extra instruction files, on top of the AGENTS.md files OpenCode finds itself
  # (global one + cwd up to ~, and nearby ones lazily when the read tool opens a file).
  # Relative names are searched from the cwd up to the project root, and EVERY match
  # is loaded. So no "CLAUDE.md" / "README.md" here: CLAUDE.md is the long-form doc
  # for Claude Code (1M context), much too big and Claude-flavored for local models
  # with ~160k. The CLAUDE.md fallback for dirs without AGENTS.md is off as well
  # (OPENCODE_DISABLE_CLAUDE_CODE_PROMPT, hm-module.nix).
  instructions = [
    "MACHINE-SQUARED.md"
    "${home}/.config/opencode/M2-GIT-GITHUB.md"
  ];

  # Native compaction is the LAST RESORT; DCP (dcp.nix) is the context manager.
  # It fires exactly at each model's limit.input (providers.nix: the real room for
  # the prompt), or when the server rejects a prompt as too long.
  compaction = {
    auto = true;
    buffer = 0;
  }
  # >= 2.4 writes a background summary from 60k tokens BELOW that point (PRECOMPUTE_LEAD
  # in core/src/session/compaction.ts): a second full-prompt request on the fork's single
  # slot (-np 1), right where DCP should be compressing. Off.
  // lib.optionalAttrs (!lib.versionOlder version "2.4") {
    background = false;
  };

  experimental = {
    portable_shell_scanner = true;
  }
  # < 2.4 only (2.4 dropped the flag for compaction.background, set above)
  // lib.optionalAttrs (lib.versionOlder version "2.4") {
    background_compaction = false;
  };

  mcp.servers = {
    home_assistant = {
      type = "remote";
      url = "https://ha.melhome.me/api/mcp";
      headers.Authorization = "Bearer ${secret "home-assistant-token"}";
    };
    # the webhook id IS the credential
    ha-mcp = {
      type = "remote";
      url = secret "ha-mcp-url";
    };
    gh_grep = {
      type = "remote";
      url = "https://mcp.grep.app";
    };
  }
  # `listen`: feeds audio files (recordings, voice notes) to the audio-input
  # models. OpenCode's own attachment pipeline drops audio, but MCP tool
  # results pass audio through to the model request. bun runs the TS directly
  # from the flake input checkout; ffmpeg normalises everything else to the
  # one format every path accepts (16 kHz mono WAV). Gated on llamaPlugin so
  # the tablet (no plugin, no audio models) stays byte-identical.
  // lib.optionalAttrs (llamaPlugin != null && bun != null && ffmpeg != null) {
    audio = {
      type = "local";
      command = [
        "${bun}/bin/bun"
        "${llamaPlugin}/src/mcp-listen.ts"
      ];
      environment = {
        FFMPEG = "${ffmpeg}/bin/ffmpeg";
        FFPROBE = "${ffmpeg}/bin/ffprobe";
      };
    };
  };

  # Everything here is shared between machines EXCEPT the two path-based
  # references at the bottom (desktop checkouts the tablet doesn't have).
  # Repository references are cloned+cached by OpenCode itself, on each
  # machine, into ~/.local/share/opencode/repos — same list, same result.
  references = {
    opencode-v2 = {
      repository = "anomalyco/opencode";
      branch = "v2";
      description = "OpenCode V2 source code and documentation. Use for understanding V2 internals, hooks, plugins, SDK, and migration details. Check @opencode skill first.";
    };
    nixpkgs = {
      repository = "NixOS/nixpkgs";
      branch = "nixos-unstable";
      description = "Nixpkgs package definitions and NixOS unstable channel. Use for package lookups, nixos options, and system configuration.";
    };
    home-manager = {
      repository = "nix-community/home-manager";
      branch = "master";
      description = "Home Manager module docs and examples. Use for HM module definitions, options, and config patterns.";
    };
    nix = {
      repository = "NixOS/nix";
      branch = "master";
      description = "Nix package manager source. Use for understanding Nix internals, language (Nix), and evaluation behavior.";
    };
    llama-swap = {
      repository = "mostlygeek/llama-swap";
      branch = "main";
      description = "Run multiple generative AI models on your machine and hot-swap between them on demand. llama-swap works with any OpenAI and Anthropic API compatible server and is used by thousands of people to power their local AI workflows.";
    };
    opencode-config = {
      path = "~/.config/opencode";
      description = "OpenCode global config directory. opencode.json there is GENERATED by the NixOS config (modules/llm/opencode in ~/Projects/NIXOS) and read-only; edit the Nix module instead. dcp.jsonc there is generated too (dcp.nix). AGENTS.md and M2-GIT-GITHUB.md there are generated as well (modules/llm/opencode/global/); see README.md there. Also holds memory and secrets (not generated).";
    };
    knowledge-base = {
      path = "~/Projects/your knowledge base";
      description = "Legacy LLM-maintained 'knowledge base' that should mostly be kept in opencode memories now.";
    };
    etc-nixos = {
      path = "/etc/nixos";
      description = "Default directory for NixOS system configuration. Root owned.";
    };
    nixos-config = {
      path = "~/Projects/NIXOS";
      description = "Local NixOS system configuration. Not root owned. Use for hardware-configuration.nix, nixos-rebuild targets, flake inputs, and module definitions.";
    };
    projects = {
      path = "~/Projects";
      description = "Melody's projects folder. Create new projects as subdirectories of this.";
    };
    server-quadlet = {
      path = "~/Projects/quadlet/quadlet";
      description = "Full podman/quadlet definition for the server at server.d.melhome.me that hosts home assistant, nginx, adguard home, and other stuff.";
    };
    home-assistant-server = {
      path = "~/Projects/home-assistant-server/";
      description = "LLM-managed documentation for the live home assistant instance.";
    };
  };
}
