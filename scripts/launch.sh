#!/bin/sh
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -eu
root=$(dirname "$(readlink -f "$0")")
case ${1:-} in
  render|preview) exec "$root/lib/engine" "$@" ;;
  -h|--help) echo 'Usage: photon [--profile NAME | --temporary] [--confirm] [ADDRESS] | render|preview [--scripts] [--width N] FILE'; exit ;;
  --version) cat "$root/version"; exit ;;
esac
export GTK_THEME=${GTK_THEME:-Adwaita:dark}
exec "$root/lib/photon" "$root/lib/libnilwebview.so" "$root/share/photon.nildata" "$root/share/field.html" "$@"
