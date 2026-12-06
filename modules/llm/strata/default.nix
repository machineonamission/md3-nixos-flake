# Strata (https://github.com/Niko1221/Strata) on NixOS — engine, python env,
# llama-swap-shaped serve launcher, and the boot-time tokenizer extractor.
#
# This is the whole Strata half of the LLM stack; llama-swap/helpers.nix keeps
# only the `strata` entry kind (the ~20-line llama-swap profile shape, like
# every other kind) and takes this module's attrset as `strata-pkgs`.
#
# Qwen3.8-Flash-Next on Strata's own runtime: a C++/CUDA engine that keeps
# dense layers + KV on the GPU and streams MoE experts from system RAM / SSD,
# fronted by Strata's Python server (serve/server.py) — an OpenAI + Anthropic
# API that deliberately mimics llama-server's surface (/health, /props,
# /slots, /v1/models meta, /metrics/prometheus), which is why it can slot
# into llama-swap as a plain `cmd` profile.
#
# Strata ships no Nix package (upstream only has a devShell), so the build
# recipe below mirrors tools/nix/flake.nix from the source:
#   - CUDA 13.0, pinned: upstream's flake pins it too (13.2.0/13.2.1
#     miscompile for sm_120, the 5070 Ti; 13.5 would work but is untested).
#   - Whole toolchain is gcc15: nvcc 13.0 rejects the stdenv's gcc16 (same
#     reason their devShell pins backendStdenv's gcc-15.3), and mixing gcc16
#     objects with a gcc15 link driver dies on libstdc++16 symbols. The pin
#     goes through cmake CACHE flags: stdenv re-exports CC/CXX after env.*.
#   - libcuda: linked against the toolkit's stubs (like upstream), but the
#     RUNPATH must then be rewritten (see installPhase) or every CUDA call
#     hits the stub instead of the driver.
{
  lib,
  pkgs-llama,
  strata-src, # flake input `strata` (github:Niko1221/Strata, pinned tag, flake = false)
}:
let
  engine = pkgs-llama.stdenv.mkDerivation {
    pname = "strata-engine";
    version = "0.1.74.2"; # the engine version at the pinned tag
    src = strata-src;
    nativeBuildInputs = [
      pkgs-llama.cmake
      pkgs-llama.ninja
      pkgs-llama.python3 # CMake's GPU-list probe
      pkgs-llama.cudaPackages_13_0.cudatoolkit
      pkgs-llama.patchelf # RUNPATH rewrite below
    ];
    # patchelf in nativeBuildInputs pulls its setup hook, whose fixup-time
    # `patchelf --shrink-rpath` silently deletes every RUNPATH entry that
    # does not exist IN THE SANDBOX — which is exactly /run/opengl-driver/lib
    # (proven in the build log: stubs stripped, driver path shrunk away,
    # engine then dead-on-arrival with CUDA_ERROR_STUB_LIBRARY). Nothing here
    # links non-store paths, so shrinking buys nothing; keep the hook off.
    dontPatchELF = true;
    # One toolchain for everything: the engine's devShell builds with gcc15 +
    # nvcc 13.0, and the stdenv's gcc16 must not enter either side (nvcc 13.0
    # rejects it, and gcc16-compiled objects reference libstdc++16 symbols the
    # gcc15 link driver can't resolve — seen as
    # `undefined reference to std::__detail::__notify_impl`).
    # The compiler MUST be pinned via cmake cache flags: nixpkgs stdenv
    # re-exports CC/CXX pointing at its own wrapper after `env.*` is applied,
    # and CMake's cache flags outrank the environment.
    # The driver's libcuda.so.1 comes from /run/opengl-driver/lib at runtime;
    # at link time cmake uses the toolkit's stubs, like upstream's own build.
    env.CMAKE_CUDA_HOST_COMPILER = "${pkgs-llama.gcc15}/bin/g++";
    buildInputs = [ pkgs-llama.gcc15.cc.lib ]; # libstdc++/libgcc runtime + RUNPATH
    # The engine lives in engine/ and wants an out-of-source build; stdenv's
    # cmake hook would assume the tree root, so the phases are spelled out.
    configurePhase = ''
      runHook preConfigure
      cmake -S engine -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_COMPILER=${pkgs-llama.gcc15}/bin/gcc \
        -DCMAKE_CXX_COMPILER=${pkgs-llama.gcc15}/bin/g++ \
        -DSTRATA_ENABLE_CUDA=ON \
        -DCMAKE_CUDA_ARCHITECTURES=120 \
        -DCMAKE_CUDA_COMPILER=${pkgs-llama.cudaPackages_13_0.cudatoolkit}/bin/nvcc \
        -DPython3_EXECUTABLE=${pkgs-llama.python3}/bin/python3
      runHook postConfigure
    '';
    buildPhase = ''
      runHook preBuild
      cmake --build build --target strata -j $NIX_BUILD_CORES
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin
      cp build/strata $out/bin/strata
      chmod +w $out/bin/strata
      # CMake put the toolkit's STUB dir first in RUNPATH (link-time stand-in
      # for libcuda.so.1) and cc-wrapper owns the rpath, so a link-flag never
      # lands there. Drop the stub dir and prepend the driver: a stub libcuda
      # answers every call with CUDA_ERROR_STUB_LIBRARY — i.e. the engine
      # would fail exactly when llama-swap first loads a model. The serve
      # wrapper also exports LD_LIBRARY_PATH (upstream's own NixOS mechanism,
      # and it outranks RUNPATH), so libcuda resolves regardless.
      newrp=$(patchelf --print-rpath $out/bin/strata | tr : '\n' | grep -v '/stubs$' | paste -sd:)
      patchelf --set-rpath "/run/opengl-driver/lib:$newrp" $out/bin/strata
      runHook postInstall
    '';
    meta.mainProgram = "strata";
  };

  # serve/server.py's deps (terminal/requirements.txt, as nixpkgs packages —
  # pip wheels are the one thing upstream itself says won't run on NixOS).
  python = pkgs-llama.python3.withPackages (
    ps: with ps; [
      numpy
      jinja2
      regex
      pyyaml
      tqdm
      requests
      pillow
      psutil
      zstandard
      markupsafe
      certifi
      truststore
      charset-normalizer
      idna
      urllib3
      textual # `strata monitor` (the TUI)
    ]
  );

  # A Strata pack holds its tokenizer next to the weights (pack/full/tokenizer)
  # and setup.py derives it from the model's own GGUF — but the weights are
  # machine data, not store paths, so we can't extract at BUILD time (the nix
  # sandbox has no /var/lib). Instead this runs at boot, before llama-swap
  # (systemd service in llama-swap/default.nix): pure CPU, idempotent, skipped
  # once the output exists. The serve script below just waits for it.
  extractTokenizer =
    id: s:
    pkgs-llama.writeShellScript "strata-extract-tokenizer-${id}" ''
      set -e
      parent=${lib.escapeShellArg (builtins.dirOf s.tokenizerDir)}
      mkdir -p "$parent"
      if test -f ${lib.escapeShellArg s.tokenizerDir}/tokenizer.json; then
        exit 0 # already extracted (the unit's condition normally skips this)
      fi
      rm -rf "$parent/.tmp-${id}"
      mkdir -p "$parent/.tmp-${id}"
      # heredoc QUOTED (<<'PY'): an unquoted one makes bash strip the quote
      # characters from the body, so escapeShellArg's quotes never reach
      # Python and the path arrives as bare syntax (SyntaxError). With the
      # quote, nothing expands inside the body — paths come in as argv.
      ${python}/bin/python - "$parent/.tmp-${id}" ${lib.escapeShellArg s.modelGguf} <<'PY'
      import sys
      sys.path.insert(0, "${strata-src}/terminal")
      from tools import strata_tokenizer
      strata_tokenizer.extract(sys.argv[2], sys.argv[1])
      PY
      # move as one step: a half-extracted tokenizer is never mistaken for one
      rm -rf ${lib.escapeShellArg s.tokenizerDir}
      mv "$parent/.tmp-${id}/tokenizer" ${lib.escapeShellArg s.tokenizerDir}
    '';

  # strata-serve-<id>: Strata's own server driving the engine above, shaped for
  # llama-swap's `cmd` profiles. `strata launch` is out — it daemonizes (prints
  # the addr and exits), which llama-swap can't supervise; server.py is
  # foreground. server.py imports its sibling packages relative to terminal/,
  # so cwd must be there, and it wants the run-config (exe/cwd/args/model_name,
  # the JSON setup.py would generate) in a writable dir: $HOME, which the
  # profile env sets to llama-swap's cache dir. --lazy binds the API before
  # loading the engine, so /health answers instantly and the (slow) model load
  # happens on the first request — same behavior as the tiered profile.
  serve =
    id: s:
    let
      # one JSON line of the run-config, or empty (kept as a plain string:
      # nesting ''-strings inside the launcher's ''-string is a parser minefield)
      hostFrag = lib.optionalString (s.allowedHosts != [ ]) (
        "        \"allowed_hosts\": " + builtins.toJSON s.allowedHosts + ",\n"
      );
    in
    pkgs-llama.runCommand "strata-serve-${id}" { meta.mainProgram = "strata-serve-${id}"; } ''
      mkdir -p $out/bin
      cat > $out/bin/strata-serve-${id} <<EOF
      #!${pkgs-llama.runtimeShell}
      set -e
      h="\''${HOME:-/var/cache/llama-swap}"
      mkdir -p "\$h"
      # model_name must be the llama-swap profile id, NOT a pretty label:
      # llama-swap forwards the client's \`model\` field untouched, and Strata's
      # check_model rejects catalog-shaped ids (anything starting
      # "qwen3.8-flash-next-…") that aren't the loaded model's name — which
      # 'Qwen3.8-Flash-Next-Strata' as a mere alias never satisfied, so every
      # llama-swap request died with "model not loaded; currently serving".
      # The pretty name stays a config \`aliases\` entry, which check_model and
      # /v1/models accept. allowed_hosts: Strata refuses 403 Hosts it doesn't
      # know (DNS-rebinding guard, on because we run keyless), and llama-swap
      # forwards the CALLER's Host header verbatim.
      cfg="\$h/strata-${id}.json"
      cat > "\$cfg" <<JSON
      {
        "exe": "${engine}/bin/strata",
        "cwd": "\$h",
        "model_name": ${builtins.toJSON id},
        "aliases": ${builtins.toJSON [ s.name ]},
      ${hostFrag}  "log": "\$h/strata-${id}.log",
        "args": ${
          builtins.toJSON (
            [
              "--pack"
              "${s.dataDir}/pack/full"
              # The pack alone is NOT a runnable model: the engine insists on
              # the original GGUF shards next to it — --native (shard 1, the
              # dense/native compute contract) and --ple-gguf (shard 2, the
              # per-layer token-embedding table; help calls it "required").
              # A missing required flag is exit 2, exactly the silent
              # llama-swap failure this once caused.
              "--native"
              "${s.nativeGguf}"
              "--ple-gguf"
              "${s.pleGguf}"
              # The expert routing profile is a data file that ships IN THE
              # SOURCE TREE (terminal/data/), so it comes from the store; and
              # these three are what setup.py's own run-config writes — kept
              # identical so the llama-swap engine and `strata launch` behave
              # the same (--prefill auto needs --native).
              "--expert-profile"
              "${strata-src}/terminal/data/expert-profile.bin"
              "--expert-cache"
              "auto"
              "--prefill"
              "auto"
            ]
            ++ s.engineArgs
          )
        }
      }
      JSON
      # the boot-time tokenizer extraction may still be running on first boot;
      # the API binds after it, so llama-swap's health check covers the wait.
      tok=${lib.escapeShellArg s.tokenizerDir}
      i=0
      while ! test -f "\$tok/tokenizer.json"; do
        i=\$((i + 1))
        if test "\$i" -gt ${toString s.tokenizerWaitSecs}; then
          echo "strata: no tokenizer at \$tok — is strata-tokenizer-${id}.service failing?" >&2
          exit 1
        fi
        sleep 1
      done
      cd ${strata-src}/terminal
      # libcuda comes from the driver: upstream's own NixOS devShell hands it
      # over exactly this way, and LD_LIBRARY_PATH outranks RUNPATH.
      export LD_LIBRARY_PATH=/run/opengl-driver/lib:''${LD_LIBRARY_PATH:-}
      exec ${python}/bin/python serve/server.py \
        --engine strata --config "\$cfg" --tokenizer "\$tok" --no-api-key ${lib.optionalString s.lazy "--lazy"} "\$@"
      EOF
      chmod +x $out/bin/strata-serve-${id}
    '';

  # The `strata` CLI (strata launch / status / update / monitor / serve ...) on
  # PATH — upstream's terminal entry point, which is dependency-free apart
  # from serve/bench/monitor, and those import exactly what the env above (plus
  # textual for the monitor TUI) carries. `strata` on PATH is the CLI, NOT the
  # engine binary: the engine lives in the store and is execed by absolute
  # path from the run-config, so it deliberately stays out of systemPackages
  # (a derivation providing bin/strata there would collide with this one).
  # The CLI is stateful in $HOME (settings, engine-feed components, the pack's
  # own engine folder), so it follows whatever the user set up by hand — the
  # llama-swap profile is unaffected either way.
  cli = pkgs-llama.writeShellScriptBin "strata" ''
    exec ${python}/bin/python ${strata-src}/terminal/strata.py "$@"
  '';
in
{
  inherit
    engine
    python
    serve
    extractTokenizer
    cli
    ;
}
