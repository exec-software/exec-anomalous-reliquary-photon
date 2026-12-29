# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_css

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.css

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn add_sheet(tree: dom_tree, parent: i32, source: text)
  let sheet = append_element(tree, parent, "style", []).unwrap()
  let content = append_text_node(tree, sheet, source).unwrap()
end fn

fn limits()
  let oversized = new_tree()
  let body = append_element(oversized, 0, "body", [dom_attr { name: "style", value: "margin:1px" }]).unwrap()
  add_sheet(oversized, 0, repeat(" ", 16384))
  check(compute_styles(oversized).is_error(), "inline and embedded CSS share a byte budget")
  let many = new_tree()
  add_sheet(many, 0, repeat("p { color:red }", 128))
  check(compute_styles(many).is_ok(), "selector limit is inclusive")
  add_sheet(many, 0, "h2 { color:red }")
  check(compute_styles(many).is_error(), "selector count")
  let crowded = new_tree()
  add_sheet(crowded, 0, ".note { color:purple }")
  let crowded_id = append_element(crowded, 0, "p", [dom_attr { name: "class", value: repeat("note ", 65) }]).unwrap()
  check(compute_styles(crowded).is_error(), "class token limit")
end fn

fn isolated_values()
  let tree = new_tree()
  let section = append_element(tree, 0, "section", []).unwrap()
  let caption = append_element(tree, section, "span", [dom_attr { name: "class", value: "Alpha" }]).unwrap()
  let hidden = append_element(tree, section, "div", []).unwrap()
  let child = append_text_node(tree, hidden, "No display").unwrap()
  let secret = append_element(tree, section, "p", [dom_attr { name: "hidden", value: "" }]).unwrap()
  let template_id = append_element(tree, 0, "template", []).unwrap()
  add_sheet(tree, template_id, "span { display:none }")
  let media = append_element(tree, 0, "style", [dom_attr { name: "media", value: "print" }]).unwrap()
  let media_text = append_text_node(tree, media, "section { display:none }").unwrap()
  add_sheet(tree, 0, "section, span { margin:12px; color:navy; background:#def }"
    + "section { /* old */ MARGIN /**/: 64PX; padding: -1px; color: url(test;color:red;); font-size:999px }"
    + "@media print { span { color:red } } div { display:none } script {display:block; color:red}"
    + ".alpha { color:orange } span { background:transparent; color:bogus; color:#t00; padding:65px }"
    + "p { display:block } span { content:';color:red;'; margin:0; font-size:8px; font-size:7px }")
  let result = compute_styles(tree).unwrap()
  check(result[section].margin == 64 and result[section].padding == 0 and result[section].size == 16, "bounded dimensions")
  check(result[section].color == "#000080" and result[section].background == "#ddeeff", "invalid declarations are ignored")
  check(result[caption].display == "inline" and result[caption].color == "#000080" and result[caption].background == "", "nested rules, quoted strings, media and case sensitivity")
  check(result[caption].margin == 0 and result[caption].padding == 0 and result[caption].size == 8, "pixel limits")
  check(result[child].display == "none" and result[secret].display == "none", "hidden subtrees")
  let junk = append_element(tree, 0, "div", []).unwrap()
  add_sheet(tree, junk, "span { display:none }")
  check(compute_styles(tree).unwrap()[caption].display == "none", "attached sheet")
  let removed = replace_text(tree, junk, "").unwrap()
  check(compute_styles(tree).unwrap()[caption].display == "inline", "detached sheet")
end fn

fn main() -> i32
  let tree = new_tree()
  let head = append_element(tree, 0, "head", []).unwrap()
  add_sheet(tree, head, "#lead {color:#FcA; font-weight:700} p {color:red; padding: 3px} .callout { padding:5px }")
  let body = append_element(tree, 0, "body", []).unwrap()
  let h1 = append_element(tree, body, "h1", []).unwrap()
  let para = append_element(tree, body, "p", [
    dom_attr {name: "id", value: "lead"},
    dom_attr {name: "class", value: "other\tcallout"},
    dom_attr {name: "style", value: "font-size:20px; padding:4px; margin:0; font-weight:normal"}
  ]).unwrap()
  let strong = append_element(tree, para, "strong", []).unwrap()
  let word = append_text_node(tree, strong, "Text").unwrap()
  let note = append_element(tree, body, "p", [dom_attr {name: "class", value: "callout"}]).unwrap()
  add_sheet(tree, head, "/* note */ .callout {padding:7px; background-color:#ABCDEF} P{padding:2px; color:blue; color:#zzf}")
  let results = compute_styles(tree).unwrap()
  check(results.len() == tree.nodes.len(), "missing computed style")
  check(results[head].display == "none" and results[2].display == "none", "metadata is hidden")
  check(results[body].margin == 8 and results[body].background == "#ffffff", "body defaults")
  check(results[h1].display == "block" and results[h1].bold and results[h1].size == 32, "heading defaults")
  check(results[para].color == "#ffccaa" and results[para].background == "#abcdef", "ID overrides tag")
  check(results[para].size == 20 and results[para].padding == 4 and results[para].margin == 0 and not results[para].bold, "inline style")
  check(results[word].color == "#ffccaa" and results[word].size == 20 and results[word].bold, "inheritance")
  check(results[word].background == "" and results[word].padding == 0 and results[word].display == "inline", "non-inherited values")
  check(results[note].padding == 7 and results[note].color == "#0000ff", "class specificity and source order")
  isolated_values()
  limits()
  writeln("Photon CSS checks passed")
  return 0
end fn
