# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.archive

import nil.std.core
import nil.std.text
import nil.std.nildata
import anomalous.desk
import photon.address
import photon.workspaces

# A file describes an arrangement. It carries neither host handles nor
# grants, navigation requests, history, or the generation of a live desk.
pub struct saved_page
  id: i32
  url: text
end struct

pub struct saved_session
  layout: desktop
  pages: array<saved_page>
  light: bool
end struct

pub const session_limit: i32 = 131072
const schema: text = "photon.session.v1"
const invalid: text = "Invalid Photon session."
const bad_layout: text = "Invalid workspace or panel placement."
const bad_address: text = "A page cannot be saved or restored with this address."
const too_large: text = "The session exceeds 128 KiB."

fn valid_desk_id(id: text, serial: i32) -> bool
  if not starts_with(id, "desk-") or id.len() < 6 or id.len() > 15 then return false end if
  let number = Convert.try_to_i64(id.substr(5, id.len() - 5)).unwrap_or(-1)
  return number > 0 and number <= serial and id == "desk-" + Convert.i64_to_text(number)
end fn

fn valid_stage(space: workspace) -> bool
  let n = space.panels.len()
  if space.stage == 0 then return space.pair == 0 end if
  if n == 0 or space.stage == space.pair then return false end if
  let top = space.panels[n - 1]
  if top.folded then return false end if
  if space.pair == 0 then return top.id == space.stage end if
  if n < 2 then return false end if
  let second = space.panels[n - 2]
  if second.folded then return false end if
  return (top.id == space.stage and second.id == space.pair)
    or (second.id == space.stage and top.id == space.pair)
end fn

fn page_index(pages: array<saved_page>, id: i32) -> i32
  let mut i = 0
  while i < pages.len()
    if pages[i].id == id then return i end if
    i = i + 1
  end while
  return -1
end fn

# Validate the whole graph on both paths. Every panel owns exactly one
# page, even when it shows Home. Rows within a desk run back to front.
fn validate_snapshot(snapshot: saved_session) -> text
  let d = snapshot.layout
  if d.spaces.len() == 0 or d.spaces.len() > 10 or d.spaces.len() != d.strip.tabs.len() then
    return bad_layout
  end if
  if d.serial < 1 or d.next_panel < 0 then
    return bad_layout
  end if
  if snapshot.pages.len() > panel_limit or active_desk(d.strip).is_error() then return bad_layout end if
  let seen: array<i32> = []
  let mut i = 0
  for space in d.spaces
    let tab = d.strip.tabs[i]
    if tab.id != space.id or not valid_desk_id(tab.id, d.serial) or not valid_title(tab.title) then
      return bad_layout
    end if
    let mut j = 0
    while j < i
      if d.spaces[j].id == space.id then return bad_layout end if
      j = j + 1
    end while
    if space.panels.len() > panel_limit or not valid_stage(space) then return bad_layout end if
    for panel in space.panels
      if panel.id < 1 or panel.id > d.next_panel or not valid_geometry(panel.x, panel.y, panel.w, panel.h) then
        return bad_layout
      end if
      for other in seen
        if other == panel.id then return bad_layout end if
      end for
      let pos = page_index(snapshot.pages, panel.id)
      if pos < 0 then return bad_layout end if
      let url = snapshot.pages[pos].url
      if url != "" and web_address(url).is_error() then return bad_address end if
      seen.push(panel.id)
    end for
    i = i + 1
  end for
  if seen.len() != snapshot.pages.len() then return bad_layout end if
  return ""
end fn

fn quote(value: text) -> text
  return to_json(string_value(value).unwrap()).unwrap()
end fn

fn number(value: i32) -> text
  return Convert.i32_to_text(value)
end fn

fn flag(value: bool) -> text
  if value then return "true" end if
  return "false"
end fn

