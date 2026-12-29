# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.closed

import nil.std.core
import nil.std.io
import nil.std.text
import photon.workspaces
import photon.closed

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn position() -> pane
  return pane { id: 2, x: 50, y: 60, w: 700, h: 720, folded: true }
end fn

fn validate_close()
  let list = new_closed()
  let item = position()
  let separator = "@"
  for bad in ["", "search terms", "example.org", "file:///tmp/a", "javascript:123",
    "https://" + separator + "example.org/", "https://example.org/a\nb", "https://example.org/%xx",
    "https://example.org/" + repeat("x", 4096)]
    remember_panel(list, "desk-1", item, bad)
  end for
  remember_panel(list, "", item, "https://example.org/")
  item.w = 951
  remember_panel(list, "desk-1", item, "https://example.org/")
  check(list.items.len() == 0 and list.serial == 0, "invalid close changed the list")
  list.serial = 9223372036854775806
  remember_panel(list, "desk-1", position(), "https://example.org/")
  remember_panel(list, "desk-1", position(), "https://example.org/next")
  check(list.items.len() == 1 and list.items[0].serial == "9223372036854775807",
    "exhausted serial wrapped or displaced the previous visit")
end fn

fn placement_and_identity()
  let list = new_closed()
  let other = new_closed()
  let item = position()
  let url = "https://example.org/a?x=1#two"
  remember_panel(list, "desk-1", item, url)
  let first = list.items[0].serial
  item.x = 90
  item.y = 30
  item.w = 180
  item.h = 140
  remember_panel(list, "desk-2", item, url)
  let second = list.items[0].serial
  let prior = find_closed(list, first).unwrap()
  check(prior.workspace_id == "desk-1" and prior.url == url and prior.x == 50 and prior.y == 60
    and prior.w == 700 and prior.h == 720, "close retained a mutable pane")
  check(first != second and list.items.len() == 2 and list.items[0].w == 180, "merged duplicate visits")
  check(other.items.len() == 0 and find_closed(other, first).is_none(), "closed rows crossed windows")
  remember_panel(list, "desk-1", item, "http://localhost:8181/")
  let third = list.items[0].serial
  forget_panel(list, "0" + second)
  check(list.items.len() == 3 and find_closed(list, "0" + second).is_none(), "noncanonical serial matched")
  forget_panel(list, second)
  forget_panel(list, second)
  check(list.items.len() == 2 and list.items[0].serial == third and list.items[1].serial == first
    and find_closed(list, second).is_none(), "stale close selected another row")
  remember_panel(list, "desk-2", item, url)
  let fourth = list.items[0].serial
  forget_workspace(list, "desk-1")
  check(list.items.len() == 1 and list.items[0].serial == fourth and find_closed(list, first).is_none()
    and find_closed(list, third).is_none(), "removed the wrong workspace visits")
  clear_closed(list)
  check(list.items.len() == 0, "clear left addresses behind")
  remember_panel(list, "desk-2", item, url)
  check(list.items[0].serial != fourth and find_closed(list, first).is_none()
    and find_closed(list, fourth).is_none(), "clear recycled an old serial")
end fn

fn bounded_order()
  let list = new_closed()
  let item = position()
  let prefix = "https://example.org/"
  let mut i = 0
  while i <= panel_limit
    remember_panel(list, "desk-1", item, prefix + Convert.i32_to_text(i))
    i = i + 1
  end while
  check(list.items.len() == panel_limit and find_closed(list, "1").is_none(), "oldest row not evicted")
  remember_panel(list, "desk-1", item, "")
  i = panel_limit
  for entry in list.items
    check(entry.url == prefix + Convert.i32_to_text(i), "wrong recency order")
    i = i - 1
  end for
end fn

fn main() -> i32
  validate_close()
  placement_and_identity()
  bounded_order()
  writeln("Photon closed panel history passed")
  return 0
end fn
