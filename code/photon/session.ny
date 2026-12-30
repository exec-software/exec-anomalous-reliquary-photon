# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.session

import nil.std.core
import photon.document
import nil.std.text
import nil.std.nildata
import nil.std.ui
import nilwebview
import nilwebview.browser
import nilwebview.download
import nilwebview.links
import photon.links
import photon.downloads
import anomalous.desk
import anomalous.html
import anomalous.html.profile
import photon.address
import photon.history
import photon.workspaces
import photon.archive
import photon.composition
import photon.profiles
import photon.bookmarks
import photon.closed

# The chrome has its own HTML control and queue. Only its messages reach
# dispatch. Page events can suggest a URL, never a browser action.
pub struct page
  id: i32
  frame: Widget
  stack: Widget
  face: local_view
  slot: Widget
  view: Option<html_control>
  local_doc: Option<panel_document>
  confirm: bool
  log: history_state
  # Keep the last committed document separate from a typed URL. WebKit can
  # return to the previous URI when a provisional navigation fails.
  uri: text
  target: text
  queued: text
  engine: bool
  accepts_files: bool
  accepts_links: bool
  link: link_offer
  # -1 shows Home before the first web entry, +1 after pressing Home.
  home: i32
  loading: bool
  committed: bool
  busy: bool
  problem: text
  request: text
  warning: text
end struct

pub struct local_view
  slot: Widget
  control: html_control
  ready: bool
  painting: i64
  link_serial: text
  last: text
end struct

pub fn new_local(provider: text, area: Widget) -> Result<local_view, text>
  let created = create_column(area)
  if created.is_error() then return Result.Error(created.unwrap_error()) end if
  let slot = created.unwrap()
  let mounted = mount_html(provider, slot)
  if mounted.is_error() then return Result.Error(mounted.unwrap_error()) end if
  return Result.Ok(local_view {
    slot: slot, control: mounted.unwrap(), ready: false, painting: 0, link_serial: "", last: ""
  })
end fn

# This belongs to the running window. An imported session can replace
# every panel but cannot select or change the window's website profile.
pub struct website_identity
  name: text
  directory: text
  names: array<text>
  startup: bool
  choosing: bool
  active: Option<profile_lease>
  editing: Option<profile_lease>
  visited: bool
end struct

# Only the running window owns bookmarks. Neither the collection nor the
# address currently under review belongs to an imported or saved layout.
pub struct bookmark_control
  items: array<bookmark>
  problem: text
  picked: Option<bookmark>
  from_list: bool
end struct

pub struct session
  provider: text
  local_files: bool
  document_serial: i64
  confirm: bool
  identity: website_identity
  marks: bookmark_control
  downloads: download_list
  recent: closed_list
  link_counter: i64
  root: Widget
  pages: array<page>
  layout: desktop
  light: bool
  dirty: bool
  focus: bool
  focus_panel: bool
  quit: bool
  overlay: text
  note: text
  recovery_mode: text
  recovery_issue: text
  preview: Option<saved_session>
  width: i32
  height: i32
  epoch: i64
  order: text
  observed: i32
  drag: Option<pane>
  dragging_tab: bool
  reset: i64
  restored: i64
end struct

pub fn new_session(provider: text, root: Widget, confirm: bool) -> session
  return session {
    provider: provider, local_files: false, document_serial: 0, confirm: confirm, root: root, pages: [], layout: new_desktop(),
    identity: website_identity {
      name: "", directory: "", names: [], startup: false, choosing: false, active: Option.None, editing: Option.None, visited: false
    },
    downloads: new_downloads(), recent: new_closed(), link_counter: 0,
    marks: bookmark_control { items: [], problem: "", picked: Option.None, from_list: false },
    light: false, dirty: true, focus: false, focus_panel: false, quit: false, overlay: "", note: "",
    recovery_mode: "off", recovery_issue: "",
    preview: Option.None, width: 1180, height: 753, epoch: 1, order: "", observed: 0,
    drag: Option.None, dragging_tab: false, reset: 0, restored: 0
  }
end fn

pub fn find_page(desk: session, id: i32) -> Option<page>
  for tab in desk.pages
    if tab.id == id then return Option.Some(tab) end if
  end for
  return Option.None
end fn

fn clean_panel(desk: session, id: i32, frame: Widget, stack: Widget, face: local_view, slot: Widget) -> page
  return page {
    id: id, frame: frame, stack: stack, face: face, slot: slot,
    view: Option.None, local_doc: Option.None, log: new_history(), confirm: desk.confirm, uri: "", target: "",
    queued: "", engine: false, accepts_files: false, accepts_links: false, link: no_link(), home: 0, loading: false, committed: false,
    busy: false, problem: "", request: "", warning: ""
  }
end fn

fn prepare_panel(desk: session, id: i32, frame: Widget) -> text
  # Move the frame and website together. Only the frame can issue commands.
  let created = create_free_area(frame)
  if created.is_error() then return created.unwrap_error() end if
  let stack = created.unwrap()
  let expanded = set_expansion(stack, true, true)
  if expanded.is_error() then return expanded.unwrap_error() end if
  let local = new_local(desk.provider, stack)
  if local.is_error() then return local.unwrap_error() end if
  let content = create_column(stack)
  if content.is_error() then
    let closed = close_html(local.unwrap().control)
    return content.unwrap_error()
  end if
  desk.pages.push(clean_panel(desk, id, frame, stack, local.unwrap(), content.unwrap()))
  return ""
