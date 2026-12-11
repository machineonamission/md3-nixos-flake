# Boot modes: the meldesktop.mode option and the specialisations that set it.
#
# ONE system, four systemd-boot entries (NixOS specialisations):
#   normal   (default entry) — full desktop, everything on the dGPU. llama-swap
#            runs here too now, but as a ghost: very wide --fit margins + short
#            TTL so it never crowds the desktop or any other process.
#   saver    "NixOS (saver)" — same desktop, but userspace renders on the iGPU
#            (Vulkan + GL) so the dGPU's VRAM stays free for llama-swap. The
#            dGPU still idles (~750 MiB) and spikes, so a moderate fit target.
#   igpu     "NixOS (igpu)" — the whole desktop (KWin too) runs on the iGPU,
#            monitors on the motherboard outputs, dGPU display engine fully
#            off (modes/dgpu-no-display.nix): the dGPU is pure compute,
#            near-zero idle VRAM like headless. For running LLMs; hot-swap
#            partner of normal (reboot between them).
#   headless "NixOS (headless)" — raw TTY on the iGPU (dGPU display off, same
#            shared module); llama-swap, opencode serve, openrgb etc. start at
#            boot. Meant for: ssh in, switch, use remotely. No desktop competes
#            for VRAM, so the fit target is kept near-zero.
#
# Each specialisation re-evaluates the whole config with `meldesktop.mode`
# changed, and modules switch on it with `lib.mkIf` (desktop/, modes/saver.nix,
# modes/headless.nix, llm/). Reading `config` inside mkIf is fine; it's only
# `imports` that can't depend on config.
#
#   sudo nixos-rebuild switch --flake .   # install: all 3 entries, activates normal
#   mode                                  # which mode am I in?  (mode-command.nix)
#   mode saver | mode igpu | mode headless | mode normal   # live switch
#   mode once headless / mode boot headless               # next boot only / default boot
#
#   The per-mode --fit headroom (MiB) and the idle TTL (seconds) are
#   `meldesktop.llm.fitTarget` / `.ttl` — the TTL becomes llama-swap's `globalTTL`,
#   so idle models unload this long after their LAST request. Models that must
#   behave differently (title, voice) pin their own `ttl` in models/presets.
#   See llm/llama-swap/.
{
  config,
  lib,
  ...
}:
let
  inherit (config.meldesktop) mode;
in
{
  options.meldesktop = {
    mode = lib.mkOption {
      type = lib.types.enum [
        "normal"
        "saver"
        "igpu"
        "headless"
      ];
      default = "normal";
      description = "Boot mode. Set per specialisation; never set it by hand.";
    };
    desktop = lib.mkOption {
      readOnly = true;
      type = lib.types.bool;
      default = mode != "headless";
      description = "Whether this mode has a graphical desktop.";
    };
    # Local LLM serving (llama-swap) runs in EVERY mode; what differs is how much
    # room it leaves for everything else. Both values are set per mode below.
    llm = {
      # --fit headroom (MiB) left free on the dGPU after loading a coder. Larger =
      # the coder uses less VRAM, leaving room for the desktop / other processes
      # to grow mid-generation without a CUDA OOM.
      fitTarget = lib.mkOption {
        readOnly = true;
        type = lib.types.ints.unsigned;
        description = "--fit headroom (MiB) for every llama-swap coder in this mode.";
      };
      # llama-swap `globalTTL` (seconds): a model with no ttl of its own unloads
      # this long after its last request. Loading from disk is sub-10 s and
      # prefill is fast, so keeping models warm is cheap — but never forever:
      # even headless caps idle residency (models/ specs may override per model).
      ttl = lib.mkOption {
        readOnly = true;
        type = lib.types.ints.positive;
        description = "llama-swap globalTTL (seconds) for this mode; per-model `ttl` specs still win.";
      };
      # Device the title models run on (llama-swap/helpers.nix `title`). In
      # saver/igpu the desktop itself renders on the iGPU, so the titles must
      # not: a Vulkan0 title gen queues behind the compositor (~9 t/s measured,
      # and it stutters the desktop). "cpu" then, Vulkan0 when the iGPU is idle.
      titleDevice = lib.mkOption {
        readOnly = true;
        type = lib.types.enum [
          "Vulkan0"
          "cpu"
        ];
        description = "llama-server device for the title models in this mode.";
      };
    };
  };

  config = {
    specialisation = lib.genAttrs [ "saver" "igpu" "headless" ] (m: {
      configuration = {
        meldesktop.mode = m;
        # nh reads /etc/specialisation to detect the running boot mode and
        # activates the same specialisation of the new generation (the
        # documented nh mechanism; NixOS does not write this file itself).
        # Only specialisations write it, so "normal" (the base config) keeps
        # /etc/specialisation absent — activation of the base removes it.
        environment.etc."specialisation".text = m;
      };
    });

    # Per-mode --fit headroom and llama-swap globalTTL (idle seconds since the
    # LAST request before a model unloads; models load from disk in <10 s, so
    # short TTLs are nearly free).
    #   normal   — a ghost: 1.5 GiB of headroom so it never crowds the desktop,
    #              plus a 2 min TTL so loaded coders unload fast.
    #   saver    — desktop off the dGPU; it still idles ~750 MiB and spikes, so
    #              512 MiB of headroom. Models stick around a work-break long.
    #   igpu     — like headless for the dGPU: no display engine at all
    #              (modes/dgpu-no-display.nix), only llama-swap.
    #   headless — dGPU display off exactly like igpu (nvidia_drm blacklisted,
    #              firmware framebuffer unbound, TTY on the iGPU), nothing else
    #              uses the card, so leave as little headroom as possible
    #              (128 MiB). Nothing else competes here, so models stay warm
    #              up to 90 min.
    meldesktop.llm = {
      fitTarget =
        {
          normal = 1536;
          saver = 512;
          igpu = 128;
          headless = 128;
        }
        .${mode};
      ttl =
        {
          normal = 120;
          saver = 600;
          igpu = 3600;
          headless = 5400;
        }
        .${mode};
      # The iGPU is free for titles in normal/headless; in saver/igpu the
      # desktop lives on it, so the titles run on the CPU instead.
      titleDevice =
        {
          normal = "Vulkan0";
          saver = "cpu";
          igpu = "cpu";
          headless = "Vulkan0";
        }
        .${mode};
    };

    # Store path / `readlink /run/current-system` says which mode is running.
    system.name = "MelDesktop3" + lib.optionalString (mode != "normal") "-${mode}";
  };
}
