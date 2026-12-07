#!/usr/bin/env bash
# Update the ROM to the latest LineageOS 24.0 while keeping our patches
# (DivestOS-style: clean upstream + our patches on top + build).
#
# Run INSIDE WSL:
#   bash 05-update.sh check     - changes nothing: fetches the latest Lineage, shows what is
#                                 new and checks whether our patches still apply
#   bash 05-update.sh run       - check; if everything applies: (backup) -> repo sync ->
#                                 patches -> build -> zip in $OUT_DIR -> (backup)
#   bash 05-update.sh continue  - resume run after a conflict was resolved by hand
#
# Device trees, kernel and blobs are our forks: this script does NOT update them, it only
# reports whether crDroid / swiitchOFF have new commits (pull those deliberately, by hand).
set -uo pipefail

T=${T:-$HOME/android/lineage}
S=${S:-$(cd "$(dirname "$0")" && pwd)}       # directory containing build.sh
BACKUP_SCRIPT=${BACKUP_SCRIPT:-}                 # optional backup script to run before/after
OUT_DIR=${OUT_DIR:-$HOME/lineage-out}
# Leading part of the SHA-256 fingerprint of your releasekey certificate (empty = no check).
# The certificate is public (it is inside every OTA zip); the check guards against producing
# a zip that cannot be installed over the current ROM without Format Data.
RELEASE_CERT_SHA256=${RELEASE_CERT_SHA256:-}
export PATH=$HOME/bin:$PATH

# Upstream repositories (from the LineageOS manifest) that carry our commits
PATCHED=(frameworks/base frameworks/av packages/apps/Settings lineage-sdk hardware/nxp/nfc system/zygote)
# Our forks: repo sync leaves them alone
OURS=(device/xiaomi/miatoll device/xiaomi/sm6250-common device/xiaomi/miuicamera-miatoll
      kernel/xiaomi/sm6250 vendor/xiaomi/miatoll vendor/xiaomi/sm6250-common vendor/xiaomi/miuicamera-miatoll)
# Forks whose upstream is worth watching
WATCH=(device/xiaomi/miatoll device/xiaomi/sm6250-common kernel/xiaomi/sm6250)

STATE=$T/.update-state          # repositories whose patches are not applied yet
WORK=$T/.update-patches         # patches of the current update (snapshot taken before syncing)
REV=lineage-24.0

