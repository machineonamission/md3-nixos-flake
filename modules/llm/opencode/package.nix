# package.nix — the opencode CLI (and desktop app) built from upstream's own
# flake (flake input `opencode`; nixpkgs lags several releases). Plain function,
# not a module: the desktop calls it from ./default.nix (which adds serve.nix
# and the system wiring) and the WSL laptop host (../../hosts/mellaptop5/)
# takes just the `opencode` attr — the desktop app is defined there too but
# never built, because nothing forces it.
#
# Both machines get the same version and the same M2 git-identity wrapper, so
# agent shells commit as M² on every host (see the postFixup below; auth is
# gh, wired systemwide — modules/programs/git/git.nix).
#
# Don't keep an opencode.jsonc next to the generated config: OpenCode prefers
# it over opencode.json, and the generated file would silently lose.
#
# Check what OpenCode actually loaded (the background service caches config,
# so use a private server):  opencode debug config --standalone
{
  opencodePkgs,
  system,
}:
let
  # M² commit identity (authorship only — auth is Melody's gh, see
  # modules/programs/git/git.nix). The email is the GitHub App's bot noreply
  # address so GitHub links agent commits to the bot account (NOT Melody's,
  # NOT the banned m2-machine-squared ghost user).
  m2Name = "M²";
  m2Email = "364576921+m-machine-squared[bot]@users.noreply.github.com";

  # Workaround 1: upstream's node_modules FOD hash (nix/hashes.json) is wrong
  # for what Bun actually fetches (anomalyco/opencode#59882, still broken at
  # v2.5.1), so we pin the real one per version+system in ./hashes.json.
  # NEVER hand-edit that file: scripts/update-opencode.sh <tag> bumps the tag,
  # builds, and captures the "got: sha256-…" from the hash mismatch itself.
  # If upstream ever fixes hashes.json, delete the pin for that version and the
  # override below and let the build use upstream's.
  # Pin key: upstream version is "<tag>+<shortrev>" (e.g. 2.5.1+d98c6c1); the
  # node_modules content only tracks the tag, so key on the part before "+".
  version = builtins.head (builtins.match "([^+]*)[+]?.*" opencodePkgs.opencode.version);
  pins = builtins.fromJSON (builtins.readFile ./hashes.json);
  # Fallback = a syntactically-valid dummy: the build then fails *inside* the
  # node_modules FOD with "hash mismatch ... got: sha256-...", which is exactly
  # what scripts/update-opencode.sh parses to write the real pin. (A `throw`
  # here would fail before the FOD runs, so there'd be no `got:` to capture.)
  hash = pins.${system}.${version} or "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  node_modules = opencodePkgs.opencode.node_modules.override { inherit hash; };

  # Workaround 2: upstream doesn't ship the config JSON schema, which
  # home-manager's programs.opencode.validateFiles.config needs as
  # passthru.jsonschema.config. Generated the same way nixpkgs does.
  #
  # Workaround 4 + 5: two more OpenCode gates found e2e-testing audio input
  # (listen MCP server + gemma-4-12b-audio, 2026-12-02). Both must be patched
  # for audio to reach the model; upstream `dev` still has both:
  #
  # 4. MEDIA_MIMES (packages/core/src/tool/read-filesystem.ts, used by the MCP
  #    tool-result conversion) = images + PDF only; any other binary part —
  #    including audio — becomes a "[Binary resource ... saved to ...]" text
  #    stub before the request. Add the audio mimes the listen server emits.
  #
  # 5. OpenAI Chat protocol (packages/ai/src/protocols/openai-chat.ts) lowers
  #    media parts to image_url/video_url/file(pdf) and hard-rejects
  #    everything else ("OpenAI Chat does not support media type audio/wav")
  #    — the only protocol in the tree that lowers audio to input_audio is
  #    System One (packages/ai/src/protocols/system-one.ts), and llama.cpp's
  #    chat-completions endpoint accepts input_audio just fine. Teach the OpenAI
  #    Chat protocol the part shape (data = raw base64, format = mime subtype;
  #    llama.cpp sniffs the bytes and ignores format anyway).
  #
  # The third gate is per-model capabilities.input, which OpenCode enforces at
  # request assembly — no patch needed: the npm llama-claw plugin declares the
  # audio modality (audioInput default true) from the server's live catalog.
  opencode = (opencodePkgs.opencode.override { inherit node_modules; }).overrideAttrs (
    finalAttrs: old: {
      # Workaround 6: upstream's flake bakes version "<tag>+<rev>" (node_modules.nix
      # appends self.rev) into OPENCODE_VERSION, and the Windows desktop's WSL plugin
      # gates a server on EXACT string equality with its own version
      # (packages/gui-plugins/src/wsl/servers.ts: matchesDesktop = version ===
      # expectedVersion). "2.5.1+d98c6c1" != "2.5.1" → the stock app labels the WSL
      # server incompatible and shows "Update OpenCode" instead of using it.
      # Report the clean tag version; overrideAttrs' fixed point propagates this
      # into env.OPENCODE_VERSION (opencode.nix) and the desktop's bundled-CLI
      # manifest too, so --version, /api/info and the app's checks all agree.
      # (Attrsets are not recursive, so `version` here is the clean let-bound
      # one, not this attribute itself.)
      inherit version;
      __intentionallyOverridingVersion = true;
      postPatch = (old.postPatch or "");
      postBuild = (old.postBuild or "") + ''
        bun --bun ../schema/script/config-schema.ts config.json
      '';
      postInstall = (old.postInstall or "") + ''
        install -Dm644 config.json $out/share/config.json
      '';
      # M2 git-identity wrapper: every shell OpenCode spawns (agent tools,
      # subagents, its terminals, `opencode serve`) carries M²'s git identity
      # as highest-priority env config, so agent commits are authored M² while
      # Melody's own shells (SSH, konsole — anything not spawned by opencode)
      # stay Melody. GIT_CONFIG_* counts as config, so user.useConfigOnly is
      # satisfied. Auth is separate from authorship: pushes authenticate with
      # Melody's gh oauth via the credential helper in /etc/gitconfig.
      # NEVER set user.name/user.email per-repo instead — that made Melody's
      # CLI commits in those repos M²'s (fixed 2026-12-06).
      postFixup = ''
                mv "$out/bin/opencode" "$out/bin/.opencode-launcher"
                cat > "$out/bin/opencode" <<'EOF'
        #!/bin/sh
        export GIT_CONFIG_COUNT=2
        export GIT_CONFIG_KEY_0=user.name
        export GIT_CONFIG_VALUE_0='${m2Name}'
        export GIT_CONFIG_KEY_1=user.email
        export GIT_CONFIG_VALUE_1='${m2Email}'
        exec @OUT@/bin/.opencode-launcher "$@"
        EOF
                sed -i "s|@OUT@|$out|" "$out/bin/opencode"
                chmod +x "$out/bin/opencode"
      '';
      passthru = old.passthru // {
        jsonschema.config = "${finalAttrs.finalPackage}/share/config.json";
      };
    }
  );

  # Workaround 3: the desktop app bundles the CLI. Upstream's desktop.nix stages
  # it in $OPENCODE_CLI_DIST, but packages/desktop/script/build.ts ignores that
  # and only looks in packages/cli/dist (prod channel: "build it first" error).
  # Stage the fixed CLI there too, same layout (<npm pkg name>/bin + package.json).
  # Stage the RAW C launcher, not the M2 identity shim: electron-builder's
  # afterPack (script/native-arch.ts) hard-rejects non-ELF payloads at
  # resources/opencode-cli. The launcher still execs the real binary from the
  # store; the identity env goes on the desktop bin wrapper below instead, so
  # the Electron app (and every CLI/agent shell it spawns) still carries it.
  opencode-desktop =
    (opencodePkgs.opencode-desktop.override { inherit opencode; }).overrideAttrs
      (old: {
        preBuild = (old.preBuild or "") + ''
          cli_package=$(cd packages/desktop && bun -e 'import { getCurrentCli } from "./script/utils.ts"; console.log(getCurrentCli().package.replace("@opencode/", ""))')
          mkdir -p "packages/cli/dist/$cli_package/bin"
          cp "${opencode}/bin/.opencode-launcher" "packages/cli/dist/$cli_package/bin/opencode"
          printf '{"version":"%s"}\n' "$OPENCODE_VERSION" > "packages/cli/dist/$cli_package/package.json"
        '';
        postFixup = (old.postFixup or "") + ''
          # M2 git identity, same scheme as the CLI shim above: exported into
          # the Electron process, inherited by the bundled CLI and every agent
          # shell it spawns.
          substituteInPlace "$out/bin/opencode-desktop" \
            --replace-fail 'exec -a' 'export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=${m2Name} GIT_CONFIG_KEY_1=user.email GIT_CONFIG_VALUE_1=${m2Email}; exec -a'
        '';
      });
in
{
  inherit opencode opencode-desktop;
}
