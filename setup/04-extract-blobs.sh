#!/usr/bin/env bash
# Creates vendor/xiaomi/{miatoll,sm6250-common} (proprietary blobs) from the official crDroid build.
# Run AFTER 03-apply-patches.sh: the device tree patches contain the required blob fixups.
# Run INSIDE WSL: bash 04-extract-blobs.sh <path to zip> [~/android/lineage]
set -euo pipefail
ZIP=${1:?usage: 04-extract-blobs.sh /path/to/crDroidAndroid-17.0-20261118-miatoll-v13.1.zip [android_root]}
T=${2:-$HOME/android/lineage}
echo "ab35d8865fded7e6011abbef186744632a805f5567e4cae4e842b76bd2192407  $ZIP" | sha256sum -c --quiet \
  || { echo "Wrong zip: crDroidAndroid-17.0-20261118-miatoll-v13.1.zip is required"; exit 1; }
rm -rf "$T/vendor/xiaomi/miatoll" "$T/vendor/xiaomi/sm6250-common"
mkdir -p "$T/vendor/xiaomi/miatoll" "$T/vendor/xiaomi/sm6250-common"
cd "$T/device/xiaomi/miatoll" && ./extract-files.py "$ZIP"
echo "Done: $(find "$T/vendor/xiaomi/miatoll" "$T/vendor/xiaomi/sm6250-common" -type f | wc -l) files."
