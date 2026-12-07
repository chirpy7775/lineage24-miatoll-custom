#!/usr/bin/env bash
# Download the LineageOS 24.0 sources. Run INSIDE WSL.
# Safe to interrupt and rerun: repo sync resumes.
set -uo pipefail
export PATH="$HOME/bin:$PATH"

SRC=~/android/lineage
mkdir -p "$SRC" && cd "$SRC" || exit 1

if [ ! -d .repo ]; then
  repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 \
    --git-lfs --no-clone-bundle || exit 1
fi

# Up to 5 passes: network timeouts are retried inside (--retry-fetches),
# anything left over is picked up by the next pass.
for i in 1 2 3 4 5; do
  echo "=== repo sync, pass $i ==="
  repo sync -c -j8 --no-tags --no-clone-bundle --optimized-fetch --prune --retry-fetches=5 \
    && { echo "=== Done ==="; exit 0; }
  sleep 30
done
echo "=== Errors remain after 5 passes - run the script again ==="
exit 1
