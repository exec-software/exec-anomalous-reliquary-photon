# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.layout

import nil.std.core
import nil.std.text
import photon.engine.dom
import photon.engine.css

# Layout owns positions, line breaks and paint order. A text item's y
# coordinate is its baseline. A rectangle's y coordinate is its top edge.
pub struct paint_item
  owner: i32
  kind: text
  x: i32
  y: i32
  width: i32
  height: i32
  color: text
  size: i32
  bold: bool
  content: text
end struct

pub struct display_list
  paper: text
  width: i32
  height: i32
  items: array<paint_item>
end struct

# A word can contain several text nodes and font changes. Only
# whitespace or a structural break offers a normal wrapping opportunity.
struct fragment
  owner: i32
  style: box_style
  content: text
  units: i32
end struct

struct flow
  pending: array<fragment>
  page: display_list
  left: i32
  right: i32
  x: i32
  y: i32
  line_start: i32
  largest: i32
  space: bool
  regular: array<i32>
  heavy: array<i32>
  problem: text
end struct

# Rounded advances in 1/1024 em for printable ASCII, measured from
# DejaVu Sans regular and bold at 1024px. No per-character host calls.
fn advances(bold: bool) -> array<i32>
  if bold then
    return [356, 467, 534, 858, 712, 1026, 893, 314, 468, 468, 536, 858, 389, 425, 389, 374,
      712, 712, 712, 712, 712, 712, 712, 712, 712, 712, 410, 410, 858, 858, 858, 594,
      1024, 792, 780, 752, 850, 700, 700, 840, 857, 381, 381, 794, 652, 1019, 857, 870,
      750, 870, 788, 738, 698, 832, 792, 1130, 790, 742, 742, 468, 374, 468, 858, 512,
      512, 691, 733, 607, 733, 694, 446, 733, 729, 351, 351, 681, 351, 1067, 729, 704,
      733, 733, 505, 610, 490, 729, 668, 946, 660, 668, 596, 729, 374, 729, 858]
  end if
  return [326, 410, 471, 858, 652, 973, 798, 282, 400, 400, 512, 858, 326, 370, 326, 345,
      652, 652, 652, 652, 652, 652, 652, 652, 652, 652, 345, 345, 858, 858, 858, 544,
      1024, 700, 702, 715, 788, 647, 589, 794, 770, 302, 302, 672, 570, 884, 766, 806,
      618, 806, 712, 650, 626, 750, 700, 1012, 702, 626, 702, 400, 345, 400, 858, 512,
      512, 628, 650, 563, 650, 630, 360, 650, 649, 284, 284, 593, 284, 998, 649, 626,
      650, 650, 421, 534, 402, 649, 606, 838, 606, 606, 538, 652, 345, 652, 858]
end fn

fn advance(f: flow, lead: i32, style: box_style) -> i32
  if lead >= 128 and lead < 192 then return 0 end if
  let mut width = 1024
  if lead >= 32 and lead <= 126 then
    width = if style.bold then f.heavy[lead - 32] else f.regular[lead - 32] end if
  else if lead < 224 then
    width = 700
  end if
  return width * style.size
end fn

fn push_item(f: flow, item: paint_item)
  if f.page.items.len() >= 4096 then
    f.problem = "The page exceeds 4,096 paint operations."
    return
  end if
  f.page.items.push(item)
end fn

fn end_line(f: flow)
  if f.largest != 0 then
    let mut i = f.line_start
    while i < f.page.items.len()
      let run = f.page.items[i]
      run.y = f.y + f.largest
      i = i + 1
    end while
    f.y = f.y + (f.largest * 5 + 3) / 4
  end if
  f.line_start = f.page.items.len() as i32
  f.x = f.left
  f.space = false
  f.largest = 0
  if f.y > 8192 then f.problem = "The page exceeds 8,192 pixels in height." end if
end fn

fn place_fragment(f: flow, id: i32, style: box_style, word: text, units: i32)
  let width = (units + 1023) / 1024
  let mut gap = 0
  if f.space and f.x > f.left then gap = (advance(f, 32, style) + 512) / 1024 end if
  if gap + f.x + width > f.right then
    end_line(f)
    gap = 0
  end if
  if f.x + width > f.right then
    f.problem = "There is no room for text in this box."
    return
  end if
  if f.largest < style.size then f.largest = style.size end if
  let last = f.page.items.len() - 1
  if last >= f.line_start and f.page.items[last].owner == id then
    let run = f.page.items[last]
    if gap > 0 then run.content = run.content + " " end if
    run.content = run.content + word
    run.width = run.width + gap + width
  else
    push_item(f, paint_item {
      owner: id, kind: "text", x: f.x + gap, y: 0, width: width, height: style.size,
      color: style.color, size: style.size, bold: style.bold, content: word
    })
  end if
  f.x = f.x + gap + width
  f.space = false
end fn

fn buffer_fragment(f: flow, id: i32, style: box_style, content: text, units: i32)
  f.pending.push(fragment { owner: id, style: style, content: content, units: units })
end fn

fn flush_word(f: flow)
  if f.pending.len() == 0 then return end if
  let mut width = 0
  for part in f.pending
    width = width + (part.units + 1023) / 1024
  end for
  if f.space and f.x > f.left then
    width = width + (advance(f, 32, f.pending[0].style) + 512) / 1024
  end if
  if f.x + width > f.right then end_line(f) end if
  for part in f.pending
    if f.problem != "" then return end if
    place_fragment(f, part.owner, part.style, part.content, part.units)
  end for
  f.pending = []
