#!/usr/bin/env bash
# Bump the opencode flake tag and auto-repair the node_modules hash pin —
# the whole reason upstream's wrong hashes.json (anomalyco/opencode#59882)
# stopped being a manual chore. Never hand-edit modules/llm/opencode/hashes.json.
#
#   scripts/update-opencode.sh v2.5.2
#
# What it does:
#   1. rewrites the tag in flake.nix, `nix flake update opencode`
#   2. builds just the opencode package (via the MelDesktop3 eval)
#   3. on the FOD "hash mismatch ... got: sha256-..." failure, captures the
#      got-hash into hashes.json (keyed version+system) and retries
#   4. also warns if upstream ever FIXES hashes.json (build succeeds with the
#      pin removed -> delete the pin + the override in package.nix)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

tag="${1:?usage: update-opencode.sh v2.5.2}"
[[ "$tag" == v[0-9]* ]] || { echo "tag must look like v2.5.2"; exit 1; }

JQ=$(command -v jq || echo "nix run nixpkgs#jq --")
PINFILE=modules/llm/opencode/hashes.json
TARGET='.#nixosConfigurations.MelDesktop3.config.home-manager.users.melody.programs.opencode.package'

echo "==> flake.nix tag -> $tag"
sed -E -i 's#(opencode\.url = "github:anomalyco/opencode/)[^"]+"#\1'"$tag"'"#' flake.nix
grep -n 'opencode.url' flake.nix

echo "==> nix flake update opencode"
nix flake update opencode

version="${tag#v}"   # upstream sets version = tag minus leading v
echo "==> building opencode $version (hash pin repair loop)"

for attempt in 1 2 3; do
  if nix build --no-link --print-out-paths "$TARGET" 2> /tmp/opencode/update-hash.log; then
    echo "==> OK. Pin entry:"
    $JQ --arg sys x86_64-linux --arg v "$version" '.[$sys][$v] // "no pin needed (upstream hash worked! delete the override in package.nix)"' "$PINFILE"
    echo "==> remember: bump the Windows OpenCode desktop app to match, or the"
    echo "    WSL connector on MelLaptop5 shows 'update' instead of Ready."
    exit 0
  fi
  got=$(grep -oE 'got: +sha256-[A-Za-z0-9+/=]+' /tmp/opencode/update-hash.log | tail -1 | grep -oE 'sha256-[A-Za-z0-9+/=]+' || true)
  if [[ -z "$got" ]]; then
    echo "==> build failed, NOT a hash mismatch. Full log:"
    cat /tmp/opencode/update-hash.log
    exit 1
  fi
  echo "==> attempt $attempt: captured $got for $version, repinning"
  tmp=$(mktemp)
  $JQ --arg sys x86_64-linux --arg v "$version" --arg h "$got" '.[$sys][$v] = $h' "$PINFILE" > "$tmp"
  mv "$tmp" "$PINFILE"
done

echo "==> gave up after 3 attempts; last log: /tmp/opencode/update-hash.log"
exit 1
