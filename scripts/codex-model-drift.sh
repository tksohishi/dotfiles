#!/usr/bin/env bash
# List pinned Codex model slugs older than the newest slug of the same tier
# (astra, sol, terra) in Codex's model catalog. Exits 1 when any is stale.
# Tiers have no versionless alias, so a pin goes stale silently when a new
# model ships. Checks the tracked copies and the live ones Codex reads
# (install.sh copies them instead of symlinking).
# Exits 3 when a pin is newer than the catalog's newest of its tier: stale
# Codex credentials shrink the catalog to older models, and following it
# would downgrade the pin.
set -euo pipefail

cache="$HOME/.codex/models_cache.json"
root="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$cache" ] || { echo "missing $cache" >&2; exit 2; }

ver() { sed -E 's/^gpt-([0-9.]+)-.*/\1/' <<<"$1"; }
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }

stale=0
creds=0
while IFS= read -r hit; do
  file="${hit%%:*}"
  slug="$(sed -E 's/.*"([^"]+)".*/\1/' <<<"$hit")"
  tier="${slug##*-}"
  latest="$(jq -r --arg t "$tier" '[.models[] | select(.slug | test("^gpt-[0-9.]+-" + $t + "$"))] | sort_by(.priority)[0].slug // empty' "$cache")"
  if [ -n "$latest" ] && [ "$slug" != "$latest" ]; then
    if newer "$(ver "$latest")" "$(ver "$slug")"; then
      echo "$file: $slug -> $latest"
      stale=1
    else
      echo "$file: $slug is newer than the catalog's $latest; Codex credentials are likely stale (codex logout && codex login)" >&2
      creds=1
    fi
  fi
done < <(rg --no-heading --no-line-number --with-filename '^model = "gpt-' \
  "$root/dotcodex" "$HOME/.codex/config.toml" "$HOME/.codex/agents" -g '*.toml' 2>/dev/null)

[ "$creds" -eq 1 ] && exit 3
exit "$stale"
