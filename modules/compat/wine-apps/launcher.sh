# Generic launcher for one Wine app (modules/compat/wine-apps/default.nix).
# default.nix prepends the app's config as shell variables and hook functions:
#   NAME DISPLAY_NAME EXE ICON_NAME SETUP_ID INSTALL_ID VERBS[] SYNC_DPI QUOTE_ARGS
#   MSIX_URL MSIX_APPDIR MSIX_ICON PRESERVE[] TERMINAL
#   app_env  app_setup  app_post_install   (hooks; cwd = app dir for post_install)
#
# State:
#   prefix   ${XDG_DATA_HOME:-~/.local/share}/wine-apps/$NAME   (mutable, yours)
#   stamps   <prefix>/.wine-apps/{setup,install,version,dpi}
#   cache    ${XDG_CACHE_HOME:-~/.cache}/wine-apps/$NAME   (latest.msix + etag)
#   logs     ${XDG_STATE_HOME:-~/.local/state}/wine-apps/$NAME/

self=$(readlink -f "$0")
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
export WINEPREFIX=${WINE_APPS_PREFIX:-$data_home/wine-apps/$NAME}
stamps=$WINEPREFIX/.wine-apps
cache=${XDG_CACHE_HOME:-$HOME/.cache}/wine-apps/$NAME
logs=${XDG_STATE_HOME:-$HOME/.local/state}/wine-apps/$NAME
appdir=$WINEPREFIX/drive_c/${MSIX_APPDIR:-}
mkdir -p "$cache" "$logs"

export WINEDEBUG=${WINEDEBUG:--all}
# winemenubuilder would litter ~/.local/share/applications + mimeapps with
# wine-extension-* entries; our desktop entry comes from Nix instead.
export WINEDLLOVERRIDES="winemenubuilder.exe=d${DLL_OVERRIDES:+;$DLL_OVERRIDES}${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"
export WINETRICKS_LATEST_VERSION_CHECK=disabled

msg() { printf '\e[1m%s:\e[0m %s\n' "$NAME" "$*" >&2; }
notify() {
  msg "$*"
  notify-send -a "$DISPLAY_NAME" -i "$ICON_NAME" "$DISPLAY_NAME" "$*" 2>/dev/null || true
}
die() {
  notify "$*"
  exit 1
}
stamp() { cat "$stamps/$1" 2>/dev/null || true; }
newer() { [[ $1 != "$2" && $(printf '%s\n' "$1" "$2" | sort -V | tail -n1) == "$1" ]]; } # $1 > $2

# One lock per app: running holds it shared, setup/install take it exclusive,
# so an update never swaps files under a running app.
exec 8>"$logs/lock"
lock_ex() { flock -x 8; }
try_lock_ex() { flock -xn 8; }
unlock() { flock -u 8; }

need_setup() { [[ $(stamp setup) != "$SETUP_ID" ]]; }
need_install() {
  [[ -z $MSIX_URL ]] && return 1
  [[ -z $(stamp version) ]] && return 0
  [[ $(stamp install) != "$INSTALL_ID" ]] && return 0
  [[ -f $cache/latest.version ]] && newer "$(cat "$cache/latest.version")" "$(stamp version)"
}

