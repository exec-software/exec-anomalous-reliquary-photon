# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.surface

import nil.std.core
import nil.std.ui
import nil.std.nildata
import nilwebview
import photon.workspaces
import photon.session
import photon.document
import photon.profile_menu
import photon.bookmark_menu
import photon.downloads
import photon.archive
import photon.address

fn q(value: text) -> text
  return to_json(string_value(value).unwrap()).unwrap()
end fn

fn num(value: i32) -> text
  return Convert.i32_to_text(value)
end fn

fn flag(value: bool) -> text
  if value then return "true" end if
  return "false"
end fn

fn common(desk: session, id: i32) -> text
  let space = current_space(desk.layout)
  # Escape can dismiss an address edit. Only replacing the session should
  # clear the independent start-page drafts in the other panels.
  let reset = if id == 0 then desk.reset else desk.restored end if
  return "{\"epoch\":" + q(control_epoch(desk)) + ",\"id\":" + num(id)
    + ",\"reset\":" + q(Convert.i64_to_text(reset))
    + ",\"light\":" + flag(desk.light) + ",\"active\":" + num(front(desk.layout))
    + ",\"stage\":" + num(space.stage) + ",\"pair\":" + num(space.pair)
end fn

fn preview_origin(tab: page) -> text
  if tab.local_doc.is_none() then return "" end if
  return tab.local_doc.unwrap().origin
end fn

fn summary(desk: session, space: workspace) -> text
  let mut panels = "["
  for item in space.panels
    if panels != "[" then panels = panels + "," end if
    let tab = find_page(desk, item.id).unwrap()
    panels = panels + "[" + num(item.id) + "," + q(address_of(tab)) + "," + flag(item.folded)
      + "," + flag(tab.busy or tab.loading) + "," + flag(tab.request != "") + "," + flag(tab.local_doc.is_some()) + "," + q(preview_origin(tab)) + "]"
  end for
  return panels + "]"
end fn

# The overview follows live pages. Save review uses a frozen copy and
# marks an unsupported address as null, distinct from a blank start page.
fn workspace_maps(desk: saved_session, live: Option<session>) -> text
  let mut out = "["
  let mut i = 0
  for space in desk.layout.spaces
    if i > 0 then out = out + "," end if
    let tab = desk.layout.strip.tabs[i]
    out = out + "{\"id\":" + q(space.id) + ",\"title\":" + q(tab.title)
      + ",\"stage\":" + num(space.stage) + ",\"pair\":" + num(space.pair) + ",\"panels\":["
    let mut first = true
    for item in space.panels
      if not first then out = out + "," end if
      first = false
      let mut url = "null"
      for page in desk.pages
        if page.id == item.id then
          if live.is_some() or page.url == "" or web_address(page.url).is_ok() then url = q(page.url) end if
          break
        end if
      end for
      # Only live maps use the running panel IDs. Exports have new IDs
      # and always preview the Start pages that the file will restore.
      let mut local = false
      let mut origin = ""
      if live.is_some() then
        let active_page = find_page(live.unwrap(), item.id).unwrap()
        local = active_page.local_doc.is_some()
        origin = preview_origin(active_page)
      end if
      out = out + "{\"id\":" + num(item.id) + ",\"url\":" + url + ",\"local\":" + flag(local) + ",\"origin\":" + q(origin)
        + ",\"folded\":" + flag(item.folded) + ",\"x\":" + num(item.x) + ",\"y\":" + num(item.y)
        + ",\"w\":" + num(item.w) + ",\"h\":" + num(item.h) + "}"
    end for
    out = out + "]}"
    i = i + 1
  end for
  return out + "]"
end fn

