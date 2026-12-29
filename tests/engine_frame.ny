# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_frame

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.page
import photon.engine.layout
import photon.engine.frame
import photon.engine.svg

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn round_trip()
  let source = "<style>strong { background: #fed; color: #316 }</style>"
    + "<div style='background:#007'></div><p>λ|🌙 <strong id='n'>Seed</strong></p>"
    + "<script>document.getElementById('n').textContent = 'literal | <tag> & ' + 42;</script>"
  let doc = prepare_page(source, true).unwrap()
  for width in [160, 420, 2048]
    let page = layout_page(doc.tree, doc.styles, width).unwrap()
    let encoded = encode_frame(page).unwrap()
    let decoded = decode_frame(encoded, width).unwrap()
    check(encode_frame(decoded).unwrap() == encoded, "changed wire representation")
    let svg = paint_svg(decoded).unwrap()
    check(svg == paint_svg(page).unwrap(), "different SVG after frame round trip")
    check(index_of(svg, "&lt;tag&gt;") >= 0 and index_of(svg, "<tag>") < 0, "markup was not literal")
    check(decode_frame(encoded, 800).is_error(), "wrong viewport")
  end for
end fn

fn reject_fields()
  let header = "P1|320|40|#abcdef|1|"
  let rect = "R|0|0|320|40|#000000|"
  let run = "T|10|16|200|16|#ffffff|1|"
  let valid = header + run + "7|π|🚀|"
  let item = decode_frame(valid, 320).unwrap().items[0]
  check(item.bold and item.content == "π|🚀" and item.owner == -1, "literal delimiters or worker handle")
  check(decode_frame("P1|320|1|#ffffff|0|", 320).is_ok(), "empty page")
  check(decode_frame(header + rect, 320).is_ok(), "full bounds")
  let mut n = 0
  while n < valid.len()
    check(decode_frame(valid.substr(0, n), 320).is_error(), "accepted a truncated frame")
    n = n + 1
  end while
  for bad in ["P2|320|40|#abcdef|1|", "P1|0320|40|#abcdef|1|", "P1|320|0|#abcdef|1|",
              "P1|320|8193|#abcdef|1|", "P1|320|40|#ABCDEF|1|", "P1|320|40|#abcdeg|1|",
              "P1|320|40|#abcdef|0|", "P1|320|40|#abcdef|2|", "P1|320|40|#abcdef|+1|",
              "P1|320|40|#abcdef|9999999999999999999999999999999999999999999999|"]
    check(decode_frame(bad + rect, 320).is_error(), "accepted malformed header")
  end for
  for bad in [rect + rect, rect + "\n", rect + "|", rect + "x", "Z|0|0|1|1|#000000|",
              "R|-1|1|2|3|#000000|", "R|1|0|320|40|#000000|", "R|0|1|320|40|#000000|",
              "R|0|0|0|1|#000000|", "R|0|0|1|1|#00000\"|", "R|0|0|1|1|#123|",
              "T|0|15|40|16|#abcdef|0|1|a|", "T|0|16|40|7|#abcdef|0|1|a|",
              "T|0|16|40|16|#abcdef|2|1|a|", "T|0|16|1|16|#abcdef|1|2|ab|",
              run + "0||", run + "01|a|", run + "1|ab|", run + "1|π|", run + "3|ab|",
              run + "1|\t|", run + "1|\n|", run + "1|\r|", run + "1|" + from_byte(255) + "|"]
    check(decode_frame(header + bad, 320).is_error(), "accepted malformed operation")
  end for
  for bad in [from_bytes([192 as u8, 128 as u8]), from_bytes([237 as u8, 160 as u8, 128 as u8]),
              from_bytes([239 as u8, 191 as u8, 190 as u8]), from_bytes([244 as u8, 144 as u8, 128 as u8, 128 as u8])]
    let length = Convert.i32_to_text(bad.len() as i32)
    check(decode_frame(header + run + length + "|" + bad + "|", 320).is_error(), "invalid XML scalar")
  end for
  check(decode_frame("P1|320|100|#ffffff|1|T|0|80|60|73|#abcdef|0|1|a|", 320).is_error(), "oversize font")
  let page = decode_frame(valid, 320).unwrap()
  page.items[0].content = "x\ny"
  check(encode_frame(page).is_error(), "sent a line break")
  page.items[0].content = "valid"
  page.items[0].kind = "image"
  check(encode_frame(page).is_error(), "sent an unsupported operation")
end fn

fn budgets()
  let mut rects = "R|0|0|1|1|#000000|"
  let mut n = 1
  while n < 4096
    rects = rects + rects
    n = n * 2
  end while
  let header = "P1|2048|8192|#abcdef|"
  check(decode_frame(header + "4096|" + rects, 2048).is_ok(), "lost final operation")
  check(decode_frame(header + "4097|" + rects + "R|0|0|1|1|#000000|", 2048).is_error(), "operation limit")
  let mut word = "🚀"
  while word.len() < 2048
    word = word + word
  end while
  let mut runs = "T|0|8|2048|8|#abcdef|0|2048|" + word + "|"
  let mut count = 1
  while count < 64
    runs = runs + runs
    count = count * 2
  end while
  check(decode_frame(header + "64|" + runs, 2048).is_ok(), "text budget boundary")
  let extra = "T|0|8|20|8|#abcdef|0|1|x|"
  check(decode_frame(header + "65|" + runs + extra, 2048).is_error(), "aggregate text budget")
  check(decode_frame(header + "256|" + runs + runs + runs + runs, 2048).is_error(), "frame byte budget")
end fn

fn main() -> i32
  round_trip()
  reject_fields()
  budgets()
  writeln("Photon paint frame checks passed")
  return 0
end fn
