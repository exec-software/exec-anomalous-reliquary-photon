# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.recovery

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text
import photon.recovery

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn done(store: recovery_store)
  check(close_recovery(store) == "", "release store")
end fn

fn lifecycle(base: text)
  let dir = base + "/photon"
  let file = dir + "/session.photon"
  check(recovery_path(file) and recovery_path(dir + "/./settings.lock")
    and recovery_path(dir + "/other/../settings.bin"), "unprotected managed path")
  check(not recovery_path(base + "/session.photon") and not recovery_path(dir + "/manual.photon"), "blocked manual export")
  let first = open_recovery()
  check(first.problem == "" and not first.enabled and first.last == "", "fresh session")
  check(clear_recovery(first) == "" and not directory_exists(dir), "created files before opt-in")
  check(keep_recovery(first, "") != "" and not directory_exists(dir), "accepted empty data")
  check(keep_recovery(first, "first λ") == "" and first.enabled, "enable recovery")
  check(is_private_directory(dir).unwrap_or(false) and is_private_regular_file(file).unwrap_or(false), "private state")
  let other = open_recovery()
  check(other.problem != "" and keep_recovery(other, "second") != "" and clear_recovery(other) != "", "locked store")
  done(other)
  check(keep_recovery(first, "second") == "" and first.last == "second", "refresh recovery")
  check(keep_recovery(first, "second") == "" and read_text(file).unwrap() == "second", "same data")
  done(first)
  check(keep_recovery(first, "closed") != "" and clear_recovery(first) != "", "closed store reused")
  let next = open_recovery()
  check(next.enabled and next.last == "second" and next.problem == "", "reopen recovery")
  check(clear_recovery(next) == "" and not next.enabled and next.last == "" and not exists(file), "clear recovery")
  done(next)
  let disabled = open_recovery()
  check(disabled.problem == "" and not disabled.enabled and not exists(file), "disabled preference lost")
  check(keep_recovery(disabled, "third") == "" and disabled.enabled, "enable again")
  done(disabled)
end fn

fn changed_files(base: text)
  let file = base + "/photon/session.photon"
  let store = open_recovery()
  check(store.last == "third", "fixture lost its last snapshot")
  check(write_bytes_durable(file, to_bytes("outside"), true).unwrap(), "replace companion")
  check(keep_recovery(store, "third") != "", "unchanged desktop masked a replaced file")
  check(keep_recovery(store, "fourth") != "" and store.problem != "", "overwrote changed file")
  check(clear_recovery(store) != "" and read_text(file).unwrap() == "outside", "deleted changed file")
  done(store)

  let changed = open_recovery()
  check(write_bytes_durable(file, to_bytes("edited"), true).unwrap(), "edit companion")
  check(clear_recovery(changed) != "" and read_text(file).unwrap() == "edited", "cleared another copy")
  done(changed)

  # Neither a trailing nor an embedded NUL may reach native text conversion.
  let bytes = to_bytes("bad")
  bytes.push(0 as u8)
  for extra in ["", "suffix"]
    for byte in to_bytes(extra)
      bytes.push(byte)
    end for
    check(write_bytes_durable(file, bytes, true).unwrap(), "write invalid bytes")
    let broken = open_recovery()
    check(broken.problem != "" and broken.last == "" and not broken.enabled, "loaded a NUL byte")
    check(keep_recovery(broken, "replace") != "" and clear_recovery(broken) != "", "accepted damaged data")
    check(read_bytes(file).unwrap().len() == bytes.len(), "changed damaged file")
    done(broken)
  end for
  check(delete(file).unwrap(), "remove fixture")
  let missing = open_recovery()
  check(missing.problem != "" and keep_recovery(missing, "missing") != "" and not exists(file), "replaced missing data")
  done(missing)
end fn

fn damaged_settings(base: text)
  let dir = base + "/settings"
  check(set_environment_variable("XDG_STATE_HOME", dir).unwrap(), "select settings test")
  let store = open_recovery()
  check(keep_recovery(store, "original") == "", "enable with absent parent")
  let settings = dir + "/photon/settings.bin"
  let file = dir + "/photon/session.photon"
  check(write_bytes_durable(settings, to_bytes("bad"), true).unwrap(), "damage settings")
  check(keep_recovery(store, "changed") != "" and read_text(file).unwrap() == "original", "stale settings write")
  done(store)
  let broken = open_recovery()
  check(broken.problem != "" and clear_recovery(broken) != "", "accepted broken settings")
  check(read_text(settings).unwrap() == "bad" and read_text(file).unwrap() == "original", "replaced broken state")
  done(broken)
end fn

fn fallback(base: text)
  let home = base + "/home"
  check(set_environment_variable("HOME", home).unwrap(), "select private home")
  check(set_environment_variable("XDG_STATE_HOME", "relative").unwrap(), "set relative path")
  let store = open_recovery()
  check(keep_recovery(store, "relative") == "", "HOME fallback")
  done(store)
  check(unset_environment_variable("XDG_STATE_HOME").unwrap(), "unset state directory")
  let loaded = open_recovery()
  check(loaded.last == "relative" and loaded.directory == home + "/.local/state/photon", "wrong fallback")
  check(clear_recovery(loaded) == "", "disable fallback")
  let file = loaded.directory + "/session.photon"
  check(write_bytes_durable(file, to_bytes("unexpected"), false).unwrap(), "create unknown companion")
  check(keep_recovery(loaded, "new") != "" and read_text(file).unwrap() == "unexpected", "overwrote a new file")
  done(loaded)
  let orphan = open_recovery()
  check(orphan.problem != "" and clear_recovery(orphan) != "" and exists(file), "deleted orphaned bytes")
  done(orphan)
end fn

fn main() -> i32
  let base = get_environment_variable("XDG_STATE_HOME").unwrap_or("")
  check(is_absolute(base) and is_private_directory(base).unwrap_or(false), "requires a private XDG_STATE_HOME")
  let listing = open_listing(base).unwrap()
  check(listing.count == 0 and close_listing(listing), "requires a fresh empty directory")
  lifecycle(base)
  changed_files(base)
  damaged_settings(base)
  fallback(base)
  writeln("Photon recovery storage passed")
  return 0
end fn