pub fn encode_session(snapshot: saved_session) -> Result<text, text>
  let issue = validate_snapshot(snapshot)
  if issue != "" then return Result.Error(issue) end if
  let d = snapshot.layout
  let mut out = "{\"schema\":" + quote(schema) + ",\"light\":" + flag(snapshot.light)
    + ",\"active\":" + quote(d.strip.active) + ",\"serial\":" + number(d.serial)
    + ",\"nextPanel\":" + number(d.next_panel) + ",\"desks\":["
  let mut i = 0
  for space in d.spaces
    if i > 0 then out = out + "," end if
    out = out + "{\"id\":" + quote(space.id) + ",\"title\":" + quote(d.strip.tabs[i].title)
      + ",\"stage\":" + number(space.stage) + ",\"pair\":" + number(space.pair) + ",\"panels\":["
    let mut first = true
    for panel in space.panels
      if not first then out = out + "," end if
      first = false
      let page = snapshot.pages[page_index(snapshot.pages, panel.id)]
      out = out + "{\"id\":" + number(panel.id) + ",\"x\":" + number(panel.x)
        + ",\"y\":" + number(panel.y) + ",\"w\":" + number(panel.w) + ",\"h\":" + number(panel.h)
        + ",\"folded\":" + flag(panel.folded) + ",\"url\":" + quote(page.url) + "}"
    end for
    out = out + "]}"
    i = i + 1
  end for
  out = out + "]}"
  if out.len() > session_limit then return Result.Error(too_large) end if
  return Result.Ok(out)
end fn

# Never coerce a string or round a fractional position. Negative sentinels
# cannot pass the bounds and reference checks above.
fn field(row: Value, key: text) -> Value
  let entry = object_get(row, key)
  if entry.is_error() then return null_value().unwrap() end if
  return entry.unwrap().unwrap_or(null_value().unwrap())
end fn

fn integer(row: Value, key: text) -> i32
  let v = field(row, key)
  if kind(v).unwrap_or("") != "integer" then return -1 end if
  let n = as_i64(v).unwrap_or(-1)
  if n < 0 or n > 2147483647 then return -1 end if
  return n as i32
end fn

fn shape(row: Value, fields: i64) -> bool
  return kind(row).unwrap_or("") == "object" and size(row).unwrap_or(-1) == fields
end fn

fn length_of(items: Value) -> i64
  if kind(items).unwrap_or("") != "array" then return -1 end if
  return size(items).unwrap_or(-1)
end fn

pub fn decode_session(source: text) -> Result<saved_session, text>
  if source.len() > session_limit then return Result.Error(too_large) end if
  let loaded = from_json(source)
  if loaded.is_error() then return Result.Error(invalid) end if
  let root = loaded.unwrap()
  if not shape(root, 6) or text_value(field(root, "schema")).unwrap_or("") != schema then
    return Result.Error(invalid)
  end if
  let light = bool_value(field(root, "light"))
  let active = text_value(field(root, "active")).unwrap_or("")
  let desks = field(root, "desks")
  let count = length_of(desks)
  if light.is_error() or count < 1 or count > 10 then return Result.Error(invalid) end if
  let mut strip = empty_strip()
  let spaces: array<workspace> = []
  let pages: array<saved_page> = []
  let mut i: i64 = 0
  while i < count
    let row = array_get(desks, i).unwrap().unwrap()
    if not shape(row, 5) then return Result.Error(invalid) end if
    let id = text_value(field(row, "id")).unwrap_or("")
    let title = text_value(field(row, "title")).unwrap_or("")
    let added = add_desk(strip, workspace_tab(id, title))
    if added.is_error() then return Result.Error(bad_layout) end if
    strip = added.unwrap()
    let items = field(row, "panels")
    let total = length_of(items)
    if total < 0 or total + pages.len() > panel_limit then return Result.Error(bad_layout) end if
    let panels: array<pane> = []
    let mut j: i64 = 0
    while j < total
      let item = array_get(items, j).unwrap().unwrap()
      if not shape(item, 7) then return Result.Error(invalid) end if
      let folded = bool_value(field(item, "folded"))
      let url = text_value(field(item, "url"))
      if folded.is_error() or url.is_error() then return Result.Error(invalid) end if
      let key = integer(item, "id")
      panels.push(pane {
        id: key, x: integer(item, "x"), y: integer(item, "y"),
        w: integer(item, "w"), h: integer(item, "h"), folded: folded.unwrap()
      })
      pages.push(saved_page { id: key, url: url.unwrap() })
      j = j + 1
    end while
    spaces.push(workspace {
      id: id, panels: panels, stage: integer(row, "stage"), pair: integer(row, "pair")
    })
    i = i + 1
  end while
  let selected = select_desk(strip, active)
  if selected.is_error() then return Result.Error(bad_layout) end if
  let d = desktop {
    strip: selected.unwrap(), spaces: spaces,
    serial: integer(root, "serial"), next_panel: integer(root, "nextPanel")
  }
  let snapshot = saved_session { layout: d, pages: pages, light: light.unwrap() }
  let issue = validate_snapshot(snapshot)
  if issue != "" then return Result.Error(issue) end if
  return Result.Ok(snapshot)
end fn
