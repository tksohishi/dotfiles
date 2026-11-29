#!/bin/bash
# Merge dotgemini/hooks.json -> ~/.gemini/config/hooks.json.
# Top-level keys are hook names: tracked ones replace their live copies, and
# hooks added with Antigravity's /hooks or by plugins are kept.

set -euo pipefail

repo="${BASH_SOURCE[0]%/*}/.."
src="$repo/dotgemini/hooks.json"
dst="$HOME/.gemini/config/hooks.json"
tmp_dir="$repo/tmp"
tmp="$tmp_dir/sync-antigravity-hooks.$$.json"

mkdir -p "${dst%/*}" "$tmp_dir"
trap 'rm -f "$tmp"' EXIT

if [ -f "$dst" ]; then
    jq -s '.[1] + .[0]' "$src" "$dst" > "$tmp"
else
    cp "$src" "$tmp"
fi

if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then
    echo "Skipped Antigravity hooks (unchanged)"
else
    cp "$tmp" "$dst"
    echo "Merged dotgemini/hooks.json -> ~/.gemini/config/hooks.json"
fi
