# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.links

import nil.std.core
import nil.std.text
import photon.engine.dom
import photon.engine.layout

# These references are data for the broker. Only the broker can resolve a
# destination against the effective URL and authorize a network request.
fn link_reference(value: text) -> text
  if value == "" or value.len() > 2048 or starts_with(value, "#") then return "" end if
  let mut i = 0
  while i < value.len()
    let b = byte_at(value, i as i64)
    if b <= 32 or b == 127 then return "" end if
    if b == 194 and byte_at(value, (i + 1) as i64) <= 159 then return "" end if
    i = i + 1
  end while
  return value
end fn

# DOM handles are allocated parent first. Inherit the nearest anchor in
# one pass so wrapping a word never rescans the same long attribute.
fn link_owners(tree: dom_tree) -> array<text>
  let owners: array<text> = []
  for node in tree.nodes
    let id = owners.len() as i32
    let mut target = ""
    if node.tag == "a" then
      target = link_reference(attribute(tree, id, "href"))
    else if node.parent >= 0 and node.parent < id then
      target = owners[node.parent]
    end if
    owners.push(target)
  end for
  return owners
end fn

fn pack_links(parts: array<text>, first: i32, limit: i32) -> text
  if limit - first == 1 then return parts[first] end if
  let mid = first + (limit - first) / 2
  return pack_links(parts, first, mid) + pack_links(parts, mid, limit)
end fn

# Prefix the original P1 frame with paint indices and byte-counted hrefs.
# Keep the paint even when a page exhausts its optional link allowance.
pub fn linked_frame(tree: dom_tree, page: display_list, frame: text) -> text
  let owners = link_owners(tree)
  let entries: array<text> = []
  let mut used = 7  # Reserve A1|256|.
  let mut index = 0
  for item in page.items
    if item.kind == "text" and item.owner >= 0 and item.owner < owners.len() then
      let href = owners[item.owner]
      if href != "" then
        let entry = Convert.i32_to_text(index) + "|" + Convert.i64_to_text(href.len()) + "|" + href + "|"
        used = used + entry.len()
        if used > 65536 or used + frame.len() > 524288 then break end if
        entries.push(entry)
        if entries.len() == 256 then break end if
      end if
    end if
    index = index + 1
  end for
  if entries.len() == 0 then return frame end if
  let count = entries.len() as i32
  return "A1|" + Convert.i32_to_text(count) + "|" + pack_links(entries, 0, count) + frame
end fn