end fn

fn mount_panel(desk: session, id: i32) -> text
  let wrapper = create_column(desk.root)
  if wrapper.is_error() then return wrapper.unwrap_error() end if
  let issue = prepare_panel(desk, id, wrapper.unwrap())
  if issue != "" then
    let removed = destroy_widget(wrapper.unwrap())
  end if
  return issue
end fn

# Polling the other views can also dispatch WebKit callbacks. A completed
# file may be waiting in this queue when a panel close command arrives.
fn drain_files(desk: session, tab: page) -> text
  if not tab.accepts_files then return "" end if
  let surface = tab.view.unwrap().surface
  while true
    let packet = poll_download(surface)
    if packet.is_error() then return "Could not check this panel’s downloads." end if
    if packet.unwrap() == "" then return "" end if
    desk.dirty = true
    if not receive_download(desk.downloads, surface.handle, packet.unwrap()) then
      return "This panel returned an invalid download."
    end if
  end while
  return ""
end fn

fn forget_document(desk: session, tab: page)
  if tab.local_doc.is_some() then
    discard_document(tab.local_doc.unwrap(), desk.local_files)
    tab.local_doc = Option.None
    tab.busy = false
  end if
end fn

fn release(desk: session, tab: page) -> text
  forget_document(desk, tab)
  if tab.accepts_files then
    let drained = drain_files(desk, tab)
    retire_downloads(desk.downloads, tab.view.unwrap().surface.handle)
  end if
  tab.busy = false
  tab.engine = false
  tab.accepts_files = false
  tab.accepts_links = false
  tab.link = no_link()
  tab.queued = ""
  tab.loading = false
  if tab.view.is_some() then
    let closed = close_html(tab.view.unwrap())
    if closed.is_error() then return closed.unwrap_error() end if
    tab.view = Option.None
  end if
  return ""
end fn

fn discard(desk: session, tab: page) -> text
  let issue = release(desk, tab)
  let closed = close_html(tab.face.control)
  let removed = destroy_widget(tab.frame)
  if issue != "" then return issue end if
  if closed.is_error() then return closed.unwrap_error() end if
  if removed.is_error() then return removed.unwrap_error() end if
  return ""
end fn

pub fn close_tabs(desk: session) -> text
  let mut issue = ""
  for tab in desk.pages
    let result = discard(desk, tab)
    if result != "" then issue = result end if
  end for
  desk.pages = []
  return issue
end fn

fn exists_in_layout(d: desktop, id: i32) -> bool
  for space in d.spaces
    for item in space.panels
      if item.id == id then return true end if
    end for
  end for
  return false
end fn

fn prune(desk: session) -> text
  let keep: array<page> = []
  for tab in desk.pages
    if exists_in_layout(desk.layout, tab.id) then
      keep.push(tab)
    else
      let issue = discard(desk, tab)
      if issue != "" then return issue end if
    end if
  end for
  desk.pages = keep
  return ""
end fn

# A saved session can reuse strip generations. Check both the session
# epoch and Dimension's strip generation before accepting a gesture.
pub fn control_epoch(desk: session) -> text
  return Convert.i64_to_text(desk.epoch) + "." + Convert.i64_to_text(desk.layout.strip.generation)
end fn

pub fn invalidate(desk: session)
  desk.epoch = desk.epoch + 1
  desk.drag = Option.None
  desk.dragging_tab = false
  desk.focus_panel = false
  desk.dirty = true
end fn

# Use the same committed document for a bookmark and for a closed panel.
# Never use a draft, a proposed navigation, a failed visit or an attachment.
pub fn committed_url(tab: page) -> text
  if not visible_page(tab) or tab.queued != "" or tab.target != ""
    or (not tab.confirm and not tab.committed) then return "" end if
  return address_of(tab)
end fn

# A drop replaces the panel array. Inspect the detached old stack only
# after the layout accepted the command, while the page is still mounted.
fn session_layout(desk: session, command: text) -> text
  let d = desk.layout
  if starts_with(command, "drop ") or (starts_with(command, "map ") and ends_with(command, " drop")) then
    for space in d.spaces
      if (starts_with(command, "drop ") and space.id == d.strip.active)
        or starts_with(command, "map " + space.id + " ") then
        let previous = space.panels
        let issue = apply_layout(d, command)
        if issue != "" then return issue end if
        for item in previous
          if not exists_in_layout(d, item.id) then
            let tab = find_page(desk, item.id)
            if tab.is_some() then remember_panel(desk.recent, space.id, item, committed_url(tab.unwrap())) end if
            break
          end if
        end for
        return ""
      end if
    end for
  end if
  return apply_layout(d, command)
end fn

