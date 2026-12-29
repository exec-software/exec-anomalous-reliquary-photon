#!/bin/bash
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
source scripts/environment.sh

build_photon() {
  require_sdk
  local module
  for module in "$DIMENSION_DIR/code/anomalous.application/open.ny" "$DIMENSION_DIR/code/anomalous.html/open.ny" \
      "$NILWEB_SRC/nilweb/template/render.matrix" "$NILWEBVIEW_SRC/nilwebview/browser.matrix" \
      "$NILWEBVIEW_SRC/nilwebview/profile.matrix" "$NILWEBVIEW_SRC/nilwebview/download.matrix" \
      "$NILWEBVIEW_SRC/nilwebview/links.matrix"; do
    [[ -f $module ]] || fail "Missing $module. Run ./photon deps or supply the source directories."
  done
  mkdir -p "$out"
  local stage
  build_inputs
  stage=$(mktemp -d "$void/.imports.XXXXXXXX")
  if ! "$DIMENSION_DIR/dimension" stage "$stage/checked" anomalous.html.profile anomalous.application anomalous.desk anomalous.settings; then
    rm -rf -- "$stage"
    fail "Dimension could not stage the browser imports."
  fi
  cp -R "$NILWEB_SRC/nilweb" "$NILWEBVIEW_SRC/nilwebview" "$stage/checked/"
  if diff -qr "$stage/checked" "$void/imports" >/dev/null 2>&1; then
    if [[ $1 = test ]] && current_build; then
      rm -rf -- "$stage"
      return
    fi
  else
    if [[ -e $void/imports ]]; then mv -T "$void/imports" "$stage/old"; fi
    mv -T "$stage/checked" "$void/imports"
  fi
  rm -rf -- "$stage"
  rm -f "$out/inputs"
  if ! "$NIL_SDK/nilbuild" build --project nil.project.nildata --sdk "$NIL_SDK" \
      --target all --no-bundle >"$out/compile.log" 2>&1; then
    cat "$out/compile.log" >&2
    exit 1
  fi
  [[ -s $out/photon.nil && -x $out/photon.native ]] || fail "Missing build output."
  printf '%s\n' "$stamp" > "$out/inputs"
  echo "Built Photon for the NIL VM and native Linux." >&2
}
# Each execution route starts without a recovery store. Never touch a
# developer's normal profile, even if a test stops partway through.
run_check() (
  if [[ $suite = recovery || $suite = profiles || $suite = bookmarks ]]; then
    local profile
    profile=$(mktemp -d "$void/.profile.XXXXXXXX")
    trap 'rm -rf -- "$profile"' EXIT
    export HOME=$profile XDG_STATE_HOME=$profile/state XDG_DATA_HOME=$profile/data
    mkdir -m 700 "$XDG_STATE_HOME" "$XDG_DATA_HOME"
  fi
  "$@"
)
check_photon() {
  python3 -B tests/sdk.py
  build_photon test
  local suite
  "$DIMENSION_DIR/dimension" reactor "$root/code/photon.nildata"
  for suite in model application workspaces archive composition recovery profiles bookmarks downloads closed links; do
    local args=()
    if [[ $suite = application ]]; then args=(code/photon.nildata); fi
    "$NIL_SDK/nilcompiler" -q --no-bundle --sdk-path "$NIL_SDK/nilstd" -I code -I "$void/imports" \
        -o "$out/$suite.nil" "tests/$suite.ny"
    run_check "$NIL_SDK/nilinterpreter" --no-ai --strict-bounds "$out/$suite.nil" -- "${args[@]}"
    "$NIL_SDK/nilassembler" -o "$out/$suite.o" "$out/$suite.nil"
    "$NIL_SDK/nillinker" -o "$out/$suite.native" "$out/$suite.o"
    run_check "$out/$suite.native" "${args[@]}"
  done
}
case ${1:-} in
  build) build_photon build ;;
  test) check_photon ;;
  *) fail "Use Djinn build or test." ;;
esac
