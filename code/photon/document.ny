# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.document

import nil.std.core
import nil.std.io
import nil.std.nildata
import nil.std.text
import photon.engine.frame
import photon.engine.layout

# Files restart from a snapshot. A loopback preview has no local bytes
# or script permission. Its display origin is never a navigation target.
pub struct panel_document
  source: text
  origin: text
  issue: text
  scripts: bool
  serial: text
  width: i32
  status: text
  frame_json: text
  revision: i32
  buttons: array<i32>
  back: bool
  forward: bool
end struct

pub fn local_source(path: text) -> Result<text, text>
  let data = read_regular_bytes(path, 65536)
  if data.is_error() then return Result.Error("Choose a readable local file up to 64 KiB.") end if
  let source = try_from_bytes(data.unwrap())
  if source.is_error() then return Result.Error("Choose a text document without NUL bytes.") end if
  return source
end fn

pub fn new_document(source: text, scripts: bool, serial: i64, origin: text) -> panel_document
  return panel_document {
    source: if origin == "" then source else "" end if, origin: origin, issue: "",
    scripts: scripts and origin == "", serial: Convert.i64_to_text(serial),
    width: 0, status: "opening", frame_json: "", revision: 0, buttons: [], back: false, forward: false
  }
end fn

fn decimal(value: i32) -> text
  return Convert.i32_to_text(value)
end fn

fn truth(value: bool) -> text
  return if value then "true" else "false" end if
end fn

# Limit the number of times a large control update is copied. The worker
# supplies no JSON, function names, markup or browser commands.
fn combine_rows(rows: array<text>, start: i32, limit: i32) -> text
  if start == limit then return "" end if
  if start + 1 == limit then return rows[start] end if
  let mid = start + (limit - start) / 2
  return combine_rows(rows, start, mid) + "," + combine_rows(rows, mid, limit)
end fn

fn canvas_frame(scene: display_list) -> Result<text, text>
  let rows: array<text> = []
  for item in scene.items
    let prefix = "[" + decimal(item.x) + "," + decimal(item.y) + ","
    # The frame decoder permits only #rrggbb colors and bounded integers.
    if item.kind == "rect" then
      rows.push(prefix + decimal(item.width) + "," + decimal(item.height) + ",\"" + item.color + "\"]")
    else
      let value = string_value(item.content)
      if value.is_error() then return Result.Error("Invalid text run.") end if
      let literal = to_json(value.unwrap())
      if literal.is_error() then return Result.Error("Invalid text run.") end if
      let target = if item.owner < 0 then "" else "," + decimal(item.width) + "," + decimal(item.owner) end if
      rows.push(prefix + decimal(item.size) + "," + truth(item.bold) + ",\"" + item.color + "\"," + literal.unwrap() + target + "]")
    end if
  end for
  let payload = "{\"width\":" + decimal(scene.width) + ",\"height\":" + decimal(scene.height)
    + ",\"paper\":\"" + scene.paper + "\",\"items\":[" + combine_rows(rows, 0, rows.len() as i32) + "]}"
  # Reserve space for the panel controls in the provider's 1 MiB message.
  if payload.len() > 917504 then return Result.Error("Frame too large.") end if
  return Result.Ok(payload)
end fn

pub fn document_state(doc: panel_document) -> text
  let frame = if doc.frame_json == "" then "" else ",\"frame\":" + doc.frame_json end if
  let origin = to_json(string_value(doc.origin).unwrap()).unwrap()
  return "{\"serial\":\"" + doc.serial + "\",\"status\":\"" + doc.status + "\",\"scripts\":" + truth(doc.scripts)
    + ",\"revision\":" + decimal(doc.revision) + ",\"origin\":" + origin + ",\"issue\":\"" + doc.issue + "\"" + frame + "}"
end fn

pub fn poll_document_channel() -> Option<text>
  writeln("poll")
  flush()
  return read_line_option()
end fn

pub fn stop_document(doc: panel_document)
  if doc.width != 0 then
    writeln("close " + doc.serial)
    flush()
  end if
  doc.buttons = []
  doc.width = 0
  doc.frame_json = ""
  doc.status = "failed"
end fn

# A retry retires only the generation. A permanent dismissal also
# relinquishes the broker's private history, even after an earlier Stop.
pub fn discard_document(doc: panel_document, connected: bool)
  stop_document(doc)
  if connected and doc.origin != "" then
    writeln("forget")
    flush()
  end if
end fn

