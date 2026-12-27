# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.history

# The cursor is relative to the oldest entry. Home is represented by "".
# A ring bounds storage even if a tab lives for the entire session.
const capacity: i32 = 100

pub struct history_state
  entries: array<text>
  oldest: i32
  cursor: i32
  count: i32
end struct

pub fn new_history() -> history_state
  return history_state { entries: [""], oldest: 0, cursor: 0, count: 1 }
end fn

fn slot(log: history_state, offset: i32) -> i32
  return (log.oldest + offset) % capacity
end fn

pub fn current(log: history_state) -> text
  return log.entries[slot(log, log.cursor)]
end fn

pub fn can_back(log: history_state) -> bool
  return log.cursor > 0
end fn

pub fn can_forward(log: history_state) -> bool
  return log.cursor + 1 < log.count
end fn

pub fn move_back(log: history_state) -> bool
  if not can_back(log) then return false end if
  log.cursor = log.cursor - 1
  return true
end fn

pub fn move_forward(log: history_state) -> bool
  if not can_forward(log) then return false end if
  log.cursor = log.cursor + 1
  return true
end fn

pub fn visit(log: history_state, url: text) -> bool
  # Reloading the current entry must preserve the forward path.
  if current(log) == url then return false end if
  while can_forward(log) do
    log.count = log.count - 1
    log.entries[slot(log, log.count)] = ""
  end while
  if log.count == capacity then
    log.oldest = (log.oldest + 1) % capacity
  else
    log.count = log.count + 1
  end if
  log.cursor = log.count - 1
  let index = slot(log, log.cursor)
  if index == log.entries.len() then
    log.entries.push(url)
  else
    log.entries[index] = url
  end if
  return true
end fn
