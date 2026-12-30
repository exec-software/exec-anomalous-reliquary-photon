# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_document

import nil.std.core
import nil.std.io
import nil.std.nildata
import nil.std.text
import photon.document

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn buttons()
  let run = "T|10|16|42|16|#ffffff|0|3|Try|"
  let bg = "R|54|0|44|20|#bbbbbb|"
  let label = "T|54|16|44|16|#000000|0|3|now|"
  let paint = "P1|320|40|#abcdef|3|" + run + bg + label
  let header = "B1|7|2|0|0|2|0|"
  let doc = new_document("", true, 51, "")
  doc.width = 320
  check(accept_frame(doc, "51", 320, header + paint) and doc.status == "ready", "live button paint")
  let state = document_state(doc)
  check(from_json(state).is_ok() and index_of(state, "\"revision\":7") >= 0, "button revision")
  check(index_of(state, ",42,0]") >= 0 and index_of(state, ",44,0]") >= 0, "button across background")
  let action = "press 51 320 7 0"
  check(button_action(doc, action) == action, "presented target")
  for bad in ["press 52 320 7 0", "press 51 319 7 0", "press 51 320 8 0", "press 51 320 7 1",
    "press 51 320 7 2", "press 51 320 7 00", "press 51 320 7 0\n", "activate 51 320 0"]
    check(button_action(doc, bad) == "", "stale or forged button")
  end for
  check(not accept_frame(doc, "51", 320, header + paint), "duplicate button revision")
  check(not accept_frame(doc, "51", 320, "B1|6|1|0|0|" + paint), "earlier button revision")
  check(accept_frame(doc, "51", 320, "B1|8|1|2|2|" + paint), "new button layout")
  check(button_action(doc, action) == "" and button_action(doc, "press 51 320 8 2") != "", "retargeted button")
  check(accept_frame(doc, "51", 320, paint) and button_action(doc, "press 51 320 8 2") == "", "removed button")
  for origin in ["", "http://127.0.0.1:8080"]
    let inert = new_document("", false, 51, origin)
    inert.width = 320
    check(accept_frame(inert, "51", 320, header + paint) and inert.status == "failed", "unexpected event permission")
  end for
  for bad in ["B1|0|1|0|0|", "B1|65536|1|0|0|", "B1|3|1|1|1|", "B1|2|1|2|0|", "B1|3|2|2|2|2|2|",
    "B1|1|257|", "D1|1|0|0|"]
    let invalid = new_document("", true, 51, "")
    invalid.width = 320
    check(accept_frame(invalid, "51", 320, bad + paint) and invalid.status == "failed", "bad event table")
  end for
  let disjoint = new_document("", true, 51, "")
  disjoint.width = 320
  let invalid = header + "P1|320|40|#abcdef|3|" + run + run + label
  check(accept_frame(disjoint, "51", 320, invalid) and disjoint.status == "failed", "unrelated run in button")
end fn

fn main() -> i32
  buttons()
  let doc = new_document("local source stays private", true, 41, "")
  let literal = "π|🚀 </script> \"quotes\" \\"
  let payload = "P1|320|40|#abcdef|2|R|0|0|320|40|#222222|T|10|16|280|16|#ffffff|1|"
    + Convert.i64_to_text(literal.len()) + "|" + literal + "|"
  check(not accept_frame(doc, "41", 320, payload), "unplaced panel")
  doc.width = 320
  check(not accept_frame(doc, "40", 320, "E1"), "retired worker failure")
  check(not accept_frame(doc, "41", 480, "L1"), "stale layout refusal")
  check(accept_frame(doc, "41", 320, "L1") and doc.status == "layout", "recoverable layout")
  check(accept_frame(doc, "41", 320, payload) and doc.status == "ready", "repaint")
  let state = document_state(doc)
  check(from_json(state).is_ok() and index_of(state, "local source") < 0, "private source or invalid JSON")
  check(index_of(state, "[0,0,320,40,\"#222222\"]") >= 0, "checked rectangle")
  check(index_of(state, to_json(string_value(literal).unwrap()).unwrap()) >= 0, "literal text")
  doc.width = 480
  check(not accept_frame(doc, "41", 320, payload) and document_state(doc) == state, "stale redraw")
  check(accept_frame(doc, "41", 320, "E1") and doc.status == "failed", "failed during resize")
  check(doc.frame_json == "" and not accept_frame(doc, "41", 480, "L1"), "revived a failed worker")
  let next = new_document(doc.source, false, 42, "")
  next.width = 320
  check(not accept_frame(next, "41", 320, payload), "replaced generation")
  check(accept_frame(next, "42", 320, "P1|320|1|#ffffff|0|") and next.status == "ready", "empty frame")
  check(accept_frame(next, "42", 320, "P1|320|1|#ffffff|1|Z|") and next.status == "failed", "malformed frame")
  check(index_of(document_state(next), "\"frame\"") < 0 and not next.scripts, "failed panel state")
  let origin = "http://127.0.0.1:8123"
  let linked = new_document("", false, 47, origin)
  linked.width = 320
  check(accept_frame(linked, "47", 320, "D1|1|1|1|" + payload) and linked.status == "ready", "approved link")
  check(index_of(linked.frame_json, ",280,1]") >= 0, "missing link geometry")
  check(travel_action(linked, "activate 47 320 1") == "1", "current activation")
  for stale in ["activate 46 320 1", "activate 47 321 1", "activate 47 320 01", "activate 47 320 -1",
                "activate 47 320 4096", "activate 47 320 /x", "activate 47 320 1\n", "back", "forward"]
    check(travel_action(linked, stale) == "", "stale or malformed activation")
  end for
  linked.back = true
  check(travel_action(linked, "back") == "back", "history state")
  linked.width = 480
  check(travel_action(linked, "activate 47 320 1") == "", "reflowed document")
  let local = new_document("local", false, 48, "")
  local.width = 320
  check(accept_frame(local, "48", 320, "D1|1|1|1|" + payload) and local.status == "failed", "local link grant")
  for prefix in ["D1|1|0|0|", "D1|1|2|2|", "D1|1|1|0|", "D1|1|1|2|", "D1|0|", "D1|257|",
                 "D1|2|1|1|1|1|", "D1|1|01|1|", "A1|1|1|2|/x|"]
    let invalid = new_document("", false, 49, origin)
    invalid.width = 320
    check(accept_frame(invalid, "49", 320, prefix + payload) and invalid.status == "failed", "bad link table")
  end for
  for reason in ["N1", "N2", "N3"]
    let preview = new_document("never paint these bytes", true, 43, origin)
    check(preview.source == "" and not preview.scripts, "network source or script permission")
    preview.width = 320
    check(not accept_frame(preview, "42", 320, reason), "retired fetch replaced its successor")
    check(accept_frame(preview, "43", 320, payload), "loopback frame")
    check(index_of(document_state(preview), origin) >= 0, "missing preview origin")
    preview.width = 400
    check(accept_frame(preview, "43", 320, reason), "network failure during resize")
    check(preview.status == "failed" and preview.frame_json == "" and preview.issue != "", "network error detail")
    check(not accept_frame(preview, "43", 400, "L1"), "late layout revived a cancelled fetch")
  end for
  writeln("Photon document painting and generation checks passed")
  return 0
end fn
