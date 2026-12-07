# LineageOS 24 (Android 17) for Xiaomi miatoll: unofficial build

A personal, unofficial LineageOS 24.0 build for the Redmi Note 9 Pro / 9S / Poco M2 Pro (miatoll)
with security additions and fixes for this hardware. Not affiliated with LineageOS, crDroid or GrapheneOS.

This repository holds **only our changes, as patches**, plus the build scripts. The upstream
repositories (LineageOS, crDroid device trees, RedCherry kernel, MIUI camera port) are pulled by the
manifest at pinned revisions; the proprietary blobs are extracted from the official crDroid build.

## What is added on top of LineageOS

- **Duress password** (from GrapheneOS): entering it on the lock screen wipes the encryption keys
  and powers the phone off.
- **USB-C port security** (from GrapheneOS) instead of LineageOS "Restrict USB", with kernel support.
- **Stronger scrypt** for the lock screen credential: N=2^16, r=8, p=1 (64 MB, ~0.35-0.6 s per attempt).
- **Charging:** charging bypass (run from the charger without charging the battery), speed selection
  5 V / 1.5 A, 5 V / 2 A or fast; switching without replugging the cable.
- **Flashlight brightness control** (up to 200 mA).
- **MIUI/HyperOS camera** (Leica v5.0 Beta 7.3 port), isolated: its own signing key instead of the
  platform key, no network access by default, no writes to secure settings, no extra permissions.
- **Hotspot:** hidden network, channel, auto-off timer, connected devices manager.
- **Camera access toggle** in Quick Settings really blocks the camera (the driver claimed to support,
  but did not perform, frame muting; the camera service now blocks the app instead,
  `ro.camera.disable_camera_mute`).
- **Chromium-based browsers** (Brave etc.) work on the 4.14 kernel: Android 17's `zygote_next` no
  longer aborts on capabilities that the old kernel does not know.
- **GCam 9.x works:** the Adreno driver in the blobs is a port from lisa (Adreno 642L) and its OpenCL
  crashes GCam's neural networks on the Adreno 618. OpenCL is hidden from apps (`public.libraries.txt`),
  so GCam falls back to OpenGL; the HyperOS camera and the camera HAL still get OpenCL (via sphal).
- **Long exposures (night/astro):** the kernel no longer reports a camera "freeze" on frames longer
  than 5 s (watchdog raised to 40 s), and flushing requests halts the CSID immediately (10 ms instead
  of 300). Known limitation: aborting an astro capture mid-frame breaks the session of the closed-source
  HAL (CamX/CHI).
- **CPU frequency limits**, an NFC fix (retrying NFCC writes), the RedCherry kernel built from source.

## Layout

| Path | Contents |
|---|---|
| `patches/<repository>/` | Our commits (`git format-patch`); `BASE.txt` holds the tree path, upstream, branch and the revision they apply to |
| `setup/local_manifests/miatoll.xml` | Device trees, kernel and MIUI camera at the base revisions |
| `setup/manifest-snapshot.xml` | LineageOS revisions this ROM was built from (optional, for an exact rebuild) |
| `setup/01...05-*.sh` | WSL setup, sync, patches, blobs, updates |
| `setup/build.sh` | Build (`m bacon`) |

Patched repositories: LineageOS (`frameworks/base`, `frameworks/av`, `packages/apps/Settings`,
`lineage-sdk`, `hardware/nxp/nfc`, `system/zygote`), crDroid (`device/xiaomi/miatoll`,
`device/xiaomi/sm6250-common`), swiitchOFF (`kernel/xiaomi/sm6250`, `device/xiaomi/miuicamera-miatoll`),
PLugo-AI (`vendor/xiaomi/miuicamera-miatoll`).

## Proprietary files

Not included. `vendor/xiaomi/miatoll` and `vendor/xiaomi/sm6250-common` are extracted from the
official crDroid build for miatoll, `crDroidAndroid-17.0-20261118-miatoll-v13.1.zip`,
SHA-256 `ab35d8865fded7e6011abbef186744632a805f5567e4cae4e842b76bd2192407`:
https://sourceforge.net/projects/crdroid/files/miatoll/13.x/crDroidAndroid-17.0-20261118-miatoll-v13.1.zip/download

The MIUI camera blobs are pulled by the manifest from the port author's repository (PLugo-AI).

## Building from scratch (WSL, Ubuntu 24.04)

```bash
bash setup/01-setup-build-env.sh                 # packages, repo, ccache
bash setup/02-sync-lineage.sh                    # repo init + sync LineageOS 24.0
cp setup/local_manifests/miatoll.xml ~/android/lineage/.repo/local_manifests/
bash setup/02-sync-lineage.sh                    # sync the miatoll trees, kernel and camera
bash setup/03-apply-patches.sh                   # our patches (first: the device tree carries blob fixups)
bash setup/04-extract-blobs.sh /path/to/crDroidAndroid-17.0-20261118-miatoll-v13.1.zip

# Signing keys (your own, never publish them). The standard LineageOS key set, plus the
# separate "miuicamera" key that the isolated MIUI camera is signed with (the build fails without it):
cd ~/android/lineage
mkdir -p vendor/lineage-priv && cp -r lineage/scripts/lineage-priv-template vendor/lineage-priv/keys
cd vendor/lineage-priv/keys && ./keys.sh && ./make_key.sh miuicamera && cd -

bash setup/build.sh                              # -> out/target/product/miatoll/lineage-24.0-*.zip
```

To rebuild from exactly the LineageOS revisions this ROM was built from (instead of the latest
`lineage-24.0`), sync with the snapshot before applying the patches:

```bash
cp setup/manifest-snapshot.xml ~/android/lineage/.repo/manifests/miatoll-snapshot.xml
cd ~/android/lineage && repo sync -c -j8 --no-tags -m miatoll-snapshot.xml
```

The snapshot pins only LineageOS itself; the device trees, kernel and camera are pinned by
`setup/local_manifests/miatoll.xml` either way. The patched repositories are pinned to the
revisions recorded in `patches/*/BASE.txt`.

Install with `adb sideload`. Updates over an installed build only work with the same signing keys;
changing keys requires Format Data.

## Updating to the latest LineageOS

DivestOS-style: the Lineage sources are synced fresh, our changes are applied as patches, and the
ROM is built with the same keys and installed over the existing one.

```bash
bash setup/05-update.sh check      # changes nothing: what is new in Lineage, do the patches apply,
                                   # are there new commits from crDroid / swiitchOFF
bash setup/05-update.sh run        # if the patches apply: repo sync -> patches -> build -> zip in ~/lineage-out
bash setup/05-update.sh continue   # after resolving a conflict by hand
```

- On a conflict `run` stops **before** touching the tree (patches are test-applied to a temporary index).
- Before syncing, our branches are saved to `refs/backup/pre-update-*` in each repository.
- Device trees and kernel are not updated by the script; it only reports new upstream commits.
- `RELEASE_CERT_SHA256=<leading part of the releasekey certificate SHA-256>` enables a signature check
  of the resulting zip.

## Credits

LineageOS, crDroid (miatoll device trees), swiitchOFF (RedCherry kernel, camera tree),
PLugo-AI (MIUI camera port), GrapheneOS (duress password, USB-C port security). Authorship of
ported commits is preserved in the patches.