fn download_state(desk: session) -> text
  let mut waiting = 0
  let mut active = 0
  let mut rows = "["
  for item in desk.downloads.items
    if item.state == "requested" then waiting = waiting + 1 end if
    if item.state == "progress" then active = active + 1 end if
    if desk.overlay == "downloads" then
      if rows != "[" then rows = rows + "," end if
      rows = rows + "{\"id\":" + q(item.serial) + ",\"state\":" + q(item.state)
        + ",\"name\":" + q(item.name) + ",\"url\":" + q(item.url) + ",\"path\":" + q(item.path)
        + ",\"received\":" + Convert.i64_to_text(item.received) + ",\"total\":" + Convert.i64_to_text(item.total)
        + ",\"detail\":" + q(item.detail) + "}"
    end if
  end for
  let out = ",\"pendingDownloads\":" + num(waiting) + ",\"activeDownloads\":" + num(active)
  if desk.overlay != "downloads" then return out end if
  return out + ",\"downloadsUnavailable\":" + flag(desk.downloads.unavailable)
    + ",\"downloads\":" + rows + "]"
end fn

fn recent_state(desk: session) -> text
  let count = ",\"recentCount\":" + num(desk.recent.items.len())
  if desk.overlay != "recent" then return count end if
  let mut rows = "["
  for item in desk.recent.items
    if rows != "[" then rows = rows + "," end if
    rows = rows + "{\"serial\":" + q(item.serial) + ",\"desk\":" + q(item.workspace_id)
      + ",\"url\":" + q(item.url) + ",\"x\":" + num(item.x) + ",\"y\":" + num(item.y)
      + ",\"w\":" + num(item.w) + ",\"h\":" + num(item.h) + "}"
  end for
  return count + ",\"recent\":" + rows + "]"
end fn

fn bar_state(desk: session) -> text
  let d = desk.layout
  let mut tabs = "["
  let mut i = 0
  for item in d.strip.tabs
    if i > 0 then tabs = tabs + "," end if
    tabs = tabs + "[" + q(item.id) + "," + q(item.title) + "," + num(d.spaces[i].panels.len()) + "]"
    i = i + 1
  end for
  let mut out = common(desk, 0) + ",\"localFiles\":" + flag(desk.local_files) + ",\"tabs\":" + tabs + "],\"desk\":" + q(d.strip.active)
    + ",\"panels\":" + summary(desk, current_space(d)) + ",\"overlay\":" + q(desk.overlay)
    + ",\"focus\":" + flag(desk.focus) + ",\"confirm\":" + flag(desk.confirm)
    + ",\"profile\":" + q(desk.identity.name)
    + ",\"recovery\":" + q(desk.recovery_mode) + ",\"recoveryIssue\":" + q(desk.recovery_issue)
    + ",\"note\":" + q(desk.note) + download_state(desk) + recent_state(desk)
  let active = find_page(desk, front(d))
  if desk.overlay == "" and desk.marks.problem == "" then
    let saved = page_bookmark(desk)
    if saved.is_some() then
      out = out + ",\"canBookmark\":true,\"bookmarked\":" + flag(saved.unwrap().title != "")
    end if
  else if desk.overlay == "bookmarks" then
    let mut rows = "["
    for entry in desk.marks.items
      if rows != "[" then rows = rows + "," end if
      rows = rows + "[" + q(entry.title) + "," + q(entry.url) + "]"
    end for
    out = out + ",\"bookmarks\":" + rows + "]"
  else if desk.marks.picked.is_some() and bookmark_sheet(desk) then
    let item = desk.marks.picked.unwrap()
    out = out + ",\"bookmark\":[" + q(item.title) + "," + q(item.url) + "]"
  end if
  if profile_sheet(desk) then
    let mut names = "["
    for name in desk.identity.names
      if names != "[" then names = names + "," end if
      names = names + q(name)
    end for
    let editing = if desk.identity.editing.is_some() then desk.identity.editing.unwrap().name else "" end if
    out = out + ",\"profiles\":" + names + "],\"choosing\":" + flag(desk.identity.choosing)
      + ",\"startup\":" + flag(desk.identity.startup) + ",\"clearing\":" + q(editing)
  end if
  if active.is_some() then
    let tab = active.unwrap()
    if desk.overlay == "" and current_link(tab) != "" then
      out = out + ",\"link\":" + q(tab.link.serial) + ",\"destination\":" + q(tab.link.destination)
    end if
    out = out + ",\"back\":" + flag(has_back(tab)) + ",\"forward\":" + flag(has_forward(tab))
      + ",\"request\":" + q(tab.request) + ",\"warning\":" + q(tab.warning)
  end if
  if desk.overlay == "overview" or desk.overlay == "recovery" or desk.overlay == "recent" then
    out = out + ",\"maps\":" + workspace_maps(live_session(desk), Option.Some(desk))
  end if
  if desk.preview.is_some() and desk.overlay == "export" then
    let frozen = desk.preview.unwrap()
    out = out + ",\"preview\":{\"active\":" + q(frozen.layout.strip.active)
      + ",\"desks\":" + workspace_maps(frozen, Option.None) + "}"
  else if desk.preview.is_some() then
    let review = encode_session(desk.preview.unwrap())
    if review.is_ok() then out = out + ",\"preview\":" + review.unwrap() end if
  end if
  return out + "}"
