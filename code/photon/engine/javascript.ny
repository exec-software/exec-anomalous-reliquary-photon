# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.javascript

import nil.std.core
import nil.std.text
import photon.engine.dom

# A small, closed grammar. A string which spells an operator is always
# data. Source offsets are UTF-8 byte offsets, including in diagnostics.
struct js_token
  kind: text
  value: text
  offset: i32
end struct

fn js_problem(at: i32, reason: text) -> text
  return "JavaScript at byte " + Convert.i32_to_text(at) + " - " + reason
end fn

fn js_byte(source: text, at: i32) -> i32
  return byte_at(source, at as i64) as i32
end fn

fn js_digit(b: i32) -> bool
  return b >= 48 and b <= 57
end fn

fn js_name_start(b: i32) -> bool
  return b == 36 or b == 95 or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
end fn

# Line and paragraph separators also end a single-line comment. Do not
# silently absorb the following statement into a comment.
fn js_separator(source: text, at: i32) -> bool
  if js_byte(source, at) != 226 or js_byte(source, at + 1) != 128 then return false end if
  let last = js_byte(source, at + 2)
  return last == 168 or last == 169
end fn

fn js_scan(source: text) -> Result<array<js_token>, text>
  let tokens: array<js_token> = []
  let mut i = 0
  while i < source.len()
    let start = i
    let c = js_byte(source, i)
    i = i + 1
    if c == 32 or c == 9 or c == 10 or c == 13 then continue end if
    if c == 226 and js_separator(source, start) then
      i = i + 2
      continue
    end if
    if c == 47 and js_byte(source, i) == 47 then
      while i < source.len() and js_byte(source, i) != 10 and js_byte(source, i) != 13
        if js_separator(source, i) then break end if
        i = i + 1
      end while
      continue
    end if
    if c == 47 and js_byte(source, i) == 42 then
      i = i + 1
      while i < source.len() and not (js_byte(source, i) == 42 and js_byte(source, i + 1) == 47)
        i = i + 1
      end while
      if i == source.len() then return Result.Error(js_problem(start, "Unterminated comment")) end if
      i = i + 2
      continue
    end if
    if tokens.len() >= 1024 then return Result.Error(js_problem(start, "Too many tokens")) end if
    let mut kind = ""
    let mut value = ""
    if c == 34 or c == 39 then
      kind = "string"
      let mut run = i
      while i < source.len() and js_byte(source, i) != c
        let b = js_byte(source, i)
        if b == 10 or b == 13 or b == 0 then return Result.Error(js_problem(i, "Invalid string")) end if
        if b == 92 then
          value = value + source.substr(run, i - run)
          i = i + 1
          let esc = js_byte(source, i)
          if esc == 110 then value = value + "\n"
          else if esc == 114 then value = value + "\r"
          else if esc == 116 then value = value + "\t"
          else if esc == 34 or esc == 39 or esc == 92 then value = value + source.substr(i, 1)
          else return Result.Error(js_problem(i, "Unsupported string escape"))
          end if
          run = i + 1
        end if
        i = i + 1
      end while
      if i == source.len() then return Result.Error(js_problem(start, "Unterminated string")) end if
      value = value + source.substr(run, i - run)
      i = i + 1
    else if js_name_start(c) then
      while js_name_start(js_byte(source, i)) or js_digit(js_byte(source, i))
        i = i + 1
      end while
      kind = "name"
      value = source.substr(start, i - start)
    else if js_digit(c) then
      while js_digit(js_byte(source, i))
        i = i + 1
      end while
      if c == 48 and i > start + 1 then return Result.Error(js_problem(start, "Leading zero")) end if
      if i > start + 10 then return Result.Error(js_problem(start, "Integer out of range")) end if
      kind = "number"
      value = source.substr(start, i - start)
    else
      if c > 127 or c == 0 then return Result.Error(js_problem(start, "Unsupported character")) end if
      kind = source.substr(start, 1)
      if index_of("().;=+-*/%,{}", kind) < 0 then return Result.Error(js_problem(start, "Unsupported token")) end if
      if kind == "=" and js_byte(source, i) == 62 then
        # An arrow cannot be split, or follow a line terminator.
        if tokens.len() == 0 then return Result.Error(js_problem(start, "Unexpected arrow")) end if
        let mut gap = tokens[tokens.len() - 1].offset + 1
        while gap < start
          if js_byte(source, gap) == 10 or js_byte(source, gap) == 13 or js_separator(source, gap) then
            return Result.Error(js_problem(start, "Line break before arrow"))
          end if
          gap = gap + 1
        end while
        kind = "=>"
        i = i + 1
      end if
      # Never reinterpret a JavaScript update as two binary/unary operators.
      if (c == 43 or c == 45) and js_byte(source, i) == c then
        return Result.Error(js_problem(start, "Unsupported update operator"))
      end if
    end if
    tokens.push(js_token { kind: kind, value: value, offset: start })
  end while
  tokens.push(js_token { kind: "end", value: "", offset: i })
  return Result.Ok(tokens)
