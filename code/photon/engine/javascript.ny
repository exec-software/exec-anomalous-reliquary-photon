# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.engine.javascript

import nil.std.core
import nil.std.text
import photon.engine.dom
import photon.engine.classes

# A small, closed grammar. A string which spells an operator is always
# data. Source offsets are UTF-8 byte offsets, including in diagnostics.
struct js_token
  kind: text
  value: text
  offset: i32
  # First token after a checked block or lazy operand, set during validation.
  after: i32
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
      if index_of("().;=+-*/%,{}!?<>&|:", kind) < 0 then return Result.Error(js_problem(start, "Unsupported token")) end if
      let next = js_byte(source, i)
      if (kind == "=" or kind == "!") and next == 61 then
        if js_byte(source, i + 1) != 61 then return Result.Error(js_problem(start, "Expected strict equality")) end if
        kind = kind + "=="
        i = i + 2
      else if (kind == "<" or kind == ">") and next == 61 then
        kind = kind + "="
        i = i + 1
      else if kind == "&" or kind == "|" then
        if next != c then return Result.Error(js_problem(start, "Expected a logical operator")) end if
        kind = kind + kind
        i = i + 1
      else if kind == "=" and next == 62 then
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
    tokens.push(js_token { kind: kind, value: value, offset: start, after: 0 })
  end while
  tokens.push(js_token { kind: "end", value: "", offset: i, after: 0 })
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

# A scope is identified by its opening brace. The script itself uses -1.
# Only declarations are shared between invocations, never temporary values.
struct js_declaration
  scope: i32
  name: text
  fixed: bool
end struct

# Each registered body retains its exact lexical environment.
pub struct js_listener
  target: i32
  capture: bool
  parameter: text
  tokens: array<js_token>
  start: i32
  outer: array<js_binding>
  declarations: array<js_declaration>
end struct

struct js_budget
  statements: i32
  dom_ops: i32
end struct

# One press owns this state. A parameter exposes individual fields only,
# so a binding can retain a target but never the dispatch machinery.
struct js_click
  target: i32
  current: i32
  phase: i32
  stopped: bool
  immediate: bool
end struct

fn js_new_click(target: i32) -> js_click
  return js_click { target: target, current: -1, phase: 0, stopped: false, immediate: false }
end fn

struct js_machine
  tree: dom_tree
  tokens: array<js_token>
  at: i32
  bindings: array<js_binding>
  declarations: array<js_declaration>
  listeners: array<js_listener>
  budget: js_budget
  handler_scope: i32
  parameter: text
  click: js_click
  checking: bool
  problem: text
end struct

fn js_string(value: text) -> js_value
  return js_value { kind: "string", data: value, number: 0, element: -1 }
end fn

fn js_boolean(value: bool) -> js_value
  let label = if value then "true" else "false" end if
  return js_value { kind: "boolean", data: label, number: 0, element: -1 }
end fn

fn js_truthy(value: js_value) -> bool
  if value.kind == "number" then return value.number != 0 end if
  if value.kind == "boolean" then return value.data == "true" end if
  return value.kind == "element" or value.data != ""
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
  # The innermost declaration shadows outer cells for the entire block.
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

fn js_element(id: i32) -> js_value
  return js_value { kind: "element", data: "", number: 0, element: id }
end fn

fn js_event_read(vm: js_machine) -> js_value
  let member = js_member(vm)
  if not vm.checking and not js_dom_op(vm) then return js_fail(vm, "Too many DOM operations") end if
  if member == "target" then return js_element(vm.click.target) end if
  if member == "currentTarget" then return js_element(vm.click.current) end if
  if member == "type" then return js_string("click") end if
  if member == "eventPhase" then return js_number(vm, vm.click.phase as i64) end if
  if member == "bubbles" then return js_boolean(true) end if
  return js_fail(vm, "Expected a supported click event property")
end fn

fn js_name(vm: js_machine, depth: i32) -> js_value
  let name = vm.tokens[vm.at].value
  if not js_take(vm, "name") then return js_fail(vm, "Expected an identifier") end if
  if name == vm.parameter then return js_event_read(vm) end if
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
  return js_element(id)
