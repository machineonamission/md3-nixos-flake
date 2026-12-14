# models.nix — every model, grouped by the device it runs on.
#
# The top-level keys ARE the llama-swap routing groups (see llama/default.nix):
# a model's group comes from where you put it, so models and groups can never
# drift apart. The attribute name is the model id llama-swap serves, OpenCode
# lists, and profiles.nix refers to.
#
# Add a model: drop a literal into the right group with only the knobs that
# differ from the defaults documented in presets.nix, and give it `tags` so
# the profiles in profiles.nix that match on them pick it up automatically.
# Derived tags (kind, group, mtp, image, nanoplus) are added for you.
{
  model,
  valV3,
  flashNext,
  tieredModel,
  strataModel,
  titleModel,
  voiceModel,
  audioModel,
}:
let
  # Shared spec of the five Qwen3.8-Flash-Next-Tiered-* entries in the vram
  # group (stock, bit-exact, exact-routing, boosted, abliterated). Tuning
  # history lives with it; the entries in vram only differ in the switches
  # SERVE.md lists under "Settings that change outputs" (and the abliterated
  # one's LoRA file). The bare id belongs to the family selector
  # (profiles.nix), which routes to whichever build is already warm.
  flashNextTieredArgs = {
    name = "RAMA Qwen3.8-Flash-Next (base args)";
    quant = "rev4_rbf_m48_a8_a1u7x64 (trellis tiers)";
    tags = [ "qwen3.8-flash" ];
    # serve.sh as the fork ships it, plus local speed-only tuning (no quality
    # effect), measured 2026-11-27 on the 5070 Ti / i7-14700K box (saver mode,
    # decode t/s over 6 prompts; run-to-run noise ~8%; stock serve.sh = 82-89):
    #   cpus 0-15 (P-cores, taskset), -t 8: ~90 (-t 6: 73, -t 12: 80)
    #   --spec-draft-n-max 3: 52 (much slower); MOE_PREFILL_RING_CACHE_GB 14/22/26:
    #     no decode change (26 risks RAM pressure on 31 GB).
    # Left out on purpose: env.MOE_DYN_BOOST = "2.0" gave 96-100 t/s (~+16%) but
    # ~+16% mean KLD on code (the fork's KL data), so serve.sh's 1.5 stays.
    # ctx: 262144 is the default now (presets.nix; the window is pay-as-you-go
    # via KV lending, and Nix injects -c so the fork's own CTX is not involved).
    # First attempt at 262144 (2026-11-27) was backed out with the OOM fixes
    # (CLAUDE.md "Context"/"Memory" notes): the fork's pinned host buffers can
    # scale with -c. If RAM fragments again, set ctx lower HERE — nothing in
    # the fork needs to change.
    cpus = "0-15";
    # parked OpenCode sessions in host RAM instead of re-prefilled: 6 GiB (~3-4
    # sessions of 90k), was 8. serve.sh alone: -cram 2048, no --cache-idle-slots.
    # cacheRamMiB = 6144;
    # `max` effort: chunked thinking on the OpenAI endpoint (SERVE.md §max).
    # Installed opencode is v2.4.4+5b84793, whose runner (packages/core/src/
    # session/runner/llm.ts) continues a `length` stop twice before failing the
    # turn — exactly the "continues, twice" condition the fork gates on, so the
    # chain is safe. Without this, `max` thinks only as much as fits one
    # response. No compatibility/reasoningField needed: v2.4.4's openai-chat
    # protocol records the `reasoning_content` field it sees in the stream and
    # replays assistant reasoning into the same field automatically (the
    # SERVE.md `interleaved` snippet was for ≤1.19.6 configs). MOE_THINK_ROOM_ERROR
    # stays at its default 1 on purpose (see presets.nix): the near-room-edge
    # EXCEED_CONTEXT_SIZE error is what makes OpenCode compact in place; the
    # SERVE.md suggestion to zero it predates the fork's 2026-11-28 margin
    # refinement and would suppress that path.
    env.MOE_THINK_CHAIN_OPENAI = "1";
    # Vision: unsloth's Flash-Next mmproj (qwen3vl_merger, projection dim 2560 = the
    # model's embedding; the 27B mmproj files are 5120 and do not fit). serve.sh turns
    # images on (2048 tokens each) when models/mmproj-F16.gguf exists.
    image = true;
    # keys = the exact names serve.sh opens under models/ (its MODEL /
    # MTP_SIDECAR / MMPROJ lines). All absolute paths: the serve wrapper only
    # symlinks them into $share/models (fileOf "used in place") — nothing is
    # copied into the store, hashed, or duplicated on disk.
    # The pool set (SERVE.md "Host expert pool"): serve.sh prefers the .rama
    # header over the GGUF when it exists, and the loader opens the four data
    # files next to the header by name — all five must be listed. Written by
    # make-pool-file.sh (2026-12-09), moved under /var/lib so the DynamicUser
    # service can read them (ProtectHome; /home is invisible to it). The GGUF
    # stays as the fallback for when no pool set is present.
    files = {
      "flash-next.gguf" = "/var/lib/llm-models/flash-next/flash-next.gguf"; # rev4_rbf_m48_a8_a1u7x64.gguf
      "flash-next-mtp.gguf" = "/var/lib/llm-models/flash-next/flash-next-mtp.gguf"; # mtp-i2trn-t0.gguf
      "flash-next.rama" = "/var/lib/llm-models/flash-next/flash-next.rama";
      "flash-next.vocab.rama" = "/var/lib/llm-models/flash-next/flash-next.vocab.rama";
      "flash-next.dense.rama" = "/var/lib/llm-models/flash-next/flash-next.dense.rama";
      "flash-next.ple.rama" = "/var/lib/llm-models/flash-next/flash-next.ple.rama";
      "flash-next.moe.rama" = "/var/lib/llm-models/flash-next/flash-next.moe.rama";
      # the HF fetch that used to be here is a store duplicate now; same bytes
      # (unsloth/Qwen3.8-Flash-Next-GGUF, sha256 H3t/C5hM...), copied out 2026-12-09.
      "mmproj-F16.gguf" = "/var/lib/llm-models/flash-next/mmproj-F16.gguf";
    };
  };
