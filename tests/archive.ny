# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon_archive_tests

import nil.std.core
import nil.std.io
import nil.std.text
import photon.workspaces
import photon.archive

fn check(ok: bool, reason: text)
  if not ok then panic(reason) end if
end fn

fn changed(source: text, before: text, after: text)
  let altered = replace_first(source, before, after)
  check(altered != source, "fixture missing " + before)
  check(decode_session(altered).is_error(), "accepted " + after)
end fn

fn fixture() -> saved_session
  let d = new_desktop()
  for action in [
    "rename Research \"λ\"", "new", "move 1 820 860 180 140", "fold 1",
    "new", "new", "move 3 42 52 520 410", "pair", "pick 2",
    "desk-new", "rename Research \"λ\"", "desk-new", "new", "desk-close", "desk desk-1"
  ]
    check(apply_layout(d, action) == "", "fixture action failed " + action)
  end for
  # Host order and stacking order need not agree.
  let pages = [
    saved_page { id: 2, url: "https://example.org/λ?a=b&c=d#here" },
    saved_page { id: 1, url: "" },
    saved_page { id: 3, url: "http://localhost:8080/" }
  ]
  return saved_session { layout: d, pages: pages, light: false }
end fn

fn round_trip() -> text
  let encoded = encode_session(fixture()).unwrap()
  let copy = decode_session(encoded).unwrap()
  let d = copy.layout
  check(not copy.light and d.strip.active == "desk-1", "theme or selection changed")
  check(d.strip.tabs[1].title == "Research \"λ\"" and d.spaces[1].panels.len() == 0, "empty desk")
  check(d.serial == 3 and d.next_panel == 4, "reused a retired identifier")
  let space = current_space(d)
  check(space.stage == 2 and space.pair == 3 and front(d) == 2, "pair order or focus")
  check(space.panels[0].folded and space.panels[0].id == 1, "stack and roll-up")
  check(space.panels[1].x == 42 and space.panels[1].h == 410, "free placement")
  check(copy.pages[0].url == "" and copy.pages[1].url == "http://localhost:8080/", "page binding")
  check(copy.pages[2].url == "https://example.org/λ?a=b&c=d#here", "URL changed")
  check(encode_session(copy).unwrap() == encoded, "noncanonical round trip")
  check(apply_layout(d, "stage 2") == "", "single Stage")
  check(decode_session(encode_session(copy).unwrap()).unwrap().layout.spaces[0].stage == 2, "lost Stage")
  check(apply_layout(d, "desk-move desk-1 1") == "", "move staged workspace")
  let moved = decode_session(encode_session(copy).unwrap()).unwrap()
  check(moved.layout.spaces[0].id == "desk-2" and moved.layout.strip.tabs[1].id == "desk-1", "lost tab order")
  check(front(moved.layout) == 2 and current_space(moved.layout).stage == 2, "lost moved selection")
  check(moved.pages[2].url == copy.pages[2].url, "lost moved address")
  let blank = saved_session { layout: new_desktop(), pages: [], light: true }
  let home = decode_session(encode_session(blank).unwrap()).unwrap()
  check(home.light and home.pages.len() == 0, "blank field")
  return encoded
end fn

fn limits()
  let d = new_desktop()
  let pages: array<saved_page> = []
  let root = "https://example.org/"
  let address = root + repeat("a", 4096 - root.len() as i64)
  let mut i = 0
  while i < 12
    if i > 0 and i < 10 then
      check(apply_layout(d, "desk-new") == "", "create another desk")
    end if
    check(apply_layout(d, "new") == "", "open another panel")
    pages.push(saved_page { id: front(d), url: address })
    i = i + 1
  end while
  let snapshot = saved_session { layout: d, pages: pages, light: true }
  let source = encode_session(snapshot).unwrap()
  let decoded = decode_session(source).unwrap()
  check(decoded.layout.spaces.len() == 10 and decoded.pages.len() == 12, "full session")
  check(decoded.pages[11].url == address, "long address")
  changed(source, "\"desks\":[", "\"desks\":[{},")
  changed(source, "\"id\":12,", "\"id\":1,")
  changed(source, "\"url\":\"https://", "\"url\":\"https://a")
  let extra = "{\"id\":13,\"x\":0,\"y\":0,\"w\":200,\"h\":200,\"folded\":false,\"url\":\"\"},"
  let more = replace_first(source, "\"nextPanel\":12", "\"nextPanel\":13")
  changed(more, "\"panels\":[", "\"panels\":[" + extra)
end fn

fn main() -> i32
  limits()
  let optics = decode_session(read_text("examples/Optics.photon").unwrap()).unwrap()
  check(optics.layout.spaces.len() == 3 and optics.pages.len() == 4, "example dimensions")
  check(optics.pages[0].url == "https://en.wikipedia.org/wiki/Photon" and not optics.light, "example page")
  let source = round_trip()
  check(decode_session("").is_error() and decode_session("[]").is_error(), "missing session")
  check(decode_session(repeat(" ", 131073) + source).is_error(), "oversize input")
  changed(source, "photon.session.v1", "photon.session.v2")
  changed(source, "\"light\":false", "\"light\":0")
  changed(source, "\"light\":false", "\"light\":false,\"light\":true")
  changed(source, "\"light\":false", "\"light\":false,\"grants\":[]")
  changed(source, "\"active\":\"desk-1\"", "\"active\":\"desk-3\"")
  changed(source, "\"serial\":3", "\"serial\":1")
  changed(source, "\"nextPanel\":4", "\"nextPanel\":2")
  changed(source, "\"nextPanel\":4", "\"nextPanel\":4294967305")
  changed(source, "desk-2", "desk-1")
  changed(source, "desk-2", "desk-02")
  changed(source, "Research", "Bad\\nname")
  changed(source, "Research", repeat("a", 66))
  changed(source, "\"id\":1", "\"id\":3")
  changed(source, "\"x\":820", "\"x\":821")
  changed(source, "\"y\":860", "\"y\":-1")
  changed(source, "\"w\":180", "\"w\":179")
  changed(source, "\"h\":140", "\"h\":140.0")
  changed(source, "\"h\":140", "\"h\":\"140\"")
  changed(source, "\"stage\":2", "\"stage\":3")
  changed(source, "\"stage\":2", "\"stage\":0")
  changed(source, "\"pair\":3", "\"pair\":9")
  changed(source, "\"folded\":false", "\"folded\":true")
  changed(source, "\"url\":\"\"", "\"url\":null")
  changed(source, "\"url\":\"\"", "\"url\":\"search words\"")
  changed(source, "\"url\":\"\"", "\"url\":\"file:///not-web\"")
  changed(source, "\"url\":\"\"", "\"url\":\"https://example.org/\\u0000\"")
  let snapshot = fixture()
  snapshot.pages[0].url = "javascript:void(0)"
  check(encode_session(snapshot).is_error(), "saved a non-web URL")
  snapshot.pages[0].url = ""
  snapshot.pages[0].id = 3
  check(encode_session(snapshot).is_error(), "saved duplicate page binding")
  writeln("Photon session archive passed")
  return 0
end fn