end fn

# A binding stores a value, never an expression or a host capability.
# Element identities are indices owned by this one document.
struct js_value
  kind: text
  data: text
  number: i64
  element: i32
end struct

struct js_binding
  name: text
  fixed: bool
  value: js_value
end struct

# The body is a checked range of the original script's tokens. Siblings
# share that script's binding cells. Only local declarations are templates.
pub struct js_listener
  target: i32
  tokens: array<js_token>
  start: i32
  outer: array<js_binding>
  locals: array<js_binding>
end struct

struct js_budget
  statements: i32
  dom_ops: i32
end struct

struct js_machine
  tree: dom_tree
  tokens: array<js_token>
  at: i32
  bindings: array<js_binding>
  listeners: array<js_listener>
  budget: js_budget
  handler: bool
  checking: bool
  problem: text
end struct

fn js_string(value: text) -> js_value
  return js_value { kind: "string", data: value, number: 0, element: -1 }
end fn

fn js_fail(vm: js_machine, reason: text) -> js_value
  if vm.problem == "" then vm.problem = js_problem(vm.tokens[vm.at].offset, reason) end if
  return js_string("")
end fn

fn js_number(vm: js_machine, value: i64) -> js_value
  # Every binary operation on two accepted integers fits in an i64.
  if value < -2147483647 or value > 2147483647 then return js_fail(vm, "Integer out of range") end if
  return js_value { kind: "number", data: Convert.i64_to_text(value), number: value, element: -1 }
end fn

fn js_take(vm: js_machine, kind: text) -> bool
  if vm.tokens[vm.at].kind != kind or vm.problem != "" then return false end if
  vm.at = vm.at + 1
  return true
end fn

fn js_binding_index(vm: js_machine, name: text) -> i32
  # A handler's local names shadow the script for the entire block.
  let mut i = vm.bindings.len() as i32
  while i > 0
    i = i - 1
    if vm.bindings[i].name == name then return i end if
  end while
  return -1
end fn

fn js_reserved(name: text) -> bool
  let words = " await break case catch class const continue debugger default delete do document else enum export extends false finally for function if implements import in instanceof interface let new null package private protected public return static super switch this throw true try typeof var void while with yield "
  return index_of(words, " " + name + " ") >= 0
end fn

fn js_dom_op(vm: js_machine) -> bool
  vm.budget.dom_ops = vm.budget.dom_ops + 1
  return vm.budget.dom_ops <= 64
end fn

fn js_name(vm: js_machine, depth: i32) -> js_value
  let name = vm.tokens[vm.at].value
  if not js_take(vm, "name") then return js_fail(vm, "Expected an identifier") end if
  if name != "document" then
    if vm.checking and not js_reserved(name) then return js_string("") end if
    let i = js_binding_index(vm, name)
    if i < 0 then return js_fail(vm, "Unknown binding") end if
    if vm.bindings[i].value.kind == "pending" then return js_fail(vm, "Uninitialized binding") end if
    return vm.bindings[i].value
  end if
  if not js_take(vm, ".") or vm.tokens[vm.at].value != "getElementById" or
     not js_take(vm, "name") or not js_take(vm, "(") then
    return js_fail(vm, "Expected document.getElementById")
  end if
  let key = js_expr(vm, 1, depth + 1)
  if not js_take(vm, ")") then return js_fail(vm, "Expected closing parenthesis") end if
  if vm.checking then return js_string("") end if
  if key.kind != "string" then return js_fail(vm, "Expected a string ID") end if
  if not js_dom_op(vm) then return js_fail(vm, "Too many DOM operations") end if
  let id = element_by_id(vm.tree, key.data)
  if id < 0 then return js_fail(vm, "Element not found") end if
  return js_value { kind: "element", data: "", number: 0, element: id }
end fn

fn js_property(vm: js_machine) -> bool
  return js_take(vm, ".") and vm.tokens[vm.at].value == "textContent" and js_take(vm, "name")
end fn

