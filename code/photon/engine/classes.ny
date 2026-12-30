# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.classes

import nil.std.core
import nil.std.text
import photon.engine.dom

const class_limit: text = "A class attribute can have at most 1,024 bytes and 64 tokens."

fn class_space(value: text, at: i32) -> bool
  let b = byte_at(value, at as i64)
  return b == 32 or b == 9 or b == 10 or b == 12 or b == 13
end fn

# CSS and the DOM use the same separators. Keep duplicates here so that
# repeated names count against the input and selector comparison budgets.
pub fn class_tokens(value: text) -> Result<array<text>, text>
  if value.len() > 1024 then return Result.Error(class_limit) end if
  let tokens: array<text> = []
  let mut i = 0
  while i < value.len()
    if class_space(value, i) then
      i = i + 1
      continue
    end if
    if tokens.len() >= 64 then return Result.Error(class_limit) end if
    let start = i
    while i < value.len() and not class_space(value, i)
      i = i + 1
    end while
    tokens.push(value.substr(start, i - start))
  end while
  return Result.Ok(tokens)
end fn

# Build a fresh attribute list. A failed write must not change the element
# or another node built with the same input array.
pub fn set_class_name(tree: dom_tree, id: i32, value: text) -> Result<bool, text>
  if id <= 0 or id >= tree.nodes.len() or tree.nodes[id].tag == "#text" then
    return Result.Error("Expected an element.")
  end if
  if class_tokens(value).is_error() then return Result.Error(class_limit) end if
  if not valid_source(value) then return Result.Error("Invalid class value.") end if
  let attrs: array<dom_attr> = []
  let replacement = dom_attr { name: "class", value: value }
  let mut found = false
  for attr in tree.nodes[id].attrs
    if attr.name == "class" then
      if not found then attrs.push(replacement) end if
      found = true
    else
      attrs.push(attr)
    end if
  end for
  if not found then
    if attrs.len() >= 32 then return Result.Error("An element can have at most 32 attributes.") end if
    attrs.push(replacement)
  end if
  tree.nodes[id].attrs = attrs
  return Result.Ok(true)
end fn

fn includes_name(names: array<text>, name: text) -> bool
  for token in names
    if token == name then return true end if
  end for
  return false
end fn

fn single_class(name: text) -> bool
  if name.len() < 1 or name.len() > 1024 or not valid_source(name) then return false end if
  let mut i = 0
  while i < name.len()
    if class_space(name, i) then return false end if
    i = i + 1
  end while
  return true
end fn

pub fn class_arity(method: text, count: i32) -> bool
  if method == "add" or method == "remove" then return count >= 1 and count <= 8 end if
  if method == "toggle" then return count == 1 or count == 2 end if
  if method == "replace" then return count == 2 end if
  return method == "contains" and count == 1
end fn

# Read after argument evaluation. A forced toggle with unchanged membership
# and a failed replace leave the exact spelling of className untouched.
pub fn apply_classes(tree: dom_tree, id: i32, method: text, names: array<text>, force: Option<bool>) -> Result<bool, text>
  if not class_arity(method, names.len() as i32) or (method == "toggle" and names.len() != 1) then
    return Result.Error("Unexpected classList arguments.")
  end if
  let raw = attribute(tree, id, "class")
  let parsed = class_tokens(raw)
  if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
  let tokens = parsed.unwrap()
  let present = includes_name(tokens, names[0])
  if method == "contains" then return Result.Ok(present) end if
  for name in names
    if not single_class(name) then return Result.Error("Expected a nonempty class without whitespace.") end if
  end for
  let mut action = method
  if method == "toggle" then
    let enable = force.unwrap_or(not present)
    if enable == present then return Result.Ok(present) end if
    action = if enable then "add" else "remove" end if
  else if method == "replace" and not present then
    return Result.Ok(false)
  end if

  # Replace at the first occurrence of either name. Deduplicate only on
  # serialization so contains, like className, is a pure read.
  let output: array<text> = []
  for token in tokens
    if action == "remove" and includes_name(names, token) then continue end if
    let mut value = token
    if action == "replace" and token == names[0] then value = names[1] end if
    if not includes_name(output, value) then output.push(value) end if
  end for
  if action == "add" then
    for name in names
      if not includes_name(output, name) then output.push(name) end if
    end for
  end if
  if output.len() > 64 then return Result.Error(class_limit) end if
  let mut result = ""
  for part in output
    if result != "" then result = result + " " end if
    if part.len() > 1024 - result.len() then return Result.Error(class_limit) end if
    result = result + part
  end for
  if result != raw then
    let changed = set_class_name(tree, id, result)
    if changed.is_error() then return Result.Error(changed.unwrap_error()) end if
  end if
  return Result.Ok(action != "remove")
end fn
