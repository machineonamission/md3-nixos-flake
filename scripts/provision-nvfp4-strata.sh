#!/usr/bin/env bash
# Provision the NVFP4 Flash-Next pack for llama-swap
# (models.nix: Qwen3.8-Flash-Next-NVFP4-Strata).
#
# Downloads a READY-MADE Strata pack through Strata's own setup.sh — no
# checkpoint conversion, no nvidia safetensors. The nvidia/Qwen3.8-Flash-Next-
# NVFP4 model is the base of the pack (docs/MODELS.md in the Strata repo):
#
#   NVFP4        — GPTQ version, "best quality of the three" (default here)
#   NVFP4-NVIDIA — nvidia's checkpoint as-is (plain rounding), same size/speed
#
#   usage: scripts/provision-nvfp4-strata.sh [NVFP4|NVFP4-NVIDIA]
#
# ~128 GB download (check `df -h /` first — keep a couple GB of slack);
# 20-60 min. setup.py REFUSES a --data-dir under /var/lib (no override), so
# the download lands in $HOME and is moved here — same filesystem, instant,
# no sudo (the llama-swap DynamicUser reads it via 755/644).
set -euo pipefail

MODEL="${1:-NVFP4}"
STRATA="$HOME/Projects/Strata"
DL="$HOME/strata-models-nvfp4"
DEST=/var/lib/llm-models/strata-nvfp4

command -v df >/dev/null
AVAIL_GB=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
[ "$AVAIL_GB" -ge 135 ] || { echo "only ${AVAIL_GB} GB free on /; need ~135 (download is ~128 GB). Prune ~/.cache/huggingface first." >&2; exit 1; }
[ -d "$STRATA" ] || { echo "Strata not found at $STRATA — git clone https://github.com/Niko1221/Strata there first (or reuse ~/Projects/Strata)." >&2; exit 1; }
[ -e "$DEST" ] && { echo "$DEST already exists — remove it or provision by hand." >&2; exit 1; }

# NixOS path: setup.sh builds terminal/.venv via uv and forwards the args
# (plain `uv run terminal/setup.py` dies on PEP 668). --no-start: no TUI.
cd "$STRATA"
./setup.sh --yes --no-start --family nvfp4 --model "$MODEL" --data-dir "$DL"

echo "--- provisioning layout under $DL:"
find "$DL" -mindepth 1 -maxdepth 3 | sed "s|^|  |"

mkdir -p "$DEST"
# Move everything setup produced; then create the canonical names the nix
# entry references (llama-swap/helpers.nix passes --pack <dataDir>/pack/full,
# --native and --ple-gguf from the entry, the rest as raw engine args).
mv "$DL"/* "$DEST"/

# pack: locate the dir holding experts.bin; the launcher wants pack/full
PACK=$(find "$DEST" -maxdepth 3 -name experts.bin -not -path '*/mtp/*' | head -1)
[ -n "$PACK" ] || { echo "no experts.bin under $DEST — setup layout changed, wire by hand." >&2; exit 1; }
PACK=$(dirname "$PACK")
[ "$PACK" = "$DEST/pack/full" ] || { mkdir -p "$DEST/pack"; ln -sfn "$PACK" "$DEST/pack/full.tmp"; mv "$PACK" "$DEST/pack/full"; rm -f "$DEST/pack/full.tmp"; }

# dense GGUF, PLE table, MTP folder — by content, not exact name (setup/repo
# names drift: qwen-nvidia-nvfp4-dense.gguf / ple-fp8.gguf / mtp/ today)
link_first() { # link_first <glob> <canonical>
  local f
  f=$(find "$DEST" -maxdepth 3 -name "$1" ! -path "$DEST/$(basename "$2")" | head -1)
  [ -n "$f" ] || { echo "missing file matching '$1' — wire $2 by hand." >&2; return 1; }
  ln -sfn "$f" "$DEST/$(basename "$2")"
}
link_first "*dense.gguf"        "$DEST/dense.gguf"
link_first "ple*.gguf"          "$DEST/ple.gguf"
MTP=$(find "$DEST" -maxdepth 2 -type d -name mtp | head -1)
[ -n "$MTP" ] && ln -sfn "$MTP" "$DEST/mtp"

# tokenizer: the pack ships one; placing it at dataDir/tokenizer makes the
# boot-time extraction unit (strata-tokenizer-*) skip its work entirely.
TOK=$(find "$DEST" -maxdepth 4 -type d -name tokenizer | head -1)
[ -n "$TOK" ] && [ "$TOK" != "$DEST/tokenizer" ] && mv "$TOK" "$DEST/tokenizer"

chmod -R a+rX "$DEST"
echo
echo "done. canonical layout:"
ls -l "$DEST" | sed 's/^/  /'
test -f "$DEST/pack/full/experts.bin"
test -f "$DEST/dense.gguf" -a -f "$DEST/ple.gguf"
echo "now deploy (as root): nixos-rebuild switch --flake .#MelDesktop3 --specialisation <mode>"
echo "and smoke: curl to llama-swap, load $MODEL via the strata-serve launcher."
