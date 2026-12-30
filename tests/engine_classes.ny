# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_classes

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.javascript
import photon.engine.page

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn invoke(tree: dom_tree, script: text) -> Result<bool, text>
  return execute_script(tree, "const el = document.getElementById('x');" + script)
end fn

fn expect(script: text, names: text, content: text)
  let tree = new_tree()
  let id = append_element(tree, 0, "p", [dom_attr { name: "id", value: "x" }]).unwrap()
  let result = invoke(tree, script)
  if result.is_error() then panic(result.unwrap_error() + " in " + script) end if
  check(attribute(tree, id, "class") == names, "Incorrect class attribute in " + script)
  check(text_content(tree, id) == content, "Incorrect script result in " + script)
end fn

fn tokens()
  expect("el.textContent = '[' + el.className + ']';", "", "[]")
  expect("el.className = '  A\\tB A\\n'; el.textContent = el.className;"
    + "el.classList.contains('A'); el.classList.toggle('A', true); el.classList.replace('missing', 'C');",
    "  A\tB A\n", "  A\tB A\n")
  expect("el.className = '  A\\tB A\\n'; const alias = el;"
    + "alias.classList.add('C', 'A', 'D', 'C', 'E', 'F', 'G', 'H');"
    + "el.classList.remove('G', 'D', 'missing', 'D'); el.textContent = alias.className;",
    "A B C E F H", "A B C E F H")
  expect("el.classList.add('Blue', 'violet', 'µ'); el.textContent = "
    + "el.classList.contains('Blue') && el.classList.contains('µ') && !el.classList.contains('blue')"
    + " && !el.classList.contains('vio') && !el.classList.contains('') && !el.classList.contains('Blue violet');",
    "Blue violet µ", "true")
  # Nonbreaking space is part of a token, unlike an ASCII space.
  let pair = "red" + from_byte(194) + from_byte(160) + "blue"
  expect("el.classList.add('" + pair + "'); el.textContent = !el.classList.contains('red');", pair, "true")
  expect("el.textContent = '' + el.classList.toggle('x') + el.classList.toggle('x')"
    + " + el.classList.toggle('x', false) + el.classList.toggle('x', 1 === 1);", "x", "truefalsefalsetrue")
  # Replacing by an existing token keeps the earlier of the two positions.
  for initial in ["red green blue", "blue green red"]
    expect("el.className = '" + initial + "'; el.textContent = el.classList.replace('red','blue')"
      + " && !el.classList.replace('red','black'); el.classList.replace('green','mint');", "blue mint", "true")
  end for
  expect("el.className = 'base'; if (false) { el.classList.add('bad token'); }"
    + "const a = true || el.classList.toggle('a'); const b = false && el.classList.replace('base','b');"
    + "el.textContent = true ? el.className : el.classList.toggle('c');", "base", "base")
end fn

fn mutations()
  let html = "<style>.gone { display:none } .lit { color:#acf }</style>"
    + "<button id='switch'>Toggle</button><div id='panel'><button id='run'>Run</button></div>"
    + "<script>const panel = document.getElementById('panel'); const b = document.getElementById('run');"
    + "panel.classList.add('gone'); b.addEventListener('click', () => { b.className = 'lit'; });"
    + "document.getElementById('switch').addEventListener('click', () => { panel.classList.toggle('gone'); });</script>"
  let doc = prepare_page(html, true).unwrap()
  let toggle = element_by_id(doc.tree, "switch")
  let run = element_by_id(doc.tree, "run")
  check(not has_click(doc, run) and not click_button(doc, run).unwrap(), "Ancestor failed to hide button")
  check(click_button(doc, toggle).unwrap() and has_click(doc, run), "Hidden listener was lost")
  check(click_button(doc, run).unwrap() and doc.styles[run].color == "#aaccff", "New class did not restyle button")
  check(click_button(doc, toggle).unwrap() and not has_click(doc, run), "Stale button after second change")
  let inert = prepare_page(html, false).unwrap()
  check(inert.styles[run].display != "none" and not has_click(inert, run), "Classes changed without scripts")

  let detached = prepare_page("<div id='x'><span id='item' class='child'>Old</span></div>", false).unwrap()
  let child = element_by_id(detached.tree, "item")
  let changed = invoke(detached.tree, "const old = document.getElementById('item'); el.textContent = 'New';"
    + "old.classList.add('detached'); el.className = 'parent'; el.textContent = el.textContent + old.className;")
  check(changed.is_ok() and not attached(detached.tree, child), "Lost detached handle")
  let parent = element_by_id(detached.tree, "x")
  check(attribute(detached.tree, parent, "class") == "parent" and text_content(detached.tree, parent) == "Newchild detached",
    "Detached classes affected the wrong node")
end fn

fn limits()
  let tree = new_tree()
  let id = append_element(tree, 0, "div", [dom_attr { name: "id", value: "x" },
    dom_attr { name: "class", value: "seed" }]).unwrap()
  for bad in ["el.className = 1;", "el.classList.add('x', '');", "el.classList.remove('seed', 'a\\tb');",
      "el.classList.toggle('a b');", "el.classList.toggle('seed', 0);", "el.classList.replace('seed', '');",
      "el.classList.add();", "el.classList.remove('1','2','3','4','5','6','7','8','9');",
      "el.classList.contains('a','b');", "el.classList.toggle('x',true,false);", "el.classList.replace('x');",
      "el.classList = 'x';", "el.setAttribute('class','x');", "const x = el.classList.add('x');",
      "if (false) { el.classList.clear(); }", "const alias = el.classList;",
      "el.classList.add('" + repeat("y", 1020) + "');", "el.className = '" + repeat("µ", 513) + "';",
      "el.className = '" + repeat("a ", 65) + "';"]
    check(invoke(tree, bad).is_error(), "Accepted " + bad)
    check(attribute(tree, id, "class") == "seed", "Partial class write in " + bad)
  end for
  let full = repeat("µ", 512)
  expect("el.className = '" + full + "';", full, "")
  let many = repeat("a ", 64)
  expect("el.className = '" + many + "';", many, "")
  let operations = repeat("el.className = el.className;", 31) + "el.classList.toggle('x');"
  expect(operations, "x", "")
  check(invoke(tree, operations + "el.classList.contains('x');").is_error(), "DOM operation limit")

  let attrs = [dom_attr { name: "id", value: "x" }]
  while attrs.len() < 32
    attrs.push(dom_attr { name: "n" + Convert.i32_to_text(attrs.len() as i32), value: "" })
  end while
  let crowded = new_tree()
  let target = append_element(crowded, 0, "p", attrs).unwrap()
  check(invoke(crowded, "el.classList.add('new');").is_error() and crowded.nodes[target].attrs.len() == 32,
    "Created a 33rd attribute")
end fn

fn main() -> i32
  tokens()
  mutations()
  limits()
  writeln("Photon class names, token operations, listener visibility and bounds passed")
  return 0
end fn
