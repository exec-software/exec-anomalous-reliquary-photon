# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.profiles

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text
import photon.profiles
import photon.recovery

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn directory(path: text)
  check(create_private_directory(path).unwrap_or(false), "create private directory")
end fn

fn stored(path: text, contents: text)
  check(write_bytes_durable(path, to_bytes(contents), false).unwrap_or(false), "write fixture")
end fn

fn names_and_paths(base: text)
  let root = base + "/org.anomalous.photon/profiles"
  for name in ["9", "A b", "Work-1_2", "12345678901234567890123456789012"]
    check(valid_profile_name(name), "rejected valid name")
  end for
  for name in ["", ".", "..", "bad/name", "/other", "../test", "b\\a", "name!", "bad\nname", "bad\tname",
    " first", "last ", "double  space", "λ", "-alt", "_alt", "Temporary", "temPorARy", "123456789012345678901234567890123"]
    check(not valid_profile_name(name) and open_profile(name, true).is_error(), "accepted invalid name")
  end for
  check(profile_path(root) and profile_path(root + "/Work/profile.lock")
    and profile_path(root + "/Work/../New/site/data/db"), "unprotected profile path")
  check(not profile_path(root + "-other") and not profile_path(root + "/../manual.photon"), "blocked unrelated path")
  check(profile_names().unwrap().len() == 0 and open_profile("Missing", false).is_error()
    and clear_profile_sites("Missing") != "" and remove_profile("Missing") != ""
    and not directory_exists(base + "/org.anomalous.photon"), "created files before opt-in")
end fn

fn lifecycle(base: text)
  let root = base + "/org.anomalous.photon/profiles"
  check(set_environment_variable("XDG_DATA_HOME", base + "/./").unwrap(), "set data directory")
  let lease = open_profile("Work 1", true).unwrap()
  let dir = root + "/Work 1"
  let site = dir + "/site"
  check(lease.name == "Work 1" and lease.directory == dir, "wrong profile path")
  for path in [base + "/org.anomalous.photon", root, dir, site]
    check(is_private_directory(path).unwrap_or(false), "non-private directory")
  end for
  for path in [dir + "/profile.lock", dir + "/profile.version"]
    check(is_private_regular_file(path).unwrap_or(false), "non-private profile file")
  end for
  directory(site + "/data")
  directory(site + "/cache")
  directory(site + "/cache/subfolder")
  stored(site + "/data/db", "local data")
  stored(site + "/cache/subfolder/file", "cached")
  directory(dir + "/recovery")
  stored(dir + "/recovery/session.photon", "workspace")
  stored(dir + "/unrelated", "keep")
  check(open_profile("Work 1", true).is_error() and open_profile("Work 1", false).is_error()
    and clear_profile_sites("Work 1") != "", "in-use profile accepted")
  let other = open_profile("Archive", true).unwrap()
  directory(other.directory + "/site/data")
  let other_file = other.directory + "/site/data/local"
  stored(other_file, "other profile")
  let names = profile_names().unwrap()
  check(names.len() == 2 and names[0] == "Archive" and names[1] == "Work 1", "unsorted or missing profiles")
  check(close_profile(lease) == "" and close_profile(lease) == "", "release profile")
  let reopened = open_profile("Work 1", false).unwrap()
  check(read_text(site + "/data/db").unwrap() == "local data", "lost site data")
  check(close_profile(reopened) == "" and clear_profile_sites("Work 1") == "", "clear inactive profile")
  let listing = open_listing(site).unwrap()
  check(listing.count == 0 and close_listing(listing) and is_private_directory(site).unwrap(), "site data remained")
  check(read_text(dir + "/recovery/session.photon").unwrap() == "workspace" and read_text(dir + "/unrelated").unwrap() == "keep"
    and read_text(other_file).unwrap() == "other profile", "cleared unrelated data")
  check(clear_profile_sites("Work 1") == "" and close_profile(other) == "", "repeat clear or release")
  check(close_profile(open_profile("Work 1", false).unwrap()) == "", "reopen after clear")
end fn

fn refusal(base: text)
  let root = base + "/org.anomalous.photon/profiles"
  let fake = root + "/Foreign"
  directory(fake)
  directory(fake + "/site")
  directory(fake + "/site/data")
  stored(fake + "/site/data/file", "foreign")
  stored(fake + "/profile.lock", "")
  stored(fake + "/profile.version", "photon.profile.v1\nArchive\n")
  check(open_profile("Foreign", true).is_error() and open_profile("Foreign", false).is_error()
    and clear_profile_sites("Foreign") != "" and remove_profile("Foreign") != ""
    and read_text(fake + "/site/data/file").unwrap() == "foreign",
    "adopted a foreign directory")
  let changed = open_profile("Changed", true).unwrap()
  check(close_profile(changed) == "", "close before introducing unexpected file")
  stored(changed.directory + "/site/unknown", "retain")
  check(clear_profile_sites("Changed") != "" and remove_profile("Changed") != ""
    and read_text(changed.directory + "/site/unknown").unwrap() == "retain",
    "cleared unexpected site files")
  let damaged = open_profile("Damaged", true).unwrap()
  check(close_profile(damaged) == "", "close damaged fixture")
  check(delete(damaged.directory + "/profile.lock").unwrap(), "remove lock")
  check(open_profile("Damaged", false).is_error() and clear_profile_sites("Damaged") != "", "accepted missing lock")
  check(profile_names().unwrap().len() == 2, "unrecognized entry in profile list")
