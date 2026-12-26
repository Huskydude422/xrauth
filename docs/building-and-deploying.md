# Building & Deploying

## Prerequisites

- macOS with Xcode iOS SDK (`xcrun --sdk iphoneos --show-sdk-path`). The deployment floor is `iPadOS 17.0` (iPad 6 / A10, pure `arm64`); override with `IOS_MIN_VER=<x.y>`. Any recent iOS SDK works — binaries are built with an explicit `-miphoneos-version-min`, so a newer SDK still produces iPadOS-17-compatible `arm64` binaries.
- `cmake`, `git`, `curl`, `python3` (optional: `ninja` for faster Unicorn builds)
- `adb` (only required for deploying to a connected Android device with `./deploy.sh`)

## Dependency Fetching (`./fetch_deps.sh`)

Third-party sources are fetched and verified automatically by `./fetch_deps.sh` (invoked automatically by `./build_deps.sh` and `./build.sh`) into `deps/` (git-ignored):

| Dependency | Pinned Ref / Verification | License | Notes |
| --- | --- | --- | --- |
| `apple-auth/apple-auth` | `v0.1.3` (`98c862f7bebc...`) | MIT | Patched with `patches/apple-auth-per-dsid.patch` for per-DSID Store V1 (`X-Apple-MD`). |
| `WindySha/iOSStore` | `9883225cbacb...` | MIT | `core`/`emu`/`assets`/`sap` subset used by `idroid-nacd`; `fairplay`/`current` offline-decrypt subset used by `idroid-fairplayd`. Patched with `patches/iosstore-ios17-strtod.patch`, as floating-point `std::from_chars` needs iOS 26. |
| `unicorn-engine/unicorn` | `v2.1.1` (`d568885d64c8...`) | GPL-2.0-or-later | Built for `aarch64` target only. |
| `Mbed-TLS/mbedtls` | `3.6.2` (SHA-256 verified) | Apache-2.0 | Crypto + X.509 static libraries. |

## Cross-Compilation (`./build_deps.sh`)

`./build_deps.sh` caches static libraries under `build/deps/lib/`. Every library is pure `arm64` non-PAC — the iPad 6's A10 / T8010 loads no arm64e code:

- **`-arch arm64 -miphoneos-version-min=17.0`**:
  - `libmbedcrypto.a`, `libmbedx509.a`
  - `libapple_auth.a`