end fn

fn js_member(vm: js_machine) -> text
  if not js_take(vm, ".") then return "" end if
  let name = vm.tokens[vm.at].value
  if not js_take(vm, "name") then return "" end if
  return name
end fn

# Parse every argument during validation, including calls in skipped arms.
# Keep the receiver in this document. The only values exposed to a script
# are strings and the boolean results of contains, toggle and replace.
fn js_class_call(vm: js_machine, id: i32, depth: i32, statement: bool) -> js_value
  let method = js_member(vm)
  if not statement and (method == "add" or method == "remove") then
    return js_fail(vm, "Use add and remove as statements")
  end if
  if not js_take(vm, "(") then return js_fail(vm, "Expected a classList method call") end if
  let names: array<text> = []
  let mut force: Option<bool> = Option.None
  let mut count = 0
  while true
    count = count + 1
    if count > 8 then return js_fail(vm, "Too many classList arguments") end if
    let arg = js_expr(vm, 1, depth + 1)
    if vm.problem != "" then return arg end if
    if not vm.checking then
      if method == "toggle" and count == 2 then
        if arg.kind != "boolean" then return js_fail(vm, "Expected a boolean toggle force") end if
        force = Option.Some(js_truthy(arg))
      else
        if arg.kind != "string" then return js_fail(vm, "Expected a class name string") end if
        names.push(arg.data)
      end if
    end if
    if not js_take(vm, ",") then break end if
  end while
  if not js_take(vm, ")") or not class_arity(method, count) then
    return js_fail(vm, "Unsupported classList call or argument count")
  end if
  if vm.checking then return js_boolean(false) end if
  if not js_dom_op(vm) then return js_fail(vm, "Too many DOM operations") end if
  let result = apply_classes(vm.tree, id, method, names, force)
  if result.is_error() then return js_fail(vm, result.unwrap_error()) end if
  return js_boolean(result.unwrap())
end fn

fn js_read_member(vm: js_machine, target: js_value, depth: i32) -> js_value
  let member = js_member(vm)
  if member == "classList" then return js_class_call(vm, target.element, depth, false) end if
  if member != "textContent" and member != "className" then return js_fail(vm, "Unsupported element property") end if
  if vm.checking then return js_string("") end if
  if not js_dom_op(vm) then return js_fail(vm, "Too many DOM operations") end if
  if member == "className" then
    let raw = attribute(vm.tree, target.element, "class")
    let parsed = class_tokens(raw)
    if parsed.is_error() then return js_fail(vm, parsed.unwrap_error()) end if
    return js_string(raw)
  end if
  let content = text_content(vm.tree, target.element)
  if content.len() > 8192 then return js_fail(vm, "String too large") end if
  return js_string(content)
end fn

fn js_binary(vm: js_machine, left: js_value, op: text, right: js_value) -> js_value
  if op == "===" or op == "!==" then
    # Numbers have canonical decimal data. Elements compare by document ID.
    let equal = left.kind == right.kind and left.data == right.data and left.element == right.element
    return js_boolean(equal == (op == "==="))
  end if
  if left.kind == "element" or right.kind == "element" then return js_fail(vm, "Unexpected element") end if
  if op == "+" and (left.kind == "string" or right.kind == "string") then
    if left.data.len() + right.data.len() > 8192 then return js_fail(vm, "String too large") end if
    return js_string(left.data + right.data)
  end if
  if left.kind != "number" or right.kind != "number" then return js_fail(vm, "Expected integers") end if
  let a = left.number
  let b = right.number
  if op == "<" then return js_boolean(a < b) end if
  if op == "<=" then return js_boolean(a <= b) end if
  if op == ">" then return js_boolean(a > b) end if
  if op == ">=" then return js_boolean(a >= b) end if
  if op == "+" then return js_number(vm, a + b) end if
  if op == "-" then return js_number(vm, a - b) end if
  if op == "*" then return js_number(vm, a * b) end if
  if b == 0 then return js_fail(vm, "Division by zero") end if
  if op == "%" then return js_number(vm, a % b) end if
  if a % b != 0 then return js_fail(vm, "Non-integral division") end if
  return js_number(vm, a / b)
