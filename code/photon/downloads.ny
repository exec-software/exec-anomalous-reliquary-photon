# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.downloads

import nil.std.core
import nil.std.text
import nil.std.nildata
import photon.input
import photon.address

# Only the serial crosses the trusted UI boundary. WebView handles and
# transfer IDs stay in this window, independent of workspace panel IDs.
pub struct download_item
  serial: text
  owner: i64
  transfer: i64
  state: text
  name: text
  url: text
  path: text
  received: i64
  total: i64
  detail: text
end struct

pub struct download_list
  unavailable: bool
  serial: i64
  items: array<download_item>
end struct

pub fn new_downloads() -> download_list
  return download_list { unavailable: false, serial: 0, items: [] }
end fn

pub fn unfinished(item: download_item) -> bool
  return item.state == "requested" or item.state == "progress"
end fn

pub fn find_download(list: download_list, serial: text) -> Option<download_item>
  for item in list.items
    if item.serial == serial and unfinished(item) then return Option.Some(item) end if
  end for
  return Option.None
end fn

pub fn retire_downloads(list: download_list, owner: i64)
  for item in list.items
    if item.owner == owner and unfinished(item) then
      item.state = "cancelled"
      item.detail = "Source panel closed"
    end if
  end for
end fn

pub fn clear_finished(list: download_list)
  let keep: array<download_item> = []
  for item in list.items
    if unfinished(item) then keep.push(item) end if
  end for
  list.items = keep
end fn

fn field(entry: Value, key: text) -> Value
  let part = object_get(entry, key)
  if part.is_error() then return null_value().unwrap() end if
  return part.unwrap().unwrap_or(null_value().unwrap())
end fn

fn integer(entry: Value, key: text) -> i64
  let value = field(entry, key)
  if kind(value).unwrap_or("") != "integer" then return -2 end if
  return as_i64(value).unwrap_or(-2)
end fn

fn safe_name(name: text) -> bool
  if name == "" or name.len() > 180 or name != trim(name) or starts_with(name, ".")
    or contains(name, "/") or contains(name, "\\") or not plain_text(name) then return false end if
  # Do not suggest a name that changes the direction of the extension.
  let mut i = 0
  while i + 2 < name.len()
    if byte_at(name, i as i64) == 226 then
      let b = byte_at(name, (i + 1) as i64)
      let c = byte_at(name, (i + 2) as i64)
      if (b == 128 and c >= 170 and c <= 174) or (b == 129 and c >= 166 and c <= 169) then return false end if
    end if
    i = i + 1
  end while
  return true
end fn

# Keep the newest 32 rows without evicting an older undecided or active
# transfer. The live panel limit is lower than this window-wide bound.
fn insert_item(list: download_list, item: download_item) -> bool
  let mut drop = -1
  let mut i = 0
  for old in list.items
    if old.owner == item.owner and (unfinished(old) or old.transfer == item.transfer) then return false end if
    if not unfinished(old) then drop = i end if
    i = i + 1
  end for
  if list.items.len() < 32 then drop = -1
  else if drop == -1 then return false end if
  list.serial = list.serial + 1
  item.serial = Convert.i64_to_text(list.serial)
  let next: array<download_item> = [item]
  i = 0
  for old in list.items
    if i != drop then next.push(old) end if
    i = i + 1
  end for
  list.items = next
  return true
end fn

# Full snapshots can skip progress reports. Neither a status update nor a
# new request can overwrite the destination selected by the native chooser.
pub fn receive_download(list: download_list, owner: i64, payload: text) -> bool
  if payload.len() > 32768 then return false end if
  let parsed = from_json(payload)
  if parsed.is_error() then return false end if
  let entry = parsed.unwrap()
  if nil.std.nildata::size(entry).unwrap_or(-1) != 7 then return false end if
  let id = integer(entry, "id")
  let state = text_value(field(entry, "state")).unwrap_or("")
  let total = integer(entry, "total")
  let received = integer(entry, "received")
  let name = text_value(field(entry, "name")).unwrap_or("")
  let url = text_value(field(entry, "url")).unwrap_or("")
  let message = text_value(field(entry, "detail"))
  if id < 1 or total < -1 or received < 0 or message.is_error() then return false end if
  let detail = message.unwrap()
  if detail.len() > 256 or not plain_text(detail) then return false end if
  if state == "requested" then
    if received != 0 or not safe_name(name) or not display_source(url) then return false end if
    return insert_item(list, download_item {
      serial: "", owner: owner, transfer: id, state: state, name: name, url: url,
      path: "", received: received, total: total, detail: detail
    })
  end if
  if state != "progress" and state != "completed" and state != "cancelled" and state != "failed" then return false end if
  for item in list.items
    if owner == item.owner and id == item.transfer and unfinished(item) then
      if item.name != name or item.url != url or item.total != total then return false end if
      if (state == "progress" or state == "completed") and item.path == "" then return false end if
      item.state = state
      item.received = received
      item.detail = detail
      return true
    end if
  end for
  return false
end fn
