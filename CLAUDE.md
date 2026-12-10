<!-- Long-form project notes for Claude Code. AGENTS.md (root, modules/llm/,
modules/llm/opencode/) is the SLIM version that OpenCode feeds to the local models
(~160k context, and a Claude-distilled model that leans harder into Claude habits
the more Claude-written text it sees). Rule: what every session must know goes in
the nearest AGENTS.md, short and plain; history, benchmarks, rationale go here.
OpenCode never auto-loads this file (settings.nix `instructions`, hm-module.nix). -->

This is the full NixOS-unstable flake config for MelDesktop3 (single host).

This repo is not /etc/nixos, but both track the same GitHub upstream, so this
copy is for testing and /etc/nixos for deploying. Deploying needs root and is
done by the user.

## Layout

```
flake.nix               inputs + the one nixosConfigurations.MelDesktop3
configuration.nix       host entry point (imports, a few host vars, stateVersion)
hardware-configuration.nix   generated, do not edit
modules/                one concern per file; the file name says what's in it.
  default.nix           imports every module (all modes), grouped + annotated
  modes/                boot modes (see below)
    specialisations.nix   meldesktop.mode/desktop/llm options + the specialisations
    mode-command.nix      the `mode` show/switch CLI
    saver.nix             (saver) session env off the dGPU, KWin exempt
    headless.nix          (headless) TTY autologin + NVIDIA-for-CUDA without Xorg
  system/               nix.nix (daemon, substituters, nixpkgs.config), boot.nix
                        (bootloader, kernel, kernel modules), memory.nix (zram swap,
                        reclaim sysctls, user.slice MemoryLow), users, locale, fonts,
                        networking (hostname/NM/firewall/ssh/warp), audio (pipewire),
                         hass-agent.nix (go-hass-agent system service: hwmon/GPU temps
                         + power -> HA via mobile_app; one-time register, see header)
  hardware/             nvidia.nix, igpu.nix (meldesktop.igpuEnv/intelIcd options,
                        run-on-igpu), firmware, storage (ntfs/fuse), bluetooth,
                        printing, openrgb, vr (wivrn), face-unlock (howdy),
                        disks.nix (the 3 internal disks: smartd, btrfs tools, mounts)
  desktop/              (mkIf desktop) plasma.nix (SDDM + aurora theme in sddm/,
                        Plasma, Xorg, kwallet), flatpak.nix, remote-desktop.nix (xrdp)
  programs/             cli-tools.nix (systemPackages), git.nix (system git identity),
                        apps.nix (firefox, steam, kdeconnect, onedrive),
                        affinity.nix (Affinity by Canva via wine-apps)
                        claude-desktop/ (desktop; official .deb repackaged, vendored
                        from poeck/claude-desktop-nix-flake; bump with its update.sh)
  compat/               non-Nix software: portable.nix (nix-ld + run-portable),
                        appimage.nix, usr-share-mounts.nix (bindfs for flatpak),
                        wine-apps/ (Windows apps under Wine, see below)
  llm/
    models/             THE model list (plain data, not a module), shared by
                        llama-swap/ and opencode/: models.nix (models keyed by device
                        group, with tags), profiles.nix (model sets picked by tag
                        query), presets.nix (defaults), default.nix (resolves it)
    llama-swap/         (mkIf meldesktop.llm) helpers.nix (spec -> llama-server flags,
                        AND the llama.cpp build: flake input `llama-cpp` = ggml-org
                        master, upstream .devops/nix on pkgs-llama, CUDA+Vulkan, all
                        CPU variants), package.nix (llama-swap v277 override; nixpkgs
                        is behind)
    opencode/           opencode packages + generated ~/.config/opencode config.
                        hm-module.nix = the SHARED home-manager module (desktop +
                        tablet build opencode.json from it; m2.opencode.host picks
                        the flavor, m2.opencode.package the CLI): settings.nix,
                        providers.nix (models from models/), permissions.nix,
                        dcp.nix, llama-plugin.nix (plugin options, see below),
                        default.nix (desktop NixOS wiring + the packages
                        from flake input `opencode`, with workarounds), serve.nix
                        (`opencode serve --service` user unit, every mode).
                        Desktop only: the llama-swap provider is registered at
                        runtime by the `opencode-llama` plugin (flake input
                        `opencode-llama`, hm option m2.opencode.llamaPlugin) —
                        live discovery (/v1/models + /props of LOADED models
                        only, never triggers a swap), every catalog id from
                        modules/llm/models passed as extraModels so Nix stays
                        authoritative (limits, effort ladders, tools/image,
                        default effort; profiles get ctx there since swap serves
                        none). providers.nix keeps the hand-written llama-swap
                        block only when the option is null (tablet). Model ids
                        and #variant refs are identical either way. The plugin
                        loads straight from the store path (Bun runs
                        src/index.ts; no node_modules needed).
home/                   home-manager (melody.nix, spotify.nix)
docs/                   reference: llama-server --help, llama-swap example config,
                        repo-structure.md (annotated map of every file),
                        storage-migration.md (disk layout + in-progress btrfs migration runbook)
scripts/                test.sh (build), deploy.sh (rsync to /etc/nixos + switch)
```

