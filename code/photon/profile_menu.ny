# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.profile_menu

import nil.std.core
import nil.std.system
import nil.std.text
import photon.session
import photon.profiles
import photon.bookmarks
import photon.restart

pub struct launch_options
  name: text
  temporary: bool
  confirm: bool
  address: text
  document_path: text
  loopback_origin: text
  scripts: bool
end struct

# Parse here so both launchers, the VM and the packaged binary agree. A bad
# profile option must never become a web search or a different identity.
pub fn read_options(first: i64) -> Result<launch_options, text>
  let options = launch_options { name: "", temporary: false, confirm: false, address: "", document_path: "", loopback_origin: "", scripts: false }
  let mut i = first
  if i < arg_count() and arg(i) == "--panel-host" then
    if get_environment_variable("PHOTON_PANEL_CHANNEL").unwrap_or("") != "1" then
      return Result.Error("Use photon panel [--scripts] FILE on native Linux.")
    end if
    let cleared = unset_environment_variable("PHOTON_PANEL_CHANNEL")
    if cleared.is_error() then return Result.Error("Could not prepare the document channel.") end if
    i = i + 1
    # The native launcher has already given the broker its one target.
    # The shell receives only a display origin and never an HTTP path.
    if i + 2 == arg_count() and arg(i) == "--loopback" then
      options.temporary = true
      options.loopback_origin = arg(i + 1)
      if not starts_with(options.loopback_origin, "http://127.0.0.1:") then
        return Result.Error("Invalid loopback preview origin.")
      end if
      return Result.Ok(options)
    end if
    if i < arg_count() and arg(i) == "--scripts" then
      options.scripts = true
      i = i + 1
    end if
    if i + 1 != arg_count() or arg(i) == "" or starts_with(arg(i), "-") then
      return Result.Error("Use photon panel [--scripts] FILE.")
    end if
    options.temporary = true
    options.document_path = arg(i)
    return Result.Ok(options)
  end if
  while i < arg_count()
    let value = arg(i)
    if value == "--profile" and options.name == "" and not options.temporary then
      i = i + 1
      if i >= arg_count() or not valid_profile_name(arg(i)) then
        return Result.Error("Pass an existing profile name after --profile.")
      end if
      options.name = arg(i)
    else if value == "--temporary" and not options.temporary and options.name == "" then
      options.temporary = true
    else if value == "--confirm" and not options.confirm then
      options.confirm = true
    else if starts_with(value, "--") or i + 1 != arg_count() then
      return Result.Error("Use [--profile NAME | --temporary] [--confirm] and one optional address or quoted search.")
    else
      options.address = value
    end if
    i = i + 1
  end while
  return Result.Ok(options)
end fn

pub fn profile_sheet(desk: session) -> bool
  return desk.overlay == "profiles" or desk.overlay == "create-profile"
    or desk.overlay == "clear-profile" or desk.overlay == "remove-profile"
end fn

fn show_sheet(desk: session, sheet: text)
  desk.overlay = sheet
  desk.note = ""
  desk.focus = true
  invalidate(desk)
end fn

fn refresh_names(desk: session)
  let available = profile_names()
  if available.is_error() then
    desk.identity.names = []
    desk.note = available.unwrap_error()
  else
    desk.identity.names = available.unwrap()
  end if
end fn

fn listed(desk: session, name: text) -> bool
  for item in desk.identity.names
    if item == name then return true end if
  end for
  return false
end fn

# The lock belongs to the execution. Keep it through network-session
# teardown, even between closing the last panel and mounting a new one.
fn use_profile(desk: session, lease: profile_lease)
  desk.identity.directory = lease.directory
  desk.identity.name = lease.name
  desk.identity.active = Option.Some(lease)
  let saved = load_bookmarks(desk.identity.active)
  if saved.is_error() then
    desk.marks.problem = saved.unwrap_error()
  else
    desk.marks.items = saved.unwrap()
  end if
end fn

pub fn start_profiles(control: recovery_control, desk: session, options: launch_options) -> text
  if options.name != "" then
    let lease = open_profile(options.name, false)
    if lease.is_error() then return lease.unwrap_error() end if
    use_profile(desk, lease.unwrap())
  else if options.temporary then
    desk.recovery_mode = "temporary"
    return ""
  else if options.address == "" and not options.confirm then
    refresh_names(desk)
    if desk.identity.names.len() > 0 then
      desk.identity.startup = true
      desk.identity.choosing = true
      show_sheet(desk, "profiles")
      return ""
    end if
  end if
  begin_recovery(control, desk, options.address)
  return ""
end fn

