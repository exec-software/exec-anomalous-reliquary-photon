# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.workspaces

import nil.std.core
import nil.std.text
import anomalous.desk
import photon.workspaces

fn check(ok: bool, reason: text)
  if not ok then panic(reason) end if
end fn

fn run(d: desktop, command: text)
  let issue = apply_layout(d, command)
  if issue != "" then panic(command + " failed. " + issue) end if
end fn

fn refuse(d: desktop, command: text)
  check(apply_layout(d, command) != "", "Accepted invalid command " + command)
end fn

fn workspace_lifecycle()
  let d = new_desktop()
  let first = active_desk(d.strip).unwrap()
  check(first.id == "desk-1" and first.title == "Workspace", "initial workspace")
  check(first.package_id == "org.anomalous.photon" and first.view_id == "browse", "package metadata")
  check(front(d) == 0 and locate(d, 1).is_none(), "empty workspace")
  run(d, "tile")
  refuse(d, "pair")
  run(d, "new")
  let item = locate(d, 1).unwrap()
  check(item.x == 100 and item.y == 65 and item.w == 800 and item.h == 865, "initial panel")
  let pending = preview_move(d, "preview 1 320 150 480 350").unwrap()
  check(pending.x == 320 and pending.h == 350 and item.x == 100 and item.h == 865, "preview is detached")
  check(preview_move(d, "preview 1 770 150 480 350").is_none(), "reject clipping")
  check(preview_move(d, "preview 2 320 150 480 350").is_none(), "reject another pane")
  run(d, "new")
  run(d, "pick 1")
  run(d, "rename   Reading list  ")
  check(active_desk(d.strip).unwrap().title == "Reading list", "trim name")
  check(first.title == "Workspace", "old snapshot changed")
  run(d, "desk-new")
  check(front(d) == 0 and d.strip.active == "desk-2", "new workspace is blank")
  run(d, "new")
  check(front(d) == 3 and locate(d, 1).is_none(), "workspace isolation")
  run(d, "desk-new")
  run(d, "desk-right")
  check(d.strip.active == "desk-1" and front(d) == 1, "wrap and remember front")
  run(d, "desk-left")
  check(d.strip.active == "desk-3" and front(d) == 0, "wrap left")
  run(d, "desk desk-2")
  let snapshot = d.strip
  run(d, "desk-close")
  check(snapshot.tabs.len() == 3 and snapshot.active == "desk-2", "retained strip")
  check(d.strip.active == "desk-3" and d.strip.tabs.len() == 2, "select right after closing")
  check(d.strip.generation == snapshot.generation + 1, "removal generation")
  refuse(d, "desk desk-2")
  run(d, "desk-close")
  check(d.strip.active == "desk-1" and front(d) == 1, "select left after closing last tab")
  run(d, "desk-close")
  check(d.strip.tabs.len() == 1 and d.spaces.len() == 1 and front(d) == 0, "retain an empty desk")
  run(d, "new")
  check(front(d) == 4, "panel ID reused")
  run(d, "desk-new")
  check(d.strip.active == "desk-4", "desk ID reused")
end fn

fn panel_actions()
  let d = new_desktop()
  let space = current_space(d)
  for command in ["new", "new", "new", "move 1 820 860 180 140", "stage 1"]
    run(d, command)
  end for
  check(front(d) == 1 and space.stage == 1 and space.pair == 0, "stage panel")
  check(preview_move(d, "preview 1 0 0 200 200").is_none(), "ignore drag behind Stage")
  run(d, "stage 1")
  let item = locate(d, 1).unwrap()
  check(space.stage == 0 and item.x == 820 and item.y == 860, "restore position")
  check(item.w == 180 and item.h == 140, "restore size")
  run(d, "fold 1")
  check(item.folded, "fold panel")
  run(d, "pick 1")
  check(not item.folded, "pick restores")
  run(d, "fold 3")
  run(d, "pair")
  check(space.stage == 1 and space.pair == 3 and not locate(d, 3).unwrap().folded, "pair the front two")
  run(d, "pick 1")
  check(front(d) == 1 and space.stage == 1 and space.pair == 3, "preserve sides on focus")
  run(d, "pair")
  check(space.stage == 0 and space.pair == 0, "pair toggles off")
  run(d, "pair")
  run(d, "drop 2")
  check(space.pair == 1 and space.stage == 3 and front(d) == 1, "close unrelated pane")
  run(d, "drop 1")
  check(space.pair == 0 and space.stage == 0 and front(d) == 3, "close half of pair")
  run(d, "stage 3")
  run(d, "new")
  check(space.stage == 0 and front(d) == 4, "new exits stage")
  run(d, "stage 3")
  run(d, "free")
  check(space.stage == 0 and front(d) == 3, "free retains selection")
  run(d, "drop 3")
  run(d, "drop 4")
  check(front(d) == 0 and space.panels.len() == 0, "close final panel")
