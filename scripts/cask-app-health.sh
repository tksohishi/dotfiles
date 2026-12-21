#!/bin/zsh
# XProtect trashes a never-launched app whose signing certificate was revoked, while brew still lists the cask.
# Prints "<token>: missing|rejected <app>" per problem; exits 1 if any.
set -u
bad=0
# The install receipt names the installed build's app; brew info reports the newest cask's, which can differ.
for receipt in $(brew --prefix)/Caskroom/*/.metadata/INSTALL_RECEIPT.json; do
  jq -r --arg t "${${receipt%/.metadata/*}:t}" '.uninstall_artifacts[]? | select(has("app")) | .app[] | strings | "\($t)\t\(.)"' "$receipt"
done |
while IFS=$'\t' read -r token app; do
  app_path=/Applications/$app
  [ -e "$app_path" ] || app_path=$HOME/Applications/$app
  if [ ! -e "$app_path" ]; then
    print -r -- "$token: missing $app"; bad=1
  elif ! spctl -a "$app_path" </dev/null 2>/dev/null; then
    print -r -- "$token: rejected $app"; bad=1
  fi
done
exit $bad