pub fn arrange(desk: session, command: text) -> text
  desk.dirty = true
  if command == "new" then
    let problem = panel_limit_error(desk.layout)
    if problem != "" then
      desk.note = problem
      return ""
    end if
    # Reserve the view before publishing the panel ID or changing Stage.
    if mount_panel(desk, desk.layout.next_panel + 1) != "" then
      desk.note = "Cannot open another panel. Close a panel and try again."
      return ""
    end if
  end if
  let before = desk.layout.strip.active
  let problem = session_layout(desk, command)
  if problem != "" then
    desk.note = problem
    return ""
  end if
  if command == "desk-close" then forget_workspace(desk.recent, before) end if
  if desk.layout.strip.active != before or command == "desk-close" then
    desk.focus = false
    desk.observed = 0
  end if
  if not starts_with(command, "pick ") then invalidate(desk) end if
  if command == "desk-new" and desk.pages.len() < panel_limit then return arrange(desk, "new") end if
  if command == "new" or command == "desk-new" then desk.focus = true end if
  if command == "desk-close" or starts_with(command, "drop ") then return prune(desk) end if
  return ""
end fn

# The layout here is live. Callers that retain it must detach it first.
pub fn live_session(desk: session) -> saved_session
  let pages: array<saved_page> = []
  for tab in desk.pages
    pages.push(saved_page { id: tab.id, url: address_of(tab) })
  end for
  return saved_session { layout: desk.layout, pages: pages, light: desk.light }
end fn

pub fn snapshot(desk: session) -> Result<text, text>
  return encode_session(live_session(desk))
end fn

# Detach the review while WebKit keeps polling. Validate only the selected
# file so an unsupported address on another desk cannot block saving.
fn review_workspaces(desk: session) -> text
  let mut all = ""
  for space in desk.layout.spaces
    all = all + "1"
  end for
  let frozen = select_workspaces(live_session(desk), all)
  if frozen.is_error() then
    desk.note = frozen.unwrap_error()
    return ""
  end if
  desk.preview = Option.Some(frozen.unwrap())
  desk.overlay = "export"
  desk.focus = true
  invalidate(desk)
  return ""
end fn

pub fn selected_snapshot(desk: session, selection: text) -> Result<text, text>
  if desk.overlay != "export" or desk.preview.is_none() then
    return Result.Error("Choose workspaces to save first.")
  end if
  let result = select_workspaces(desk.preview.unwrap(), selection)
  if result.is_error() then return Result.Error(result.unwrap_error()) end if
  return encode_session(result.unwrap())
end fn

pub fn restore(desk: session) -> text
  if desk.preview.is_none() then return "" end if
  let saved = desk.preview.unwrap()
  # Reserve extra frames while the entire old session is still usable.
  # Recycle only application-owned frames. Each site gets a fresh WebView.
  let next = new_session(desk.provider, desk.root, desk.confirm)
  if not reserve_frames(desk, next, saved.pages, desk.pages.len()) then return "" end if
  let mut i = 0
  for tab in desk.pages
    if i < saved.pages.len() then
      let issue = release(desk, tab)
      if issue != "" then return issue end if
      next.pages.push(clean_panel(desk, saved.pages[i].id, tab.frame, tab.stack, tab.face, tab.slot))
    else
      let issue = discard(desk, tab)
      if issue != "" then return issue end if
    end if
    i = i + 1
  end for
  desk.pages = next.pages
  desk.layout = saved.layout
  clear_closed(desk.recent)
  invalidate(desk)
  desk.reset = desk.epoch
  desk.restored = desk.epoch
  desk.light = saved.light
  return present_session(desk, saved.pages)
end fn

fn reserve_frames(desk: session, next: session, pages: array<saved_page>, offset: i32) -> bool
  let mut i = offset
  while i < pages.len()
    if mount_panel(next, pages[i].id) != "" then
      let cleaned = close_tabs(next)
      desk.note = "Could not open the session. Your workspaces are unchanged."
      desk.preview = Option.None
      desk.overlay = ""
      invalidate(desk)
      return false
    end if
    i = i + 1
  end while
  return true
end fn

fn add_workspaces(desk: session, selection: text) -> text
  if desk.preview.is_none() then return "" end if
  let plan = photon.composition::combine(desk.layout, desk.preview.unwrap(), selection)
  if plan.is_error() then
    desk.note = plan.unwrap_error()
    return ""
  end if
  let imported = plan.unwrap()
  let next = new_session(desk.provider, desk.root, desk.confirm)
  if not reserve_frames(desk, next, imported.pages, 0) then return "" end if
  # Publish only after all frames exist. Retain site views, history, drafts
  # and the running theme. Only newly bound addresses get a first visit.
  for tab in next.pages
    desk.pages.push(tab)
  end for
  desk.layout = imported.layout
  invalidate(desk)
  desk.reset = desk.epoch
  return present_session(desk, imported.pages)
end fn

fn present_session(desk: session, pages: array<saved_page>) -> text
  desk.overlay = ""
  desk.preview = Option.None
  desk.observed = 0
  desk.order = ""
  desk.focus = false
  desk.dirty = true
  for item in pages
    if item.url != "" then
      let opened = navigate_to(desk, find_page(desk, item.id).unwrap(), item.url)
      if opened != "" then return opened end if
    end if
  end for
  return ""
end fn

