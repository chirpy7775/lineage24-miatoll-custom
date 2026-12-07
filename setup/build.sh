#!/usr/bin/env bash
# Build LineageOS 24 for miatoll. Run INSIDE WSL.
export PATH=~/bin:$PATH USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache CCACHE_DIR=$HOME/.ccache
cd ~/android/lineage
source build/envsetup.sh
breakfast miatoll userdebug
start=$(date +%s)
m bacon -j"$(nproc)"
rc=$?
echo "=== BUILD EXIT=$rc, $(( ($(date +%s)-start)/60 )) min"
ls -la out/target/product/miatoll/lineage-*.zip 2>/dev/null