fn js_binary(vm: js_machine, left: js_value, op: text, right: js_value) -> js_value
  if left.kind == "element" or right.kind == "element" then return js_fail(vm, "Unexpected element") end if
  if op == "+" and (left.kind == "string" or right.kind == "string") then
    if left.data.len() + right.data.len() > 8192 then return js_fail(vm, "String too large") end if
    return js_string(left.data + right.data)
  end if
  if left.kind != "number" or right.kind != "number" then return js_fail(vm, "Expected integers") end if
  let a = left.number
  let b = right.number
  if op == "+" then return js_number(vm, a + b) end if
  if op == "-" then return js_number(vm, a - b) end if
  if op == "*" then return js_number(vm, a * b) end if
  if b == 0 then return js_fail(vm, "Division by zero") end if
  if op == "%" then return js_number(vm, a % b) end if
  if a % b != 0 then return js_fail(vm, "Non-integral division") end if
  return js_number(vm, a / b)
end fn

fn js_rank(kind: text) -> i32
  if kind == "+" or kind == "-" then return 1 end if
  if kind == "*" or kind == "/" or kind == "%" then return 2 end if
  return 0
end fn

# Precedence climbing keeps long left-associative chains iterative. Grouping,
# unary operators and nested lookup arguments share one recursion budget.
fn js_expr(vm: js_machine, minimum: i32, depth: i32) -> js_value
  if depth > 24 then return js_fail(vm, "Expression too deep") end if
  let token = vm.tokens[vm.at]
  let mut left = js_string("")
  if js_take(vm, "number") then
    left = js_number(vm, Convert.try_to_i64(token.value).unwrap_or(2147483648))
  else if js_take(vm, "string") then
    left = js_string(token.value)
  else if js_take(vm, "-") then
    let operand = js_expr(vm, 3, depth + 1)
    if not vm.checking then
      if operand.kind != "number" then return js_fail(vm, "Expected an integer after minus") end if
      left = js_number(vm, -operand.number)
    end if
  else if js_take(vm, "(") then
    left = js_expr(vm, 1, depth + 1)
    if not js_take(vm, ")") then return js_fail(vm, "Expected closing parenthesis") end if
  else
    left = js_name(vm, depth)
  end if
  if vm.problem != "" then return left end if
  if (vm.checking or left.kind == "element") and vm.tokens[vm.at].kind == "." then
    if not js_property(vm) then return js_fail(vm, "Expected textContent") end if
    if not vm.checking then
      if not js_dom_op(vm) then return js_fail(vm, "Too many DOM operations") end if
      let content = text_content(vm.tree, left.element)
      if content.len() > 8192 then return js_fail(vm, "String too large") end if
      left = js_string(content)
    end if
  end if
  while vm.problem == ""
    let op = vm.tokens[vm.at].kind
    let rank = js_rank(op)
    if rank < minimum then break end if
    vm.at = vm.at + 1
    let right = js_expr(vm, rank + 1, depth + 1)
    if vm.problem != "" then return left end if
    if not vm.checking then left = js_binary(vm, left, op, right) end if
  end while
  return left
end fn

fn js_terminated(vm: js_machine) -> bool
  let kind = vm.tokens[vm.at].kind
  return kind == "end" or (vm.handler and kind == "}") or js_take(vm, ";")
end fn

fn js_register(vm: js_machine, id: i32) -> text
  if vm.handler then return "Nested listeners are unsupported" end if
  if vm.tree.nodes[id].tag != "button" then return "Expected a button" end if
  if vm.listeners.len() >= 32 then return "Too many click listeners" end if
  if not js_dom_op(vm) then return "Too many DOM operations" end if
  vm.at = vm.at + 2
  if not js_take(vm, "(") or vm.tokens[vm.at].value != "click" or not js_take(vm, "string")
    or not js_take(vm, ",") or not js_take(vm, "(") or not js_take(vm, ")")
    or not js_take(vm, "=>") or not js_take(vm, "{") then
    return "Expected a click listener with a zero-argument arrow block"
  end if

  # Verify the same grammar used on dispatch, without reading bindings,
  # performing arithmetic, looking up elements or writing to the tree.
  let start = vm.at
  let body = js_machine {
    tree: vm.tree, tokens: vm.tokens, at: start, bindings: [], listeners: [],
    budget: vm.budget, handler: true, checking: true, problem: ""
  }
  let issue = js_statements(body)
  if issue != "" then
    vm.problem = issue
    return issue
  end if
  vm.at = body.at
  if not js_take(vm, "}") or not js_take(vm, ")") or not js_terminated(vm) then
    return "Expected the end of a click listener"
  end if
  vm.listeners.push(js_listener {
    target: id, tokens: vm.tokens, start: start, outer: vm.bindings, locals: body.bindings
  })
  return ""
end fn

