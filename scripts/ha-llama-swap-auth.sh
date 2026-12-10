#!/usr/bin/env bash
# scripts/ha-llama-swap-auth.sh — HA voice pipeline + the new llama-swap auth.
#
# Home Assistant's `local_openai` config entry currently points at
# http://192.168.0.3:9930/v1 (model `voice`) with NO api key. Once llama-swap
# enforces apiKeys (this repo, modules/llm/llama-swap) that entry gets 401 and
# the voice pipeline goes silent. This script:
#   1. confirms the key is installed locally,
#   2. verifies https://llama-swap.melhome.me/v1 works WITH the key (and
#      refuses to claim success without it),
#   3. prints exactly what to change in HA.
#
# HA's config entries can't be edited over plain REST; use the UI (or the
# ha_ws.py websocket helper in ~/Projects/home-assistant-server):
#   Settings → Integrations → "Local OpenAI" (the LLM behind the voice
#   pipeline, model `voice`) → ⋮ → Update:
#     Host: https://llama-swap.melhome.me/v1   (was http://192.168.0.3:9930/v1)
#     API key: <the value below>                (Bearer)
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
