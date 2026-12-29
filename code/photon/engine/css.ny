# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.css

import nil.std.core
import nil.std.text
import photon.engine.dom

# Paint receives only normalized colors, fixed display kinds and bounded
# dimensions. An empty background is transparent.
pub struct box_style
  display: text
  color: text
  background: text
  size: i32
  bold: bool
  margin: i32
  padding: i32
  percent: i32
end struct

# A rule records only successfully parsed declarations. Keeping unspecified
# properties separate preserves lower-specificity declarations and inheritance.
struct declarations
  display: text
  color: text
  background: text
  size: i32
  weight: i32
  margin: i32
  padding: i32
  percent: i32
end struct

fn empty_declarations() -> declarations
  return declarations {
    display: "", color: "", background: "", size: -1, weight: -1, margin: -1, padding: -1, percent: -1
  }
end fn

struct style_rule
  name: text
  values: declarations
end struct

# Within a bucket, later declarations override earlier ones. Always apply
# element rules before classes, then IDs, then the element's style attribute.
struct style_sheet
  tags: array<style_rule>
  classes: array<style_rule>
  ids: array<style_rule>
  bytes: i32
end struct

const sheet_limit: i32 = 16384
const rule_limit: i32 = 128
const over_budget: text = "CSS exceeds the page engine's style budget."

fn color_value(value: text) -> text
  if value == "black" then return "#000000" end if
  if value == "white" then return "#ffffff" end if
  if value == "red" then return "#ff0000" end if
  if value == "green" then return "#008000" end if
  if value == "blue" then return "#0000ff" end if
  if value == "gray" or value == "grey" then return "#808080" end if
  if value == "yellow" then return "#ffff00" end if
  if value == "orange" then return "#ffa500" end if
  if value == "purple" then return "#800080" end if
  if value == "navy" then return "#000080" end if
  if value == "teal" then return "#008080" end if
  if value.len() != 4 and value.len() != 7 then return "" end if
  if not starts_with(value, "#") then return "" end if
  let mut out = "#"
  let mut i = 1
  while i < value.len()
    let digit = value.substr(i, 1)
    if not contains("0123456789abcdef", digit) then return "" end if
    out = out + digit
    if value.len() == 4 then out = out + digit end if
    i = i + 1
  end while
  return out
end fn

fn pixels(value: text) -> i32
  if value == "0" then return 0 end if
  if value.len() < 3 or value.len() > 5 or not ends_with(value, "px") then return -1 end if
  let mut n = 0
  let mut i = 0
  while i < value.len() - 2
    let digit = byte_at(value, i as i64) as i32 - 48
    if digit < 0 or digit > 9 then return -1 end if
    n = 10 * n + digit
    i = i + 1
  end while
  return n
end fn

fn declare_style(values: declarations, pair: text)
  let colon = index_of(pair, ":") as i32
  if colon < 1 then return end if
  let key_name = to_lower(trim(pair.substr(0, colon)))
  let value = to_lower(trim(pair.substr(colon + 1, pair.len() - colon - 1)))
  if key_name == "color" or key_name == "background" or key_name == "background-color" then
    let rgb = color_value(value)
    if key_name == "color" then
      if rgb != "" then values.color = rgb end if
    else if value == "transparent" then
      values.background = "transparent"
    else if rgb != "" then
      values.background = rgb
    end if
  else if key_name == "width" then
    if value == "auto" then
      values.percent = 0
    else if ends_with(value, "%") and value.len() >= 2 and value.len() <= 4 then
      let n = pixels(value.substr(0, value.len() - 1) + "px")
      if n >= 1 and n <= 100 then values.percent = n end if
    end if
  else if key_name == "display" then
    if value == "none" or value == "block" or value == "inline" then values.display = value end if
  else if key_name == "font-weight" then
    if value == "normal" or value == "400" then values.weight = 0 end if
    if value == "bold" or value == "700" then values.weight = 1 end if
  else if key_name == "font-size" or key_name == "margin" or key_name == "padding" then
    let n = pixels(value)
    if key_name == "font-size" and n >= 8 and n <= 72 then values.size = n end if
    if key_name == "margin" and n >= 0 and n <= 64 then values.margin = n end if
    if key_name == "padding" and n >= 0 and n <= 64 then values.padding = n end if
  end if
end fn

# Only single ASCII tag, class and ID selectors are recognized. Unsupported
# selectors invalidate their whole comma-separated list.
fn selector_name(name: text) -> bool
  if name == "" or name.len() > 64 then return false end if
  let mut i = 0
  while i < name.len()
    let c = byte_at(name, i as i64)
    if not ((c >= 97 and c <= 122) or (c >= 65 and c <= 90) or c == 45 or c == 95
        or (i > 0 and c >= 48 and c <= 57)) then return false end if
    i = i + 1
  end while
  return true
