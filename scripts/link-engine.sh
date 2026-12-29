#!/bin/bash
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
# Djinn has already compiled the engine to loose NIL. Preserve the generated
# C entry and let the Linux adapter select its role before entering Ny.
set -euo pipefail
source scripts/environment.sh
dir=$(mktemp -d "$engine_dir/.link.XXXXXXXX")
trap 'rm -rf -- "$dir"' EXIT
"$NIL_SDK/nilassembler" -o "$dir/engine.o" "$engine_dir/engine.nil"
objcopy --redefine-sym main=ny_entry "$dir/engine.o"
rustc --edition 2021 --crate-type staticlib -C panic=abort -C opt-level=2 -D warnings \
  --remap-path-prefix "${root}=photon" code/linux/host.rs -o "$dir/libhost.a"
# nillinker accepts relocatable host objects. Pull only the archive members
# referenced by the Linux entry and let nillinker choose the NIL runtime.
ld -r -u main -o "$dir/host.o" "$dir/libhost.a"
"$NIL_SDK/nillinker" -o "$dir/engine" "$dir/engine.o" "$dir/host.o"
strip --strip-debug "$dir/engine"
mv -T "$dir/engine" "$engine_dir/engine.native"
