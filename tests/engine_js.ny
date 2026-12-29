# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_js

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.javascript

fn check(ok: bool, why: text)
  if not ok then panic(why) end if
end fn

fn sample() -> dom_tree
  let tree = new_tree()
  let root = append_element(tree, 0, "div", [dom_attr { name: "id", value: "out" }]).unwrap()
  let child = append_element(tree, root, "b", [dom_attr { name: "id", value: "old" }]).unwrap()
  let leaf = append_text_node(tree, child, "Seed").unwrap()
  return tree
end fn

fn expect(source: text, expected: text)
  let tree = sample()
  let answer = execute_script(tree, source)
  if answer.is_error() then panic(answer.unwrap_error()) end if
  let actual = text_content(tree, 1)
  check(actual == expected, "Unexpected result: " + actual)
end fn

fn refuse(source: text)
  if execute_script(sample(), source).is_ok() then panic("Unexpected script success: " + source) end if
end fn

fn main() -> i32
  let out = "document.getElementById('out').textContent"
  expect(out + " = 6 * 7;", "42")
  expect(out + " = -11 % 3;", "-2")
  expect(out + " = 1 + 2 + '3' + 4 * 5;", "3320")
  expect(out + " = 2147483647 * 1;", "2147483647")
  expect(out + " = -(2147483647 * 1);", "-2147483647")
  expect(out + " = '/* data */' + '//' + '+';", "/* data *///+")
  let separator = from_byte(226) + from_byte(128) + from_byte(168)
  expect("// hidden" + separator + out + " = 'shown';", "shown")
  expect("const target = document.getElementById('o' + 'ut'); let a = 1; a = a + 2 * 3; target.textContent = target.textContent + ': ' + a", "Seed: 7")
  expect("// arithmetic\n" + out + " = /* units */ (10 - 3 - 2) * -6 / 2 + 11 % 3;", "-13")
  expect(out + " = 'µ' + (3 + 4) + 8 + \"\\n\\t<>\";", "µ78\n\t<>")
  expect(out + " = 'it\\'s \\\\ fine';", "it's \\ fine")
  expect(out + " = ''", "")
  expect(out + " = '</b><a>plain text</a>'; ", "</b><a>plain text</a>")
  expect("const b = document.getElementById('old'); " + out + " = 'New'; b.textContent = 'Detached';", "New")
  for bad in ["window.open('x');", "while (true) {}", "fetch('x');", "let document = 1;", "let class = 0;",
      "const a = 0; a = 1;", "let a = 0; let a = 1;", "let a = b;", "let x = 4 x = 3;",
      "document.getElementById('out').innerHTML = 'x';", "document.getElementById('missing').textContent = 'x';",
      "document.getElementById(1).textContent = 'x';", "let x = document.getElementById('out').;",
      "/* unterminated", "let", "let x =", "let x = 'unterminated", "let x = '\\x32';",
      "let x = 1 / 0;", "let x = 1 / 2;", "let x = 1 % 0;", "let x = 1.2;", "let x = 01;",
      "let x = 2147483648;", "let x = 2147483647 + 1;", "let x = -2147483647 * 2;", "let x = 1--2;"]
    refuse(bad)
  end for
  let isolated = sample()
  check(execute_script(isolated, "let n = 3;").is_ok(), "Local binding")
  check(execute_script(isolated, out + " = n;").is_error(), "Binding leaked between scripts")
  check(text_content(isolated, 1) == "Seed", "Failed expression changed the target")
  expect(repeat(" ", 8192), "Seed")
  expect(repeat(";", 1024), "Seed")
  expect(out + " = " + repeat("(", 24) + "1" + repeat(")", 24), "1")
  expect("let x = 0;" + repeat("x = x + 1;", 62) + out + " = x;", "62")
  expect("let x = 'x';" + repeat("x = x + x;", 13) + out + " = x;", repeat("x", 8192))
  refuse(repeat(" ", 8193))
  refuse(repeat(";", 1025))
  refuse("let x = " + repeat("(", 25) + "1" + repeat(")", 25) + ";")
  refuse("let x = 0;" + repeat("x = x + 1;", 64))
  refuse("let x = 'x';" + repeat("x = x + x;", 14))
  refuse("let x = document.getElementById('out');" + repeat("x.textContent = x.textContent;", 32))
  writeln("Photon JavaScript subset passed")
  return 0
end fn