end fn

fn js_rank(kind: text) -> i32
  # Rank 1 is reserved for the right-associative conditional expression.
  if kind == "||" then return 2 end if
  if kind == "&&" then return 3 end if
  if kind == "===" or kind == "!==" then return 4 end if
  if kind == "<" or kind == "<=" or kind == ">" or kind == ">=" then return 5 end if
  if kind == "+" or kind == "-" then return 6 end if
  if kind == "*" or kind == "/" or kind == "%" then return 7 end if
  return 0
end fn

# The previous token owns this expression (an operator or the opening
# parenthesis of a condition). Check even an unselected operand once.
fn js_operand(vm: js_machine, minimum: i32, depth: i32, evaluate: bool) -> js_value
  let owner = vm.at - 1
  if not vm.checking and not evaluate then
    vm.at = vm.tokens[owner].after
    return js_string("")
  end if
  let result = js_expr(vm, minimum, depth)
  if vm.checking then vm.tokens[owner].after = vm.at end if
  return result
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
  else if token.kind == "name" and (token.value == "true" or token.value == "false") then
    vm.at = vm.at + 1
    left = js_boolean(token.value == "true")
  else if js_take(vm, "!") then
    let operand = js_expr(vm, 8, depth + 1)
    if not vm.checking then left = js_boolean(not js_truthy(operand)) end if
  else if js_take(vm, "-") then
    let operand = js_expr(vm, 8, depth + 1)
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
    left = js_read_member(vm, left, depth)
  end if
  while vm.problem == ""
    let op = vm.tokens[vm.at].kind
    let rank = js_rank(op)
    if rank < minimum then break end if
    vm.at = vm.at + 1
    if op == "&&" or op == "||" then
      let use_right = js_truthy(left) == (op == "&&")
      let right = js_operand(vm, rank + 1, depth + 1, use_right)
      if use_right then left = right end if
    else
      let right = js_expr(vm, rank + 1, depth + 1)
      if vm.problem != "" then return left end if
      if not vm.checking then left = js_binary(vm, left, op, right) end if
    end if
  end while
  if minimum == 1 and js_take(vm, "?") then
    let choose_first = js_truthy(left)
    let first = js_operand(vm, 1, depth + 1, choose_first)
    if not js_take(vm, ":") then return js_fail(vm, "Expected colon in conditional") end if
    let second = js_operand(vm, 1, depth + 1, not choose_first)
    if choose_first then return first end if
    return second
  end if
  return left
end fn

fn js_terminated(vm: js_machine) -> bool
  let kind = vm.tokens[vm.at].kind
  return kind == "end" or kind == "}" or js_take(vm, ";")
end fn

fn js_keyword(vm: js_machine, word: text) -> bool
  return vm.tokens[vm.at].kind == "name" and vm.tokens[vm.at].value == word
end fn

# Copy references to visible cells, then shadow them with this block's
# declarations. Each cell stays pending until its initializer succeeds.
fn js_enter(vm: js_machine, scope: i32) -> array<js_binding>
  let cells: array<js_binding> = []
  for cell in vm.bindings
    cells.push(cell)
  end for
  for local in vm.declarations
    if local.scope != scope then continue end if
    # A nested let shadows the parameter even before initialization.
    if local.name == vm.parameter then vm.parameter = "" end if
    let pending = js_value { kind: "pending", data: "", number: 0, element: -1 }
    cells.push(js_binding { name: local.name, fixed: local.fixed, value: pending })
  end for
  return cells
end fn

