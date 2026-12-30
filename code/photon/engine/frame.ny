# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.frame

import nil.std.core
import nil.std.text
import photon.engine.dom
import photon.engine.layout

# One P1 line per completed layout. Fields end in '|'. Text is counted in
# bytes so arbitrary literal pipes, markup and multibyte glyphs survive.
# DOM handles stay in the worker. Only the host assigns paint semantics.
const max_frame_bytes: i32 = 524288
const max_text_bytes: i32 = 131072
const max_operations: i32 = 4096

fn frame_color(value: text) -> bool
  if value.len() != 7 or byte_at(value, 0) != 35 then return false end if
  let mut i = 1
  while i < 7
    let b = byte_at(value, i as i64)
    if (b < 48 or b > 57) and (b < 97 or b > 102) then return false end if
    i = i + 1
  end while
  return true
end fn

fn frame_run(value: text) -> bool
  if value == "" or not valid_source(value) then return false end if
  for b in to_bytes(value)
    if b < (32 as u8) then return false end if
  end for
  return true
end fn

fn frame_item(item: paint_item, width: i32, height: i32) -> bool
  if item.width < 1 or item.width > width or item.x < 0 or item.x > width - item.width
    or item.y < 0 or item.y > height or not frame_color(item.color) then return false end if
  if item.kind == "rect" then
    # An empty block can have a zero-height background.
    return item.height >= 0 and item.height <= height - item.y and item.size == 0
      and not item.bold and item.content == ""
  end if
  # Layout's smallest font is 8 px. Even four-byte scalars advance at
  # least one pixel per byte. Bound the run before validating its contents.
  return item.kind == "text" and item.size >= 8 and item.size <= 72 and item.height == item.size
    and item.y >= item.size and item.content.len() <= item.width and frame_run(item.content)
end fn

fn field(value: i32) -> text
  return Convert.i32_to_text(value) + "|"
end fn

# Balanced concatenation bounds copying even on a frame full of tiny runs.
fn frame_join(parts: array<text>, start: i32, limit: i32) -> text
  if limit - start == 1 then return parts[start] end if
  let mid = start + (limit - start) / 2
  return frame_join(parts, start, mid) + frame_join(parts, mid, limit)
end fn

pub fn encode_frame(page: display_list) -> Result<text, text>
  if page.width < 160 or page.width > 2048 or page.height < 1 or page.height > 8192
    or page.items.len() > max_operations or not frame_color(page.paper) then
    return Result.Error("Invalid frame header.")
  end if
  let parts: array<text> = [
    "P1|" + field(page.width) + field(page.height) + page.paper + "|" + field(page.items.len() as i32)
  ]
  let mut total = 0
  for item in page.items
    if not frame_item(item, page.width, page.height) then return Result.Error("Invalid paint operation.") end if
    total = total + item.content.len()
    if total > max_text_bytes then return Result.Error("Frame text budget exceeded.") end if
    let box = field(item.x) + field(item.y) + field(item.width) + field(item.height) + item.color + "|"
    if item.kind == "rect" then
      parts.push("R|" + box)
    else
      let weight = if item.bold then "1|" else "0|" end if
      parts.push("T|" + box + weight + field(item.content.len() as i32) + item.content + "|")
    end if
  end for
  let value = frame_join(parts, 0, parts.len() as i32)
  if value.len() > max_frame_bytes then return Result.Error("Frame byte budget exceeded.") end if
  return Result.Ok(value)
end fn

# Avoid splitting the entire input or allocating from an unverified count.
struct frame_reader
  source: text
  bytes: array<u8>
  pos: i32
end struct

# Parse canonical unsigned decimal directly. Each intermediate value is
# bounded by the previous limit check, including when a field is oversized.
fn number_field(reader: frame_reader, limit: i32) -> i32
  let start = reader.pos
  let mut value = 0
  while reader.pos < reader.bytes.len()
    let b = reader.bytes[reader.pos] as i32
    reader.pos = reader.pos + 1
    if b == 124 and reader.pos > start + 1 then return value end if
    if b < 48 or b > 57 or (reader.pos > start + 1 and value == 0) then return -1 end if
    value = value * 10 + b - 48
    if value > limit then return -1 end if
  end while
  return -1
end fn

fn text_field(reader: frame_reader, n: i32) -> text
  let start = reader.pos
  if n < 1 or n >= reader.bytes.len() - start or reader.bytes[start + n] != (124 as u8) then
    return ""
  end if
  reader.pos = start + n + 1
  return reader.source.substr(start, n)