- **`-target arm64-apple-ios17.0`** (Unicorn's JIT needs an explicit arm64 target):
  - `libunicorn_arm64.a`: Patched in a temporary build directory to disable `USE_MAP_JIT`, shrink `DEFAULT_CODE_GEN_BUFFER_SIZE_1` to `32 MiB`, allocate `PROT_READ | PROT_WRITE`, and toggle `mprotect(RW <-> RX)` for strict W^X on iOS `arm64`. Verified with `lipo -info` to ensure no `arm64e` slice.
  - `libipa_nac_ios.a`: Compiled from the `iOSStore` `core`, `emu`, `assets`, and `sap` sources.
  - `libipa_fairplay_ios.a`: Compiled from the `iOSStore` `fairplay/*` (including `current/*`) and `core/plist.cpp` sources. It links with the `libipa_nac_ios.a` core objects in `idroid-fairplayd`; its host test suite is iOSStore's `tests/fairplay` (public vectors + synthetic encrypted IPA).

To force a clean rebuild of cached dependencies, remove `build/deps/`.

## Building the `.deb` (`./build.sh`)

```sh
./build.sh
```

What `./build.sh` does:
1. Reads `Version:` from `DEBIAN/control` (single source of truth, passed as `-DIDROID_PKG_VERSION`).
2. Calls `./build_deps.sh` if static libraries are not yet cached.
3. Compiles and ad-hoc signs (`codesign -f -s -`):
   - `idroid-anisetted`, `TweakInject.dylib`, `AuthCompat.dylib`, `idroid-auth-selftest` (with `selftest.entitlements`) as pure `arm64`
   - `idroid-nacd` as pure `arm64` non-PAC (`-target arm64-apple-ios17.0`)
   - `idroid-fairplayd` as pure `arm64` non-PAC (no JIT; offline FairPlay decrypt)
   - `AppleAuthImporter.app` as `arm64` UIKit, installed at `/var/jb/Applications/`
4. Copies static plists from `pkg/var/` and validates them with `plutil -lint`.
5. Packs `out/dev.idroid.ext.appleauth_<Version>_iphoneos-arm64.deb`.

## Deploying to an Android Device (`./deploy.sh`)

```sh
# Build + push + stop iDroid + install via guest dpkg + relaunch app:
ANDROID_SERIAL=<device-serial> ./deploy.sh --build

# Deploy an already-built .deb without rebuilding:
ANDROID_SERIAL=<device-serial> ./deploy.sh

# Install without automatically relaunching dev.idroid.panel:
ANDROID_SERIAL=<device-serial> ./deploy.sh --no-launch
```

`./deploy.sh` pushes the `.deb` to `/data/local/tmp/appleauth.deb`, stops running `dev.idroid.panel` and guest daemons, installs the package offline via `libikernel.so --sileo /var/jb/usr/bin/dpkg --no-triggers -i` (skipping offline `uicache` triggers so the `.wake` FIFO does not block while iDroid is stopped; iDroid re-syncs `/var/jb/Applications/*.app` automatically on boot) into the root of the device selected in the app (`files/pad6/root` for the iPad 6), verifies `dpkg -s dev.idroid.ext.appleauth`, cleans up temporary files, and relaunches `dev.idroid.panel`.

Alternatively, copy the `.deb` into the device and install it through Sileo or `dpkg -i` inside booted iOS, then reboot iDroid.

## Automated Release (GitHub Actions)

Building `.deb` packages and publishing GitHub Releases is automated. This fork hosts no Sileo repository: the workflow that published one is removed, and `scripts/build_sileo_repo.py` and `repo/` are unused leftovers of the original project.

- **`.github/workflows/release.yml`** (single macOS build; runner chosen by a repository variable):
  1. Triggered automatically on pushing a `v*` tag (e.g. `git tag v0.4.4 && git push origin v0.4.4`) or manually via **Actions → Build & Release → Run workflow** (with an optional build-only dry-run mode).
  2. The `build` job runs on `${{ vars.MAC_RUNNER || 'macos-latest' }}`. It verifies the tag matches `Version:` in `DEBIAN/control`, caches compiled `deps/` + `build/deps/`, runs `./build.sh`, verifies every binary is pure `arm64` (no `arm64e` slice), and creates/updates the GitHub Release with the `.deb` asset.

  **Picking a macOS runner when the default is unavailable.** macOS-arm64 hosted runners are sometimes capacity-constrained; a build then fails with `The job was not acquired by Runner of type hosted ...`. The runner label is the repository variable **`MAC_RUNNER`** so it can be changed without editing the workflow:

  ```sh
  # Point the build at an Intel host (separate capacity pool; the arm64 .deb
  # cross-compiles fine there) and re-run:
  gh variable set MAC_RUNNER --repo <owner>/<repo> --body macos-15-intel
  gh workflow run "Build & Release" --repo <owner>/<repo> --ref main -f publish_release=false

  # Intel labels to try, newest to oldest: macos-26-intel, macos-15-intel,
  # macos-13. arm64 labels: macos-latest, macos-15, macos-14. Clear the override
  # to return to the default:
  gh variable delete MAC_RUNNER --repo <owner>/<repo>
  ```

  The runner choice does not affect the produced binaries — the build cross-compiles to `arm64-apple-ios17.0` regardless of host architecture.

Typical release flow:
1. Bump `Version:` in `DEBIAN/control`, commit, and push to `main`.
2. Tag and push: `git tag v<Version> && git push origin v<Version>` (or trigger **Build & Release** manually in GitHub Actions).