end fn

fn panel_cycle()
  let d = new_desktop()
  let space = current_space(d)
  run(d, "panel-prev")
  check(front(d) == 0, "cycle opened a panel")
  run(d, "new")
  run(d, "fold 1")
  run(d, "panel-next")
  check(front(d) == 1 and locate(d, 1).unwrap().folded, "cycle changed the only panel")
  for command in ["new", "new", "new", "desk-new", "new", "desk-left", "send 2 desk-2", "pick 3"]
    run(d, command)
  end for
  let generation = d.strip.generation
  for expected in [4, 1, 3, 4]
    run(d, "panel-next")
    check(front(d) == expected, "forward cycle followed stacking order or left the workspace")
  end for
  check(not locate(d, 1).unwrap().folded, "cycle did not restore a folded panel")
  for expected in [3, 1, 4]
    run(d, "panel-prev")
    check(front(d) == expected, "reverse cycle missed a panel")
  end for
  run(d, "stage 4")
  run(d, "panel-next")
  check(front(d) == 1 and space.stage == 1 and space.pair == 0, "cycle left Stage")
  run(d, "free")
  run(d, "pair")
  run(d, "panel-prev")
  check(front(d) == 4 and space.stage == 4 and space.pair == 1, "cycle swapped pair sides")
  run(d, "panel-prev")
  check(front(d) == 3 and space.stage == 0 and space.pair == 0, "cycle trapped focus in pair")
  check(d.strip.generation == generation and d.next_panel == 5, "cycle changed strip or allocated pages")
  refuse(d, "panel-prev 1")
  refuse(d, "panel-next 3")
end fn

fn transfers()
  let d = new_desktop()
  for command in ["new", "new", "pair", "desk-new", "new", "stage 3", "desk-left"]
    run(d, command)
  end for
  let source = current_space(d)
  check(source.stage == 1 and source.pair == 2, "preserve pair on workspace switch")
  run(d, "send 1 desk-2")
  check(source.stage == 0 and source.pair == 0 and front(d) == 2, "send without switching")
  check(locate(d, 1).is_none(), "source still owns moved panel")
  refuse(d, "drop 1")
  run(d, "desk-right")
  check(front(d) == 1 and current_space(d).stage == 0, "moved panel visible")
  check(locate(d, 3).is_some() and current_space(d).panels.len() == 2, "destination keeps existing panel")
end fn

fn limits_and_grid()
  let d = new_desktop()
  let mut i = 1
  while i < 10
    run(d, "desk-new")
    i = i + 1
  end while
  refuse(d, "desk-new")
  check(d.serial == 10 and d.strip.tabs.len() == 10 and d.spaces.len() == 10, "workspace limit")
  run(d, "new")
  run(d, "desk-left")
  let space = current_space(d)
  i = 1
  while i < 12
    run(d, "new")
    let p = locate(d, front(d)).unwrap()
    check(valid_geometry(p.x, p.y, p.w, p.h), "cascaded panel outside the field")
    for q in space.panels
      check(q.id == p.id or p.x != q.x or p.y != q.y, "duplicate cascade position")
    end for
    i = i + 1
  end while
  refuse(d, "new")
  check(d.next_panel == 12 and front(d) == 12, "panel limit spans all workspaces")
  run(d, "desk-right")
  run(d, "send 1 desk-9")
  run(d, "desk-left")
  check(front(d) == 1 and space.panels.len() == 12, "transfer at capacity")
  while space.panels.len() > 0
    let selected = front(d)
    run(d, "fold " + Convert.i32_to_text(selected))
    run(d, "tile")
    let mut area = 0
    for p in space.panels
      check(valid_geometry(p.x, p.y, p.w, p.h) and not p.folded, "invalid tile")
      area = area + p.w * p.h
      for q in space.panels
        if p.id != q.id then
          check(p.x + p.w <= q.x or q.x + q.w <= p.x or p.y + p.h <= q.y or q.y + q.h <= p.y, "overlap")
        end if
      end for
    end for
    check(area == 1000000 and selected == front(d), "tile coverage and order")
    run(d, "drop " + Convert.i32_to_text(selected))
  end while
  run(d, "new")
  check(front(d) == 13, "slot freed after reaching capacity")
end fn

