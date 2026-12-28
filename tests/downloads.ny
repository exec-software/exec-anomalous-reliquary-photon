# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.downloads

import nil.std.core
import nil.std.text
import nil.std.io
import photon.downloads
import photon.address

# Empty userinfo is forbidden even when no username is present.
const userinfo_separator: text = "@"

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn event(id: text, state: text, name: text, total: text) -> text
  return "{\"id\":" + id + ",\"state\":\"" + state + "\",\"url\":\"https://example.org/data\","
    + "\"name\":\"" + name + "\",\"received\":0,\"total\":" + total + ",\"detail\":\"\"}"
end fn

fn packet(id: i64, state: text) -> text
  return event(Convert.i64_to_text(id), state, "Light λ.dat", "-1")
end fn

fn main() -> i32
  check(display_source("http://intranet_lab./20%") and not display_source("file:///etc")
    and not display_source("https:///data") and not display_source("https://" + userinfo_separator + "example.org/"),
    "display-only URL rules")
  let list = new_downloads()
  for bad in ["", "{}", "null", packet(0, "requested"), packet(1, "completed"), packet(1, "other"),
    event("1.2", "requested", "file", "3"), event("1", "requested", "file", "-2"),
    event("1", "requested", "file", "null"), event("1", "requested", "file", "\"4\"")]
    check(not receive_download(list, 11, bad), "accepted invalid download event")
  end for
  for name in ["", "../folder", "a/b", "a\\\\b", ".profile", "file\\nname", "x\\u202egpj.exe", repeat("x", 181)]
    check(not receive_download(list, 11, event("1", "requested", name, "3")), "unsafe suggested name")
  end for
  check(list.items.len() == 0, "invalid event inserted a row")
  check(receive_download(list, 11, packet(1, "requested")), "first pending request")
  let first = list.items[0].serial
  check(not receive_download(list, 11, packet(2, "requested")), "second simultaneous request on same view")
  check(not receive_download(list, 11, packet(1, "completed")), "completed without a decision")
  check(not receive_download(list, 12, packet(1, "cancelled")), "different owner")
  check(receive_download(list, 12, packet(1, "requested")), "other view")
  check(find_download(list, first).unwrap().owner == 11, "new request stole pending chooser")
  let saved = find_download(list, first).unwrap()
  saved.path = "/tmp/selected"
  saved.state = "progress"
  check(not receive_download(list, 11, event("1", "progress", "different", "-1")), "changed name")
  check(receive_download(list, 11, packet(1, "progress")), "progress")
  check(receive_download(list, 11, packet(1, "completed")), "completion")
  retire_downloads(list, 11)
  check(saved.state == "completed", "close replaced a completed download")
  check(saved.path == "/tmp/selected" and find_download(list, first).is_none(), "choice replay")
  check(not receive_download(list, 11, packet(1, "cancelled")), "reopened terminal row")
  clear_finished(list)
  check(list.items.len() == 1 and list.items[0].owner == 12, "cleared an active row")
  let waiting = list.items[0].serial
  let mut i: i64 = 2
  while i <= 40
    check(receive_download(list, 11, packet(i, "requested")), "insert")
    check(receive_download(list, 11, packet(i, "cancelled")), "cancel")
    i = i + 1
  end while
  check(list.items.len() == 32 and list.items[0].transfer == 40, "history bound or order")
  check(find_download(list, waiting).is_some(), "evicted pending decision")
  retire_downloads(list, 12)
  clear_finished(list)
  check(list.items.len() == 0, "closed view left active transfer")
  check(receive_download(list, 13, packet(1, "requested")) and list.items[0].serial != first, "reused row ID")
  check(receive_download(list, 13, packet(1, "failed")), "interrupted before approval")
  writeln("Photon download decisions passed")
  return 0
end fn
