# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.input

import nil.std.core
import nil.std.text

# Reject C0, DEL and C1 before trimming or handing text to a browser.
pub fn plain_text(value: text) -> bool
  let mut i = 0
  while i < value.len()
    let b = byte_at(value, i as i64)
    if b < 32 or b == 127 then return false end if
    if b == 194 then
      let next = byte_at(value, (i + 1) as i64)
      if next >= 128 and next <= 159 then return false end if
    end if
    i = i + 1
  end while
  return true
end fn
