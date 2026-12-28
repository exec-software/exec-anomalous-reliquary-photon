# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.workspaces

import nil.std.core
import nil.std.text
import anomalous.desk

pub const panel_limit: i32 = 12

# Coordinates are thousandths of the field. Staging never overwrites them.
pub struct pane
  id: i32
  x: i32
  y: i32
  w: i32
  h: i32
  folded: bool
end struct

# Back to front. A pair keeps its left and right IDs when focus changes.
pub struct workspace
  id: text
  panels: array<pane>
  stage: i32
  pair: i32
end struct

# The two counters are high-water marks. Closing a workspace or pane must
# never allow a delayed command to address an unrelated replacement.
pub struct desktop
  strip: desk_strip
  spaces: array<workspace>
  serial: i32
  next_panel: i32
end struct

pub fn workspace_tab(id: text, title: text) -> desk_tab
  return desk_tab {
    id: id, title: title, package_id: "org.anomalous.photon", application: "Photon",
    view_id: "browse", action_id: "", action_title: "", personal: true
  }
end fn

fn blank_space(id: text) -> workspace
  return workspace { id: id, panels: [], stage: 0, pair: 0 }
end fn

pub fn new_desktop() -> desktop
  let first = workspace_tab("desk-1", "Workspace")
  let strip = add_desk(empty_strip(), first).unwrap()
  return desktop { strip: strip, spaces: [blank_space(first.id)], serial: 1, next_panel: 0 }
end fn

fn desk_index(d: desktop, id: text) -> i32
  let mut i = 0
  while i < d.spaces.len()
    if d.spaces[i].id == id then return i end if
    i = i + 1
  end while
  return -1
end fn

pub fn current_space(d: desktop) -> workspace
  return d.spaces[desk_index(d, d.strip.active)]
end fn

pub fn front(d: desktop) -> i32
  let panels = current_space(d).panels
  if panels.len() == 0 then return 0 end if
  return panels[panels.len() - 1].id
end fn

pub fn locate(d: desktop, id: i32) -> Option<pane>
  for item in current_space(d).panels
    if item.id == id then return Option.Some(item) end if
  end for
  return Option.None
end fn

fn plain_text(value: text) -> bool
  let mut i = 0
  while i < value.len()
    let b = byte_at(value, i as i64)
    if b < 32 or b == 127 then return false end if
    if b == 194 then
      let next = byte_at(value, (i + 1) as i64)
      if next >= 128 and next <= 159 then return false end if
    end if
    i = i + 1
  end while
  return true
end fn

pub fn valid_title(title: text) -> bool
  return title != "" and title.len() <= 64 and trim(title) == title and plain_text(title)
end fn

pub fn valid_geometry(x: i32, y: i32, w: i32, h: i32) -> bool
  return w >= 180 and w <= 1000 and h >= 140 and h <= 1000
    and x >= 0 and x <= 1000 - w and y >= 0 and y <= 1000 - h
end fn

fn set_strip(d: desktop, result: Result<desk_strip, text>) -> text
  if result.is_error() then return result.unwrap_error() end if
  d.strip = result.unwrap()
  return ""
end fn

fn add_space(d: desktop) -> text
  if d.spaces.len() >= 10 then return "Close a workspace first. The limit is 10." end if
  if d.serial == 2147483647 then return "No workspace IDs remain." end if
  let number = Convert.i32_to_text(d.serial + 1)
  let tab = workspace_tab("desk-" + number, "Workspace " + number)
  let issue = set_strip(d, add_desk(d.strip, tab))
  if issue != "" then return issue end if
  d.serial = d.serial + 1
  d.spaces.push(blank_space(tab.id))
  return ""
end fn

fn close_space(d: desktop) -> text
  if d.spaces.len() == 1 then
    d.spaces[0] = blank_space(d.strip.active)
    return ""
  end if
  let removed = remove_desk(d.strip, d.strip.active)
  if removed.is_error() then return removed.unwrap_error() end if
  let spaces: array<workspace> = []
  for item in d.spaces
    if item.id != d.strip.active then spaces.push(item) end if
  end for
  d.strip = removed.unwrap()
  d.spaces = spaces
  return ""
end fn

# Follow Dimension's new strip by identity. Keep the same live panel
# stacks and publish both arrays only after all workspaces are accounted for.
fn move_space(d: desktop, id: text, target: i32) -> text
  let moved = move_desk(d.strip, id, target as i64)
  if moved.is_error() then return moved.unwrap_error() end if
  let strip = moved.unwrap()
  let spaces: array<workspace> = []
  for tab in strip.tabs
    let index = desk_index(d, tab.id)
    if index < 0 then return "That workspace no longer exists." end if
    spaces.push(d.spaces[index])
  end for
  d.strip = strip
  d.spaces = spaces
  return ""
end fn

fn free_space(space: workspace)
  space.stage = 0
  space.pair = 0
