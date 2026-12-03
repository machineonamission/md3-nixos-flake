# Affinity by Canva (v3, free; Windows-only) under Wine, via wine-apps
# (modules/compat/wine-apps). Desktop modes only. `affinity --help` for commands.
#
# Recipe (2026-12, community consensus: seapear/AffinityOnLinux wiki,
# deepan-alve/affinity-linux-fix, mrshmllow/affinity-nix):
#   * App = App/ of the official MSIX; its setup.exe crashes under Wine (UAC
#     shield icon), and the "latest" URL makes updates a download + unzip.
#     Daily timer + `affinity update` (ETag check); Affinity's in-app updater can't work.
#   * winetricks: exactly remove_mono vcrun2022 dotnet48 corefonts win11
#     (`tahoma` crashes WPF font shaping). Wine >= 11 needs no wintypes shim / winmd.
#   * AffinityPluginLoader + WineFix (noahc3): prefs saving, bezier previews
#     (patched d2d1.dll), font-enum crash, Wayland color picker. Launched via
#     AffinityHook.exe; it joins argv with spaces, hence quoteArgs.
#   * DXVK d3d9 only (WPF UI on the GPU; wined3d's d3d9 leaves Welcome/Settings
#     white), vkd3d-proton d3d12 (canvas on the real GPU, feature level 12).
#     DXVK_CONFIG must stay unset (shaderModel=1 / deferSurfaceCreation break WPF).
#   * GPU follows the session: dGPU in normal, iGPU in saver (meldesktop.igpuEnv).
# Known Wine quirks: blank dialog -> scroll/resize it; never accept crash reporting
# (crashes every start until prefs are cleared); Canva sign-in may not work.
# Logs: ~/.local/state/wine-apps/affinity/last-run.log, and Affinity's own
# <prefix>/drive_c/users/$USER/AppData/Roaming/Affinity/Affinity/3.0/Log.txt.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  apl = pkgs.fetchurl {
    url = "https://github.com/noahc3/AffinityPluginLoader/releases/download/v0.3.0/affinitypluginloader-plus-winefix.tar.xz";
    hash = "sha256-QDZyfAexKVg2SFeuCy66tPTUqFi43WfmitS7Ch5fpAY=";
  };
  # nixpkgs' vkd3d-proton is the native Linux build; Wine needs the PE dlls.
  vkd3d = pkgs.fetchzip {
    url = "https://github.com/HansKristian-Work/vkd3d-proton/releases/download/v3.0.1/vkd3d-proton-3.0.1.tar.zst";
    nativeBuildInputs = [ pkgs.zstd ];
    hash = "sha256-xHJFtVDD/ZHVHF2Fn7TEEX0fMUWJvujNyNt2Xyw9F7o=";
  };
in
lib.mkIf config.meldesktop.desktop {
  meldesktop.wineApps.affinity = {
    displayName = "Affinity";
    exe = "Program Files/Affinity/Affinity/AffinityHook.exe";
    quoteArgs = true;
    winetricks = [
      "remove_mono"
      "vcrun2022"
      "dotnet48"
      "corefonts"
      "win11"
      "renderer=vulkan"
    ];
    dllOverrides = {
      d3d9 = "n,b";
      d3d12 = "n,b";
      d3d12core = "n,b";
      d2d1 = "n,b"; # WineFix's patched one, next to Affinity.exe
    };
    unsetEnv = [ "DXVK_CONFIG" ];
    msix = {
      url = "https://downloads.affinity.studio/Affinity%20x64.msix";
      appDir = "Program Files/Affinity/Affinity";
      icon = "Package/AppLogo.targetsize-256.png";
      preserve = [ "apl/config" ]; # WineFix settings live next to the exe
      postInstall = ''
        tar -xf ${apl} -C .
        install -m644 ${pkgs.dxvk.bin}/x64/d3d9.dll .
        install -m644 ${vkd3d}/x64/d3d12.dll ${vkd3d}/x64/d3d12core.dll .
      '';
    };
    mimeTypes = {
      "application/x-affinity" = [ "*.af" ];
      "application/x-affinity-designer" = [ "*.afdesign" ];
      "application/x-affinity-photo" = [ "*.afphoto" ];
      "application/x-affinity-publisher" = [ "*.afpub" ];
      "application/x-affinity-template" = [ "*.aftemplate" ];
      "application/x-affinity-book" = [ "*.afbook" ];
      "application/x-affinity-package" = [ "*.afpackage" ];
      "application/x-affinity-resource" = [
        "*.afassets"
        "*.afbrushes"
        "*.affont"
        "*.afluts"
        "*.afmacros"
        "*.afpalette"
        "*.afstyles"
        "*.afstudio"
        "*.afshort"
      ];
    };
    extraMimeTypes = [
      "image/vnd.adobe.photoshop"
      "x-scheme-handler/affinity" # Canva sign-in callback
    ];
    categories = [
      "Graphics"
      "2DGraphics"
      "RasterGraphics"
      "VectorGraphics"
    ];
    wmClass = "affinity.exe";
  };
}
