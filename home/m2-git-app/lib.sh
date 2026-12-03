# M2 GitHub App token-minting library — sourced, not run standalone.
# Sourced by git-credential-m2app and m2gh. The @...@ placeholders are filled
# by home/m2-git-app.nix with nix store paths.
#
# Key: ~/.config/m2-git/identity.pem (app m-machine-squared, id 6048344),
# mode 0600 — created manually, NEVER in the repo (public) and NEVER copied
# into the nix store (world-readable). Token cache lives in tmpfs only.
M2_APP_ID="6048344"
M2_KEY_FILE="${M2_APP_KEY:-$HOME/.config/m2-git/identity.pem}"
M2_CACHE_DIR="${XDG_RUNTIME_DIR:-/tmp}/m2-git-credential"

m2_b64url() { base64 | tr '+/' '-_' | tr -d '=\n'; }

# m2_mint <installation-id> [repo-name] -> prints "<expiry-epoch> <token>".
# With a repo name the token is scoped to just that repo (write); without, it
# covers the whole installation. Cached until 2 min before expiry (~1h tokens).
m2_mint() {
  local install_id="$1" repo="${2:-}" cache now exp tok h c sig jwt resp scope
  mkdir -p "$M2_CACHE_DIR" && chmod 700 "$M2_CACHE_DIR"
  if [ -n "$repo" ]; then cache="$M2_CACHE_DIR/$install_id--$repo"
  else cache="$M2_CACHE_DIR/$install_id--all"; fi
  now=$(date +%s)
  if [ -f "$cache" ]; then
    read -r exp tok < "$cache" || { exp=0; tok=""; }
    if [ "${exp:-0}" -gt $((now + 120)) ] && [ -n "${tok:-}" ]; then
      printf '%s %s\n' "$exp" "$tok"; return 0
    fi
  fi
  [ -r "$M2_KEY_FILE" ] || { echo "m2-app: cannot read app key $M2_KEY_FILE" >&2; return 1; }
  now=$(date +%s)
  h=$(printf '{"alg":"RS256","typ":"JWT"}' | m2_b64url)
  c=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' "$((now - 60))" "$((now + 540))" "$M2_APP_ID" | m2_b64url)
  sig=$(printf '%s.%s' "$h" "$c" | @OPENSSL@ dgst -sha256 -sign "$M2_KEY_FILE" | m2_b64url)
  jwt="$h.$c.$sig"
  if [ -n "$repo" ]; then
    scope=$(@JQ@ -nc --arg r "$repo" '{repository_selection:"selected",repositories:{($r):"write"}}')
  else
    scope='{"repository_selection":"all"}'
  fi
  resp=$(@CURL@ -sS --max-time 20 -X POST \
        -H "Authorization: Bearer $jwt" -H "Accept: application/vnd.github+json" \
        -d "$scope" "https://api.github.com/app/installations/$install_id/access_tokens") \
    || { echo "m2-app: token request failed (network?)" >&2; return 1; }
  tok=$(printf '%s' "$resp" | @JQ@ -r '.token // empty')
  exp=$(printf '%s' "$resp" | @JQ@ -r '.expires_at // empty')
  if [ -z "$tok" ]; then
    echo "m2-app: mint rejected: $(printf '%s' "$resp" | @JQ@ -r '.message // "no token in response"')" >&2
    return 1
  fi
  exp=$(date -d "$exp" +%s)
  (umask 177; printf '%s %s\n' "$exp" "$tok" > "$cache")
  printf '%s %s\n' "$exp" "$tok"
}
