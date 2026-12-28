# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon_composition_tests

import nil.std.core
import nil.std.io
import nil.std.text
import photon.workspaces
import photon.archive
import photon.composition

fn check(ok: bool, reason: text)
  if not ok then panic(reason) end if
end fn

fn arrange(commands: array<text>) -> desktop
  let d = new_desktop()
  for command in commands
    check(apply_layout(d, command) == "", "fixture failed " + command)
  end for
  return d
end fn

fn fixture() -> saved_session
  let d = arrange([
    "new", "move 1 10 20 300 400", "new", "pair", "pick 1",
    "desk-new", "rename Workspace", "new", "fold 3", "new", "stage 4",
    "desk-new", "rename Empty λ", "desk desk-2"
  ])
  # Page order differs from z order. Stage and pair keep their sides even
  # when the left panel was raised last.
  let pages = [
    saved_page { id: 4, url: "https://example.org/stage" },
    saved_page { id: 1, url: "https://example.org/left" },
    saved_page { id: 3, url: "" },
    saved_page { id: 2, url: "https://example.org/right" }
  ]
  return saved_session { layout: d, pages: pages, light: true }
end fn

fn all_spaces()
  let live = arrange([
    "new", "move 1 42 52 520 410", "stage 1", "desk-new", "new", "fold 2",
    "desk-new", "new", "desk-close", "desk desk-1"
  ])
  let incoming = fixture()
  let before = encode_session(incoming).unwrap()
  let generation = live.strip.generation
  let result = photon.composition::combine(live, incoming, "111").unwrap()
  let d = result.layout
  check(d.serial == 6 and d.next_panel == 7, "retired IDs reused")
  check(d.spaces.len() == 5 and d.strip.tabs.len() == 5 and d.strip.active == "desk-5", "desk order or selection")
  check(d.spaces[0].id == "desk-1" and d.spaces[0].stage == 1 and d.spaces[0].panels[0].x == 42, "live Stage")
  check(d.spaces[1].id == "desk-2" and d.spaces[1].panels[0].folded, "live stack")
  check(d.strip.tabs[2].title == "Workspace" and d.strip.tabs[3].title == "Workspace", "duplicate titles")
  check(d.strip.tabs[4].title == "Empty λ" and d.spaces[4].panels.len() == 0, "empty workspace")
  let pair = d.spaces[2]
  check(pair.id == "desk-4" and pair.stage == 4 and pair.pair == 5, "pair sides")
  check(pair.panels[1].id == 4 and pair.panels[1].x == 10 and pair.panels[1].h == 400, "focus or geometry")
  let staged = current_space(d)
  check(staged.stage == 7 and staged.pair == 0 and front(d) == 7 and staged.panels[0].folded, "Stage or fold")
  let pages = result.pages
  check(pages.len() == 4 and pages[0].id == 5 and pages[0].url == "https://example.org/right", "right binding")
  check(pages[1].id == 4 and pages[1].url == "https://example.org/left", "left binding")
  check(pages[2].id == 6 and pages[2].url == "" and pages[3].id == 7, "Home or staged binding")

  # Mutations after the handoff must not leak through nested arrays or records.
  d.strip.tabs[0].title = "Changed"
  d.strip.tabs[2].title = "Changed"
  d.spaces[0].stage = 0
  d.spaces[0].panels[0].x = 100
  pair.panels[1].y = 0
  pages[0].url = ""
  check(apply_layout(d, "new") == "" and apply_layout(d, "desk-new") == "", "extend combined layout")
  check(live.serial == 3 and live.next_panel == 3 and live.spaces.len() == 2, "live counters or spaces changed")
  check(live.strip.generation == generation and live.strip.active == "desk-1", "live selection changed")
  check(live.strip.tabs.len() == 2 and live.strip.tabs[0].title == "Workspace", "live tab changed")
  check(current_space(live).stage == 1 and locate(live, 1).unwrap().x == 42, "live pane changed")
  check(encode_session(incoming).unwrap() == before, "source archive changed")
end fn

fn partial()
  let live = new_desktop()
  let incoming = decode_session(encode_session(fixture()).unwrap()).unwrap()
  let result = photon.composition::combine(live, incoming, "101").unwrap()
  let d = result.layout
  check(d.strip.active == "desk-2" and current_space(d).stage == 1, "fallback to first selected desk")
  check(d.serial == 3 and d.next_panel == 2 and result.pages.len() == 2, "skipped items consumed IDs")
  check(d.strip.tabs[2].title == "Empty λ" and d.spaces[2].panels.len() == 0, "noncontiguous selection")
  let empty = photon.composition::combine(live, incoming, "001").unwrap()
  check(empty.layout.strip.active == "desk-2" and empty.pages.len() == 0, "empty desk import")
  for mask in ["", "0", "11", "1111", "000", "01 ", "1x0", "2 1", "λ1"]
    check(photon.composition::combine(live, incoming, mask).is_error(), "accepted invalid selection " + mask)
  end for
  check(live.strip.active == "desk-1" and live.spaces.len() == 1, "selection changed live desktop")
end fn

