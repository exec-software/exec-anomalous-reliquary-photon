# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.canvas

import nil.std.core
import nil.std.text
import nil.std.game
import nil.std.io
import photon.engine.frame
import photon.engine.dom
import photon.engine.css
import photon.engine.layout

# The style pass has already normalized every color to #rrggbb.
fn paint_color(color: text) -> i64
  let mut value = 0 as i64
  let mut i = 1
  while i < 7
    let b = byte_at(color, i as i64)
    let digit = if b <= 57 then b - 48 else b - 87 end if
    value = value * 16 + digit
    i = i + 1
  end while
  return value * 256 + 255
end fn

fn scroll_offset(window: GameWindow, current: f64, height: f64, total: f64) -> f64
  let mut offset = current
  let mut i = 0 as i64
  while i < input_event_count(window)
    if input_event_kind(window, i) == input_scroll() then
      offset = offset + input_event_lines(window, i) * 42.0
    else if input_event_kind(window, i) == input_key() then
      let key = input_event_text(window, i)
      if key == "up" then offset = offset - 42.0 end if
      if key == "down" then offset = offset + 42.0 end if
      if key == "pageup" then offset = offset - height * 0.9 end if
      if key == "pagedown" then offset = offset + height * 0.9 end if
      if key == "home" then offset = 0.0 end if
      if key == "end" then offset = total end if
    end if
    i = i + 1
  end while
  if offset > total - height then offset = total - height end if
  if offset < 0.0 then return 0.0 end if
  return offset
end fn

fn paint_canvas(window: GameWindow, page: display_list, offset: f64, height: f64,
  regular: Result<GameFont, text>, heavy: Result<GameFont, text>)
  for item in page.items
    let x = item.x as f64
    let y = (item.y as f64) - offset
    if y + (item.height as f64) <= 0.0 or y - (item.size as f64) >= height then continue end if
    let color = paint_color(item.color)
    if item.kind == "rect" then
      draw_rectangle(window, x, y, item.width as f64, item.height as f64, color)
    else if item.kind == "text" then
      let font = if item.bold and heavy.is_ok() then heavy else regular end if
      let size = item.size as f64
      if font.is_ok() then
        # NIL accepts the top and full ascent + descent. DejaVu Sans
        # uses 2,048 units per em, with ascent 1,901 and descent 483.
        draw_text_in(window, font.unwrap(), item.content, x,
          y - size * 1901.0 / 2048.0, size * 2384.0 / 2048.0, color)
      else
        draw_text(window, item.content, x, y - size, size, color)
      end if
    end if
  end for
end fn

const layout_problem: text = "Unable to lay out this document at the current width."

# A rejected width may recover on the next resize. A broken channel or
# malformed frame ends the preview without drawing any of that response.
pub fn request_frame(width: i32) -> Result<display_list, text>
  writeln(Convert.i32_to_text(width))
  flush()
  let packet = read_line_option()
  if packet.is_none() then return Result.Error("The page worker stopped.") end if
  if packet.unwrap() == "L1" then return Result.Error(layout_problem) end if
  if packet.unwrap() == "E1" then return Result.Error("The engine could not prepare this document.") end if
  return decode_frame(packet.unwrap(), width)
end fn

fn next_layout(tree: Option<dom_tree>, styles: array<box_style>, width: i32) -> Result<display_list, text>
  if tree.is_none() then return request_frame(width) end if
  return layout_page(tree.unwrap(), styles, width)
end fn

fn preview_loop(window: GameWindow, tree: Option<dom_tree>, styles: array<box_style>, initial: display_list) -> text
  # Only host-chosen font files are permitted. No page value is a path.
  let regular = load_font(window, "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
  let heavy = load_font(window, "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
  let mut page = initial
  let mut offset = 0.0
  let mut previous_width = initial.width
  let mut issue = ""
  while true
    let frame = wait_frame(window, paint_color(initial.paper))
    if frame.is_error() then return frame.unwrap_error() end if
    if not frame.unwrap() then return "" end if
    let mut width = canvas_width(window) as i32
    let height = canvas_height(window)
    if width < 160 then width = 160 end if
    if width > 2048 then width = 2048 end if
    if width != previous_width then
      previous_width = width
      let next = next_layout(tree, styles, width)
      if next.is_error() then
        issue = next.unwrap_error()
        if tree.is_none() and issue != layout_problem then return issue end if
      else
        page = next.unwrap()
        issue = ""
      end if
    end if
    if issue == "" then
      offset = scroll_offset(window, offset, height, page.height as f64)
      paint_canvas(window, page, offset, height, regular, heavy)
    else
      # A narrow viewport may leave no usable space. A wider resize
      # retries layout without reparsing the document or rerunning scripts.
      draw_text(window, issue, 10.0, 10.0, 16.0, rgb(120, 30, 20))
    end if
    let closing = was_key_pressed(window, "escape")
    let shown = show_frame(window)
    if shown.is_error() then return shown.unwrap_error() end if
    if closing then return "" end if
  end while
  return ""
end fn

pub fn show_page(tree: Option<dom_tree>, styles: array<box_style>, width: i32) -> text
  let first = next_layout(tree, styles, width)
  if first.is_error() then return first.unwrap_error() end if
  let opened = open_canvas("Photon — Page preview", width as i64, 720)
  if opened.is_error() then return opened.unwrap_error() end if
  let window = opened.unwrap()
  let issue = preview_loop(window, tree, styles, first.unwrap())
  let closed = close_game(window)
  if issue != "" then return issue end if
  if closed.is_error() then return closed.unwrap_error() end if
  return ""
end fn