fn failed(desk: session, tab: page, message: text) -> text
  tab.problem = message
  return release(desk, tab)
end fn

pub fn address_of(tab: page) -> text
  if tab.confirm then return current(tab.log) end if
  if tab.home != 0 then return "" end if
  if tab.queued != "" then return tab.queued end if
  if tab.target != "" then return tab.target end if
  return tab.uri
end fn

pub fn has_back(tab: page) -> bool
  if tab.local_doc.is_some() then return tab.local_doc.unwrap().back end if
  if tab.confirm then return can_back(tab.log) end if
  return tab.home == 1 or (tab.home == 0 and address_of(tab) != "")
end fn

pub fn has_forward(tab: page) -> bool
  if tab.local_doc.is_some() then return tab.local_doc.unwrap().forward end if
  if tab.confirm then return can_forward(tab.log) end if
  if tab.home != 0 then return tab.home == -1 end if
  if not tab.engine then return false end if
  return browser_can_forward(tab.view.unwrap().surface).unwrap_or(false)
end fn

fn start_load(desk: session, tab: page) -> text
  let result = load_web(tab.view.unwrap(), address_of(tab))
  if result.is_error() then return failed(desk, tab, result.unwrap_error()) end if
  return ""
end fn

# A history entry represents a user action, including an attempted load.
# A failed entry displays a local explanation and can be retried or left.
fn display(desk: session, tab: page) -> text
  tab.problem = ""
  tab.request = ""
  tab.warning = ""
  if address_of(tab) == "" or tab.busy then
    let issue = release(desk, tab)
    if issue != "" then return issue end if
  end if
  if address_of(tab) == "" then
    desk.focus = true
    return ""
  end if
  tab.busy = true
  tab.committed = false
  if tab.view.is_none() then
    desk.identity.visited = true
    let mounted = if desk.identity.directory == "" then mount_html(desk.provider, tab.slot)
      else mount_profile_html(desk.provider, tab.slot, desk.identity.directory + "/site") end if
    if mounted.is_error() then return failed(desk, tab, mounted.unwrap_error()) end if
    tab.view = Option.Some(mounted.unwrap())
    return ""
  end if
  return start_load(desk, tab)
end fn

fn navigate_to(desk: session, tab: page, address: text) -> text
  forget_document(desk, tab)
  tab.link = no_link()
  if tab.confirm then
    let added = visit(tab.log, address)
  else
    tab.home = 0
    if address == "" then
      tab.uri = ""
    else if tab.engine and (tab.loading or tab.view.unwrap().pending != 0) then
      # The page may be visible before its subresources finish. Keep the
      # engine and its history, then issue the latest address when idle.
      tab.queued = address
      let stopped = browser_stop(tab.view.unwrap().surface)
      if stopped.is_error() then
        tab.queued = ""
        tab.warning = stopped.unwrap_error()
      end if
      return ""
    end if
    tab.target = address
  end if
  return display(desk, tab)
end fn

pub fn visible_page(tab: page) -> bool
  return not tab.busy and tab.problem == "" and address_of(tab) != "" and tab.view.is_some()
end fn

# Reopening a page and following a reviewed link both require a new frame
# and website. Publish neither the panel nor the decision until both exist.
fn visit_in_panel(desk: session, address: text, previous: Option<closed_panel>) -> text
  let d = desk.layout
  let problem = panel_limit_error(d)
  if problem != "" then
    desk.note = problem
    return ""
  end if
  let mut strip = d.strip
  if previous.is_some() then
    let target = select_desk(d.strip, previous.unwrap().workspace_id)
    if target.is_error() then
      desk.note = target.unwrap_error()
      return ""
    end if
    strip = target.unwrap()
  end if
  let id = d.next_panel + 1
  if mount_panel(desk, id) != "" then
    desk.note = "Cannot open another panel. Close a panel and try again."
    return ""
  end if
  let tab = find_page(desk, id).unwrap()
  let issue = navigate_to(desk, tab, address)
  if issue != "" or tab.view.is_none() then
    desk.note = "Could not start the page. Try again."
    return prune(desk)
  end if
  if previous.is_some() then
    let item = previous.unwrap()
    d.strip = strip
    let space = current_space(d)
    d.next_panel = id
    space.panels.push(pane { id: id, x: item.x, y: item.y, w: item.w, h: item.h, folded: false })
    space.stage = 0
    space.pair = 0
    forget_panel(desk.recent, item.serial)
  else
    let added = apply_layout(d, "new")
    if added != "" then
      desk.note = added
      return prune(desk)
    end if
  end if
  desk.overlay = ""
  desk.observed = 0
  desk.focus = true
  invalidate(desk)
  return ""
end fn

fn reopen_panel(desk: session, item: closed_panel) -> text
  return visit_in_panel(desk, item.url, Option.Some(item))
end fn

pub fn current_link(tab: page) -> text
  if tab.link.serial == "" or not tab.accepts_links or tab.view.is_none() then return "" end if
  if not matches_link(tab.link, tab.link.serial, tab.view.unwrap().surface.handle, committed_url(tab)) then return "" end if
  return tab.link.serial
end fn

