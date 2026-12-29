# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.html

import nil.std.core
import nil.std.text
import photon.engine.dom

# A forward-only tokenizer. The DOM's parent links are also the stack of
# open elements. No author-controlled input drives native call recursion.
struct html_cursor
  source: text
  pos: i32
  parent: i32
end struct

fn space_byte(b: i64) -> bool
  return b == 32 or b == 9 or b == 10 or b == 13
end fn

fn letter(b: i64) -> bool
  return (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
end fn

fn peek(c: html_cursor) -> i64
  return byte_at(c.source, c.pos as i64)
end fn

fn skip_spaces(c: html_cursor)
  while space_byte(peek(c))
    c.pos = c.pos + 1
  end while
end fn

fn read_name(c: html_cursor) -> text
  let start = c.pos
  let mut uppercase = false
  while c.pos < c.source.len()
    let b = peek(c)
    if b >= 65 and b <= 90 then uppercase = true end if
    if not letter(b) and (b < 48 or b > 57) and b != 45 and b != 46 and b != 58 and b != 95 then break end if
    c.pos = c.pos + 1
    if c.pos - start > 128 then return "" end if
  end while
  let name = c.source.substr(start, c.pos - start)
  return if uppercase then to_lower(name) else name end if
end fn

# Only a semicolon ends a reference. Unrecognized names and malformed
# numbers stay literal. Invalid scalars become U+FFFD before text conversion.
fn decode_reference(name: text) -> i32
  if name == "amp" or name == "AMP" then return 38 end if
  if name == "lt" or name == "LT" then return 60 end if
  if name == "gt" or name == "GT" then return 62 end if
  if name == "quot" or name == "QUOT" then return 34 end if
  if name == "apos" then return 39 end if
  if name == "nbsp" then return 160 end if
  if byte_at(name, 0) != 35 then return 0 end if
  let mut base = 10
  let mut i = 1
  if byte_at(name, 1) == 120 or byte_at(name, 1) == 88 then
    base = 16
    i = 2
  end if
  if i >= name.len() then return 0 end if
  let mut scalar = 0
  while i < name.len()
    let b = byte_at(name, i as i64) as i32
    let mut digit = -1
    if b >= 48 and b <= 57 then digit = b - 48 end if
    if b >= 65 and b <= 70 then digit = b - 55 end if
    if b >= 97 and b <= 102 then digit = b - 87 end if
    if digit < 0 or digit >= base then return 0 end if
    if scalar <= 1114111 then scalar = scalar * base + digit end if
    i = i + 1
  end while
  if scalar > 1114111 or (scalar >= 55296 and scalar <= 57343)
    or (scalar < 32 and scalar != 9 and scalar != 10 and scalar != 13)
    or scalar == 65534 or scalar == 65535 then return 65533 end if
  # HTML's legacy numeric references in the Windows-1252 range.
  # https://html.spec.whatwg.org/multipage/parsing.html#numeric-character-reference-end-state
  if scalar >= 128 and scalar <= 159 then
    let legacy = [8364, 129, 8218, 402, 8222, 8230, 8224, 8225, 710, 8240, 352, 8249, 338, 141, 381, 143,
      144, 8216, 8217, 8220, 8221, 8226, 8211, 8212, 732, 8482, 353, 8250, 339, 157, 382, 376]
    return legacy[scalar - 128]
  end if
  return scalar
end fn

# Emit directly into the destination byte buffer, without concatenating
# an ever-growing string for each individual character reference.
fn put_scalar(bytes: array<u8>, scalar: i32)
  if scalar < 128 then
    bytes.push(scalar as u8)
    return
  end if
  if scalar < 2048 then
    bytes.push((192 + scalar / 64) as u8)
  else
    if scalar < 65536 then
      bytes.push((224 + scalar / 4096) as u8)
    else
      bytes.push((240 + scalar / 262144) as u8)
      bytes.push((128 + (scalar / 4096) % 64) as u8)
    end if
    bytes.push((128 + (scalar / 64) % 64) as u8)
  end if
  bytes.push((128 + scalar % 64) as u8)
end fn

# Normalize literal CR and CRLF before resolving character references.
# Keep positions in the tokenizer relative to the original UTF-8 bytes.
fn decode_data(value: text, raw: bool) -> text
  let mut i = 0
  while i < value.len()
    let b = byte_at(value, i as i64)
    if b == 13 or (b == 38 and not raw) then break end if
    i = i + 1
  end while
  if i == value.len() then return value end if
  let bytes = to_bytes(value.substr(0, i))
  while i < value.len()
    let b = byte_at(value, i as i64)
    let mut decoded = 0
    if b == 13 then
      decoded = 10
      if byte_at(value, (i + 1) as i64) == 10 then i = i + 1 end if
    else if b == 38 and not raw then
      let mut stop = i + 1
      while stop < value.len()
        let next = byte_at(value, stop as i64)
        if next == 59 then
          decoded = decode_reference(value.substr(i + 1, stop - i - 1))
          if decoded != 0 then i = stop end if
          break
        end if
        if next != 35 and not letter(next) and (next < 48 or next > 57) then break end if
        stop = stop + 1
      end while
    end if
    if decoded == 0 then
      bytes.push(b as u8)
    else
      put_scalar(bytes, decoded)
    end if
    i = i + 1
  end while
  return from_bytes(bytes)
end fn

fn attribute_value(c: html_cursor) -> Result<text, text>
  let delimiter = peek(c)
  let quoted = delimiter == 34 or delimiter == 39
  if quoted then c.pos = c.pos + 1 end if
  let start = c.pos
  while c.pos < c.source.len()
    let b = peek(c)
    if quoted then
      if b == delimiter then break end if
    else
      if space_byte(b) or b == 62 then break end if
      if b == 34 or b == 39 or b == 60 or b == 61 or b == 96 then
        return Result.Error("Quote this attribute value.")
      end if
    end if
    c.pos = c.pos + 1
  end while
  let value = c.source.substr(start, c.pos - start)
  if quoted then
    if peek(c) != delimiter then return Result.Error("Unclosed attribute quote.") end if
    c.pos = c.pos + 1
  else
    if value == "" then return Result.Error("Missing attribute value.") end if
  end if
  return Result.Ok(decode_data(value, false))
end fn

fn void_tag(tag: text) -> bool
  return tag == "area" or tag == "base" or tag == "br" or tag == "col" or tag == "embed"
    or tag == "hr" or tag == "img" or tag == "input" or tag == "link" or tag == "meta"
    or tag == "source" or tag == "track" or tag == "wbr"
end fn

fn head_tag(tag: text) -> bool
  return tag == "title" or tag == "base" or tag == "link" or tag == "meta"
    or tag == "style" or tag == "script"
end fn

fn closes_paragraph(tag: text) -> bool
  return tag == "p" or tag == "div" or tag == "section" or tag == "article" or tag == "main"
    or tag == "h1" or tag == "h2" or tag == "h3" or tag == "h4" or tag == "h5" or tag == "h6"
    or tag == "ol" or tag == "ul" or tag == "li" or tag == "pre" or tag == "blockquote"
    or tag == "header" or tag == "footer" or tag == "hr" or tag == "nav" or tag == "aside"
end fn

fn close_tag(c: html_cursor, tree: dom_tree, tag: text)
  let mut node_id = c.parent
  while node_id != 0
    let item = tree.nodes[node_id]
    if item.tag == tag then
      c.parent = item.parent
      return
    end if
    if tag == "li" and (item.tag == "ul" or item.tag == "ol") then return end if
    node_id = item.parent
  end while
end fn

fn write_run(tree: dom_tree, parent_id: i32, value: text) -> text
  if value == "" then return "" end if
  let appended = append_text_node(tree, parent_id, value)
  if appended.is_error() then return appended.unwrap_error() end if
  return ""
end fn

# Only the matching end tag terminates raw text. Never tokenize apparent
# markup inside scripts, styles, titles or text areas as nested elements.
fn text_element(c: html_cursor, tree: dom_tree, id: i32, tag: text) -> text
  let start = c.pos
  while c.pos < c.source.len()
    if peek(c) == 60 and byte_at(c.source, (c.pos + 1) as i64) == 47 then
      let stop = c.pos
      c.pos = c.pos + 2
      if read_name(c) == tag then
        skip_spaces(c)
        if peek(c) == 62 then
          c.pos = c.pos + 1
          let raw = tag == "script" or tag == "style"
          return write_run(tree, id, decode_data(c.source.substr(start, stop - start), raw))
        end if
      end if
    else
      c.pos = c.pos + 1
    end if
  end while
  return "Unclosed " + tag + " element."
end fn

fn open_tag(c: html_cursor, tree: dom_tree) -> text
  let tag = read_name(c)
  if tag == "" then return "Expected an HTML tag name of at most 128 bytes." end if
  if tag == "svg" or tag == "math" or tag == "template" or tag == "plaintext"
    or tag == "iframe" or tag == "xmp" or tag == "noscript" or tag == "noembed" or tag == "noframes" then
    return "Unsupported HTML parsing context."
  end if
  let attrs: array<dom_attr> = []
  let mut count = 0
  while true
    let before = c.pos
    skip_spaces(c)
    if peek(c) == 62 then break end if
    if peek(c) == 47 and byte_at(c.source, (c.pos + 1) as i64) == 62 then
      if not void_tag(tag) then return "Only void elements support a self-closing slash." end if
      c.pos = c.pos + 1
      break
    end if
    if peek(c) < 0 then return "Unclosed start tag." end if
    if c.pos == before then return "Separate attributes with whitespace." end if
    if count >= 32 then return "An element can have at most 32 attributes." end if
    count = count + 1
    let name = read_name(c)
    if name == "" then return "Expected an attribute name of at most 128 bytes." end if
    let after_name = c.pos
    skip_spaces(c)
    let mut value = ""
    if peek(c) == 61 then
      c.pos = c.pos + 1
      skip_spaces(c)
      let parsed = attribute_value(c)
      if parsed.is_error() then return parsed.unwrap_error() end if
      value = parsed.unwrap()
    else
      c.pos = after_name
    end if
    let mut duplicate = false
    for entry in attrs
      if entry.name == name then duplicate = true end if
    end for
    if not duplicate then attrs.push(dom_attr { name: name, value: value }) end if
  end while
  c.pos = c.pos + 1
  if tree.nodes[c.parent].tag == "head" and not head_tag(tag) then close_tag(c, tree, "head") end if
  if closes_paragraph(tag) then close_tag(c, tree, "p") end if
  if tag == "li" then close_tag(c, tree, "li") end if
  let appended = append_element(tree, c.parent, tag, attrs)
  if appended.is_error() then return appended.unwrap_error() end if
  if void_tag(tag) then return "" end if
  if tag == "style" or tag == "script" or tag == "title" or tag == "textarea" then
    return text_element(c, tree, appended.unwrap(), tag)
  end if
  c.parent = appended.unwrap()
  return ""
end fn

fn declaration(c: html_cursor) -> text
  if c.pos + 2 <= c.source.len() and c.source.substr(c.pos, 2) == "--" then
    let stop = index_of_from(c.source, "-->", (c.pos + 2) as i64) as i32
    if stop < 0 then return "Unclosed HTML comment." end if
    c.pos = stop + 3
    return ""
  end if
  if read_name(c) != "doctype" or not space_byte(peek(c)) then return "Expected an HTML doctype or comment." end if
  skip_spaces(c)
  if read_name(c) != "html" then return "Expected the HTML doctype." end if
  skip_spaces(c)
  if peek(c) != 62 then return "Unsupported HTML doctype." end if
  c.pos = c.pos + 1
  return ""
end fn

fn markup_at(c: html_cursor) -> bool
  if peek(c) != 60 then return false end if
  let next = byte_at(c.source, (c.pos + 1) as i64)
  return next == 33 or next == 47 or next == 63 or letter(next)
end fn

fn next_token(c: html_cursor, tree: dom_tree) -> text
  if not markup_at(c) then
    let start = c.pos
    while c.pos < c.source.len() and not markup_at(c)
      c.pos = c.pos + 1
    end while
    let value = decode_data(c.source.substr(start, c.pos - start), false)
    # Whitespace (including decoded whitespace) belongs to the head.
    # The first visible character implies its omitted end tag.
    if tree.nodes[c.parent].tag == "head" then
      let mut offset = 0
      while offset < value.len() and space_byte(byte_at(value, offset as i64))
        offset = offset + 1
      end while
      if offset < value.len() then
        let issue = write_run(tree, c.parent, value.substr(0, offset))
        if issue != "" then return issue end if
        close_tag(c, tree, "head")
        return write_run(tree, c.parent, value.substr(offset, value.len() - offset))
      end if
    end if
    return write_run(tree, c.parent, value)
  end if
  c.pos = c.pos + 1
  if peek(c) == 33 then
    c.pos = c.pos + 1
    return declaration(c)
  end if
  if peek(c) == 47 then
    c.pos = c.pos + 1
    if not letter(peek(c)) then return "Expected an end tag name." end if
    let tag = read_name(c)
    if tag == "" then return "End tag exceeds 128 bytes." end if
    skip_spaces(c)
    if peek(c) != 62 then return "Expected the end of a closing tag." end if
    c.pos = c.pos + 1
    close_tag(c, tree, tag)
    return ""
  end if
  if peek(c) == 63 then return "Unsupported processing instruction." end if
  return open_tag(c, tree)
end fn

pub fn parse_html(source: text) -> Result<dom_tree, text>
  if source.len() > 65536 then return Result.Error("HTML exceeds 65,536 bytes.") end if
  if not valid_source(source) then return Result.Error("Expected valid UTF-8 HTML text.") end if
  let tree = new_tree()
  let c = html_cursor { source: source, pos: 0, parent: 0 }
  if byte_at(source, 0) == 239 and byte_at(source, 1) == 187 and byte_at(source, 2) == 191 then
    c.pos = 3
  end if
  let mut tokens = 0
  while c.pos < source.len()
    if tokens == 4096 then return Result.Error("HTML exceeds 4,096 tokens.") end if
    let start = c.pos
    let issue = next_token(c, tree)
    if issue != "" then return Result.Error("HTML at byte " + Convert.i32_to_text(start) + " — " + issue) end if
    if c.pos <= start then return Result.Error("HTML tokenizer did not advance.") end if
    tokens = tokens + 1
  end while
  return Result.Ok(tree)
end fn
