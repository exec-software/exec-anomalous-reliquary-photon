# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.worker

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.page
import photon.engine.layout
import photon.engine.frame
import photon.engine.links
import photon.engine.buttons

# The broker appends one LF after the exact source bytes. Restore only the
# LFs inside that byte count, including a trailing LF in the original file.
fn worker_source(length: i32) -> Option<text>
  if length < 0 or length > 65536 then return Option.None end if
  let data: array<u8> = []
  while true
    let line = read_line_option()
    if line.is_none() then return Option.None end if
    let part = line.unwrap()
    if part.len() > length - data.len() then return Option.None end if
    # Avoid a temporary byte array per line on newline-heavy input.
    if part.len() == length then return line end if
    let mut i = 0
    while i < part.len()
      data.push(byte_at(part, i as i64) as u8)
      i = i + 1
    end while
    if data.len() == length then break end if
    data.push(10 as u8)
  end while
  let source = try_from_bytes(data)
  if source.is_error() then return Option.None end if
  return Option.Some(source.unwrap())
end fn

fn worker_failure() -> i32
  writeln("E1")
  flush()
  return 1
end fn

pub fn run_worker(length: i32, scripts: bool) -> i32
  let source = worker_source(length)
  if source.is_none() then return worker_failure() end if
  let result = prepare_page(source.unwrap(), scripts)
  if result.is_error() then return worker_failure() end if
  let doc = result.unwrap()
  let mut buttons = new_buttons(0, 0)
  let mut revision = 0

  # A resize may recover from a narrow viewport. Keep the prepared DOM
  # and never re-evaluate a document's scripts on subsequent requests.
  while true
    let request = read_line_option()
    if request.is_none() then break end if
    let line = request.unwrap()
    if line.len() > 24 then return worker_failure() end if
    let words = nil.std.text::split(line, " ")
    let links = not scripts and words.length() == 2 and words.items[0] == "links"
    let click = scripts and words.length() == 4 and words.items[0] == "click"
    let events = click or (scripts and words.length() == 2 and words.items[0] == "events")
    let pixels = if links or events then words.items[1] else line end if
    if pixels.len() < 3 or pixels.len() > 4 then return worker_failure() end if
    let width = Convert.try_to_i64(pixels).unwrap_or(-1)
    if width < 160 or width > 2048 or Convert.i64_to_text(width) != pixels then return worker_failure() end if
    if click and not dispatch_button(doc, buttons, width as i32, words.items[2], words.items[3]) then
      return worker_failure()
    end if
    if events then
      if revision >= 65535 then return worker_failure() end if
      revision = revision + 1
    end if
    buttons = new_buttons(width as i32, revision)
    let page = layout_page(doc.tree, doc.styles, width as i32)
    if page.is_error() then
      writeln("L1")
    else
      let frame = encode_frame(page.unwrap())
      if frame.is_error() then return worker_failure() end if
      if links then
        writeln(linked_frame(doc.tree, page.unwrap(), frame.unwrap()))
      else if events then
        writeln(button_frame(doc, page.unwrap(), frame.unwrap(), buttons))
      else
        writeln(frame.unwrap())
      end if
    end if
    flush()
  end while
  return 0
end fn
