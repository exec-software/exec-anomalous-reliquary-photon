# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module exec_anomalous_reliquary_photon

import nil.std.core
import nil.std.io
import nil.std.system
import nil.std.threading
import nil.std.nildata
import nil.std.ui
import nilwebview
import anomalous.html
import anomalous.application
import photon.session
import photon.history

struct shell
  host: nil.std.ui::Window
  panel: Widget
  chrome: html_control
  loaded: bool
  painting: i64
  keys: array<Widget>
end struct

fn check_package(path: text) -> text
  let source = read_text(path)
  if source.is_error() then return source.unwrap_error() end if
  let opened = open_application(source.unwrap())
  if opened.is_error() then return opened.unwrap_error() end if
  let app = opened.unwrap()
  let plan = plan_module(app, "org.anomalous.photon.page", "desktop", "page-1")
  if plan.is_error() then return plan.unwrap_error() end if
  if plan.unwrap().surface != "card" or plan.unwrap().package_id != "org.anomalous.photon" then
    return "Expected the Photon page card"
  end if
  if select_view(app, "browse").is_error() then return "Missing the Browse view" end if
  return ""
end fn

# Only serialized values enter the trusted document. Web documents are
# never evaluated by Photon. Render address and status with text nodes.
fn quoted(value: text) -> text
  return to_json(string_value(value).unwrap()).unwrap()
end fn

fn flag(value: bool) -> text
  if value then return "true" end if
  return "false"
end fn

fn state_json(desk: session) -> text
  let mut tabs = "["
  for tab in desk.pages
    if tabs != "[" then tabs = tabs + "," end if
    tabs = tabs + "[" + Convert.i32_to_text(tab.id) + "," + quoted(current(tab.log)) + "," + flag(tab.busy) + "," + flag(tab.request != "") + "]"
  end for
  let active = desk.pages[desk.active]
  return "{\"tabs\":" + tabs + "],\"active\":" + Convert.i32_to_text(desk.active)
    + ",\"pair\":" + Convert.i32_to_text(desk.companion)
    + ",\"back\":" + flag(can_back(active.log)) + ",\"forward\":" + flag(can_forward(active.log))
    + ",\"request\":" + quoted(active.request) + ",\"warning\":" + quoted(active.warning)
    + ",\"problem\":" + quoted(active.problem) + ",\"focus\":" + flag(desk.focus) + "}"
end fn

fn refresh(ui: shell, desk: session) -> text
  if not ui.loaded or ui.painting != 0 or not desk.dirty then return "" end if
  let active = desk.pages[desk.active]
  let full = not visible_page(active)
  for other in desk.pages
    if other.id == desk.companion and not visible_page(other) then desk.companion = 0 end if
  end for
  let mut height: i64 = 42
  if desk.pages.len() > 1 then height = height + 32 end if
  if active.request != "" or active.warning != "" then height = height + 38 end if
  let sized = set_requested_size(ui.panel, 0, height)
  if sized.is_error() then return sized.unwrap_error() end if
  let expanded = set_expansion(ui.panel, true, full)
  if expanded.is_error() then return expanded.unwrap_error() end if
  for tab in desk.pages
    let shown = set_visible(tab.frame, not full and (active.id == tab.id or desk.companion == tab.id))
    if shown.is_error() then return shown.unwrap_error() end if
  end for
  let update = evaluate_function(ui.chrome.surface, "return photon(" + state_json(desk) + ");")
  if update.is_error() then return update.unwrap_error() end if
  ui.painting = update.unwrap().id
  desk.dirty = false
  desk.focus = false
  return ""
end fn

fn poll_bar(ui: shell, desk: session, markup: text) -> text
  let result = poll_html(ui.chrome)
  if result.is_error() then return result.unwrap_error() end if
  if result.unwrap().is_none() then return "" end if
  let event = result.unwrap().unwrap()
  if event.window.handle != ui.chrome.surface.handle then return "Unexpected toolbar identity" end if
  match event.kind
    nilwebview::EventKind.Ready ->
      let loaded = load_document(ui.chrome, markup)
      if loaded.is_error() then return loaded.unwrap_error() end if
      let shown = show_html(ui.chrome)
      if shown.is_error() then return shown.unwrap_error() end if
    nilwebview::EventKind.NavigationCompleted ->
      if ui.loaded then return "Unexpected toolbar navigation" end if
      ui.loaded = true
      let presented = nil.std.ui::show_window(ui.host)
      if presented.is_error() then return presented.unwrap_error() end if
    nilwebview::EventKind.PageMessage ->
      if ui.loaded then return dispatch(desk, decode_text(event.payload_json)) end if
    nilwebview::EventKind.ScriptCompleted ->
      if event.operation.is_none() or ui.painting == 0 then return "Unexpected toolbar update" end if
      let op = event.operation.unwrap()
      if op.id != ui.painting or op.window.handle != ui.chrome.surface.handle then
        return "Mismatched toolbar update"
      end if
      if event.payload_json != "true" then return "Toolbar did not accept the session" end if
      ui.painting = 0
    nilwebview::EventKind.CloseRequested -> desk.quit = true
    nilwebview::EventKind.NavigationRequested -> return "Blocked navigation in the browser controls"
    _ -> return "Could not display the browser controls. " + event.detail
  end match
  return ""
