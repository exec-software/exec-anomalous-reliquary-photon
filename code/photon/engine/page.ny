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
end struct

# Only original inline sources can execute. Capture them before the first
# mutation so a textContent assignment cannot supply code to a later tag.
fn run_scripts(tree: dom_tree) -> text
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
      let outcome = execute_script(tree, scripts[index])
      if outcome.is_error() then
        return "Script " + Convert.i32_to_text(index + 1) + " — " + outcome.unwrap_error()
      end if
    end if
    index = index + 1
  end while
  return ""
end fn

# Build in private. A failed parse, script or cascade publishes nothing.
# Reflow can reuse this result without running a script a second time.
pub fn prepare_page(source: text, scripts: bool) -> Result<styled_page, text>
  let parsed = parse_html(source)
  if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
  let tree = parsed.unwrap()
  if scripts then
    let issue = run_scripts(tree)
    if issue != "" then return Result.Error(issue) end if
  end if
  let styled = compute_styles(tree)
  if styled.is_error() then return Result.Error(styled.unwrap_error()) end if
  return Result.Ok(styled_page { tree: tree, styles: styled.unwrap() })
end fn
