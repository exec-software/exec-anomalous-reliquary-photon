# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.closed

import nil.std.core
import photon.address
import photon.workspaces

# Retain only what a fresh visit needs. A closed panel has no live view,
# navigation history, form body, download decision or reusable panel ID.
pub struct closed_panel
  serial: text
  workspace_id: text
  url: text
  x: i32
  y: i32
  w: i32
  h: i32
end struct

pub struct closed_list
  serial: i64
  items: array<closed_panel>
end struct

pub fn new_closed() -> closed_list
  return closed_list { serial: 0, items: [] }
end fn

pub fn remember_panel(list: closed_list, workspace_id: text, item: pane, url: text)
  if workspace_id == "" or url == "" or not valid_geometry(item.x, item.y, item.w, item.h) then return end if
  let address = web_address(url)
  if address.is_error() or list.serial == 9223372036854775807 then return end if

  # Two panels visiting the same address can have different placements.
  # Key each close by a unique serial, independent of its current rank.
  list.serial = list.serial + 1
  let entry = closed_panel {
    serial: Convert.i64_to_text(list.serial), workspace_id: workspace_id,
    url: address.unwrap(), x: item.x, y: item.y, w: item.w, h: item.h
  }
  let recent: array<closed_panel> = [entry]
  for old in list.items
    if recent.len() == panel_limit then break end if
    recent.push(old)
  end for
  list.items = recent
end fn

pub fn find_closed(list: closed_list, serial: text) -> Option<closed_panel>
  for item in list.items
    if item.serial == serial then return Option.Some(item) end if
  end for
  return Option.None
end fn

pub fn forget_panel(list: closed_list, serial: text)
  let keep: array<closed_panel> = []
  for item in list.items
    if item.serial != serial then keep.push(item) end if
  end for
  list.items = keep
end fn

pub fn forget_workspace(list: closed_list, id: text)
  let keep: array<closed_panel> = []
  for item in list.items
    if item.workspace_id != id then keep.push(item) end if
  end for
  list.items = keep
end fn

pub fn clear_closed(list: closed_list)
  # A delayed command from before the clear must never select a later row.
  list.items = []
end fn
