6 AGENTS.md

`dev.idroid.ext.appleauth` is an out-of-tree rootless Sileo `.deb` package for **iDroid/xrDroid** (`iPadOS 17.7.12` / `21H472`, `iPad7,5` — iPad 6th generation, A10 / T8010, board J71bAP — on arm64 Android) providing standalone Apple Account, iCloud (with 2FA & on-device Absinthe/NAC), and App Store compatibility without SEP, `fairplayd.H2`, or a tethered Mac. The A10 runs no arm64e code, so the whole package is built pure `arm64`.

## Non-Negotiable Invariants

1. **Out-of-tree & clean-room hygiene**: Keep this repo strictly independent of `tiann/iDroid`. Never commit Apple binaries or bundle them into the `.deb` (`AppleAccount_26A434` is extracted on demand on device and SHA-256 verified).
2. **Zero PII in logs**: Never log Apple Account emails, passwords, raw cookies, auth tokens, or FairPlay keys/credentials in `anisetted.log`, `nacd.log`, `auth-compat.log`, or `fairplayd.log`.
3. **Pure arm64 (A10 / iPadOS 17)**: Every binary is plain `arm64` non-PAC — the iPad 6's A10 loads no arm64e image into its arm64 system processes, so an arm64e dylib cannot inject and an arm64e executable will not run.
   - `idroid-nacd`, `idroid-fairplayd`, `libunicorn_arm64.a`, `libipa_nac_ios.a`, and `libipa_fairplay_ios.a` are compiled `-target arm64-apple-ios17.0` with Unicorn strict W^X `mprotect` patches (Unicorn verified by `lipo` to carry no arm64e slice).
   - `idroid-anisetted`, `TweakInject.dylib`, `AuthCompat.dylib`, `idroid-auth-selftest`, `AppleAuthImporter.app`, MbedTLS, and `apple-auth` are built `-arch arm64 -miphoneos-version-min=17.0`.
   - The synthetic **Mac** identity the NAC/anisette daemons present to Apple (macOS 27.0.1 `26A434` AppleAccount, `Mac14,2`) is independent of the guest device and is unchanged by this target.
4. **No hook re-entrancy**: `AuthCompat.dylib` must communicate with `127.0.0.1:6969` (`idroid-anisetted`), `127.0.0.1:19836` (`idroid-nacd`), and `127.0.0.1:6968` (`idroid-fairplayd`) over plain POSIX sockets, never `NSURLSession`.
5. **Version single source of truth**: Bump versions only in `DEBIAN/control` (`build.sh` reads it and injects `IDROID_PKG_VERSION`).
6. **Third-party edits**: `deps/`, `build/`, and `out/` are git-ignored. Persist any third-party changes in `patches/` or `build_deps.sh` rather than editing `deps/` in place.

## Quick Source Map

| Path | Role |
| --- | --- |
| `src/auth_compat.mm` (~5.6k LOC) | ObjC hooks for AuthKit, AppleAccount, Keychain/CDP, MobileActivation, Storefront, AMS, Mescal, KBSYNC, purchase, download, and `installd` verification of freshly decrypted Mach-O binaries. |
| `src/idroid_anisetted.mm` (~1.5k LOC) | Local HTTP daemon (`:6969`) for GSA Anisette, Store AMD, per-DSID MD, KBSYNC, SAP-200 (`apple-auth` + MbedTLS). |
| `src/idroid_nacd.mm` (~1.5k LOC) | Standalone on-device Absinthe/NAC daemon (`:19836`, pure `arm64`, Unicorn W^X + `iOSStore`). |
| `src/idroid_fairplayd.mm` | Offline FairPlay IPA decrypt daemon (`:6968`, pure `arm64`): user-imported `.fpauth`/iPhone credential, iOSStore `fairplay` engine, SINF injection, local asset serving & decrypted SHA-256 registry. |
| `src/idroid_importer.m` | Standalone UIKit **iAuth** app (`/var/jb/Applications/AppleAuthImporter.app`): in-process local file browser → `idroid-fairplayd` import, status, erase. |
| `src/tweak_inject.mm` (~300 LOC) | Rootless tweak loader (`AuthCompat.plist` filter; hands over to ElleKit's injector when installed) + `DYLD_INTERPOSE` (Keychain `akpu->cku`, FairPlay Mach/XPC short-circuit). |
| `src/selftest.m` (~70 LOC) | On-device smoke test for `:6969` endpoints, `:6968` status, & `AKAnisetteProvisioningController`. |
| `pkg/var/jb/...` | LaunchDaemon plists (`anisetted`, `nacd`, `fairplayd`), `AuthCompat.plist` allowlist, and the `AppleAuthImporter.app` bundle (`Info.plist`, icons, PkgInfo). |
| `tools/` | `macos_nac_relay.m` (Mac loopback NAC fallback) and `nac_arm64_proto.cpp` (host ARM64 NAC prototype CLI). |
| `.github/workflows/release.yml` | GitHub Actions build and GitHub Release. No Sileo repository is hosted: `scripts/build_sileo_repo.py`, `scripts/build_site.py`, `repo/` and `site/` are unused. |
| `DEBIAN/preinst`, `DEBIAN/postrm` | Divert ElleKit's `TweakInject.dylib` on install and restore it on removal. |
| `DEBIAN/control`, `build.sh`, `build_deps.sh`, `fetch_deps.sh`, `deploy.sh` | Packaging metadata, dependency fetching/patching, cross-build, and adb deploy scripts. |

## Common Commands

```sh
./build.sh                                          # Fetch deps (if needed), compile, lint plists, pack .deb
ANDROID_SERIAL=<serial> ./deploy.sh --build         # Build & install onto connected iDroid Android device
plutil -lint pkg/var/jb/Library/LaunchDaemons/*.plist pkg/var/jb/usr/lib/TweakInject/AuthCompat.plist
```

## Progressive Disclosure — Read Only What Your Task Needs

Load the relevant document from `docs/` before making changes in that area:

- **Architecture, installed paths, directory layout, third-party licenses** → `docs/architecture.md`
- **How AuthKit / iCloud / Sign-Out / NAC / FairPlay / App Store `dt:1` & purchase hooks work, verified status & known boundaries** → `docs/compatibility.md`
- **Local HTTP daemon APIs (`:6969`, `:19836`, `:6968`), runtime state files, config overrides, logs, selftest, macOS NAC relay** → `docs/daemons-and-runtime.md`
- **Toolchain prerequisites, pinned dep SHAs, Unicorn W^X patches, pure `arm64` build & deploy details** → `docs/building-and-deploying.md`