end fn

fn card_state(desk: session, tab: page, item: pane, height: i32) -> text
  let mut local = ""
  if tab.local_doc.is_some() then local = ",\"localFiles\":" + flag(desk.local_files) + ",\"document\":" + document_state(tab.local_doc.unwrap()) end if
  return common(desk, tab.id) + local + ",\"url\":" + q(address_of(tab))
    + ",\"waiting\":" + flag(tab.busy) + ",\"problem\":" + q(tab.problem)
    + ",\"folded\":" + flag(item.folded) + ",\"field\":[" + num(desk.width) + "," + num(height)
    + "],\"rect\":[" + num(item.x) + "," + num(item.y) + "," + num(item.w) + "," + num(item.h) + "]}"
end fn

# Each local document has at most one update in flight. Acknowledging an
# older frame makes the current model eligible for painting immediately.
fn paint(view: local_view, model: text) -> text
  if not view.ready or view.painting != 0 or view.last == model then return "" end if
  let update = evaluate_function(view.control.surface, "return photon(" + model + ");")
  if update.is_error() then return update.unwrap_error() end if
  view.painting = update.unwrap().id
  view.last = model
  return ""
end fn

fn bigger(a: i32, b: i32) -> i32
  if a > b then return a end if
  return b
end fn

fn fit(area: Widget, child: Widget, x: i32, y: i32, w: i32, h: i32) -> text
  let result = place_widget(area, child, x as i64, y as i64, bigger(w, 1) as i64, bigger(h, 1) as i64)
  if result.is_error() then return result.unwrap_error() end if
  return ""
end fn

fn project(desk: session, tab: page, item: pane, top: i32, height: i32) -> text
  let space = current_space(desk.layout)
  let width = desk.width
  let mut left = item.x * width / 1000
  let mut y = item.y * height / 1000
  let mut w = (item.x + item.w) * width / 1000 - left
  let mut h = (item.y + item.h) * height / 1000 - y
  if space.stage != 0 then
    left = 0
    y = 0
    w = width
    h = height
    if space.pair != 0 then
      if item.id == space.pair then
        left = width / 2
        w = width - left
      else
        w = width / 2
      end if
    end if
  else if item.folded then
    h = 31
  end if
  let placed = fit(desk.root, tab.frame, left, top + y, w, h)
  if placed != "" then return placed end if
  let frame = fit(tab.stack, tab.face.slot, 0, 0, w, h)
  if frame != "" then return frame end if
  if desk.local_files and tab.local_doc.is_some() and not item.folded and h > 43 and w > 8 then
    size_document(tab.local_doc.unwrap(), w - 6)
  end if
  let show_web = not item.folded and visible_page(tab) and h > 43 and w > 8
  if show_web then
    let positioned = fit(tab.stack, tab.slot, 3, 30, w - 6, h - 40)
    if positioned != "" then return positioned end if
  end if
  let visible = set_visible(tab.slot, show_web)
  if visible.is_error() then return visible.unwrap_error() end if
  return paint(tab.face, card_state(desk, tab, item, height))
