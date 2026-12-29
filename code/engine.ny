# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon_engine

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.text
import photon.engine.page
import photon.engine.layout
import photon.engine.svg
import photon.engine.canvas

const usage: text = "Use photon render|preview [--scripts] [--width 160..2048] FILE."

fn run() -> text
  if arg_count() < 2 then return usage end if
  let mode = arg(0)
  if mode != "render" and mode != "preview" then return usage end if
  let mut scripts = false
  let mut width = 800
  let mut sized = false
  let mut i: i64 = 1
  while i + 1 < arg_count()
    let option = arg(i)
    if option == "--scripts" and not scripts then
      scripts = true
    else if option == "--width" and not sized and i + 2 < arg_count() then
      i = i + 1
      let pixels = Convert.try_to_i64(arg(i)).unwrap_or(-1)
      if pixels < 160 or pixels > 2048 or Convert.i64_to_text(pixels) != arg(i) then return usage end if
      width = pixels as i32
      sized = true
    else
      return usage
    end if
    i = i + 1
  end while
  let path = arg(i)
  if path == "" or starts_with(path, "-") then return usage end if
  let data = read_regular_bytes(path, 65536)
  if data.is_error() then return "Expected a readable local file of at most 65,536 bytes." end if
  let source = try_from_bytes(data.unwrap())
  if source.is_error() then return "The file contains a NUL byte." end if
  let result = prepare_page(source.unwrap(), scripts)
  if result.is_error() then return result.unwrap_error() end if
  let doc = result.unwrap()
  if mode == "preview" then return show_page(doc.tree, doc.styles, width) end if
  let drawn = layout_page(doc.tree, doc.styles, width)
  if drawn.is_error() then return drawn.unwrap_error() end if
  let painted = paint_svg(drawn.unwrap())
  if painted.is_error() then return painted.unwrap_error() end if
  write(painted.unwrap())
  return ""
end fn

fn main() -> i32
  let issue = run()
  if issue == "" then return 0 end if
  write_error("Photon engine — " + issue + "\n")
  return 1
end fn