fn js_statement(vm: js_machine) -> text
  let keyword = vm.tokens[vm.at].value
  let declaration = vm.tokens[vm.at].kind == "name" and (keyword == "let" or keyword == "const")
  let mut binding = -1
  let mut element = -1
  let mut name = ""
  if declaration then
    vm.at = vm.at + 1
    name = vm.tokens[vm.at].value
    if not js_take(vm, "name") or js_reserved(name) then return "Expected a binding name" end if
    binding = js_binding_index(vm, name)
    if vm.handler and not vm.checking then
      if binding < 0 or vm.bindings[binding].value.kind != "pending" then return "Invalid local binding" end if
    else if binding >= 0 then return "Expected an unused binding name"
    end if
  else if vm.tokens[vm.at].kind == "name" and vm.tokens[vm.at + 1].kind == "=" then
    binding = js_binding_index(vm, keyword)
    if js_reserved(keyword) or (binding < 0 and not vm.checking) then return "Expected a mutable binding" end if
    if binding >= 0 and (vm.bindings[binding].fixed or vm.bindings[binding].value.kind == "pending") then
      return "Expected a mutable binding"
    end if
    vm.at = vm.at + 1
  else
    let target = js_name(vm, 0)
    if vm.problem != "" then return vm.problem end if
    if not vm.checking and target.kind != "element" then return "Expected an element" end if
    if vm.tokens[vm.at].kind == "." and vm.tokens[vm.at + 1].kind == "name"
      and vm.tokens[vm.at + 1].value == "addEventListener" then
      return js_register(vm, target.element)
    end if
    if not js_property(vm) then return "Expected a textContent target" end if
    element = target.element
  end if
  if not js_take(vm, "=") then return "Expected an assignment" end if
  let value = js_expr(vm, 1, 0)
  if vm.problem != "" then return vm.problem end if
  if not js_terminated(vm) then return "Expected a semicolon" end if
  if declaration and binding < 0 then
    vm.bindings.push(js_binding { name: name, fixed: keyword == "const", value: value })
  else if vm.checking then
    return ""
  else if binding >= 0 then
    vm.bindings[binding].value = value
  else
    if value.kind == "element" then return "Cannot assign an element to textContent" end if
    if not js_dom_op(vm) then return "Too many DOM operations" end if
    let changed = replace_text(vm.tree, element, value.data)
    if changed.is_error() then return changed.unwrap_error() end if
  end if
  return ""
end fn

fn js_statements(vm: js_machine) -> text
  let end_kind = if vm.handler then "}" else "end" end if
  while vm.tokens[vm.at].kind != end_kind
    if js_take(vm, ";") then continue end if
    vm.budget.statements = vm.budget.statements + 1
    if vm.budget.statements > 64 then return js_problem(vm.tokens[vm.at].offset, "Too many statements") end if
    let problem = js_statement(vm)
    if vm.problem != "" then return vm.problem end if
    if problem != "" then return js_problem(vm.tokens[vm.at].offset, problem) end if
  end while
  return ""
end fn

# A fresh lexical environment per original script. The page publishes its
# tree and registrations together only after each script succeeds.
pub fn register_script(tree: dom_tree, source: text, listeners: array<js_listener>) -> Result<bool, text>
  if source.len() > 8192 then return Result.Error("JavaScript source exceeds 8192 bytes") end if
  if not valid_source(source) then return Result.Error("Invalid JavaScript source text") end if
  let scanned = js_scan(source)
  if scanned.is_error() then return Result.Error(scanned.unwrap_error()) end if
  let vm = js_machine {
    tree: tree, tokens: scanned.unwrap(), at: 0, bindings: [], listeners: listeners,
    budget: js_budget { statements: 0, dom_ops: 0 }, handler: false, checking: false, problem: ""
  }
  let issue = js_statements(vm)
  if issue != "" then return Result.Error(issue) end if
  return Result.Ok(true)
end fn

pub fn execute_script(tree: dom_tree, source: text) -> Result<bool, text>
  return register_script(tree, source, [])
end fn

# One input gesture shares a budget across all matching handlers. Only
# already parsed blocks can execute. A failed dispatch retires the worker.
pub fn dispatch_click(tree: dom_tree, listeners: array<js_listener>, target: i32) -> text
  let budget = js_budget { statements: 0, dom_ops: 0 }
  for callback in listeners
    if callback.target != target then continue end if
    let cells: array<js_binding> = []
    for cell in callback.outer
      cells.push(cell)
    end for
    for local in callback.locals
      let pending = js_value { kind: "pending", data: "", number: 0, element: -1 }
      cells.push(js_binding { name: local.name, fixed: local.fixed, value: pending })
    end for
    let vm = js_machine {
      tree: tree, tokens: callback.tokens, at: callback.start, bindings: cells, listeners: [],
      budget: budget, handler: true, checking: false, problem: ""
    }
    let issue = js_statements(vm)
    if issue != "" then return issue end if
  end for
  return ""
end fn
