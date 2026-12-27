# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.application

import nil.std.core
import nil.std.io
import nil.std.nildata
import nil.std.system
import anomalous.application

fn check(ok: bool, reason: text)
  if not ok then
    panic(reason)
  end if
end fn

fn field(row: Value, key: text) -> Value
  return object_get(row, key).unwrap().unwrap()
end fn

fn main() -> i32
  if arg_count() != 1 then
    write_error("Pass the Photon application declaration.\n")
    return 2
  end if
  let source = read_text(arg(0)).unwrap()
  let app = open_application(source).unwrap()
  let page = "org.anomalous.photon.page"
  let hits = discover_modules(app, "browser")
  check(hits.len() == 1 and hits[0] == page, "browser discovery")
  let owner = plan_module(app, page, "desk", "page-1").unwrap()
  check(owner.package_id == "org.anomalous.photon" and owner.surface == "card", "page owner")
  check(not owner.needs_port and owner.requires.len() == 0, "local card placement")
  let module_row = array_get(field(app, "modules"), 0).unwrap().unwrap()
  check(text_value(field(module_row, "id")).unwrap() == page, "page declaration")
  check(bool_value(field(module_row, "repeatable")).unwrap(), "repeatable page")

  let view = select_view(app, "").unwrap()
  check(text_value(field(view, "id")).unwrap() == "browse", "default view")
  check(bool_value(field(view, "default")).unwrap(), "explicit default")
  let cards = field(field(view, "lattice"), "modules")
  check(nil.std.nildata::size(cards).unwrap() == 1, "initial card count")
  check(text_value(array_get(cards, 0).unwrap().unwrap()).unwrap() == page, "initial card")

  let empty = new_object().unwrap()
  let address = from_json("{\"address\":\"https://example.org/\"}").unwrap()
  check(matches_arguments(app, page, "open", address), "address rejected")
  check(not matches_arguments(app, page, "open", empty), "missing address accepted")
  let wrong = from_json("{\"address\":3}").unwrap()
  check(not matches_arguments(app, page, "open", wrong), "numeric address accepted")
  let extra = object_set(address, "extra", boolean_value(true).unwrap()).unwrap()
  check(not matches_arguments(app, page, "open", extra), "extra argument accepted")

  for verb in ["open", "back", "forward", "reload", "home"]
    let plan = plan_invocation(app, page, verb, "desk", "page-2").unwrap()
    check(plan.module_id == page and plan.instance_id == "page-2", "wrong target for " + verb)
    if verb == "home" then
      check(plan.requires.len() == 0, "local home requires network access")
    else
      check(plan.requires.len() == 1 and plan.requires[0] == "photon.web.navigate", "capability for " + verb)
    end if
    if verb != "open" then
      check(matches_arguments(app, page, verb, empty), "unexpected arguments for " + verb)
      check(not matches_arguments(app, page, verb, address), "address accepted by " + verb)
    end if
  end for
  writeln("Photon application checks passed")
  return 0
end fn
