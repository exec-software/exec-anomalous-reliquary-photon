# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.bookmarks

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text
import photon.bookmarks
import photon.profiles

# Reject even an empty userinfo component, as in the address tests.
const userinfo_separator: text = "@"
const url: text = "https://example.org/λ?q=optics&page=2#light"
const other: text = "http://localhost:8080/path#page"

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn temporary(base: text)
  let empty = load_bookmarks(Option.None).unwrap()
  check(empty.len() == 0, "temporary bookmarks persisted")
  for name in ["", "   ", "\n", "First\nSecond", "Tab\t", repeat("λ", 81)]
    check(save_bookmark(Option.None, empty, url, name).is_error(), "invalid bookmark title")
  end for
  for address in ["", "not a URL", "example.org", "file:///local", "https://" + userinfo_separator + "example.org",
    "HTTPS://example.org", "https://bad host.org", "https://example.org/\n"]
    check(save_bookmark(Option.None, empty, address, "Title").is_error(), "invalid bookmark address")
  end for
  let exact = repeat("λ", 80)
  let one = save_bookmark(Option.None, empty, url, "  " + exact + "  ").unwrap()
  check(one[0].title == exact and empty.len() == 0, "trim changed the previous list")
  let pair = save_bookmark(Option.None, one, other, "Second").unwrap()
  check(pair.len() == 2 and pair[0].url == other and pair[1].url == url, "wrong bookmark order")
  let renamed = save_bookmark(Option.None, pair, url, "New").unwrap()
  check(renamed.len() == 2 and renamed[0].title == "New" and renamed[0].url == url
    and pair[1].title == exact, "edit duplicated or mutated prior list")
  check(remove_bookmark(Option.None, renamed, "missing").is_error(), "removed missing item")
  let last = remove_bookmark(Option.None, renamed, other).unwrap()
  check(last.len() == 1 and last[0].url == url and load_bookmarks(Option.None).unwrap().len() == 0,
    "mixed temporary windows")
  let listing = open_listing(base).unwrap()
  check(listing.count == 0 and close_listing(listing), "wrote temporary bookmarks to disk")
end fn

fn persistent()
  let work = open_profile("Work", true).unwrap()
  let active = Option.Some(work)
  let path = work.directory + "/bookmarks.json"
  let empty = load_bookmarks(active).unwrap()
  check(empty.len() == 0 and not exists(path), "loading created a file")
  let title = "Optics \"λ\" \\ <notes>"
  let first = save_bookmark(active, empty, url, title).unwrap()
  check(is_private_regular_file(path).unwrap_or(false), "non-private file")
  let pair = save_bookmark(active, first, other, "Other").unwrap()
  let saved = read_text(path).unwrap()
  check(save_bookmark(active, first, other, "An old window").is_error()
    and remove_bookmark(active, first, url).is_error() and read_text(path).unwrap() == saved,
    "stale bookmarks changed storage")
  let home = open_profile("Home", true).unwrap()
  let alternate = Option.Some(home)
  check(load_bookmarks(alternate).unwrap().len() == 0, "shared profile bookmarks")
  check(save_bookmark(alternate, pair, url, "Cross profile").is_error(), "copied another profile")
  check(save_bookmark(alternate, empty, other, "Home").is_ok(), "second profile")
  check(clear_leased_sites(work) == "" and read_text(path).unwrap() == saved, "site clear lost bookmarks")
  check(close_profile(work) == "" and load_bookmarks(active).is_error()
    and remove_bookmark(active, pair, url).is_error(), "closed profile accepted")

  let reopened = open_profile("Work", false).unwrap()
  let selected = Option.Some(reopened)
  let restored = load_bookmarks(selected).unwrap()
  check(restored.len() == 2 and restored[0].url == other and restored[1].title == title
    and restored[1].url == url, "round trip changed contents")
  let renamed = save_bookmark(selected, restored, url, "Updated").unwrap()
  check(renamed.len() == 2 and load_bookmarks(selected).unwrap()[0].title == "Updated", "lost rename")
  let one = remove_bookmark(selected, renamed, other).unwrap()
  check(one.len() == 1 and one[0].url == url, "removed wrong address")
  check(remove_bookmark(selected, one, url).unwrap().len() == 0
    and load_bookmarks(selected).unwrap().len() == 0, "lost empty list")
  check(save_bookmark(selected, empty, url, title).is_ok(), "reuse empty list")
  check(remove_leased_profile(reopened) == "" and not exists(path)
    and not directory_exists(work.directory), "left bookmark file after removal")
  let reused = open_profile("Work", true).unwrap()
  check(load_bookmarks(selected).is_error() and save_bookmark(selected, empty, url, title).is_error()
    and not exists(path), "old lease touched new profile")
  check(close_profile(reopened) == "" and close_profile(reused) == "", "release work leases")
  check(load_bookmarks(alternate).unwrap()[0].title == "Home" and close_profile(home) == ""
    and remove_profile("Home") == "", "damaged a different profile")