## Boot modes = specialisations

One system, three boot-menu entries:
- `normal` (default): full desktop, everything on the dGPU. llama-swap runs as a ghost:
  `--fit` headroom 1536 MiB, every model's idle ttl forced to 60 s, `voice` CPU-only.
- `saver`: desktop + llama-swap (fit headroom 512 MiB); all userspace Vulkan/GL renders on the iGPU
  (meldesktop.igpuEnv in hardware/igpu.nix: Vulkan/GL on the iGPU, Electron in software; KWin exempt)
  to save VRAM. Takes effect at login: after a live `mode saver`, log out + in.
- `headless`: raw TTY (firmware framebuffer, no nvidia_drm), autologin; llama-swap (fit headroom 128 MiB), `opencode serve` (localhost:4096,
  reach via `ssh -L 4096:localhost:4096`), openrgb all start at boot.

`meldesktop.mode` is set per specialisation in modules/modes/specialisations.nix; modules
branch on it with `lib.mkIf` (never in `imports`, that would recurse).
`config.meldesktop.desktop` is the shorthand for "not headless".
llama-swap runs in every mode; `meldesktop.llm.fitTarget` (--fit headroom, MiB) and
`meldesktop.llm.ttl` (forced idle unload, normal only) are set per mode there. A model's
`fitt` in the model list overrides the mode's headroom (default null).

## Commands

```bash
# no root
nixos-rebuild build --flake .          # builds all 3 modes into ./result
ls result/specialisation               # saver headless
nix flake update                       # bump all inputs (llama.cpp CUDA rebuilds!)
nix flake update llama-cpp             # just llama.cpp to current master (CUDA rebuild)

# root
sudo nixos-rebuild switch --flake .                            # activate normal, all 3 in boot menu
sudo nixos-rebuild test --flake . --specialisation saver       # live-switch to saver (no boot entry change)
# deploy while RUNNING saver/headless: plain `switch` would bounce you through normal
# mode (llama-swap stops). This sets the boot default AND activates saver live:
sudo nixos-rebuild switch --flake . --specialisation saver
sudo /run/current-system/specialisation/headless/bin/switch-to-configuration test   # same, from the running system
bootctl list                                                   # find the entry ids
sudo bootctl set-oneshot nixos-generation-<N>-specialisation-headless.conf && sudo reboot
readlink /run/current-system           # name ends in -saver / -headless when in that mode
```

## Models: one list, two consumers

Add/change a model or profile ONLY in modules/llm/models. It becomes a llama-swap model
or selector AND an OpenCode model `llama-swap/<id>` (variants low/medium/high/
noreasoning are generated; llama-swap discovery in OpenCode is off on purpose).
Profiles pick targets by tag (`match = [ "dense" "!unsafe" ]`, `prefer = [...]`
first); see the header of modules/llm/models/profiles.nix. Show what a profile resolves to:
`nix eval .#nixosConfigurations.MelDesktop3.config.specialisation.saver.configuration.services.llama-swap.settings.selectors.<id>.targets`
`fallback = [...]` puts ids last.
Reasoning efforts: each model declares the `efforts` its chat template accepts (default
low/medium/high; the EfficientThink/DAU family is low/medium/xhigh). A selector offers the
union of its targets' efforts, but its DEFAULT effort is always one the first (preferred)
target accepts. `flashNext` (presets.nix) is the preset for the Qwen3.8 Flash MoE slices
(thinking off by default, 4096-token budget).

