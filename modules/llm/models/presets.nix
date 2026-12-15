# presets.nix — turn a short model literal (models.nix) into a full spec.
#
# A spec is plain data with every default filled in. It names no backend:
# modules/llm/llama-swap turns it into llama-server flags, modules/llm/opencode into an
# OpenCode model entry, so numbers like ctx / maxOutput / reasoningBudget are
# defined exactly once and both sides always agree.
#
#   model      — a main coder on the RTX (CUDA0), full APEX-I-NanoPlus flag set
#   valV3      — `model` preset for the Qwen3.8-27B VAL-APEX-I-NanoPlus-V3 family
#   flashNext  — `model` preset for the Qwen3.8-Flash-Coder / Flash-Next MoE slices
#                (on the ruriww fork's binary, rama = true)
#   tieredModel — a model served by the ruriww fork's serve.sh (rama-serve-<id>)
#   titleModel — a tiny title-generation model; iGPU when idle, CPU when the
#                desktop owns it (meldesktop.llm.titleDevice, modes/specialisations.nix)
#   audioModel — a native audio-input (omni / audio-LM) model on the RTX
{ lib }:
let
  # Arguments (only name + hf are required):
  #   hfFile        — exact GGUF in the repo (-hff), so sidecars (dflash, mmproj)
  #                   are never auto-picked as the primary model
  #   image         — multimodal. mmproj stays on the CPU unless offloadMMProj:
  #                   Intel ANV Vulkan garbles clip_encode.
  #   ctx           — context window (-c, and OpenCode's limit)
  #   fitCtx        — if set, -c is omitted and `--fit on` may shrink context to
  #                   this floor before it offloads layers to system RAM
  #   fitt          — per-model override of the --fit headroom (MiB), default
  #                   null = use the mode's `meldesktop.llm.fitTarget`
  #                   (modes/specialisations.nix: normal 1536, saver 512,
  #                   headless 128; audioModel defaults to 2048 instead —
  #                   --fit ignores mmproj CUDA buffers and the cublas
  #                   workspaces the audio encoder allocates on its first
  #                   forward pass). --fit already measures free VRAM at load
  #                   time; the headroom only guards against something else
  #                   (KWin, an Electron GPU process) growing mid-generation =
  #                   CUDA OOM. Too thin does bite: 2026-11-27 Tiel-Coder-35B-A3B
  #                   in saver at 128 aborted with "CUDA error: out of memory" in
  #                   process_ubatch on the FIRST request (--no-warmup defers the
  #                   compute-buffer hit), with ~0.8 GB of other dGPU use.
  #   kvq           — KV-cache quant for K and V. Keep them equal: only symmetric
  #                   q8_0 has a CUDA FlashAttention kernel.
  #   np            — parallel slots (1 = full context, no KV duplication)
  #   quant         — label surfaced in metadata
  #   mtp           — speculative decoding, see mtpFlags in llama/helpers.nix:
  #                   null | "self" | { file; repo ? hf; nMax ? 2; device ? "igpu"; }
  #   effort        — OpenCode's default reasoning effort (default of the model's
  #                   supported `efforts`; low|medium|high for standard models,
  #                   low|medium|xhigh for the EfficientThink/DAU template family)
  #   reasoningBudget — hard cap (tokens) on the thinking phase (--reasoning-budget)
  #   efforts       — the reasoning_effort levels this model's chat template
  #                   actually accepts (reflected in OpenCode's capabilities and
  #                   generated variants). Standard APEX models use low|medium|high;
  #                   the EfficientThink family uses low|medium|xhigh (its template
  #                   rejects "high"). Set this per model in models.nix.
  #   tags          — free-form labels profiles.nix matches on (family, "unsafe",
  #                   "moe"/"dense", ...). default.nix adds the derivable ones.
  #   extra         — raw llama-server flags appended at the end
  #   rama          — serve with the ruriww fork's binary (rama-server)
  #                   instead of upstream llama.cpp: same llama-server flag set,
  #                   but the fork's QSA/DeltaNet/MoE model-graph optimizations
  #                   apply (architecture-gated, Qwen4Exp = the Flash family).
  #                   NOT the tiered serve.sh runtime — that is tieredModel.
  #                   Fork is CUDA-only: no Vulkan, so no igpu MTP drafts and no
  #                   Vulkan0 mmproj offload (image models must keep it on CPU).
  model =
    {
      name,
      hf,
      hfFile ? null,
      image ? false,
      ctx ? 262144,
      fitCtx ? null,
      mtp ? null,
      fitt ? null,
      kvq ? "q8_0",
      np ? 1,
      rama ? false,
      quant ? "APEX-I-NanoPlus",
      offloadMMProj ? false,
      effort ? "medium",
      reasoningBudget ? 16384,
      efforts ? [
        "low"
        "medium"
        "high"
      ],
      tags ? [ ],
      extra ? [ ],
    }:
    {
      kind = "coder";
      tools = true;
      maxOutput = 32768;
      # hard cap on the thinking phase so a reasoning doom-loop can't eat the context
      inherit
        reasoningBudget
        name
        hf
        hfFile
        image
        ctx
        fitCtx
        mtp
        fitt
        kvq
        np
        rama
        quant
        offloadMMProj
        effort
        efforts
        tags
        extra
        ;
    };

  # 27B dense hybrid, ~11–13 GB: won't fully fit 16 GB VRAM, so a 128K --fit-ctx
  # floor lets --fit spend VRAM on layers instead of KV cache. Embedded MTP head.
  valV3 =
    args:
    model (
      {
        quant = "VAL-APEX-I-NanoPlus-V3";
        image = true;
        ctx = 131072;
        fitCtx = 131072;
        mtp = "self";
      }
      // args
      // {
        tags = [ "dense" ] ++ args.tags or [ ];
      }
    );

  # Qwen3.8 "Flash" (Flash-Coder, Flash-Next): MoE slices that are NOT a 27B.
  # IsValorum's Flash-Coder is a `moe-slice` of the 85 GB base (352 of 512 experts
  # pruned against English Python + SWE-bench, 2.90 BPW), so it is a fragile
  # English-only coding specialist, and its own chat template (always opens
  # <think> unless enable_thinking=false) pairs badly with a long thinking budget:
  # at the plain `model` defaults it looked fast (~46 t/s) but produced garbage
  # ("return null;" loops after a ~16k-token "Thought 5m"). So here:
  #   - thinking is OFF by default (effort "none" -> enable_thinking=false -> the
  #     template emits an empty <think></think>); low/medium/high/xhigh variants
  #     still turn it on, but capped at 4096 tokens instead of 16384
  #   - efforts are what the template accepts (low|medium|high|xhigh + none/off)
  # Untested on the box: the debugging session couldn't load it next to the live
  # coder (VRAM contention), so if it still misbehaves look at ctx first (the
  # vendor quickstart uses 65536, we default to the native 262144).
  # Served by the stock llama.cpp: the ruriww fork's qwen4exp.cpp optimizations
  # would apply, but only the tiered serve.sh model runs the fork (2026-12-04).
  flashNext =
    args:
    model (
      {
        effort = "none";
        efforts = [
          "low"
          "medium"
          "high"
          "xhigh"
        ];
        reasoningBudget = 4096;
      }
      // args
      // {
        tags = [ "qwen3.8-flash" ] ++ args.tags or [ ];
      }
    );

  # Qwen3.8-Flash-Next on the ruriww fork's tiered MoE runtime (~94 GiB GGUF:
  # dense weights + an expert cache in VRAM, the other experts mmapped from the
  # NVMe). llama-swap runs the fork's serve.sh as is, with only --port added: every
  # flag and MOE_* knob is the fork's (SERVE.md). The numbers below only describe
  # serve.sh to OpenCode. They are copies, because the tablet builds the OpenCode
  # config without the private fork source; the desktop build checks them against
  # serve.sh (llama-swap/helpers.nix checkServeSh) and fails with the right values
  # when the fork changes them.
  #   files — { "<name serve.sh expects under models/>" = source; }, each source
  #           as in llama-swap/helpers.nix fileOf: an absolute path (used in
  #           place), { url; hash; }, or { hf; file; hash; rev ? "main"; } (both
  #           fetched into the Nix store). Names must match what the fork's
  #           serve.sh opens (read its MODEL/PLE/MMPROJ lines); an mmproj entry
  #           turns images on (set image = true too).
  #   forkDir — the fork's launch/<forkDir>/ folder holding this model's serve.sh,
  #           chat_template.jinja and expert-pins.txt (the fork moved every model's
  #           launcher into its own folder in launch/).
  tieredModel =
    {
      name,
      quant,
      files,
      forkDir ? "Qwen3.8-Flash-Next",
      # the context window. NOT serve.sh's CTX: the `tiered` profile (llama-swap/
      # helpers.nix) appends its own -c, which wins over serve.sh's — this value
      # is the source of truth on NixOS (serve.sh's CTX only governs running the
      # fork standalone). The window is pay-as-you-go (KV lending: the unused
      # tail is lent to expert slots), so 256k costs nothing until a session
      # actually uses it; only tokens in the session cost VRAM (~14 KiB/token
      # q8_0). Watch pinned host RAM if the fork's buffers start scaling with -c
      # (2026-11-27/28 OOM history: CLAUDE.md, "Context" + "Memory" notes).
      ctx ? 262144,
      # serve.sh: -n. OpenCode's limit.output; OpenCode sizes max_tokens = min(this,
      # room left) and the server also caps output to the context left. Not SERVE.md's
      # example 32000: that is exactly xhigh's cap + answer, so any trim cut xhigh.
      maxOutput ? 131072,
      # serve.sh: MOE_EFFORT_BUDGETS (thinking cap per effort, max = % of the room)
      effortCaps ? {
        low = 1000;
        medium = 4000;
        high = 12000;
        xhigh = 20000;
      },
      maxPct ? 70,
      # serve.sh: MOE_THINK_ANSWER (server default 12000), answer room on top of the cap
      answer ? 12000,
      image ? false,
      effort ? "low",
      efforts ? [
        "low"
        "medium"
        "high"
        "xhigh"
        "max"
      ],
      tags ? [ ],
      # Local overrides on top of serve.sh:
      #   env  — exported right before serve.sh's final exec (the later export
      #          wins; merged over the preset defaults below)
      #   args — extra llama-server flags (serve.sh appends "$@"; the last one wins)
      #   cpus — taskset CPU list for the whole server
      #   cacheRamMiB — --cache-ram + --cache-idle-slots (park idle sessions in RAM)
      env ? { },
      args ? [ ],
      cpus ? null,
      cacheRamMiB ? null,
      # DCP compress nudges (opencode/dcp.nix) in absolute tokens: reminders from
      # `min`, strong nudges from `max`. Fixed, NOT scaled with ctx: the window is
      # headroom before native compaction, while sessions are kept around the size
      # that decodes fast (KV lending: every token in the session costs expert-cache
      # VRAM; measured ~62 t/s at 80-120k, ~55 at 120-140k). null = DCP's % defaults.
      compressAt ? null
      /*
        {
          min = 70000;
          max = 113000;
        }
      */
      ,
    }:
    let
      # OpenCode's native compaction point (compaction.buffer = 0: a last resort, DCP
      # compresses long before). serve.sh keeps MOE_THINK_ROOM_ERROR on, so a request
      # whose effort no longer fits gets the server's context-overflow error, and
      # OpenCode compacts right then: xhigh from ~ctx-32000 (at 262144: ~230k),
      # high from ~ctx-22000 (~240k); at the old 163840 window that was 131k/139k
      # (2026-11-27 log: a 133k session at xhigh, 133398 + 20000 + 12000 > 163840).
      # This limit is the backstop for the cheaper efforts, which still fit past
      # that: ctx - (largest cap / 2 + answer) = 262144 - 22000 = 240144.
      # The fork's near-limit tolerance (10 %, server-context.cpp refuse()) keeps
      # OpenCode's shrinking max_tokens from tripping the invalid-request error there.
      # DCP's nudges (opencode/dcp.nix) are relative to the same inputLimit.
      inputLimit = ctx - (lib.foldl' lib.max 0 (lib.attrValues effortCaps) / 2 + answer);
    in
    {
      kind = "tiered";
      tools = true;
      mtp = "sidecar"; # in serve.sh; only here for the derived "mtp" tag
      reasoningBudget = effortCaps.xhigh or (lib.foldl' lib.max 0 (lib.attrValues effortCaps)); # max has no fixed one
      inherit inputLimit compressAt;
      inherit
        name
        quant
        files
        forkDir
        ctx
        maxOutput
        effortCaps
        maxPct
        answer
        image
        effort
        efforts
        tags
        cpus
        cacheRamMiB
        ;
      args = args ++ ["--spec-draft-n-max 1"];
      # Direct stores into GPU memory (fork SERVE.md §Direct stores): expert-
      # cache slot buffers are CPU-mapped and the uploader stores weights into
      # them directly instead of staging in pinned memory and copying (~105 ->
      # ~83 us per upload; exact output, time/token measured neutral). serve.sh
      # ships this off out of caution about fragmented-VRAM slow mappings, but
      # MOE_RM_PIECES (default on, and GGML_CUDA_RM_MAP is compiled in for our
      # x86-64 Linux builds) fixes that case; a failed mapping falls back
      # automatically. MOE_DYN_VK_PROBE stays off: a no-op safety net since
      # MOE_RM_PIECES that once cost ~3% decode on Flash-Next. Per-model env
      # overrides this.
      env = {
        MOE_DYN_VK = 3;
        MOE_POOL_PIN_MB = 8192 * 2;
      }
      // env;
    };

  # strataModel — a model served by Strata (https://github.com/Niko1221/Strata),
  # the RAM/SSD-tiered Qwen3.8-Flash-Next runtime: its own C++ engine + Python
  # server (an OpenAI/Anthropic API shaped like llama-server, so llama-swap
  # profiles it as a `cmd` kind — see llama-swap/helpers.nix strataServe).
  # The weights are NOT nix-managed: Strata's setup.py downloads a pack into
  # `dataDir` (models.nix documents the exact one-time command for this box).
  #   dataDir         — where setup.py --data-dir put the pack (pack/full/...)
  #   nativeGguf      — the model's first GGUF shard, read at RUNTIME by the
  #                     engine (--native: the dense/native compute contract);
  #                     the pack alone is not a runnable model
  #   pleGguf         — the second GGUF shard (--ple-gguf, the per-layer
  #                     token-embedding table; a required engine flag)
  #   modelGguf       — a GGUF of the same family, read at RUNTIME (a boot
  #                     service) to extract tokenizer + chat template
  #   tokenizerDir    — where that extraction lands (default under dataDir)
  #   strataArgs      — extra raw engine flags for Strata only (e.g. --mmap-experts)
  #   lazy            — server binds the API before loading the engine
  #                     (llama-swap's checkEndpoint answers instantly; Strata
  #                     loads on the first request, like the tiered profile)
  strataModel =
    {
      name,
      quant,
      dataDir,
      nativeGguf,
      pleGguf,
      modelGguf,
      tokenizerDir ? "${dataDir}/tokenizer",
      ctx ? 131072,
      maxOutput ? 16384,
      reasoningBudget ? 32768,
      effort ? "medium",
      efforts ? [
        "low"
        "medium"
        "high"
      ],
      strataArgs ? [ ],
      # Strata's server guards its localhost API against DNS rebinding when
      # it has no API key: every Host that isn't localhost/an IP/this PC's
      # own name is refused 403. llama-swap forwards the CALLER's Host
      # header verbatim, so the name the LAN uses for llama-swap itself must
      # be allowed here. IPs pass on their own; "*" (if ever wanted) turns
      # the check off entirely.
      allowedHosts ? [ "llama-swap.melhome.me" ],
      lazy ? true,
      cpus ? null,
      tokenizerWaitSecs ? 600,
      tags ? [ ],
    }:
    {
      kind = "strata";
      tools = true;
      image = false;
      inherit
        name
        quant
        dataDir
        nativeGguf
        pleGguf
        modelGguf
        tokenizerDir
        ctx
        maxOutput
        reasoningBudget
        effort
        efforts
        lazy
        cpus
        tokenizerWaitSecs
        tags
        allowedHosts
        ;
      # The server (serve/server.py) reads the context back OUT of the engine
      # args (--max-context/--max-ctx/--context, default 4096) and sizes its
      # own limits from it — so `ctx` must reach the engine as a flag, or the
      # server silently caps at 4096 while llama-swap's metadata advertises
      # ctx. This is the ONLY flag the preset injects: Strata is its own
      # runtime (its pack format, its downloads, its defaults), so nothing
      # from the llama.cpp presets is fed to it. Exactly one --max-context:
      # the server reads the FIRST occurrence, the engine the LAST, so a
      # duplicate in strataArgs would make them disagree.
      engineArgs = [
        "--max-context"
        (toString ctx)
      ]
      ++ strataArgs;
    };

  # Tiny always-ready title models (device per mode: meldesktop.llm.titleDevice).
  # Thinking off by default.
  # presencePenalty is a STRING because Nix renders floats as "1.500000".
  titleModel =
    {
      name,
      hf,
      ctx,
      reasoningBudget,
      presencePenalty,
      effort ? "none",
      efforts ? [
        "low"
        "medium"
        "high"
      ],
      tags ? [ ],
    }:
    {
      kind = "title";
      tools = false;
      image = false;
      maxOutput = 2048;
      inherit
        name
        hf
        ctx
        reasoningBudget
        presencePenalty
        effort
        efforts
        tags
        ;
    };

  # Native audio-INPUT models (speech, sound, music understanding; text out), for
  # experimenting. Not coders and not in any profile: each one claims the whole
  # RTX like a coder (llama-swap/default.nix routing) and offloads MoE experts to
  # RAM with --fit, like the coders. The audio encoder lives in the mmproj and runs
  # on CUDA0 (an encoder on the CPU is slow, and Vulkan0/ANV garbles clip_encode).
  # Check a new mmproj really HAS the audio tower (clip.has_audio_encoder in its
  # GGUF header): plenty of omni repos ship a vision-only one.
  #   hf        — "repo" or "repo:QUANT" (-hf)
  #   hfFile    — exact GGUF (-hff); needed when the quant name isn't a tag
  #   mmprojUrl — mmproj from another repo (-mmu), when the model's repo has none
  #               with audio; null = pick the repo's own (--mmproj-auto: closest
  #               quant bits to the model's)
  #   thinking  — the model can think: -rea on (+ --reasoning-budget), else -rea off
  #   efforts   — the effort variants OpenCode offers; default low/medium/high when
  #               thinking, none otherwise. [] for a model that always thinks
  #               (the variants would do nothing)
  #   sampling  — the vendor's recommended sampler flags
  #   image     — the mmproj also has a vision tower
  #   ctx / fitCtx / fitt / kvq — as in `model`
  audioModel =
    {
      name,
      hf,
      quant,
      hfFile ? null,
      mmprojUrl ? null,
      image ? false,
      tools ? false,
      thinking ? false,
      efforts ? lib.optionals thinking [
        "low"
        "medium"
        "high"
      ],
      effort ? (if thinking then "medium" else "none"),
      reasoningBudget ? 8192,
      ctx ? 65536,
      fitCtx ? null,
      # --fit budgets model + KV + compute only; it never counts the mmproj
      # CUDA buffers or the cublas workspaces the audio encoder allocates on
      # its first forward pass — thin headroom OOM-aborts there (2026-12-02:
      # gemma-4-12b-audio at 128 MiB, qwen3-omni-30b with the mode default).
      # Audio models therefore default to 2 GiB headroom; override per model.
      fitt ? 2048,
      kvq ? "q8_0",
      maxOutput ? 16384,
      sampling ? "--temp 0.7 --top-k 20 --top-p 0.8 --min-p 0.0",
      tags ? [ ],
      extra ? [ ],
    }:
    {
      kind = "audio";
      audio = true;
      inherit
        efforts
        name
        hf
        quant
        hfFile
        mmprojUrl
        image
        tools
        thinking
        effort
        reasoningBudget
        ctx
        fitCtx
        fitt
        kvq
        maxOutput
        sampling
        tags
        extra
        ;
    };

  # Home Assistant voice model (the `jarvis` selector in profiles.nix), thinking off.
  # A voice turn is 2-3 short tool rounds, so generation speed is what you wait on.
  #   hf      — "repo:QUANT" (llama-server -hf syntax)
  #   device  — "cpu" (taskset-pinned to the P-cores) or "cuda" (all on the RTX)
  #   vramMiB — what a cuda model claims of llama-swap's `vram` capacity pool
  #             (measured: gemma-4-12b Q4_K_M at 32k ctx ≈ 9.2 GiB)
  #   ttl     — llama-swap idle unload, seconds (-1 = inherit llama-swap's
  #             globalTTL, set per mode in modes/specialisations.nix; 0 = never).
  #             The CPU model pins a short one because it MUST unload eventually:
  #             while it is loaded the `fit` selector prefers it over a cold GPU
  #             model, so the GPU one would never come back. The GPU one follows
  #             the mode's globalTTL (and the capacity router evicts it for a
  #             coder long before that anyway).
  #   cpus    — taskset CPU list (0-15 = the 8 P-cores incl. HT siblings on the 14700K)
  #   ctx     — 32768: sized for mcp_assist's worst-case prompt (technical
  #             prompt + full entity index + 10-turn history overflowed 16384;
  #             "ctx too short", 2026-12). KV is cheap: measured 512 MiB at 16k
  #             on the CPU 4B (n_head_kv=4), so ~1 GiB here.
  voiceModel =
    {
      name,
      hf,
      device ? "cpu",
      vramMiB ? 3600,
      ttl ? (if device == "cpu" then 600 else -1),
      ctx ? 32768,
      cpus ? "0-15",
      threads ? 8,
      batchThreads ? 16,
      efforts ? [
        "low"
        "medium"
        "high"
      ],
      tags ? [ ],
      extra ? [ ],
    }:
    {
      kind = "voice";
      tools = true;
      image = false;
      # thinking is forced off (-rea off, budget 0): the llama-swap discovery
      # metadata (llama-swap/helpers.nix metaFor) reads `thinking` to mark
      # reasoning.supported = false, so no client builds effort variants for a
      # voice model that would ignore them.
      thinking = false;
      maxOutput = 512;
      reasoningBudget = 0;
      effort = "none";
      inherit
        name
        hf
        device
        vramMiB
        ttl
        ctx
        cpus
        threads
        batchThreads
        efforts
        tags
        extra
        ;
    };
in
{
  inherit
    model
    valV3
    flashNext
    tieredModel
    strataModel
    titleModel
    voiceModel
    audioModel
    ;
}