in
{
  # CPU-only models (claim no VRAM, so they never evict anything). Only the HA
  # voice fallback lives here; see the `jarvis` selector in profiles.nix.
  cpu = {
    # Picked 2026-11-27 with home-assistant-server/voice/eval.py (the live HA
    # Assist prompt + 50 tools, 15 utterances, first-round tool calls graded):
    #   Qwen3.5-4B  Q4_K_M  15/15  ~3.5 s/round warm, 11 t/s gen, 140 t/s prefill
    #   Qwen3.5-9B  Q4_K_M  13/15  ~1.5x slower
    #   gemma-4-E4B Q4_K_M   8/15  fast, but often emits tool calls as plain text
    #   Qwen3.5-2B (title)  "isn't cutting it" (user), 9 t/s on the busy iGPU
    # Cold prefill of the ~7.8k-token prompt is ~65 s — accepted: HA no longer
    # primes (the "Voice: pick pipeline" automation only routes now, since
    # 2026-12-04, because priming auto-loaded models on every HA start).
    "voice-Qwen3.5-4B" = voiceModel {
      name = "Qwen3.5 4B CPU (HA voice)";
      hf = "unsloth/Qwen3.5-4B-GGUF:Q4_K_M";
    };
  };

  # Models on the RTX 5070 Ti (CUDA0). Coders claim the whole card: one at a time.
  vram = {
    # HA voice on the RTX while no coder holds it: first target of the `jarvis`
    # selector, loaded on demand (cold start ~4 s load + ~2.5 s prefill from the
    # local HF cache), unloaded after 600 s idle, evicted by any coder.
    # Picked 2026-11-27 with home-assistant-server/voice/bench.py (3 reps, prompt
    # with the 4 extra rules; hard set = args checked, 75 cases):
    #   gemma-4-12b Q4_K_M      hard 71/75  0.42 s/turn  7.9 GB   <- this
    #   gemma-4-26B-A4B MoE     hard 69/75  0.35 s/turn  12 GB    "lights off" -> HassLightSet
    #   Qwen3.5-4B              hard 67/75  0.24 s/turn  3.5 GB   the previous pick
    #   Inkling-2-Mini MoE      21/25 (1 rep), 1.5 s/turn, 12 GB; garbage with -rea off
    #   LFM2.5-24B-A2B MoE      hard 41/75  0.15 s/turn  11 GB    locks on "unlock"
    # Thinking on (effort low) made every model worse: gemma 69/75 with 13 s p90
    # (multi-action turns burn 2k tokens and return nothing), Qwen 4B/9B start
    # answering trivia and pick the opposite light script. Keep -rea off.
    "voice-gpu-gemma-4-12b" = voiceModel {
      name = "Gemma 4 12B GPU (HA voice)";
      hf = "unsloth/gemma-4-12b-it-GGUF:Q4_K_M";
      device = "cuda";
      vramMiB = 9200; # measured 7920 MiB at 16k ctx; KV roughly doubles at 32k
      ttl = 600;
    };

    # ---- Tiel 35B-A3B MoE (the main coder) --------------------------------
    "Tiel-Coder-35B-A3B" = model {
      name = "Tiel Coder 35B A3B (NanoPlus)";
      tags = [
        "tiel"
        "moe"
      ];
      hf = "IsValorum/Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF";
      hfFile = "Tiel-Coder-35B-A3B.APEX-I-NanoPlus.gguf";
      image = true;
    };

    # The IsValorum quant has no MTP layers, so the draft head comes from another repo.
    "Tiel-Coder-35B-A3B-MTP" = model {
      name = "Tiel Coder 35B A3B (NanoPlus, MTP)";
      tags = [
        "tiel"
        "moe"
      ];
      hf = "IsValorum/Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF";
      hfFile = "Tiel-Coder-35B-A3B.APEX-I-NanoPlus.gguf";
      image = true;
      mtp = {
        repo = "peculiar-ragdoll/Tiel-Coder-35B-A3B-GGUF";
        file = "mtp-Tiel-Coder-35B-A3B.gguf";
      };
    };

    "Cyber-Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF" = model {
      name = "CYBER (ABLITERATED) Tiel Coder 35B A3B";
      tags = [
        "tiel"
        "moe"
        "unsafe"
      ];
      hf = "IsValorum/Cyber-Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF";
      hfFile = "Cyber-Tiel-Coder-35B-A3B.APEX-I-NanoPlus.gguf";
      image = true;
    };

    # Same repo ships a separate 1.48 GB draft head.
    "Cyber-Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF-MTP" = model {
      name = "Cyber Tiel 35B A3B (NanoPlus, MTP)";
      tags = [
        "tiel"
        "moe"
        "unsafe"
      ];
      hf = "IsValorum/Cyber-Tiel-Coder-35B-A3B-APEX-I-NanoPlus-GGUF";
      hfFile = "Cyber-Tiel-Coder-35B-A3B.APEX-I-NanoPlus.gguf";
      image = true;
      mtp.file = "mtp-Cyber-Tiel-Coder-35B-A3B.gguf";
    };

    # ---- Qwen3.8-27B VAL-APEX-I-NanoPlus-V3 (dense hybrid, embedded MTP) --
    "Qwen3.8-27B-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Qwen3.8 27B (VAL-APEX NanoPlus V3)";
      tags = [ "qwen3.8" ];
      hf = "IsValorum/Qwen3.8-27B-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Qwen3.8-27B-VAL-APEX-I-NanoPlus-V3.gguf";
    };

    "Huihui-Qwen3.8-27B-Abliterated-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Qwen3.8 27B (Abliterated, VAL-APEX NanoPlus V3)";
      # DAU reasoning template: accepts low|medium|xhigh (rejects "high")
      efforts = [
        "low"
        "medium"
        "xhigh"
      ];
      tags = [
        "qwen3.8"
        "unsafe"
      ];
      hf = "IsValorum/Huihui-Qwen3.8-27B-Abliterated-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Huihui-Qwen3.8-27B-Abliterated-VAL-APEX-I-NanoPlus-V3.gguf";
    };

    # Ships an embedded MTP head AND a dflash sidecar; hfFile avoids the collision.
    "Qwen3.8-27B-EfficientThink-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Qwen3.8 27B EfficientThink (VAL-APEX NanoPlus V3)";
      # DAU reasoning template: accepts low|medium|xhigh (rejects "high")
      efforts = [
        "low"
        "medium"
        "xhigh"
      ];
      tags = [ "qwen3.8" ];
      hf = "IsValorum/Qwen3.8-27B-EfficientThink-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Qwen3.8-27B-EfficientThink-VAL-APEX-I-NanoPlus-V3.gguf";
    };

    # Projector embedded in the GGUF (no separate mmproj file).
    "Qwen3.8-27B-TTURBO-709-Uncen-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Qwen3.8 27B TTURBO-709 Unc (VAL-APEX NanoPlus V3)";
      # DAU reasoning template: accepts low|medium|xhigh (rejects "high")
      efforts = [
        "low"
        "medium"
        "xhigh"
      ];
      tags = [
        "qwen3.8"
        "unsafe"
      ];
      hf = "IsValorum/Qwen3.8-27B-TTURBO-709-Uncen-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Qwen3.8-27B-TTURBO-709-Uncen.APEX-I-NanoPlus-V3.gguf";
    };

    "Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Huihui Qwen3.8 27B Coder390 EfficientThink (VAL-APEX NanoPlus V3, Abliterated)";
      # DAU reasoning template: accepts low|medium|xhigh (rejects "high")
      efforts = [
        "low"
        "medium"
        "xhigh"
      ];
      tags = [
        "qwen3.8"
        "unsafe"
      ];
      hf = "IsValorum/Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated.VAL-APEX-I-NanoPlus-V3.gguf";
    };

    "Swift-1.5-Qwen3.8-27B-Uncensored-MTP-VAL-APEX-I-NanoPlus-V3-GGUF" = valV3 {
      name = "Swift 1.5 Qwen3.8 27B (VAL-APEX NanoPlus V3, Uncensored)";
      tags = [
        "qwen3.8"
        "unsafe"
      ];
      hf = "IsValorum/Swift-1.5-Qwen3.8-27B-Uncensored-MTP-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Swift-1.5-Qwen3.8-27B-Uncensored-VAL-APEX-I-NanoPlus-V3.gguf";
    };

    # Same family but text-only with no MTP head, so a plain `model`.
    # ctx pinned to the family's 131072 (the plain preset defaults to 262144,
    # which would overstate the window in OpenCode).
    "Arete-27B-VAL-APEX-I-NanoPlus-V3-GGUF" = model {
      name = "Arete 27B (VAL-APEX NanoPlus V3)";
      tags = [
        "qwen3.8"
        "dense"
      ];
      hf = "IsValorum/Arete-27B-VAL-APEX-I-NanoPlus-V3-GGUF";
      hfFile = "Arete-27B-VAL-APEX-I-NanoPlus-V3.gguf";
      ctx = 131072;
    };

    # ---- APEX-I-NanoPlus: text ---------------------------------------------
    "LFM2.5-24B-A2B" = model {
      name = "LFM2.5 24B A2B (NanoPlus)";
      tags = [ "lfm" ];
      hf = "IsValorum/LFM2.5-24B-A2B-APEX-I-NanoPlus-GGUF";
      ctx = 131072;
    };

    "Qwen3.8-Flash-Coder" = flashNext {
      name = "Qwen3.8 Flash Coder (NanoPlus)";
      hf = "IsValorum/Qwen3.8-Flash-Coder-APEX-I-NanoPlus-GGUF";
    };

    # Same base slice, higher-fidelity quant: APEX-I-MiniPlus-V2.1 is the Q5-Q6
    # class (20.3 GB) — PPL +0.17% vs the BF16 base vs +14.36% for NanoPlus.
    # ~3 GB more VRAM than NanoPlus for near-lossless quality. Text-only repo
    # (single GGUF, no MTP/mmproj), so the bare -hf auto-pick is safe.
    "Qwen3.8-Flash-Coder-MiniPlus" = flashNext {
      name = "Qwen3.8 Flash Coder (MiniPlus V2.1)";
      hf = "IsValorum/Qwen3.8-Flash-Coder-APEX-I-MiniPlus-V2.1-GGUF";
      quant = "APEX-I-MiniPlus-V2.1";
    };

    # No APEX quant exists for Flash Next (~167 GB BF16 MoE). zephel01's L448 is a
    # single quant (clean for bare -hf) tuned for 12 GB VRAM / 32 GB RAM.
    "Qwen3.8-Flash-Next" = flashNext {
      name = "Qwen3.8 Flash Next (L448, 16GB)";
      hf = "zephel01/Qwen3.8-Flash-Next-12G32G-GGUF";
      quant = "L448 (zephel01, 16GB)";
    };

    # The ruriww/llama.cpp fork's tiered build of Flash Next: 512 experts, ~94 GiB,
    # streamed from the NVMe around a VRAM expert cache. `files` takes paths
    # (used in place) or { url; hash; } / { hf; file; hash; } (fetched into the
    # store), see presets.nix tieredModel. Local files live in /var/lib/llm-models
    # because the llama-swap service can't read /home. The spec (and its tuning
    # history) is the flashNextTieredArgs binding at the top of this file.
    "Qwen3.8-Flash-Next-Tiered-Base" = tieredModel flashNextTieredArgs;

    # Bit-exact mode: the same model, weights, MTP block, template and serve.sh,
    # with every knob SERVE.md lists under "Settings that change outputs" backed
    # off to the binary's exact default (defaults verified in the fork source):
    #   MOE_DYN_BOOST / MOE_DYN_BOOST_THINK = 1    cache-preferred expert routing off — the model's own routing
    #   MOE_PREFILL_K = 0 / MOE_HOT_BOOST_PREFILL = 1  prompt batches route their own 10 experts, no GPU boost
    #   MOE_TOPK_NOSORT / MOE_IDX_MMA = 0          indexer top-k sorted again, fp32 (not half-precision MMA) scoring
    #   MOE_GDN_EXT_CPW = 1 / MOE_JF_HC_FAST = 0   DeltaNet + hyper-connection kernels in their bit-exact layouts
    # Costs decode: SERVE.md's table puts boost 1.0 at ~-33% vs the 1.5 default
    # (rust arm; general arm within ±10% run noise), the exact-path kernels a
    # further few %. MOE_DYN_VK=3 (presets.nix) is exact, so it stays on.
    "Qwen3.8-Flash-Next-Tiered-Exact" = tieredModel (
      flashNextTieredArgs
      // {
        name = "RAMA Qwen3.8-Flash-Next (bit-exact)";
        env = flashNextTieredArgs.env // {
          MOE_DYN_BOOST = "1";
          MOE_DYN_BOOST_THINK = "1";
          MOE_PREFILL_K = "0";
          MOE_HOT_BOOST_PREFILL = "1";
          MOE_TOPK_NOSORT = "0";
          MOE_IDX_MMA = "0";
          MOE_GDN_EXT_CPW = "1";
          MOE_JF_HC_FAST = "0";
        };
      }
    );

    "Qwen3.8-Flash-Next-Tiered-NoBoost" = tieredModel (
      flashNextTieredArgs
      // {
        name = "RAMA Qwen3.8-Flash-Next (Exact Routing)";
        env = flashNextTieredArgs.env // {
          MOE_DYN_BOOST = "1";
          MOE_DYN_BOOST_THINK = "1";
          MOE_PREFILL_K = "0";
          MOE_HOT_BOOST_PREFILL = "1";
        };
      }
    );

    # The old bare `Qwen3.8-Flash-Next-Tiered`: the boost env is just another
    # routing variant, so it lost the bare id to the family selector.
    "Qwen3.8-Flash-Next-Tiered-Boost" = tieredModel (
      flashNextTieredArgs
      // {
        name = "RAMA Qwen3.8-Flash-Next (boosted routing)";
        env = flashNextTieredArgs.env // {
          MOE_DYN_BOOST = "1.25";
          MOE_DYN_BOOST_THINK = "1.1";
          MOE_PREFILL_K = "0";
          MOE_HOT_BOOST_PREFILL = "1";
        };
      }
    );

    # NVIDIA's abliterated variant: the same tiered build, plus NVIDIA's 2.3 MB
    # rank-1 adapter (mrfakename/Qwen3.8-Flash-Next-abliterated-GGUF, sha256
    # 1d901a08...) — serve.sh applies it with --lora only when the file is in
    # models/ (fork SERVE.md "Abliteration"), and this entry is the only one
    # that symlinks it, so the four stock builds above stay stock.
    # Kept OUT of the Qwen3.8-Flash-Next-Tiered family selector on purpose
    # (no "qwen3.8-flash" tag): the family rides any warm build because those
    # four differ only in expert-routing env, while the adapter changes what
    # the model says. Reach it by its own id. Routing env mirrors
    # Tiered-NoBoost (exact routing, no cache-preferred boost).
    "Qwen3.8-Flash-Next-Tiered-Abliterated" = tieredModel (
      flashNextTieredArgs
      // {
        name = "RAMA Qwen3.8-Flash-Next (abliterated)";
        tags = [ "abliterated" ];
        env = flashNextTieredArgs.env // {
          MOE_DYN_BOOST = "1";
          MOE_DYN_BOOST_THINK = "1";
          MOE_PREFILL_K = "0";
          MOE_HOT_BOOST_PREFILL = "1";
        };
        files = flashNextTieredArgs.files // {
          "abliteration-lora.gguf" = "/var/lib/llm-models/flash-next/abliteration-lora.gguf";
        };
      }
    );

    # ---- Strata runtime (https://github.com/Niko1221/Strata) -----------------
    # Same Flash-Next family as the tiered fork above, different runtime: Strata
    # keeps dense layers + KV on the GPU and streams experts from system RAM/SSD.
    # The engine is built from the pinned `strata` flake input
    # (llama-swap/helpers.nix); llama-swap profiles it as a `cmd` kind and the
    # capacity router swaps it against the other full-card models.
    # Needs a one-time data step before it can serve (the profile is healthy at
    # /health via --lazy but the engine exits 2 without the pack):
    #   git clone https://github.com/Niko1221/Strata && cd Strata
    #   ./setup.sh --yes --no-start --family qwen --model IQ3_XXS --data-dir ~/strata-models
    # (setup.sh is the NixOS path — it builds terminal/.venv via uv; plain
    # `uv run terminal/setup.py` dies on PEP 668. setup.py REFUSES a --data-dir
    # under /var/lib, so the data lands in $HOME and is moved by hand — strata
    # reads it through symlinks either way. The llama-swap profile expects:
    #   /var/lib/llm-models/strata/pack/full/   <- ~/strata-models/packs/<size>/
    #   /var/lib/llm-models/strata/models/*.gguf  <- ~/strata-models/models/*/*.gguf
    # the engine demands the ORIGINAL GGUF shards at runtime (--native,
    # --ple-gguf: the pack is an expert/dense repack, not a full model).
    # Tokenizer: extracted from the tiered model's GGUF at boot (same family,
    # quant-independent), service strata-tokenizer-<id>.
    # --mmap-experts is the safe pick for 31 GiB RAM — the main packs want
    # 34-50 GiB pinned otherwise. --kv int8/--spec/--pool-workers mirror what
    # setup.py's own run-config writes on this box, so the llama-swap engine
    # and `strata launch` start identically.
    "Qwen3.8-Flash-Next-Strata" = strataModel {
      name = "STRATA Qwen3.8 Flash Next";
      quant = "strata pack (RAM/SSD tiered)";
      tags = [ "qwen3.8-flash" ];
      dataDir = "/var/lib/llm-models/strata";
      nativeGguf = "/var/lib/llm-models/strata/models/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf";
      pleGguf = "/var/lib/llm-models/strata/models/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf";
      # reuse the tiered model's copy: the tokenizer only reads GGUF metadata
      modelGguf = "/var/lib/llm-models/flash-next/flash-next.gguf";
      strataArgs = [
        "--mmap-experts"
        "--kv"
        "int8"
        "--spec"
        "4"
        "--spec-min-p"
        "0.5"
        "--pool-workers"
        "13"
      ];
    };

    # ---- Qwen3.8-Flash-Next NVFP4, served by Strata's NVFP4 runtime ----------
    # NVIDIA's NVFP4 build of Flash Next (native 4-bit experts; the 5070 Ti is
    # sm_120, so the FP4 tensor cores are real). Strata runs this format
    # natively — the pinned input ships the engine kernels and the docs/NVFP4.md
    # provisioning flow. Why not the other runtimes:
    #   * rama fork / stock llama.cpp: ModelOpt safetensors are not GGUF. The
    #     conversion path exists upstream, but llama.cpp's GGUF would run
    #     untiered here — the fork's tiering keys on its own layout,
    #     ffn_{gate,up,down}_exps.t<k> tensors (src/models/qwen4exp.cpp), and a
    #     plain NVFP4 GGUF has none. Streaming ~130 GB without the tiered
    #     runtime is unusable on this box.
    #   * vLLM: it is the only runtime that reads the nvidia checkpoint
    #     directly, but it wants the whole model resident: ~133 GB weights vs
    #     16 GB VRAM + 31 GiB RAM. It cannot run here at all.
    # Strata is the designed home for this checkpoint: 4-bit experts in
    # experts.bin (2.76 MB/expert, half the cache hit rate of i-quant but half
    # the bytes), resident expert budget = RAM − 17 GiB (the pack's native
    # format cannot use --mmap-experts), streamed from NVMe like the IQ3 pack
    # above. Expect decode below the tiered rev4 coder (68 GB of NVFP4 experts
    # > the IQ3 pack's); this entry is for the FP4-family quality comparison
    # and Blackwell prefill, not to replace the main coder.
    # Provisioning: scripts/provision-nvfp4-strata.sh — downloads a ready-made
    # Strata pack (setup.sh, no local conversion; the nvidia safetensors repo is
    # NOT needed for this path) and lays out this dataDir. The entry is inert
    # until the pack exists. Images: setup downloads the picture reader with
    # the pack, but the strata serve launcher has no mmproj wiring yet.
    "Qwen3.8-Flash-Next-NVFP4-Strata" = strataModel {
      name = "STRATA Qwen3.8 Flash Next (NVFP4)";
      quant = "NVFP4 pack (4-bit experts, Strata repack)";
      # no "moe" tag: direct-select only, like the Qwen4 tiered entry
      tags = [ "qwen3.8-flash" ];
      dataDir = "/var/lib/llm-models/strata-nvfp4";
      # canonical names created by scripts/provision-nvfp4-strata.sh
      nativeGguf = "/var/lib/llm-models/strata-nvfp4/dense.gguf";
      pleGguf = "/var/lib/llm-models/strata-nvfp4/ple.gguf";
      # fallback source for the boot tokenizer extraction (same family, quant-
      # independent); provisioning copies the pack's own tokenizer to
      # dataDir/tokenizer, so the extraction normally never runs
      modelGguf = "/var/lib/llm-models/flash-next/flash-next.gguf";
      strataArgs = [
        # the NVFP4 run line from Strata docs/NVFP4.md: dense weights from the
        # pack's own GGUF, MTP head from the pack, NVFP4 experts budgeted to
        # fit RAM (31 GiB − 17, the setup.py formula on this box). The
        # launcher's own --native/--ple-gguf/--expert-profile/--expert-cache
        # auto/--prefill auto complete the line.
        "--native-dense-gguf"
        "/var/lib/llm-models/strata-nvfp4/dense.gguf"
        "--mtp"
        "/var/lib/llm-models/strata-nvfp4/mtp"
        "--resident-budget-gib"
        "14"
        "--kv"
        "int8"
        "--spec"
        "4"
        "--spec-min-p"
        "0.5"
        "--pool-workers"
        "13"
      ];
    };

    # ---- Qwen4-35B-A3B on the fork's tiered runtime --------------------------
    # Same runtime as the Flash Next tiered coder above, this model's launcher
    # (fork launch/Qwen4-35B-A3B/, SERVE.md there). 35B/3B-active, 12 GiB
    # VAL-APEX-NanoPlus-V3 backbone rewritten into the runner layout (same
    # weights), streamed from NVMe around a VRAM expert cache; the 20B-param
    # n-gram table (shard 2, IQ4_NL, byte-identical across Qwen4 GGUFs) is read
    # on demand via --ple. serve.sh reads the MTP block from the model file, so
    # the VAL-APEX MTP sidecar (blk.40.* + nextn.*, stamped block_count=41 /
    # nextn_predict_layers=1) is merged INTO the run file at build time — the
    # wrapper's model names stay the ones serve.sh hardcodes (UD-Q4_K_XL-run /
    # -00002-of-00002), the sources are the VAL-APEX files below. serve.sh
    # numbers (-n 131072, effort budgets, 12000 answer room) are the presets'
    # defaults, so checkServeSh passes; the context window comes from the presets'
    # ctx (262144, injected as a trailing -c — serve.sh's own CTX is a standalone
    # fallback), and the template's effort map (medium→high, max→xhigh) keeps the
    # default list.
    # No cacheRamMiB (unlike Flash Next): serve.sh streams all the expert
    # weights through the page cache on long prompts, so RAM is page-cache fuel,
    # not prompt-parking room; serve.sh's own -cram 2048 stays.
    # cpus: the P-core pinning that won ~90 t/s on the other tiered model.
    # Images off: the repo's Q8_0 mmproj is untested and serve.sh wants an F16.
    # One-time data step before it can serve (llama-swap loads lazily; the entry
    # is inert until the files exist). Provisioning (done 2026-12-05; script kept
    # at /var/lib/llm-models/qwen4/build_runner_model.py — the fork's
    # to_runner_layout.py plus an MTP-sidecar merge; run under
    # nix-shell -p python3 python3Packages.numpy python3Packages.pyyaml with
    # PYTHONPATH=<fork>/gguf-py on the PATH, not clobbering it):
    #   hf download IsValorum/Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-GGUF
    #   build_runner_model.py <shard1> <mtp sidecar> Qwen4-...-run.gguf
    #   shard 2 moved to this folder as -00002-of-00002.gguf (serve.sh's PLE)
    "Qwen4-35B-A3B-Tiered" = tieredModel {
      name = "RAMA TIERED Qwen4 35B A3B FORK";
      quant = "VAL-APEX-NanoPlus-V3 (IsValorum, runner layout, MTP merged)";
      # no "moe" tag: stays out of the `moe` selector's warm list until it has
      # actually been run; still selectable directly as llama-swap/<id>
      tags = [ "qwen4" ];
      forkDir = "Qwen4-35B-A3B";
      cpus = "0-15";
      files = {
        # keys = the names serve.sh hardcodes under models/; sources = the
        # VAL-APEX files (wrapper symlink hides the naming difference)
        "Qwen4-35B-A3B-UD-Q4_K_XL-run.gguf" =
          "/var/lib/llm-models/qwen4/Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-run.gguf";
        "Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" =
          "/var/lib/llm-models/qwen4/Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-00002-of-00002.gguf";
      };
    };

    # ---- Qwen4-35B-A3B (qwen4exp hybrid) -------------------------------------
    # Qwen4's first open model: 35B/3B-active MoE (256 experts, 8+1 active),
    # Gated DeltaNet + sparse attention hybrid, native 1M ctx, vision encoder,
    # a 20B-param n-gram embedding table (per_layer_token_embd) and a separate
    # MTP draft file. Stock llama.cpp (the ruriww fork serves only the tiered
    # model now); the vendor targets b12973+, which the flake's master input
    # has.
    # Split GGUF: shard 1 = 11.4 GiB backbone, shard 2 = the 10.7 GiB IQ4_NL
    # n-gram table. hfFile pins shard 1 (bare -hf would also hit the mmproj,
    # mtp and ngram/ files); llama.cpp b12973+ fetches the sibling shard by
    # naming convention, and the vendor's `-ot per_layer_token_embd=CPU` (in
    # extra) keeps that table in system RAM where it belongs — never in VRAM.
    # Efforts: the Qwen4 chat template takes reasoning_effort xhigh|high|low|
    # off (default high) and RAISES on anything else — no "medium", so the
    # preset default is overridden here; "none"/noreasoning is added by
    # providers.nix (enable_thinking=false).
    # Sampling: the preset emits --temp 0.6; Qwen4 thinking is calibrated at
    # temp 1.0 / top_p 0.95 / top_k 20 / min_p 0 (generation_config + card),
    # so extra re-sets them (later flags win) — running it at 0.6 measurably
    # degrades thinking quality. Penalties stay zeroed (code-token rule).
    # MTP draft (1.2 GiB Q4_0) on CUDA0 with the main model, not the igpu: the
    # draft is a qwen4exp graph and the Vulkan iGPU path is untested on it.
    "Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-GGUF" = model {
      name = "Qwen4 35B A3B (VAL-APEX NanoPlus V3)";
      tags = [
        "qwen4"
        "moe"
      ];
      hf = "IsValorum/Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-GGUF";
      hfFile = "Qwen4-35B-A3B-VAL-APEX-NanoPlus-V3-00001-of-00002.gguf";
      quant = "VAL-APEX-I-NanoPlus-V3";
      image = true;
      effort = "high";
      efforts = [
        "low"
        "high"
        "xhigh"
      ];
      extra = [
        "--temp"
        "1.0"
        "--top-p"
        "0.95"
        "--top-k"
        "20"
        "--min-p"
        "0.0"
        "-ot"
        "per_layer_token_embd=CPU"
      ];
      mtp = {
        file = "mtp-Qwen4-35B-A3B-Q4_0.gguf";
        device = "cuda";
      };
    };

    "Thomson-1.0-Small" = model {
      name = "Thomson 1.0 Small (NanoPlus)";
      hf = "IsValorum/Thomson-1.0-Small-APEX-I-NanoPlus-GGUF";
    };

    # ---- APEX-I-NanoPlus: image --------------------------------------------
    "Ornith-1.5-35B-A3B" = model {
      name = "Ornith 1.5 35B A3B (NanoPlus)";
      tags = [ "moe" ];
      hf = "IsValorum/Ornith-1.5-35B-A3B-APEX-I-NanoPlus-GGUF";
      image = true;
    };

    "MiniCPM-V-4.7-35B-A3B" = model {
      name = "MiniCPM-V 4.7 35B A3B (NanoPlus)";
      tags = [
        "minicpm"
        "moe"
      ];
      hf = "IsValorum/MiniCPM-V-4.7-35B-A3B-APEX-I-NanoPlus-GGUF";
      image = true;
    };

    # UNVERIFIED: assumes the dspark-* file works as a MiniCPM draft head.
    "MiniCPM-V-4.7-35B-A3B-MTP" = model {
      name = "MiniCPM-V 4.7 35B A3B (NanoPlus, MTP)";
      tags = [
        "minicpm"
        "moe"
      ];
      hf = "IsValorum/MiniCPM-V-4.7-35B-A3B-APEX-I-NanoPlus-GGUF";
      image = true;
      mtp.file = "dspark-MiniCPM-V-4_7-35B-A3B-Q4_K_M.gguf";
    };

    "MiniCPM-V-4.7-35B-A3B-Abliterated" = model {
      name = "MiniCPM-V 4.7 35B A3B (Abliterated)";
      tags = [
        "minicpm"
        "moe"
        "unsafe"
      ];
      hf = "IsValorum/MiniCPM-V-4.7-35B-A3B-Abliterated-APEX-I-NanoPlus-GGUF";
      image = true;
    };

    "T-Search" = model {
      name = "T-Search (NanoPlus)";
      hf = "IsValorum/T-Search-APEX-I-NanoPlus-GGUF";
      image = true;
    };

    # ---- MoE with MTP --------------------------------------------------------
    "Xing4.0-29B-A4B-APEX-I-NanoPlus-Abliterated-GGUF" = model {
      name = "Xing 4.0 29B A4B (APEX-I NanoPlus, Abliterated)";
      tags = [
        "xing"
        "moe"
        "unsafe"
      ];
      hf = "IsValorum/Xing4.0-29B-A4B-APEX-I-NanoPlus-Abliterated-GGUF";
      quant = "APEX-I-NanoPlus-Abliterated";
      mtp = "self";
    };

    # Embedded MTP head in blk.40.
    "Qwen3.6-35B-A3B-MTP" = model {
      name = "Qwen3.6 35B A3B MTP (NanoPlus)";
      tags = [
        "qwen3.6"
        "moe"
      ];
      hf = "IsValorum/Qwen3.6-35B-A3B-MTP-APEX-I-NanoPlus-GGUF";
      image = true;
      mtp = "self";
    };

    "Occamy-1.0" = model {
      name = "Occamy 1.0 (NanoPlus)";
      tags = [
        "occamy"
        "moe"
      ];
      hf = "IsValorum/Occamy-1.0-APEX-I-NanoPlus-GGUF";
      hfFile = "Occamy-1.0.APEX-I-NanoPlus.gguf";
      image = true;
      mtp.file = "occamy-1.0-mtp-Q4_K_M.gguf";
    };

    "Occamy-1.0-APEX-I-NanoPlus-V2.1-Abliterated-GGUF" = model {
      name = "Occamy 1.0 (V2.1 Abliterated)";
      tags = [
        "occamy"
        "moe"
        "unsafe"
      ];
      hf = "IsValorum/Occamy-1.0-APEX-I-NanoPlus-V2.1-Abliterated-GGUF";
      quant = "APEX-I-NanoPlus-V2.1-Abliterated";
      image = true;
      mtp.file = "occamy-1.0-mtp-Q4_K_M.gguf";
    };

    # ---- APEX-I-NanoPlus-V2.1 ------------------------------------------------
    "Sage-A1.5" = model {
      name = "Sage-A1.5 (V2.1)";
      hf = "IsValorum/Sage-A1.5-APEX-I-NanoPlus-V2.1-GGUF";
      quant = "APEX-I-NanoPlus-V2.1";
      image = true;
    };

    "Flint" = model {
      name = "Flint (V2.1)";
      hf = "IsValorum/Flint-APEX-I-NanoPlus-V2.1-GGUF";
      quant = "APEX-I-NanoPlus-V2.1";
    };

    "KAT-Coder-V2.5-Dev" = model {
      name = "KAT-Coder V2.5 Dev (V2.1)";
      hf = "IsValorum/KAT-Coder-V2.5-Dev-APEX-I-NanoPlus-V2.1-GGUF";
      hfFile = "KAT-Coder-V2.5-Dev.APEX-I-NanoPlus-V2.1.gguf";
      quant = "APEX-I-NanoPlus-V2.1";
      mtp.file = "mtp-KAT-Coder-V2.5-Dev-Q4_0.gguf";
    };

    # ---- Medical (Gemma 4 architecture) --------------------------------------
    # MedGemma 2 26B-A4B: gemma4 MoE (26B total, 4B active), multimodal
    # (text + medical images: X-ray, pathology, derm, histology). UD-Q4_K_XL
    # (17 GB) exceeds the card, but --fit spills the expert stack to system
    # RAM and the 4B active path stays on CUDA, like the other MoE coders.
    # imatrix quant. Vision tower comes via --mmproj-auto (mmproj-F16, 1.2 GB,
    # CPU: ANV Vulkan garbles clip_encode). No MTP head in the repo.
    # Google's repo is license-gated but unsloth's GGUF is public.
    # Gemma sampling: temp 1.0 (the APEX default 0.6 is too greedy here).
    "medgemma-2-26B-A4B-it" = model {
      name = "MedGemma 2 26B A4B (UD-Q4_K_XL)";
      tags = [
        "gemma"
        "medical"
        "moe"
      ];
      hf = "unsloth/medgemma-2-26B-A4B-it-GGUF";
      hfFile = "medgemma-2-26B-A4B-it-UD-Q4_K_XL.gguf";
      quant = "UD-Q4_K_XL";
      image = true;
      extra = [ "--temp 1.0 --top-k 64 --top-p 0.95 --min-p 0.0" ];
    };

    # Same model on the ruriww fork's binary (presets.nix `rama`). What that
    # actually buys a Gemma 4 MoE: the fork's generic CUDA work (MMVQ/MMQ decode
    # kernels, fusions, Unsloth UD-quant fast paths, server fixes) — the stock
    # gemma4 model graph. NOT the tiered runtime: expert pool / .rama layout /
    # MTP experts key on the fork's own qwen4exp tensor layout, so the headline
    # Qwen3.8-Flash-Next tricks stay Qwen-only. Fork is CUDA-only: fine here
    # (mmproj already CPU, no MTP). Direct-select only: no "moe" tag, so the
    # `moe` selector doesn't double up (same precedent as Qwen4-35B-A3B-Tiered).
    "medgemma-2-26B-A4B-it-rama" = model {
      name = "MedGemma 2 26B A4B (UD-Q4_K_XL, rama)";
      tags = [
        "gemma"
        "medical"
      ];
      rama = true;
      hf = "unsloth/medgemma-2-26B-A4B-it-GGUF";
      hfFile = "medgemma-2-26B-A4B-it-UD-Q4_K_XL.gguf";
      quant = "UD-Q4_K_XL";
      image = true;
      extra = [ "--temp 1.0 --top-k 64 --top-p 0.95 --min-p 0.0" ];
    };

    # ---- Native audio input (presets.nix audioModel) -------------------------
    # Audio understanding beyond ASR (sound, music, tone, spoken instructions),
    # text out. Send audio as an OpenAI `input_audio` content part (base64 wav/mp3)
    # to /v1/chat/completions. llama.cpp marks audio input experimental, and only
    # the "thinker" side of these omni models exists there (no speech output).
    # Every mmproj below was checked for clip.has_audio_encoder (2026-12-01).
    # Quants: mixed per-tensor where one exists with a working audio mmproj
    # (APEX, unsloth UD, imatrix K); sizes are the GGUF alone, 31 GB RAM total.
    # MMAU (Nemotron Omni report, 2026): Qwen3-Omni 77.5, Nemotron Omni 74.6;
    # VoiceBench: Nemotron 89.4, Qwen3-Omni 88.8. Not available open: Qwen3.5-Omni
    # (API only); MiMo-V2.5 (310B) and Step-Audio-R1 (33B dense, no llama.cpp)
    # don't fit.

    # Best general audio understanding (speech + sound + music) that fits. Q5_K_M
    # imatrix (21.7 GB): ~7 GB of experts in RAM. BF16 mmproj (vision + audio).
    "Qwen3-Omni-30B-A3B-Instruct" = audioModel {
      name = "Qwen3 Omni 30B A3B Instruct (audio)";
      hf = "grapeV-ai/Qwen3-Omni-30B-A3B-Instruct-GGUF:Q5_K_M";
      quant = "Q5_K_M imatrix";
      image = true;
      tools = true;
      tags = [ "qwen3-omni" ];
    };

    # Always thinks (no toggle in its template), so no effort variants. Only
    # ggml-org quants it (Q8_0 is 32.5 GB = too much RAM): Q4_K_M + the Q8_0 mmproj.
    "Qwen3-Omni-30B-A3B-Thinking" = audioModel {
      name = "Qwen3 Omni 30B A3B Thinking (audio)";
      hf = "ggml-org/Qwen3-Omni-30B-A3B-Thinking-GGUF:Q4_K_M";
      quant = "Q4_K_M";
      image = true;
      tools = true;
      thinking = true;
      efforts = [ ];
      sampling = "--temp 0.6 --top-k 20 --top-p 0.95 --min-p 0.0";
      tags = [ "qwen3-omni" ];
    };

    # Describes any audio in detail, no text prompt needed (send audio alone).
    # The i1 repo has no mmproj; the static repo's Q8_0 one has the audio tower.
    "Qwen3-Omni-30B-A3B-Captioner" = audioModel {
      name = "Qwen3 Omni 30B A3B Captioner (audio)";
      hf = "mradermacher/Qwen3-Omni-30B-A3B-Captioner-i1-GGUF";
      hfFile = "Qwen3-Omni-30B-A3B-Captioner.i1-Q5_K_M.gguf";
      mmprojUrl = "https://huggingface.co/mradermacher/Qwen3-Omni-30B-A3B-Captioner-GGUF/resolve/main/Qwen3-Omni-30B-A3B-Captioner.mmproj-Q8_0.gguf";
      quant = "i1-Q5_K_M";
      image = true;
      tags = [ "qwen3-omni" ];
    };

    # Newer (2026), Mamba hybrid: long audio is cheap (trained on clips up to 20
    # min). mudler's APEX-I-Quality (23 GB, Q5/Q6 class, ~8 GB of experts in RAM).
    # Its own mmproj.gguf, like unsloth's, is VISION-ONLY (nemotron_v2_vl, no
    # Parakeet audio tower), so the audio+vision mmproj comes from ggml-org's
    # conversion of the same Reasoning checkpoint.
    "Nemotron-3-Nano-Omni-30B-A3B" = audioModel {
      name = "Nemotron 3 Nano Omni 30B A3B (APEX-I-Quality, audio)";
      hf = "mudler/Nemotron-3-Nano-Omni-30B-A3B-Reasoning-APEX-GGUF";
      hfFile = "Nemotron-3-Nano-Omni-30B-A3B-Reasoning-APEX-I-Quality.gguf";
      mmprojUrl = "https://huggingface.co/ggml-org/NVIDIA-Nemotron-3-Nano-Omni-30B-A3B-GGUF/resolve/main/mmproj-NVIDIA-Nemotron-3-Nano-Omni-30B-A3B-Q8_0.gguf";
      quant = "APEX-I-Quality";
      image = true;
      tools = true;
      thinking = true;
      ctx = 131072;
      sampling = "--temp 0.6 --top-p 0.95 --min-p 0.0";
      tags = [ "nemotron" ];
    };

    # Gemma 4 12B "Unified": no audio encoder at all, raw 16 kHz audio is
    # projected straight in (gemma4ua), so the mmproj is 0.17 GB. Clips up to
    # 30 s. unsloth UD-Q8_K_XL (13.6 GB) fits on the card with the mmproj.
    # Same base model as voice-gpu-gemma-4-12b, which runs --no-mmproj.
    "gemma-4-12b-audio" = audioModel {
      name = "Gemma 4 12B (UD-Q8_K_XL, audio)";
      hf = "unsloth/gemma-4-12b-it-GGUF";
      hfFile = "gemma-4-12b-it-UD-Q8_K_XL.gguf";
      quant = "UD-Q8_K_XL";
      image = true;
      tools = true;
      thinking = true;
      ctx = 131072;
      fitCtx = 32768;
      sampling = "--temp 1.0 --top-k 64 --top-p 0.95 --min-p 0.0";
      tags = [ "gemma" ];
    };

    # Music specialist (NVIDIA, Qwen2.5-7B + AF-Whisper encoder): genre, theory,
    # instrumentation, structure, lyrics. NVIDIA OneWay non-commercial licence.
    # Q8_0 (8 GB) + Q8_0 mmproj, all on the card.
    "music-flamingo" = audioModel {
      name = "Music Flamingo 7B (audio)";
      hf = "mradermacher/music-flamingo-hf-GGUF";
      hfFile = "music-flamingo-hf.Q8_0.gguf";
      quant = "Q8_0";
      ctx = 32768;
      sampling = "--temp 0.2 --top-p 0.9 --min-p 0.0";
      tags = [ "flamingo" ];
    };

    # Mistral Small 3.1 24B + Whisper encoder: strongest TEXT brain of the speech
    # models (Q&A over long recordings, function calls from speech), but mostly
    # speech, little sound/music. Dense, so Q4_K_M (14.3 GB) + the 1.4 GB mmproj
    # spills a few layers to RAM.
    "Voxtral-Small-24B" = audioModel {
      name = "Voxtral Small 24B 2507 (audio)";
      hf = "bartowski/mistralai_Voxtral-Small-24B-2507-GGUF:Q4_K_M";
      quant = "Q4_K_M imatrix";
      tools = true;
      ctx = 32768;
      sampling = "--temp 0.2 --top-p 0.95 --min-p 0.0";
      tags = [ "voxtral" ];
    };
  };

  # Tiny title models (group name = tag only). Device is per mode: Vulkan0 in
  # normal/headless, CPU in saver/igpu (meldesktop.llm.titleDevice). Claim no
  # VRAM, coexist, ttl 120 s.
  igpu = {
    "Qwen3.5-2B" = titleModel {
      name = "Qwen3.5-2B iGPU (titles)";
      hf = "unsloth/Qwen3.5-2B-GGUF";
      ctx = 8192;
      reasoningBudget = 512;
      presencePenalty = "1.5";
    };

    "Qwen3.5-0.8B" = titleModel {
      name = "Qwen3.5-0.8B iGPU (titles)";
      hf = "unsloth/Qwen3.5-0.8B-GGUF";
      ctx = 16384;
      reasoningBudget = 256;
      presencePenalty = "2";
    };
  };
}