### Tiered model (ruriww fork, `Qwen3.8-Flash-Next-Tiered`)
Runs the fork's own `serve.sh` unchanged (every flag/MOE_* knob lives there); llama-swap adds
`--port` plus speed-only local tuning. Optional knobs per model in models.nix (all off by default):
`env` (MOE_* exported right before serve.sh's `exec`, patched in by helpers.nix tieredServe),
`args` (extra llama-server flags, last wins), `cpus` (taskset), `cacheRamMiB`. Only speed tuning that
leaves quality alone is kept (2026-11-29). 2026-11-27 sweep (5070 Ti + 14700K, decode t/s, noise
~8%): P-cores `0-15` + `-t 8` ~90 vs 82-89 stock (kept); `MOE_DYN_BOOST=2.0` 96-100 but ~+16% mean
KLD on code (dropped, serve.sh's 1.5 applies). Measured worse/no gain:
`-t 6` (73), `-t 12`, `--spec-draft-n-max 3` (52), ring cache GB 14/26. Swap: modules/system/memory.nix
(zram first, swappiness 100, desktop protected by user.slice MemoryLow). Benchmark by copying
serve.sh, sourcing an overrides file before `exec`, and timing /v1/chat/completions
(efforts need max_tokens >= cap + 12000, else 400).
Multi-session: the fork's fast paths need one sequence (`-np 1`), so OpenCode sessions are juggled
through the host-RAM prompt cache instead (`cacheRamMiB` 6144 = ~3-4 parked 90k-token sessions,
with `--cache-idle-slots`; serve.sh's own 2048 fits ~1). Vision: `files.mmproj` = unsloth's Flash-Next mmproj-F16.
Effort caps, ctx, -n and the answer room live in serve.sh; presets.nix tieredModel only copies them
(`ctx`, `maxOutput`, `effortCaps`, `maxPct`, `answer`) for OpenCode's limits, because the tablet builds
the OpenCode config without the private fork. helpers.nix checkServeSh reads serve.sh at build time
and fails with the right values when they differ. serve.sh keeps MOE_THINK_ROOM_ERROR on: an effort
that no longer fits near the end gets the fork's context-overflow error and OpenCode compacts.
limit.output = serve.sh's -n (131072), not 32000: OpenCode sends min(limit.output, 0.99*context -
measured - 1.15*est-tail), and 32000 = xhigh's cap + answer exactly, so any trim tripped the fork's
"needs max_tokens >= 32000" 400 (2026-11-28; opencode falls back to 32000 when limit.output is unset).
Tool calls: serve.sh sets MOE_TOOL_GRAMMAR=0 (no grammar), so the model writes Qwen's XML calls
freely, booleans often Python-style `True`. Before fork 26b2d73d6 the qwen3-coder parser rejected
that, the fork sent back "Tool call failed ... write it again", and the model rewrote `True`: a
loop of failed calls (2026-11-28, OpenCode's shell `background` flag at ~75k ctx; looked like a
degenerate model, it also started echoing DCP's `@N@` ids / `<dcp-system-reminder>`, which DCP v2
appends to the model's own assistant messages). The raw output was valid. Diagnose such loops by
replaying the session (OpenCode's ~/.local/share/opencode/opencode.db, tables session_message/
session_part) with `logprobs: true` to see the raw text before the parser.
Context: 262144 since 2026-12-06, set in presets.nix (tieredModel
ctx) — Nix appends its own -c to serve.sh, which wins (last flag wins), so the fork's
CTX 163840 is only its standalone default. The first 262144 try (2026-11-27/28) was
backed out with the OOM fixes in system/memory.nix: pinned host buffers scale with -c;
if that returns, lower ctx in presets.nix, no fork change needed. KV lending makes the window pay-as-you-go: only tokens in the
session cost expert-cache VRAM (~14 KiB/token q8_0). Live decode 2026-11-27: ~62 t/s at
80-120k, ~55 at 120-140k. `cacheRamMiB` 6144 in models.nix.
Memory: 2026-11-28 global OOMs with swap free were order-3 allocations failing on RAM
fragmented by the fork's pinned (unmovable) memory + zram; memory.nix keeps 1 GiB free
(min_free_kbytes), compacts proactively, no watermark boost, zram 40 % (25 %
filled up and overflowed to nvme under the tiered model, 2026-12-03).

### Home Assistant voice (`voice` selector)
Home Assistant's voice agent sends model `voice`. Rule: voice never touches a coder (a loaded
coder counts as busy; llama-swap can't tell busy from idle). This is pure llama-swap config:
- `routing.router.use = capacity`, one pool `vram` (16000 MiB). Coders claim all of it
  (`--fit` grabs what's free) with `evict_cost` 100; `voice-gpu-gemma-4-12b` claims 8200, ttl 600,
  loaded on demand (no preload; cold first turn ~6.5 s). CPU (`voice-Qwen3.5-4B`, ttl 600) and title models (iGPU or CPU per mode, `meldesktop.llm.titleDevice`) claim nothing.
- `voice` selector: `strategy: fit`, `no_evict: true`, targets `[voice-gpu, voice-cpu]`. GPU free →
  GPU model (gemma-4-12b, ~0.4 s turns, cold-started if needed); coder loaded/loading → CPU
  (Qwen3.5-4B, ~2-5 s).
- Catch: a loaded CPU model wins ties over a cold GPU one, so after a coder unloads voice stays on
  the CPU until its 600 s ttl; its cold start re-prefills HA's ~9k-token prompt (~55-65 s).
- `fit`/`capacity` need llama-swap >= v273; nixpkgs has v268, so modules/llm/llama-swap/package.nix
  pins v277 (bump instructions in the file; delete it once nixpkgs catches up).
- Both voice models run `-rea off` (HA sends enable_thinking + `reasoning_effort: low`). Thinking
  was benchmarked 2026-11-27 and made every model worse (see the comment in models.nix), as did the
  MoE candidates (gemma-4-26B-A4B, Inkling-2-Mini, LFM2.5-24B-A2B); on the CPU, gemma-26B-A4B is
  ~1 case better than Qwen3.5-4B but needs 18 GB RAM next to a coder, so the CPU model stays.
Benchmarks and the eval harness live in `~/Projects/home-assistant-server/voice/` (see its
AGENTS.md). The iGPU is slower than the CPU for this, so it's deliberately unused. Coder `fitt`
defaults were raised to 768/1024 MiB after Tiel OOM'd on the first request with 128.

### Audio-input models (`audioModel`, kind `audio`)
Experiments with native audio understanding (not coders, in no profile): Qwen3-Omni-30B-A3B
Instruct/Thinking/Captioner, Nemotron-3-Nano-Omni, gemma-4-12b-audio, music-flamingo,
Voxtral-Small-24B (models.nix has the why and the sizes). Placed like coders (claim the whole
`vram` pool, `--fit` spills experts), mmproj forced onto CUDA0. Many omni repos ship a
VISION-ONLY mmproj (mudler's and unsloth's Nemotron ones): check `clip.has_audio_encoder` in
the GGUF header (an HTTP range request of the first few MB is enough) and use `mmprojUrl` to
take one from another repo. Audio goes in as `input_audio` parts on /v1/chat/completions.

### HF auth + logs (all models)
helpers.nix `withHf` wraps llama-server: llama.cpp only reads `$HF_TOKEN`, so the wrapper
loads melody's `hf auth login` token from the systemd credential `hf-token` (default.nix;
missing file = anonymous, not fatal; restart llama-swap after re-login). It also logs
`[download]` lines (size, rate) while `*.downloadInProgress` files exist, since llama.cpp's
progress bar is TTY-only. `logFlags`: `-lv 4` (trace; 5 logs every token) + forced colors.
llama-swap: `logLevel debug`, `logToStdout proxy,upstream` (so `journalctl -fu llama-swap`
shows the models too).

## Strata backend (Qwen3.8-Flash-Next-Strata)

Strata (github.com/Niko1221/Strata, MIT) is a second RAM/SSD-tiered Qwen3.8-Flash-Next
runtime — same model family the ruby fork serves, different engine. Added 2026-12-04 as
`kind = "strata"` in the model list; flake input `strata` pins v0.2.27 (source-only,
flake=false — upstream ships no Nix package, only a devShell).

PoC findings (all verified on this box 2026-12-04, /tmp/opencode/Strata, engine
0.1.74.2 built for sm_120):
- Strata's server (terminal/serve/server.py) deliberately mimics llama-server's API
  (/health, /props, /status, /slots, /v1/models with meta.llamaswap.max_output_tokens),
  so llama-swap manages it like any other backend. But `strata launch --no-tui`
  DAEMONIZES — unusable for llama-swap; the helper execs server.py in the foreground
  instead, which is exactly what the `cmd:` profile kind needs.
- `--lazy` = HTTP API up without loading the engine (first request loads). We use it
  so llama-swap's checkEndpoint passes instantly and the card claim (16000 MiB, same
  as coder/tiered) gates real loading — the capacity router swaps Strata against the
  fork like any two coders. That was the design Melody approved; NO speed test was run
  (the fork holds the card serving this session — the self-hosted-model-launches-
  another-model VRAM trap; Melody chose to skip benchmarking).
- Engine build: CUDA 13.0 only. Upstream's own note: CUDA 13.2.0/13.2.1 MISCOMPILE
  sm_120 (this box is a 5070 Ti = sm_120); pkgs-llama's default cudaPackages is now
  13.5, so the derivation pins cudaPackages_13_0 explicitly. nvcc 13.0 also rejects
  the stdenv's gcc16 → CMAKE_CUDA_HOST_COMPILER=gcc15 (15.3.0). cmake -G Ninja,
  STRATA_ENABLE_CUDA=ON, -DCMAKE_CUDA_ARCHITECTURES=120, STRATA_Q6K_EXPERTS=ON
  (default anyway); binary build/strata, ~8-15 min at -j.
- Tokenizer: Strata packs do NOT ship one; server.py needs a tokenizer dir. Strata's
  own tools/strata_tokenizer.py extracts vocab/merges/chat_template straight from any
  Qwen3.8-family GGUF (verified: yields the exact 248320-token qwen35 format the docs
  describe). The source GGUF is 100 GB machine data (/var/lib/llm-models/...), which
  the nix build sandbox can't read — nix has no per-derivation sandbox exceptions.
  So extraction runs at BOOT (strata-tokenizer-<id>.service, oneshot, idempotent,
  ConditionPathExists, before llama-swap; ~6 min first boot, CPU-only), and the serve
  script waits for it if llama-swap starts it early.
- Config: server.py --engine strata --config <json>, the json = {exe, cwd, args,
  model_name}; args carry --pack <dataDir>/pack/full. server.py validates the
  tokenizer at startup (path = --tokenizer, default <cwd>/pack/full/tokenizer) and
  exits 2 on a missing one — clean llama-swap failure signal.
- Python server deps: pinned list from terminal/requirements.txt via python3.withPackages
  (charset-normalizer is the nixpkgs attr spelling, with a hyphen).
- Data (Melody's step, deliberately not automated): setup.py --yes --no-start
  --family qwen --model IQ3_XXS --data-dir /var/lib/llm-models/strata — 66-76 GB
  download for the q2/IQ packs (coder pack 29.6 GB). Disk had 163 GB free — her call.
- engineArgs = ["--mmap-experts"]: this box has 31 GiB RAM; the packs want 34-43 GiB
  pinned otherwise. mmap-experts reads cold experts from NVMe (slower, but no swap
  thrash). Not benchmarked — that's the open question vs the fork's serve.sh.
- Entry in models.nix is in the `vram` group → full-card capacity claim + evict_cost
  100 (never evicted for voice). OpenCode picks it up as llama-swap/Qwen3.8-Flash-Next-Strata.

## OpenCode config

~/.config/opencode/opencode.json and dcp.jsonc (DCP plugin, opencode/dcp.nix) are
generated by **modules/llm/opencode/hm-module.nix** — a standalone home-manager
module that is the SHARED single source of truth: the desktop builds it via
this NixOS config (flavor `desktop`), and the Arch Surface tablet
(`~/Projects/tablet-home`, its own flake) builds the same files via standalone
`home-manager switch` (flavor `tablet` — drops desktop-only references/plugins).
Never copy opencode.json anywhere; each machine builds it.
Packages: the desktop's opencode CLI + desktop app come from the flake input `opencode`
(anomalyco/opencode at a release tag; nixpkgs lags), NOT nixpkgs. default.nix carries three
upstream workarounds: (1) node_modules FOD hash override (upstream's hashes.json is wrong,
#59882; on a tag bump paste the "got:" hash), (2) generate share/config.json +
passthru.jsonschema.config (home-manager's schema validation needs it), (3) stage the CLI in
packages/cli/dist for the desktop build (build.ts ignores $OPENCODE_CLI_DIST). Bump: change
the tag in flake.nix, `nix flake update opencode`, build, drop workarounds upstream fixed.
The tablet still uses nixpkgs' opencode (default of m2.opencode.package), so the two machines
can run different versions: settings.nix gets `version` and branches keys whose schema
changed (e.g. experimental.background_compaction, gone in 2.4 where it's on by default). Read-only store
symlinks; opencode.json is validated against opencode's own v2 schema at build
time. Do NOT leave an opencode.jsonc there: OpenCode loads it ON TOP of
opencode.json (`opencode debug config --standalone` lists both documents), so
its keys silently win (2026-11-27: a leftover hand config overrode
compaction/permissions).
This repo is PUBLIC: secrets go in ~/.config/opencode/secrets/<name> (gitignored,
outside the store) and are referenced as `{file:...}` (settings.nix). Inspect the
loaded config with `opencode debug config --standalone` (without --standalone it
asks the already-running background server, which has the old config cached).
Since 2026-11-29 EVERYTHING in ~/.config/opencode that configures OpenCode is generated:
the global AGENTS.md and M2-GIT-GITHUB.md come from modules/llm/opencode/global/ (the source
is AGENTS.global.md so OpenCode doesn't treat it as that directory's AGENTS.md), plus a README
saying so. The private machineonamission/opencode repo that used to hold them is retired
(the desktop clone no longer tracks them; the tablet's pull timer is gone from tablet-home).
The llama-swap provider on the desktop comes from the `opencode-llama` plugin
(flake input `opencode-llama` = git+file of ~/Projects/opencode-llama, since the
repo is private and nix has no token: it tracks the local committed HEAD).
Bump: commit + push in ~/Projects/opencode-llama, then `nix flake update
opencode-llama`. Tablet is unaffected (m2.opencode.llamaPlugin null).

Context limits: DCP is the context manager; OpenCode's native compaction is the LAST RESORT.
`compaction.buffer = 0`, so OpenCode compacts exactly at a model's `limit.input`
(providers.nix): the spec's `inputLimit`, else ctx minus `compactionHeadroomPct` (5 %,
models/default.nix) for the reply. A model whose server needs room on top of the prompt
sets `inputLimit` below `ctx` (tiered: ctx - (largest effort cap / 2 + answer) = 141840,
compaction exactly there). `compaction.background = false` (2.4 default on: it starts a
summary 60k tokens BELOW the ceiling, a second full-prompt request on the fork's single
slot). dcp.nix emits per-model token thresholds from inputLimit (DCP's own "%" is of
limit.context), or a spec's absolute `compressAt` (tiered: 70000 / 113000, fixed so
sessions stay at the size that decodes fast while the window is just headroom), and
nudges every request above max (`nudgeFrequency` 1, `nudgeForce` strong, `summaryBuffer`
off: with DCP's defaults a tiered session grew 94k -> 139k with no compress call).
Compaction uses the session's own model (no `compaction` agent model is set; keep it that
way, another model would make llama-swap evict the coder).

Instruction files (2026-11-29): OpenCode auto-loads the global ~/.config/opencode/AGENTS.md,
every AGENTS.md from the cwd up to ~ (so ~/Projects/AGENTS.md too), and, lazily, the AGENTS.md
of any directory the read tool opens. `instructions` (settings.nix) only adds MACHINE-SQUARED.md
and M2-GIT-GITHUB.md; relative entries there load EVERY match from cwd up to the project root,
which is why CLAUDE.md / README.md were removed from it. OPENCODE_DISABLE_CLAUDE_CODE_PROMPT=1
(hm-module.nix) turns off the CLAUDE.md-where-no-AGENTS.md fallback. Source:
packages/core/src/config/plugin/instruction.ts and tool/plugin/read.ts in the opencode input.

Permissions (opencode/permissions.nix, header has the v2 rules + rationale, 2026-12-01):
trust by default for unattended runs; NixOS (immutable without root, rollbackable) is the
safety net, not shell patterns. Hard blocks only: privilege escalation in Builder and below
(Howdy face unlock answers sudo AND polkit, so sudo/pkexec/run0/system systemctl could pass
silently with Melody at the desk; ask in System Admin, allowed in NO RESTRICTIONS), `rm -r`
of ~ or / itself, and the opencode secrets. No edit locks, no tool-preference rules, git
push allowed. Planner = read-only command list runs, the rest asks. Built-in `build`/`plan`/
`general` are pinned to Builder/Planner/Builder rules and build/plan hidden: the UI
sometimes falls back to `build` (session_message type `agent-switched`), which used to ask
for every command. `global` holds denies only (it's also appended to the tool-less
title/summary agents). A turn's agent is fixed at its start; a switch applies from the next
message. A config ASK is settled by saved "Allow always" approvals (DB table `permission`,
per project, every agent); a DENY is final. Tool preference (native tools / Code Mode
`execute` over shell) is guidance in ~/.config/opencode/AGENTS.md, not rules.

Remote access: opencode.melhome.me (-> 192.168.0.3:4096) and llama-swap.melhome.me
(-> :9930) are Nginx Proxy Manager hosts on the server (quadlet/net/nginx-reverse-proxy,
config in /srv/volumes/net/nginx/data, logs proxy-host-25/28_*.log; times UTC). llama-swap
requires auth: `apiKeys: ["${env.LLAMA_SWAP_KEY}"]` in its Nix settings; key = agenix secret
`llama-swap-key` (clients: Authorization: Bearer). Enabling auth broke the HA `local_openai`
entry — it must point at https://llama-swap.melhome.me/v1 + the key (scripts/ha-llama-swap-auth.sh).
No LAN IPs (192.168.*) belong in generated configs; off-network they're dead (see AGENTS.md).
502s are
the upstream restarting (every deploy restarts the opencode user unit). 504s come from
NPM's global proxy_read_timeout 90s: OpenCode's long-polled `experimental.browser/attach`
RPC and llama-swap's /logs/stream + /api/events SSE (no heartbeat) and any request whose
first token takes >90 s. Fix: per-host Advanced config in NPM's UI (it regenerates the .conf
files from its DB, don't hand-edit them): `proxy_read_timeout 1h; proxy_send_timeout 1h;
proxy_buffering off; proxy_request_buffering off; client_max_body_size 0;`

## Windows apps (wine-apps)

`meldesktop.wineApps.<name>` (modules/compat/wine-apps) turns a recipe into a `<name>`
launcher + desktop entry + MIME globs (+ daily `wine-apps-<name>-update` user timer when
`msix.url` is set). Nix owns the recipe (Wine build, winetricks verbs, setup hook, DLL
overrides, env, `msix.postInstall` overlay files); the prefix is mutable at
~/.local/share/wine-apps/<name> and converges to the recipe on launch: hashes of
(verbs + setup) and (postInstall + preserve) are stamped in <prefix>/.wine-apps, so
changing either re-runs just that part. MSIX apps install from App/ of the package
(names percent-decoded; `preserve` paths carried across updates); the update fetch is
ETag-conditional, and an update never swaps files under a running app (flock; it installs
on next launch instead). `<name> --help` lists the commands (update FILE, setup, info,
wine/winecfg/winetricks, kill, reset). Wine = nixpkgs `wineWow64Packages.stable`
(cache.nixos.org); never point a prefix at an older Wine. ntsync: module loaded +
/dev/ntsync 0644 here, wineserver 11 uses it automatically. Last run's output:
~/.local/state/wine-apps/<name>/last-run.log.

Affinity (programs/affinity.nix; the header has the why of each piece): the official
https://downloads.affinity.studio/Affinity%20x64.msix (always the latest, no auth),
AffinityPluginLoader + WineFix v0.3.0 (launch AffinityHook.exe; it joins argv with spaces,
hence `quoteArgs`), DXVK d3d9.dll (nixpkgs dxvk.bin) + vkd3d-proton PE dlls (release
tarball; nixpkgs' is the native build) next to Affinity.exe. To bump APL/vkd3d: change
url+hash; the next launch re-applies postInstall in place.

## Verifying refactors

Pure refactors must not change `nix eval --raw .#nixosConfigurations.MelDesktop3.config.system.build.toplevel.drvPath`.
That single drv covers all three modes (the specialisations are inputs of it).
llama-swap settings and opencode.json are validated against their schemas at
build time, so run a real `nixos-rebuild build`, not just eval, after touching
anything under modules/llm. To check a change to the llama
side alone, diff `nix eval --json ...specialisation.saver.configuration.services.llama-swap.settings`
before/after.