# Website messages are never panel commands. Accept a serial only from the
# toolbar or its registered shortcut, after draining the source view.
pub fn decide_link(desk: session, serial: text, accept: bool) -> text
  if desk.overlay != "" or serial == "" or desk.quit then return "" end if
  let source = find_page(desk, front(desk.layout))
  if source.is_none() then return "" end if
  let tab = source.unwrap()
  # Polling any later panel can dispatch GTK work for the source.
  # Recheck it last so a queued document change retires this decision.
  let latest = poll_page(desk, tab)
  if latest != "" then return latest end if
  if current_link(tab) != serial then return "" end if
  desk.dirty = true
  desk.note = ""
  if accept then
    let before = desk.layout.next_panel
    let issue = visit_in_panel(desk, tab.link.destination, Option.None)
    if issue != "" or desk.layout.next_panel == before then return issue end if
  end if
  tab.link = no_link()
  return ""
end fn

pub fn manage_recent(desk: session, command: text) -> text
  if desk.overlay == "" and command == "reopen" then
    if desk.recent.items.len() == 0 then
      desk.note = "No recently closed panels in this window."
      desk.dirty = true
      return ""
    end if
    desk.note = ""
    desk.dirty = true
    return reopen_panel(desk, desk.recent.items[0])
  end if
  if command == "recent" and (desk.overlay == "" or desk.overlay == "overview") then
    desk.overlay = "recent"
    desk.note = ""
    desk.focus = true
    invalidate(desk)
    return ""
  end if
  if desk.overlay != "recent" then return "" end if
  if command == "quit" then desk.quit = true end if
  if command == "escape" or command == "cancel" or command == "recent" then
    desk.overlay = ""
    desk.focus = false
  else if command == "clear-closed" then
    clear_closed(desk.recent)
  else if starts_with(command, "reopen ") or starts_with(command, "forget ") then
    let found = find_closed(desk.recent, command.substr(7, command.len() - 7))
    if found.is_none() then return "" end if
    if starts_with(command, "reopen ") then
      desk.note = ""
      desk.dirty = true
      return reopen_panel(desk, found.unwrap())
    end if
    forget_panel(desk.recent, found.unwrap().serial)
  else
    return ""
  end if
  desk.note = ""
  invalidate(desk)
  return ""
end fn

# Render identities are separate from panel IDs. A restore may reuse a
# panel number, but cannot inherit a late reply or local file access.
fn attach_document(desk: session, tab: page, source: text, scripts: bool, origin: text)
  if desk.document_serial == 9223372036854775807 then
    desk.note = "No document IDs remain. Open a new window."
    return
  end if
  # A rolled-up panel receives no size request. Reveal it on a network
  # visit so the broker sees the new serial before the next history action.
  if origin != "" and tab.local_doc.is_some() then
    let picked = apply_layout(desk.layout, "pick " + Convert.i32_to_text(tab.id))
  end if
  desk.document_serial = desk.document_serial + 1
  let next = new_document(source, scripts, desk.document_serial, origin)
  if tab.local_doc.is_some() then
    let prior = tab.local_doc.unwrap()
    next.back = prior.back
    next.forward = prior.forward
    stop_document(prior)
  end if
  tab.local_doc = Option.Some(next)
  tab.warning = ""
  tab.busy = true
  desk.focus = false
  invalidate(desk)
end fn

pub fn open_document(desk: session, source: text, scripts: bool, origin: text, first: bool) -> text
  if not desk.local_files or desk.overlay != "" then return "" end if
  if not first then
    let before = desk.layout.next_panel
    let issue = arrange(desk, "new")
    if issue != "" or before == desk.layout.next_panel then return issue end if
  end if
  let chosen = find_page(desk, front(desk.layout))
  if chosen.is_none() then return "The document panel is missing." end if
  let tab = chosen.unwrap()
  if tab.view.is_some() or tab.local_doc.is_some() or address_of(tab) != "" then
    return "Expected a fresh document panel."
  end if
  attach_document(desk, tab, source, scripts, origin)
  return ""
end fn

pub fn has_documents(desk: session) -> bool
  for tab in desk.pages
    if tab.local_doc.is_some() then return true end if
  end for
  return false
end fn

pub fn panel_response(desk: session, line: text)
  let split_at = index_of(line, " ") as i32
  if split_at < 1 or split_at > 19 then return end if
  let serial = line.substr(0, split_at)
  let rest = line.substr(split_at + 1, line.len() - split_at - 1)
  let at = index_of(rest, " ") as i32
  if at < 1 or at > 4 then return end if
  let width = Convert.try_to_i64(rest.substr(0, at)).unwrap_or(-1)
  if width < 160 or width > 2048 then return end if
  for tab in desk.pages
    if tab.local_doc.is_some() and tab.local_doc.unwrap().serial == serial then
      let doc = tab.local_doc.unwrap()
      if accept_frame(doc, serial, width as i32, rest.substr(at + 1, rest.len() - at - 1)) then
        if doc.status == "failed" then stop_document(doc) end if
        tab.busy = false
        desk.dirty = true
      end if
      return
    end if
  end for
end fn

