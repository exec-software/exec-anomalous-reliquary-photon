# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.page

import nil.std.core
import nil.std.text
import photon.engine.dom
import photon.engine.html
import photon.engine.javascript
import photon.engine.css

pub struct styled_page
  tree: dom_tree
  styles: array<box_style>
  listeners: array<js_listener>
  click_path: array<bool>
end struct

# Only original inline sources can execute. Capture them before the first
# mutation so a textContent assignment cannot supply code to a later tag.
fn run_scripts(tree: dom_tree, listeners: array<js_listener>) -> text
  let scripts: array<text> = []
  let ids: array<i32> = []
  let mut total = 0
  let mut id = 1
  while id < tree.nodes.len()
    let item = tree.nodes[id]
    if item.tag == "script" then
      let kind = to_lower(trim(attribute(tree, id, "type")))
      if kind == "module" then return "JavaScript modules are unsupported." end if
      if kind == "" or kind == "text/javascript" or kind == "application/javascript" then
        for attr in item.attrs
          if attr.name == "src" then return "External scripts are unsupported." end if
        end for
        let source = text_content(tree, id)
        total = total + source.len()
        if scripts.len() >= 8 or total > 8192 then return "The page exceeds its inline script budget." end if
        scripts.push(source)
        ids.push(id)
      end if
    end if
    id = id + 1
  end while
  let mut index = 0
  while index < scripts.len()
    if attached(tree, ids[index]) then
      let outcome = register_script(tree, scripts[index], listeners)
      if outcome.is_error() then
        return "Script " + Convert.i32_to_text(index + 1) + " — " + outcome.unwrap_error()
      end if
    end if
    index = index + 1
  end while
  return ""
end fn

# Registration ends before layout. Elements can detach, but never move
# or acquire a new parent, and text replacements cannot add buttons.
# Mark each path once in parent-first order instead of searching up to
# 48 levels of listeners for every button on every reflow.
fn index_clicks(tree: dom_tree, listeners: array<js_listener>) -> array<bool>
  let active: array<bool> = []
  if listeners.len() == 0 then return active end if
  for node in tree.nodes
    active.push(false)
  end for
  for listener in listeners
    active[listener.target] = true
  end for
  let mut id = 1
  while id < tree.nodes.len()
    let parent = tree.nodes[id].parent
    if parent > 0 and active[parent] then active[id] = true end if
    id = id + 1
  end while
  return active
end fn

# Build in private. A failed parse, script or cascade publishes nothing.
# Reflow can reuse this result without running a script a second time.
pub fn prepare_page(source: text, scripts: bool) -> Result<styled_page, text>
  let parsed = parse_html(source)
  if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
  let tree = parsed.unwrap()
  let listeners: array<js_listener> = []
  if scripts then
    let issue = run_scripts(tree, listeners)
    if issue != "" then return Result.Error(issue) end if
  end if
  let styled = compute_styles(tree)
  if styled.is_error() then return Result.Error(styled.unwrap_error()) end if
  return Result.Ok(styled_page {
    tree: tree, styles: styled.unwrap(), listeners: listeners, click_path: index_clicks(tree, listeners)
  })
end fn

# Disabled is a boolean HTML attribute. Even disabled="false" disables it.
pub fn has_click(doc: styled_page, id: i32) -> bool
  if id < 1 or id >= doc.click_path.len() or not doc.click_path[id]
    or id >= doc.styles.len() or doc.tree.nodes[id].tag != "button"
    or doc.styles[id].display == "none" or not attached(doc.tree, id) then return false end if
  for attr in doc.tree.nodes[id].attrs
    if attr.name == "disabled" then return false end if
  end for
  return true
end fn

# Delivery is synchronous inside a private worker. Recompute the cascade
# once, after all handlers, so rejected changes never produce a frame.
pub fn click_button(doc: styled_page, id: i32) -> Result<bool, text>
  if not has_click(doc, id) then return Result.Ok(false) end if
  let issue = dispatch_click(doc.tree, doc.listeners, id)
  if issue != "" then return Result.Error(issue) end if
  let styled = compute_styles(doc.tree)
  if styled.is_error() then return Result.Error(styled.unwrap_error()) end if
  doc.styles = styled.unwrap()
  return Result.Ok(true)
end fn
