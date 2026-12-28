# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.download_menu

import nil.std.core
import nil.std.text
import nil.std.io
import nilwebview
import nilwebview.download
import photon.downloads
import photon.input
import photon.profiles
import photon.recovery
import photon.session

fn source(desk: session, item: download_item) -> Option<nilwebview::Window>
  for tab in desk.pages
    if tab.accepts_files and tab.view.is_some() then
      let surface = tab.view.unwrap().surface
      if surface.handle == item.owner then return Option.Some(surface) end if
    end if
  end for
  return Option.None
end fn

pub fn pending_name(desk: session, serial: text) -> text
  let found = find_download(desk.downloads, serial)
  if found.is_none() then return "" end if
  let item = found.unwrap()
  if desk.overlay != "downloads" or item.state != "requested" or source(desk, item).is_none() then return "" end if
  return item.name
end fn

# A chooser result must still match its exact pending request. The page
# may have failed or another panel may have requested a file meanwhile.
pub fn save_download(desk: session, serial: text, path: text)
  if pending_name(desk, serial) == "" then
    desk.note = "This download is no longer available."
    return
  end if
  if not is_absolute(path) or not plain_text(path) or profile_path(path) or recovery_directory_path(path) then
    desk.note = "Choose a new file outside Photon’s profile and recovery folders."
    return
  end if
  let item = find_download(desk.downloads, serial).unwrap()
  let result = accept_download(source(desk, item).unwrap(), item.transfer, path)
  if result.is_error() then
    desk.note = "Choose a new filename in a writable folder. Existing files stay unchanged."
    return
  end if
  item.path = path
  item.state = "progress"
  desk.note = ""
end fn

pub fn manage_downloads(desk: session, command: text)
  if command == "quit" then desk.quit = true end if
  let showing = desk.overlay == "downloads"
  if showing and (command == "escape" or command == "cancel" or command == "downloads") then
    desk.overlay = ""
    desk.note = ""
    desk.focus = false
    invalidate(desk)
  else if command == "downloads" and desk.overlay == "" then
    desk.overlay = "downloads"
    desk.note = ""
    desk.focus = true
    invalidate(desk)
  else if showing then
    desk.dirty = true
    if command == "download-clear" then
      clear_finished(desk.downloads)
      desk.note = ""
    else if starts_with(command, "download-cancel ") then
      let found = find_download(desk.downloads, command.substr(16, command.len() - 16))
      if found.is_none() then return end if
      let item = found.unwrap()
      let surface = source(desk, item)
      if surface.is_none() then return end if
      let result = cancel_download(surface.unwrap(), item.transfer)
      desk.note = if result.is_error() then "This download is no longer available." else "" end if
    end if
  end if
end fn
