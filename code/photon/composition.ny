# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.composition

import nil.std.core
import nil.std.text
import anomalous.desk
import photon.archive
import photon.workspaces

# The host keeps its live pages. Only the imported panels need new bindings.
pub struct addition
  layout: desktop
  pages: array<saved_page>
end struct

# A selection is indexed by the validated archive's strip, never by title.
fn selected_spaces(live: desktop, source: desktop, selection: text) -> Result<array<i32>, text>
  let invalid = "Invalid workspace selection."
  if selection.len() != source.spaces.len() or source.spaces.len() > 10
    or source.spaces.len() != source.strip.tabs.len() then return Result.Error(invalid) end if
  let chosen: array<i32> = []
  let mut count = 0
  let mut i = 0
  while i < selection.len()
    let bit = byte_at(selection, i as i64)
    if bit == 49 then
      chosen.push(i)
      count = count + source.spaces[i].panels.len()
    else if bit != 48 then return Result.Error(invalid)
    end if
    i = i + 1
  end while
  if chosen.len() == 0 then return Result.Error("Choose at least one workspace.") end if
  if chosen.len() > 10 - live.spaces.len() then return Result.Error("The workspace limit is 10.") end if
  let mut available = panel_limit
  for space in live.spaces
    available = available - space.panels.len()
  end for
  if count > available then return Result.Error("The limit across workspaces is 12 panels.") end if
  if live.serial > 2147483647 - chosen.len() then return Result.Error("Not enough workspace IDs remain.") end if
  if live.next_panel > 2147483647 - count then return Result.Error("Not enough panel IDs remain.") end if
  return Result.Ok(chosen)
end fn

fn copy_panel(item: pane, id: i32) -> pane
  return pane { id: id, x: item.x, y: item.y, w: item.w, h: item.h, folded: item.folded }
end fn

fn copy_page(pages: array<saved_page>, old_id: i32, id: i32) -> Result<saved_page, text>
  for page in pages
    if page.id == old_id then return Result.Ok(saved_page { id: id, url: page.url }) end if
  end for
  return Result.Error("A saved panel has no page.")
end fn

# Build a detached candidate. Dimension's add_desk copies the strip and
# each tab. Copy nested workspaces and panes here, including the live ones.
pub fn combine(live: desktop, incoming: saved_session, selection: text) -> Result<addition, text>
  let source = incoming.layout
  let chosen = selected_spaces(live, source, selection)
  if chosen.is_error() then return Result.Error(chosen.unwrap_error()) end if

  let spaces: array<workspace> = []
  for space in live.spaces
    let panels: array<pane> = []
    for item in space.panels
      panels.push(copy_panel(item, item.id))
    end for
    spaces.push(workspace { id: space.id, panels: panels, stage: space.stage, pair: space.pair })
  end for

  let pages: array<saved_page> = []
  let mut strip = live.strip
  let mut serial = live.serial
  let mut next_panel = live.next_panel
  let mut active = ""
  for i in chosen.unwrap()
    let original = source.spaces[i]
    serial = serial + 1
    let id = "desk-" + Convert.i32_to_text(serial)
    let added = add_desk(strip, workspace_tab(id, source.strip.tabs[i].title))
    if added.is_error() then return Result.Error(added.unwrap_error()) end if
    strip = added.unwrap()
    if active == "" or original.id == source.strip.active then active = id end if

    let space = workspace { id: id, panels: [], stage: 0, pair: 0 }
    # Keep stacking order in the array and rail order in the new IDs.
    for item in original.panels
      let panel_id = next_panel + rail_index(original, item.id) + 1
      let page = copy_page(incoming.pages, item.id, panel_id)
      if page.is_error() then return Result.Error(page.unwrap_error()) end if
      pages.push(page.unwrap())
      space.panels.push(copy_panel(item, panel_id))
      if original.stage == item.id then space.stage = panel_id end if
      if original.pair == item.id then space.pair = panel_id end if
    end for
    next_panel = next_panel + original.panels.len()
    spaces.push(space)
  end for
  let selected = select_desk(strip, active)
  if selected.is_error() then return Result.Error(selected.unwrap_error()) end if
  let layout = desktop { strip: selected.unwrap(), spaces: spaces, serial: serial, next_panel: next_panel }
  return Result.Ok(addition { layout: layout, pages: pages })
end fn

# Start from an empty strip so the file contains only the chosen desks,
# with fresh IDs and no counters inherited from the rest of the session.
pub fn select_workspaces(source: saved_session, selection: text) -> Result<saved_session, text>
  let empty = desktop { strip: empty_strip(), spaces: [], serial: 0, next_panel: 0 }
  let result = combine(empty, source, selection)
  if result.is_error() then return Result.Error(result.unwrap_error()) end if
  let chosen = result.unwrap()
  return Result.Ok(saved_session { layout: chosen.layout, pages: chosen.pages, light: source.light })
end fn
