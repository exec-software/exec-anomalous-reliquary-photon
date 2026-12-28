# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.profiles

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text

# Keep this lease until every view and its network session have stopped.
# The directory and lock file are stable across site-data clears.
pub struct profile_lease
  name: text
  directory: text
  token: i64
  closed: bool
end struct

const invalid_name: text = "Use 1–32 letters or digits with single spaces, hyphens or underscores. Start with a letter or digit. Temporary is reserved."
const no_storage: text = "Profiles need a private, writable data directory."
const incomplete: text = "This profile is incomplete or its files are unsafe."
const busy: text = "This profile is in use or could not be locked. Close its other window and try again."

pub fn valid_profile_name(name: text) -> bool
  if name.len() < 1 or name.len() > 32 or to_lower(name) == "temporary" then return false end if
  let mut i = 0
  while i < name.len()
    let b = byte_at(name, i as i64)
    if not ((b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)) then
      if i == 0 then return false end if
      if b == 32 then
        if i + 1 == name.len() or byte_at(name, (i + 1) as i64) == 32 then return false end if
      else if b != 45 and b != 95 then
        return false
      end if
    end if
    i = i + 1
  end while
  return true
end fn

fn profile_root() -> text
  # Keep the app ID distinct from the original "photon" state leaf,
  # including on systems with a common XDG data and state directory.
  let data = get_environment_variable("XDG_DATA_HOME").unwrap_or("")
  if is_absolute(data) then return normalize(data + "/org.anomalous.photon/profiles") end if
  let home = get_environment_variable("HOME").unwrap_or("")
  if is_absolute(home) then return normalize(home + "/.local/share/org.anomalous.photon/profiles") end if
  return ""
end fn

# Manual exports never belong inside a managed profile, even in a
# temporary window. Check the component boundary as well as the prefix.
pub fn profile_path(path: text) -> bool
  let base = profile_root()
  if base == "" then return false end if
  let root = base
  let full = normalize(absolute(path))
  return full == root or starts_with(full, root + "/")
end fn

fn private_dir(path: text) -> bool
  return is_private_directory(path).unwrap_or(false)
end fn

fn prepare_dir(path: text) -> bool
  if private_dir(path) then return true end if
  return create_private_directory(path).unwrap_or(false) and sync_directory(dirname(path)).unwrap_or(false)
end fn

fn marker(name: text) -> text
  return "photon.profile.v1\n" + name + "\n"
end fn

# Only the WebKit data and cache directories belong below site/. Skip
# unexpected profiles in the picker and refuse to adopt or clear them.
fn site_ok(path: text) -> bool
  if not private_dir(path) then return false end if
  let opened = open_listing(path)
  if opened.is_error() then return false end if
  let listing = opened.unwrap()
  let mut ok = true
  let mut i: i64 = 0
  while ok and i < listing.count
    let leaf = listing_name(listing, i).unwrap_or("")
    ok = (leaf == "data" or leaf == "cache") and private_dir(path + "/" + leaf)
    i = i + 1
  end while
  return close_listing(listing) and ok
end fn

fn recognized(dir: text, name: text) -> bool
  let file = dir + "/profile.version"
  if not private_dir(dir) or not is_private_regular_file(file).unwrap_or(false)
    or not is_private_regular_file(dir + "/profile.lock").unwrap_or(false) then return false end if
  let data = read_regular_bytes(file, 64)
  if data.is_error() then return false end if
  return try_from_bytes(data.unwrap()).unwrap_or("") == marker(name) and site_ok(dir + "/site")
end fn

