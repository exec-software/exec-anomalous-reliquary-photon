# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_page

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.page
import photon.engine.layout
import photon.engine.svg

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn draw(doc: styled_page, width: i32) -> display_list
  let answer = layout_page(doc.tree, doc.styles, width)
  if answer.is_error() then panic(answer.unwrap_error()) end if
  return answer.unwrap()
end fn

fn main() -> i32
  let source = "<style>p { color: #030; margin: 0; padding: 10px; background: #abc; }</style>"
    + "<p id='n'><b>Seed</b></p><script>const t = document.getElementById('n');"
    + "t.textContent = t.textContent + ' & <code> ' + (2 + 5 * 8);</script>"
  let quiet = prepare_page(source, false).unwrap()
  let live = prepare_page(source, true).unwrap()
  let original = draw(quiet, 420)
  let page = draw(live, 420)
  check(original.items.len() == 2 and original.items[1].content == "Seed" and original.items[1].bold, "disabled")
  check(page.items.len() == 2 and page.items[1].content == "Seed & <code> 42", "script to paint")
  check(page.items[0].color == "#aabbcc" and page.items[0].height == 40 and page.height == 40, "box size")
  check(page.items[1].x == 10 and page.items[1].y == 26 and page.items[1].color == "#003300", "baseline")
  let svg = paint_svg(page).unwrap()
  check(index_of(svg, "Seed &amp; &lt;code&gt; 42") >= 0 and index_of(svg, "<script") < 0, "static output")
  let narrow = draw(live, 160)
  check(narrow.height > page.height and narrow.items.len() > page.items.len(), "reflow")
  check(paint_svg(draw(live, 420)).unwrap() == svg, "repeatable reflow")
  let mixed = draw(prepare_page("<div>A <strong>B</strong> C<br> D</div><div hidden>E</div>", false).unwrap(), 240)
  check(mixed.items.len() == 4 and mixed.items[0].y == mixed.items[1].y, "inline flow")
  check(mixed.items[1].bold and mixed.items[2].x > mixed.items[1].x and mixed.items[3].y > mixed.items[2].y, "break")
  let word = draw(prepare_page("<p>Welcome to Pho<!-- split -->ton!</p>", false).unwrap(), 160)
  check(word.items.len() == 3 and word.items[0].y < word.items[1].y and word.items[1].y == word.items[2].y, "comment inside a word")
  let span = draw(prepare_page("<p>Welcome to Pho<strong style='background:#123;color:white'>ton</strong>!</p>", false).unwrap(), 160)
  check(span.items.len() == 5 and span.items[1].y == span.items[3].y and span.items[3].y == span.items[4].y, "inline word")
  check(span.items[2].kind == "rect" and span.items[2].color == "#112233" and span.items[3].color == "#ffffff", "inline background")
  let bars = prepare_page("<div style='width:50%;background:#fff'><div style='width:25%;background:#000'>x</div></div>", false).unwrap()
  let scaled = draw(bars, 640)
  check(scaled.items[0].width == 320 and scaled.items[1].width == 80 and draw(bars, 320).items[1].width == 40, "percent reflow")
  let wrapped = draw(prepare_page("<p>" + repeat("λ", 120) + "</p>", false).unwrap(), 160)
  let mut text_out = ""
  for run in wrapped.items
    check(valid_source(run.content) and run.x + run.width <= 160, "long word inside width")
    text_out = text_out + run.content
  end for
  check(text_out == repeat("λ", 120), "preserve UTF-8")
  check(layout_page(live.tree, live.styles, 159).is_error(), "minimum width")
  check(layout_page(live.tree, live.styles, 2049).is_error(), "maximum width")
  let tall = prepare_page(repeat("<br>", 420), false).unwrap()
  check(layout_page(tall.tree, tall.styles, 300).is_error(), "height limit")
  let bad = "<script src='remote'></script>"
  check(prepare_page(bad, false).is_ok() and prepare_page(bad, true).is_error(), "external source")
  check(prepare_page(repeat("<script></script>", 9), true).is_error(), "script count")
  check(prepare_page(source + "<script>fetch('unavailable');</script>", true).is_error(), "no partial page")
  let changing = "<p id='a'>safe</p><script>document.getElementById('s').textContent = 'unexpected()';</script>"
    + "<script id='s'>document.getElementById('a').textContent = 'initial';</script>"
  let fixed = prepare_page(changing, true).unwrap()
  check(text_content(fixed.tree, element_by_id(fixed.tree, "a")) == "initial", "original program only")
  writeln("Photon local page pipeline, reflow and static painting passed")
  return 0
end fn
