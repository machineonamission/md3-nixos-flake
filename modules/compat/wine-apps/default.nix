# wine-apps: Windows apps under Wine, one mutable prefix per app.
#
# Declare an app as meldesktop.wineApps.<name> (example: programs/affinity.nix).
# Nix builds the launcher `<name>`, a desktop entry, MIME globs and (with an
# MSIX url) a daily auto-update timer; launcher.sh does the rest at runtime:
#   first launch   wineboot + winetricks verbs + `setup` hook, then the app
#                  (opens a terminal when started from the menu: .NET takes a while)
#   every launch   re-runs setup only if the Nix-side recipe changed (SETUP_ID),
#                  re-applies `msix.postInstall` only if it changed (INSTALL_ID),
#                  installs an already-downloaded newer package, syncs DPI
#   `<name> update`  pull the latest MSIX (ETag check, so a no-op costs one HEAD-ish request)
#
# Why mutable prefixes and not a Nix-built one (cf. mrshmllow/affinity-nix):
# Windows apps update themselves / via a "latest" URL faster than a pinned hash
# can follow, winetricks payloads are unfree blobs, and the prefix holds the
# user's settings anyway. Nix owns the recipe (Wine, verbs, DLLs, env); the
# prefix converges to it. Wine itself comes from nixpkgs (binary-cached) and
# upgrades the prefix in place on its own.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.meldesktop.wineApps;

  appModule =
    { name, config, ... }:
    {
      options = {
        displayName = mkOption {
          type = types.str;
          default = name;
        };
        wine = mkOption {
          type = types.package;
          default = pkgs.wineWow64Packages.stable;
          description = "Wine build. Changing it upgrades the prefix in place; downgrades are not supported.";
        };
        exe = mkOption {
          type = types.str;
          example = "Program Files/Foo/Foo.exe";
          description = "Executable to launch, relative to drive_c.";
        };
        winetricks = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "winetricks verbs, run in order on setup (already-installed ones are skipped).";
        };
        setup = mkOption {
          type = types.lines;
          default = "";
          description = "Bash run after winetricks on setup (wine/winetricks on PATH, WINEPREFIX set). Must be idempotent.";
        };
        dllOverrides = mkOption {
          type = types.attrsOf types.str;
          default = { };
          example = {
            d3d9 = "n,b";
          };
        };
        env = mkOption {
          type = types.attrsOf types.str;
          default = { };
        };
        unsetEnv = mkOption {
          type = types.listOf types.str;
          default = [ ];
        };
        quoteArgs = mkOption {
          type = types.bool;
          default = false;
          description = "Wrap arguments containing spaces in literal quotes, for exe shims that rebuild the command line with a plain join (AffinityHook).";
        };
        syncDpi = mkOption {
          type = types.bool;
          default = true;
          description = "Set Wine's LogPixels to the Xwayland Xft.dpi on launch (KDE: scale x 96).";
        };
        msix = {
          url = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "URL that always serves the latest .msix. Its App/ folder is installed to msix.appDir.";
          };
          appDir = mkOption {
            type = types.str;
            default = "Program Files/${config.displayName}";
          };
          icon = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "Package/AppLogo.targetsize-256.png";
            description = "Icon inside the package, installed as the desktop entry's icon.";
          };
          preserve = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Paths in appDir carried over across updates (settings written next to the exe).";
          };
          postInstall = mkOption {
            type = types.lines;
            default = "";
            description = "Bash run in the app dir after each extraction, and again in place when it changes.";
          };
        };
        autoUpdate = mkOption {
          type = types.bool;
          default = config.msix.url != null;
          description = "Daily user timer: download a newer package; it installs right away if the app is closed, else on next launch.";
        };
        mimeTypes = mkOption {
          type = types.attrsOf (types.listOf types.str);
          default = { };
          example = {
            "application/x-foo" = [ "*.foo" ];
          };
          description = "MIME types the app opens, with their globs (registered via shared-mime-info).";
        };
        extraMimeTypes = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Already-known MIME types / x-scheme-handler/<scheme> the app handles.";
        };
        categories = mkOption {
          type = types.listOf types.str;
          default = [ ];
        };
        wmClass = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Xwayland WM_CLASS of the main window (the lowercase exe name), for taskbar grouping.";
        };
        package = mkOption {
          type = types.package;
          readOnly = true;
          description = "The launcher (built from the options above).";
        };
      };

      config.package = mkLauncher name config;
    };

  hash = s: builtins.substring 0 16 (builtins.hashString "sha256" s);

  mkLauncher =
    name: app:
    let
      iconName = "wine-apps-${name}";
      setupId = hash (builtins.toJSON {
        inherit (app) winetricks setup;
      });
      installId = hash (builtins.toJSON {
        inherit (app.msix) postInstall preserve;
      });
      header = ''
        NAME=${lib.escapeShellArg name}
        DISPLAY_NAME=${lib.escapeShellArg app.displayName}
        EXE=${lib.escapeShellArg app.exe}
        ICON_NAME=${iconName}
        SETUP_ID=${setupId}
        INSTALL_ID=${installId}
        VERBS=(${lib.escapeShellArgs app.winetricks})
        SYNC_DPI=${if app.syncDpi then "1" else "0"}
        QUOTE_ARGS=${if app.quoteArgs then "1" else "0"}
        MSIX_URL=${lib.escapeShellArg (toString app.msix.url)}
        MSIX_APPDIR=${lib.escapeShellArg app.msix.appDir}
        MSIX_ICON=${lib.escapeShellArg (toString app.msix.icon)}
        PRESERVE=(${lib.escapeShellArgs app.msix.preserve})
        TERMINAL=${lib.getExe pkgs.kdePackages.konsole}
        DLL_OVERRIDES=${lib.escapeShellArg (lib.concatStringsSep ";" (lib.mapAttrsToList (k: v: "${k}=${v}") app.dllOverrides))}
        app_env() {
          ${lib.concatMapStrings (v: "unset ${v}\n") app.unsetEnv}
          ${lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") app.env)}
          :
        }
        app_setup() {
          ${app.setup}
          :
        }
        app_post_install() {
          ${app.msix.postInstall}
          :
        }
      '';
      launcher = pkgs.writeShellApplication {
        inherit name;
        runtimeInputs = [
          app.wine
          pkgs.winetricks
          pkgs.cabextract
          pkgs.p7zip
          pkgs.unzip
          pkgs.curl
          pkgs.gnugrep
          pkgs.gawk
          pkgs.util-linux # flock, setsid
          pkgs.libnotify
          pkgs.xrdb
        ];
        text = header + builtins.readFile ./launcher.sh;
      };
      desktopItem = pkgs.makeDesktopItem {
        name = iconName;
        desktopName = app.displayName;
        exec = "${lib.getExe launcher} %U";
        icon = iconName;
        categories = app.categories;
        mimeTypes = lib.attrNames app.mimeTypes ++ app.extraMimeTypes;
        startupWMClass = app.wmClass;
        actions.update = {
          name = "Check for updates";
          exec = "${lib.getExe pkgs.kdePackages.konsole} --hold -e ${lib.getExe launcher} update";
        };
      };
      mimeXml = pkgs.writeTextDir "share/mime/packages/${iconName}.xml" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
        ${lib.concatStrings (
          lib.mapAttrsToList (type: globs: ''
            <mime-type type="${type}">
              <comment>${app.displayName} file (${lib.concatStringsSep ", " globs})</comment>
              ${lib.concatMapStrings (g: ''<glob pattern="${g}"/>'') globs}
            </mime-type>
          '') app.mimeTypes
        )}</mime-info>
      '';
    in
    pkgs.symlinkJoin {
      inherit name;
      paths = [
        launcher
        desktopItem
      ]
      ++ lib.optional (app.mimeTypes != { }) mimeXml;
      meta.mainProgram = name;
    };

  autoUpdating = lib.filterAttrs (_: app: app.autoUpdate) cfg;
in
{
  options.meldesktop.wineApps = mkOption {
    type = types.attrsOf (types.submodule appModule);
    default = { };
    description = "Windows apps run under Wine (modules/compat/wine-apps).";
  };

  config = lib.mkMerge [
    {
      # NT sync primitives in the kernel (Linux >= 6.14). wineserver (11.x) uses
      # /dev/ntsync on its own when it can open it (read-only): faster, and the
      # only sync speedup mainline Wine has (no esync/fsync). Proton too.
      boot.kernelModules = [ "ntsync" ];
      services.udev.extraRules = ''
        KERNEL=="ntsync", MODE="0644"
      '';
    }
    (lib.mkIf (cfg != { }) {
    environment.systemPackages = lib.mapAttrsToList (_: app: app.package) cfg;

    systemd.user.services = lib.mapAttrs' (
      name: app:
      lib.nameValuePair "wine-apps-${name}-update" {
        description = "Update ${app.displayName} (wine-apps)";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe app.package} update --auto";
          Nice = 10;
        };
      }
    ) autoUpdating;

    systemd.user.timers = lib.mapAttrs' (
      name: app:
      lib.nameValuePair "wine-apps-${name}-update" {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "daily";
          RandomizedDelaySec = "2h";
          Persistent = true;
        };
      }
    ) autoUpdating;
    })
  ];
}