end fn

fn displayed(desk: session, tab: page) -> bool
  if desk.overlay != "" or locate(desk.layout, tab.id).is_none() then return false end if
  let space = current_space(desk.layout)
  return space.stage == 0 or space.stage == tab.id or space.pair == tab.id
end fn

pub fn observe(desk: session)
  let width = widget_width(desk.root).unwrap_or(0) as i32
  let height = widget_height(desk.root).unwrap_or(0) as i32
  if width > 0 and height > 0 and (width != desk.width or height != desk.height) then
    desk.width = width
    desk.height = height
    # A resize cancels panel gestures, but the frozen file review has no
    # draggable panels. Its selection remains valid while the bar repaints.
    if desk.preview.is_some() then
      desk.dirty = true
    else
      invalidate(desk)
    end if
  end if
  let mut focused = 0
  for tab in desk.pages
    if tab.view.is_some() and widget_focused(tab.slot).unwrap_or(false) then focused = tab.id end if
  end for
  if focused != desk.observed then
    desk.observed = focused
    if focused != 0 and focused != front(desk.layout) and not desk.focus and not desk.focus_panel then
      let clicked = find_page(desk, focused)
      if clicked.is_some() and displayed(desk, clicked.unwrap()) then
        let selected = arrange(desk, "pick " + num(focused))
      end if
    end if
  end if
end fn

pub fn refresh(bar: local_view, desk: session) -> text
  if not bar.ready or not desk.dirty then return "" end if
  let background = fit(desk.root, bar.slot, 0, 0, desk.width, desk.height)
  if background != "" then return background end if
  let active = find_page(desk, front(desk.layout))
  let mut top = 84
  if active.is_some() then
    let tab = active.unwrap()
    if tab.request != "" or tab.warning != "" or current_link(tab) != "" then top = top + 38 end if
  end if
  let height = bigger(1, desk.height - top - 28)
  for tab in desk.pages
    let shown = set_visible(tab.frame, displayed(desk, tab))
    if shown.is_error() then return shown.unwrap_error() end if
  end for
  let mut order = ""
  let space = current_space(desk.layout)
  for item in space.panels
    let tab = find_page(desk, item.id).unwrap()
    if displayed(desk, tab) then
      let moving = desk.drag.is_some() and desk.drag.unwrap().id == item.id
      let projected = if moving then desk.drag.unwrap() else item end if
      let issue = project(desk, tab, projected, top, height)
      if issue != "" then return issue end if
      order = order + "/" + num(item.id)
    end if
  end for
  if order != desk.order then
    for item in space.panels
      let tab = find_page(desk, item.id).unwrap()
      if displayed(desk, tab) then
        let raised = raise_widget(tab.frame)
        if raised.is_error() then return raised.unwrap_error() end if
      end if
    end for
    desk.order = order
  end if
  # GTK focus stays on the old document when a sibling is raised. Wait
  # until the target has been placed and made visible before sending keys.
  if desk.focus_panel and active.is_some() then
    desk.focus_panel = false
    let tab = active.unwrap()
    if visible_page(tab) and widget_visible(tab.slot).unwrap_or(false) then
      desk.focus = not focus_widget(tab.slot).unwrap_or(false)
    else
      desk.focus = true
    end if
  end if
  if bar.painting == 0 then
    if desk.focus then
      let focused = focus_widget(bar.slot)
      if focused.is_error() then return focused.unwrap_error() end if
      bar.last = ""
    end if
    bar.link_serial = ""
    if active.is_some() and desk.overlay == "" then bar.link_serial = current_link(active.unwrap()) end if
    let result = paint(bar, bar_state(desk))
    if result != "" then return result end if
    desk.focus = false
  end if
  desk.dirty = false
  return ""
end fn