pub fn poll_documents(desk: session)
  if not desk.local_files or not has_documents(desk) then return end if
  # Each poll reads at most one completed response. The broker never waits
  # for a worker to finish a layout before replying to this command.
  let reply = poll_document_channel()
  if reply.is_some() then
    if reply.unwrap() != "-" then panel_response(desk, reply.unwrap()) end if
    return
  end if
  desk.local_files = false
  desk.note = "The local engine stopped. Open a new window to restart it."
  desk.dirty = true
  for tab in desk.pages
    if tab.local_doc.is_some() then
      tab.local_doc.unwrap().width = 0
      stop_document(tab.local_doc.unwrap())
      tab.busy = false
    end if
  end for
end fn

pub fn dispatch(desk: session, command: text) -> text
  if desk.quit or command == "" then return "" end if
  desk.dirty = true
  desk.note = ""
  if command == "quit" then
    desk.quit = true
    return ""
  end if
  if desk.overlay == "export" and command != "cancel" and command != "escape" then return "" end if
  if starts_with(command, "preview ") then
    let pending = preview_move(desk.layout, command)
    if pending.is_some() then desk.drag = pending end if
    return ""
  end if
  if command == "undo-drag" then
    desk.drag = Option.None
    return ""
  end if
  if command == "cancel" or command == "escape" then
    let dragging = desk.drag.is_some() or desk.dragging_tab
    invalidate(desk)
    desk.reset = desk.epoch
    if dragging then return "" end if
    if desk.overlay != "" then
      desk.focus = false
      desk.overlay = ""
      desk.preview = Option.None
      return ""
    end if
    let previous = find_page(desk, front(desk.layout))
    if previous.is_some() and previous.unwrap().link.serial != "" then
      previous.unwrap().link = no_link()
      return ""
    end if
    if current_space(desk.layout).stage != 0 then return arrange(desk, "free") end if
    if previous.is_some() then
      let old = previous.unwrap()
      old.warning = ""
      old.request = ""
    end if
    return ""
  end if
  if desk.overlay == "restore" then
    if starts_with(command, "add ") then return add_workspaces(desk, command.substr(4, command.len() - 4)) end if
    if command == "replace" then
      desk.overlay = "replace"
      desk.focus = true
      invalidate(desk)
    end if
    return ""
  end if
  if desk.overlay == "replace" then
    if command == "accept" then return restore(desk) end if
    if command == "review" then
      desk.overlay = "restore"
      desk.focus = true
      invalidate(desk)
    end if
    return ""
  end if
  # A global panel shortcut must never close or navigate a hidden page.
  if desk.overlay == "confirm-close" and command != "desk-close" then return "" end if
  if command == "desk-close" and desk.overlay != "confirm-close" then return "" end if
  if command == "export" then return review_workspaces(desk) end if
  # The tab strip stays live in the overview. A cancelled drag consumes
  # Escape without dismissing the overview or changing Stage.
  if command == "desk-drag" or command == "desk-cancel" then
    desk.dragging_tab = command == "desk-drag"
    return ""
  end if
  if starts_with(command, "desk-move ") then
    desk.dragging_tab = false
    return arrange(desk, command)
  end if
  if command == "panel-next" or command == "panel-prev" then
    if desk.overlay != "" or current_space(desk.layout).panels.len() < 2 then return "" end if
    let issue = arrange(desk, command)
    desk.focus = false
    desk.focus_panel = true
    return issue
  end if
  if desk.overlay == "overview" and (command == "close" or command == "reload" or command == "home"
    or command == "back" or command == "forward") then
    return ""
  end if
  if starts_with(command, "map ") then
    if desk.overlay != "overview" then return "" end if
    let issue = session_layout(desk, command)
    if issue != "" then
      desk.note = issue
      return ""
    end if
    desk.observed = 0
    invalidate(desk)
    if ends_with(command, " jump") then
      desk.overlay = ""
      desk.focus = false
    end if
    if ends_with(command, " drop") then return prune(desk) end if
    return ""
  end if
  if command == "overview" or command == "confirm-close" then
    if desk.overlay == command then desk.overlay = "" else desk.overlay = command end if
    desk.focus = desk.overlay != ""
    invalidate(desk)
    return ""
  end if
  if command == "theme" then
    desk.light = not desk.light
    return ""
  end if
  if desk.overlay != "" then
    desk.overlay = ""
    invalidate(desk)
  end if
  let d = desk.layout
  let selected = front(d)
  if command == "focus" then
    desk.focus = true
    return ""
  end if
  if starts_with(command, "index ") then
    let index = Convert.try_to_i64(command.substr(6, command.len() - 6)).unwrap_or(-1)
    if index >= 0 and index < d.spaces.len() then
      return arrange(desk, "desk " + d.spaces[index].id)
    end if
    return ""
  end if
  if command == "close" or command == "stage" then
    if selected == 0 then return "" end if
    if command == "close" then return arrange(desk, "drop " + Convert.i32_to_text(selected)) end if
    return arrange(desk, "stage " + Convert.i32_to_text(selected))
  end if
  if command == "new" or command == "free" or command == "tile" or command == "pair"
    or starts_with(command, "desk") or starts_with(command, "rename ")
    or starts_with(command, "move ") or starts_with(command, "drop ")
    or starts_with(command, "pick ") or starts_with(command, "send ")
    or starts_with(command, "fold ") or starts_with(command, "stage ") then
    return arrange(desk, command)
  end if
  if selected == 0 and starts_with(command, "open ") then
    let added = arrange(desk, "new")
    if added != "" then return added end if
    desk.focus = false
  end if
  let active = find_page(desk, front(d))
  if active.is_none() then return "" end if
  let tab = active.unwrap()
  if tab.local_doc.is_some() then
    let doc = tab.local_doc.unwrap()
    if command == "reload" then
      if desk.local_files then attach_document(desk, tab, doc.source, doc.scripts, doc.origin)
      else desk.note = "Open a new window to restart the local engine." end if
      return ""
    else if command == "stop" then
      stop_document(doc)
      tab.busy = false
      return ""
    else if starts_with(command, "press ") then
      if desk.local_files then press_button(doc, command) end if
      return ""
    else if command == "back" or command == "forward" or starts_with(command, "activate ") then
      if desk.local_files and desk.document_serial < 9223372036854775807 and travel_document(doc, command) then
        attach_document(desk, tab, "", false, doc.origin)
      end if
      return ""
    end if
  end if
  if not tab.confirm then
    if command == "back" or command == "forward" or command == "home" or command == "reload" or command == "stop" then
      return engine_action(desk, tab, command)
    end if
  end if
  if command == "home" then
    return navigate_to(desk, tab, "")
  else if command == "back" then
    if move_back(tab.log) then return display(desk, tab) end if
  else if command == "forward" then
    if move_forward(tab.log) then return display(desk, tab) end if
  else if command == "reload" then
    return display(desk, tab)
  else if command == "stop" and tab.busy then
    return failed(desk, tab, "Loading stopped.")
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
      tab.link = no_link()
    else
      let chosen = apply_layout(d, "pick " + Convert.i32_to_text(tab.id))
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

