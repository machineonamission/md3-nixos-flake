# helpers.nix — turn a model spec (modules/llm/models) into a llama-swap entry.
#
#   entry     — spec -> { name; cmd; checkEndpoint; capabilities; metadata; ... }
#   llama-cpp — the unified CUDA + Vulkan build every entry runs
#   llama-cpp-ruby — the ruriww fork (CUDA only), binaries renamed ruby-llama-*
{
  lib,
  pkgs-llama,
  llama-cpp-src, # flake input `llama-cpp` (master, flake = false)
  llama-cpp-ruby-src, # flake input `llama-cpp-ruby` (local fork checkout, flake = false)
  strata-pkgs, # modules/llm/strata — Strata engine/python packaging + launchers (this file keeps only the entry kind)
  fitTarget, # meldesktop.llm.fitTarget: the mode's --fit headroom (MiB); a spec's `fitt` overrides
  titleDevice, # meldesktop.llm.titleDevice: "Vulkan0" (iGPU idle) or "cpu" (desktop owns the iGPU: saver/igpu)
  compactionHeadroomPct, # models/default.nix: reply room below ctx when a spec has no inputLimit
}:
let
  # Upstream's own Nix expression from a llama.cpp source tree (it tracks the
  # tree, and its web UI uses importNpmLock, so bumps never need a hash update).
  # CUDA arch comes from pkgs-llama's cudaCapabilities ("12.0").
  build =
    src: backends: cpuFlags:
    let
      scope = pkgs-llama.callPackage "${src}/.devops/nix/scope.nix" {
        llamaVersion = "0-unstable-${lib.substring 0 8 src.lastModifiedDate}";
      };
    in
    (scope.llama-cpp.override backends).overrideAttrs (old: {
      cmakeFlags =
        old.cmakeFlags
        ++ cpuFlags
        ++ [
          # shown by `llama-server --version` and /props
          (lib.cmakeFeature "LLAMA_BUILD_COMMIT" src.shortRev)
        ];
    });

  # One binary that sees BOTH devices:
  #   CUDA0   -> RTX 5070 Ti (weights of the main coders)
  #   Vulkan0 -> Intel iGPU  (title models when the iGPU is idle — per mode,
  #              see titleDevice — + separate MTP draft heads)
  llama-cpp =
    build llama-cpp-src
      {
        useCuda = true;
        useVulkan = true;
      }
      [
        # Upstream's expression builds ONE generic CPU backend; inside the Nix
        # sandbox that means no AVX2/AVX-VNNI, which cripples the CPU voice model.
        # Build every CPU variant and pick at runtime (same as nixpkgs).
        (lib.cmakeBool "GGML_CPU_ALL_VARIANTS" true)
        (lib.cmakeBool "GGML_BACKEND_DL" true)
        (lib.cmakeFeature "GGML_BACKEND_DIR" "${placeholder "out"}/bin")
      ];

  # The fork is CUDA-only (its trellis quants, fusions and KV lending are CUDA
  # kernels; Vulkan is untested there). libllama calls into the CPU backend
  # directly (fused MoE expert op), so it can't be a dlopen'd backend: one CPU
  # backend linked in, built for the i7-14700K (Raptor Lake: AVX2 + AVX-VNNI, no
  # AVX-512). All listed explicitly: in the Nix sandbox (SOURCE_DATE_EPOCH set)
  # ggml turns its default ISA flags off.
  # Only its llama-* executables are exposed, renamed ruby-llama-*, so it sits
  # next to `llama-cpp` in systemPackages without colliding.
  llama-cpp-ruby-unwrapped = build llama-cpp-ruby-src { useCuda = true; } (
    map (isa: lib.cmakeBool "GGML_${isa}" true) [
      "SSE42"
      "AVX"
      "AVX2"
      "FMA"
      "F16C"
      "BMI2"
      "AVX_VNNI"
    ]
  );
  llama-cpp-ruby =
    pkgs-llama.runCommand "llama-cpp-ruby-${llama-cpp-ruby-unwrapped.version}"
      {
        passthru.unwrapped = llama-cpp-ruby-unwrapped;
        meta.mainProgram = "ruby-llama-server";
      }
      ''
        mkdir -p $out/bin
        for f in ${llama-cpp-ruby-unwrapped}/bin/llama-*; do
          [ -x "$f" ] && [ ! -d "$f" ] || continue
          ln -s "$f" "$out/bin/ruby-$(basename "$f")"
        done
        test -e $out/bin/ruby-llama-server
      '';

  # A model file source (models.nix `files`) -> a path llama-server can open:
  #   "/abs/path.gguf"                  used in place (not copied; checked at load)
  #   { url; hash; }                    fetched into the Nix store
  #   { hf = "owner/repo"; file; hash; rev ? "main"; }   same, from Hugging Face
  # Fetched files are fixed-output derivations: put lib.fakeHash, build, and copy
  # the hash nix prints. A fetch the size of the model needs that much free disk.
  fileOf =
    src:
    if builtins.isString src then
      src
    else
      pkgs-llama.fetchurl {
        url = src.url or "https://huggingface.co/${src.hf}/resolve/${src.rev or "main"}/${src.file}";
        inherit (src) hash;
        name = baseNameOf (src.file or src.url);
      };

  # serve-<id>: the fork's own serve.sh for one tiered model (its MOE_* tuning,
  # chat template and expert pins stay in the fork). The fork keeps each model's
  # launcher in launch/<forkDir>/ and resolves its files relative to itself —
  # model GGUFs under $HERE/../.., chat_template.jinja and expert-pins.txt next
  # to serve.sh — so share/ mirrors that depth, and s.files (presets.nix
  # tieredModel) maps each name serve.sh expects under models/ to its source.
  # A differently tiered GGUF needs its own serve.sh (its -ot pattern and pins
  # are tied to one tier layout). Extra args go to llama-server last (e.g.
  # --port, overriding serve.sh's 8080).
  tieredServe =
    id: s:
    let
      fork = "${llama-cpp-ruby-src}/launch/${s.forkDir}";
    in
    pkgs-llama.runCommand "ruby-serve-${id}" { meta.mainProgram = "ruby-serve-${id}"; } ''
      share=$out/share/ruby-serve
      mkdir -p $share/models $share/launch/${s.forkDir} $out/bin
      install -m755 ${fork}/serve.sh $share/launch/${s.forkDir}/serve.sh
      ln -s ${fork}/chat_template.jinja $share/launch/${s.forkDir}/chat_template.jinja
      ${lib.optionalString (lib.pathExists (
        fork + "/expert-pins.txt"
      )) "ln -s ${fork}/expert-pins.txt $share/launch/${s.forkDir}/expert-pins.txt"}
      patchShebangs $share/launch/${s.forkDir}/serve.sh
      ${lib.optionalString (s.env != { }) ''
        # serve.sh hardcodes its MOE_* exports, so overrides go in right before
        # its final exec (the later export wins). Plain flags need no patch:
        # serve.sh appends "$@" to llama-server's args and the last one wins.
        substituteInPlace $share/launch/${s.forkDir}/serve.sh --replace-fail 'exec "$SRV"' ${lib.escapeShellArg ''${lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg (toString v)}
") s.env)}exec "$SRV"''}
      ''}
      ${lib.concatStrings (
        lib.mapAttrsToList (name: src: "ln -s ${fileOf src} $share/models/${name}\n") s.files
      )}
      cat > $out/bin/ruby-serve-${id} <<EOF
      #!${pkgs-llama.runtimeShell}
      export LLAMA_SERVER="\''${LLAMA_SERVER:-${llama-cpp-ruby-unwrapped}/bin/llama-server}"
      exec $share/launch/${s.forkDir}/serve.sh "\$@"
      EOF
      chmod +x $out/bin/ruby-serve-${id}
    '';
  # withHf: llama-server behind a launcher that does two things llama.cpp won't:
  #
  # 1. Hugging Face auth. llama.cpp only reads $HF_TOKEN (or -hft), never
  #    huggingface_hub's token file, so the launcher resolves it the way the `hf`
  #    CLI does: $HF_TOKEN, else the systemd credential `hf-token` (llama-swap/
  #    default.nix loads melody's `hf auth login` token, the service can't read
  #    /home), else $HF_TOKEN_PATH, else $HF_HOME/token (~/.cache/huggingface/token).
  #    A token gives gated repos and higher rate limits; without one, public
  #    downloads still work.
  # 2. Download progress in the logs. llama.cpp draws its progress bar only on a
  #    TTY, and llama-swap captures output through a pipe. So while partial
  #    downloads (*.downloadInProgress) exist under $LLAMA_CACHE, it prints one
  #    line per file every 5 s (size + rate). It gives up after 30 s with nothing
  #    in progress, and dies with the server.
  withHf =
    name: bin:
    pkgs-llama.writeShellScript "${name}-hf" ''
      if [ -z "''${HF_TOKEN:-}" ]; then
        for f in "''${CREDENTIALS_DIRECTORY:-/nonexistent}/hf-token" "''${HF_TOKEN_PATH:-}" \
          "''${HF_HOME:-''${HOME:-/nonexistent}/.cache/huggingface}/token"; do
          if [ -n "$f" ] && [ -s "$f" ] && [ -r "$f" ]; then
            HF_TOKEN=$(tr -d '[:space:]' < "$f")
            export HF_TOKEN
            break
          fi
        done
      fi

      cache=''${LLAMA_CACHE:-}
      if [ -n "$cache" ] && [ -d "$cache" ]; then
        server=$$
        (
          declare -A last
          idle=0
          while kill -0 "$server" 2>/dev/null && [ "$idle" -lt 6 ]; do
            parts=$(find "$cache" -name '*.downloadInProgress' -printf '%s %P\n' 2>/dev/null)
            if [ -z "$parts" ]; then
              idle=$((idle + 1))
            else
              idle=0
              while read -r size path; do
                rate=$(( (size - ''${last[$path]:-$size}) / 5 / 1048576 ))
                last[$path]=$size
                # models--<org>--<repo>/blobs/<sha256>.downloadInProgress
                repo=''${path%%/*}
                repo=''${repo#models--}
                blob=''${path##*/}
                printf '\e[36m[download]\e[0m %s (blob %.12s)  %d MiB  (%d MiB/s)\n' \
                  "''${repo/--//}" "$blob" $((size / 1048576)) "$rate" >&2
              done <<< "$parts"
            fi
            sleep 5
          done
        ) &
      fi

      exec ${bin} "$@"
    '';

  # The llama.cpp the models run on: upstream master by default, the ruriww fork's
  # binary (ruby-llama-server) for specs with `ruby = true` (presets.nix).
  server = withHf "llama-server" (lib.getExe' llama-cpp "llama-server");
  rubyServer = withHf "ruby-llama-server" (lib.getExe' llama-cpp-ruby "ruby-llama-server");

  # Every model logs the same way (llama-swap's log view + journal, `logToStdout`
  # in default.nix): -lv 4 = trace, one step above info (prompt-cache and slot
  # scheduling decisions). Not 5 (debug): that logs a line per generated token.
  # Colors are forced on: llama.cpp's `auto` sees llama-swap's pipe, not a TTY.
  logFlags = "-lv 4 --log-colors on --log-prefix --log-timestamps";

  # Where a SEPARATE draft head runs. igpu keeps 100% of the RTX VRAM for the coder.
  draftDevice = {
    igpu = [ "--spec-draft-device Vulkan0 --spec-draft-ngl all" ];
    cpu = [ "--spec-draft-device none --spec-draft-ngl 0" ];
    cuda = [ "--spec-draft-device CUDA0 --spec-draft-ngl all" ];
  };

  # MTP speculative-decode flags. `mtp` is one of:
  #   null   — no speculative decoding
  #   "self" — MTP head embedded in the main GGUF (e.g. blk.64.*)
  #   { file; repo ? <model repo>; nMax ? 2; device ? "igpu"; }
  #          — separate draft .gguf
  mtpFlags =
    hf: mtp:
    if mtp == null then
      [ ]
    else if mtp == "self" then
      [ "--spec-draft-n-max 4" ]
    else
      [
        "--spec-draft-hf ${mtp.repo or hf}"
        "--spec-draft-model ${mtp.file}"
        "--spec-draft-n-max ${toString (mtp.nMax or 2)}"
        "-ctkd q8_0 -ctvd q8_0"
      ]
      ++ draftDevice.${mtp.device or "igpu"};

  capabilities = s: {
    "in" = [ "text" ] ++ lib.optional s.image "image" ++ lib.optional (s.audio or false) "audio";
    out = [ "text" ];
    inherit (s) tools;
    context = s.ctx;
  };

  # ---- Discovery metadata (one block, every entry kind) ----------------------
  # llama-swap serves each entry's `metadata` verbatim under `meta.llamaswap`
  # on /v1/models — the block discovery clients (the llama-claw OpenCode
  # plugin, opencode-models-discovery, ...) read. It is DERIVED from the spec
  # here, once: efforts ladder, default effort, limits and thinking mode are
  # already defined in presets.nix/models.nix, and per-model or per-kind
  # metadata would only be a second source of truth waiting to drift.
  #   reasoning.efforts   — levels the chat template accepts (spec `efforts`;
  #                         [] = no selectable levels: always-thinking, or
  #                         none at all)
  #   reasoning.default   — the spec's default effort (`effort`); "none" =
  #                         thinking off via chat_template_kwargs
  #                         .enable_thinking=false (the #noreasoning variant)
  #   reasoning.supported — false = thinking is off server-side no matter what
  #                         the request says (voice: -rea off; audio models
  #                         without a thinking mode): clients must not build
  #                         effort variants. (spec `thinking`, default true)
  #   input_limit         — the room OpenCode may spend on a prompt (its
  #                         compaction point, compaction.buffer = 0): the
  #                         tiered spec's inputLimit (serve.sh reserves the
  #                         thinking + answer room), else ctx minus the
  #                         compaction headroom — the exact rule
  #                         llama-claw (meta.llamaswap.input_limit) and dcp.nix derive, so limits and
  #                         DCP thresholds agree whichever path discovers them.
  inputLimitFor = s: s.inputLimit or (s.ctx - s.ctx * compactionHeadroomPct / 100);
  metaFor = s: {
    # max_input_tokens duplicates capabilities.context on purpose: the
    # top-level field only exists when capabilities do, and llama-claw reads
    # the meta key as its context fallback (selectors have no capabilities —
    # llama-swap renders none for them).
    max_input_tokens = s.ctx;
    max_output_tokens = s.maxOutput;
    input_limit = inputLimitFor s;
    reasoning = {
      supported = s.thinking or true;
      efforts = s.efforts or [ ];
      default = s.effort;
    };
  };

  # Main coder on the RTX (CUDA0), full APEX-I-NanoPlus flag set.
  # s.ruby runs it on the ruriww fork's binary: same llama-server flags (the fork
  # has --fit/--repack/--cache-idle-slots), plus its Qwen4Exp model-graph
  # optimizations for the Flash family. The fork is CUDA-only, so a ruby model
  # must not use igpu MTP drafts or Vulkan0 mmproj offload (image = false,
  # mtp = null, offloadMMProj = false).
  coder = s: {
    inherit (s) name;
    cmd = toString (
      [
        (if s.ruby or false then rubyServer else server)
        "--port \${PORT}"
        "-hf ${s.hf}"
      ]
      ++ lib.optional (s.hfFile != null) "-hff ${s.hfFile} --mmproj-auto"
      ++ [
        "--image-min-tokens 1024"
        "--load-mode auto"
        "-t 8 -tb 16"
        "--poll 50"
        "-dev CUDA0 -ngl auto -mg 0"
        "-fa on"
        "--repack"
        "--fit on"
        (if s.fitCtx != null then "--fit-ctx ${toString s.fitCtx}" else "-c ${toString s.ctx}")
        # one headroom per boot mode (modes/specialisations.nix), unless the spec
        # pins its own
        "-fitt ${toString (if s.fitt != null then s.fitt else fitTarget)}"
        (if s.offloadMMProj then "--mmproj-offload --mmproj-device Vulkan0" else "--no-mmproj-offload")
        # vendor sampling defaults
        "--temp 0.6 --top-k 20 --top-p 0.95 --min-p 0.05"
        "-rea on"
        "--jinja"
        "--cache-type-k ${s.kvq} --cache-type-v ${s.kvq}"
        "--spec-type ${if s.mtp != null then "draft-mtp" else "none"}"
        "--host 0.0.0.0"
        "-np ${toString s.np}"
        "-cb --cache-prompt --cache-ram -1 --cache-idle-slots"
        "--slots --threads-http -1 --metrics --webui"
        logFlags
        "--no-warmup"
        "--n-predict ${toString s.maxOutput}"
        "--reasoning-budget ${toString s.reasoningBudget}"
        # penalties OFF (vendor requirement for code: otherwise `{` `=` and
        # indentation tokens get penalised and the model swaps characters)
        "--repeat-penalty 1.0 --presence-penalty 0.0 --frequency-penalty 0.0"
      ]
      ++ s.extra
      ++ mtpFlags s.hf s.mtp
    );
    checkEndpoint = "/health";
    capabilities = capabilities s;
    # surfaced verbatim in /v1/models meta.llamaswap
    metadata =
      (metaFor s)
      // {
        hf_repo = s.hf;
        inherit (s) quant;
      }
      // lib.optionalAttrs (s.hfFile != null) { hf_file = s.hfFile; };
  };

  # Tiny always-ready title model; ttl unloads it after 120 s idle.
  # Device is per mode (meldesktop.llm.titleDevice): Vulkan0 while the iGPU is
  # idle (normal/headless); CPU in saver/igpu, where the desktop itself renders
  # on the iGPU — a Vulkan title gen there queues behind the compositor
  # (~9 t/s) and stutters the desktop. CPU form = the voice CPU convention.
  title = s: {
    inherit (s) name;
    cmd = toString [
      server
      "--port \${PORT}"
      "-hf ${s.hf}"
      "--temp 0.6 --top-k 20 --top-p 0.95 --min-p 0.0"
      "--presence-penalty ${s.presencePenalty}"
      "-c ${toString s.ctx}"
      "--reasoning-budget ${toString s.reasoningBudget}"
      "--n-predict ${toString s.maxOutput}"
      "--jinja"
      "--host 0.0.0.0"
      "-np 1 -t 4 -tb 8"
      "--no-warmup"
      (if titleDevice == "cpu" then "--device none -ngl 0" else "--device ${titleDevice}")
      logFlags
    ];
    checkEndpoint = "/health";
    ttl = 120;
    metadata = metaFor s;
    capabilities = capabilities s;
  };
  # Home Assistant voice model. ttl and VRAM claim are set in llama-swap/default.nix
  # from the spec (presets.nix voiceModel): the CPU one pins 600 s idle, the GPU
  # one inherits the mode's globalTTL.
  # Benchmarked 2026-11-27 on the real HA Assist request (~7.8k-token prompt,
  # 50 tools): the iGPU is ~2x SLOWER than the CPU here (Qwen3.5-4B: Vulkan0
  # 48 t/s prefill / 4.6 t/s gen vs CPU 143 / 11), and it is busy rendering the
  # desktop/video in saver mode anyway, so this deliberately avoids it.
  # Pinning to the P-cores is worth ~20% generation speed. ngram-mod speculation
  # is lossless and ~5% faster (tool-call JSON repeats names from the prompt); a
  # Qwen3.5-0.8B draft model was slower (≈0% acceptance), no MTP head in the GGUF.
  #
  # device = "cuda": the same model fully on the RTX, for when no coder holds it
  # (loads on demand through the `voice` selector; any coder evicts it via the
  # capacity router, and the mode's globalTTL unloads it when left alone).
  # -rea off on BOTH: HA sends enable_thinking=true + reasoning_effort=low so that a
  # warm coder (Tiel is reasoning-mandatory and stops calling tools without it)
  # thinks a little; these voice models must ignore that and stay non-thinking.
  voice = s: {
    inherit (s) name;
    cmd = toString (
      lib.optionals (s.device == "cpu") [
        (lib.getExe' pkgs-llama.util-linux "taskset")
        "-c ${s.cpus}"
      ]
      ++ [
        server
        "--port \${PORT}"
        "-hf ${s.hf}"
        "--no-mmproj"
      ]
      ++ (
        if s.device == "cuda" then
          [ "-dev CUDA0 -ngl all -t 4 -tb 8" ]
        else
          [
            "--device none -ngl 0"
            "-t ${toString s.threads} -tb ${toString s.batchThreads}"
          ]
      )
      ++ [
        "-c ${toString s.ctx}"
        "-np 1"
        "-fa on"
        "--jinja"
        "-rea off --reasoning-budget 0"
        "--n-predict ${toString s.maxOutput}"
        # HA's Assist prompt + tool list is a static ~6-8k-token prefix (live
        # state comes through the GetLiveContext tool), so with the prompt cache
        # every turn after the first is a few-token prefill.
        "--cache-prompt --cache-ram -1"
        "--spec-type ngram-mod"
        "--host 0.0.0.0"
        "--no-warmup"
        logFlags
      ]
      ++ s.extra
    );
    checkEndpoint = "/health";
    metadata = (metaFor s) // {
      hf_repo = s.hf;
    };
    capabilities = capabilities s;
  };
  # Native audio-input model (presets.nix audioModel) on the RTX: placed like a
  # coder (--fit spills MoE experts to RAM, claims the whole card), with the mmproj
  # (audio encoder + projector, often a vision tower too) on CUDA0. --fit counts the
  # mmproj in its budget. Audio arrives as `input_audio` parts on /v1/chat/completions.
  audio = s: {
    inherit (s) name;
    cmd = toString (
      [
        server
        "--port \${PORT}"
        "-hf ${s.hf}"
      ]
      ++ lib.optional (s.hfFile != null) "-hff ${s.hfFile}"
      ++ (if s.mmprojUrl != null then [ "-mmu ${s.mmprojUrl}" ] else [ "--mmproj-auto" ])
      ++ [
        "--mmproj-offload --mmproj-device CUDA0"
        "--load-mode auto"
        "-t 8 -tb 16"
        "--poll 50"
        "-dev CUDA0 -ngl auto -mg 0"
        "-fa on"
        "--repack"
        "--fit on"
        (if s.fitCtx != null then "--fit-ctx ${toString s.fitCtx}" else "-c ${toString s.ctx}")
        "-fitt ${toString (if s.fitt != null then s.fitt else fitTarget)}"
        s.sampling
        (
          if s.thinking then
            "-rea on --reasoning-budget ${toString s.reasoningBudget}"
          else
            "-rea off --reasoning-budget 0"
        )
        "--jinja"
        "--cache-type-k ${s.kvq} --cache-type-v ${s.kvq}"
        "--host 0.0.0.0"
        "-np 1"
        "--cache-prompt --cache-ram -1"
        "--slots --threads-http -1 --metrics --webui"
        logFlags
        "--no-warmup"
        "--n-predict ${toString s.maxOutput}"
      ]
      ++ s.extra
    );
    checkEndpoint = "/health";
    capabilities = capabilities s;
    metadata =
      (metaFor s)
      // {
        hf_repo = s.hf;
        inherit (s) quant;
      }
      // lib.optionalAttrs (s.hfFile != null) { hf_file = s.hfFile; }
      // lib.optionalAttrs (s.mmprojUrl != null) { mmproj_url = s.mmprojUrl; };
  };

  # The numbers OpenCode is told about a tiered model (presets.nix tieredModel) are
  # copies of the fork's serve.sh, since the tablet builds the OpenCode config without
  # the fork. Read them back from launch/<forkDir>/serve.sh here and fail the build
  # when they differ. ctx is the exception: the `tiered` profile below appends its
  # own -c, which wins over serve.sh's (last flag wins), so presets.nix owns the
  # context window and serve.sh's CTX only governs running the fork standalone.
  checkServeSh =
    s:
    let
      lines = lib.splitString "\n" (
        builtins.readFile "${llama-cpp-ruby-src}/launch/${s.forkDir}/serve.sh"
      );
      grab = re: lib.findFirst (m: m != null) null (map (l: builtins.match re l) lines);
      one =
        re: what:
        let
          m = grab re;
        in
        if m == null then throw "serve.sh: no ${what} found" else lib.head m;
      budgets = lib.listToAttrs (
        map (
          kv:
          let
            p = lib.splitString ":" kv;
          in
          lib.nameValuePair (lib.head p) (lib.last p)
        ) (lib.splitString "," (one "export MOE_EFFORT_BUDGETS=([^ ]+)" "MOE_EFFORT_BUDGETS"))
      );
      answer = grab "export MOE_THINK_ANSWER=([0-9]+).*";
      actual = {
        maxOutput = lib.toInt (one ".* -n ([0-9]+) .*" "-n on the exec line");
        effortCaps = lib.mapAttrs (_: lib.toInt) (removeAttrs budgets [ "max" ]);
        maxPct = lib.toInt (lib.removeSuffix "%" budgets.max);
        answer = if answer == null then 12000 else lib.toInt (lib.head answer); # server default
      };
      expected = lib.getAttrs (lib.attrNames actual) s;
    in
    if actual == expected then
      true
    else
      throw "llm: ${s.name}: presets.nix tieredModel no longer matches the fork's serve.sh. Set ${builtins.toJSON actual} (now ${builtins.toJSON expected}).";

  # A model on the fork's tiered MoE runtime: serve.sh as the fork ships it, only
  # the port is ours (plus the optional local overrides in presets.nix). serve.sh
  # keeps its cap-notice state under $HOME/.cache, so HOME points into
  # llama-swap's writable cache dir (the service is a DynamicUser).
  tiered =
    s:
    assert checkServeSh s;
    {
      inherit (s) name;
      cmd = toString (
        lib.optionals (s.cpus != null) [
          (lib.getExe' pkgs-llama.util-linux "taskset")
          "-c ${s.cpus}"
        ]
        ++ [
          (lib.getExe (tieredServe s.id s))
          "--port \${PORT}"
        ]
        ++ lib.optional (s.cacheRamMiB != null) "--cache-ram ${toString s.cacheRamMiB}" # --cache-idle-slots"
        # the context window is ours, not serve.sh's: the fork's CTX is the
        # standalone fallback, and this trailing -c (appended via "$@") wins.
        # Presets.nix is the source of truth; the window is pay-as-you-go (KV
        # lending), so a big one is free until the session actually fills it.
        ++ [ "-c ${toString s.ctx}" ]
        ++ [ logFlags ] # serve.sh appends "$@" after its own flags, so these win
        ++ s.args
      );
      env = [ "HOME=/var/cache/llama-swap" ];
      checkEndpoint = "/health";
      capabilities = capabilities s;
      metadata = (metaFor s) // {
        inherit (s) quant;
      };
    };

  # A model on Strata's tiered runtime (launcher in modules/llm/strata). Same card-claiming
  # behavior as `tiered` (llama-swap/default.nix routing gives both a full
  # vram capacity), so the capacity router swaps them like it swaps coders:
  # loading one evicts the other. reasoning_effort is Strata-native
  # (low|medium|high), no llama.cpp --fit — Strata sizes itself to RAM/VRAM
  # through its own --mmap-experts / --resident-* knobs (spec engineArgs).
  strata = s: {
    inherit (s) name;
    cmd = toString (
      lib.optionals (s.cpus != null) [
        (lib.getExe' pkgs-llama.util-linux "taskset")
        "-c ${s.cpus}"
      ]
      ++ [
        (lib.getExe (strata-pkgs.serve s.id s))
        "--port \${PORT}"
      ]
    );
    env = [ "HOME=/var/cache/llama-swap" ];
    checkEndpoint = "/health";
    capabilities = capabilities s;
    metadata = (metaFor s) // {
      inherit (s) quant;
    };
  };
in
{
  inherit
    llama-cpp
    llama-cpp-ruby
    tieredServe
    metaFor
    ;
  entry =
    s:
    {
      inherit
        coder
        title
        voice
        tiered
        audio
        strata
        ;
    }
    .${s.kind}
      s;
}
