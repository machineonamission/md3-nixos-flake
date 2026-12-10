#!/usr/bin/env bash
# scripts/init-secrets.sh — one-time bootstrap of the agenix setup.
#
# What it does (safe to re-run; each step skips if already done):
#   1. age keypair at ~/.config/age/keys.txt (prints the pubkey; if it is not
#      yet in secrets.nix, ADD IT and `nix run nixpkgs#agenix -- -r` on a
#      machine that can already open the secrets, then commit + pull)
#   2. installs /etc/age/$(hostname).key (asks for sudo via run0)
#   3. on the desktop (where the hand-copied secret sources exist): replaces any
#      secrets/*.age that still contains PLACEHOLDER with the REAL value:
#        home-assistant-token, ha-mcp-url  <- ~/.config/opencode/secrets/<name>
#        m2-git-identity                   <- ~/.config/m2-git/identity.pem
#        opencode-server-password          <- live service state, else generated
#        llama-swap-key (+ llama-swap-service-env twin, same token) <- generated
#      and moves the old hand-copied files to ~/.config/opencode/secrets.bak-<date>/
#      (agenix replaces them with symlinks at activation).
#   4. prints the git commands to commit.
#
# Run from anywhere; operates on the repo root. Never prints secret values.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# MUST run as the normal user: the script needs ~/.config/age/keys.txt (yours,
# already in secrets.nix) and the ~/.config/opencode/secrets sources. Under
# sudo, ~ is /root and the script would happily generate a junk keypair. The
# only privileged step (installing /etc/age/<Host>.key) is done via run0.
if [ "$(id -u)" = 0 ]; then
  echo "don't run this with sudo — run it as your normal user;" >&2
  echo "it prompts for root itself (run0) only where needed." >&2
  exit 1
fi

HOST=$(hostname)
# resolve age binaries once (nix run has no --command; nix shell --command is
# version-fussy — a store path works on every nix)
AGE_BIN=$(nix build --no-link --print-out-paths nixpkgs#age)/bin
AGE="$AGE_BIN/age"
AGEKEYGEN="$AGE_BIN/age-keygen"
AGENIX="nix run nixpkgs#agenix"
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT

# ---- 1. age keypair ----------------------------------------------------------
[ -d ~/.config/age ] || mkdir -p ~/.config/age
[ -f ~/.config/age/keys.txt ] || $AGEKEYGEN -o ~/.config/age/keys.txt >/dev/null
PUB=$($AGEKEYGEN -y ~/.config/age/keys.txt)
echo "age public key for $HOST: ${PUB:0:20}... (${#PUB} chars)"
if ! grep -qF "$PUB" secrets.nix; then
  echo "!! not yet in secrets.nix — add it to 'hosts', run '$AGENIX -- -r' on a"
  echo "   machine that can already decrypt (and that is already a recipient),"
  echo "   commit, then re-run this script here."
  exit 1
fi

# ---- 2. system copy ----------------------------------------------------------
if [ ! -f "/etc/age/$HOST.key" ]; then
  echo "installing /etc/age/$HOST.key (needs root)"
  run0 install -d -m 0755 /etc/age
  run0 install -m 0600 ~/.config/age/keys.txt "/etc/age/$HOST.key"
fi

# ---- helpers -----------------------------------------------------------------
is_placeholder() { # exit 0 = still a placeholder, 1 = real value, 2 = cannot decrypt
  echo "  checking $1..." >&2
  local out
  if ! out=$($AGE --decrypt -i ~/.config/age/keys.txt "secrets/$1.age" 2>/dev/null); then
    return 2
  fi
  grep -qi placeholder <<<"$out"
}
recipients_for() { # name -> recipient list (one per line)
  nix eval --impure --raw --expr "
    let s = import ./secrets.nix; in
    builtins.concatStringsSep \"\n\" s.\"secrets/$1.age\".publicKeys
  "
}
encrypt_from() { # name plaintext-file
  recipients_for "$1" > "$TMPD/recips"
  $AGE --encrypt --armor -R "$TMPD/recips" -o "secrets/$1.age" "$2"
  echo "  re-encrypted secrets/$1.age"
}
bak() { # move a hand-copied source aside (backup)
  local d=~/.config/opencode/secrets.bak-$(date +%Y%m%d)
  [ -e "$1" ] || return 0
  mkdir -p "$d"; mv "$1" "$d/"; echo "  backed up $(basename "$1") -> $d/"
}
gen_token() { # file — 40 [A-Za-z0-9] chars, no openssl, no SIGPIPE vs pipefail
  local t=""
  while [ ${#t} -lt 40 ]; do
    t="$t$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9')"
  done
  printf "%s" "${t:0:40}" > "$1"
}

# ---- 3. real values (sources present = the desktop, for now) -----------------
SRC=~/.config/opencode/secrets
changed=0

for n in home-assistant-token ha-mcp-url; do
  if is_placeholder "$n"; then
    if [ -f "$SRC/$n" ]; then
      encrypt_from "$n" "$SRC/$n"; bak "$SRC/$n"; changed=1
    else
      echo "  $n: still a placeholder and no source at $SRC/$n —"
      echo "    copy the value there or run: nix run nixpkgs#agenix -- -e $n"
    fi
  else
    echo "  $n: already a real secret (decrypts without the placeholder marker) — leaving it"
  fi
done
if is_placeholder m2-git-identity; then
  if [ -f ~/.config/m2-git/identity.pem ]; then
    encrypt_from m2-git-identity ~/.config/m2-git/identity.pem; changed=1
  else
    echo "  m2-git-identity: still a placeholder and no ~/.config/m2-git/identity.pem"
    echo "    (copy the app .pem there, or run: nix run nixpkgs#agenix -- -e m2-git-identity)"
  fi
else
  echo "  m2-git-identity: already a real secret — leaving it"
fi

# llama-swap: key + systemd env-file twin (same token)
if is_placeholder llama-swap-key; then
  gen_token "$TMPD/lsk"
  encrypt_from llama-swap-key "$TMPD/lsk"
  printf "LLAMA_SWAP_KEY=%s" "$(cat "$TMPD/lsk")" > "$TMPD/lse"
  encrypt_from llama-swap-service-env "$TMPD/lse"
  echo "  NOTE: llama-swap-key freshly generated — HA + any other consumer"
  echo "        must use this key (re-run scripts/ha-llama-swap-auth.sh after deploy)."
  changed=1
fi

# opencode server password: keep the live one (NPM/desktop clients stay working), else new
if is_placeholder opencode-server-password; then
  PW=$(sed -n 's/.*"password":"\([^"]*\)".*/\1/p' ~/.local/state/opencode/service-prod.json || true)
  if [ -n "$PW" ]; then
    printf "%s" "$PW" > "$TMPD/opw"
    echo "  using the existing live opencode service password"
  else
    gen_token "$TMPD/opw"
    echo "  generated a new opencode server password (clients must re-pair)"
  fi
  encrypt_from opencode-server-password "$TMPD/opw"
  changed=1
fi

# ---- 4. done -----------------------------------------------------------------
if [ "$changed" = 1 ]; then
  echo
  echo "Done. Commit the new ciphertext:"
  echo "  git add secrets.nix secrets/ && git commit -m 'secrets: real values'"
else
  echo "Nothing to do (all secrets already real, or sources absent on this host)."
fi
