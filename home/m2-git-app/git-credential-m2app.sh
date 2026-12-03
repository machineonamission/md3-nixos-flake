# git credential helper: authenticates git against github.com as the M2
# GitHub App by minting short-lived, repo-scoped installation tokens on
# demand. Answers only for repos that opted in with `git config m2.appauth
# true`; everything else stays silent so the next helper (personal gh
# keyring, for Melody's own pushes) takes over. Never stores anything.
set -u
. @LIB@
export PATH="@BINPATH@:$PATH"

action="${1:-get}"
[ "$action" = get ] || exit 0   # never store/erase credentials

declare -A in
while IFS= read -r line; do
  [ -z "$line" ] && break
  in["${line%%=*}"]="${line#*=}"
done
[ "${in[protocol]:-}" = https ] || exit 0
[ "${in[host]:-}" = github.com ] || exit 0

path="${in[path]:-}"
owner="${path%%/*}"
repo="${path#*/}"
repo="${repo%.git}"
[ -n "$repo" ] && [ "$repo" != "$path" ] || exit 0

case "$owner" in
  machineonamission) install_id=188779651 ;;
  Machine-Squared)   install_id=188779719 ;;
  *) exit 0 ;;
esac

# Explicit per-repo opt-in:  git config m2.appauth true
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
[ "$(git config --bool m2.appauth 2>/dev/null || true)" = true ] || exit 0

if out=$(m2_mint "$install_id" "$repo"); then
  printf 'username=x-access-token\npassword=%s\n' "${out#* }"
fi
exit 0
