# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.dom

import nil.std.core
import nil.std.text

# A handle is an index within one document. Never recycle it during a
# render. Script variables may still refer to a detached subtree.
pub struct dom_attr
  name: text
  value: text
end struct

pub struct dom_node
  parent: i32
  tag: text
  data: text
  attrs: array<dom_attr>
  children: array<i32>
  depth: i32
end struct

pub struct dom_tree
  nodes: array<dom_node>
  text_bytes: i32
end struct

pub fn new_tree() -> dom_tree
  let root = dom_node { parent: -1, tag: "#document", data: "", attrs: [], children: [], depth: 0 }
  return dom_tree { nodes: [root], text_bytes: 0 }
end fn

# Accept Unicode scalar values that can be represented in XML 1.0.
# The native text ABI is NUL-terminated. Check raw bytes before converting.
pub fn valid_source(value: text) -> bool
  let mut i = 0
  while i < value.len()
    let lead = byte_at(value, i as i64)
    i = i + 1
    if lead < 128 then
      if lead < 32 and lead != 9 and lead != 10 and lead != 13 then return false end if
    else
      if lead < 194 or lead > 244 then return false end if
      let second = byte_at(value, i as i64)
      if lead == 224 and second < 160 then return false end if
      if lead == 237 and second >= 160 then return false end if
      if lead == 240 and second < 144 then return false end if
      if lead == 244 and second >= 144 then return false end if
      if lead == 239 and second == 191 and byte_at(value, (i + 1) as i64) >= 190 then return false end if
      let mut remaining = if lead < 224 then 1 else 2 end if
      if lead >= 240 then remaining = 3 end if
      while remaining > 0
        let b = byte_at(value, i as i64)
        if b < 128 or b > 191 then return false end if
        remaining = remaining - 1
        i = i + 1
      end while
    end if
  end while
  return true
end fn

fn insert_node(tree: dom_tree, parent: i32, tag: text, data: text, attrs: array<dom_attr>) -> Result<i32, text>
  if parent < 0 or parent >= tree.nodes.len() or tree.nodes[parent].tag == "#text" then
    return Result.Error("Invalid DOM parent.")
  end if
  if tree.nodes.len() >= 1024 then return Result.Error("The document exceeds 1,024 nodes.") end if
  if tree.nodes[parent].depth >= 49 or (tag != "#text" and tree.nodes[parent].depth >= 48) then
    return Result.Error("The document exceeds 48 nested elements.")
  end if
  if data.len() > 131072 - tree.text_bytes then return Result.Error("DOM text budget exhausted.") end if
  let id = tree.nodes.len() as i32
  let item = dom_node {
    parent: parent, tag: tag, data: data, attrs: attrs, children: [], depth: tree.nodes[parent].depth + 1
  }
  tree.nodes.push(item)
  let container = tree.nodes[parent]
  container.children.push(id)
  tree.text_bytes = tree.text_bytes + data.len()
  return Result.Ok(id)
end fn

pub fn append_element(tree: dom_tree, parent: i32, tag: text, attrs: array<dom_attr>) -> Result<i32, text>
  if tag == "" or starts_with(tag, "#") or attrs.len() > 32 then return Result.Error("Invalid element.") end if
  return insert_node(tree, parent, tag, "", attrs)
end fn

pub fn append_text_node(tree: dom_tree, parent: i32, data: text) -> Result<i32, text>
  return insert_node(tree, parent, "#text", data, [])
end fn

pub fn attached(tree: dom_tree, id: i32) -> bool
  let mut cursor = id
  while cursor > 0 and cursor < tree.nodes.len()
    cursor = tree.nodes[cursor].parent
  end while
  return cursor == 0
end fn

pub fn attribute(tree: dom_tree, id: i32, name: text) -> text
  if id >= 0 and id < tree.nodes.len() then
    for attr in tree.nodes[id].attrs
      if attr.name == name then return attr.value end if
    end for
  end if
  return ""
end fn

fn lookup(tree: dom_tree, id: i32, key: text) -> i32
  if attribute(tree, id, "id") == key then return id end if
  for child in tree.nodes[id].children
    let found = lookup(tree, child, key)
    if found >= 0 then return found end if
  end for
  return -1
end fn

pub fn element_by_id(tree: dom_tree, key: text) -> i32
  if key == "" then return -1 end if
  return lookup(tree, 0, key)
end fn

pub fn text_content(tree: dom_tree, id: i32) -> text
  if id < 0 or id >= tree.nodes.len() then return "" end if
  let item = tree.nodes[id]
  if item.tag == "#text" then return item.data end if
  let mut output = ""
  for child in item.children
    output = output + text_content(tree, child)
  end for
  return output
end fn

# Allocate before detaching anything. Failure preserves the original
# subtree. Empty text removes the children without creating a text node.
pub fn replace_text(tree: dom_tree, id: i32, value: text) -> Result<bool, text>
  if id <= 0 or id >= tree.nodes.len() or tree.nodes[id].tag == "#text" then
    return Result.Error("Expected an element.")
  end if
  if not valid_source(value) then return Result.Error("Invalid text content.") end if
  let item = tree.nodes[id]
  let mut fresh = -1
  if value != "" then
    let made = append_text_node(tree, id, value)
    if made.is_error() then return Result.Error(made.unwrap_error()) end if
    fresh = made.unwrap()
  end if
  for child in item.children
    if child != fresh then
      let removed = tree.nodes[child]
      removed.parent = -1
    end if
  end for
  item.children = []
  if fresh >= 0 then item.children.push(fresh) end if
  return Result.Ok(true)
end fn