pub fn size_document(doc: panel_document, width: i32)
  if doc.status == "failed" then return end if
  let mut pixels = width
  if pixels < 160 then pixels = 160 end if
  if pixels > 2048 then pixels = 2048 end if
  if doc.width == pixels then return end if
  doc.buttons = []
  if doc.width == 0 and doc.origin != "" then
    # No URL or script flag exists in this command.
    writeln("fetch " + doc.serial + " " + decimal(pixels))
  else if doc.width == 0 then
    let flag = if doc.scripts then "1" else "0" end if
    writeln("start " + doc.serial + " " + flag + " " + Convert.i64_to_text(doc.source.len()) + " " + decimal(pixels))
    write(doc.source)
  else
    writeln("size " + doc.serial + " " + decimal(pixels))
  end if
  flush()
  doc.width = pixels
end fn

# A superseded frame never replaces the one currently being displayed.
# A terminal result retires its generation even when the viewport changed.
pub fn accept_frame(doc: panel_document, serial: text, width: i32, payload: text) -> bool
  if doc.serial != serial or doc.status == "failed" or doc.width == 0 then return false end if
  if doc.origin != "" then
    if payload == "N1" then doc.issue = "fetch"
    else if payload == "N2" then doc.issue = "redirect"
    else if payload == "N3" then doc.issue = "timeout"
    end if
  end if
  if payload == "E1" or doc.issue != "" then
    doc.status = "failed"
    doc.frame_json = ""
    return true
  end if
  if doc.width != width then return false end if
  if payload == "L1" then
    doc.frame_json = ""
    doc.buttons = []
    doc.status = "layout"
    return true
  end if
  let page = decode_panel_frame(payload, width, doc.origin != "", doc.scripts)
  if page.is_ok() then
    let frame = page.unwrap()
    if frame.revision > 0 and frame.revision <= doc.revision then return false end if
    let encoded = canvas_frame(frame.scene)
    if encoded.is_ok() then
      doc.revision = frame.revision
      doc.buttons = frame.buttons
      doc.frame_json = encoded.unwrap()
      doc.status = "ready"
      return true
    end if
  end if
  doc.frame_json = ""
  doc.buttons = []
  doc.status = "failed"
  return true
end fn

# Reconstruct a press from a group that the shell itself validated. Only
# a fresh scripted layout can make that operation eligible a second time.
pub fn button_action(doc: panel_document, command: text) -> text
  if not doc.scripts or doc.origin != "" or doc.status != "ready" or doc.revision <= 0 or doc.width == 0 then return "" end if
  let prefix = "press " + doc.serial + " " + decimal(doc.width) + " " + decimal(doc.revision) + " "
  if not starts_with(command, prefix) or command.len() > prefix.len() + 4 then return "" end if
  let raw = command.substr(prefix.len(), command.len() - prefix.len())
  for op in doc.buttons
    if raw == decimal(op) then return prefix + decimal(op) end if
  end for
  return ""
end fn

pub fn press_button(doc: panel_document, command: text)
  let action = button_action(doc, command)
  if action == "" then return end if
  writeln(action)
  flush()
  # The broker acknowledges queue admission without waiting for the script.
  if read_line_option().unwrap_or("") == "OK" then doc.buttons = [] end if
end fn

# Bind a gesture to the exact generation and viewport that painted it.
# Build the broker command from canonical integers and fixed verbs only.
pub fn travel_action(doc: panel_document, command: text) -> text
  if doc.origin == "" then return "" end if
  if command == "back" and doc.back then return command end if
  if command == "forward" and doc.forward then return command end if
  if doc.status != "ready" or doc.width == 0 then return "" end if
  let prefix = "activate " + doc.serial + " " + decimal(doc.width) + " "
  if not starts_with(command, prefix) or command.len() > prefix.len() + 4 then return "" end if
  let raw = command.substr(prefix.len(), command.len() - prefix.len())
  let op = Convert.try_to_i64(raw).unwrap_or(-1)
  if op < 0 or op > 4095 or Convert.i64_to_text(op) != raw then return "" end if
  return raw
end fn

# The reply describes the new history cursor. Fetch runs asynchronously
# after the session has replaced the document and issued a new serial.
pub fn travel_document(doc: panel_document, command: text) -> bool
  let action = travel_action(doc, command)
  if action == "" then return false end if
  writeln("travel " + doc.serial + " " + decimal(doc.width) + " " + action)
  flush()
  let reply = read_line_option().unwrap_or("")
  if reply != "01" and reply != "10" and reply != "11" then return false end if
  doc.back = reply != "01"
  doc.forward = reply != "10"
  return true
end fn
