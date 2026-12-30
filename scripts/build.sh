#!/bin/bash
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
source scripts/environment.sh

build_engine() {
  require_sdk
  engine_inputs
  if [[ $1 = test ]] && current_engine; then return; fi
  mkdir -p "$engine_dir"
  rm -f "$engine_dir/inputs"
  if ! "$NIL_SDK/nilbuild" build --project nil.engine.nildata --sdk "$NIL_SDK" \
      --target vm --no-bundle >"$engine_dir/compile.log" 2>&1; then
    cat "$engine_dir/compile.log" >&2
    exit 1
  fi
  bash scripts/link-engine.sh >>"$engine_dir/compile.log" 2>&1 || { cat "$engine_dir/compile.log" >&2; exit 1; }
  [[ -x $engine_dir/engine.native && -s $engine_dir/engine.nil ]] || fail "Missing page engine."
  printf '%s\n' "$engine_stamp" > "$engine_dir/inputs"
  echo "Built the Photon page engine for the NIL VM and native Linux." >&2
}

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
      --target vm --no-bundle >"$out/compile.log" 2>&1; then
    cat "$out/compile.log" >&2
    exit 1
  fi
  # The constructor makes only the opt-in panel transport private before
  # GTK can start children. Normal browser launches keep their standard I/O.
  (
    set -e
    local dir
    dir=$(mktemp -d "$out/.link.XXXXXXXX")
    trap 'rm -rf -- "$dir"' EXIT
    "$NIL_SDK/nilassembler" -o "$dir/app.o" "$out/photon.nil"
    rustc --edition 2021 --emit=obj -C panic=abort -O -D warnings code/linux/channel.rs -o "$dir/channel.o"
    "$NIL_SDK/nillinker" -o "$dir/photon" "$dir/app.o" "$dir/channel.o"
    mv -T "$dir/photon" "$out/photon.native"
  ) >>"$out/compile.log" 2>&1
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
  "$DIMENSION_DIR/dimension" reactor "$root/code/photon.nildata"
  check_suites "$out" model application workspaces archive composition recovery profiles bookmarks downloads closed links
}
check_suites() {
  local output=$1 suite
  shift
  local includes=(-I code)
  if [[ $output = "$out" ]]; then includes+=(-I "$void/imports"); fi
  for suite in "$@"; do
    local args=()
    if [[ $suite = application ]]; then args=(code/photon.nildata); fi
    "$NIL_SDK/nilcompiler" -q --no-bundle --sdk-path "$NIL_SDK/nilstd" "${includes[@]}" \
        -o "$output/$suite.nil" "tests/$suite.ny"
    run_check "$NIL_SDK/nilinterpreter" --no-ai --strict-bounds "$output/$suite.nil" -- "${args[@]}"
    "$NIL_SDK/nilassembler" -o "$output/$suite.o" "$output/$suite.nil"
    "$NIL_SDK/nillinker" -o "$output/$suite.native" "$output/$suite.o"
    run_check "$output/$suite.native" "${args[@]}"
  done
}
case ${1:-} in
  build)
    build_engine build
    if [[ ${PHOTON_BUILD_SCOPE:-all} != engine ]]; then build_photon build; fi ;;
  test)
    build_engine test
    check_suites "$engine_dir" engine_dom engine_html engine_js engine_events engine_propagation engine_conditions engine_classes engine_css engine_page engine_frame engine_links engine_document
    rustc --edition 2021 -D warnings --test code/linux/host.rs -o "$engine_dir/host.test"
    "$engine_dir/host.test"
    python3 -B tests/engine.py
    python3 -B tests/event_broker.py
    if [[ ${PHOTON_BUILD_SCOPE:-all} != engine ]]; then check_photon; fi ;;
  *) fail "Use Djinn build or test." ;;
esac
