# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.bookmark_menu

import nil.std.core
import nil.std.text
import photon.address
import photon.bookmarks
import photon.session
import photon.workspaces

pub fn bookmark_sheet(desk: session) -> bool
  return desk.overlay == "bookmarks" or desk.overlay == "bookmark-error"
    or desk.overlay == "edit-bookmark" or desk.overlay == "remove-bookmark"
end fn

# Address drafts, failed visits and queued requests are not the document.
# Capture this value once. The page can change while the editor is open.
pub fn page_bookmark(desk: session) -> Option<bookmark>
  let active = find_page(desk, front(desk.layout))
  if active.is_none() then return Option.None end if
  let tab = active.unwrap()
  if not visible_page(tab) or tab.queued != "" or tab.target != ""
    or (not tab.confirm and not tab.committed) then return Option.None end if
  let checked = web_address(address_of(tab))
  if checked.is_error() then return Option.None end if
  let url = checked.unwrap()
  for item in desk.marks.items
    if item.url == url then return Option.Some(item) end if
  end for
  return Option.Some(bookmark { title: "", url: url })
end fn

fn show_bookmarks(desk: session, sheet: text)
  # On dismissal, leave focus on the trusted control. The global Escape
  # shortcut can overtake the last few keystrokes of a name or filter.
  desk.overlay = sheet
  desk.note = ""
  desk.focus = sheet != ""
  invalidate(desk)
  if sheet == "" or sheet == "bookmarks" then desk.marks.picked = Option.None end if
end fn

fn leave_review(desk: session)
  if desk.marks.from_list then show_bookmarks(desk, "bookmarks")
  else show_bookmarks(desk, "") end if
end fn

fn change_bookmarks(desk: session, updated: Result<array<bookmark>, text>, note: text)
  if updated.is_error() then
    desk.note = updated.unwrap_error()
    return
  end if
  desk.marks.items = updated.unwrap()
  leave_review(desk)
  desk.note = note
end fn

fn open_bookmark(desk: session, item: bookmark, new_panel: bool) -> text
  # A failed reservation must never turn "Open in new panel" into a
  # navigation of the existing panel, even on a full desktop.
  if new_panel or front(desk.layout) == 0 then
    let before = desk.pages.len()
    let issue = arrange(desk, "new")
    if issue != "" or desk.pages.len() == before then return issue end if
  end if
  show_bookmarks(desk, "")
  return dispatch(desk, "open " + item.url)
end fn

# Commands from the trusted list carry an index into the displayed
# collection. The controller changes the epoch on every sheet transition.
fn list_action(desk: session, command: text) -> text
  let at = index_of(command, " ") as i32
  if at < 1 then return "" end if
  let action = command.substr(0, at)
  let index = Convert.try_to_i64(command.substr(at + 1, command.len() - at - 1)).unwrap_or(-1)
  if index < 0 or index >= desk.marks.items.len() then return "" end if
  let item = desk.marks.items[index as i32]
  if action == "visit-bookmark" or action == "panel-bookmark" then
    return open_bookmark(desk, item, action == "panel-bookmark")
  end if
  if action == "edit-bookmark" or action == "remove-bookmark" then
    desk.marks.picked = Option.Some(item)
    desk.marks.from_list = true
    show_bookmarks(desk, action)
  end if
  return ""
end fn

pub fn manage_bookmarks(desk: session, command: text) -> text
  if desk.overlay == "" then
    # Even refusals take focus before the user starts typing.
    desk.marks.from_list = false
    if desk.marks.problem != "" then
      show_bookmarks(desk, "bookmark-error")
      desk.note = desk.marks.problem
    else if command == "bookmarks" then
      show_bookmarks(desk, "bookmarks")
    else if command == "bookmark" then
      desk.marks.picked = page_bookmark(desk)
      if desk.marks.picked.is_none() then
        show_bookmarks(desk, "bookmark-error")
        desk.note = "Wait for a page to load at a supported HTTP or HTTPS address."
      else
        show_bookmarks(desk, "edit-bookmark")
      end if
    end if
    return ""
  end if
  if not bookmark_sheet(desk) then return "" end if
  if command == "quit" then return dispatch(desk, command) end if
  desk.dirty = true
  if command == "escape" or command == "cancel" or command == "bookmarks" then
    if desk.overlay == "bookmarks" then show_bookmarks(desk, "")
    else leave_review(desk) end if
    return ""
  end if
  if desk.overlay == "bookmarks" then return list_action(desk, command) end if
  if desk.marks.picked.is_none() then return "" end if
  let item = desk.marks.picked.unwrap()
  if desk.overlay == "edit-bookmark" then
    if command == "remove-bookmark" and item.title != "" then
      show_bookmarks(desk, "remove-bookmark")
    else if starts_with(command, "save-bookmark ") then
      let title = command.substr(14, command.len() - 14)
      let updated = save_bookmark(desk.identity.active, desk.marks.items, item.url, title)
      let note = if desk.identity.name == "" then "Bookmarked until you quit." else "Bookmark saved." end if
      change_bookmarks(desk, updated, note)
    end if
  else if desk.overlay == "remove-bookmark" and command == "delete-bookmark" then
    let updated = remove_bookmark(desk.identity.active, desk.marks.items, item.url)
    change_bookmarks(desk, updated, "Bookmark removed.")
  end if
  return ""
end fn
