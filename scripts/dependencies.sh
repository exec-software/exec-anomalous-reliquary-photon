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
    if [ "$(git -C "$destination" rev-parse HEAD)" != "$revision" ] ||
       [ -n "$(git -C "$destination" status --porcelain)" ]; then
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

checkout exec-anomalous-dimension 32bcf11d15bbea85a01c233796e8d7ec8d07c541 dimension
checkout exec-nilf-web 9ffbf69543d59bf0b971b81dfb38d1281e7acb64 web
checkout exec-nilf-webview 53f0ffa6c2d9b5b9d8ad381567ec138ba9dd2bba webview
cmake -S "$deps/webview" -B "$deps/provider" -DCMAKE_SKIP_RPATH=ON -DBUILD_TESTING=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$deps/provider" --target nilwebview --parallel "${JOBS:-2}"
test -s "$deps/provider/native/libnilwebview.so"
