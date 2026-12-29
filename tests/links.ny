# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.links

import nil.std.core
import nil.std.io
import photon.links

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn main() -> i32
  let source = "https://example.org/reading"
  let target = "https://example.org/article?a=1&b=2#text"
  let offer = offer_link(1, 7, source, target)
  check(offer.destination == target and matches_link(offer, "1", 7, source), "valid link")
  check(not matches_link(offer, "01", 7, source), "noncanonical decision")
  check(not matches_link(offer, "1", 8, source), "different view")
  check(not matches_link(offer, "1", 7, source + "#later"), "changed page")
  check(not matches_link(offer_link(2, 7, source, target), "1", 7, source), "repeated address")
  check(not matches_link(no_link(), "", 0, ""), "empty request")
  check(offer_link(3, 0, source, target).serial == "", "unmounted view")
  check(offer_link(4, 7, "", target).serial == "", "missing source")
  check(offer_link(0, 7, source, target).serial == "", "invalid serial")
  for value in ["", "search terms", "example.org", "/article", "mailto:test", "file:///tmp/local",
    "javascript:1", "https://example.org/%xx", "https://example.org/a\nb"]
    check(offer_link(5, 7, source, value).serial == "", "invalid panel link")
  end for
  let large = offer_link(9223372036854775807, 7, source, "http://localhost:8811/")
  check(matches_link(large, "9223372036854775807", 7, source), "serial lost precision")
  writeln("Photon panel link decisions passed")
  return 0
end fn