fn pump_content(desk: session, tab: page) -> text
  if tab.view.is_none() then return "" end if
  let view = tab.view.unwrap()
  let result = poll_html(view)
  if result.is_error() then
    desk.dirty = true
    return failed(desk, tab, result.unwrap_error())
  end if
  let notice = result.unwrap()
  if notice.is_none() then return "" end if
  let event = notice.unwrap()
  if event.window.handle != view.surface.handle then return "Unexpected page identity" end if
  match event.kind
    nilwebview::EventKind.Ready ->
      desk.dirty = true
      if not tab.confirm then
        let enabled = enable_browser(view.surface)
        if enabled.is_error() then return failed(desk, tab, enabled.unwrap_error()) end if
        tab.engine = true
        tab.accepts_links = enable_links(view.surface).is_ok()
        tab.accepts_files = enable_downloads(view.surface).is_ok()
        desk.downloads.unavailable = not tab.accepts_files
        if not tab.accepts_files then tab.warning = "Downloads are unavailable on this WebView." end if
      end if
      let shown = show_html(view)
      if shown.is_error() then return failed(desk, tab, shown.unwrap_error()) end if
      return start_load(desk, tab)
    nilwebview::EventKind.NavigationCompleted ->
      if tab.engine and tab.target != "" then
        tab.uri = browser_uri(view.surface).unwrap_or(tab.target)
        tab.target = ""
      end if
      tab.busy = false
    nilwebview::EventKind.NavigationRequested ->
      if tab.confirm and tab.request == "" then
        let dest = web_address(decode_text(event.payload_json))
        if dest.is_ok() then
          tab.request = dest.unwrap()
        else
          tab.warning = "This page requested an unsupported destination."
        end if
      end if
    nilwebview::EventKind.NavigationFailed ->
      desk.dirty = true
      if not tab.confirm then
        tab.busy = false
        tab.loading = false
        if view.terminal then return failed(desk, tab, "Connection timed out.") end if
        # An explicit operation can become a transfer. The independent
        # browser stream settles the original document or reports failure.
        match event.failure_kind
          FailureKind.Cancelled -> return ""
          _ -> tab.busy = false
        end match
        if tab.committed then return "" end if
        tab.problem = "The page could not load. Check the address and your connection."
        return ""
      end if
      # A cancelled request can be reported after the failed operation.
      # Keep its queue alive so that either ordering offers the same choice.
      match event.failure_kind
        FailureKind.Cancelled ->
          tab.busy = false
          tab.problem = "The site requested another address."
          return ""
        _ -> tab.busy = false
      end match
      return failed(desk, tab, "The page could not load. Check the address and your connection.")
    nilwebview::EventKind.CloseRequested ->
      desk.dirty = true
      return failed(desk, tab, "The page closed.")
    nilwebview::EventKind.InitializationFailed ->
      desk.dirty = true
      return failed(desk, tab, "The web view could not start.")
    nilwebview::EventKind.ProviderFailed ->
      desk.dirty = true
      return failed(desk, tab, "The web process stopped. Reload to start a new one.")
    _ -> return ""
  end match
  desk.dirty = true
  return ""
end fn

