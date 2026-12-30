# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_propagation

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.page

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn markup(script: text) -> text
  return "<div id='outer'><div id='group'><button id='a'><span id='label'>A</span></button>"
    + "<button id='b'>B</button><button id='off' disabled>Off</button>"
    + "<div hidden><button id='hidden'>Hidden</button></div></div></div>"
    + "<button id='other'>Other</button><p id='out'></p><script>"
    + "const outer = document.getElementById('outer'); const group = document.getElementById('group');"
    + "const a = document.getElementById('a'); const out = document.getElementById('out');"
    + script + "</script>"
end fn

fn open_page(script: text) -> styled_page
  let result = prepare_page(markup(script), true)
  if result.is_error() then panic(result.unwrap_error() + " in " + script) end if
  return result.unwrap()
end fn

fn press(doc: styled_page, key: text, expected: text)
  let result = click_button(doc, element_by_id(doc.tree, key))
  if result.is_error() then panic(result.unwrap_error()) end if
  check(result.unwrap(), "Missed click on " + key)
  let actual = text_content(doc.tree, element_by_id(doc.tree, "out"))
  check(actual == expected, "Expected " + expected + ", got " + actual + " after " + key)
end fn

fn delegation()
  let script = "let previous = a; group.addEventListener('click', evt => {"
    + "if (evt.type === 'click' && evt.bubbles === true && evt.currentTarget === group) {"
    + "const button = evt.target; out.textContent = button.textContent + previous.textContent;"
    + "previous = button; } });"
  let doc = open_page(script)
  for key in ["outer", "group", "label", "off", "hidden", "other"]
    let id = element_by_id(doc.tree, key)
    check(id > 0 and not has_click(doc, id) and not click_button(doc, id).unwrap(), "Unexpected control " + key)
  end for
  press(doc, "b", "BA")
  press(doc, "a", "AB")
  let quiet = prepare_page(markup(script), false).unwrap()
  check(not has_click(quiet, element_by_id(quiet.tree, "b")), "Delegation without scripts")
  let capture = open_page("outer.addEventListener('click', e => { out.textContent = e.eventPhase; }, true);")
  press(capture, "a", "1")
end fn

fn phases()
  # Register out of path order and interleave target capture with target bubble.
  let doc = open_page("let log = ''; const e = '!';"
    + "outer.addEventListener('click', (e) => { out.textContent = log + 'O' + e.eventPhase; }, false);"
    + "a.addEventListener('click', e => { log = log + 'A' + e.eventPhase; });"
    + "group.addEventListener('click', (e) => { log = log + 'G' + e.eventPhase; });"
    + "group.addEventListener('click', e => { log = log + 'g' + e.eventPhase; }, true);"
    + "a.addEventListener('click', (e) => { if (e.target === a && e.currentTarget === a) {"
    + "const e = 'a'; log = log + e; } log = log + e.eventPhase; }, true);"
    + "outer.addEventListener('click', e => { log = 'o' + e.eventPhase; }, true);"
    + "a.addEventListener('click', () => { log = log + e; });")
  press(doc, "a", "o1g1a2A2!G3O3")
  press(doc, "b", "o1g1G3O3")
end fn

fn shadowing()
  # The local declaration shadows the argument for its entire block.
  # Skipping a read is valid, but evaluating it before initialization fails.
  for kind in ["const", "let"]
    let doc = open_page("a.addEventListener('click', e => { if (true) {"
      + "const brace = '}'; const before = true ? 'ok' : e; if (false) { out.textContent = e; }"
      + kind + " e = 1; out.textContent = before + e; } out.textContent = out.textContent + e.eventPhase; });")
    press(doc, "a", "ok12")
    let early = open_page("a.addEventListener('click', e => { if (true) {"
      + "out.textContent = e; " + kind + " e = 1; } });")
    check(click_button(early, element_by_id(early.tree, "a")).is_error(), "Read a pending local as the event")
  end for
  let nested = open_page("a.addEventListener('click', e => { if (true) {"
    + "if (false) { let e = 2; } const brace = '{'; out.textContent = e.type; } });")
  press(nested, "a", "click")
end fn