end fn

fn add_rules(sheet: style_sheet, group: text, values: declarations) -> bool
  if group == "" then return true end if
  let parts = split(group, ",")
  let mut i = 0
  while i < parts.length()
    let token = trim(parts.items[i])
    let key = if starts_with(token, ".") or starts_with(token, "#") then
      token.substr(1, token.len() - 1)
    else token end if
    if not selector_name(key) then return true end if
    i = i + 1
  end while
  if sheet.tags.len() + sheet.classes.len() + sheet.ids.len() + parts.length() > rule_limit then return false end if
  i = 0
  while i < parts.length()
    let token = trim(parts.items[i])
    if starts_with(token, "#") then
      sheet.ids.push(style_rule { name: token.substr(1, token.len() - 1), values: values })
    else if starts_with(token, ".") then
      sheet.classes.push(style_rule { name: token.substr(1, token.len() - 1), values: values })
    else
      sheet.tags.push(style_rule { name: to_lower(token), values: values })
    end if
    i = i + 1
  end while
  return true
end fn

# Scan separators once. A quoted string or function makes the declaration
# unsupported. Skip its inner punctuation so it cannot introduce a new rule.
# Nested blocks (including conditional at-rules) never enter the cascade.
fn parse_css(sheet: style_sheet, source: text, inline_mode: bool) -> Result<declarations, text>
  sheet.bytes = sheet.bytes + source.len()
  if sheet.bytes > sheet_limit then return Result.Error(over_budget) end if
  let mut values = empty_declarations()
  let mut group = ""
  let mut depth = if inline_mode then 1 else 0 end if
  let mut parentheses = 0
  let mut quote: i64 = 0
  let mut start = 0
  let mut prefix = ""
  let mut supported = true
  let mut i = 0
  while i <= source.len()
    let mut c = byte_at(source, i as i64)
    if i == source.len() then c = if inline_mode then 59 else 125 end if end if
    if c == 92 then
      supported = false
      i = i + 1
    else if quote != 0 then
      if c == quote then quote = 0 end if
    else if c == 34 or c == 39 then
      quote = c
      supported = false
    else if c == 47 and byte_at(source, (i + 1) as i64) == 42 then
      let stop = index_of_from(source, "*/", (i + 2) as i64) as i32
      if stop < 0 then break end if
      if supported and prefix.len() + i - start <= 512 then
        prefix = prefix + source.substr(start, i - start) + " "
      else
        supported = false
      end if
      i = stop + 1
      start = i + 1
    else if c == 40 or c == 91 then
      parentheses = parentheses + 1
      supported = false
    else if c == 41 or c == 93 then
      if parentheses > 0 then parentheses = parentheses - 1 end if
      supported = false
    else if parentheses == 0 and (c == 123 or c == 125 or c == 59) then
      let mut part = ""
      if supported and prefix.len() + i - start <= 512 then
        part = trim(prefix + source.substr(start, i - start))
      end if
      if c == 123 then
        if depth == 0 then
          group = part
          values = empty_declarations()
        end if
        depth = depth + 1
      else
        if depth == 1 then declare_style(values, part) end if
        if c == 125 then
          if inline_mode and depth == 1 then break end if
          if depth == 1 and not add_rules(sheet, group, values) then return Result.Error(over_budget) end if
          if depth > 0 then depth = depth - 1 end if
        end if
      end if
      start = i + 1
      prefix = ""
      supported = true
    end if
    i = i + 1
  end while
  return Result.Ok(values)
end fn

fn apply_style(style: box_style, values: declarations)
  if values.color != "" then style.color = values.color end if
  if values.background != "" then
    style.background = if values.background == "transparent" then "" else values.background end if
  end if
  if values.display != "" then style.display = values.display end if
  if values.size >= 0 then style.size = values.size end if
  if values.weight >= 0 then style.bold = values.weight == 1 end if
  if values.margin >= 0 then style.margin = values.margin end if
  if values.percent >= 0 then style.percent = values.percent end if
  if values.padding >= 0 then style.padding = values.padding end if
end fn

