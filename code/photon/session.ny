# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.session

import nil.std.core
import nil.std.io
import nil.std.text
import nil.std.nildata
import nil.std.ui
import nilwebview
import anomalous.html
import photon.address
import photon.history

# The chrome has its own HTML control and queue. Only its messages reach
# dispatch. Page events can suggest a URL, never a browser action.
pub struct page
  id: i32
  frame: Widget
  slot: Widget
  view: Option<html_control>
  log: history_state
  busy: bool
  problem: text
  request: text
  warning: text
end struct

pub struct session
  provider: text
  root: Widget
  pages: array<page>
  active: i32
  serial: i32
  companion: i32
  dirty: bool
  focus: bool
  quit: bool
end struct

pub fn new_session(provider: text, root: Widget) -> session
  return session {
    provider: provider, root: root, pages: [], active: 0, serial: 0, companion: 0,
    dirty: true, focus: true, quit: false
  }
end fn

pub fn new_tab(desk: session) -> text
  if desk.pages.len() >= 12 then
    desk.pages[desk.active].warning = "Close a tab before opening another. The limit is 12."
    desk.dirty = true
    return ""
  end if
  let wrapper = create_scroll_area(desk.root)
  if wrapper.is_error() then return wrapper.unwrap_error() end if
  let frame = wrapper.unwrap()
  let wide = set_expansion(frame, true, true)
  if wide.is_error() then return wide.unwrap_error() end if
  let created = create_column(frame)
  if created.is_error() then return created.unwrap_error() end if
  let slot = created.unwrap()
  let expanded = set_expansion(slot, true, true)
  if expanded.is_error() then return expanded.unwrap_error() end if
  let hidden = set_visible(frame, false)
  if hidden.is_error() then return hidden.unwrap_error() end if
  desk.companion = 0
  desk.serial = desk.serial + 1
  desk.active = desk.pages.len()
  desk.pages.push(page {
    id: desk.serial, frame: frame, slot: slot, view: Option.None, log: new_history(),
    busy: false, problem: "", request: "", warning: ""
  })
  desk.dirty = true
  desk.focus = true
  return ""
end fn

fn release(tab: page) -> text
  tab.busy = false
  if tab.view.is_some() then
    let closed = close_html(tab.view.unwrap())
    if closed.is_error() then return closed.unwrap_error() end if
    tab.view = Option.None
  end if
  return ""
end fn

pub fn close_tabs(desk: session) -> text
  let mut issue = ""
  for tab in desk.pages
    let result = release(tab)
    if result != "" then issue = result end if
  end for
  return issue
end fn

fn remove_tab(desk: session, index: i32) -> text
  let tab = desk.pages[index]
  if index == desk.active or tab.id == desk.companion then desk.companion = 0 end if
  let issue = release(tab)
  if issue != "" then return issue end if
  let removed = destroy_widget(tab.frame)
  if removed.is_error() then return removed.unwrap_error() end if
  let remaining: array<page> = []
  for item in desk.pages
    if item.id != tab.id then remaining.push(item) end if
  end for
  desk.pages = remaining
  if desk.pages.len() == 0 then
    desk.quit = true
  else if index < desk.active or desk.active == desk.pages.len() then
    desk.active = desk.active - 1
  end if
  return ""
end fn

fn failed(tab: page, message: text) -> text
  tab.problem = message
  return release(tab)
end fn

fn start_load(tab: page) -> text
  let result = load_web(tab.view.unwrap(), current(tab.log))
  if result.is_error() then return failed(tab, result.unwrap_error()) end if
  return ""
end fn

# A history entry represents a user action, including an attempted load.
# A failed entry displays a local explanation and can be retried or left.
fn display(desk: session, tab: page) -> text
  tab.problem = ""
  tab.request = ""
  tab.warning = ""
  if current(tab.log) == "" then desk.companion = 0 end if
  if current(tab.log) == "" or tab.busy then
    let issue = release(tab)
    if issue != "" then return issue end if
  end if
  if current(tab.log) == "" then
    desk.focus = true
    return ""
  end if
  tab.busy = true
  if tab.view.is_none() then
    let mounted = mount_html(desk.provider, tab.slot)
    if mounted.is_error() then return failed(tab, mounted.unwrap_error()) end if
    tab.view = Option.Some(mounted.unwrap())
    return ""
  end if
  return start_load(tab)
end fn

fn navigate_to(desk: session, tab: page, address: text) -> text
  let added = visit(tab.log, address)
  return display(desk, tab)
end fn

pub fn visible_page(tab: page) -> bool
  return not tab.busy and tab.problem == "" and current(tab.log) != "" and tab.view.is_some()
end fn

