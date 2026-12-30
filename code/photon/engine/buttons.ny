# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.buttons

import nil.std.core
import nil.std.text
import photon.engine.page
import photon.engine.layout

# Only this worker knows which element a group of paint operations belongs
# to. A new layout replaces the entire mapping, including after a click.
pub struct button_map
  width: i32
  revision: i32
  groups: array<i32>
  elements: array<i32>
end struct

pub fn new_buttons(width: i32, revision: i32) -> button_map
  return button_map { width: width, revision: revision, groups: [], elements: [] }
end fn

fn button_owners(doc: styled_page) -> array<i32>
  let owners: array<i32> = []
  for node in doc.tree.nodes
    let id = owners.len() as i32
    let mut target = -1
    if node.tag == "button" then
      if has_click(doc, id) then target = id end if
    else if node.parent > 0 and node.parent < id then
      target = owners[node.parent]
    end if
    owners.push(target)
  end for
  return owners
end fn

# Preserve a single tab stop for wrapped labels, including background
# rectangles between text runs. Never expose part of an over-budget table.
pub fn button_frame(doc: styled_page, page: display_list, paint: text, buttons: button_map) -> text
  let owners = button_owners(doc)
  let mut prior = -1
  let mut first = -1
  let mut fields = ""
  let mut count = 0
  let mut op = 0
  for item in page.items
    if item.kind == "text" then
      let id = owners[item.owner]
      if id >= 0 then
        if count >= 256 then
          buttons.groups = []
          buttons.elements = []
          return paint
        end if
        if id != prior then
          first = op
          buttons.groups.push(op)
          buttons.elements.push(id)
        end if
        count = count + 1
        fields = fields + Convert.i32_to_text(op) + "|" + Convert.i32_to_text(first) + "|"
      end if
      prior = id
    end if
    op = op + 1
  end for
  if count == 0 then return paint end if
  let header = "B1|" + Convert.i32_to_text(buttons.revision) + "|" + Convert.i32_to_text(count) + "|" + fields
  if header.len() + paint.len() > 524288 then
    buttons.groups = []
    buttons.elements = []
    return paint
  end if
  return header + paint
end fn

pub fn dispatch_button(doc: styled_page, buttons: button_map, width: i32, revision: text, op: text) -> bool
  if width != buttons.width or revision != Convert.i32_to_text(buttons.revision) then return false end if
  let mut index = 0
  while index < buttons.groups.len()
    if Convert.i32_to_text(buttons.groups[index]) == op then
      let id = buttons.elements[index]
      buttons.groups = []
      buttons.elements = []
      # Failure ends this private worker. Never publish a partially updated DOM.
      return click_button(doc, id).unwrap_or(false)
    end if
    index = index + 1
  end while
  return false
end fn