end fn

fn layout_text(f: flow, id: i32, style: box_style, data: text)
  let mut first = 0
  let mut i = 0
  let mut units = 0
  while i < data.len() and f.problem == ""
    let b = byte_at(data, i as i64) as i32
    if b == 32 or b == 10 or b == 13 or b == 9 then
      if first < i then buffer_fragment(f, id, style, data.substr(first, i - first), units) end if
      flush_word(f)
      f.space = true
      first = i + 1
      units = 0
    else
      let amount = advance(f, b, style)
      # Emergency wrapping never slices a UTF-8 continuation byte.
      if units + amount > (f.right - f.left) * 1024 and first < i and amount != 0 then
        buffer_fragment(f, id, style, data.substr(first, i - first), units)
        flush_word(f)
        first = i
        units = 0
      end if
      units = units + amount
    end if
    i = i + 1
  end while
  if first < i and f.problem == "" then buffer_fragment(f, id, style, data.substr(first, i - first), units) end if
end fn

fn layout_node(f: flow, tree: dom_tree, styles: array<box_style>, id: i32)
  if f.problem != "" then return end if
  let item = tree.nodes[id]
  let style = styles[id]
  if style.display == "none" then return end if
  if item.tag == "#text" then
    layout_text(f, id, style, item.data)
    return
  end if
  if item.tag == "br" then
    flush_word(f)
    if f.largest == 0 then f.largest = style.size end if
    end_line(f)
    return
  end if
  let block = style.display == "block" or id == 0
  let outer_left = f.left
  let outer_right = f.right
  let mut background = -1
  if block then
    flush_word(f)
    end_line(f)
    f.left = f.left + style.margin
    f.right = f.right - style.margin
    f.y = f.y + style.margin
    if style.percent > 0 then
      let content_width = (outer_right - outer_left) * style.percent / 100
      let edge = f.left + content_width + 2 * style.padding
      if edge < f.right then f.right = edge end if
    end if
    if f.right - f.left <= 2 * style.padding then
      f.problem = "Margins and padding exceed the available width."
      return
    end if
    if style.background != "" then
      background = f.page.items.len() as i32
      push_item(f, paint_item {
        owner: id, kind: "rect", x: f.left, y: f.y, width: f.right - f.left, height: 0,
        color: style.background, size: 0, bold: false, content: ""
      })
      f.line_start = f.page.items.len() as i32
    end if
    f.left = f.left + style.padding
    f.right = f.right - style.padding
    f.y = f.y + style.padding
    f.x = f.left
  end if
  for child in item.children
    layout_node(f, tree, styles, child)
    if f.problem != "" then return end if
  end for
  if block and f.problem == "" then
    flush_word(f)
    end_line(f)
    f.y = f.y + style.padding
    if background >= 0 then
      let rect = f.page.items[background]
      rect.height = f.y - rect.y
    end if
    f.y = f.y + style.margin
    f.left = outer_left
    f.right = outer_right
    f.x = f.left
  end if
end fn

# Inline backgrounds are known only once each fragment has a baseline.
# Resolve the nearest painted inline ancestor, including nested emphasis.
fn paint_inlines(page: display_list, tree: dom_tree, styles: array<box_style>) -> bool
  let result: array<paint_item> = []
  for item in page.items
    if item.kind == "text" then
      let mut id = tree.nodes[item.owner].parent
      while id > 0 and styles[id].display == "inline"
        let color = styles[id].background
        if color != "" then
          result.push(paint_item {
            owner: id, kind: "rect", x: item.x, y: item.y - item.size,
            width: item.width, height: (item.size * 5 + 3) / 4,
            color: color, size: 0, bold: false, content: ""
          })
          break
        end if
        id = tree.nodes[id].parent
      end while
    end if
    if result.len() >= 4096 then return false end if
    result.push(item)
  end for
  page.items = result
  return true
end fn

pub fn layout_page(tree: dom_tree, styles: array<box_style>, width: i32) -> Result<display_list, text>
  if width < 160 or width > 2048 then return Result.Error("Use a viewport width from 160 to 2,048 pixels.") end if
  if styles.len() != tree.nodes.len() then return Result.Error("Style and DOM inventories differ.") end if
  # The page background continues below a short body and into its margins.
  let mut paper = "#ffffff"
  let mut index = 1
  while index < tree.nodes.len()
    let tag = tree.nodes[index].tag
    if (tag == "html" or tag == "body") and styles[index].display != "none" and styles[index].background != "" then
      paper = styles[index].background
      break
    end if
    index = index + 1
  end while
  let page = display_list { width: width, height: 0, paper: paper, items: [] }
  let f = flow {
    pending: [], page: page, left: 0, right: width, x: 0, y: 0, line_start: 0, largest: 0, space: false,
    regular: advances(false), heavy: advances(true), problem: ""
  }
  layout_node(f, tree, styles, 0)
  if f.problem != "" then return Result.Error(f.problem) end if
  if f.y > 8192 then return Result.Error("The page exceeds 8,192 pixels in height.") end if
  page.height = if f.y > 0 then f.y else 1 end if
  if not paint_inlines(page, tree, styles) then return Result.Error("Too many inline backgrounds.") end if
  return Result.Ok(page)
end fn