# A pair uses the actual two views. Changing which tab receives commands
# leaves the documents where they are in the row.
fn toggle_pair(desk: session, tab: page)
  if desk.companion != 0 then
    desk.companion = 0
    return
  end if
  if visible_page(tab) then
    let mut offset = 1
    while offset < desk.pages.len()
      let other = desk.pages[(desk.active + offset) % desk.pages.len()]
      if visible_page(other) then
        desk.companion = other.id
        return
      end if
      offset = offset + 1
    end while
  end if
  tab.warning = "Open two pages in separate tabs to view them side by side."
end fn

pub fn dispatch(desk: session, command: text) -> text
  if desk.quit then return "" end if
  let tab = desk.pages[desk.active]
  desk.dirty = true
  if command == "quit" then
    desk.quit = true
  else if command == "new" then
    return new_tab(desk)
  else if command == "close" then
    return remove_tab(desk, desk.active)
  else if command == "pair" then
    toggle_pair(desk, tab)
  else if command == "focus" then
    desk.focus = true
  else if starts_with(command, "pick ") or starts_with(command, "drop ") then
    let id = Convert.try_to_i64(command.substr(5, command.len() - 5)).unwrap_or(-1)
    let mut i = 0
    while i < desk.pages.len()
      if desk.pages[i].id as i64 == id then
        if starts_with(command, "drop ") then return remove_tab(desk, i) end if
        if desk.pages[i].id == desk.companion then
          desk.companion = tab.id
        else if i != desk.active then
          desk.companion = 0
        end if
        desk.active = i
        desk.focus = current(desk.pages[i].log) == ""
        return ""
      end if
      i = i + 1
    end while
  else if command == "home" then
    return navigate_to(desk, tab, "")
  else if command == "back" then
    if move_back(tab.log) then return display(desk, tab) end if
  else if command == "forward" then
    if move_forward(tab.log) then return display(desk, tab) end if
  else if command == "reload" then
    return display(desk, tab)
  else if command == "stop" and tab.busy then
    return failed(tab, "Loading stopped.")
  else if command == "dismiss" then
    tab.request = ""
    tab.warning = ""
  else if starts_with(command, "follow ") then
    # The confirmation belongs to the exact destination shown in the bar.
    let shown = command.substr(7, command.len() - 7)
    if tab.request != "" and tab.request == shown and not tab.busy then
      return navigate_to(desk, tab, shown)
    end if
  else if starts_with(command, "open ") then
    let address = resolve_input(command.substr(5, command.len() - 5))
    if address.is_error() then
      tab.warning = address.unwrap_error()
      tab.request = ""
    else
      return navigate_to(desk, tab, address.unwrap())
    end if
  end if
  return ""
end fn

pub fn decode_text(payload: text) -> text
  if payload.len() > 32768 then return "" end if
  let parsed = from_json(payload)
  if parsed.is_error() then return "" end if
  return text_value(parsed.unwrap()).unwrap_or("")
end fn

pub fn poll_page(desk: session, tab: page) -> text
  if tab.view.is_none() then return "" end if
  let view = tab.view.unwrap()
  let result = poll_html(view)
  if result.is_error() then
    desk.dirty = true
    return failed(tab, result.unwrap_error())
  end if
  let notice = result.unwrap()
  if notice.is_none() then return "" end if
  let event = notice.unwrap()
  if event.window.handle != view.surface.handle then return "Unexpected page identity" end if
  match event.kind
    nilwebview::EventKind.Ready ->
      desk.dirty = true
      let shown = show_html(view)
      if shown.is_error() then return failed(tab, shown.unwrap_error()) end if
      return start_load(tab)
    nilwebview::EventKind.NavigationCompleted ->
      tab.busy = false
    nilwebview::EventKind.NavigationRequested ->
      if tab.request == "" then
        let dest = web_address(decode_text(event.payload_json))
        if dest.is_ok() then
          tab.request = dest.unwrap()
        else
          tab.warning = "This page requested an unsupported destination."
        end if
      end if
    nilwebview::EventKind.NavigationFailed ->
      desk.dirty = true
      # A cancelled request can be reported after the failed operation.
      # Keep its queue alive so that either ordering offers the same choice.
      match event.failure_kind
        FailureKind.Cancelled ->
          tab.busy = false
          tab.problem = "The site requested another address."
          return ""
        _ -> tab.busy = false
      end match
      return failed(tab, "The page could not load. Check the address and your connection.")
    nilwebview::EventKind.CloseRequested ->
      desk.dirty = true
      return failed(tab, "The page closed.")
    nilwebview::EventKind.InitializationFailed ->
      desk.dirty = true
      return failed(tab, "The web view could not start.")
    nilwebview::EventKind.ProviderFailed ->
      desk.dirty = true
      return failed(tab, "The web process stopped. Reload to start a new one.")
    _ -> return ""
  end match
  desk.dirty = true
  return ""
end fn