fn stops()
  # A stop applies after this group. An immediate stop also skips the
  # remaining listeners in the group, but finishes the current callback.
  let tail = "a.addEventListener('click', () => { out.textContent = out.textContent + 'T'; });"
    + "outer.addEventListener('click', () => { out.textContent = out.textContent + 'O'; });"
  for receiver in ["group", "a"]
    let next = receiver + ".addEventListener('click', () => { out.textContent = out.textContent + '2'; }, true);"
    let first = receiver + ".addEventListener('click', e => { e."
    let last = "(); out.textContent = '1'; }, true);" + next + tail
    press(open_page(first + "stopPropagation" + last), "a", "12")
    press(open_page(first + "stopImmediatePropagation" + last), "a", "1")
  end for
  let doc = open_page("let first = true; a.addEventListener('click', (e) => { out.textContent = 'A';"
    + "if (first) { e.stopPropagation(); first = false; } });" + tail)
  press(doc, "a", "AT")
  press(doc, "a", "ATO")
  let bubble = open_page("group.addEventListener('click', e => { e.stopImmediatePropagation(); });"
    + "group.addEventListener('click', () => { out.textContent = 1 / 0; });" + tail)
  press(bubble, "a", "T")
end fn

fn frozen_path()
  let doc = open_page("outer.addEventListener('click', () => { outer.textContent = 'Gone'; }, true);"
    + "a.addEventListener('click', e => { out.textContent = e.target === a ? 'A' : '?'; });"
    + "group.addEventListener('click', e => { if (e.currentTarget === group) { out.textContent = out.textContent + 'G'; } });"
    + "outer.addEventListener('click', e => { if (e.target === a) { out.textContent = out.textContent + 'O'; } });")
  let id = element_by_id(doc.tree, "a")
  press(doc, "a", "AGO")
  check(not attached(doc.tree, id) and not click_button(doc, id).unwrap(), "Reused detached path")
end fn

fn refusals()
  for bad in ["(document) => {}", "(if) => {}", "e\n=> {}", "(e)/*\n*/=> {}", "(e) => { let e = 1; }",
      "e => {}, 1", "e => {}, 'true'", "e => {}, a", "e => {}, false || true", "e => {}, { capture: true }",
      "e => { e.stopPropagation(1); }", "e => { if (false) { e.preventDefault(); } }"]
    let script = "if (false) { group.addEventListener('click', " + bad + "); }"
    check(prepare_page(markup(script), true).is_error(), "Accepted malformed listener " + bad)
  end for
  for bad in ["saved = e;", "out.textContent = e;", "if (e) { out.textContent = 1; }",
      "e.target = a;", "e.currentTarget = a;", "e.bubbles = false;", "e = 1;",
      "a.stopPropagation();", "const x = e.stopPropagation();", "const x = e.isTrusted;"]
    let result = prepare_page(markup("let saved = 0; group.addEventListener('click', e => {" + bad + "});"), true)
    if result.is_ok() then
      let doc = result.unwrap()
      check(click_button(doc, element_by_id(doc.tree, "a")).is_error(), "Accepted event use " + bad)
    end if
  end for
end fn

fn budgets()
  # The first listener uses exactly the per-click DOM limit. Only a
  # second receiver's write puts this click over the limit.
  let full = "outer.addEventListener('click', () => {" + repeat("out.textContent = out.textContent;", 32) + "}, true);"
  press(open_page(full), "a", "")
  let doc = open_page(full + "a.addEventListener('click', () => { out.textContent = 'excess'; });")
  check(click_button(doc, element_by_id(doc.tree, "a")).is_error(), "Separate DOM budgets for two phases")
  let split = open_page("let n = 0; a.addEventListener('click', () => {" + repeat("n = n + 1;", 32) + "});"
    + "</script><script>let n = 0; document.getElementById('outer').addEventListener('click', () => {"
    + repeat("n = n + 1;", 33) + "});")
  check(click_button(split, element_by_id(split.tree, "a")).is_error(), "Separate statement budgets across scripts")
end fn

fn main() -> i32
  delegation()
  phases()
  shadowing()
  stops()
  frozen_path()
  refusals()
  budgets()
  writeln("Photon click delegation, propagation, scope, stopping and shared limits passed")
  return 0
end fn