fn invalid_commands()
  let d = new_desktop()
  run(d, "new")
  run(d, "new")
  run(d, "stage 2")
  run(d, "rename " + repeat("π", 32))
  let generation = d.strip.generation
  for command in [
    "", "unknown", "desk", "desk unknown", "desk desk-1 extra", "desk-new extra",
    "new 2", "pick", "pick 0", "pick -1", "pick 01", "pick 1 2", "pick 4294967297",
    "send 1", "send 2 desk-1", "send 1 desk-99", "drop 3", "drop 1more", "fold 0",
    "stage 4", "move 1 0 0 180", "move 1 0 0 179 140", "move 1 0 0 180 139",
    "move 1 821 0 180 140", "move 1 0 861 180 140", "move 1 -1 0 180 140",
    "move 1 0 0 999999999999999999999 180", "move 1 0 0 500 500 extra",
    "rename ", "rename    ", "rename two\nlines", "rename two\twords"
  ]
    refuse(d, command)
  end for
  refuse(d, "rename " + repeat("π", 33))
  refuse(d, repeat("a", 257))
  let space = current_space(d)
  check(d.strip.generation == generation and d.spaces.len() == 1, "invalid command changed strip")
  check(space.panels.len() == 2 and front(d) == 2 and space.stage == 2, "invalid command changed selection")
  check(locate(d, 1).unwrap().x == 100 and locate(d, 1).unwrap().w == 800, "invalid command moved panel")
  d.serial = 2147483647
  d.next_panel = 2147483647
  refuse(d, "new")
  refuse(d, "desk-new")
  check(d.spaces.len() == 1 and front(d) == 2, "exhausted identifier wrapped")
end fn

fn overview_actions()
  let d = new_desktop()
  for command in ["new", "new", "fold 1", "stage 2", "desk-new", "new"]
    run(d, command)
  end for
  let before = d.strip.generation
  for bad in ["map desk-1 3 jump", "map desk-1 1 send desk-1", "map desk-2 3 jump extra",
    "map desk-2 3 send gone", "map gone 3 drop", "map desk-1 23 send new", "map desk-2 3"]
    refuse(d, bad)
  end for
  check(d.strip.generation == before and front(d) == 3, "stale map selected a different desk")
  run(d, "map desk-1 1 jump")
  check(front(d) == 1 and not locate(d, 1).unwrap().folded and current_space(d).stage == 0, "jump behind Stage")
  run(d, "map desk-2 3 send desk-1")
  check(front(d) == 3 and d.spaces[1].panels.len() == 0, "move from background desk")
  run(d, "map desk-1 1 send new")
  check(d.spaces.len() == 3 and front(d) == 1 and d.next_panel == 3, "transfer into new desk without extra page")
  run(d, "map desk-1 2 fold")
  run(d, "map desk-1 3 drop")
  check(front(d) == 1 and d.spaces[0].panels.len() == 1 and d.spaces[0].panels[0].folded, "background controls")
  refuse(d, "map desk-1 1 jump")
  while d.spaces.len() < 10
    run(d, "desk-new")
  end while
  refuse(d, "map desk-3 1 send new")
  check(d.spaces[2].panels.len() == 1 and d.spaces.len() == 10, "refused transfer lost its panel")
end fn

fn workspace_order()
  let d = new_desktop()
  for command in ["new", "new", "pair", "pick 1", "desk-new", "rename Workspace",
    "new", "stage 3", "desk-new", "desk desk-2"]
    run(d, command)
  end for
  let original = d.strip
  for command in ["desk-move", "desk-move desk-1", "desk-move gone 1", "desk-move desk-3 3",
    "desk-move desk-1 01", "desk-move desk-2 -1", "desk-move desk-1 0 extra", "desk-move desk-1 4294967296"]
    refuse(d, command)
  end for
  run(d, "desk-move desk-1 0")
  check(d.strip.generation == original.generation and d.spaces[0].id == "desk-1", "no-op or invalid reorder")
  run(d, "desk-move desk-1 2")
  check(d.strip.generation == original.generation + 1 and original.tabs[0].id == "desk-1", "reorder generation")
  check(d.strip.active == "desk-2" and front(d) == 3 and current_space(d).stage == 3, "background move changed Stage")
  check(d.spaces[2].stage == 1 and d.spaces[2].pair == 2 and d.spaces[1].panels.len() == 0, "lost pair or empty desk")
  run(d, "desk-move desk-2 1")
  run(d, "desk-move desk-1 0")
  check(front(d) == 3 and d.strip.active == "desk-2" and d.serial == 3 and d.next_panel == 3, "move changed identity")
  let mut i = 0
  for expected in ["desk-1", "desk-3", "desk-2"]
    check(d.strip.tabs[i].id == expected and d.spaces[i].id == expected, "desks and tabs disagree")
    i = i + 1
  end for
  run(d, "desk-right")
  check(front(d) == 1 and current_space(d).pair == 2, "switch ignored moved order")
  run(d, "desk-close")
  check(d.strip.active == "desk-3" and front(d) == 0, "close ignored moved order")
end fn

fn main() -> i32
  workspace_order()
  overview_actions()
  workspace_lifecycle()
  panel_actions()
  panel_cycle()
  transfers()
  limits_and_grid()
  invalid_commands()
  return 0
end fn