end fn

# Start a second cascade before the first runs off the field. A closed
# panel leaves a gap, so the next position cannot be inferred from count.
fn cascaded(space: workspace, id: i32) -> pane
  let item = pane { id: id, x: 185, y: 116, w: 630, h: 710, folded: false }
  let mut i = 0
  while i < panel_limit
    item.x = 185 + 35 * (i % 6) - 110 * (i / 6)
    item.y = 116 + 32 * (i % 6) - 65 * (i / 6)
    let mut occupied = false
    for prior in space.panels
      if prior.x == item.x and prior.y == item.y then occupied = true end if
    end for
    if not occupied then return item end if
    i = i + 1
  end while
  return item
end fn

pub fn panel_limit_error(d: desktop) -> text
  let mut total = 0
  for row in d.spaces
    total = total + row.panels.len()
  end for
  if total >= panel_limit then return "Close a panel first. The limit across workspaces is 12." end if
  if d.next_panel == 2147483647 then return "No panel IDs remain." end if
  return ""
end fn

fn add_panel(d: desktop, space: workspace) -> text
  let issue = panel_limit_error(d)
  if issue != "" then return issue end if
  d.next_panel = d.next_panel + 1
  if space.panels.len() == 0 then
    space.panels.push(pane { id: d.next_panel, x: 100, y: 65, w: 800, h: 865, folded: false })
  else
    space.panels.push(cascaded(space, d.next_panel))
  end if
  free_space(space)
  return ""
end fn

fn detach(space: workspace, id: i32)
  let remaining: array<pane> = []
  for item in space.panels
    if item.id != id then remaining.push(item) end if
  end for
  space.panels = remaining
end fn

fn raise_panel(space: workspace, item: pane)
  if space.panels[space.panels.len() - 1].id == item.id then return end if
  detach(space, item.id)
  space.panels.push(item)
end fn

fn toggle_pair(space: workspace) -> text
  if space.pair != 0 then
    free_space(space)
    return ""
  end if
  let n = space.panels.len()
  if n < 2 then return "Open two panels to put them side by side." end if
  let left = space.panels[n - 2]
  let right = space.panels[n - 1]
  left.folded = false
  right.folded = false
  space.stage = left.id
  space.pair = right.id
  return ""
end fn

fn tile_space(space: workspace)
  free_space(space)
  let n = space.panels.len()
  if n == 0 then return end if
  let mut columns = 1
  while columns * columns < n
    columns = columns + 1
  end while
  let rows = (n + columns - 1) / columns
  let mut i = 0
  while i < n
    let row = i / columns
    let col = i % columns
    # Stretch a short final row. Deriving both edges avoids rounding gaps.
    let remaining = n - row * columns
    let width = if remaining < columns then remaining else columns end if
    let item = space.panels[i]
    item.x = col * 1000 / width
    item.y = row * 1000 / rows
    item.w = (col + 1) * 1000 / width - item.x
    item.h = (row + 1) * 1000 / rows - item.y
    item.folded = false
    i = i + 1
  end while
end fn

# Reject overflow, signed numbers and partially parsed tokens before a
# command can affect the selection or the stored geometry.
fn number(value: text) -> i32
  if value.len() > 10 then return -1 end if
  let n = Convert.try_to_i64(value).unwrap_or(-1)
  if n < 0 or n > 2147483647 or Convert.i64_to_text(n) != value then return -1 end if
  return n as i32
end fn

# A drag preview leaves the last committed rectangle available to Save.
pub fn preview_move(d: desktop, command: text) -> Option<pane>
  if command.len() > 96 or current_space(d).stage != 0 then return Option.None end if
  let args = nil.std.text::split(command, " ")
  if args.length() != 6 or args.items[0] != "preview" then return Option.None end if
  let found = locate(d, number(args.items[1]))
  if found.is_none() then return Option.None end if
  let item = found.unwrap()
  let x = number(args.items[2])
  let y = number(args.items[3])
  let w = number(args.items[4])
  let h = number(args.items[5])
  if not valid_geometry(x, y, w, h) then return Option.None end if
  return Option.Some(pane { id: item.id, x: x, y: y, w: w, h: h, folded: item.folded })
end fn