end fn

fn shared_root(base: text)
  # Linux permits both XDG variables to point at one directory. The
  # temporary window must still be able to create its own recovery store.
  check(set_environment_variable("XDG_STATE_HOME", base).unwrap(), "set common root")
  let store = open_recovery()
  check(store.problem == "" and keep_recovery(store, "temporary") == "", "shared root disturbed recovery")
  check(clear_profile_sites("Work 1") == "" and read_text(base + "/photon/session.photon").unwrap() == "temporary",
    "cleared temporary recovery")
  check(clear_recovery(store) == "" and close_recovery(store) == "", "release temporary recovery")
end fn

fn removal(base: text)
  let lease = open_profile("Review", true).unwrap()
  let dir = lease.directory
  let site = dir + "/site"
  let file = site + "/data/local"
  let recovery = dir + "/recovery"
  let store = open_recovery_at(recovery)
  check(keep_recovery(store, "workspace") == "", "set up profile recovery")
  directory(site + "/data")
  stored(file, "visited")
  check(remove_profile("Review") != "" and clear_profile_sites("Review") != "", "competing profile action")
  check(remove_leased_profile(lease) != "" and read_text(file).unwrap() == "visited", "removed open recovery")
  check(close_recovery(store) == "", "release recovery")
  check(close_profile(lease) == "", "cancel review")
  check(remove_leased_profile(lease) != "" and clear_leased_sites(lease) != "", "stale lease accepted")

  let review = open_profile("Review", false).unwrap()
  for foreign in [dir + "/other", recovery + "/other"]
    stored(foreign, "outside")
    check(remove_leased_profile(review) != "" and read_text(file).unwrap() == "visited"
      and read_text(foreign).unwrap() == "outside" and read_text(recovery + "/session.photon").unwrap() == "workspace",
      "began removal despite an unknown entry")
    check(delete(foreign).unwrap(), "clean up extra fixture")
  end for
  check(clear_leased_sites(review) == "" and not exists(file) and is_private_directory(site).unwrap()
    and read_text(recovery + "/session.photon").unwrap() == "workspace", "clear changed recovery")
  check(open_profile("Review", false).is_error(), "clear released its caller's lease")
  directory(site + "/cache")
  stored(site + "/cache/page", "cached")
  check(remove_leased_profile(review) == "" and not directory_exists(dir), "remove profile and recovery")
  check(file_lock_is_held(review.token).unwrap(), "remove released its caller's lease")
  check(read_text(base + "/org.anomalous.photon/profiles/Archive/site/data/local").unwrap() == "other profile",
    "removed another profile's data")

  # Reusing a name must not let the old lease act on its successor.
  let replacement = open_profile("Review", true).unwrap()
  directory(site + "/data")
  stored(file, "new")
  check(remove_leased_profile(review) != "" and clear_leased_sites(review) != ""
    and read_text(file).unwrap() == "new", "retired lease still authorized")
  check(close_profile(review) == "" and not file_lock_is_held(review.token).unwrap()
    and file_lock_is_held(replacement.token).unwrap(), "released wrong lock")
  check(close_profile(replacement) == "" and remove_profile("Review") == "" and not directory_exists(dir),
    "remove profile without recovery")
  check(remove_profile("Work 1") != "", "removed unrelated sibling")
end fn

fn fallback(base: text)
  let home = base + "/home"
  check(set_environment_variable("HOME", home).unwrap(), "select private home")
  check(set_environment_variable("XDG_DATA_HOME", "relative").unwrap(), "relative data directory")
  let lease = open_profile("First", true).unwrap()
  check(lease.directory == home + "/.local/share/org.anomalous.photon/profiles/First" and close_profile(lease) == "", "wrong HOME fallback")
  check(unset_environment_variable("XDG_DATA_HOME").unwrap(), "unset data directory")
  check(profile_names().unwrap().len() == 1 and clear_profile_sites("First") == "", "missing HOME profile")
  check(unset_environment_variable("HOME").unwrap(), "unset home")
  check(open_profile("File", true).is_error() and profile_names().is_error(), "used a relative path")
end fn

fn main() -> i32
  let base = get_environment_variable("XDG_DATA_HOME").unwrap_or("")
  check(is_absolute(base) and is_private_directory(base).unwrap_or(false), "requires private XDG_DATA_HOME")
  let listing = open_listing(base).unwrap()
  check(listing.count == 0 and close_listing(listing), "requires fresh empty data directory")
  names_and_paths(base)
  lifecycle(base)
  shared_root(base)
  refusal(base)
  removal(base)
  fallback(base)
  writeln("Photon profile storage passed")
  return 0
end fn
