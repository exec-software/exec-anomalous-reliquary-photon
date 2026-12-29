#!/bin/sh
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -eu
cd "$(dirname "$0")/.."
deps=$PWD/.execute/djinn-void/deps
mkdir -p "$deps"
pending=
trap 'if [ -n "$pending" ]; then rm -rf -- "$pending"; fi' EXIT

checkout() {
  name=$1
  revision=$2
  destination=$deps/$3
  if [ -e "$destination" ]; then
    head=$(git -C "$destination" rev-parse HEAD)
    changes=$(git -C "$destination" status --porcelain --ignore-submodules=none)
    if [ "$head" != "$revision" ] || [ -n "$changes" ]; then
      echo "Expected a clean $name at $revision. Move $destination aside before retrying." >&2
      exit 1
    fi
    return
  fi
  pending=$(mktemp -d "$deps/.fetch.XXXXXXXX")
  git -C "$pending" init -q
  git -C "$pending" remote add origin "https://github.com/exec-software/$name.git"
  git -C "$pending" fetch -q --depth 1 origin "$revision"
  git -C "$pending" checkout -q --detach "$revision"
  mv -T "$pending" "$destination"
  pending=
}

valid_sdk() {
  [ -x "$1/nilbuild" ] && [ -x "$1/nilinterpreter" ] && [ -d "$1/nilstd" ] &&
    jq -e --arg revision "${2:-$revision}" '.source.revision == $revision and
      .source.worktree_dirty == false and .build.llvm == "ON"' "$1/manifest.json" >/dev/null
}

if [ "${1:-deps}" = sdk ]; then
  # The parent revision owns the exact unit list. Keep the SDK separate
  # from Web and WebView so a supplied flat SDK needs no source checkout.
  revision=dfe247bdf0af07c98c0f9a824b09b695aae8d98a
  runtime=$PWD/.execute/djinn-runtime
  home=$runtime/nil-sdk
  sdk=$home/bin
  store=$home/.nil-sdk.store
  # Djinn scans links at the runtime root. Move only our previous managed
  # publication, keeping the link and its sibling store together.
  if [ -L "$home" ]; then
    link=$(readlink "$home")
    if ! printf '%s\n' "$link" | grep -Eq '^\.nil-sdk\.store/versions/[0-9a-f]{64}$' ||
       [ "$(readlink -f "$home")" != "$runtime/$link" ] ||
       { ! valid_sdk "$home" && ! valid_sdk "$home" 08d7349d0a4d47c2295b1cfe5ff746521b660500 &&
         ! valid_sdk "$home" 9deb08819a5c110c0a2e342130a7b4b9ae28e3d5 &&
         ! valid_sdk "$home" 48df389d897ee9e1b37909c7af1898496d860786 &&
         ! valid_sdk "$home" 90ecc754f80c968d79467a7621bfd86791c39acc &&
         ! valid_sdk "$home" 76668871ca2a4da85434397f6640cb777ea52cdb; }; then
      echo "Unmanaged SDK link at $home. Move it aside and use NIL_SDK for an external SDK." >&2
      exit 1
    fi
    upgrade=$(mktemp -d "$runtime/.sdk-upgrade.XXXXXXXX")
    mv -T "$home" "$upgrade/bin"
    if ! mv -T "$runtime/.nil-sdk.store" "$upgrade/.nil-sdk.store" ||
       ! mv -T "$upgrade" "$home"; then
      if [ -d "$upgrade/.nil-sdk.store" ]; then mv -T "$upgrade/.nil-sdk.store" "$runtime/.nil-sdk.store"; fi
      mv -T "$upgrade/bin" "$home"
      rmdir "$upgrade"
      exit 1
    fi
    echo "Moved the existing Photon development SDK to $sdk"
    if [ "${NIL_RUN_TESTS:-OFF}" = OFF ] && valid_sdk "$sdk"; then exit 0; fi
  fi
  if [ -e "$home" ] && { [ ! -d "$home" ] || [ -e "$home/nilbuild" ] || [ -L "$store" ]; }; then
    echo "An unmanaged SDK exists at $home. Move it aside to build a managed SDK." >&2
    exit 1
  fi
  if [ -e "$sdk" ] || [ -L "$sdk" ]; then
    if [ ! -L "$sdk" ] || [ "$(dirname "$(readlink -f "$sdk")")" != "$store/versions" ]; then
      echo "An unmanaged SDK exists at $sdk. Move it aside to build a managed SDK." >&2
      exit 1
    fi
  fi
  # A new pin must not replace a previous checkout or its local changes.
  checkout exec-nilf "$revision" "nilf-$revision"
  cd "$deps/nilf-$revision"
  git submodule update --init --recursive --checkout --jobs "${JOBS:-4}"
  expected=$(jq -er 'to_entries | sort_by(.key)[] | "\(.value.commit) \(.key)"' nilf.units.json)
  mounted=$(git submodule foreach --quiet 'printf "%s %s\n" "$(git rev-parse HEAD)" "$sm_path"')
  if [ "$expected" != "$(printf '%s\n' "$mounted" | LC_ALL=C sort -k2)" ]; then
    echo "Mounted NIL source units differ from nilf.units.json." >&2
    exit 1
  fi
  echo "Verified $(jq length nilf.units.json) NIL units at $revision."
  NIL_SDK_DIR="$sdk" NIL_SDK_STORE_DIR="$store" NIL_BUILD_DIR="$PWD/build" \
    NIL_ENABLE_LLVM=ON NIL_ALLOW_DIRTY_SOURCE=OFF NIL_RUN_TESTS="${NIL_RUN_TESTS:-OFF}" \
    CMAKE_BUILD_PARALLEL_LEVEL="${CMAKE_BUILD_PARALLEL_LEVEL:-4}" ./scripts/build-sdk.sh
  valid_sdk "$sdk"
  echo "Built the Photon development SDK at $sdk"
  exit 0
fi

checkout exec-anomalous-dimension bb1a2f8d15c9bbda7a505a8f590de4335dbd1c49 dimension
checkout exec-nilf-web ce0c89ba06169b061e9d910c97d866f34ee772fe web
# Each WebView revision owns its matching CMake cache and provider.
# Upgrading never relocates an older checkout or rebuilds it in place.
webview_revision=$(cat scripts/webview.rev)
checkout exec-nilf-webview "$webview_revision" "webview-$webview_revision"
cmake -S "$deps/webview-$webview_revision" -B "$deps/provider-$webview_revision" -DCMAKE_SKIP_RPATH=ON -DBUILD_TESTING=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$deps/provider-$webview_revision" --target nilwebview --parallel "${JOBS:-2}"
test -s "$deps/provider-$webview_revision/native/libnilwebview.so"
