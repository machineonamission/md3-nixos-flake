#!/usr/bin/env bash
# scripts/ha-llama-swap-auth.sh — HA voice pipeline + llama-swap auth check.
#
# llama-swap enforces apiKeys (this repo, modules/llm/llama-swap/default.nix);
# HA's mcp_assist profile entry ("llama.cpp - llama-swap desktop mcpassist")
# carries the key in its options. If the agenix twins ever drift
# (scripts/init-secrets.sh writes both the HM keyfile and the service env from
# one token), this script catches it and prints the value to paste into HA.
# This script:
#   1. confirms the key is installed locally,
#   2. verifies https://llama-swap.melhome.me/v1 works WITH the key (and
#      refuses to claim success without it),
#   3. prints exactly what to change in HA.
#
# HA's config entries can't be edited over plain REST; use the UI or the
# ha-mcp options flow:
#   Settings → Integrations → "llama.cpp - llama-swap desktop mcpassist"
#   (mcp_assist) → ⋮ → Configure:
#     API key: <the value below>        (model: jarvis, server type: llama.cpp)
set -euo pipefail

KEYFILE="$HOME/.config/opencode/secrets/llama-swap-key"
[ -f "$KEYFILE" ] || { echo "missing $KEYFILE — run init-secrets.sh + a rebuild first"; exit 1; }

echo "== llama-swap.melhome.me auth check =="
code_without=$(curl -s -o /dev/null -w '%{http_code}' https://llama-swap.melhome.me/v1/models || true)
code_with=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(cat "$KEYFILE")" https://llama-swap.melhome.me/v1/models || true)
echo "without key: HTTP $code_without   (want 401 — auth is live)"
echo "with key:    HTTP $code_with   (want 200)"
[ "$code_with" = 200 ] || { echo "endpoint not happy with this key yet — fix before touching HA"; exit 1; }

echo
echo "Now in HA: update the 'Local OpenAI' config entry"
echo "  Host:    https://llama-swap.melhome.me/v1"
echo "  API key: $(cat "$KEYFILE")"
echo "Then: check voice — say something to a satellite or run a pipeline test."