end fn

fn refused(lease: profile_lease, source: text)
  let path = lease.directory + "/bookmarks.json"
  let active = Option.Some(lease)
  let empty: array<bookmark> = []
  check(write_bytes_durable(path, to_bytes(source), true).unwrap_or(false), "create invalid file")
  check(load_bookmarks(active).is_error() and save_bookmark(active, empty, url, "New").is_error()
    and read_text(path).unwrap() == source, "overwrote unrecognized file")
end fn

fn damaged()
  let lease = open_profile("Damaged", true).unwrap()
  let path = lease.directory + "/bookmarks.json"
  let prefix = "{\"schema\":\"photon.bookmarks.v1\",\"items\":["
  let entry = "{\"title\":\"Name\",\"url\":\"https://example.org/\"}"
  let valid = prefix + entry + "]}"
  for source in ["", "[]", "{}", "{", prefix + entry + "," + entry + "]}",
    replace_first(valid, "v1", "v2"), replace_first(valid, "items", "other"),
    replace_first(valid, "\"title\":", "\"other\":false,\"title\":"),
    replace_first(valid, "\"title\":", "\"title\":null,\"title\":"),
    replace_first(valid, "\"Name\"", "false"), replace_first(valid, "Name", "Name "),
    replace_first(valid, "Name", "Name\\n"), replace_first(valid, "Name", repeat("a", 161)),
    replace_first(valid, "https://", "file:///"), replace_first(valid, "https://", ""),
    replace_first(valid, "https://", "https://" + userinfo_separator), replace_first(valid, "Name", "Name\\u0000"),
    repeat(" ", 262144) + valid]
    refused(lease, source)
  end for
  check(delete(path).unwrap() and create_private_directory(path).unwrap(), "unsafe file fixture")
  let active = Option.Some(lease)
  let empty: array<bookmark> = []
  let site = lease.directory + "/site/data"
  check(create_private_directory(site).unwrap() and load_bookmarks(active).is_error()
    and save_bookmark(active, empty, url, "Name").is_error() and remove_leased_profile(lease) != ""
    and directory_exists(site) and directory_exists(path), "unsafe path changed profile")
  check(delete(path).unwrap() and close_profile(lease) == "", "close damaged profile")
end fn

fn limits()
  let items: array<bookmark> = []
  let mut i = 0
  while i < 255
    items.push(bookmark { title: "Item", url: other + Convert.i32_to_text(i) })
    i = i + 1
  end while
  let full = save_bookmark(Option.None, items, url, "Last").unwrap()
  check(full.len() == 256 and save_bookmark(Option.None, full, other, "Extra").is_error()
    and save_bookmark(Option.None, full, url, "Edit").is_ok(), "bookmark count limit")
  let large: array<bookmark> = []
  i = 0
  while i < 65
    large.push(bookmark { title: "Item", url: other + Convert.i32_to_text(i) + repeat("x", 4050) })
    i = i + 1
  end while
  check(save_bookmark(Option.None, large, url, "Extra").is_error(), "bookmark byte limit")
end fn

fn main() -> i32
  let base = get_environment_variable("XDG_DATA_HOME").unwrap_or("")
  check(is_absolute(base) and is_private_directory(base).unwrap_or(false), "requires private XDG_DATA_HOME")
  let listing = open_listing(base).unwrap()
  check(listing.count == 0 and close_listing(listing), "requires fresh empty data directory")
  temporary(base)
  persistent()
  damaged()
  limits()
  writeln("Photon bookmark storage passed")
  return 0
end fn
