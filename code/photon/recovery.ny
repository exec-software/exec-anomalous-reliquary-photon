# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.recovery

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text
import anomalous.settings

# One Linux host owns the preference and its companion file together.
# Retain the exact previous bytes to detect replacement before writing.
pub struct recovery_store
  enabled: bool
  last: text
  problem: text
  directory: text
  binding: Option<settings_session>
  version: i64
  closed: bool
end struct

const unavailable: text = "Recovery needs a private, writable state directory."
const changed: text = "Recovery files changed. Nothing else will be saved."
const damaged: text = "Recovery files are incomplete or unreadable."
const cannot_save: text = "Could not finish saving recovery data. Check local storage."
const cannot_clear: text = "Could not finish clearing recovery data. Check local storage."
const max_bytes: i64 = 131072

fn state_directory() -> text
  let base = get_environment_variable("XDG_STATE_HOME").unwrap_or("")
  if is_absolute(base) then return base + "/photon" end if
  let home = get_environment_variable("HOME").unwrap_or("")
  if is_absolute(home) then return home + "/.local/state/photon" end if
  return ""
end fn

# The file chooser is independent of recovery, including in a second
# window. Never offer the managed files as manual export destinations.
pub fn recovery_path(path: text) -> bool
  let dir = state_directory()
  if dir == "" then return false end if
  let full = normalize(absolute(path))
  if dirname(full) != normalize(dir) then return false end if
  let name = basename(full)
  return name == "session.photon" or name == "settings.bin" or name == "settings.lock"
end fn

pub fn recovery_directory_path(path: text) -> bool
  let dir = state_directory()
  if dir == "" then return false end if
  let full = normalize(absolute(path))
  let base = normalize(dir)
  return full == base or starts_with(full, base + "/")
end fn

fn read_copy(path: text) -> text
  if not is_private_regular_file(path).unwrap_or(false) then return "" end if
  let data = read_regular_bytes(path, max_bytes)
  if data.is_error() then return "" end if
  # The checked conversion rejects every NUL, including a trailing one.
  return try_from_bytes(data.unwrap()).unwrap_or("")
end fn

fn connect(store: recovery_store, create: bool) -> text
  let opened = open_portable_settings(store.directory, create)
  if opened.status != "ok" then
    if not close_settings_store(opened.store).unwrap_or(false) then return unavailable end if
    if opened.status == "lock_unavailable" then return "Recovery is locked or unavailable in this window." end if
    return damaged
  end if
  let scope = settings_scope {
    package_id: "org.anomalous.photon", module_id: "browse", context_id: "linux"
  }
  let binding = bind_setting(opened.store, scope, "preference", "recovery", "read_write")
  store.binding = Option.Some(binding)
  let record = read_setting(binding, "recovery")
  if create and record.status == "missing" then return "" end if
  if record.status != "ok" or record.setting.kind != "boolean" then return damaged end if
  store.version = record.version
  let file = store.directory + "/session.photon"
  if record.setting.enabled then
    let contents = read_copy(file)
    if contents == "" then return damaged end if
    store.last = contents
    store.enabled = true
  else if is_private_regular_file(file).is_ok() then
    # A disabled preference never authorizes removing a leftover file.
    return damaged
  end if
  return ""
end fn

pub fn open_recovery() -> recovery_store
  return open_recovery_at(state_directory())
end fn

# Named profiles supply their own sibling of the WebKit site directory.
pub fn open_recovery_at(dir: text) -> recovery_store
  let store = recovery_store {
    enabled: false, last: "", problem: "", directory: dir,
    binding: Option.None, version: 0, closed: false
  }
  if dir == "" then
    store.problem = unavailable
    return store
  end if
  let private = is_private_directory(dir)
  # A missing leaf is normal before opt-in. Creation below is exclusive,
  # even if the leaf was actually inaccessible or appeared in the meantime.
  if private.is_error() then return store end if
  if not private.unwrap() then
    store.problem = unavailable
  else
    store.problem = connect(store, false)
  end if
  return store
end fn

fn initialize(store: recovery_store) -> text
  let parent_dir = dirname(store.directory)
  if not create_directory_all(parent_dir).unwrap_or(false)
    or not create_private_directory(store.directory).unwrap_or(false)
    or not sync_directory(parent_dir).unwrap_or(false) then return unavailable end if
  return connect(store, true)
end fn

fn current_copy(store: recovery_store) -> bool
  if not settings_current(store.binding.unwrap()) then return false end if
  if not store.enabled then return true end if
  return store.last != "" and read_copy(store.directory + "/session.photon") == store.last
end fn

fn set_preference(store: recovery_store, enabled: bool) -> bool
  let written = write_setting(store.binding.unwrap(), "recovery", boolean_setting(enabled), store.version)
  if written.status != "ok" then return false end if
  store.version = written.version
  store.enabled = enabled
  return true
end fn

# The caller validates the session schema before entering this storage
# boundary. A failed durable publication can be uncertain, so stop until
# the next launch. Never overwrite an unrecognized companion on first use.
pub fn keep_recovery(store: recovery_store, encoded: text) -> text
  if store.closed then return unavailable end if
  if store.problem != "" then return store.problem end if
  if encoded == "" or encoded.len() > max_bytes then return cannot_save end if
  if store.binding.is_none() then
    store.problem = initialize(store)
    if store.problem != "" then return store.problem end if
  end if
  let file = store.directory + "/session.photon"
  if not current_copy(store) then
    store.problem = changed
  else if store.enabled and store.last == encoded then
    # An unchanged desktop still needs an intact copy on normal exit.
    return ""
  else if not write_bytes_durable(file, to_bytes(encoded), store.enabled).unwrap_or(false) then
    store.problem = cannot_save
  else if not store.enabled and not set_preference(store, true) then
    store.problem = cannot_save
  else
    store.last = encoded
  end if
  return store.problem
end fn

pub fn clear_recovery(store: recovery_store) -> text
  if store.closed then return unavailable end if
  if store.problem != "" then return store.problem end if
  if not store.enabled then return "" end if
  if not current_copy(store) then
    store.problem = changed
  else if not set_preference(store, false) then
    store.problem = cannot_clear
  else
    # Publishing the preference can take time. Check the companion again
    # before removing it. A failed clear must never be reported as success.
    let file = store.directory + "/session.photon"
    if not settings_current(store.binding.unwrap()) or read_copy(file) != store.last
      or not delete(file).unwrap_or(false) or not sync_directory(store.directory).unwrap_or(false) then
      store.problem = cannot_clear
    end if
    store.last = ""
  end if
  return store.problem
end fn

pub fn close_recovery(store: recovery_store) -> text
  if store.closed then return "" end if
  store.closed = true
  if store.binding.is_some() then
    let binding = store.binding.unwrap()
    close_settings(binding)
    if not close_settings_store(binding.owner).unwrap_or(false) then
      return "Could not release the recovery lock."
    end if
  end if
  return ""
end fn
