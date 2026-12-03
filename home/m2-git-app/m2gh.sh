# m2gh — the gh CLI authenticated as the M2 GitHub App (installation token,
# minted on demand, cached in tmpfs). Use for GitHub API work that should be
# attributed to the app rather than Melody's personal gh account.
#
#   m2gh api /orgs/Machine-Squared/repos -f name=foo -f private=true
#   M2GH_ACCOUNT=machineonamission m2gh api ...
#
# The token covers all repos of the selected installation, with the app's
# permission set. M2GH_TOKEN_ONLY prints just the token (for CI-ish use).
set -u
. @LIB@
export PATH="@BINPATH@:$PATH"

account="${M2GH_ACCOUNT:-Machine-Squared}"
case "$account" in
  machineonamission) install_id=188779651 ;;
  Machine-Squared)   install_id=188779719 ;;
  *) echo "m2gh: unknown account '$account' (expected machineonamission or Machine-Squared)" >&2; exit 1 ;;
esac

if ! out=$(m2_mint "$install_id"); then
  echo "m2gh: could not mint an installation token" >&2
  exit 1
fi

if [ "${1:-}" = "--token-only" ]; then
  printf '%s\n' "${out#* }"
  exit 0
fi

export GH_TOKEN="${out#* }"
exec @GH@ "${@:1}"
