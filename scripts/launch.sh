#!/bin/sh
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -eu
root=$(dirname "$(readlink -f "$0")")
case ${1:-} in
  render|preview) exec "$root/lib/engine" "$@" ;;
  -h|--help) echo 'Usage: photon [--profile NAME | --temporary] [--confirm] [ADDRESS] | panel [--scripts] FILE | loopback URL | render|preview [--scripts] [--width N] FILE'; exit ;;
  --version) cat "$root/version"; exit ;;
esac
export GTK_THEME=${GTK_THEME:-Adwaita:dark}
if [ "${1:-}" = panel ] || [ "${1:-}" = loopback ]; then
  route=--panels
  if [ "$1" = loopback ]; then route=--loopback-panels; fi
  shift
  exec "$root/lib/engine" "$route" "$root/lib/photon" "$root/lib/libnilwebview.so" \
    "$root/share/photon.nildata" "$root/share/field.html" "$@"
fi
exec "$root/lib/photon" "$root/lib/libnilwebview.so" "$root/share/photon.nildata" "$root/share/field.html" "$@"