say()  { printf '\n== %s\n' "$*"; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
base_of() { git -C "$T/$1" merge-base HEAD m/$REV; }

security_patch() {
  ( cd "$T" && source build/envsetup.sh >/dev/null 2>&1 && breakfast miatoll userdebug >/dev/null 2>&1 \
      && get_build_var PLATFORM_SECURITY_PATCH ) 2>/dev/null | tail -1
}

check_clean() {
  local p
  for p in "${PATCHED[@]}" "${OURS[@]}"; do
    [ -z "$(git -C "$T/$p" status --porcelain --untracked-files=no)" ] || die "uncommitted changes in $p"
    [ ! -d "$(git -C "$T/$p" rev-parse --absolute-git-dir)/rebase-apply" ] || die "git am in progress in $p (bash 05-update.sh continue)"
  done
}

# Snapshot of our commits as patches (the source of truth during the update)
snapshot_patches() {
  local p d
  rm -rf "$WORK"; mkdir -p "$WORK"
  for p in "${PATCHED[@]}"; do
    d=$WORK/${p//\//_}; mkdir -p "$d"
    git -C "$T/$p" format-patch -q -o "$d" "$(base_of "$p")"..HEAD
    printf '%s\n' "$p" > "$d/PATH"
  done
}

# repo sync with retries. Connections to GitHub can be flaky and repo sometimes exits 0
# without fetching the manifest or a project, so only a log free of fatal/error counts.
repo_sync_retry() {   # $1 = log file, the rest = repo sync arguments
  local log=$1 a; shift
  for a in 1 2 3 4 5; do
    if ( cd "$T" && repo sync --retry-fetches=3 "$@" ) >"$log" 2>&1 \
       && ! grep -q -i -E '^(fatal|error)|: (fatal|error)|error: ' "$log"; then
      return 0
    fi
    echo "  repo sync: attempt $a failed, retrying..."; sleep 15
  done
  tail -15 "$log"; die "repo sync failed 5 times in a row (log: $log)"
}

# Fetch the latest upstream for PATCHED (working trees are not touched)
fetch_upstream() {
  repo_sync_retry "$HOME/update-fetch.log" -n -c -j4 --no-tags --no-clone-bundle "${PATCHED[@]}"
}

# Do the patches apply to the latest upstream? Applied to a temporary index:
# neither the working tree nor any branch is changed.
test_apply() {
  local p d new idx f bad=0
  for p in "${PATCHED[@]}"; do
    d=$WORK/${p//\//_}; new=$(git -C "$T/$p" rev-parse m/$REV)
    local n_new; n_new=$(git -C "$T/$p" rev-list --count "$(base_of "$p")..$new")
    local n_p; n_p=$(ls "$d"/*.patch 2>/dev/null | wc -l)
    idx=$(mktemp); GIT_INDEX_FILE=$idx git -C "$T/$p" read-tree "$new"
    local res="ok"
    for f in "$d"/*.patch; do
      [ -e "$f" ] || continue
      if ! GIT_INDEX_FILE=$idx git -C "$T/$p" apply --cached --3way -q "$f" >/dev/null 2>&1; then
        res="CONFLICT in $(basename "$f")"; bad=1; break
      fi
    done
    rm -f "$idx"
    printf '  %-24s new Lineage commits: %4s   our patches: %2s   -> %s\n' "$p" "$n_new" "$n_p" "$res"
  done
  return $bad
}

watch_forks() {
  local p up r br url h a
  say "Our forks (not updated automatically)"
  for p in "${WATCH[@]}"; do
    up=$(git -C "$T/$p" rev-parse --abbrev-ref @{u} 2>/dev/null) || { echo "  $p: no upstream configured"; continue; }
    r=${up%%/*}; br=${up#*/}; url=$(git -C "$T/$p" config --get "remote.$r.url")
    h=""
    for a in 1 2 3; do   # branch hash only, no objects are downloaded
      h=$(timeout 60 git ls-remote "$url" "refs/heads/$br" 2>/dev/null | cut -f1) && [ -n "$h" ] && break
      sleep 5
    done
    if [ -z "$h" ]; then echo "  $p: could not reach $url"
    elif git -C "$T/$p" merge-base --is-ancestor "$h" HEAD 2>/dev/null; then echo "  $p: nothing new on $up"
    else echo "  $p: $up has new commits (${h:0:12}). Review: git -C $T/$p fetch $r && git -C $T/$p log --oneline HEAD..$up"
    fi
  done
}

apply_patches() {
  local p d
  while [ -s "$STATE" ]; do
    p=$(head -1 "$STATE"); d=$WORK/${p//\//_}
    echo "  $p"
    git -C "$T/$p" checkout -q -B $REV m/$REV || die "checkout $p"
    if ls "$d"/*.patch >/dev/null 2>&1 && ! git -C "$T/$p" am -q --3way "$d"/*.patch; then
      cat <<EOF

CONFLICT while applying a patch in $T/$p.
  cd $T/$p && git status          # affected files
  ... fix them, then:  git add <files> && git am --continue
  (or skip the patch:  git am --skip)
Then:  bash $0 continue
EOF
      exit 2
    fi
    sed -i 1d "$STATE"
  done
}

build_and_package() {
  local log=$HOME/build.log zip dst sha cert
  say "Build (log: $log)"
  bash "$S/build.sh" > "$log" 2>&1
  grep -q "build completed successfully" "$log" || die "build failed, see $log"
  zip=$(ls -t "$T"/out/target/product/miatoll/lineage-24.0-*-UNOFFICIAL-miatoll.zip | head -1)
  mkdir -p "$OUT_DIR"
  dst=$OUT_DIR/lineage-24.0-$(date +%Y%m%d)-release-keys-miatoll.zip
  [ -e "$dst" ] && dst=${dst%.zip}-$(date +%H%M).zip
  cp "$zip" "$dst"
  sha=$(sha256sum "$dst" | cut -c1-64)
  cert=$(unzip -p "$dst" META-INF/com/android/otacert | openssl x509 -noout -fingerprint -sha256 | sed 's/.*=//')
  if [ -n "$RELEASE_CERT_SHA256" ]; then
    case "$cert" in
      "$RELEASE_CERT_SHA256"*) ;;
      *) die "the zip is NOT signed with your key ($cert): it cannot be installed over the current ROM";;
    esac
  fi
  printf '\nDone:\n  %s\n  sha256 %s\n  signed by %s...\n  security patch: %s\n' \
    "$dst" "$sha" "${cert:0:11}" "$(security_patch)"
  echo "Install: adb sideload this zip over the installed ROM (no Format Data needed)."
}

backup() {
  if [ -n "$BACKUP_SCRIPT" ] && [ -f "$BACKUP_SCRIPT" ]; then say "Backup"; bash "$BACKUP_SCRIPT" | tail -3
  else echo "(backup skipped: BACKUP_SCRIPT not set)"; fi
}

case "${1:-}" in
  check)
    check_clean
    say "Our patches"; snapshot_patches
    say "Latest LineageOS ($REV)"; fetch_upstream
    test_apply && echo "  All patches apply to the latest Lineage." || echo "  There are conflicts: run would stop before changing anything."
    watch_forks
    ;;
  run)
    check_clean
    say "Our patches"; snapshot_patches
    say "Latest LineageOS ($REV)"; fetch_upstream
    test_apply || die "some patches conflict; the tree is untouched. Resolve them and run again."
    sp_old=$(security_patch)
    backup
    say "Sync"
    stamp=$(date +%Y%m%d-%H%M)
    for p in "${PATCHED[@]}"; do      # keep our branches in refs/backup/, then go to clean upstream
      git -C "$T/$p" update-ref "refs/backup/pre-update-$stamp" HEAD
      git -C "$T/$p" checkout -q --detach "$(base_of "$p")"
    done
    mapfile -t ALL < <(cd "$T" && repo list -p)
    LIST=(); for p in "${ALL[@]}"; do [[ " ${OURS[*]} " == *" $p "* ]] || LIST+=("$p"); done
    repo_sync_retry "$HOME/update-sync.log" -c -j8 --no-tags --no-clone-bundle --force-sync "${LIST[@]}"
    say "Applying patches"
    printf '%s\n' "${PATCHED[@]}" > "$STATE"
    apply_patches
    rm -f "$STATE"
    echo "  security patch: $sp_old -> $(security_patch)"
    build_and_package
    backup
    watch_forks
    ;;
  continue)
    [ -s "$STATE" ] || die "nothing to continue"
    p=$(head -1 "$STATE")
    [ ! -d "$(git -C "$T/$p" rev-parse --absolute-git-dir)/rebase-apply" ] || die "git am is still in progress in $p (git am --continue)"
    sed -i 1d "$STATE"
    say "Applying patches (continued)"
    apply_patches
    rm -f "$STATE"
    build_and_package
    backup
    watch_forks
    ;;
  *)
    sed -n '2,14p' "$0"; exit 1;;
esac