# During validation js_enter has no declaration table yet. Look ahead
# only in a nested listener block to decide whether the parameter syntax
# applies. Token kinds keep quoted braces and deeper blocks out of scope.
fn js_shadows_parameter(vm: js_machine) -> bool
  let mut i = vm.at
  let mut nested = 0
  while vm.tokens[i].kind != "end"
    let token = vm.tokens[i]
    if token.kind == "}" then
      if nested == 0 then return false end if
      nested = nested - 1
    else if token.kind == "{" then
      nested = nested + 1
    else if nested == 0 and token.kind == "name" and (token.value == "let" or token.value == "const")
      and vm.tokens[i + 1].kind == "name" and vm.tokens[i + 1].value == vm.parameter then
      return true
    end if
    i = i + 1
  end while
  return false
end fn

fn js_block(vm: js_machine, evaluate: bool, depth: i32) -> text
  let start = vm.at
  if not js_take(vm, "{") then return "Expected a braced block" end if
  if not vm.checking and not evaluate then
    vm.at = vm.tokens[start].after
    return ""
  end if
  let outer = vm.bindings
  let parameter = vm.parameter
  if not vm.checking then
    vm.bindings = js_enter(vm, start)
  else if parameter != "" and start != vm.handler_scope and js_shadows_parameter(vm) then
    vm.parameter = ""
  end if
  let issue = js_statements(vm, start, depth)
  vm.bindings = outer
  vm.parameter = parameter
  if issue != "" then return issue end if
  if not js_take(vm, "}") then return "Expected end of block" end if
  if vm.checking then vm.tokens[start].after = vm.at end if
  return ""
end fn

fn js_register(vm: js_machine, id: i32, depth: i32) -> text
  if vm.handler_scope >= 0 then return "Nested listeners are unsupported" end if
  if not vm.checking then
    if vm.listeners.len() >= 32 then return "Too many click listeners" end if
    if not js_dom_op(vm) then return "Too many DOM operations" end if
  end if
  vm.at = vm.at + 2
  if not js_take(vm, "(") or vm.tokens[vm.at].value != "click" or not js_take(vm, "string")
    or not js_take(vm, ",") then return "Expected a click listener" end if
  let wrapped = js_take(vm, "(")
  let mut parameter = ""
  if not wrapped or vm.tokens[vm.at].kind != ")" then
    parameter = vm.tokens[vm.at].value
    if not js_take(vm, "name") or js_reserved(parameter) then return "Expected a click parameter" end if
  end if
  if (wrapped and not js_take(vm, ")")) or not js_take(vm, "=>") then return "Expected an arrow block" end if
  let start = vm.at
  vm.handler_scope = start
  vm.parameter = parameter
  let issue = js_block(vm, false, depth)
  vm.handler_scope = -1
  vm.parameter = ""
  if issue != "" then return issue end if
  let mut capture = false
  if js_take(vm, ",") then
    capture = js_keyword(vm, "true")
    if not capture and not js_keyword(vm, "false") then return "Expected a boolean capture flag" end if
    vm.at = vm.at + 1
  end if
  if not js_take(vm, ")") or not js_terminated(vm) then return "Expected the end of a click listener" end if
  if not vm.checking then
    vm.listeners.push(js_listener {
      target: id, capture: capture, parameter: parameter, tokens: vm.tokens, start: start,
      outer: vm.bindings, declarations: vm.declarations
    })
  end if
  return ""
end fn

fn js_charge(vm: js_machine) -> bool
  vm.budget.statements = vm.budget.statements + 1
  return vm.budget.statements <= 64
end fn

fn js_if(vm: js_machine, depth: i32) -> text
  let mut level = depth
  let mut selected = false
  while true
    level = level + 1
    if level > 16 then return "Condition nesting too deep" end if
    vm.at = vm.at + 1
    if not js_take(vm, "(") then return "Expected condition" end if
    let condition = js_operand(vm, 1, 0, not selected)
    if not js_take(vm, ")") then return "Expected end of condition" end if
    let take = not selected and js_truthy(condition)
    let issue = js_block(vm, take, level)
    if issue != "" then return issue end if
    if not js_keyword(vm, "else") then return "" end if
    selected = selected or take
    vm.at = vm.at + 1
    if not js_keyword(vm, "if") then return js_block(vm, not selected, level) end if
    if (vm.checking or not selected) and not js_charge(vm) then return "Too many statements" end if
  end while
  return ""
