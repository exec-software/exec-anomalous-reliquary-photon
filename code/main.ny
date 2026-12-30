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
import photon.document

import nil.std.text
import photon.workspaces
import photon.archive
import photon.surface
import photon.restart
import photon.recovery
import photon.profiles
import photon.profile_menu
import photon.bookmark_menu
import photon.download_menu

struct shell
  host: nil.std.ui::Window
  bar: local_view
  keys: array<Widget>
  actions: array<text>
  dialog: Option<Widget>
  dialog_action: text
  download_id: text
  export_data: text
  command: text
  origin: i32
  recovery: recovery_control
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

fn open_file(desk: session, path: text)
  let data = read_regular_bytes(path, session_limit as i64)
  if data.is_error() then
    desk.note = "Choose a readable Photon session up to 128 KiB."
    return
  end if
  let bytes = data.unwrap()
  for octet in bytes
    if octet as i32 == 0 then
      desk.note = "Choose a text session file."
      return
    end if
  end for
  let parsed = decode_session(from_bytes(bytes))
  if parsed.is_error() then
    desk.note = parsed.unwrap_error()
    return
  end if
  desk.preview = Option.Some(parsed.unwrap())
  desk.overlay = "restore"
  desk.focus = true
  invalidate(desk)
end fn

fn finish_dialog(ui: shell, desk: session, event: nil.std.ui::Event)
  if ui.dialog.is_none() or not event_for(event, ui.dialog.unwrap()) then return end if
  let action = ui.dialog_action
  let data = ui.export_data
  ui.dialog = Option.None
  ui.dialog_action = ""
  ui.export_data = ""
  desk.dirty = true
  if action == "download" then
    let serial = ui.download_id
    ui.download_id = ""
    if event.content != "" then save_download(desk, serial, event.content) end if
    return
  end if
  if event.content == "" then return end if
  if action == "document" and desk.local_files then
    let input = local_source(event.content)
    if input.is_error() then
      desk.note = input.unwrap_error()
    else
      let issue = open_document(desk, input.unwrap(), false, "", false)
      if issue != "" then desk.note = issue end if
    end if
    return
  end if
  if action == "load" then
    open_file(desk, event.content)
    return
  end if
  if recovery_path(event.content) or profile_path(event.content) then
    desk.note = "Choose a location outside Photon’s profile and recovery files."
    return
  end if
  let mut contents = data
  if action == "save" then
    let saved = snapshot(desk)
    if saved.is_error() then
      desk.note = saved.unwrap_error()
      return
    end if
    contents = saved.unwrap()
  else if action != "export" or desk.overlay != "export" or data == "" then
    return
  end if
  let written = write_bytes_atomic(event.content, to_bytes(contents), true)
  if written.is_error() then
    desk.note = "Could not save the session. Try a different location."
  else
    if action == "export" then
      desk.preview = Option.None
      desk.overlay = ""
      desk.focus = false
      invalidate(desk)
    end if
    desk.note = if action == "save" and has_documents(desk) then "Session saved. Previews reopen as Start pages."
      else "Session saved." end if
  end if
end fn

