# Repo Structure — MelDesktop3 NixOS flake

Full annotated map of every Nix file in this repo (i7-14700K + RTX 5070 Ti 16GB, NixOS-unstable).
Keep in sync when files are added/removed. See `../AGENTS.md` (short) and `../CLAUDE.md` (full notes) for commands and the model/mode system docs.

```
NIXOS/
│
├── flake.nix                    inputs: nixpkgs-unstable, home-manager, nix-flatpak,
│                                llama-cpp (ggml master, non-flake src), rama
│                                (local ruriww fork checkout). Injects pkgs-llama
│                                (separate CUDA 12.0 package set) via specialArgs.
├── configuration.nix            entry point: imports hardware-config + ./modules,
│                                MEMINI_HOME, programs.portableApps.enable, stateVersion 26.11
├── hardware-configuration.nix   generated (ext4 /, vfat /boot, swap, kvm-intel)
├── AGENTS.md · CLAUDE.md · TODO.md   AGENTS.md: slim, fed to local models (also
│                                modules/llm/AGENTS.md, modules/llm/opencode/AGENTS.md);
│                                CLAUDE.md: long-form notes for Claude Code
│
├── scripts/
│   ├── test.sh                  nixos-rebuild build (all 3 modes) + --update flag
│   └── deploy.sh                rsync → /etc/nixos, then nixos-rebuild switch (run0)
│
├── home/                        home-manager for melody (useGlobalPkgs, useUserPackages)
│   ├── melody.nix               ~100 user packages: JetBrains ×8, dev toolchains
│   │                            (rustup/bun/uv/dotnet), browsers ×3, Wine, creative,
│   │                            KDE apps, nix tooling (nixd/nil/statix), bash,
│   │                            ssh config (git/gh are systemwide, NOT here)
│   └── spotify.nix              Spotify flatpak (pkgs.spotify removed in 26.11)
│
└── modules/
    ├── default.nix              imports ALL modules in every mode (mode-gating is
    │                            inside each file via mkIf, never in imports)
    │
    ├── modes/                   ═══ THE CORE IDEA: 1 system, 4 boot entries ═══
    │   ├── specialisations.nix  meldesktop.mode option (normal|saver|igpu|headless) +
    │   │                        meldesktop.desktop bool + llm.fitTarget (1536/512/128/128
    │   │                        MiB --fit headroom) + llm.ttl (60s in normal only).
    │   │                        specialisation.saver/.igpu/.headless = whole re-eval per mode
    │   ├── mode-command.nix     `mode` CLI: show / live-switch / once / boot <mode>
    │   │                        (switch-to-configuration test + bootctl set-oneshot/default)
    │   ├── saver.nix            session env = igpuEnv at login (Vulkan/GL→iGPU);
    │   │                        KWin systemd dropin UNsets it (drives the monitors)
    │   ├── igpu.nix             (igpu) session env = igpuEnv, KWin NOT exempt:
    │   │                        whole desktop on the iGPU, monitors on mobo outputs
    │   ├── dgpu-no-display.nix  (igpu + headless) dGPU display engine fully off:
    │   │                        nvidia_drm blacklisted + firmware framebuffer
    │   │                        (simpledrm, on the dGPU's GOP output) unbound by a
    │   │                        udev rule → fbcon/TTY falls to the iGPU
    │   └── headless.nix         TTY (on the iGPU) autologin; nvidia kernel modules
    │                            without nvidia_drm so CUDA works without Xorg
    │
    ├── system/                  ── core OS ──
    │   ├── nix.nix              24 jobs, 4 substituters (incl. nixos-cuda), no global
    │   │                        cudaSupport, gtk2-broken→warn, auto-optimise
    │   ├── boot.nix             systemd-boot, linuxPackages_latest (NTFS 7.1 driver),
    │   │                        coretemp + nct6683 sensors
    │   ├── users.nix            melody: wheel/networkmanager/i2c/input
    │   ├── locale.nix           America/Chicago, en_US.UTF-8
    │   ├── fonts.nix            Atkinson Hyperlegible + Noto, fontconfig tweaks
    │   ├── networking.nix       MelDesktop3, NetworkManager, firewall OFF, ssh+pw, warp
    │   └── audio.nix            PipeWire (alsa+pulse, rtkit)
    │
    ├── hardware/                ── peripherals ──
    │   ├── nvidia.nix           open driver, modesetting; overrideInstall pulls
    │   │                        MPS/nvidia-smi out of origBin; container toolkit
    │   ├── igpu.nix             meldesktop.intelIcd + meldesktop.igpuEnv (the tested
    │   │                        "off the dGPU" env: VK ICD + EGL mesa + DRI_PRIME);
    │   │                        `run-on-igpu` wrapper; intel-media-driver
    │   ├── firmware.nix         redistributable fw, intel microcode, fwupd
    │   ├── storage.nix          ntfs in initrd (ntfs3, after ntfs-driver EIO saga),
    │   │                        fuse, partition-manager, polkit rule (no auth prompts)
    │   ├── disks.nix            smartd (selftests 02:00 / monthly 03:00), nvme-cli,
    │   │                        btrfs-progs, compsize. 3 disks documented (btrfs migration pending)
    │   ├── bluetooth.nix        off at boot
    │   ├── printing.nix         CUPS
    │   ├── openrgb.nix          intel mobo, all-plugins, openrgb system user (i2c)
    │   ├── vr.nix               WiVRn (Quest 3)
    │   └── face-unlock.nix      howdy + IR emitter; PAM for kde/sddm/polkit, not sshd;
    │                            polkit-helper sandbox opened for the camera
    │
    ├── desktop/                 ── mkIf meldesktop.desktop (normal + saver) ──
    │   ├── plasma.nix           SDDM "aurora" theme (breeze + AURORA.jpg via
    │   │                        ./sddm/), Plasma 6, Xorg nvidia, KWallet PAM
    │   ├── flatpak.nix          flatpak + portals (portal-kde pkg stays in every mode)
    │   ├── hyprland.nix         optional extra SDDM session, gated on
    │   │                        meldesktop.hyprland.enable (host-level boolean)
    │   └── remote-desktop.nix   xrdp → second virtual Plasma X11 session
    │
    ├── programs/                ── software ──
    │   ├── cli-tools.nix            jq/ripgrep/fd/nixfmt/gpg/android-tools/archivers…
    │   ├── git/                     git.nix: /etc/gitconfig — Melody identity,
    │   │                            useConfigOnly, gh auth as github.com credential
    │   │                            helper (systemwide, agent included)
    │   ├── gh.nix                   gh in environment.systemPackages; ~/.config/gh
    │   │                            deliberately never Nix-managed (gh auth must work)
    │   ├── apps.nix               firefox, steam, kdeconnect, onedrive
    │   ├── affinity.nix           (desktop) Affinity by Canva as a wine-apps app:
    │   │                          official MSIX, APL+WineFix, DXVK d3d9, vkd3d-proton
    │   └── claude-desktop/        official .deb repackaged (vendored from poeck's
    │       ├── default.nix            flake; mkIf desktop; perl-patches app.asar
    │       ├── package.nix            for OVMF/virtiofsd paths)
    │       └── update.sh              bumper (reads Anthropic's apt Packages)
    │
    ├── compat/                  ── non-Nix software ──
    │   ├── portable.nix           defines programs.portableApps: ~90-lib nix-ld set
    │   │                          (+ NVML from the live driver) + `run-portable` wrapper
    │   ├── appimage.nix           binfmt, appimage-run, bubblewrap, gdbus
    │   ├── usr-share-mounts.nix   bindfs ro mounts /usr/share/{fonts,icons,themes}
    │   └── wine-apps/             meldesktop.wineApps.<name>: launcher per Windows app
    │       ├── default.nix            (mutable prefix, winetricks, setup hook, MSIX
    │       │                          install + daily update timer, desktop/MIME), ntsync
    │       └── launcher.sh            the runtime logic (shellchecked at build)
    │
    ├── docs/                    llama-server --help, llama-swap example YAML,
    │                            storage-migration runbook
    │
    └── llm/                     ═══ BIGGEST SUBSYSTEM: 1 catalog → 2 consumers ═══
        │
        ├── models/              ★ PLAIN DATA (not a module). Port 9930.
        │   ├── presets.nix      6 preset factories → full spec:
        │   │                      model        (APEX-I-NanoPlus coder, ctx 262144, kvq q8_0)
        │   │                      valV3        (27B dense hybrid, 128K fitCtx, self-MTP)
        │   │                      flashNext    (thinking OFF, budget 4096, +xhigh)
        │   │                      tieredModel  (ruriww fork serve.sh, ~94 GiB NVMe-MoE)
        │   │                      titleModel   (tiny, per-mode device, presence penalty)
        │   │                      voiceModel   (cpu|cuda, vramMiB claim, ttl, taskset)
        │   ├── models.nix       31 models in 3 llama-swap groups:
        │   │                        cpu  ×1   voice-Qwen3.5-4B
        │   │                        vram ×28  4×Tiel/Cyber · 7×Qwen3.8-27B VAL-V3
        │   │                                 (+4 Huihui/Swift/TTURBO/Coder390 abliterated)
        │   │                                 · Flash-Coder/Next/Tiered · 3×MiniCPM-V
        │   │                                 · 2×Occamy · Xing · Qwen3.6 · LFM · Ornith
        │   │                                 · Sage · Flint · KAT · Thomson · T-Search
        │   │                                 · voice-gpu-gemma-4-12b
        │   │                        igpu ×2   Qwen3.5-2B / -0.8B (titles, ttl 120s)
        │   ├── profiles.nix     8 selector profiles (llama-swap selectors ≡ OpenCode
        │   │                      models): coder · coder-unsafe · coder-mtp · moe ·
        │   │                      hybrid · hybrid-unsafe · title · voice (fit+no_evict)
        │   └── default.nix      resolver: derived tags, match/prefer/fallback → targets,
        │                        effort union rules, dupe-id assert, virtual profile specs
        │
        ├── llama-swap/          (every mode; the "how politely" part)
        │   ├── default.nix        settings from catalog: models+selectors+routing
        │   │                      (capacity router, vram pool 16000 MiB, coders
        │   │                      evict_cost 100). Normal mode filters the GPU voice
        │   │                      model out. VK_ICD env for the service;
        │   │                      /var/lib/llm-models tmpfiles dir. Build-time
        │   │                      `llama-swap -validate` schema check.
        │   ├── helpers.nix      llama.cpp builds: unified CUDA+Vulkan+ALL_CPU_VARIANTS
        │   │                      (upstream .devops/nix scope) + fork as rama-*;
        │   │                      rama-serve-<id> wrappers around the fork's serve.sh;
        │   │                      spec→entry per kind (coder/title/voice/tiered/strata) —
        │   │                      all the llama-server flags (-fit, -fitt, mtpFlags, taskset…)
        │   ├── package.nix        llama-swap v277 override (need fit/capacity ≥v273;
        │   │                      nixpkgs at v268). Bump instructions inline.
        │   └── TODO.md
        │
        ├── strata/            (the second runtime: Strata, for Qwen3.8-Flash-Next-Strata)
        │   └── default.nix      engine build (CUDA 13.0 + gcc15, dontPatchELF for the
        │                        RUNPATH), python env, strata-serve-<id> launcher
        │                        (llama-server-shaped API, foreground, --lazy), and the
        │                        boot-time tokenizer extraction script. llama-swap's
        │                        default.nix imports it and runs its own tokenizer units.
        │
        └── opencode/            (generates ~/.config/opencode/opencode.json, schema-validated)
            ├── default.nix        wires HM programs.opencode + secrets/{file:} convention
            ├── settings.nix       the json as Nix: model llama-swap/coder#medium, 9 plugins,
            │                      HA + ha-mcp + gh_grep MCP, 9 references, compaction
            ├── providers.nix      llama-swap provider (discovery OFF): all 31 models +
            │                      8 profiles as models, #low/#medium/#high/#xhigh/#noreasoning
            │                      variants from each spec's efforts. Plus llama-server:9931
            │                      (discovery ON) sidecar provider.
            ├── permissions.nix    last-match-wins rules + `guards` appended to every agent
            │                      (AGENTS.md/config/secrets/git push) + 5 M2 agents
            │                      (M2.0 Isolated → M2.5 ⚠️‼️)
            └── serve.nix          headless-only: `opencode serve` on 127.0.0.1:4096
                                   (reach via ssh -L)
```

## The three mental models

1. **Modes as specialisations** — `meldesktop.mode` is set per specialisation; every other
   module just `mkIf`s on it (or on `meldesktop.desktop`). `normal` = ghost LLM,
   `saver` = session on iGPU, `headless` = TTY + CUDA + services at boot.
2. **One catalog, two consumers** — `llm/models/` is pure data; `llama-swap/helpers.nix`
   turns specs into llama-server flags, `opencode/providers.nix` turns the same specs into
   OpenCode models + variants. They can never drift.
3. **Everything validated at build time** — llama-swap settings via `-validate`,
   opencode.json via `validateFiles.config`, profile targets asserted in `default.nix`.
