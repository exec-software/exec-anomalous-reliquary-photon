#!/bin/sh
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
set -eu
root=$(dirname "$(readlink -f "$0")")
case ${1:-} in
  -h|--help) echo 'Usage: photon [--confirm] [ADDRESS]'; exit ;;
  --version) cat "$root/version"; exit ;;
esac
if [ "$#" -gt 2 ] || { [ "$#" -eq 2 ] && [ "$1" != --confirm ]; }; then echo 'Pass one address or a quoted search phrase.' >&2; exit 2; fi
export GTK_THEME=${GTK_THEME:-Adwaita:dark}
exec "$root/lib/photon" "$root/lib/libnilwebview.so" "$root/share/photon.nildata" "$root/share/field.html" "$@"