fn save_selection()
  let source = fixture()
  let both = select_workspaces(source, "110").unwrap()
  check(both.layout.strip.active == "desk-2", "preserve selected active workspace")
  check(both.layout.strip.tabs[0].title == both.layout.strip.tabs[1].title, "duplicate names merged")
  let staged = select_workspaces(source, "010").unwrap()
  check(staged.layout.serial == 1 and staged.layout.next_panel == 2, "renumber selected IDs")
  check(staged.layout.strip.active == "desk-1" and front(staged.layout) == 2, "renumber active workspace")
  check(current_space(staged.layout).stage == 2 and staged.layout.spaces[0].panels[0].folded, "Stage and fold")
  check(staged.pages[0].url == "" and staged.pages[1].url == "https://example.org/stage", "page bindings")

  # A skipped workspace's name, addresses and retired IDs must not leak into the file.
  source.layout.strip.tabs[1].title = "Private notes"
  source.layout.serial = 2147483647
  source.layout.next_panel = 2147483647
  let before = encode_session(source).unwrap()
  let chosen = select_workspaces(source, "101").unwrap()
  let encoded = encode_session(chosen).unwrap()
  check(not contains(encoded, "Private notes") and not contains(encoded, "example.org/stage"), "omitted metadata")
  check(not contains(encoded, "2147483647"), "retired IDs disclosed")
  let saved = decode_session(encoded).unwrap()
  check(saved.light and saved.layout.strip.active == "desk-1", "theme and first selected workspace")
  check(saved.layout.serial == 2 and saved.layout.next_panel == 2 and saved.pages.len() == 2, "selection size")
  check(saved.layout.strip.tabs[1].title == "Empty λ" and saved.layout.spaces[1].panels.len() == 0, "empty desk")
  let pair = current_space(saved.layout)
  check(pair.stage == 1 and pair.pair == 2 and front(saved.layout) == 1, "preserve pair sides and focus")
  check(pair.panels[1].x == 10 and pair.panels[1].y == 20 and pair.panels[1].w == 300
    and pair.panels[1].h == 400 and saved.pages[1].url == "https://example.org/left", "saved geometry and URL")
  check(encode_session(saved).unwrap() == encoded, "selection round trip")
  chosen.layout.strip.tabs[0].title = "Edited"
  chosen.layout.spaces[0].panels[1].x = 99
  chosen.pages[0].url = ""
  for mask in ["", "00", "000", "10x", "10 1", "1111", "λ0"]
    check(select_workspaces(source, mask).is_error(), "accepted invalid save selection " + mask)
  end for
  check(encode_session(source).unwrap() == before, "selection mutated source")
  source.light = false
  let blank = decode_session(encode_session(select_workspaces(source, "001").unwrap()).unwrap()).unwrap()
  check(not blank.light and blank.layout.serial == 1 and blank.layout.next_panel == 0
    and blank.pages.len() == 0 and front(blank.layout) == 0, "dark session with only an empty workspace")
end fn

fn rail_order()
  let d = arrange(["new", "new", "new", "new", "drop 2", "pick 3"])
  let source = saved_session { layout: d, light: false, pages: [
    saved_page { id: 4, url: "https://example.org/last" },
    saved_page { id: 3, url: "https://example.org/middle" },
    saved_page { id: 1, url: "https://example.org/first" }
  ] }
  let saved = decode_session(encode_session(select_workspaces(source, "1").unwrap()).unwrap()).unwrap()
  check(front(saved.layout) == 2 and saved.layout.next_panel == 3, "renumber sparse rail")
  let added = photon.composition::combine(arrange(["new"]), saved, "1").unwrap()
  let layout = added.layout
  check(front(layout) == 3 and current_space(layout).panels[1].id == 4, "import changed stacking")
  check(added.pages[1].id == 4 and added.pages[1].url == "https://example.org/last", "import lost binding")
  for expected in [4, 2, 3]
    check(apply_layout(layout, "panel-next") == "" and front(layout) == expected, "import changed rail order")
  end for
end fn

fn limits()
  let incoming = fixture()
  let live = new_desktop()
  while live.spaces.len() < 9
    check(apply_layout(live, "desk-new") == "", "fill strip")
  end while
  while live.next_panel < 10
    check(apply_layout(live, "new") == "", "fill desktop")
  end while
  check(photon.composition::combine(live, incoming, "101").is_error(), "workspace overflow")
  let full = photon.composition::combine(live, incoming, "010").unwrap().layout
  check(full.spaces.len() == 10 and full.next_panel == 12, "exact capacity")
  check(apply_layout(live, "new") == "", "add live panel")
  check(photon.composition::combine(live, incoming, "100").is_error(), "panel overflow")
  check(live.spaces.len() == 9 and live.next_panel == 11 and front(live) == 11, "overflow changed live desktop")

  let near = new_desktop()
  near.serial = 2147483646
  near.next_panel = 2147483645
  check(photon.composition::combine(near, incoming, "101").is_error(), "workspace ID overflow")
  let last = photon.composition::combine(near, incoming, "100").unwrap().layout
  check(last.strip.active == "desk-2147483647" and front(last) == 2147483646, "last IDs")
  check(apply_layout(last, "panel-next") == "" and front(last) == 2147483647, "cycle to last ID")
  check(apply_layout(last, "panel-next") == "" and front(last) == 2147483646, "wrap from last ID")
  near.next_panel = 2147483646
  check(photon.composition::combine(near, incoming, "010").is_error(), "panel ID overflow")
  near.next_panel = 2147483647
  check(photon.composition::combine(near, incoming, "001").is_ok(), "empty desk needs no panel ID")

  let stale = new_desktop()
  stale.strip.generation = 9223372036854775805
  check(photon.composition::combine(stale, incoming, "101").is_error(), "final selection exceeded strip generation")
  check(stale.strip.tabs.len() == 1 and stale.spaces.len() == 1 and stale.next_panel == 0, "partial import")
end fn

fn main() -> i32
  all_spaces()
  partial()
  save_selection()
  rail_order()
  limits()
  writeln("Photon session composition passed")
  return 0
end fn
