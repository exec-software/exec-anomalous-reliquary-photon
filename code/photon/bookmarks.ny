# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.bookmarks

import nil.std.core
import nil.std.io
import nil.std.text
import photon.input
import nil.std.nildata
import photon.address
import photon.profiles

pub struct bookmark
  title: text
  url: text
end struct

const schema: text = "photon.bookmarks.v1"
const limit: i32 = 256
const byte_limit: i32 = 262144
const invalid: text = "The bookmark file is damaged, unsafe or unreadable."
const changed: text = "Bookmarks changed outside this window. Restart Photon before editing."
const full: text = "Remove a bookmark first. The limit is 256 bookmarks or 256 KiB."
const bad_title: text = "Enter a name of 1–160 bytes without control characters."
const bad_url: text = "Bookmark a complete HTTP or HTTPS address."

fn valid_item(item: bookmark) -> text
  let name = item.title
  if name == "" or name.len() > 160 or name != trim(name) or not plain_text(name) then return bad_title end if
  if item.url == "" or web_address(item.url).unwrap_or("") != item.url then return bad_url end if
  return ""
end fn

fn quote(value: text) -> text
  return to_json(string_value(value).unwrap()).unwrap()
end fn

fn validate(items: array<bookmark>) -> text
  # Order a separate list of addresses to detect duplicates without
  # changing the order in which the user saved the bookmarks.
  let urls: array<text> = []
  for item in items
    let issue = valid_item(item)
    if issue != "" then return issue end if
    urls.push(item.url)
  end for
  let sorted = sort_text(urls)
  let mut i = 1
  while i < sorted.len()
    if sorted[i] == sorted[i - 1] then return invalid end if
    i = i + 1
  end while
  return ""
end fn

fn encode(items: array<bookmark>) -> Result<text, text>
  if items.len() > limit then return Result.Error(full) end if
  let mut out = "{\"schema\":" + quote(schema) + ",\"items\":["
  let mut first = true
  for item in items
    if not first then out = out + "," end if
    first = false
    out = out + "{\"title\":" + quote(item.title) + ",\"url\":" + quote(item.url) + "}"
    if out.len() + 2 > byte_limit then return Result.Error(full) end if
  end for
  return Result.Ok(out + "]}")
end fn

fn field(entry: Value, key: text) -> Value
  let part = object_get(entry, key)
  if part.is_error() then return null_value().unwrap() end if
  return part.unwrap().unwrap_or(null_value().unwrap())
end fn

fn decode(source: text) -> Result<array<bookmark>, text>
  let parsed = from_json(source)
  if parsed.is_error() then return Result.Error(invalid) end if
  let root = parsed.unwrap()
  if nil.std.nildata::size(root).unwrap_or(-1) != 2 or text_value(field(root, "schema")).unwrap_or("") != schema then
    return Result.Error(invalid)
  end if
  let rows = field(root, "items")
  let count = nil.std.nildata::size(rows).unwrap_or(-1)
  if kind(rows).unwrap_or("") != "array" or count < 0 or count > limit then return Result.Error(invalid) end if
  let items: array<bookmark> = []
  let mut i: i64 = 0
  while i < count
    let entry = array_get(rows, i).unwrap().unwrap()
    if nil.std.nildata::size(entry).unwrap_or(-1) != 2 then return Result.Error(invalid) end if
    let item = bookmark {
      title: text_value(field(entry, "title")).unwrap_or(""),
      url: text_value(field(entry, "url")).unwrap_or("")
    }
    items.push(item)
    i = i + 1
  end while
  if validate(items) != "" then return Result.Error(invalid) end if
  return Result.Ok(items)
end fn

# Only an absent entry denotes a fresh profile. A zero-length, unreadable
# or non-private entry is never an invitation to overwrite it.
fn read_copy(lease: profile_lease) -> Result<text, text>
  if not current_profile(lease) then return Result.Error("This profile is no longer active.") end if
  let path = lease.directory + "/bookmarks.json"
  let private = is_private_regular_file(path)
  if private.is_error() then
    let opened = open_listing(lease.directory)
    if opened.is_error() then return Result.Error(invalid) end if
    let listing = opened.unwrap()
    let mut i: i64 = 0
    let mut absent = true
    while i < listing.count and absent
      let name = listing_name(listing, i).unwrap_or("")
      absent = name != "" and name != "bookmarks.json"
      i = i + 1
    end while
    if not close_listing(listing) or not absent then return Result.Error(invalid) end if
    return Result.Ok("")
  end if
  if not private.unwrap() then return Result.Error(invalid) end if
  let data = read_regular_bytes(path, byte_limit as i64)
  if data.is_error() then return Result.Error(invalid) end if
  let source = try_from_bytes(data.unwrap()).unwrap_or("")
  if source == "" then return Result.Error(invalid) end if
  return Result.Ok(source)
end fn

pub fn load_bookmarks(lease: Option<profile_lease>) -> Result<array<bookmark>, text>
  let empty: array<bookmark> = []
  if lease.is_none() then return Result.Ok(empty) end if
  let source = read_copy(lease.unwrap())
  if source.is_error() then return Result.Error(source.unwrap_error()) end if
  if source.unwrap() == "" then return Result.Ok(empty) end if
  return decode(source.unwrap())
end fn

# The profile lock excludes other Photon writers. Check the previous
# records as well, including after an uncertain durable publication.
fn publish(lease: Option<profile_lease>, before: array<bookmark>, after: array<bookmark>) -> Result<array<bookmark>, text>
  let data = encode(after)
  if data.is_error() then return Result.Error(data.unwrap_error()) end if
  if lease.is_none() then
    let issue = validate(after)
    if issue != "" then return Result.Error(issue) end if
    return Result.Ok(after)
  end if
  let active = lease.unwrap()
  let source = read_copy(active)
  if source.is_error() then return Result.Error(source.unwrap_error()) end if
  let replace = source.unwrap() != ""
  if replace then
    let parsed = decode(source.unwrap())
    if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
    let stored = parsed.unwrap()
    if before.len() != stored.len() then return Result.Error(changed) end if
    let mut i = 0
    for item in stored
      if item.url != before[i].url or item.title != before[i].title then return Result.Error(changed) end if
      i = i + 1
    end for
  else if before.len() != 0 then
    return Result.Error(changed)
  end if
  if not write_bytes_durable(active.directory + "/bookmarks.json", to_bytes(data.unwrap()), replace).unwrap_or(false) then
    return Result.Error("Could not verify the bookmark change. Check storage and restart Photon.")
  end if
  return Result.Ok(after)
end fn

# The exact address is the identity. Renaming brings an item to the front,
# without mutating the caller's view or duplicating the original entry.
pub fn save_bookmark(lease: Option<profile_lease>, items: array<bookmark>, url: text, title: text) -> Result<array<bookmark>, text>
  if not plain_text(title) then return Result.Error(bad_title) end if
  let added = bookmark { title: trim(title), url: url }
  let issue = valid_item(added)
  if issue != "" then return Result.Error(issue) end if
  let next = [added]
  for item in items
    if item.url != url then next.push(bookmark { title: item.title, url: item.url }) end if
  end for
  return publish(lease, items, next)
end fn

pub fn remove_bookmark(lease: Option<profile_lease>, items: array<bookmark>, url: text) -> Result<array<bookmark>, text>
  let next: array<bookmark> = []
  for item in items
    if item.url != url then next.push(bookmark { title: item.title, url: item.url }) end if
  end for
  if next.len() == items.len() then return Result.Error("This bookmark no longer exists.") end if
  return publish(lease, items, next)
end fn
