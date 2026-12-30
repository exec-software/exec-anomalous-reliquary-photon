# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_events

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.page
import photon.engine.layout

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn open_page(source: text) -> styled_page
  let result = prepare_page(source, true)
  if result.is_error() then panic(result.unwrap_error()) end if
  return result.unwrap()
end fn

fn markup(script: text) -> text
  return "<button id='run'>Press</button><p id='out'>Start</p><script>"
    + "const b = document.getElementById('run');const out = document.getElementById('out');"
    + script + "</script>"
end fn

fn listener(body: text) -> text
  return "b.addEventListener('click', () => {" + body + "});"
end fn

fn click(doc: styled_page, target: i32)
  let result = click_button(doc, target)
  if result.is_error() then panic(result.unwrap_error()) end if
  check(result.unwrap(), "Missed registered button")
end fn

fn closures()
  let source = markup("let n = 3;" + listener("let step = 1; step = step + 1; n = n + step; out.textContent = 'Count ' + n;")
    + listener("const n = '!'; out.textContent = out.textContent + n") + "n = 5;")
  let doc = open_page(source)
  let run = element_by_id(doc.tree, "run")
  let out = element_by_id(doc.tree, "out")
  check(text_content(doc.tree, out) == "Start" and has_click(doc, run), "Eager handler")
  check(not has_click(doc, out) and not has_click(doc, -1) and not has_click(doc, 5000), "Bad target")
  click(doc, run)
  check(text_content(doc.tree, out) == "Count 7!", "Capture, shadowing or order")
  check(doc.styles.len() == doc.tree.nodes.len(), "Missing computed text style")
  check(layout_page(doc.tree, doc.styles, 160).is_ok() and layout_page(doc.tree, doc.styles, 800).is_ok(), "Reflow")
  click(doc, run)
  check(text_content(doc.tree, out) == "Count 9!", "Local or outer lifetime")
  let other = open_page(source)
  click(other, run)
  check(text_content(other.tree, out) == "Count 7!", "Shared state between pages")
  let quiet = prepare_page(source, false).unwrap()
  check(not has_click(quiet, run) and not click_button(quiet, run).unwrap(), "Enabled events without scripts")
  check(text_content(quiet.tree, out) == "Start", "Inactive handler changed text")
end fn

fn dispatch_order()
  let source = markup(listener("n = n + 1;") + "let n = 0;" + listener("out.textContent = n;"))
    + "<script>let n = 90; const x = document.getElementById('out');"
    + "document.getElementById('run').addEventListener(\"click\",()=>{ n = n + 1; x.textContent = x.textContent + ':' + n })</script>"
  let doc = open_page(source)
  let run = element_by_id(doc.tree, "run")
  let out = element_by_id(doc.tree, "out")
  click(doc, run)
  check(text_content(doc.tree, out) == "1:91", "Late declaration or script isolation")
  click(doc, run)
  check(text_content(doc.tree, out) == "2:92", "Lost lexical environment")

  let styled = open_page("<style id='css'>p {color:#123}</style>" + markup(
    listener("document.getElementById('css').textContent = 'p {color:#abc}'; out.textContent = '}</p>';")))
  let p = element_by_id(styled.tree, "out")
  check(styled.styles[p].color == "#112233", "Incorrect initial style")
  click(styled, element_by_id(styled.tree, "run"))
  check(styled.styles[p].color == "#aabbcc" and text_content(styled.tree, p) == "}</p>", "Handler cascade or literal data")
end fn

fn targets()
  for attr in [" disabled", " disabled='false'", " hidden", " style='display:none'"]
    let doc = open_page("<button id='run'" + attr + ">Press</button><script>"
      + "const b = document.getElementById('run');" + listener("b.textContent = 'Clicked';") + "</script>")
    let run = element_by_id(doc.tree, "run")
    check(not has_click(doc, run) and not click_button(doc, run).unwrap(), "Inactive button")
    check(text_content(doc.tree, run) == "Press", "Unexpected activation")
  end for
  let doc = open_page("<div id='group'>" + markup(listener("document.getElementById('group').textContent = 'Done';")) + "</div>")
  let run = element_by_id(doc.tree, "run")
  click(doc, run)
  check(not attached(doc.tree, run) and not has_click(doc, run) and not click_button(doc, run).unwrap(), "Detached target")
  let inert = open_page("<button id='no' onclick='bad()'>No</button>")
  check(not has_click(inert, element_by_id(inert.tree, "no")), "Inline attribute registered")
end fn

fn refusals()
  for script in ["b.addEventListener('load', () => {});", "b.addEventListener('click', (x, y) => {});",
      "b.addEventListener('click', () => out.textContent = 'bad');", "b.addEventListener('click', () = > {});",
      "b.addEventListener('click', ()\n=> {});", "b.addEventListener('click', ()/*\n*/=> {});",
      "b.addEventListener('click', () => {", "b.addEventListener('click', () => {}",
      "b.addEventListener('click', () => {}, true, false);", "out.addEventListener('change', () => {});",
      listener("b.addEventListener('click', () => {});"), listener("fetch('x');"),
      listener("out.innerHTML = 'x';"), listener("let x = 1; const x = 2;"), listener("let x = ;"),
      listener("out.textContent = 'a' out.textContent = 'b'"), listener("x = (2;"),
      listener(repeat("out.textContent = 1;", 62)) ]
    if prepare_page(markup(script), true).is_ok() then panic("Accepted malformed or unsupported listener: " + script) end if
  end for
  # The host discards this page on error. In particular, a successful
  # first handler must not mask the failure of a later one.
  let partial = open_page(markup(listener("out.textContent = 'Intermediate';")
    + listener("out.textContent = 3 / 0;")))
  check(click_button(partial, element_by_id(partial.tree, "run")).is_error(), "Published partial click")
  for body in ["const x = 1 / 0;", "out.textContent = document.getElementById('missing').textContent;",
      "let out = out;", "b = 1;", "out.textContent = 2147483647 + 1;"]
    let page = open_page(markup(listener(body)))
    check(click_button(page, element_by_id(page.tree, "run")).is_error(), "Handler should fail at dispatch")
  end for
end fn

fn budgets()
  let page = open_page(markup(repeat(listener(""), 32)))
  click(page, element_by_id(page.tree, "run"))
  check(prepare_page(markup(repeat(listener(""), 33)), true).is_error(), "Listener budget")
  check(prepare_page(markup(repeat(listener(""), 32)) + "<script>document.getElementById('run').addEventListener('click',()=>{});</script>", true).is_error(), "Cross-script listener limit")
  let heavy = open_page(markup(listener(repeat("out.textContent = out.textContent;", 32))
    + listener("out.textContent = 'more';")))
  check(click_button(heavy, element_by_id(heavy.tree, "run")).is_error(), "Shared click DOM budget")
  let one = "<script>let n = 0;document.getElementById('run').addEventListener('click',()=>{" + repeat("n = n + 1;", 33) + "});</script>"
  let many = open_page("<button id='run'>Press</button>" + one + one)
  check(click_button(many, element_by_id(many.tree, "run")).is_error(), "Shared click statement budget")
end fn

fn main() -> i32
  closures()
  dispatch_order()
  targets()
  refusals()
  budgets()
  writeln("Photon click listener registration, lexical state, dispatch and limits passed")
  return 0
end fn
