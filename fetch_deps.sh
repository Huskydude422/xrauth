#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Fetch and verify pinned third-party dependency sources under deps/:
#   - apple-auth/apple-auth (v0.1.3, MIT) + patches/apple-auth-per-dsid.patch
#   - WindySha/iOSStore (MIT; core/emu/assets/sap/fairplay subset) + patches/iosstore-ios17-strtod.patch
#   - unicorn-engine/unicorn (v2.1.1, GPL-2.0-or-later)
#   - Mbed-TLS/mbedtls (v3.6.2, Apache-2.0)
set -eu

DIR="$(cd "$(dirname "$0")" && pwd)"
DEPS="$DIR/deps"
mkdir -p "$DEPS"

APPLE_AUTH_URL="https://github.com/apple-auth/apple-auth.git"
APPLE_AUTH_SHA="98c862f7bebc8283a9b87f1578e703f0765dc81d"

IOSSTORE_URL="https://github.com/WindySha/iOSStore.git"
IOSSTORE_SHA="9883225cbacb7af257477d009eaa2ef1dda2abba"

UNICORN_URL="https://github.com/unicorn-engine/unicorn.git"
UNICORN_SHA="d568885d64c89db5b9a722f0c1bef05aa92f84ca"

MBEDTLS_VER="3.6.2"
MBEDTLS_URL="https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-${MBEDTLS_VER}/mbedtls-${MBEDTLS_VER}.tar.bz2"
MBEDTLS_SHA256="8b54fb9bcf4d5a7078028e0520acddefb7900b3e66fec7f7175bb5b7d85ccdca"

fetch_git_sha() {
  dst="$1"
  url="$2"
  sha="$3"
  label="$4"
  if [ -d "$dst/.git" ] && [ "$(git -C "$dst" rev-parse HEAD 2>/dev/null || true)" = "$sha" ]; then
    echo "==> $label already at $(echo "$sha" | cut -c1-12)"
    return 0
  fi
  echo "==> Fetching $label ($sha)..."
  rm -rf "$dst"
  mkdir -p "$dst"
  git -C "$dst" init -q
  git -C "$dst" remote add origin "$url"
  git -C "$dst" fetch -q --depth 1 origin "$sha"
  git -C "$dst" checkout -q FETCH_HEAD
}

apply_patch() {
  dst="$1"
  patch="$DIR/patches/$2"
  if git -C "$dst" apply --reverse --check "$patch" 2>/dev/null; then
    echo "==> $2 already applied"
  else
    echo "==> Applying patches/$2..."
    git -C "$dst" apply --check "$patch"
    git -C "$dst" apply "$patch"
  fi
}

fetch_git_sha "$DEPS/apple-auth" "$APPLE_AUTH_URL" "$APPLE_AUTH_SHA" "apple-auth"
apply_patch "$DEPS/apple-auth" "apple-auth-per-dsid.patch"

fetch_git_sha "$DEPS/iOSStore" "$IOSSTORE_URL" "$IOSSTORE_SHA" "iOSStore"
apply_patch "$DEPS/iOSStore" "iosstore-ios17-strtod.patch"
fetch_git_sha "$DEPS/unicorn-2.1.1" "$UNICORN_URL" "$UNICORN_SHA" "unicorn-2.1.1"

MBED_DIR="$DEPS/mbedtls-${MBEDTLS_VER}"
MBED_TAR="$DEPS/mbedtls-${MBEDTLS_VER}.tar.bz2"
if [ ! -d "$MBED_DIR/library" ]; then
  if [ ! -f "$MBED_TAR" ]; then
    echo "==> Downloading mbedtls-${MBEDTLS_VER}.tar.bz2..."
    curl -fsSL -o "$MBED_TAR.tmp" "$MBEDTLS_URL"
    mv "$MBED_TAR.tmp" "$MBED_TAR"
  fi
  got_sha="$(shasum -a 256 "$MBED_TAR" | awk '{print $1}')"
  if [ "$got_sha" != "$MBEDTLS_SHA256" ]; then
    echo "error: mbedtls-${MBEDTLS_VER}.tar.bz2 SHA-256 mismatch: got $got_sha, want $MBEDTLS_SHA256" >&2
    rm -f "$MBED_TAR"
    exit 1
  fi
  echo "==> Extracting mbedtls-${MBEDTLS_VER}..."
  rm -rf "$MBED_DIR"
  tar -xjf "$MBED_TAR" -C "$DEPS"
else
  echo "==> mbedtls-${MBEDTLS_VER} already extracted"
fi

echo "==> All third-party dependencies ready under $DEPS"