fn act(ui: shell, desk: session, command: text) -> text
  if ui.dialog.is_some() then return "" end if
  if command == "document" then
    if not desk.local_files or desk.overlay != "" then return "" end if
    desk.dirty = true
    desk.note = panel_limit_error(desk.layout)
    if desk.note != "" then return "" end if
    let dialog = choose_file(ui.host, "Open local HTML with scripts off", "")
    if dialog.is_error() then
      desk.note = "Could not open the file chooser."
    else
      ui.dialog = Option.Some(dialog.unwrap())
      ui.dialog_action = "document"
    end if
    return ""
  end if
  if starts_with(command, "panel-link ") or starts_with(command, "close-link ") then
    if ui.origin != 0 then return "" end if
    let serial = command.substr(11, command.len() - 11)
    if ui.bar.link_serial != serial then return "" end if
    return decide_link(desk, serial, starts_with(command, "panel-link "))
  end if
  if command == "recent" or command == "reopen" or desk.overlay == "recent" then
    return manage_recent(desk, command)
  end if
  if desk.overlay == "downloads" or command == "downloads" then
    if starts_with(command, "download-save ") then
      let serial = command.substr(14, command.len() - 14)
      let name = pending_name(desk, serial)
      if name == "" then return "" end if
      desk.note = ""
      desk.dirty = true
      let dialog = choose_save_file(ui.host, "Save download", name)
      if dialog.is_error() then
        desk.note = "Could not open the file chooser."
      else
        ui.dialog = Option.Some(dialog.unwrap())
        ui.dialog_action = "download"
        ui.download_id = serial
      end if
    else
      manage_downloads(desk, command)
    end if
    return ""
  end if
  if command == "bookmark" or command == "bookmarks" or bookmark_sheet(desk) then
    return manage_bookmarks(desk, command)
  end if
  if command == "profiles" or profile_sheet(desk) then
    return manage_profiles(ui.recovery, desk, command)
  end if
  if command == "recovery" or desk.overlay == "recovery" or desk.overlay == "resume" then
    return recovery_action(ui.recovery, desk, command)
  end if
  if starts_with(command, "write ") then
    if desk.overlay != "export" then return "" end if
    desk.dirty = true
    desk.note = ""
    let selected = selected_snapshot(desk, command.substr(6, command.len() - 6))
    if selected.is_error() then
      desk.note = selected.unwrap_error()
      return ""
    end if
    let dialog = choose_save_file(ui.host, "Save selected workspaces", "Workspaces.photon")
    if dialog.is_error() then
      desk.note = dialog.unwrap_error()
    else
      ui.dialog = Option.Some(dialog.unwrap())
      ui.dialog_action = "export"
      ui.export_data = selected.unwrap()
    end if
    return ""
  end if
  if command == "save" or command == "load" then
    if desk.preview.is_some() or desk.overlay == "confirm-close" then return "" end if
    desk.overlay = ""
    desk.note = ""
    desk.dirty = true
    invalidate(desk)
    let result = if command == "save" then
      choose_save_file(ui.host, "Save session with page addresses", "Session.photon")
    else
      choose_file(ui.host, "Open Photon session", "")
    end if
    if result.is_error() then
      desk.note = result.unwrap_error()
    else
      ui.dialog = Option.Some(result.unwrap())
      ui.dialog_action = command
    end if
    return ""
  end if
  # Keep GTK's shortcut target mounted while the focused website and its
  # caption are detached. A second shortcut can arrive during teardown.
  if command == "close" and desk.overlay == "" and front(desk.layout) != 0 then
    let focused = focus_widget(ui.bar.slot)
    if focused.is_error() then return focused.unwrap_error() end if
  end if
  return dispatch(desk, command)
end fn

# Only local controls post commands. Bind gestures to the surface and desk
# that presented them. A returning desk has a fresh epoch even if IDs match.
fn queue_command(ui: shell, desk: session, id: i32, packet: text)
  let tag = control_epoch(desk) + "|"
  if not starts_with(packet, tag) or ui.command != "" then return end if
  let message = packet.substr(tag.len(), packet.len() - tag.len())
  let at = index_of(message, "|") as i32
  if at < 1 then return end if
  let shown = Convert.try_to_i64(message.substr(0, at)).unwrap_or(-1)
  let command = message.substr(at + 1, message.len() - at - 1)
  if id == 0 then
    if starts_with(command, "activate ") or starts_with(command, "press ") then return end if
    if shown != front(desk.layout) and not starts_with(command, "desk") then return end if
  else
    let space = current_space(desk.layout)
    if shown != id or desk.overlay != "" or locate(desk.layout, id).is_none() then return end if
    if (command == "back" or command == "forward") and id != front(desk.layout) then return end if
    if space.stage != 0 and space.stage != id and space.pair != id then return end if
    if (starts_with(command, "preview ") or starts_with(command, "move ")) and
      not starts_with(command, "preview " + Convert.i32_to_text(id) + " ") and
      not starts_with(command, "move " + Convert.i32_to_text(id) + " ") then return end if
  end if
  ui.origin = id
  ui.command = command
end fn