end fn

fn js_stop(vm: js_machine, immediate: bool) -> text
  vm.at = vm.at + 3
  if not js_take(vm, "(") or not js_take(vm, ")") or not js_terminated(vm) then
    return "Expected a stop method with no arguments"
  end if
  if not vm.checking then
    if not js_dom_op(vm) then return "Too many DOM operations" end if
    vm.click.stopped = true
    if immediate then vm.click.immediate = true end if
  end if
  return ""
end fn

fn js_statement(vm: js_machine, scope: i32, depth: i32) -> text
  if js_keyword(vm, "if") then return js_if(vm, depth) end if
  let keyword = vm.tokens[vm.at].value
  let declaration = js_keyword(vm, "let") or js_keyword(vm, "const")
  let mut binding = -1
  let mut element = -1
  let mut member = ""
  if declaration then
    vm.at = vm.at + 1
    let name = vm.tokens[vm.at].value
    if not js_take(vm, "name") or js_reserved(name) then return "Expected a binding name" end if
    if vm.checking then
      if name == vm.parameter and scope == vm.handler_scope then return "Cannot redeclare the click parameter" end if
      for local in vm.declarations
        if local.scope == scope and local.name == name then return "Expected an unused binding name" end if
      end for
      vm.declarations.push(js_declaration { scope: scope, name: name, fixed: keyword == "const" })
    else
      binding = js_binding_index(vm, name)
      if binding < 0 or vm.bindings[binding].value.kind != "pending" then return "Invalid local binding" end if
    end if
  else if vm.tokens[vm.at].kind == "name" and vm.tokens[vm.at + 1].kind == "=" then
    if js_reserved(keyword) or keyword == vm.parameter then return "Expected a mutable binding" end if
    if not vm.checking then
      binding = js_binding_index(vm, keyword)
      if binding < 0 or vm.bindings[binding].fixed or vm.bindings[binding].value.kind == "pending" then
        return "Expected a mutable binding"
      end if
    end if
    vm.at = vm.at + 1
  else
    if vm.parameter != "" and js_keyword(vm, vm.parameter) and vm.tokens[vm.at + 1].kind == "."
      and vm.tokens[vm.at + 2].kind == "name" then
      let method = vm.tokens[vm.at + 2].value
      if method == "stopPropagation" or method == "stopImmediatePropagation" then
        return js_stop(vm, method == "stopImmediatePropagation")
      end if
    end if
    let target = js_name(vm, 0)
    if vm.problem != "" then return vm.problem end if
    if not vm.checking and target.kind != "element" then return "Expected an element" end if
    if vm.tokens[vm.at].kind == "." and vm.tokens[vm.at + 1].kind == "name"
      and vm.tokens[vm.at + 1].value == "addEventListener" then
      return js_register(vm, target.element, depth)
    end if
    member = js_member(vm)
    if member == "classList" then
      let ignored = js_class_call(vm, target.element, 0, true)
      if vm.problem != "" then return vm.problem end if
      if not js_terminated(vm) then return "Expected a semicolon" end if
      return ""
    end if
    if member != "textContent" and member != "className" then return "Expected a writable element property" end if
    element = target.element
  end if
  if not js_take(vm, "=") then return "Expected an assignment" end if
  let value = js_expr(vm, 1, 0)
  if vm.problem != "" then return vm.problem end if
  if not js_terminated(vm) then return "Expected a semicolon" end if
  if vm.checking then return "" end if
  if binding >= 0 then
    vm.bindings[binding].value = value
  else
    if not js_dom_op(vm) then return "Too many DOM operations" end if
    if member == "className" then
      if value.kind != "string" then return "Expected a className string" end if
      let updated = set_class_name(vm.tree, element, value.data)
      if updated.is_error() then return updated.unwrap_error() end if
      return ""
    end if
    if value.kind == "element" then return "Cannot assign an element to textContent" end if
    let changed = replace_text(vm.tree, element, value.data)
    if changed.is_error() then return changed.unwrap_error() end if
  end if
  return ""