pub fn profile_names() -> Result<array<text>, text>
  let names: array<text> = []
  let root = profile_root()
  if root == "" then return Result.Error(no_storage) end if
  for dir in [dirname(root), root]
    let status = is_private_directory(dir)
    if status.is_error() then return Result.Ok(names) end if
    if not status.unwrap() then return Result.Error(no_storage) end if
  end for
  let opened = open_listing(root)
  if opened.is_error() then return Result.Error(no_storage) end if
  let listing = opened.unwrap()
  let mut i: i64 = 0
  while i < listing.count
    let name = listing_name(listing, i).unwrap_or("")
    if valid_profile_name(name) and recognized(root + "/" + name, name) then names.push(name) end if
    i = i + 1
  end while
  if not close_listing(listing) then return Result.Error(no_storage) end if
  return Result.Ok(names)
end fn

pub fn open_profile(name: text, create: bool) -> Result<profile_lease, text>
  if not valid_profile_name(name) then return Result.Error(invalid_name) end if
  let root = profile_root()
  if root == "" then return Result.Error(no_storage) end if
  let parent = dirname(root)
  let dir = root + "/" + name
  if create then
    if not create_directory_all(dirname(parent)).unwrap_or(false)
      or not prepare_dir(parent) or not prepare_dir(root) then return Result.Error(no_storage) end if
    if not create_private_directory(dir).unwrap_or(false) then
      return Result.Error("That profile name already exists or is unavailable.")
    end if
  else if not private_dir(parent) or not private_dir(root) or not recognized(dir, name) then
    return Result.Error(incomplete)
  end if
  let lock = acquire_file_lock(dir + "/profile.lock", create)
  if lock.is_error() then return Result.Error(busy) end if
  let token = lock.unwrap()
  # Publish the version marker last. An interrupted create is never
  # accepted as a profile by a later launch.
  if create then
    if not create_private_directory(dir + "/site").unwrap_or(false)
      or not sync_directory(root).unwrap_or(false)
      or not write_bytes_durable(dir + "/profile.version", to_bytes(marker(name)), false).unwrap_or(false) then
      let released = release_file_lock(token)
      return Result.Error(no_storage)
    end if
  end if
  if not recognized(dir, name) then
    let released = release_file_lock(token)
    return Result.Error(incomplete)
  end if
  return Result.Ok(profile_lease { name: name, directory: dir, token: token, closed: false })
end fn

pub fn close_profile(lease: profile_lease) -> text
  if lease.closed then return "" end if
  if not release_file_lock(lease.token).unwrap_or(false) then return "Could not release the profile lock." end if
  lease.closed = true
  return ""
end fn

# The provider owns the contents below data/ and cache/. Remove leaf
# entries first, including links themselves. A listing may classify a
# link to a directory as a directory. Require a no-follow directory open
# via sync_directory before descending, even after an unsuccessful unlink.
# The profile lock excludes other Photon writers. As with the settings
# store, local ancestry and the user owning it must be trusted.
fn empty_tree(path: text, depth: i32) -> bool
  if depth > 64 or not sync_directory(path).unwrap_or(false) then return false end if
  let opened = open_listing(path)
  if opened.is_error() then return false end if
  let listing = opened.unwrap()
  let mut ok = true
  let mut i: i64 = 0
  while ok and i < listing.count
    let leaf = listing_name(listing, i).unwrap_or("")
    if leaf == "" or leaf == "." or leaf == ".." or contains(leaf, "/") then
      ok = false
    else
      let child = path + "/" + leaf
      if not delete(child).unwrap_or(false) then
        ok = listing_is_directory(listing, i) and empty_tree(child, depth + 1)
          and delete(child).unwrap_or(false)
      end if
    end if
    i = i + 1
  end while
  return close_listing(listing) and ok and sync_directory(path).unwrap_or(false)
end fn

pub fn clear_profile_sites(name: text) -> text
  let acquired = open_profile(name, false)
  if acquired.is_error() then return acquired.unwrap_error() end if
  let lease = acquired.unwrap()
  let site = lease.directory + "/site"
  let ok = site_ok(site) and empty_tree(site, 0)
  let closed = close_profile(lease)
  if not ok then return "Could not finish clearing site data. Some files may remain." end if
  return closed
end fn
