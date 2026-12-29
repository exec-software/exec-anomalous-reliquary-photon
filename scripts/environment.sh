# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
# Sourced from the Photon project root by the launcher and Djinn recipes.
root=$PWD
void=$root/.execute/djinn-void
out=$void/build
deps=$void/deps
runtime_sdk=$root/.execute/djinn-runtime/nil-sdk
if [[ -x $runtime_sdk/nilbuild && ! -L $runtime_sdk ]]; then
  export NIL_SDK=${NIL_SDK:-"$runtime_sdk"}
else
  export NIL_SDK=${NIL_SDK:-"$runtime_sdk/bin"}
fi
export DIMENSION_DIR=${DIMENSION_DIR:-"$deps/dimension"}
export NILWEB_SRC=${NILWEB_SRC:-"$deps/web/src"}
webview_revision=$(cat "$(dirname "${BASH_SOURCE[0]}")/webview.rev")
export NILWEBVIEW_SRC=${NILWEBVIEW_SRC:-"$deps/webview-$webview_revision/src"}
export NILWEBVIEW_PROVIDER=${NILWEBVIEW_PROVIDER:-"$deps/provider-$webview_revision/native/libnilwebview.so"}
fail() { echo "Photon — $*" >&2; exit 1; }

require_sdk() {
  [[ -x $NIL_SDK/nilbuild && -x $NIL_SDK/nilinterpreter && -d $NIL_SDK/nilstd ]] ||
    fail "Run ./photon sdk or set NIL_SDK to a flat NIL SDK. See readme.md."
}
require_provider() {
  [[ $NILWEBVIEW_PROVIDER = /* && -s $NILWEBVIEW_PROVIDER ]] ||
    fail "Run ./photon deps or set NILWEBVIEW_PROVIDER to an absolute provider path."
}
# Check the ELF payloads before either package format publishes files.
# Look for both the configured paths and their resolved SDK generations.
check_package_paths() {
  local dir resolved binary
  local -a prefixes=() roots=("$root" "$NIL_SDK" "$DIMENSION_DIR" "$NILWEB_SRC" "$NILWEBVIEW_SRC")
  # WebView's Matrix book is under src/. The C++ provider lives in native/.
  local webview="${NILWEBVIEW_SRC%/}"
  if [[ -d ${webview%/*}/native ]]; then roots+=("${webview%/*}/native"); fi
  # A symlink to just the Matrix source can have a different sibling.
  if [[ -L $webview && -d $webview/../native ]]; then roots+=("$webview/../native"); fi
  for dir in "${roots[@]}"; do
    resolved=$(realpath -e -- "$dir") || fail "Cannot resolve build directory $dir."
    if [[ $dir = /* && $dir != / ]]; then prefixes+=(-e "${dir%/}/"); fi
    if [[ $resolved != / && $resolved != "$dir" ]]; then prefixes+=(-e "$resolved/"); fi
  done
  for binary in "$@"; do
    if LC_ALL=C grep -aFq "${prefixes[@]}" -- "$binary"; then
      fail "$(basename "$binary") contains a local build path. Refresh the SDK or rebuild the provider before packaging."
    elif [[ $? != 1 ]]; then
      fail "Cannot check build paths in $binary."
    fi
  done
}
# Source launches may reuse the artifacts from a successful Djinn recipe.
build_inputs() {
  stamp=$({
    sha256sum photon scripts/*.sh scripts/webview.rev code/linux/channel.rs djinn.photon.nildata nil.project.nildata "$NIL_SDK/manifest.json" "$DIMENSION_DIR/dimension"
    find code "$DIMENSION_DIR/code" "$NILWEB_SRC/nilweb" "$NILWEBVIEW_SRC/nilwebview" \
      -type f \( -name '*.ny' -o -name '*.matrix' -o -name '*.nildata' \) -print0 |
      LC_ALL=C sort -z | xargs -0 sha256sum
  } | sha256sum)
}
current_build() {
  [[ -x $out/photon.native && -s $out/photon.nil && -d $void/imports &&
     -f $out/inputs && $(<"$out/inputs") = "$stamp" ]]
}

# The local engine has no WebView, Dimension or browser asset inputs.
engine_dir=$void/engine
engine_inputs() {
  engine_stamp=$(sha256sum code/engine.ny code/photon/engine/*.ny code/linux/*.rs scripts/link-engine.sh nil.engine.nildata \
    djinn.photon.nildata scripts/{environment,build}.sh "$NIL_SDK/manifest.json" | sha256sum)
}
current_engine() {
  [[ -x $engine_dir/engine.native && -s $engine_dir/engine.nil && -f $engine_dir/inputs &&
     $(<"$engine_dir/inputs") = "$engine_stamp" ]]
}