fn engine_action(desk: session, tab: page, action: text) -> text
  tab.link = no_link()
  tab.warning = ""
  tab.queued = ""
  if action == "home" or (action == "back" and not tab.engine) then
    desk.focus = true
    if not tab.engine or tab.busy or tab.problem != "" then return navigate_to(desk, tab, "") end if
    if tab.home == 0 then tab.home = 1 end if
    return ""
  end if
  if tab.home != 0 then
    if (action == "back" and tab.home == 1) or (action == "forward" and tab.home == -1) then
      tab.home = 0
    end if
    return ""
  end if
  if action == "stop" then
    if tab.engine then
      let stopped = browser_stop(tab.view.unwrap().surface)
      if stopped.is_error() then tab.warning = stopped.unwrap_error() end if
    end if
    if tab.busy then return failed(desk, tab, "Loading stopped.") end if
    return ""
  end if
  if tab.problem != "" and tab.target != "" then
    if action == "reload" then return display(desk, tab) end if
    if action == "back" then
      if tab.uri == "" then return navigate_to(desk, tab, "") end if
      tab.target = ""
      tab.problem = ""
      return ""
    end if
  end if
  if not tab.engine then
    if action == "reload" and address_of(tab) != "" then return display(desk, tab) end if
    return ""
  end if
  let surface = tab.view.unwrap().surface
  if action == "back" then
    let prior = browser_can_back(surface)
    if prior.is_error() then return failed(desk, tab, prior.unwrap_error()) end if
    if not prior.unwrap() then
      tab.home = -1
      desk.focus = true
      tab.problem = ""
      return ""
    end if
    let previous = browser_back(surface)
    if previous.is_error() then tab.warning = previous.unwrap_error() end if
  else if action == "forward" then
    let next = browser_forward(surface)
    if next.is_error() then tab.warning = next.unwrap_error() end if
  else if action == "reload" then
    let reloaded = browser_reload(surface)
    if reloaded.is_error() then tab.warning = reloaded.unwrap_error() end if
  end if
  return ""
end fn

# Poll only after draining the independent navigation stream. A request
# cannot authorize its own load, change the source URL or enter recovery.
fn receive_link(desk: session, tab: page)
  if not tab.accepts_links then return end if
  let surface = tab.view.unwrap().surface
  let packet = poll_link(surface)
  if packet.is_error() then
    tab.accepts_links = false
    tab.link = no_link()
    desk.note = "New-panel links are unavailable on this page."
    desk.dirty = true
    return
  end if
  if packet.unwrap() == "" or desk.link_counter == 9223372036854775807 then return end if
  desk.link_counter = desk.link_counter + 1
  tab.link = offer_link(desk.link_counter, surface.handle, committed_url(tab), packet.unwrap())
  desk.dirty = true
end fn

# The control pump matches explicit operations. WebKit reports top-level
# navigation independently, including history and same-document URL changes.
# Never turn a notification into a new request or a replay of a submitted form.
pub fn poll_page(desk: session, tab: page) -> text
  let issue = pump_content(desk, tab)
  if issue != "" or not tab.engine then return issue end if
  let surface = tab.view.unwrap().surface
  while true
    let answer = poll_browser_event(surface)
    if answer.is_error() then
      desk.dirty = true
      return failed(desk, tab, answer.unwrap_error())
    end if
    let pending = answer.unwrap()
    if pending.is_none() then
      receive_link(desk, tab)
      let problem = drain_files(desk, tab)
      if problem != "" then return failed(desk, tab, problem) end if
      if tab.queued != "" and not tab.loading and tab.view.unwrap().pending == 0 then
        let destination = tab.queued
        tab.queued = ""
        tab.busy = false
        desk.dirty = true
        return navigate_to(desk, tab, destination)
      end if
      return ""
    end if
    let change = pending.unwrap()
    desk.dirty = true
    if change.uri.len() > 32768 then return failed(desk, tab, "The page address is too long to display.") end if
    if tab.link.serial != "" and change.uri != tab.link.source then tab.link = no_link() end if
    match change.kind
      BrowserEventKind.Started ->
        tab.link = no_link()
        tab.committed = false
        tab.loading = true
        tab.problem = ""
      BrowserEventKind.Redirected -> tab.loading = true
      BrowserEventKind.Committed ->
        tab.link = no_link()
        tab.committed = true
        tab.target = ""
        tab.uri = change.uri
        tab.busy = false
        tab.problem = ""
      BrowserEventKind.URIChanged ->
        if not tab.loading and tab.target == "" then tab.uri = change.uri end if
      BrowserEventKind.Finished ->
        tab.target = ""
        tab.loading = false
        tab.busy = false
        # Attachment policy interrupts before a document commits. WebKit
        # reports the retained page, or its initial blank document on a
        # first visit. Neither the attachment nor about:blank is a visit.
        tab.uri = if change.uri == "about:blank" then "" else change.uri end if
        tab.committed = tab.uri != ""
        tab.problem = ""
      BrowserEventKind.Failed ->
        tab.busy = false
        tab.loading = false
        # Back can restore an interrupted document with a committed DOM
        # and a cancelled subresource. Keep the document interactive.
        if not tab.committed then
          tab.problem = "The page could not load. Check the address and your connection."
        end if
    end match
  end while
  return ""
end fn