fn poll_local(ui: shell, desk: session, view: local_view, id: i32, markup: text) -> text
  let result = poll_html(view.control)
  if result.is_error() then return result.unwrap_error() end if
  if result.unwrap().is_none() then return "" end if
  let event = result.unwrap().unwrap()
  if event.window.handle != view.control.surface.handle then return "Unexpected control identity" end if
  match event.kind
    nilwebview::EventKind.Ready ->
      let loaded = load_document(view.control, markup)
      if loaded.is_error() then return loaded.unwrap_error() end if
      let shown = show_html(view.control)
      if shown.is_error() then return shown.unwrap_error() end if
    nilwebview::EventKind.NavigationCompleted ->
      if view.ready then return "Unexpected control navigation" end if
      view.ready = true
      desk.dirty = true
      if id == 0 then
        let presented = nil.std.ui::show_window(ui.host)
        if presented.is_error() then return presented.unwrap_error() end if
      end if
    nilwebview::EventKind.PageMessage ->
      if view.ready then queue_command(ui, desk, id, decode_text(event.payload_json)) end if
    nilwebview::EventKind.ScriptCompleted ->
      if event.operation.is_none() or view.painting == 0 then return "Unexpected control update" end if
      let op = event.operation.unwrap()
      if op.id != view.painting or op.window.handle != view.control.surface.handle then
        return "Mismatched control update"
      end if
      if event.payload_json != "true" then return "The controls did not accept the session" end if
      view.painting = 0
      desk.dirty = true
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
  if is_dialog_result(event) then finish_dialog(ui, desk, event) end if
  if is_click(event) then
    if ui.bar.ready then observe(desk) end if
    let mut i = 0
    while i < ui.keys.len()
      if event_for(event, ui.keys[i]) then
        if ui.actions[i] == "panel-link" then
          # Only a completed toolbar paint can be reviewed. Drain pending
          # WebKit navigation before deciding, just as for a button press.
          if ui.bar.painting == 0 and ui.bar.link_serial != "" and ui.command == "" then
            ui.origin = 0
            ui.command = "panel-link " + ui.bar.link_serial
          end if
          return ""
        end if
        return act(ui, desk, ui.actions[i])
      end if
      i = i + 1
    end while
  end if
  return ""
end fn

fn run(ui: shell, desk: session, markup: text, options: launch_options) -> text
  let issue = arrange(desk, "new")
  if issue != "" then return issue end if
  let profile_issue = start_profiles(ui.recovery, desk, options)
  if profile_issue != "" then return profile_issue end if
  if options.document_path != "" or options.loopback_origin != "" then
    let mut contents = ""
    if options.document_path != "" then
      let source = local_source(options.document_path)
      if source.is_error() then return source.unwrap_error() end if
      contents = source.unwrap()
    end if
    desk.local_files = true
    let panel_issue = open_document(desk, contents, options.scripts, options.loopback_origin, true)
    if panel_issue != "" then return panel_issue end if
  end if
  if options.address != "" then
    let opened = dispatch(desk, "open " + options.address)
    if opened != "" then return opened end if
  end if
  while not desk.quit
    let host_issue = poll_host(ui, desk)
    if host_issue != "" or desk.quit then return host_issue end if
    if ui.bar.ready then observe(desk) end if
    let bar_issue = poll_local(ui, desk, ui.bar, 0, markup)
    if bar_issue != "" or desk.quit then return bar_issue end if
    for tab in desk.pages
      if ui.command == "" then
        let local_issue = poll_local(ui, desk, tab.face, tab.id, markup)
        if local_issue != "" then return local_issue end if
      end if
      let page_issue = poll_page(desk, tab)
      if page_issue != "" then return page_issue end if
    end for
    # Perform structure changes only after polling the current set.
    if ui.command != "" then
      let command = ui.command
      ui.command = ""
      if ui.origin != 0 and ui.origin != front(desk.layout) and
        (starts_with(command, "open ") or starts_with(command, "activate ") or starts_with(command, "press ")
          or command == "home" or command == "reload") then
        let picked = arrange(desk, "pick " + Convert.i32_to_text(ui.origin))
        if picked != "" then return picked end if
      end if
      let issue = act(ui, desk, command)
      if issue != "" or desk.quit then return issue end if
    end if
    poll_documents(desk)
    update_recovery(ui.recovery, desk)
    let render_issue = refresh(ui.bar, desk)
    if render_issue != "" then return render_issue end if
    sleep_ms(10)
  end while
  return ""
end fn

