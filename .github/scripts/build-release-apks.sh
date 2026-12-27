#!/usr/bin/env bash
# Build the signed release APKs, one per ABI, as transportia-<abi>.apk in the
# current directory. Passes $CONTACT_EMAIL on to the app.
#
# versionCode = 10000 + run number * 10 + ABI digit. The ABI is the last
# digit so that every APK of a later run outranks every APK of an earlier
# one: F-Droid tells stable from nightly by a single versionCode per app. The
# 10000 keeps it above the 1001-2999 range nightlies used before. Phones
# refuse an update with a lower code, so it must never go down.
# Usage: build-release-apks.sh <version name> <run number>
set -euo pipefail

version_name=$1
run_number=$2

aapt2=$(find "$ANDROID_HOME/build-tools" -name aapt2 | sort -V | tail -1)

# <abi> <Flutter platform> <ABI digit, which is also Flutter's own ABI number>
build() {
  local abi=$1 platform=$2 digit=$3
  local code=$((10000 + run_number * 10 + digit))
  local apk=transportia-$abi.apk

  # --split-per-abi adds 1000 * the ABI number to --build-number.
  flutter build apk --release --split-per-abi \
    --target-platform "$platform" \
    --build-name "$version_name" \
    --build-number "$((code - digit * 1000))" \
    --split-debug-info=build/symbols \
    --dart-define=CONTACT_EMAIL="${CONTACT_EMAIL:-}"
  cp "build/app/outputs/flutter-apk/app-$abi-release.apk" "$apk"

  # Flutter's offset is not a documented promise, so check what came out.
  local badging
  badging=$("$aapt2" dump badging "$apk")
  if [[ "$badging" != *"versionCode='$code' versionName='$version_name'"* ]]; then
    echo "::error::$apk is not $version_name ($code): ${badging%%$'\n'*}" >&2
    exit 1
  fi
  echo "$apk: $version_name ($code)"
}

build armeabi-v7a android-arm 1
build arm64-v8a android-arm64 2
