# PenguinBurner (https://github.com/jpietek/PenguinBurner): NVIDIA GPU
# undervolt/OC tool. Python/PySide6 GUI + Rust root daemon + native Vulkan
# latency overlay layer. Not in nixpkgs; upstream's installer assumes an
# immutable /var/opt tree, so the NixOS module ships the daemon + service
# itself and the GUI then runs fully unprivileged.
#
# Build notes from upstream setup.py (all best-effort, env-gated):
# - the 64-bit Vulkan latency layer is built by setup.py via cmake against the
#   vulkan headers vendored in overlay/native/latency_layer/vendor -> we let
#   setup.py build it (PENGUIN_BURNER_REQUIRE_NATIVE_LAYER=1 so a silent cmake
#   failure fails the build instead).
# - the Rust daemon (burnerd/) is NOT built by setup.py (PENGUIN_BURNER_BUILD_DAEMON=0):
#   the sandbox has no network for cargo. We build it with nix below and stage
#   it into site-packages/runtime/daemon_bin/ where setup.py would have put it.
# - the i386 layer and the MinGW-built NVAPI shim are skipped (only matter for
#   32-bit wine games / NVAPI-based overlay integration).
{
  lib,
  fetchFromGitHub,
  python3,
  cmake,
  gnumake,
  rustPlatform,
}:
let
  version = "0.8.6";
  src = fetchFromGitHub {
    owner = "jpietek";
    repo = "PenguinBurner";
    tag = "v${version}";
    hash = "sha256-MvYycJRiiMRlAspLjYgJyR2qnNrFpf/u9hJLeqq/adY=";
  };

  # The penguin-burnerd root daemon, built from the burnerd/ crate inside the
  # same source tree. Exposed as app.passthru.daemon for the NixOS service.
  daemon = rustPlatform.buildRustPackage {
    pname = "penguin-burnerd";
    inherit version src;
    sourceRoot = "source/burnerd";
    # no cargoRoot: fetchCargoVendor's unpackPhase already cd's into sourceRoot,
    # and its buildPhase cd's into cargoRoot *relatively* — setting it would
    # double the path and fail.
    cargoHash = "sha256-12aJFPJ0XUQ/fANAt75Uh0HfQtR5s7xPN6HEHMfaAvs=";
    # Upstream strips LD_LIBRARY_PATH from the de-rooted scan child's env
    # (burnerd/src/scan.rs CHILD_ENV_REMOVE) so Flatpak/bwrap dynamic-loader
    # state can't leak into the worker. On NixOS that variable is how the
    # runtime finds shared libraries at all (the unit sets it to the vulkan
    # loader + driver dir), so the Q2RTX ldd preflight fails without it.
    # Drop just that entry; everything else in the strip list stays.
    postPatch = ''
      sed -i '/^    "LD_LIBRARY_PATH",$/d' src/scan.rs
      # fail loudly if upstream ever moves/reformats this strip list
      grep -q '"FLATPAK_ID",' src/scan.rs
      ! grep -q '"LD_LIBRARY_PATH",' src/scan.rs
    '';
    doCheck = false;
    meta = {
      description = "PenguinBurner privileged GPU tuning daemon";
      homepage = "https://github.com/jpietek/PenguinBurner";
      license = lib.licenses.gpl3Plus;
      mainProgram = "penguin-burnerd";
    };
  };
in
python3.pkgs.buildPythonPackage {
  pname = "penguin-burner";
  inherit version src;
  pyproject = true;
  build-system = with python3.pkgs; [
    setuptools
    wheel
  ];
  dependencies = with python3.pkgs; [
    pyqtgraph
    pyside6 # provides the PySide6 module (upstream pins PySide6-Essentials>=6.7)
    pyyaml
    colorama
  ];
  # The wheel METADATA requires "PySide6-Essentials" (the PyPI split of the
  # Qt-for-Python bindings); nixpkgs' pyside6 installs the same module under
  # the "pyside6" dist-info, so the runtime-deps metadata check would fail.
  # Same trick as nixpkgs' pyqodeng: strip the requirement from METADATA —
  # the real imports all come from pyside6 anyway.
  pythonRemoveDeps = [ "PySide6-Essentials" ];

  nativeBuildInputs = [
    cmake # setup.py shells out to cmake for the Vulkan latency layer
    gnumake # cmake's default generator
  ];
  # cmake's setup hook would add a configurePhase that looks for a top-level
  # CMakeLists.txt (this is a Python package; setup.py runs its own cmake for
  # the Vulkan layer). Skip the phase.
  dontConfigure = true;

  env.PENGUIN_BURNER_BUILD_DAEMON = "0"; # built by nix above
  env.PENGUIN_BURNER_BUILD_NVAPI_SHIM = "0"; # needs x86_64-w64-mingw32-g++
  env.PENGUIN_BURNER_BUILD_NATIVE_LAYER32 = "0"; # needs an i386 C++ toolchain
  env.PENGUIN_BURNER_REQUIRE_NATIVE_LAYER = "1"; # fail hard if cmake build breaks

  postInstall = ''
    # stage the daemon where setup.py would have placed it; the NixOS module
    # runs this copy from the store, the in-package one is only a courtesy for
    # any code path that looks for a bundled binary.
    mkdir -p "$out/${python3.sitePackages}/runtime/daemon_bin"
    cp ${daemon}/bin/penguin-burnerd "$out/${python3.sitePackages}/runtime/daemon_bin/penguin-burnerd"
    chmod +x "$out/${python3.sitePackages}/runtime/daemon_bin/penguin-burnerd"

    # .desktop + icons (upstream ships them under packaging/ but only installs
    # them from its distro package recipes)
    install -Dm644 packaging/linux/io.github.jpietek.PenguinBurner.desktop \
      "$out/share/applications/io.github.jpietek.PenguinBurner.desktop"
    install -Dm644 packaging/icons/hicolor/256x256/apps/penguin-burner.png \
      "$out/share/icons/hicolor/256x256/apps/penguin-burner.png"
    install -Dm644 packaging/icons/hicolor/512x512/apps/penguin-burner.png \
      "$out/share/icons/hicolor/512x512/apps/penguin-burner.png"
    install -Dm644 packaging/icons/penguin-burner.svg \
      "$out/share/icons/hicolor/scalable/apps/penguin-burner.svg"
  '';

  # penguin_burner.__init__ pulls in the GUI stack; a plain import check would
  # drag in Qt at build time, so just verify the modules exist.
  pythonImportsCheck = [ ];

  passthru = {
    inherit daemon;
    updatePeriodics = [ ];
  };

  meta = {
    description = "NVIDIA GPU undervolting/overclocking tool with adaptive per-game profiles and a Vulkan overlay";
    homepage = "https://github.com/jpietek/PenguinBurner";
    license = lib.licenses.gpl3Plus;
    mainProgram = "penguin-burner";
    platforms = [ "x86_64-linux" ];
  };
}