fn start(host: nil.std.ui::Window, provider: text, markup: text, options: launch_options) -> text
  let root = window_root(host)
  let keys: array<Widget> = []
  let titles = ["Open session…", "Save session…", "Save workspaces…", "Session recovery…", "Website profiles…", "Downloads", "Quit Photon",
    "New workspace", "Workspaces and panels", "Previous workspace", "Next workspace", "Close workspace…",
    "New panel", "Open suggested link in new panel", "Close panel", "Reopen closed panel", "Recently closed…", "Next panel", "Previous panel", "Focus address", "Reload", "Home",
    "Side by side", "Stage", "Return to desktop", "Tile panels", "Bookmark this page…", "Show bookmarks"]
  let shortcuts = ["Ctrl+O", "Ctrl+S", "Ctrl+Alt+S", "Ctrl+Alt+R", "Ctrl+Alt+P", "Ctrl+J", "Ctrl+Q", "Ctrl+N", "Ctrl+E", "Shift+Alt+Left", "Shift+Alt+Right", "Ctrl+Shift+W",
    "Ctrl+T", "Ctrl+Shift+O", "Ctrl+W", "Ctrl+Shift+T", "Ctrl+Shift+H", "Ctrl+F6", "Ctrl+Shift+F6", "Ctrl+L", "Ctrl+R", "Ctrl+H",
    "Ctrl+Shift+S", "Ctrl+Shift+F", "Escape", "Ctrl+Alt+G", "Ctrl+D", "Ctrl+B"]
  let actions = ["load", "save", "export", "recovery", "profiles", "downloads", "quit", "desk-new", "overview", "desk-left", "desk-right", "confirm-close",
    "new", "panel-link", "close", "reopen", "recent", "panel-next", "panel-prev", "focus", "reload", "home", "pair", "stage", "escape", "tile", "bookmark", "bookmarks"]
  let mut document_count = 0
  if options.document_path != "" or options.loopback_origin != "" then
    titles.push("Open local HTML…")
    shortcuts.push("Ctrl+Alt+O")
    actions.push("document")
    document_count = 1
  end if
  let mut i = 0
  while i < 10
    titles.push("Workspace " + Convert.i32_to_text(i + 1))
    shortcuts.push("Alt+" + Convert.i32_to_text((i + 1) % 10))
    actions.push("index " + Convert.i32_to_text(i))
    i = i + 1
  end while
  let menus = ["Session", "Workspace", "Panel", "Bookmarks"]
  let counts = [7, 5, 14, 2]
  if document_count == 1 then
    menus.push("Document")
    counts.push(1)
  end if
  menus.push("Go to")
  counts.push(10)
  i = 0
  let mut group = 0
  for label in menus
    let menu = create_menu(host, label)
    if menu.is_error() then return menu.unwrap_error() end if
    let end_index = i + counts[group]
    while i < end_index
      let item = create_menu_item(menu.unwrap(), titles[i], shortcuts[i])
      if item.is_error() then return item.unwrap_error() end if
      keys.push(item.unwrap())
      i = i + 1
    end while
    group = group + 1
  end for
  let area = create_free_area(root)
  if area.is_error() then return area.unwrap_error() end if
  let board = area.unwrap()
  let wide = set_expansion(board, true, true)
  if wide.is_error() then return wide.unwrap_error() end if
  let mounted = new_local(provider, board)
  if mounted.is_error() then return mounted.unwrap_error() end if
  let bar = mounted.unwrap()
  let initial = place_widget(board, bar.slot, 0, 0, 1180, 753)
  if initial.is_error() then return initial.unwrap_error() end if
  let ui = shell {
    host: host, bar: bar, keys: keys, actions: actions,
    dialog: Option.None, dialog_action: "", download_id: "", export_data: "", command: "", origin: 0, recovery: new_recovery_control()
  }
  let desk = new_session(provider, board, options.confirm)
  let issue = run(ui, desk, markup, options)
  let recovery_issue = finish_recovery(ui.recovery, desk, issue == "" and desk.quit)
  let tabs_issue = close_tabs(desk)
  let closed = close_html(ui.bar.control)
  if issue != "" then return issue end if
  if recovery_issue != "" then return recovery_issue end if
  if tabs_issue != "" then return tabs_issue end if
  if closed.is_error() then return closed.unwrap_error() end if
  return ""
end fn

fn launch() -> text
  if arg_count() < 3 then return "Use the photon launcher." end if
  let options = read_options(3)
  if options.is_error() then return options.unwrap_error() end if
  if options.unwrap().document_path != "" or options.unwrap().loopback_origin != "" then
    writeln("hello")
    flush()
    if read_line_option().unwrap_or("") != "READY" then return "The local document channel is unavailable." end if
  end if
  let issue = check_package(arg(1))
  if issue != "" then return issue end if
  let markup = read_text(arg(2))
  if markup.is_error() then return markup.unwrap_error() end if
  let host = nil.std.ui::create_window("Photon", 1180, 780)
  if host.is_error() then return host.unwrap_error() end if
  let result = start(host.unwrap(), arg(0), markup.unwrap(), options.unwrap())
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