end fn

pub fn decode_frame(payload: text, width: i32) -> Result<display_list, text>
  if payload.len() > max_frame_bytes or width < 160 or width > 2048 or not starts_with(payload, "P1|") then
    return Result.Error("Invalid frame envelope.")
  end if
  let reader = frame_reader { source: payload, bytes: to_bytes(payload), pos: 3 }
  let measured = number_field(reader, 2048)
  let height = number_field(reader, 8192)
  let paper = text_field(reader, 7)
  let count = number_field(reader, max_operations)
  if measured != width or height < 1 or not frame_color(paper) or count < 0 then
    return Result.Error("Invalid frame header.")
  end if
  let page = display_list { width: width, height: height, paper: paper, items: [] }
  let mut remaining = max_text_bytes
  while page.items.len() < count
    let op = text_field(reader, 1)
    if op != "R" and op != "T" then return Result.Error("Unknown paint operation.") end if
    let x = number_field(reader, width)
    let y = number_field(reader, height)
    let w = number_field(reader, width)
    let h = number_field(reader, height)
    let color = text_field(reader, 7)
    let item = paint_item {
      owner: -1, kind: "rect", x: x, y: y, width: w, height: h,
      color: color, size: 0, bold: false, content: ""
    }
    if op == "T" then
      let weight = number_field(reader, 1)
      let length = number_field(reader, w)
      if weight < 0 or length < 1 or length > remaining then return Result.Error("Invalid paint run.") end if
      remaining = remaining - length
      item.kind = "text"
      item.size = h
      item.bold = weight == 1
      item.content = text_field(reader, length)
    end if
    if not frame_item(item, width, height) then return Result.Error("Invalid paint operation.") end if
    page.items.push(item)
  end while
  if reader.pos != reader.bytes.len() then return Result.Error("Unexpected bytes after frame.") end if
  return Result.Ok(page)
end fn

# Active targets in the shell are paint-operation groups. The worker
# never supplies callbacks, DOM handles or control markup.
pub struct panel_frame
  scene: display_list
  revision: i32
  buttons: array<i32>
end struct

pub fn decode_panel_frame(payload: text, width: i32, network: bool, scripts: bool) -> Result<panel_frame, text>
  let links = network and not scripts and starts_with(payload, "D1|")
  let events = scripts and not network and starts_with(payload, "B1|")
  if not links and not events then
    let plain = decode_frame(payload, width)
    if plain.is_error() then return Result.Error(plain.unwrap_error()) end if
    return Result.Ok(panel_frame { scene: plain.unwrap(), revision: 0, buttons: [] })
  end if
  if payload.len() > max_frame_bytes then return Result.Error("Target table exceeds frame budget.") end if
  let reader = frame_reader { source: payload, bytes: to_bytes(payload), pos: 3 }
  let revision = if events then number_field(reader, 65535) else 0 end if
  if events and revision < 1 then return Result.Error("Invalid button revision.") end if
  let count = number_field(reader, 256)
  if count < 1 then return Result.Error("Invalid target count.") end if
  let ops: array<i32> = []
  let groups: array<i32> = []
  let buttons: array<i32> = []
  let mut previous = -1
  let mut group = -1
  while ops.len() < count
    let op = number_field(reader, max_operations - 1)
    let first = number_field(reader, op)
    if op <= previous or first < 0 or (first != op and (first != group or (links and previous + 1 != op))) then
      return Result.Error("Invalid target order.")
    end if
    if events and first == op then buttons.push(first) end if
    ops.push(op)
    groups.push(first)
    previous = op
    group = first
  end while
  let decoded = decode_frame(payload.substr(reader.pos, payload.len() - reader.pos), width)
  if decoded.is_error() then return Result.Error(decoded.unwrap_error()) end if
  let page = decoded.unwrap()
  let mut index = 0
  while index < count
    let op = ops[index]
    if op >= page.items.len() or page.items[op].kind != "text" then
      return Result.Error("A target must identify painted text.")
    end if
    if groups[index] != op then
      # An inline background can separate fragments of one button.
      let mut gap = ops[index - 1] + 1
      while gap < op
        if page.items[gap].kind != "rect" then return Result.Error("Disjoint button text.") end if
        gap = gap + 1
      end while
    end if
    page.items[op].owner = groups[index]
    index = index + 1
  end while
  return Result.Ok(panel_frame { scene: page, revision: revision, buttons: buttons })
end fn