# ---------------------------------------------------------------- setup ---
do_setup() {
  lock_ex
  mkdir -p "$stamps"
  msg "preparing prefix $WINEPREFIX (first run: 10-20 min, .NET is slow)"
  wineboot -u
  wineserver -w
  if ((${#VERBS[@]})); then
    winetricks -q "${VERBS[@]}"
  fi
  app_setup
  wineserver -w
  echo "$SETUP_ID" >"$stamps/setup"
  unlock
  msg "prefix ready"
}

# ----------------------------------------------------------------- msix ---
msix_version() { unzip -p "$1" AppxManifest.xml | grep -oP '<Identity[^>]*\sVersion="\K[^"]+' | head -n1; }

# Download the latest package only if the server's ETag changed. Prints the path.
msix_fetch() {
  local f=$cache/latest.msix
  local code curl_args=(-fL --retry 3 --etag-save "$cache/etag.new" -o "$f.part" -w '%{http_code}')
  [[ -f $f && -f $cache/etag ]] && curl_args+=(--etag-compare "$cache/etag")
  if [[ -t 2 ]]; then curl_args+=(-#); else curl_args+=(-s); fi
  msg "checking $MSIX_URL"
  code=$(curl "${curl_args[@]}" "$MSIX_URL") || {
    rm -f "$f.part" "$cache/etag.new"
    return 1
  }
  if [[ $code == 200 ]]; then
    mv "$f.part" "$f"
    mv "$cache/etag.new" "$cache/etag"
    msix_version "$f" >"$cache/latest.version"
    msg "downloaded $(cat "$cache/latest.version")"
  else
    rm -f "$f.part" "$cache/etag.new"
  fi
  printf '%s\n' "$f"
}

# MSIX zips percent-encode file names ("01%20Vector.afstudio"); decode them.
decode_names() {
  local p dir base dec
  find "$1" -depth -name '*%*' -print0 | while IFS= read -r -d '' p; do
    dir=${p%/*} base=${p##*/}
    dec=$(printf '%b' "${base//%/\\x}")
    [[ $dec != "$base" ]] && mv -T "$p" "$dir/$dec"
  done
}

run_post_install() { (cd "$1" && app_post_install); }

# Swap a package's App/ into the prefix. Caller holds the exclusive lock.
msix_install() {
  local src=$1 ver new=$appdir.new old=$appdir.old p
  ver=$(msix_version "$src")
  [[ -n $ver ]] || die "$src is not an MSIX package"
  msg "installing $ver"
  rm -rf "$new" "$old"
  mkdir -p "$new"
  unzip -q "$src" 'App/*' -d "$new"
  decode_names "$new/App"
  if [[ -d $appdir ]]; then
    for p in "${PRESERVE[@]}"; do
      if [[ -e $appdir/$p ]]; then
        mkdir -p "$(dirname "$new/App/$p")"
        cp -a "$appdir/$p" "$new/App/$p"
      fi
    done
  fi
  run_post_install "$new/App"
  [[ -d $appdir ]] && mv -T "$appdir" "$old"
  mv -T "$new/App" "$appdir"
  rm -rf "$new" "$old"
  if [[ -n $MSIX_ICON ]]; then
    local icondir=$data_home/icons/hicolor/256x256/apps
    mkdir -p "$icondir"
    unzip -p "$src" "$MSIX_ICON" >"$icondir/$ICON_NAME.png" || true
  fi
  echo "$ver" >"$stamps/version"
  echo "$INSTALL_ID" >"$stamps/install"
}

# update [FILE] [--auto] [--force]
do_update() {
  local src="" auto=0 force=0 a
  for a in "$@"; do
    case $a in
      --auto) auto=1 ;;
      --force) force=1 ;;
      *) src=$(readlink -f "$a") ;;
    esac
  done
  [[ -n $MSIX_URL ]] || die "no msix.url configured; nothing to update"
  if ((auto)) && [[ -z $(stamp version) ]]; then
    msg "not installed yet; auto-update skipped"
    return 0
  fi
  if [[ -z $src ]]; then
    src=$(msix_fetch) || die "download failed"
  fi
  local ver cur
  ver=$(msix_version "$src")
  cur=$(stamp version)
  if ((!force)) && [[ -n $cur ]] && ! newer "$ver" "$cur" && [[ $(stamp install) == "$INSTALL_ID" ]]; then
    msg "up to date ($cur)"
    return 0
  fi
  if ! try_lock_ex; then
    ((auto)) && {
      msg "$DISPLAY_NAME is running; $ver installs on next launch"
      return 0
    }
    msg "waiting for $DISPLAY_NAME to exit..."
    lock_ex
  fi
  need_setup && {
    unlock
    do_setup
    lock_ex
  }
  msix_install "$src"
  unlock
  if [[ -n $cur && $cur != "$ver" ]]; then notify "updated $cur -> $ver"; else msg "installed $ver"; fi
}

# Bring the prefix up to date before launching (fast unless something changed).
ensure_ready() {
  need_setup && do_setup
  if need_install; then
    lock_ex
    if [[ -z $(stamp version) ]]; then
      unlock
      do_update
    elif [[ -f $cache/latest.version ]] && newer "$(cat "$cache/latest.version")" "$(stamp version)"; then
      msix_install "$cache/latest.msix"
      unlock
    else
      # only the Nix-side overlay files (post_install) changed: redo them in place
      msg "refreshing app files"
      run_post_install "$appdir"
      echo "$INSTALL_ID" >"$stamps/install"
      unlock
    fi
  fi
}

# Match Wine's DPI to the desktop's Xwayland DPI (KDE: Xft.dpi = scale * 96).
sync_dpi() {
  ((SYNC_DPI)) || return 0
  local dpi
  dpi=$(xrdb -query 2>/dev/null | awk '/^Xft.dpi:/ { printf "%d", $2 }')
  [[ -n $dpi ]] || dpi=96
  if [[ $(stamp dpi) != "$dpi" ]]; then
    wine reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$dpi" /f >/dev/null 2>&1
    echo "$dpi" >"$stamps/dpi"
  fi
}

# Linux paths / file:// URIs -> Z:\ paths; anything else (URLs, flags) as is.
to_win() {
  local a=$1
  if [[ $a == file://* ]]; then
    a=${a#file://}
    a=$(printf '%b' "${a//%/\\x}")
  fi
  if [[ $a == /* && -e $a ]]; then
    a=$(readlink -f "$a")
    a="Z:${a//\//\\}"
  fi
  if ((QUOTE_ARGS)) && [[ $a == *" "* ]]; then a="\"$a\""; fi
  printf '%s' "$a"
}

do_run() {
  # First run from the app menu: do the long setup in a visible terminal.
  if [[ ! -t 2 ]] && { need_setup || [[ -z $(stamp version) && -n $MSIX_URL ]]; }; then
    notify "first launch: setting up (10-20 min), see the terminal window"
    exec "$TERMINAL" -e "$self" __setup-then-run "$@"
  fi
  ensure_ready
  sync_dpi
  app_env
  local exe=$WINEPREFIX/drive_c/$EXE args=() a
  [[ -f $exe ]] || die "$exe not found; try: $NAME update"
  for a in "$@"; do args+=("$(to_win "$a")"); done
  if [[ ! -t 2 ]]; then exec >"$logs/last-run.log" 2>&1; fi
  flock -s 8
  cd "$(dirname "$exe")"
  # 8>&- : wineserver must not inherit the lock fd, it outlives the app.
  wine "$exe" "${args[@]}" 8>&-
}

usage() {
  cat <<EOF
$DISPLAY_NAME under Wine (wine-apps, prefix: $WINEPREFIX)

  $NAME [FILE|URL...]        launch (sets up / installs / updates first if needed)
  $NAME update [FILE] [--force]
                            install the latest package${MSIX_URL:+ from $MSIX_URL}, or FILE
  $NAME setup               re-run prefix setup (winetricks + setup hook)
  $NAME info                versions, paths, logs
  $NAME wine|winecfg|regedit|winetricks|wineserver ARGS...
  $NAME kill                kill everything in this prefix (wineserver -k)
  $NAME reset               move the prefix aside (fresh setup on next launch)
EOF
}

cmd=${1:-run}
[[ $# -gt 0 ]] && shift
case $cmd in
  run) do_run "$@" ;;
  __setup-then-run)
    ensure_ready
    msg "done; launching $DISPLAY_NAME"
    setsid -f "$self" run "$@" >/dev/null 2>&1
    sleep 3
    ;;
  update) do_update "$@" ;;
  setup)
    rm -f "$stamps/setup"
    do_setup
    ;;
  info)
    echo "prefix:     $WINEPREFIX"
    echo "installed:  $(stamp version)"
    echo "latest seen: $(cat "$cache/latest.version" 2>/dev/null || true)"
    echo "setup:      $([[ $(stamp setup) == "$SETUP_ID" ]] && echo current || echo NEEDED)"
    echo "wine:       $(wine --version)"
    echo "log:        $logs/last-run.log"
    ;;
  wine) wine "$@" ;;
  winecfg | regedit) wine "$cmd" "$@" ;;
  winetricks) winetricks "$@" ;;
  wineserver) wineserver "$@" ;;
  kill) wineserver -k ;;
  reset)
    read -rp "Move $WINEPREFIX aside and start fresh? [y/N] " a
    [[ $a == [yY] ]] || exit 1
    wineserver -k 2>/dev/null || true
    mv -T "$WINEPREFIX" "$WINEPREFIX.bak-$(date +%Y%m%d-%H%M%S)"
    msg "moved; next launch sets up a fresh prefix"
    ;;
  -h | --help | help) usage ;;
  -*) usage ;;
  *) do_run "$cmd" "$@" ;; # a file / URL
esac
