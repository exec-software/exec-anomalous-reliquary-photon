# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_links

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.page
import photon.engine.layout
import photon.engine.frame
import photon.engine.links

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn envelope(source: text, width: i32, expected: text)
  let doc = prepare_page(source, false).unwrap()
  let page = layout_page(doc.tree, doc.styles, width).unwrap()
  let plain = encode_frame(page).unwrap()
  let linked = linked_frame(doc.tree, page, plain)
  check(linked == expected + plain, "link mapping or P1 content changed")
end fn

fn mapping()
  let source = "<A HREF='/a|λ?x&amp;y'>Open <strong style='background:#abc'>now</strong></A> suffix"
    + "<a href='/last'>final</a>"
  envelope(source, 800, "A1|3|0|9|/a|λ?x&y|2|9|/a|λ?x&y|4|5|/last|")
  envelope("<a href='outer'>a<a href='inner'>b</a>c</a>", 800, "A1|3|0|5|outer|1|5|inner|2|5|outer|")
  envelope("<a href='outer'>a<a>b</a>c</a>", 800, "A1|2|0|5|outer|2|5|outer|")
  envelope("<span href='/wrong'>text</span><a hidden href='/hidden'>no</a><a href='/empty'></a>", 320, "")
  for bad in ["", "#", "#part", "two words", "&#9;tab", "&#10;line", "&#13;line", "/bad&#127;", repeat("a", 2049)]
    envelope("<a href='" + bad + "'>text</a>", 320, "")
  end for
end fn

fn reflow()
  let doc = prepare_page("<a href='x'>" + repeat("W", 48) + "</a>", false).unwrap()
  for width in [160, 2048, 160]
    let page = layout_page(doc.tree, doc.styles, width).unwrap()
    let plain = encode_frame(page).unwrap()
    let count = page.items.len() as i32
    check((width == 160 and count > 1) or (width == 2048 and count == 1), "fixture did not wrap")
    let mut prefix = "A1|" + Convert.i32_to_text(count) + "|"
    let mut i = 0
    while i < count
      prefix = prefix + Convert.i32_to_text(i) + "|1|x|"
      i = i + 1
    end while
    check(linked_frame(doc.tree, page, plain) == prefix + plain, "stale link geometry after reflow")
  end for
end fn

fn budgets()
  let doc = prepare_page("<a href='x'>" + repeat("x<br>", 257) + "</a>", false).unwrap()
  let page = layout_page(doc.tree, doc.styles, 320).unwrap()
  let plain = encode_frame(page).unwrap()
  let linked = linked_frame(doc.tree, page, plain)
  check(page.items.len() == 257 and starts_with(linked, "A1|256|0|1|x|"), "link count")
  check(index_of(linked, "|255|1|x|" + plain) >= 0, "first 256 runs or trailing paint lost")
  let long = repeat("q", 2048)
  let large = prepare_page("<a href='" + long + "'>" + repeat("y<br>", 32) + "</a>", false).unwrap()
  let drawn = layout_page(large.tree, large.styles, 320).unwrap()
  let paint = encode_frame(drawn).unwrap()
  let result = linked_frame(large.tree, drawn, paint)
  check(starts_with(result, "A1|31|0|2048|" + long + "|"), "metadata limit")
  check(result.len() - paint.len() <= 65536 and index_of(result, "|30|2048|" + long + "|" + paint) >= 0, "metadata bytes")
  let mut full = long
  while full.len() < 524288
    full = full + full
  end while
  check(linked_frame(doc.tree, page, full) == full, "extended a full frame")
end fn

fn main() -> i32
  mapping()
  reflow()
  budgets()
  writeln("Photon anchor mapping, reflow and link budgets passed")
  return 0
end fn
