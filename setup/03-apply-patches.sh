#!/usr/bin/env bash
# Applies patches/ to the synced tree (after repo sync).
# Run INSIDE WSL: bash 03-apply-patches.sh [~/android/lineage]
set -euo pipefail
T=${1:-$HOME/android/lineage}
P=$(cd "$(dirname "$0")/../patches" && pwd)
for d in "$P"/*/; do
  path=$(sed -n 's/^path: //p' "$d/BASE.txt"); base=$(sed -n 's/^base: //p' "$d/BASE.txt")
  echo "== $path"
  cur=$(git -C "$T/$path" rev-parse HEAD)
  [ "$cur" = "$base" ] || echo "   at $cur, patches were made on $base - applying with 3-way merge"
  git -C "$T/$path" checkout -q -B lineage-24.0
  git -C "$T/$path" am -q --3way "$d"/*.patch || {
    echo "Conflict in $T/$path: fix it, git add, git am --continue."
    echo "Repositories already patched must not be patched again: continue with the remaining ones by hand."
    exit 1; }
done
echo "Done."
