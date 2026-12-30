# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_conditions

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.page
import photon.engine.javascript

fn markup(script: text) -> text
  return "<button id='run'>Go</button><p id='out'>Seed</p><script>"
    + "const b = document.getElementById('run'); const out = document.getElementById('out');"
    + script + "</script>"
end fn

fn open_page(script: text) -> styled_page
  let result = prepare_page(markup(script), true)
  if result.is_error() then panic(result.unwrap_error() + " in " + script) end if
  return result.unwrap()
end fn

fn expect(script: text, expected: text)
  let doc = open_page(script)
  let actual = text_content(doc.tree, element_by_id(doc.tree, "out"))
  if actual != expected then panic("Expected " + expected + ", got " + actual + " in " + script) end if
end fn

fn refuse(script: text)
  if prepare_page(markup(script), true).is_ok() then panic("Accepted script: " + script) end if
end fn

fn listener(body: text) -> text
  return "b.addEventListener('click', () => {" + body + "});"
end fn

fn expressions()
  expect("out.textContent = !false;", "true")
  expect("out.textContent = !!0 + ':' + !'' + ':' + !!'0' + ':' + !b;", "false:true:true:false")
  expect("out.textContent = 2 + 3 * 4 >= 14 === true && 2 < 3 && -1 <= -1 && 5 > 4;", "true")
  expect("out.textContent = 3 > 3 || 3 < 3 || 0 >= 1 || 0 <= -1;", "false")
  expect("out.textContent = (1 !== '1') && (false !== 0) && (true !== 'true') && ('µ' === 'µ');", "true")
  expect("out.textContent = b === document.getElementById('run') && b !== out;", "true")
  expect("out.textContent = 'left' || 'wrong' && 'right';", "left")
  expect("out.textContent = ('' || 5) + (1 && 3) + (0 && 99);", "8")
  expect("out.textContent = true || false ? 'yes' : 'no';", "yes")
  expect("out.textContent = true ? false ? 'a' : 'b' : 'c';", "b")
  expect("out.textContent = true ? 'a' : false ? 'b' : 'c';", "a")
  expect("out.textContent = false ? 0 : 0 ? 1 : '?:' + '!==';", "?:!==")
end fn

fn lazy_paths()
  # These expressions would fail if their skipped operands were evaluated.
  expect("out.textContent = false && document.getElementById('missing').textContent;", "false")
  expect("out.textContent = 'kept' || (1 / 0);", "kept")
  expect("out.textContent = !0 ? 'chosen' : absent;", "chosen")
  expect("out.textContent = '' ? 2147483647 + 1 : 'fallback';", "fallback")
  expect("if (0) { out.textContent = 'wrong'; } else if (b) { out.textContent = 'chosen' }"
    + "else if (1 / 0) { out.textContent = 'wrong'; } else { out.textContent = 'wrong'; }", "chosen")
  expect("if ('') { missing = 2; } else if (false) {} else { if (!0) { out.textContent = 'done'; } }", "done")
  for bad in ["true && (1 / 0)", "0 || absent", "true ? absent : 1", "false ? 1 : absent"]
    refuse("out.textContent = " + bad + ";")
  end for
end fn

fn block_bindings()
  expect("let n = 4; if (true) { const n = 5; if (n === 5) { let n = 6; out.textContent = n; }"
    + "out.textContent = out.textContent + n; } out.textContent = out.textContent + n;", "654")
  expect("let n = 4; if (true) { n = n + 1; } if (n === 5) { out.textContent = n; }", "5")
  expect("if (false) { let x = 0; } else { let x = 1; out.textContent = x; }", "1")
  refuse("if (true) { let x = 1; } out.textContent = x;")
  refuse("let n = 2; if (true) { out.textContent = n; const n = 4; }")
  refuse("let n = 2; if (true) { n = 3; let n = 4; }")
  refuse("if (true) { const n = 2; if (true) { n = 4; } }")
end fn

fn branch_listeners()
  # Both selected listeners capture the same cell, even though the first
  # appears before its declaration. The later outer listener has a different n.
  let script = "let n = 9; if (false) {" + listener("out.textContent = 1 / 0;")
    + "} else { " + listener("n = n + 1;") + "let n = 0;"
    + listener("if (n === 1) { const label = 'first'; out.textContent = label; }"
      + "else { let label = 'next'; out.textContent = label + n; }")
    + "}" + listener("out.textContent = out.textContent + '/' + n;")
  let doc = open_page(script)
  let target = element_by_id(doc.tree, "run")
  let out = element_by_id(doc.tree, "out")
  if doc.listeners.len() != 3 then panic("Unselected listener registered") end if
  for expected in ["first/9", "next2/9", "next3/9"]
    let result = click_button(doc, target)
    if result.is_error() then panic(result.unwrap_error()) end if
    if not result.unwrap() or text_content(doc.tree, out) != expected then panic("Lost " + expected) end if
  end for
  let late = open_page("let n = 0;" + listener("n = n + 1; if (n > 1) { let n = n; }"))
  let button = element_by_id(late.tree, "run")
  if not click_button(late, button).unwrap_or(false) then panic("Ran untaken handler branch") end if
  if click_button(late, button).is_ok() then panic("Ignored uninitialized handler local") end if
end fn

fn syntax_and_limits()
  # Check the tree directly. Even the first assignment cannot run if a
  # later branch has invalid syntax.
  let doc = open_page("")
  let bad_source = "document.getElementById('out').textContent = 1; if (false) { let x = ; }"
  if execute_script(doc.tree, bad_source).is_ok() or text_content(doc.tree, element_by_id(doc.tree, "out")) != "Seed" then
    panic("Invalid program mutated a node before syntax checking completed")
  end if
  # Dead code is still parsed, including bodies of listeners that never run.
  for bad in ["if () {}", "if (true) out.textContent = 1;", "if (true) {} else", "if (true) {",
      "else {}", "if (false) { let x = ; }", "if (true) {} else { const x = 1; let x = 2; }",
      "if (false) { fetch('x'); }", "let x = false && (3 + );", "let x = true || (3;",
      "let x = true ? 1 : ;", "let x = false ? : 1;", "let x = false ? 1;", "let x = 1 == 1;",
      "let x = 1 != 2;", "let x = 1 & 2;", "let x = 1 | 2;", "let x = 1 < = 2;",
      "if (false) {" + listener("let x = ;") + "}", listener("if (false) { out.innerHTML = 1; }")]
    refuse(bad)
  end for
  expect(repeat("if (true) {", 16) + "out.textContent = 1;" + repeat("}", 16), "1")
  refuse(repeat("if (false) {", 17) + repeat("}", 17))
  expect("out.textContent = " + repeat("!", 24) + "true;", "true")
  refuse("out.textContent = " + repeat("!", 25) + "true;")
  # The script starts with two lookups. The next 64 DOM operations are
  # in an inactive block and must not consume the execution budget.
  expect("if (false) {" + repeat("out.textContent = out.textContent;", 32) + "} out.textContent = 2;", "2")
  refuse("if (true) {" + repeat("out.textContent = out.textContent;", 32) + "}")
  # Two declarations in markup, then one conditional and 61 statements.
  expect("if (false) {" + repeat("out.textContent = 1;", 61) + "}", "Seed")
  refuse("if (false) {" + repeat("out.textContent = 1;", 62) + "}")
end fn

fn main() -> i32
  expressions()
  lazy_paths()
  block_bindings()
  branch_listeners()
  syntax_and_limits()
  writeln("Photon JavaScript conditions, short circuiting, block scope and closures passed")
  return 0
end fn