fn defaults(tag: text, parent: box_style) -> box_style
  let style = box_style {
    display: "inline", color: parent.color, size: parent.size, bold: parent.bold,
    background: "", margin: 0, padding: 0, percent: 0
  }
  if tag == "#text" then return style end if
  if tag == "#document" or tag == "html" or tag == "body" or tag == "p" or tag == "div"
    or tag == "section" or tag == "header" or tag == "footer" or tag == "main" or tag == "article"
    or tag == "aside" or tag == "nav" or tag == "blockquote" or tag == "pre" or tag == "ol"
    or tag == "ul" or tag == "li" or tag == "figure" or tag == "figcaption" or tag == "hr" then
    style.display = "block"
  end if
  if tag == "body" then
    style.margin = 8
    style.background = "#ffffff"
  else if tag == "p" or tag == "blockquote" or tag == "pre" then
    style.margin = 8
  else if tag == "strong" or tag == "b" then
    style.bold = true
  else if tag == "a" then
    style.color = "#0645ad"
  else if tag.len() == 2 and starts_with(tag, "h") then
    let level = byte_at(tag, 1) as i32 - 49
    if level >= 0 and level < 6 then
      let sizes = [32, 24, 20, 16, 14, 12]
      style.display = "block"
      style.size = sizes[level]
      style.margin = 10
      style.bold = true
    end if
  end if
  return style
end fn

fn hidden_node(node: dom_node) -> bool
  let tag = node.tag
  if tag == "head" or tag == "script" or tag == "style" or tag == "title" or tag == "meta"
    or tag == "base" or tag == "link" or tag == "template" then return true end if
  for item in node.attrs
    if item.name == "hidden" then return true end if
  end for
  return false
end fn

# A detached sheet, inert template or unsupported media/type contributes
# no rules. Read sheet text after script mutations, in document order.
fn active_sheet(tree: dom_tree, id: i32) -> bool
  if not attached(tree, id) then return false end if
  let kind = trim(attribute(tree, id, "type"))
  let media = trim(attribute(tree, id, "media"))
  if kind.len() > 8 or (kind != "" and to_lower(kind) != "text/css") then return false end if
  if media.len() > 6 or (media != "" and to_lower(media) != "all" and to_lower(media) != "screen") then return false end if
  let mut parent = tree.nodes[id].parent
  while parent > 0
    if tree.nodes[parent].tag == "template" then return false end if
    parent = tree.nodes[parent].parent
  end while
  return true
end fn

pub fn compute_styles(tree: dom_tree) -> Result<array<box_style>, text>
  let sheet = style_sheet { tags: [], classes: [], ids: [], bytes: 0 }
  let mut i = 0
  while i < tree.nodes.len()
    if tree.nodes[i].tag == "style" and active_sheet(tree, i) then
      let parsed = parse_css(sheet, text_content(tree, i), false)
      if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
    end if
    i = i + 1
  end while

  # DOM indices are append-only. A child's parent has already been styled.
  let root = box_style {
    display: "block", color: "#000000", background: "", size: 16, bold: false, margin: 0, padding: 0, percent: 0
  }
  let styles: array<box_style> = []
  # Class selectors add a cross product of rules and whitespace-separated
  # tokens. Limit it across the document before scanning any list of rules.
  let mut class_budget = 131072
  i = 0
  while i < tree.nodes.len()
    let node = tree.nodes[i]
    if node.parent >= i then return Result.Error("Invalid DOM parent in cascade.") end if
    let parent = if node.parent < 0 then root else styles[node.parent] end if
    let style = defaults(node.tag, parent)
    if parent.display == "none" or (i != 0 and node.parent < 0) or hidden_node(node) then
      style.display = "none"
    else if node.tag != "#text" and i != 0 then
      for rule in sheet.tags
        if rule.name == node.tag then apply_style(style, rule.values) end if
      end for
      if sheet.classes.len() > 0 then
        let classes = attribute(tree, i, "class")
        if classes.len() > 1024 then return Result.Error(over_budget) end if
        let tokens = split_whitespace(classes)
        class_budget = class_budget - sheet.classes.len() * tokens.length()
        if tokens.length() > 64 or class_budget < 0 then return Result.Error(over_budget) end if
        for rule in sheet.classes
          let mut index = 0
          while index < tokens.length()
            if rule.name == tokens.items[index] then
              apply_style(style, rule.values)
              break
            end if
            index = index + 1
          end while
        end for
      end if
      if sheet.ids.len() > 0 then
        let key = attribute(tree, i, "id")
        for rule in sheet.ids
          if key == rule.name then apply_style(style, rule.values) end if
        end for
      end if
      let inline_css = attribute(tree, i, "style")
      if inline_css != "" then
        let parsed = parse_css(sheet, inline_css, true)
        if parsed.is_error() then return Result.Error(parsed.unwrap_error()) end if
        apply_style(style, parsed.unwrap())
      end if
    end if
    styles.push(style)
    i = i + 1
  end while
  return Result.Ok(styles)
end fn