# A blank first window can choose a profile immediately. Once a website
# has mounted, only a new process may enter another website store.
fn can_choose(desk: session) -> bool
  return desk.identity.name == "" and not desk.identity.visited and not desk.confirm
    and desk.recovery_mode == "off" and desk.restored == 0
    and desk.pages.len() == 1 and desk.layout.strip.tabs.len() == 1
end fn

fn activate(control: recovery_control, desk: session, chosen: Option<profile_lease>) -> text
  # A new installation may start with an empty, disabled recovery store.
  # Release the temporary store before checking any named recovery data.
  let issue = finish_recovery(control, desk, false)
  if issue != "" then return issue end if
  control.store = Option.None
  control.pending = false
  control.checked = 0
  if chosen.is_some() then use_profile(desk, chosen.unwrap()) end if
  desk.identity.startup = false
  desk.identity.choosing = false
  desk.identity.names = []
  show_sheet(desk, "")
  desk.reset = desk.epoch
  begin_recovery(control, desk, "")
  return ""
end fn

pub fn manage_profiles(control: recovery_control, desk: session, command: text) -> text
  if not profile_sheet(desk) then
    if command == "profiles" and (desk.overlay == "" or desk.overlay == "overview") then
      desk.identity.choosing = can_choose(desk)
      show_sheet(desk, "profiles")
      refresh_names(desk)
    end if
    return ""
  end if
  if command == "quit" then return dispatch(desk, command) end if
  if command == "cancel" or command == "escape" then
    if desk.overlay != "profiles" then
      show_sheet(desk, "profiles")
      if desk.identity.editing.is_some() then
        desk.note = close_profile(desk.identity.editing.unwrap())
        desk.identity.editing = Option.None
      end if
    else if desk.identity.startup then
      return activate(control, desk, Option.None)
    else
      desk.identity.choosing = false
      desk.identity.names = []
      return dispatch(desk, "cancel")
    end if
    return ""
  end if
  desk.dirty = true
  if desk.overlay == "clear-profile" or desk.overlay == "remove-profile" then
    # The confirm action carries no path or name. Only operate on the
    # exact inactive entry that was shown in this review.
    if desk.identity.editing.is_none() then return "" end if
    let lease = desk.identity.editing.unwrap()
    let target = lease.name
    if target == "" or target == desk.identity.name or not listed(desk, target) then return "" end if
    let removing = desk.overlay == "remove-profile"
    if not removing and command == "review-removal" then
      show_sheet(desk, "remove-profile")
      return ""
    end if
    if (not removing and command == "clear-sites") or (removing and command == "remove-confirmed") then
      let issue = if removing then remove_leased_profile(lease) else clear_leased_sites(lease) end if
      let closed = close_profile(lease)
      desk.identity.editing = Option.None
      show_sheet(desk, "profiles")
      refresh_names(desk)
      if issue != "" then
        desk.note = issue
      else if closed != "" then
        desk.note = closed
      else if removing then
        desk.note = "Removed " + target + " from this computer."
      else
        desk.note = "Cleared website data for " + target + "."
      end if
    end if
    return ""
  end if
  if desk.overlay == "create-profile" then
    if not starts_with(command, "create-profile ") then return "" end if
    let name = command.substr(15, command.len() - 15)
    let created = open_profile(name, true)
    if created.is_error() then
      desk.note = created.unwrap_error()
    else if desk.identity.choosing then
      return activate(control, desk, Option.Some(created.unwrap()))
    else
      let issue = close_profile(created.unwrap())
      show_sheet(desk, "profiles")
      refresh_names(desk)
      if issue != "" then desk.note = issue
      else desk.note = "Created " + name + ". Launch Photon again to use it." end if
    end if
    return ""
  end if
  if command == "new-profile" or command == "desk-new" then
    show_sheet(desk, "create-profile")
  else if command == "temporary" and desk.identity.startup then
    return activate(control, desk, Option.None)
  else if starts_with(command, "choose-profile ") and desk.identity.choosing then
    let name = command.substr(15, command.len() - 15)
    if not listed(desk, name) then return "" end if
    let lease = open_profile(name, false)
    if lease.is_error() then
      desk.note = lease.unwrap_error()
    else
      return activate(control, desk, Option.Some(lease.unwrap()))
    end if
  else if starts_with(command, "clear-profile ") then
    let name = command.substr(14, command.len() - 14)
    if name != desk.identity.name and listed(desk, name) then
      # Hold the lease from the first review through cancellation or
      # confirmation. Another window cannot reuse the name in between.
      let acquired = open_profile(name, false)
      if acquired.is_error() then
        desk.note = acquired.unwrap_error()
      else
        desk.identity.editing = Option.Some(acquired.unwrap())
        show_sheet(desk, "clear-profile")
      end if
    end if
  end if
  return ""
end fn