fn panel_action(d: desktop, space: workspace, item: pane, args: array<text>) -> text
  let verb = args[0]
  if verb == "move" then
    let x = number(args[2])
    let y = number(args[3])
    let w = number(args[4])
    let h = number(args[5])
    if not valid_geometry(x, y, w, h) then return "Keep the panel inside the workspace." end if
    free_space(space)
    item.x = x
    item.y = y
    item.w = w
    item.h = h
    raise_panel(space, item)
  else if verb == "drop" or verb == "send" then
    if verb == "send" then
      let index = desk_index(d, args[2])
      if index < 0 then return "That workspace no longer exists." end if
      let destination = d.spaces[index]
      if destination.id == space.id then return "Choose a different workspace." end if
      free_space(destination)
      item.folded = false
      destination.panels.push(item)
    end if
    if space.stage == item.id or space.pair == item.id then free_space(space) end if
    detach(space, item.id)
  else if verb == "pick" then
    if space.stage != item.id and space.pair != item.id then free_space(space) end if
    item.folded = false
    raise_panel(space, item)
  else if verb == "fold" then
    free_space(space)
    item.folded = not item.folded
    raise_panel(space, item)
  else if verb == "stage" then
    let restore = space.stage == item.id and space.pair == 0
    free_space(space)
    if not restore then
      item.folded = false
      raise_panel(space, item)
      space.stage = item.id
    end if
  else
    return "Unknown panel action."
  end if
  return ""
end fn

# The rail follows stable panel IDs. Raising a panel only changes stacking.
pub fn rail_index(space: workspace, id: i32) -> i32
  let mut index = 0
  for item in space.panels
    if item.id < id then index = index + 1 end if
  end for
  return index
end fn

fn cycle_panel(d: desktop, space: workspace, previous: bool) -> text
  let n = space.panels.len()
  if n < 2 then return "" end if
  let step = if previous then n - 1 else 1 end if
  let target = (rail_index(space, front(d)) + step) % n
  let verb = if space.stage != 0 and space.pair == 0 then "stage" else "pick" end if
  for item in space.panels
    if rail_index(space, item.id) == target then
      return panel_action(d, space, item, [verb, Convert.i32_to_text(item.id)])
    end if
  end for
  return "That panel no longer exists."
end fn

# Map commands carry the desk and panel shown together. Resolve both
# before selecting a different desk, raising a pane or allocating a tab.
fn map_action(d: desktop, args: array<text>) -> text
  if args.len() < 4 or args.len() > 5 then return "Invalid overview command." end if
  let index = desk_index(d, args[1])
  if index < 0 then return "That workspace no longer exists." end if
  let space = d.spaces[index]
  let id = number(args[2])
  let action = args[3]
  for item in space.panels
    if item.id == id then
      if action == "send" and args.len() == 5 then
        let mut target = args[4]
        if target == "new" then
          let issue = add_space(d)
          if issue != "" then return issue end if
          target = d.strip.active
        end if
        return panel_action(d, space, item, ["send", args[2], target])
      end if
      if args.len() == 4 then
        if action == "jump" then
          if space.id != d.strip.active then
            let issue = set_strip(d, select_desk(d.strip, space.id))
            if issue != "" then return issue end if
          end if
          return panel_action(d, space, item, ["pick", args[2]])
        end if
        if action == "fold" or action == "drop" then
          return panel_action(d, space, item, [action, args[2]])
        end if
      end if
      return "Invalid overview command."
    end if
  end for
  return "That panel has moved or closed."
end fn

pub fn apply_layout(d: desktop, command: text) -> text
  if command.len() > 256 or not plain_text(command) then return "Invalid workspace command." end if
  if command == "desk-new" then return add_space(d) end if
  if command == "desk-close" then return close_space(d) end if
  if command == "desk-left" or command == "desk-right" then
    let n = d.spaces.len()
    let step = if command == "desk-left" then n - 1 else 1 end if
    let next = (desk_index(d, d.strip.active) + step) % n
    return set_strip(d, select_desk(d.strip, d.spaces[next].id))
  end if
  if starts_with(command, "rename ") then
    let title = trim(command.substr(7, command.len() - 7))
    if not valid_title(title) then return "Use a workspace name of 1 to 64 UTF-8 bytes." end if
    return set_strip(d, rename_desk(d.strip, d.strip.active, title))
  end if
  let space = current_space(d)
  if command == "new" then return add_panel(d, space) end if
  if command == "panel-next" or command == "panel-prev" then
    return cycle_panel(d, space, command == "panel-prev")
  end if
  if command == "pair" then return toggle_pair(space) end if
  if command == "free" then
    free_space(space)
    return ""
  end if
  if command == "tile" then
    tile_space(space)
    return ""
  end if

  let args = nil.std.text::split(command, " ")
  if args.length() < 2 then return "Unknown workspace command." end if
  let verb = args.items[0]
  if verb == "map" then return map_action(d, args.items) end if
  if verb == "desk-move" and args.length() == 3 then
    return move_space(d, args.items[1], number(args.items[2]))
  end if
  if verb == "desk" and args.length() == 2 then return set_strip(d, select_desk(d.strip, args.items[1])) end if
  let mut need = 2
  if verb == "move" then need = 6 end if
  if verb == "send" then need = 3 end if
  if args.length() != need then return "Check the number of arguments." end if
  let found = locate(d, number(args.items[1]))
  if found.is_none() then return "That panel is not in the active workspace." end if
  return panel_action(d, space, found.unwrap(), args.items)
end fn