end fn

fn js_statements(vm: js_machine, scope: i32, depth: i32) -> text
  let end_kind = if scope >= 0 then "}" else "end" end if
  while vm.tokens[vm.at].kind != end_kind
    if js_take(vm, ";") then continue end if
    if not js_charge(vm) then return "Too many statements" end if
    let issue = js_statement(vm, scope, depth)
    if vm.problem != "" then return vm.problem end if
    if issue != "" then return issue end if
  end while
  return ""
end fn

fn js_error(vm: js_machine, issue: text) -> text
  if vm.problem != "" then return vm.problem end if
  if issue != "" then return js_problem(vm.tokens[vm.at].offset, issue) end if
  return ""
end fn

# Validate every path before the first lookup or write. The grammar pass
# counts the whole program, including skipped arms and callback bodies.
pub fn register_script(tree: dom_tree, source: text, listeners: array<js_listener>) -> Result<bool, text>
  if source.len() > 8192 then return Result.Error("JavaScript source exceeds 8192 bytes") end if
  if not valid_source(source) then return Result.Error("Invalid JavaScript source text") end if
  let scanned = js_scan(source)
  if scanned.is_error() then return Result.Error(scanned.unwrap_error()) end if
  let vm = js_machine {
    tree: tree, tokens: scanned.unwrap(), at: 0, bindings: [], declarations: [], listeners: listeners,
    budget: js_budget { statements: 0, dom_ops: 0 }, handler_scope: -1, parameter: "",
    click: js_new_click(-1), checking: true, problem: ""
  }
  let syntax = js_statements(vm, -1, 0)
  if syntax != "" then return Result.Error(js_error(vm, syntax)) end if
  vm.checking = false
  vm.at = 0
  vm.budget.statements = 0
  vm.bindings = js_enter(vm, -1)
  let issue = js_statements(vm, -1, 0)
  if issue != "" then return Result.Error(js_error(vm, issue)) end if
  return Result.Ok(true)
end fn

pub fn execute_script(tree: dom_tree, source: text) -> Result<bool, text>
  return register_script(tree, source, [])
end fn

# Both target visits have phase 2. A normal stop still allows the
# remaining listeners on this visit, including after DOM detachment.
fn js_visit(tree: dom_tree, listeners: array<js_listener>, budget: js_budget, click: js_click,
    id: i32, capture: bool) -> text
  click.current = id
  click.phase = if capture then 1 else 3 end if
  if id == click.target then click.phase = 2 end if
  for callback in listeners
    if callback.target != id or callback.capture != capture then continue end if
    let vm = js_machine {
      tree: tree, tokens: callback.tokens, at: callback.start, bindings: callback.outer,
      declarations: callback.declarations, listeners: [], budget: budget, handler_scope: callback.start,
      parameter: callback.parameter, click: click, checking: false, problem: ""
    }
    let issue = js_block(vm, true, 0)
    if issue != "" then return js_error(vm, issue) end if
    if click.immediate then break end if
  end for
  return ""
end fn

# Freeze the path before capture. One gesture shares a single budget
# across every listener, even if a callback replaces an ancestor's text.
pub fn dispatch_click(tree: dom_tree, listeners: array<js_listener>, target: i32) -> text
  let path: array<i32> = []
  let mut cursor = target
  while cursor > 0 and cursor < tree.nodes.len()
    path.push(cursor)
    cursor = tree.nodes[cursor].parent
  end while
  if cursor != 0 or path.len() == 0 then return "Expected an attached click target" end if
  let budget = js_budget { statements: 0, dom_ops: 0 }
  let click = js_new_click(target)
  let mut index = path.len() as i32
  while index > 0
    index = index - 1
    let issue = js_visit(tree, listeners, budget, click, path[index], true)
    if issue != "" or click.stopped then return issue end if
  end while
  for id in path
    let issue = js_visit(tree, listeners, budget, click, id, false)
    if issue != "" or click.stopped then return issue end if
  end for
  return ""
end fn