end fn

fn poll_host(ui: shell, desk: session) -> text
  let result = nil.std.ui::poll_event(ui.host)
  if result.is_error() then return result.unwrap_error() end if
  if result.unwrap().is_none() then return "" end if
  let event = result.unwrap().unwrap()
  if is_close_request(event) then desk.quit = true end if
  if is_click(event) then
    let actions = ["new", "close", "focus", "reload", "home", "pair", "quit"]
    let mut i = 0
    while i < ui.keys.len()
      if event_for(event, ui.keys[i]) then return dispatch(desk, actions[i]) end if
      i = i + 1
    end while
  end if
  return ""
end fn

fn run(ui: shell, desk: session, markup: text, input: text) -> text
  let issue = new_tab(desk)
  if issue != "" then return issue end if
  if input != "" then
    let opened = dispatch(desk, "open " + input)
    if opened != "" then return opened end if
  end if
  while not desk.quit
    let host_issue = poll_host(ui, desk)
    if host_issue != "" or desk.quit then return host_issue end if
    let bar_issue = poll_bar(ui, desk, markup)
    if bar_issue != "" or desk.quit then return bar_issue end if
    for tab in desk.pages
      let page_issue = poll_page(desk, tab)
      if page_issue != "" then return page_issue end if
    end for
    let render_issue = refresh(ui, desk)
    if render_issue != "" then return render_issue end if
    sleep_ms(10)
  end while
  return ""
end fn

fn start(host: nil.std.ui::Window, provider: text, markup: text, input: text) -> text
  let root = window_root(host)
  let keys: array<Widget> = []
  let menu = create_menu(host, "Photon")
  if menu.is_error() then return menu.unwrap_error() end if
  let titles = ["New tab", "Close tab", "Focus address", "Reload", "Home", "Side by side", "Quit Photon"]
  let shortcuts = ["Ctrl+T", "Ctrl+W", "Ctrl+L", "Ctrl+R", "Ctrl+H", "Ctrl+Shift+S", "Ctrl+Q"]
  let mut i = 0
  while i < titles.len()
    let item = create_menu_item(menu.unwrap(), titles[i], shortcuts[i])
    if item.is_error() then return item.unwrap_error() end if
    keys.push(item.unwrap())
    i = i + 1
  end while
  let panel = create_scroll_area(root)
  if panel.is_error() then return panel.unwrap_error() end if
  let slot = create_column(panel.unwrap())
  if slot.is_error() then return slot.unwrap_error() end if
  let expanded = set_expansion(slot.unwrap(), true, true)
  if expanded.is_error() then return expanded.unwrap_error() end if
  let mounted = mount_html(provider, slot.unwrap())
  if mounted.is_error() then return mounted.unwrap_error() end if
  let ui = shell {
    host: host, panel: panel.unwrap(), chrome: mounted.unwrap(),
    loaded: false, painting: 0, keys: keys
  }
  let row = create_row(root)
  if row.is_error() then return row.unwrap_error() end if
  let gap = set_spacing(row.unwrap(), 1)
  if gap.is_error() then return gap.unwrap_error() end if
  let desk = new_session(provider, row.unwrap())
  let issue = run(ui, desk, markup, input)
  let tabs_issue = close_tabs(desk)
  let closed = close_html(ui.chrome)
  if issue != "" then return issue end if
  if tabs_issue != "" then return tabs_issue end if
  if closed.is_error() then return closed.unwrap_error() end if
  return ""
end fn

fn launch() -> text
  if arg_count() < 3 or arg_count() > 4 then return "Use the photon launcher." end if
  let issue = check_package(arg(1))
  if issue != "" then return issue end if
  let markup = read_text(arg(2))
  if markup.is_error() then return markup.unwrap_error() end if
  let mut input = ""
  if arg_count() == 4 then input = arg(3) end if
  let host = nil.std.ui::create_window("Photon", 1180, 780)
  if host.is_error() then return host.unwrap_error() end if
  let result = start(host.unwrap(), arg(0), markup.unwrap(), input)
  let closed = nil.std.ui::close_window(host.unwrap())
  if result != "" then return result end if
  if closed.is_error() then return closed.unwrap_error() end if
  return ""
end fn

fn main() -> i32
  let issue = launch()
  if issue == "" then return 0 end if
  write_error("Photon — " + issue + "\n")
  return 1
end fn
