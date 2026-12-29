# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_dom

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn main() -> i32
  let tree = new_tree()
  let attrs = [dom_attr { name: "id", value: "ref" }]
  let first = append_element(tree, 0, "p", []).unwrap()
  let second = append_element(tree, 0, "p", attrs).unwrap()
  let inner = append_element(tree, first, "span", attrs).unwrap()
  let leaf = append_text_node(tree, inner, "A").unwrap()
  let next = append_text_node(tree, first, "B").unwrap()
  check(text_content(tree, first) == "AB", "descendant text")
  check(element_by_id(tree, "ref") == inner, "tree order")
  check(replace_text(tree, first, "<b>literal</b>").is_ok(), "set text")
  check(text_content(tree, first) == "<b>literal</b>" and tree.nodes[first].children.len() == 1, "literal text")
  check(element_by_id(tree, "ref") == second and not attached(tree, leaf), "detached descendant")
  check(text_content(tree, inner) == "A" and not attached(tree, next), "stable detached nodes")
  check(replace_text(tree, first, "").is_ok() and tree.nodes[first].children.len() == 0, "empty replacement")
  check(append_text_node(tree, leaf, "invalid").is_error(), "invalid text parent")
  check(valid_source("λ 🌑\n") and not valid_source(from_byte(237) + from_byte(160) + from_byte(128)), "UTF-8")
  check(not valid_source(from_byte(194)) and not valid_source(from_byte(1)), "bad document bytes")
  check(not valid_source(from_byte(244) + from_byte(144) + from_byte(128) + from_byte(128)), "invalid scalar")
  let full = new_tree()
  let el = append_element(full, 0, "p", []).unwrap()
  while full.nodes.len() < 1024
    let ok = append_text_node(full, el, "x").unwrap()
  end while
  check(replace_text(full, el, "y").is_error() and full.nodes[el].children.len() == 1022, "atomic limit")
  writeln("Photon DOM identity, mutation and limits passed")
  return 0
end fn
