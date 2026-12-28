# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.restart

import nil.std.core
import nil.std.datetime
import photon.archive
import photon.session
import photon.recovery

# The shell owns the writer across changes to the live desktop. The trusted
# controls see its mode and diagnostics, never a settings binding or path.
pub struct recovery_control
  store: Option<recovery_store>
  checked: i64
  pending: bool
end struct

pub fn new_recovery_control() -> recovery_control
  return recovery_control { store: Option.None, checked: 0, pending: false }
end fn

fn report(desk: session, mode: text, issue: text)
  if desk.recovery_mode == mode and desk.recovery_issue == issue then return end if
  desk.recovery_mode = mode
  desk.recovery_issue = issue
  desk.dirty = true
end fn

pub fn begin_recovery(control: recovery_control, desk: session, input: text)
  if input != "" or desk.confirm then
    report(desk, "temporary", "")
    return
  end if
  let store = if desk.identity.directory == "" then open_recovery()
    else open_recovery_at(desk.identity.directory + "/recovery") end if
  control.store = Option.Some(store)
  if store.problem != "" then
    report(desk, "blocked", store.problem)
    return
  end if
  if not store.enabled then return end if
  let previous = decode_session(store.last)
  if previous.is_error() then
    store.problem = "The recovery copy is invalid. Photon left it untouched."
    report(desk, "blocked", store.problem)
    return
  end if
  # Keep the original even if the window is closed or the user dismisses
  # the review. Only a successful restore can arm this window's writer.
  report(desk, "paused", "")
  desk.preview = Option.Some(previous.unwrap())
  desk.overlay = "resume"
  desk.focus = true
  invalidate(desk)
end fn

fn checkpoint(control: recovery_control, desk: session) -> text
  control.pending = false
  control.checked = nil.std.datetime::now()
  let saved = snapshot(desk)
  if saved.is_error() then
    let message = "Recovery could not save this desktop. " + saved.unwrap_error()
    report(desk, desk.recovery_mode, message)
    return message
  end if
  let issue = keep_recovery(control.store.unwrap(), saved.unwrap())
  if issue != "" then
    report(desk, "blocked", issue)
    return issue
  end if
  report(desk, "on", "")
  return ""
end fn

# A page can change its address without a desk command. Observe dirty
# frames before refresh clears the flag. Coalesce bursts, including paint
# acknowledgements, and bound the delay even under continuous activity.
pub fn update_recovery(control: recovery_control, desk: session)
  if desk.recovery_mode != "on" then return end if
  if desk.dirty then control.pending = true end if
  if not control.pending then return end if
  let tick = nil.std.datetime::now()
  if tick >= control.checked and tick - control.checked < 1500 then return end if
  let saved = checkpoint(control, desk)
end fn

pub fn finish_recovery(control: recovery_control, desk: session, normal: bool) -> text
  if control.store.is_none() then return "" end if
  let mut issue = ""
  if normal and desk.recovery_mode == "on" then issue = checkpoint(control, desk) end if
  let closed = close_recovery(control.store.unwrap())
  if issue != "" then return issue end if
  return closed
end fn

# Both sheets are modal. The main dispatcher routes commands here before
# it can open a file chooser or operate on a page behind a sheet.
pub fn recovery_action(control: recovery_control, desk: session, command: text) -> text
  if desk.overlay == "" or desk.overlay == "overview" then
    if command == "recovery" then
      desk.overlay = "recovery"
      desk.note = ""
      desk.focus = true
      invalidate(desk)
    end if
    return ""
  end if
  if desk.overlay != "recovery" and desk.overlay != "resume" then return "" end if
  if command == "quit" then return dispatch(desk, command) end if
  if command == "escape" or command == "cancel" then
    let resuming = desk.overlay == "resume"
    let issue = dispatch(desk, "cancel")
    if resuming then desk.focus = true end if
    return issue
  end if
  if control.store.is_none() then return "" end if
  if desk.overlay == "resume" then
    if command != "continue-session" or desk.preview.is_none() then return "" end if
    let before = desk.restored
    let issue = restore(desk)
    if issue == "" and desk.restored != before then
      control.checked = nil.std.datetime::now()
      report(desk, "on", "")
    end if
    return issue
  end if
  if command == "recovery-on" and desk.recovery_mode == "off" then
    if checkpoint(control, desk) != "" then return "" end if
  else if command == "recovery-off" and (desk.recovery_mode == "on" or desk.recovery_mode == "paused") then
    let issue = clear_recovery(control.store.unwrap())
    if issue != "" then
      report(desk, "blocked", issue)
      return ""
    end if
    report(desk, "off", "")
  else
    return ""
  end if
  return dispatch(desk, "cancel")
end fn
