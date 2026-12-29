# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.svg

import nil.std.core
import nil.std.text
import nil.std.markup
import photon.engine.layout

fn decimal(value: i32) -> text
  return Convert.i32_to_text(value)
end fn

fn solid_color(value: text) -> bool
  if value.len() != 7 or not starts_with(value, "#") then return false end if
  let mut i = 1
  while i < 7
    let c = byte_at(value, i as i64)
    if (c < 48 or c > 57) and (c < 97 or c > 102) then return false end if
    i = i + 1
  end while
  return true
end fn

# Join in a balanced tree. Never copy a growing page for each command.
fn combine(parts: array<text>, first: i32, limit: i32) -> text
  if limit - first == 1 then return parts[first] end if
  let mid = first + (limit - first) / 2
  return combine(parts, first, mid) + combine(parts, mid, limit)
end fn

pub fn paint_svg(page: display_list) -> Result<text, text>
  if not solid_color(page.paper) then return Result.Error("Invalid canvas color.") end if
  let width = decimal(page.width)
  let height = decimal(page.height)
  let pieces: array<text> = [
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + width + "\" height=\"" + height
      + "\" viewBox=\"0 0 " + width + " " + height + "\" font-family=\"DejaVu Sans, sans-serif\">\n",
    "<rect width=\"100%\" height=\"100%\" fill=\"" + page.paper + "\"/>\n"
  ]
  for item in page.items
    if not solid_color(item.color) then return Result.Error("Invalid paint color.") end if
    let position = " x=\"" + decimal(item.x) + "\" y=\"" + decimal(item.y) + "\" fill=\"" + item.color + "\""
    if item.kind == "rect" then
      pieces.push("<rect" + position + " width=\"" + decimal(item.width) + "\" height=\"" + decimal(item.height) + "\"/>\n")
    else if item.kind == "text" then
      let weight = if item.bold then "700" else "400" end if
      pieces.push("<text" + position + " font-size=\"" + decimal(item.size) + "\" font-weight=\"" + weight
        + "\">" + escape_text(item.content) + "</text>\n")
    else
      return Result.Error("Unknown paint operation.")
    end if
  end for
  pieces.push("</svg>\n")
  return Result.Ok(combine(pieces, 0, pieces.len() as i32))
end fn
